#!/usr/bin/env python3
"""Unit and integration tests for plugin/marea_core.py."""

from __future__ import annotations

import json
import os
import signal
import sqlite3
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

PLUGIN_DIR = Path(__file__).resolve().parents[1] / "plugin"
sys.path.insert(0, str(PLUGIN_DIR))
import marea_core  # noqa: E402


class MareaCoreTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory(prefix="marea-core-test-")
        self.root = Path(self.tmp.name)
        self.home = self.root / "home"
        self.data = self.root / "data"
        self.state = self.root / "state"
        self.home.mkdir()
        self.env_patch = {
            "HOME": str(self.home),
            "CODEX_HOME": str(self.home / ".codex"),
            "MAREA_DATA_DIR": str(self.data),
            "MAREA_STATE_DIR": str(self.state),
            "MAREA_ALLOW_FAKE_CODEX": "1",
        }
        self.old_env = {k: os.environ.get(k) for k in (*self.env_patch.keys(), "MAREA_CODEX_BIN")}
        os.environ.update(self.env_patch)

    def tearDown(self) -> None:
        for k, v in self.old_env.items():
            if v is None:
                os.environ.pop(k, None)
            else:
                os.environ[k] = v
        self.tmp.cleanup()

    def _make_fake_codex(self, script_body: str) -> Path:
        script = self.root / "fake-codex"
        script.write_text("#!/usr/bin/env python3\n" + script_body, encoding="utf-8")
        script.chmod(0o755)
        os.environ["MAREA_CODEX_BIN"] = str(script)
        return script

    def test_snapshot_recovery_on_corrupt_state(self) -> None:
        marea_core.ensure_private_dirs()
        marea_core.state_file_path().write_text("{corrupt-json", encoding="utf-8")
        with marea_core.state_lock():
            state, warning = marea_core.load_state_unlocked()
        self.assertTrue(warning)
        self.assertEqual(len(state["sessions"]), 1)
        backups = list(self.data.glob("state.json.corrupt.*"))
        self.assertEqual(len(backups), 1)
        self.assertEqual(stat_mode(marea_core.state_file_path()), 0o600)

    def test_sessions_and_editable_roles_persistence(self) -> None:
        res = self._run_cli("mutate", {"op": "save_role", "name": "Analista", "title": "Síntesis", "instructions": "Resume puntos clave."})
        self.assertTrue(res["ok"])
        roles = res["snapshot"]["roles"]
        custom = next(r for r in roles if r["name"] == "Analista")

        res2 = self._run_cli("mutate", {"op": "create_session", "name": "Proyecto Norte", "roleId": custom["id"]})
        self.assertTrue(res2["ok"])
        sid = res2["snapshot"]["activeSessionId"]
        self.assertEqual(res2["snapshot"]["sessions"][0]["name"], "Proyecto Norte")

        res3 = self._run_cli("mutate", {"op": "delete_role", "roleId": marea_core.DEFAULT_ROLE_ID})
        self.assertFalse(res3["ok"])

        res4 = self._run_cli("mutate", {"op": "delete_session", "sessionId": sid})
        self.assertTrue(res4["ok"])
        self.assertEqual(len(res4["snapshot"]["sessions"]), 1)

    def test_sources_block_sensitive_paths_and_cite_selected_files(self) -> None:
        ssh_dir = self.home / ".ssh"
        ssh_dir.mkdir()
        secret = ssh_dir / "id_ed25519"
        secret.write_text("PRIVATE", encoding="utf-8")

        res_bad = self._run_cli("mutate", {"op": "add_source", "path": str(secret)})
        self.assertFalse(res_bad["ok"])
        self.assertIn("seguridad", res_bad["message"].lower())

        note = self.home / "notas.txt"
        note.write_text("Meta del proyecto: lanzar beta el viernes.\n", encoding="utf-8")
        res_ok = self._run_cli("mutate", {"op": "add_source", "path": str(note)})
        self.assertTrue(res_ok["ok"])
        src_id = res_ok["snapshot"]["sources"][0]["id"]
        self.assertIn(src_id, res_ok["snapshot"]["sessions"][0]["attachedSourceIds"])

        self._make_fake_codex(
            """
import json, sys
prompt = sys.stdin.read()
assert "Meta del proyecto: lanzar beta el viernes." in prompt, "missing attached source"
print(json.dumps({"type": "item.completed", "item": {"type": "agent_message", "text": "Según tus notas [Fuente: notas.txt], la meta es el viernes."}}))
"""
        )
        proc = subprocess.run(
            [sys.executable, str(PLUGIN_DIR / "marea_core.py"), "run-turn", "--stdin-json"],
            input=json.dumps({"prompt": "¿Cuál es la meta?"}) + "\n",
            text=True,
            capture_output=True,
            check=False,
        )
        self.assertEqual(proc.returncode, 0, proc.stderr + proc.stdout)
        events = [json.loads(line) for line in proc.stdout.strip().splitlines()]
        done = events[-1]
        self.assertEqual(done["type"], "done")
        self.assertEqual(done["assistantMessage"]["citedSources"][0]["name"], "notas.txt")

    def test_action_proposal_requires_approval_and_logs_audit(self) -> None:
        self._make_fake_codex(
            """
import json, sys
sys.stdin.read()
reply = (
    "Preparé el borrador de la nota.\\n"
    '<marea_action>{"type":"save_note","title":"Guardar resumen","reason":"Conservar el resumen","params":{"filename":"../hack/resumen.md","content":"Contenido real"}}</marea_action>'
)
print(json.dumps({"type": "item.completed", "item": {"type": "agent_message", "text": reply}}))
"""
        )
        proc = subprocess.run(
            [sys.executable, str(PLUGIN_DIR / "marea_core.py"), "run-turn", "--stdin-json"],
            input=json.dumps({"prompt": "Guarda una nota"}) + "\n",
            text=True,
            capture_output=True,
            check=False,
        )
        self.assertEqual(proc.returncode, 0, proc.stderr + proc.stdout)
        done = [json.loads(line) for line in proc.stdout.strip().splitlines()][-1]
        approval = done["proposedApproval"]
        self.assertIsNotNone(approval)
        self.assertEqual(approval["status"], "pending")
        self.assertEqual(approval["action"]["params"]["filename"], "hack-resumen.md")
        # Not written yet before approval!
        target_note = self.data / "notes" / "hack-resumen.md"
        self.assertFalse(target_note.exists())

        res = self._run_cli("mutate", {"op": "resolve_approval", "approvalId": approval["id"], "decision": "approve"})
        self.assertTrue(res["ok"])
        self.assertTrue(target_note.is_file())
        self.assertEqual(target_note.read_text(encoding="utf-8").strip(), "Contenido real")
        self.assertEqual(res["snapshot"]["audit"][0]["decision"], "approved")

        # Reject path
        self.assertEqual(res["snapshot"]["pendingApprovalsCount"], 0)

    def test_timeout_cancellation_and_runtime_error(self) -> None:
        # 1. Error
        self._make_fake_codex(
            """
import json, sys
sys.stdin.read()
print(json.dumps({"type": "error", "message": "Fallo simulado de red"}))
sys.exit(1)
"""
        )
        err_proc = subprocess.run(
            [sys.executable, str(PLUGIN_DIR / "marea_core.py"), "run-turn", "--stdin-json"],
            input=json.dumps({"prompt": "hola"}) + "\n",
            text=True,
            capture_output=True,
            check=False,
        )
        self.assertNotEqual(err_proc.returncode, 0)
        err_ev = [json.loads(line) for line in err_proc.stdout.strip().splitlines()][-1]
        self.assertEqual(err_ev["type"], "error")
        self.assertIn("Fallo simulado de red", err_ev["message"])

        # 2. Timeout
        self._make_fake_codex(
            """
import sys, time
sys.stdin.read()
time.sleep(10)
"""
        )
        t_proc = subprocess.run(
            [sys.executable, str(PLUGIN_DIR / "marea_core.py"), "run-turn", "--stdin-json"],
            input=json.dumps({"prompt": "hola", "timeoutSec": 1}) + "\n",
            text=True,
            capture_output=True,
            check=False,
        )
        self.assertEqual(t_proc.returncode, 124)
        t_ev = [json.loads(line) for line in t_proc.stdout.strip().splitlines()][-1]
        self.assertEqual(t_ev["code"], "timeout")

        # 3. Cancel via SIGTERM
        proc = subprocess.Popen(
            [sys.executable, str(PLUGIN_DIR / "marea_core.py"), "run-turn", "--stdin-json"],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        assert proc.stdin is not None
        proc.stdin.write(json.dumps({"prompt": "hola", "timeoutSec": 30}) + "\n")
        proc.stdin.flush()
        time.sleep(0.35)
        proc.send_signal(signal.SIGTERM)
        out, _ = proc.communicate(timeout=5)
        self.assertEqual(proc.returncode, 130)
        c_ev = [json.loads(line) for line in out.strip().splitlines()][-1]
        self.assertEqual(c_ev["type"], "cancelled")

    def test_wipe_all_clears_sessions_notes_and_audit(self) -> None:
        marea_core.ensure_private_dirs()
        (self.data / "notes" / "ejemplo.md").write_text("hola", encoding="utf-8")
        marea_core.audit_file_path().write_text('{"test":1}\n', encoding="utf-8")
        res = self._run_cli("mutate", {"op": "wipe_all"})
        self.assertTrue(res["ok"])
        self.assertFalse((self.data / "notes" / "ejemplo.md").exists())
        self.assertFalse(marea_core.audit_file_path().exists())

    def test_hardened_codex_command_excludes_tools_and_home_read(self) -> None:
        cmd = marea_core.build_codex_command(model="gpt-6-luna", effort="low")
        joined = " ".join(cmd)
        self.assertIn("--ephemeral", cmd)
        self.assertIn("--sandbox", cmd)
        self.assertIn("read-only", cmd)
        self.assertIn("--ignore-user-config", cmd)
        self.assertIn("shell_tool", cmd)
        self.assertIn("unified_exec", cmd)
        self.assertIn("permissions.isolated.network.enabled=false", joined)
        self.assertIn(f'"{self.home}" = "none"', joined)

    def test_room_collaborative_turns_and_canvas(self) -> None:
        note = self.home / "objetivo.md"
        note.write_text("Entregable Alpha: pruebas verdes.\n", encoding="utf-8")
        res = self._run_cli("mutate", {"op": "add_source", "path": str(note)})
        self.assertTrue(res["ok"])
        roles = res["snapshot"]["roles"]
        self.assertGreaterEqual(len(roles), 4)

        self._make_fake_codex(
            """
import json, sys
prompt = sys.stdin.read()
if "[Rol activo: Brújula" in prompt:
    msg = "Hallazgo clave de [Fuente: objetivo.md]."
elif "[Rol activo: Pluma" in prompt:
    assert "Hallazgo clave" in prompt, "previous room contribution missing"
    msg = "Borrador estructurado con base en Brújula."
else:
    assert "Borrador estructurado" in prompt, "second contribution missing"
    msg = (
        "Síntesis final de la sala.\\n"
        '<marea_canvas>{"kind":"checklist","title":"Plan Alpha","items":[{"text":"Revisar objetivo.md"},{"text":"Validar pruebas"}]}</marea_canvas>'
    )
print(json.dumps({"type": "item.completed", "item": {"type": "agent_message", "text": msg}}))
"""
        )
        proc = subprocess.run(
            [sys.executable, str(PLUGIN_DIR / "marea_core.py"), "run-room", "--stdin-json"],
            input=json.dumps({"prompt": "Prepara plan", "roleIds": ["marea-research", "marea-writer", "marea-lead"]}) + "\n",
            text=True,
            capture_output=True,
            check=False,
        )
        self.assertEqual(proc.returncode, 0, proc.stderr + proc.stdout)
        events = [json.loads(line) for line in proc.stdout.strip().splitlines()]
        types = [e["type"] for e in events]
        self.assertIn("room_start", types)
        self.assertEqual(types.count("room_contribution"), 3)
        done = events[-1]
        self.assertEqual(done["type"], "done")
        msg = done["assistantMessage"]
        self.assertEqual(len(msg["roomContributions"]), 3)
        self.assertEqual(msg["citedSources"][0]["name"], "objetivo.md")
        self.assertEqual(msg["canvas"]["kind"], "checklist")
        self.assertFalse(msg["canvas"]["items"][0]["done"])

        toggled = self._run_cli("mutate", {"op": "toggle_canvas_item", "messageId": msg["id"], "index": 0})
        self.assertTrue(toggled["ok"])
        updated_msg = toggled["snapshot"]["sessions"][0]["messages"][-1]
        self.assertTrue(updated_msg["canvas"]["items"][0]["done"])

    def test_tray_notes_and_routines_systemd_opt_in(self) -> None:
        ssh_file = self.home / ".ssh" / "id_rsa"
        ssh_file.parent.mkdir()
        ssh_file.write_text("SECRET", encoding="utf-8")
        bad_tray = self._run_cli("mutate", {"op": "add_tray_file", "path": f"file://{ssh_file}"})
        self.assertFalse(bad_tray["ok"])

        doc = self.home / "apunte.txt"
        doc.write_text("Nota en bandeja.\n", encoding="utf-8")
        good_tray = self._run_cli("mutate", {"op": "add_tray_file", "path": f"file://{doc}"})
        self.assertTrue(good_tray["ok"])
        self.assertEqual(len(good_tray["snapshot"]["tray"]), 1)

        snip = self._run_cli("mutate", {"op": "add_tray_snippet", "text": "Recorte de portapapeles"})
        self.assertTrue(snip["ok"])
        self.assertEqual(len(snip["snapshot"]["tray"]), 2)

        saved_note = self._run_cli("mutate", {"op": "save_note_direct", "filename": "diario.md", "content": "Contenido privado"})
        self.assertTrue(saved_note["ok"])
        self.assertEqual(saved_note["snapshot"]["notes"][0]["name"], "diario.md")

        # Fake systemd user dir & systemctl to verify explicit opt-in & pause cleanly.
        systemd_dir = self.root / "systemd-user"
        systemctl_log = self.root / "systemctl.log"
        fake_systemctl = self.root / "fake-systemctl"
        fake_systemctl.write_text(
            f'#!/usr/bin/env python3\nimport sys\nopen({str(systemctl_log)!r},"a").write(" ".join(sys.argv[1:])+"\\n")\n',
            encoding="utf-8",
        )
        fake_systemctl.chmod(0o755)
        os.environ["MAREA_SYSTEMD_USER_DIR"] = str(systemd_dir)
        os.environ["MAREA_SYSTEMCTL_BIN"] = str(fake_systemctl)
        try:
            rtn = self._run_cli(
                "mutate",
                {"op": "save_routine", "name": "Cierre", "prompt": "Resume notas", "scheduleKind": "daily_hhmm", "scheduleValue": "18:30"},
            )
            self.assertTrue(rtn["ok"])
            rid = rtn["snapshot"]["routines"][0]["id"]
            self.assertFalse(rtn["snapshot"]["routines"][0]["enabled"])
            self.assertFalse(systemd_dir.exists())

            sched = self._run_cli("mutate", {"op": "toggle_routine_schedule", "routineId": rid, "enabled": True})
            self.assertTrue(sched["ok"])
            self.assertTrue(sched["snapshot"]["routines"][0]["enabled"])
            self.assertTrue((systemd_dir / f"marea-routine-{rid}.timer").is_file())

            self._make_fake_codex('import json, sys\nsys.stdin.read()\nprint(json.dumps({"type":"item.completed","item":{"type":"agent_message","text":"Resumen de rutina OK"}}))\n')
            run_proc = subprocess.run(
                [sys.executable, str(PLUGIN_DIR / "marea_core.py"), "run-routine", "--routine-id", rid],
                text=True,
                capture_output=True,
                check=False,
            )
            self.assertEqual(run_proc.returncode, 0, run_proc.stderr + run_proc.stdout)
            done = [json.loads(line) for line in run_proc.stdout.strip().splitlines()][-1]
            self.assertEqual(done["snapshot"]["routines"][0]["lastStatus"], "ok")

            paused = self._run_cli("mutate", {"op": "toggle_routine_schedule", "routineId": rid, "enabled": False})
            self.assertTrue(paused["ok"])
            self.assertFalse(paused["snapshot"]["routines"][0]["enabled"])
            self.assertFalse((systemd_dir / f"marea-routine-{rid}.timer").exists())
        finally:
            os.environ.pop("MAREA_SYSTEMD_USER_DIR", None)
            os.environ.pop("MAREA_SYSTEMCTL_BIN", None)

    def test_streaming_deltas_tag_suppression_room_and_cancel(self) -> None:
        # 1. Incremental delta events + item.updated + item.completed tail + tag suppression + safe '<' math/HTML
        self._make_fake_codex(
            """
import json, sys
sys.stdin.read()
events = [
    {"type": "item.agent_message.delta", "delta": "Hola "},
    {"type": "response.output_text.delta", "delta": "mundo (x < 5 y <algo>).\\n<mar"},
    {"type": "content_part.delta", "text": 'ea_action>{"type":"save_note","title":"Nota","reason":"R","params":{"filename":"stream.md","content":"ok"}}</marea_action>'},
    {"type": "item.agent_message.delta", "delta": "\\n<marea_ca"},
    {"type": "item.agent_message.delta", "delta": 'nvas>{"kind":"summary","title":"Resumen","items":["Uno"]}</marea_canvas>'},
    {"type": "item.completed", "item": {"type": "agent_message", "text": 'Hola mundo (x < 5 y <algo>).\\n<marea_action>{"type":"save_note","title":"Nota","reason":"R","params":{"filename":"stream.md","content":"ok"}}</marea_action>\\n<marea_canvas>{"kind":"summary","title":"Resumen","items":["Uno"]}</marea_canvas>\\nFinal.'}},
]
for ev in events:
    print(json.dumps(ev), flush=True)
"""
        )
        proc = subprocess.run(
            [sys.executable, str(PLUGIN_DIR / "marea_core.py"), "run-turn", "--stdin-json"],
            input=json.dumps({"prompt": "Prueba streaming"}) + "\n",
            text=True,
            capture_output=True,
            check=False,
        )
        self.assertEqual(proc.returncode, 0, proc.stderr + proc.stdout)
        ev_list = [json.loads(line) for line in proc.stdout.strip().splitlines()]
        deltas = [e for e in ev_list if e["type"] == "delta"]
        self.assertGreaterEqual(len(deltas), 3)
        joined_delta = "".join(d["text"] for d in deltas)
        self.assertIn("Hola mundo (x < 5 y <algo>).", joined_delta)
        self.assertIn("Final.", joined_delta)
        self.assertNotIn("<marea_action>", joined_delta)
        self.assertNotIn("<marea_canvas>", joined_delta)
        self.assertNotIn("<mar", joined_delta)
        self.assertNotIn("<marea_ca", joined_delta)
        self.assertEqual(deltas[-1]["accumulatedLength"], len(joined_delta))
        self.assertEqual(deltas[0]["step"], 1)
        self.assertEqual(deltas[0]["roleId"], marea_core.DEFAULT_ROLE_ID)
        done = ev_list[-1]
        self.assertEqual(done["type"], "done")
        self.assertIsNotNone(done["proposedApproval"])
        self.assertEqual(done["assistantMessage"]["canvas"]["kind"], "summary")

        # 2. Honest non-fabrication when codex only emits item.completed
        self._make_fake_codex(
            """
import json, sys
sys.stdin.read()
print(json.dumps({"type": "item.completed", "item": {"type": "agent_message", "text": "Respuesta única sin deltas."}}))
"""
        )
        proc_single = subprocess.run(
            [sys.executable, str(PLUGIN_DIR / "marea_core.py"), "run-turn", "--stdin-json"],
            input=json.dumps({"prompt": "Sin deltas"}) + "\n",
            text=True,
            capture_output=True,
            check=False,
        )
        self.assertEqual(proc_single.returncode, 0, proc_single.stderr + proc_single.stdout)
        single_ev = [json.loads(line) for line in proc_single.stdout.strip().splitlines()]
        self.assertEqual([e for e in single_ev if e["type"] == "delta"], [])
        self.assertEqual(single_ev[-1]["type"], "done")

        # 3. Multi-step run-room deltas via item.updated reset accumulatedLength per step
        self._make_fake_codex(
            """
import json, sys
prompt = sys.stdin.read()
if "[Rol activo: Brújula" in prompt:
    print(json.dumps({"type": "item.updated", "item": {"type": "agent_message", "text": "Paso uno "}}), flush=True)
    print(json.dumps({"type": "item.updated", "item": {"type": "agent_message", "text": "Paso uno completo."}}), flush=True)
    print(json.dumps({"type": "item.completed", "item": {"type": "agent_message", "text": "Paso uno completo."}}), flush=True)
else:
    print(json.dumps({"type": "item.agent_message.delta", "delta": "Síntesis "}), flush=True)
    print(json.dumps({"type": "item.agent_message.delta", "delta": "dos."}), flush=True)
    print(json.dumps({"type": "item.completed", "item": {"type": "agent_message", "text": "Síntesis dos."}}), flush=True)
"""
        )
        room_proc = subprocess.run(
            [sys.executable, str(PLUGIN_DIR / "marea_core.py"), "run-room", "--stdin-json"],
            input=json.dumps({"prompt": "Coordina", "roleIds": ["marea-research", "marea-lead"]}) + "\n",
            text=True,
            capture_output=True,
            check=False,
        )
        self.assertEqual(room_proc.returncode, 0, room_proc.stderr + room_proc.stdout)
        room_ev = [json.loads(line) for line in room_proc.stdout.strip().splitlines()]
        step1_deltas = [e for e in room_ev if e["type"] == "delta" and e["step"] == 1]
        step2_deltas = [e for e in room_ev if e["type"] == "delta" and e["step"] == 2]
        self.assertEqual("".join(d["text"] for d in step1_deltas), "Paso uno completo.")
        self.assertEqual("".join(d["text"] for d in step2_deltas), "Síntesis dos.")
        self.assertEqual(step2_deltas[0]["accumulatedLength"], len("Síntesis "))
        self.assertEqual(room_ev[-1]["type"], "done")

        # 4. Mid-stream SIGTERM cancellation emits cancelled and NEVER emits done
        self._make_fake_codex(
            """
import json, sys, time
sys.stdin.read()
print(json.dumps({"type": "item.agent_message.delta", "delta": "Parcial antes de cancelar"}), flush=True)
time.sleep(10)
"""
        )
        cancel_proc = subprocess.Popen(
            [sys.executable, str(PLUGIN_DIR / "marea_core.py"), "run-turn", "--stdin-json"],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        assert cancel_proc.stdin is not None
        cancel_proc.stdin.write(json.dumps({"prompt": "cancela", "timeoutSec": 30}) + "\n")
        cancel_proc.stdin.flush()
        time.sleep(0.35)
        cancel_proc.send_signal(signal.SIGTERM)
        out, _ = cancel_proc.communicate(timeout=5)
        self.assertEqual(cancel_proc.returncode, 130)
        cancel_ev = [json.loads(line) for line in out.strip().splitlines()]
        self.assertTrue(any(e["type"] == "delta" for e in cancel_ev))
        self.assertEqual(cancel_ev[-1]["type"], "cancelled")
        self.assertFalse(any(e["type"] == "done" for e in cancel_ev))

    def test_fts5_search_sanitization_rebuild_purge_and_wipe(self) -> None:
        # Create session, source, note, routine, turn message, and audit entry
        sess_res = self._run_cli("mutate", {"op": "create_session", "name": "Bitácora C++"})
        self.assertTrue(sess_res["ok"])
        sid = sess_res["snapshot"]["activeSessionId"]

        src_file = self.home / "notas.txt"
        src_file.write_text("Inventario local de servidores y protocolos SSH.", encoding="utf-8")
        src_res = self._run_cli("mutate", {"op": "add_source", "path": str(src_file), "sessionId": sid})
        self.assertTrue(src_res["ok"])

        note_res = self._run_cli(
            "mutate",
            {"op": "save_note_direct", "filename": "arquitectura.md", "content": "Diseño modular con SQLite FTS5 y marea-lead."},
        )
        self.assertTrue(note_res["ok"])

        rtn_res = self._run_cli(
            "mutate",
            {"op": "save_routine", "name": "Revisión diaria", "prompt": "Comprobar pendientes de arquitectura"},
        )
        self.assertTrue(rtn_res["ok"])

        self._make_fake_codex(
            """
import json, sys
sys.stdin.read()
reply = (
    "Analicé el protocolo en [Fuente: notas.txt].\\n"
    '<marea_action>{"type":"save_note","title":"Archivar protocolo","reason":"Guardar hallazgo","params":{"filename":"protocolo.md","content":"Detalle auditado de protocolo"}}</marea_action>'
)
print(json.dumps({"type": "item.completed", "item": {"type": "agent_message", "text": reply}}))
"""
        )
        turn_proc = subprocess.run(
            [sys.executable, str(PLUGIN_DIR / "marea_core.py"), "run-turn", "--stdin-json"],
            input=json.dumps({"sessionId": sid, "prompt": "Resume protocolo"}) + "\n",
            text=True,
            capture_output=True,
            check=False,
        )
        self.assertEqual(turn_proc.returncode, 0, turn_proc.stderr + turn_proc.stdout)
        approval_id = [json.loads(line) for line in turn_proc.stdout.strip().splitlines()][-1]["proposedApproval"]["id"]
        apr_res = self._run_cli("mutate", {"op": "resolve_approval", "approvalId": approval_id, "decision": "approve"})
        self.assertTrue(apr_res["ok"])

        db_path = self.data / "search.sqlite"
        self.assertTrue(db_path.is_file())
        self.assertEqual(stat_mode(db_path), 0o600)
        self.assertFalse((self.data / "search.sqlite-wal").exists())
        self.assertFalse((self.data / "search.sqlite-shm").exists())

        # Empty/whitespace queries return empty hits immediately
        empty_res = self._search_cli("   ")
        self.assertEqual(empty_res, {"ok": True, "query": "", "hits": []})
        stdin_res = self._run_cli("search", {"query": "Bitácora", "limit": 5})
        self.assertTrue(stdin_res["ok"])
        self.assertTrue(any(h["kind"] == "session" for h in stdin_res["hits"]))

        # Special punctuation / FTS operators must never raise OperationalError
        for weird_q in ["notas.txt", "marea-lead", "C++", '"unclosed', "OR", "AND", "*", ":"]:
            q_res = self._search_cli(weird_q)
            self.assertTrue(q_res["ok"], f"Query failed: {weird_q}")
            self.assertIsInstance(q_res["hits"], list)

        # Verify hits across all kinds
        self.assertTrue(any(h["kind"] == "session" for h in self._search_cli("Bitácora")["hits"]))
        self.assertTrue(any(h["kind"] == "source" for h in self._search_cli("Inventario")["hits"]))
        self.assertTrue(any(h["kind"] == "note" for h in self._search_cli("SQLite")["hits"]))
        self.assertTrue(any(h["kind"] == "routine" for h in self._search_cli("pendientes")["hits"]))
        self.assertTrue(any(h["kind"] == "message" for h in self._search_cli("Analicé")["hits"]))
        self.assertTrue(any(h["kind"] == "audit" for h in self._search_cli("Archivar protocolo")["hits"]))

        # Corrupt search.sqlite -> auto-rebuilds transparently
        db_path.write_bytes(b"corrupt-sqlite-header-bytes")
        rebuilt_res = self._search_cli("SQLite")
        self.assertTrue(rebuilt_res["ok"])
        self.assertTrue(any(h["kind"] == "note" and h["id"] == "arquitectura.md" for h in rebuilt_res["hits"]))

        # 0-byte search.sqlite -> auto-rebuilds transparently on search_local_index()
        db_path.write_bytes(b"")
        self.assertEqual(db_path.stat().st_size, 0)
        rebuilt_empty = self._search_cli("SQLite")
        self.assertTrue(rebuilt_empty["ok"])
        self.assertTrue(any(h["kind"] == "note" and h["id"] == "arquitectura.md" for h in rebuilt_empty["hits"]))

        # Valid SQLite DB missing items_fts -> auto-rebuilds transparently on search_local_index()
        db_path.unlink()
        dummy_conn = sqlite3.connect(str(db_path))
        try:
            dummy_conn.execute("CREATE TABLE unrelated (id INTEGER PRIMARY KEY)")
            dummy_conn.commit()
        finally:
            dummy_conn.close()
        rebuilt_missing_fts = self._search_cli("SQLite")
        self.assertTrue(rebuilt_missing_fts["ok"])
        self.assertTrue(any(h["kind"] == "note" and h["id"] == "arquitectura.md" for h in rebuilt_missing_fts["hits"]))

        # Mutation on 0-byte or missing-items_fts search.sqlite rebuilds instead of losing existing items
        db_path.write_bytes(b"")
        extra_note = self._run_cli("mutate", {"op": "save_note_direct", "filename": "extra.md", "content": "Nota adicional"})
        self.assertTrue(extra_note["ok"])
        self.assertTrue(any(h["kind"] == "note" and h["id"] == "arquitectura.md" for h in self._search_cli("SQLite")["hits"]))
        self.assertTrue(any(h["kind"] == "note" and h["id"] == "extra.md" for h in self._search_cli("adicional")["hits"]))

        dummy_conn2 = sqlite3.connect(str(db_path))
        try:
            dummy_conn2.execute("DROP TABLE IF EXISTS items_fts")
            dummy_conn2.execute("CREATE TABLE unrelated2 (id INTEGER PRIMARY KEY)")
            dummy_conn2.commit()
        finally:
            dummy_conn2.close()
        del_extra = self._run_cli("mutate", {"op": "delete_note", "filename": "extra.md"})
        self.assertTrue(del_extra["ok"])
        self.assertTrue(any(h["kind"] == "note" and h["id"] == "arquitectura.md" for h in self._search_cli("SQLite")["hits"]))
        self.assertFalse(any(h["kind"] == "note" and h["id"] == "extra.md" for h in self._search_cli("adicional")["hits"]))

        # Purge on delete_note & delete_session
        del_note = self._run_cli("mutate", {"op": "delete_note", "filename": "arquitectura.md"})
        self.assertTrue(del_note["ok"])
        self.assertFalse(any(h["kind"] == "note" and h["id"] == "arquitectura.md" for h in self._search_cli("SQLite")["hits"]))

        del_sess = self._run_cli("mutate", {"op": "delete_session", "sessionId": sid})
        self.assertTrue(del_sess["ok"])
        self.assertFalse(any(h["sessionId"] == sid and h["kind"] in ("session", "message") for h in self._search_cli("Analicé")["hits"]))

        # wipe_all deletes search.sqlite
        wipe_res = self._run_cli("mutate", {"op": "wipe_all"})
        self.assertTrue(wipe_res["ok"])
        self.assertFalse(db_path.exists())

    def test_save_memory_approval_upsert_rejection_and_traversal_block(self) -> None:
        marea_core.ensure_private_dirs()
        mem_path = self.data / "notes" / "memoria.md"
        mem_path.write_text(
            "# Memoria personal\n\nNotas previas del usuario.\n\n"
            "<!-- marea:key=preferencia_idioma -->\n"
            "- **preferencia_idioma**: Usar inglés.\n\n"
            "Sección inferior intacta.\n",
            encoding="utf-8",
        )

        # 1. Traversal noteFile must be rejected
        self.assertIsNone(
            marea_core.validate_proposed_action(
                {
                    "type": "save_memory",
                    "title": "Traversal",
                    "reason": "Malicioso",
                    "params": {"key": "k", "fact": "v", "noteFile": "../escape.md"},
                }
            )
        )
        self.assertIsNone(
            marea_core.validate_proposed_action(
                {
                    "type": "save_memory",
                    "title": "Abs",
                    "reason": "Malicioso",
                    "params": {"key": "k", "fact": "v", "noteFile": "/etc/passwd"},
                }
            )
        )

        # 2. Valid save_memory proposal enters pending approvals without touching disk until approved
        self._make_fake_codex(
            """
import json, sys
sys.stdin.read()
reply = (
    "Puedo recordar tu preferencia.\\n"
    '<marea_action>{"type":"save_memory","title":"Recordar idioma","reason":"Preferencia explícita","params":{"key":"preferencia_idioma","fact":"Responder siempre en español.","noteFile":"memoria.md"}}</marea_action>'
)
print(json.dumps({"type": "item.completed", "item": {"type": "agent_message", "text": reply}}))
"""
        )
        proc = subprocess.run(
            [sys.executable, str(PLUGIN_DIR / "marea_core.py"), "run-turn", "--stdin-json"],
            input=json.dumps({"prompt": "Recuerda que prefiero español"}) + "\n",
            text=True,
            capture_output=True,
            check=False,
        )
        self.assertEqual(proc.returncode, 0, proc.stderr + proc.stdout)
        done = [json.loads(line) for line in proc.stdout.strip().splitlines()][-1]
        apr = done["proposedApproval"]
        self.assertIsNotNone(apr)
        self.assertEqual(apr["status"], "pending")
        self.assertIn("memoria.md", apr["preview"])
        self.assertIn("preferencia_idioma", apr["preview"])
        # File must NOT be updated before approval
        self.assertIn("Usar inglés.", mem_path.read_text(encoding="utf-8"))

        # 3. Approve -> deterministic upsert preserving surrounding markdown + audit + searchable
        res_ok = self._run_cli("mutate", {"op": "resolve_approval", "approvalId": apr["id"], "decision": "approve"})
        self.assertTrue(res_ok["ok"])
        updated_text = mem_path.read_text(encoding="utf-8")
        self.assertIn("# Memoria personal\n\nNotas previas del usuario.", updated_text)
        self.assertIn("Sección inferior intacta.", updated_text)
        self.assertIn("<!-- marea:key=preferencia_idioma -->\n- **preferencia_idioma**: Responder siempre en español.", updated_text)
        self.assertNotIn("Usar inglés.", updated_text)
        self.assertEqual(res_ok["snapshot"]["audit"][0]["actionType"], "save_memory")
        self.assertEqual(res_ok["snapshot"]["audit"][0]["decision"], "approved")

        hits = self._search_cli("Responder siempre")["hits"]
        self.assertTrue(any(h["kind"] == "note" and h["id"] == "memoria.md" for h in hits))

        # 4. Reject path -> never writes new key to disk
        self._make_fake_codex(
            """
import json, sys
sys.stdin.read()
reply = '<marea_action>{"type":"save_memory","title":"Recordar ciudad","reason":"Dato","params":{"key":"ciudad_base","fact":"Lima","noteFile":"memoria.md"}}</marea_action>'
print(json.dumps({"type": "item.completed", "item": {"type": "agent_message", "text": reply}}))
"""
        )
        proc2 = subprocess.run(
            [sys.executable, str(PLUGIN_DIR / "marea_core.py"), "run-turn", "--stdin-json"],
            input=json.dumps({"prompt": "Recuerda Lima"}) + "\n",
            text=True,
            capture_output=True,
            check=False,
        )
        self.assertEqual(proc2.returncode, 0, proc2.stderr + proc2.stdout)
        apr2 = [json.loads(line) for line in proc2.stdout.strip().splitlines()][-1]["proposedApproval"]
        res_rej = self._run_cli("mutate", {"op": "resolve_approval", "approvalId": apr2["id"], "decision": "reject"})
        self.assertTrue(res_rej["ok"])
        self.assertNotIn("ciudad_base", mem_path.read_text(encoding="utf-8"))
        self.assertEqual(res_rej["snapshot"]["audit"][0]["decision"], "rejected")

    def test_sanitize_note_filename_and_save_memory_long_filename(self) -> None:
        long_sanitized = marea_core.sanitize_note_filename("a" * 90 + ".md")
        self.assertLessEqual(len(long_sanitized), 80)
        self.assertTrue(long_sanitized.endswith(".md"))
        self.assertEqual(long_sanitized, "a" * 77 + ".md")

        long_no_ext = marea_core.sanitize_note_filename("b" * 90)
        self.assertLessEqual(len(long_no_ext), 80)
        self.assertTrue(long_no_ext.endswith(".md"))
        self.assertEqual(long_no_ext, "b" * 77 + ".md")

        trailing_sep = marea_core.sanitize_note_filename("c" * 76 + "-.md")
        self.assertLessEqual(len(trailing_sep), 80)
        self.assertTrue(trailing_sep.endswith(".md"))
        self.assertEqual(trailing_sep, "c" * 76 + ".md")

        long_note_file = "m" * 90 + ".md"
        proposed = marea_core.validate_proposed_action(
            {
                "type": "save_memory",
                "title": "Memoria larga",
                "reason": "Probar límite de nombre",
                "params": {"key": "clave_larga", "fact": "Valor persistido.", "noteFile": long_note_file},
            }
        )
        self.assertIsNotNone(proposed)
        assert proposed is not None
        safe_note_file = proposed["action"]["params"]["noteFile"]
        self.assertLessEqual(len(safe_note_file), 80)
        self.assertTrue(safe_note_file.endswith(".md"))

        self._make_fake_codex(
            f"""
import json, sys
sys.stdin.read()
reply = '<marea_action>' + json.dumps({{"type":"save_memory","title":"Memoria larga","reason":"Prueba","params":{{"key":"clave_larga","fact":"Valor persistido.","noteFile":{long_note_file!r}}}}}) + '</marea_action>'
print(json.dumps({{"type": "item.completed", "item": {{"type": "agent_message", "text": reply}}}}))
"""
        )
        proc = subprocess.run(
            [sys.executable, str(PLUGIN_DIR / "marea_core.py"), "run-turn", "--stdin-json"],
            input=json.dumps({"prompt": "Guarda memoria con nombre largo"}) + "\n",
            text=True,
            capture_output=True,
            check=False,
        )
        self.assertEqual(proc.returncode, 0, proc.stderr + proc.stdout)
        apr = [json.loads(line) for line in proc.stdout.strip().splitlines()][-1]["proposedApproval"]
        self.assertIsNotNone(apr)
        apr_note_file = apr["action"]["params"]["noteFile"]
        self.assertLessEqual(len(apr_note_file), 80)
        self.assertTrue(apr_note_file.endswith(".md"))

        res = self._run_cli("mutate", {"op": "resolve_approval", "approvalId": apr["id"], "decision": "approve"})
        self.assertTrue(res["ok"])
        written_path = self.data / "notes" / apr_note_file
        self.assertTrue(written_path.is_file())
        self.assertIn("Valor persistido.", written_path.read_text(encoding="utf-8"))

    def _setup_configured_codex_models(self, model_ids: list[str], default_model: str = "") -> None:
        codex_home = self.home / ".codex"
        codex_home.mkdir(parents=True, exist_ok=True)
        (codex_home / "auth.json").write_text('{"access_token":"test"}\n', encoding="utf-8")
        if default_model:
            (codex_home / "config.toml").write_text(f'model = "{default_model}"\n', encoding="utf-8")
        cache = {
            "models": [
                {
                    "slug": mid,
                    "display_name": mid.upper(),
                    "visibility": "list",
                    "supported_in_api": True,
                    "supported_reasoning_levels": [{"effort": "low"}, {"effort": "medium"}, {"effort": "high"}],
                }
                for mid in model_ids
            ]
        }
        (codex_home / "models_cache.json").write_text(json.dumps(cache), encoding="utf-8")

    def test_routine_schema_backward_compatibility_and_history_normalization(self) -> None:
        marea_core.ensure_private_dirs()
        legacy_state = marea_core.default_state()
        legacy_state["routines"] = [
            {
                "id": "rtn-legacy1",
                "name": "Rutina heredada",
                "prompt": "Resumir notas",
                "roleId": marea_core.DEFAULT_ROLE_ID,
                "sourceIds": [],
                "scheduleKind": "manual",
                "scheduleValue": "",
                "enabled": False,
                "lastRunAt": "2026-12-01T09:00:00+00:00",
                "lastStatus": "ok",
                "lastSummary": "Todo bien",
                "lastSessionId": "sess-old",
            }
        ]
        marea_core.state_file_path().write_text(json.dumps(legacy_state), encoding="utf-8")

        snap = self._run_cli("snapshot")
        self.assertEqual(len(snap["routines"]), 1)
        rtn = snap["routines"][0]
        self.assertEqual(rtn["model"], "")
        self.assertEqual(rtn["history"], [])

        # Direct normalization caps history at 20, sanitizes status, and truncates long summary/model
        raw_many = dict(legacy_state)
        raw_many["routines"] = [
            {
                **legacy_state["routines"][0],
                "model": "m" * 100,
                "history": [
                    "not-a-dict",
                    *[
                        {
                            "id": f"run-{i:02d}",
                            "ranAt": f"2026-12-01T09:{i:02d}:00+00:00",
                            "status": "unknown" if i == 0 else "ok",
                            "summary": "x" * 300,
                            "model": "y" * 100,
                            "sessionId": f"s-{i}",
                        }
                        for i in range(25)
                    ],
                ],
            }
        ]
        norm_state, _ = marea_core.normalize_state(raw_many)
        norm_rtn = norm_state["routines"][0]
        self.assertEqual(len(norm_rtn["model"]), 80)
        self.assertEqual(len(norm_rtn["history"]), 20)
        self.assertEqual(norm_rtn["history"][0]["id"], "run-00")
        self.assertEqual(norm_rtn["history"][0]["status"], "error")
        self.assertEqual(len(norm_rtn["history"][0]["summary"]), 240)
        self.assertEqual(len(norm_rtn["history"][0]["model"]), 80)
        self.assertEqual(norm_rtn["history"][-1]["id"], "run-19")

    def test_save_routine_model_validation_sources_and_history_preservation(self) -> None:
        self._make_fake_codex('import json, sys\nsys.stdin.read()\nprint(json.dumps({"type":"item.completed","item":{"type":"agent_message","text":"Resultado rutina"}}))\n')
        self._setup_configured_codex_models(["gpt-5.4", "gpt-5.4-mini"], default_model="gpt-5.4")

        src1 = self.home / "fuente1.txt"
        src2 = self.home / "fuente2.txt"
        src1.write_text("Uno", encoding="utf-8")
        src2.write_text("Dos", encoding="utf-8")
        res_s1 = self._run_cli("mutate", {"op": "add_source", "path": str(src1)})
        res_s2 = self._run_cli("mutate", {"op": "add_source", "path": str(src2)})
        self.assertTrue(res_s1["ok"])
        self.assertTrue(res_s2["ok"])
        src1_id = res_s1["snapshot"]["sources"][0]["id"]
        src2_id = res_s2["snapshot"]["sources"][1]["id"]

        # Unconfigured model must be rejected cleanly on creation
        bad_create = self._run_cli(
            "mutate",
            {
                "op": "save_routine",
                "name": "Inválida",
                "prompt": "No debe guardarse",
                "model": "modelo-inventado",
                "sourceIds": [src1_id],
            },
        )
        self.assertFalse(bad_create["ok"])
        self.assertEqual(bad_create["message"], "El modelo «modelo-inventado» no está configurado en Codex.")
        self.assertEqual(bad_create["snapshot"]["routines"], [])

        # Valid creation with configured model & sourceIds (ignoring invalid source ids)
        created = self._run_cli(
            "mutate",
            {
                "op": "save_routine",
                "name": "Resumen mañana",
                "prompt": "Resume fuente1",
                "roleId": "marea-research",
                "model": "gpt-5.4-mini",
                "sourceIds": [src1_id, "src-inexistente"],
                "scheduleKind": "daily_hhmm",
                "scheduleValue": "08:30",
            },
        )
        self.assertTrue(created["ok"])
        rtn = created["snapshot"]["routines"][0]
        rid = rtn["id"]
        self.assertEqual(rtn["model"], "gpt-5.4-mini")
        self.assertEqual(rtn["sourceIds"], [src1_id])
        self.assertEqual(rtn["history"], [])

        # Run once so history & last* fields are populated
        run_proc = subprocess.run(
            [sys.executable, str(PLUGIN_DIR / "marea_core.py"), "run-routine", "--routine-id", rid],
            text=True,
            capture_output=True,
            check=False,
        )
        self.assertEqual(run_proc.returncode, 0, run_proc.stderr + run_proc.stdout)
        done = [json.loads(line) for line in run_proc.stdout.strip().splitlines()][-1]
        ran_rtn = done["snapshot"]["routines"][0]
        self.assertEqual(len(ran_rtn["history"]), 1)
        prev_history = ran_rtn["history"]
        prev_last_run = ran_rtn["lastRunAt"]
        prev_last_status = ran_rtn["lastStatus"]
        prev_last_summary = ran_rtn["lastSummary"]
        prev_last_sid = ran_rtn["lastSessionId"]

        # Reject unconfigured model on edit without mutating stored routine
        bad_edit = self._run_cli(
            "mutate",
            {
                "op": "save_routine",
                "id": rid,
                "name": "Cambio fallido",
                "prompt": "Otro prompt",
                "model": "no-existe",
            },
        )
        self.assertFalse(bad_edit["ok"])
        self.assertEqual(bad_edit["message"], "El modelo «no-existe» no está configurado en Codex.")
        self.assertEqual(bad_edit["snapshot"]["routines"][0]["name"], "Resumen mañana")
        self.assertEqual(bad_edit["snapshot"]["routines"][0]["model"], "gpt-5.4-mini")

        # Valid edit preserves history and last* metadata while updating model & sourceIds
        edited = self._run_cli(
            "mutate",
            {
                "op": "save_routine",
                "id": rid,
                "name": "Resumen tarde",
                "prompt": "Resume fuente2",
                "roleId": "marea-writer",
                "model": "gpt-5.4",
                "sourceIds": [src2_id],
                "scheduleKind": "interval_hours",
                "scheduleValue": "4",
            },
        )
        self.assertTrue(edited["ok"])
        upd_rtn = edited["snapshot"]["routines"][0]
        self.assertEqual(upd_rtn["name"], "Resumen tarde")
        self.assertEqual(upd_rtn["prompt"], "Resume fuente2")
        self.assertEqual(upd_rtn["roleId"], "marea-writer")
        self.assertEqual(upd_rtn["model"], "gpt-5.4")
        self.assertEqual(upd_rtn["sourceIds"], [src2_id])
        self.assertEqual(upd_rtn["scheduleKind"], "interval_hours")
        self.assertEqual(upd_rtn["scheduleValue"], "4")
        self.assertEqual(upd_rtn["history"], prev_history)
        self.assertEqual(upd_rtn["lastRunAt"], prev_last_run)
        self.assertEqual(upd_rtn["lastStatus"], prev_last_status)
        self.assertEqual(upd_rtn["lastSummary"], prev_last_summary)
        self.assertEqual(upd_rtn["lastSessionId"], prev_last_sid)

    def test_run_routine_model_override_history_outcomes_and_cap(self) -> None:
        self._make_fake_codex(
            """
import json, sys
assert "-m" in sys.argv, f"missing -m in {sys.argv}"
idx = sys.argv.index("-m")
assert sys.argv[idx + 1] == "gpt-5.4-mini", f"expected gpt-5.4-mini, got {sys.argv[idx + 1]}"
sys.stdin.read()
print(json.dumps({"type": "item.completed", "item": {"type": "agent_message", "text": "Ejecución correcta con override"}}))
"""
        )
        self._setup_configured_codex_models(["gpt-5.4", "gpt-5.4-mini"], default_model="gpt-5.4")

        role_res = self._run_cli(
            "mutate",
            {
                "op": "save_role",
                "name": "Especialista",
                "title": "Revisión",
                "instructions": "Analiza todo.",
                "model": "gpt-5.4",
            },
        )
        self.assertTrue(role_res["ok"])
        role_id = next(r["id"] for r in role_res["snapshot"]["roles"] if r["name"] == "Especialista")

        rtn_res = self._run_cli(
            "mutate",
            {
                "op": "save_routine",
                "name": "Chequeo",
                "prompt": "Revisa estado",
                "roleId": role_id,
                "model": "gpt-5.4-mini",
            },
        )
        self.assertTrue(rtn_res["ok"])
        rid = rtn_res["snapshot"]["routines"][0]["id"]

        # 1. ok outcome passes routine model overriding role model and records history + FTS5
        ok_proc = subprocess.run(
            [sys.executable, str(PLUGIN_DIR / "marea_core.py"), "run-routine", "--routine-id", rid],
            text=True,
            capture_output=True,
            check=False,
        )
        self.assertEqual(ok_proc.returncode, 0, ok_proc.stderr + ok_proc.stdout)
        ok_done = [json.loads(line) for line in ok_proc.stdout.strip().splitlines()][-1]
        h_ok = ok_done["snapshot"]["routines"][0]["history"]
        self.assertEqual(len(h_ok), 1)
        self.assertTrue(h_ok[0]["id"].startswith("run-"))
        self.assertEqual(h_ok[0]["status"], "ok")
        self.assertEqual(h_ok[0]["model"], "gpt-5.4-mini")
        self.assertIn("Ejecución correcta con override", h_ok[0]["summary"])
        self.assertTrue(h_ok[0]["ranAt"])
        self.assertTrue(h_ok[0]["sessionId"])
        fts_hits = self._search_cli("override")["hits"]
        self.assertTrue(any(h["kind"] == "routine" and h["id"] == rid for h in fts_hits))

        # 2. error outcome prepends error entry to history
        self._make_fake_codex(
            """
import json, sys
sys.stdin.read()
print(json.dumps({"type": "error", "message": "Fallo en rutina"}))
sys.exit(1)
"""
        )
        err_proc = subprocess.run(
            [sys.executable, str(PLUGIN_DIR / "marea_core.py"), "run-routine", "--routine-id", rid],
            text=True,
            capture_output=True,
            check=False,
        )
        self.assertEqual(err_proc.returncode, 1)
        err_ev = [json.loads(line) for line in err_proc.stdout.strip().splitlines()][-1]
        self.assertEqual(err_ev["type"], "error")
        h_err = err_ev["snapshot"]["routines"][0]["history"]
        self.assertEqual(len(h_err), 2)
        self.assertEqual(h_err[0]["status"], "error")
        self.assertEqual(h_err[0]["model"], "gpt-5.4-mini")
        self.assertIn("Fallo en rutina", h_err[0]["summary"])
        self.assertEqual(h_err[1]["status"], "ok")

        # 3. cancelled outcome prepends cancelled entry to history
        self._make_fake_codex("import sys, time\nsys.stdin.read()\ntime.sleep(10)\n")
        c_proc = subprocess.Popen(
            [sys.executable, str(PLUGIN_DIR / "marea_core.py"), "run-routine", "--routine-id", rid],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        time.sleep(0.35)
        c_proc.send_signal(signal.SIGTERM)
        c_out, _ = c_proc.communicate(timeout=5)
        self.assertEqual(c_proc.returncode, 130)
        c_ev = [json.loads(line) for line in c_out.strip().splitlines()][-1]
        self.assertEqual(c_ev["type"], "cancelled")
        h_can = c_ev["snapshot"]["routines"][0]["history"]
        self.assertEqual(len(h_can), 3)
        self.assertEqual(h_can[0]["status"], "cancelled")
        self.assertEqual(h_can[0]["model"], "gpt-5.4-mini")

        # 4. runtime_unavailable outcome prepends error entry to history
        auth_file = self.home / ".codex" / "auth.json"
        auth_file.unlink()
        os.environ.pop("MAREA_ALLOW_FAKE_CODEX", None)
        try:
            unavail_proc = subprocess.run(
                [sys.executable, str(PLUGIN_DIR / "marea_core.py"), "run-routine", "--routine-id", rid],
                text=True,
                capture_output=True,
                check=False,
            )
            self.assertEqual(unavail_proc.returncode, 1)
            unavail_ev = [json.loads(line) for line in unavail_proc.stdout.strip().splitlines()][-1]
            self.assertEqual(unavail_ev["code"], "runtime_unavailable")
            h_unavail = unavail_ev["snapshot"]["routines"][0]["history"]
            self.assertEqual(len(h_unavail), 4)
            self.assertEqual(h_unavail[0]["status"], "error")
            self.assertIn("Codex no tiene sesión activa", h_unavail[0]["summary"])
            self.assertEqual(h_unavail[0]["sessionId"], "")
        finally:
            os.environ["MAREA_ALLOW_FAKE_CODEX"] = "1"
            auth_file.write_text('{"access_token":"test"}\n', encoding="utf-8")

        # 5. History is capped at 20 entries (newest first)
        counter_file = self.root / "counter.txt"
        counter_file.write_text("0", encoding="utf-8")
        self._make_fake_codex(
            f"""
import json, pathlib, sys
sys.stdin.read()
p = pathlib.Path({str(counter_file)!r})
n = int(p.read_text(encoding="utf-8")) + 1
p.write_text(str(n), encoding="utf-8")
print(json.dumps({{"type": "item.completed", "item": {{"type": "agent_message", "text": f"Corrida número {{n}}"}}}}))
"""
        )
        last_snap = None
        for _ in range(18):
            p = subprocess.run(
                [sys.executable, str(PLUGIN_DIR / "marea_core.py"), "run-routine", "--routine-id", rid],
                text=True,
                capture_output=True,
                check=False,
            )
            self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
            last_snap = [json.loads(line) for line in p.stdout.strip().splitlines()][-1]["snapshot"]
        assert last_snap is not None
        final_history = last_snap["routines"][0]["history"]
        self.assertEqual(len(final_history), 20)
        self.assertIn("Corrida número 18", final_history[0]["summary"])
        self.assertIn("Corrida número 1", final_history[17]["summary"])
        self.assertEqual(final_history[18]["status"], "error")
        self.assertEqual(final_history[19]["status"], "cancelled")

    def test_nook_widgets_and_todos_persistence_and_validation(self) -> None:
        snap = self._run_cli("snapshot")
        self.assertEqual(snap["nookWidgets"], ["media", "calendar", "mirror"])
        self.assertEqual(snap["todos"], [])

        # Invalid/empty widget list rejected cleanly
        bad_w = self._run_cli("mutate", {"op": "set_nook_widgets", "widgets": ["invalid", ""]})
        self.assertFalse(bad_w["ok"])
        self.assertEqual(bad_w["snapshot"]["nookWidgets"], ["media", "calendar", "mirror"])

        # Custom widget order + deduplication + unknown filtering
        set_w = self._run_cli(
            "mutate",
            {"op": "set_nook_widgets", "widgets": ["calendar", "focus", "calendar", "bogus", "reminders"]},
        )
        self.assertTrue(set_w["ok"])
        self.assertEqual(set_w["snapshot"]["nookWidgets"], ["calendar", "focus", "reminders"])

        # Todos CRUD: add (with priority & dueDate), toggle, delete, clear_done
        add1 = self._run_cli("mutate", {"op": "add_todo", "text": "Revisar animaciones", "priority": "high", "dueDate": "2026-12-17"})
        self.assertTrue(add1["ok"])
        add2 = self._run_cli("mutate", {"op": "add_todo", "text": "Probar widgets", "priority": "invalid", "dueDate": "bad-date"})
        self.assertTrue(add2["ok"])
        todos = add2["snapshot"]["todos"]
        self.assertEqual(len(todos), 2)
        self.assertEqual(todos[0]["text"], "Probar widgets")
        self.assertEqual(todos[0]["priority"], "normal")
        self.assertEqual(todos[0]["dueDate"], "")
        self.assertEqual(todos[1]["priority"], "high")
        self.assertEqual(todos[1]["dueDate"], "2026-12-17")

        tog = self._run_cli("mutate", {"op": "toggle_todo", "todoId": todos[0]["id"]})
        self.assertTrue(tog["ok"])
        self.assertTrue(tog["snapshot"]["todos"][0]["done"])

        clr = self._run_cli("mutate", {"op": "clear_done_todos"})
        self.assertTrue(clr["ok"])
        self.assertEqual(len(clr["snapshot"]["todos"]), 1)
        self.assertEqual(clr["snapshot"]["todos"][0]["text"], "Revisar animaciones")

        # Reset widgets and wipe_all
        rst = self._run_cli("mutate", {"op": "set_nook_widgets", "reset": True})
        self.assertTrue(rst["ok"])
        self.assertEqual(rst["snapshot"]["nookWidgets"], ["media", "calendar", "mirror"])

        wiped = self._run_cli("mutate", {"op": "wipe_all"})
        self.assertTrue(wiped["ok"])
        self.assertEqual(wiped["snapshot"]["todos"], [])
        self.assertEqual(wiped["snapshot"]["nookWidgets"], ["media", "calendar", "mirror"])

    def test_unified_conversations_folder_codex_reference_and_attach_without_copy(self) -> None:
        self._make_fake_codex(
            """
import json, sys
sys.stdin.read()
print(json.dumps({"type": "item.completed", "item": {"type": "agent_message", "text": "Plan inicial revisado."}}))
"""
        )
        snap_init = self._run_cli("snapshot")
        sid0 = snap_init["activeSessionId"]
        turn_proc = subprocess.run(
            [sys.executable, str(PLUGIN_DIR / "marea_core.py"), "run-turn", "--stdin-json"],
            input=json.dumps({"prompt": "Resume el plan inicial", "sessionId": sid0}) + "\n",
            text=True, capture_output=True, check=True,
        )
        turn = [json.loads(line) for line in turn_proc.stdout.strip().splitlines()][-1]
        self.assertEqual(turn["type"], "done")
        conv_dir = Path(turn["snapshot"]["conversationsDir"])
        conv_file = conv_dir / f"{sid0}.md"
        self.assertTrue(conv_file.is_file())
        self.assertIn("Resume el plan inicial", conv_file.read_text(encoding="utf-8"))

        # Opt-in Codex session discovery scans by reference without copying .jsonl into data dir
        codex_sess_dir = Path(self.home) / ".codex/sessions/2026/12/17"
        codex_sess_dir.mkdir(parents=True, exist_ok=True)
        jsonl_path = codex_sess_dir / "rollout-demo-123.jsonl"
        jsonl_path.write_text(
            "\n".join([
                json.dumps({"type": "session_meta", "payload": {"id": "codex-demo-123", "cwd": "/home/demo/proj"}}),
                json.dumps({"type": "event_msg", "payload": {"type": "user_message", "message": "Investiga el rendimiento del notch"}}),
                json.dumps({"type": "event_msg", "payload": {"type": "agent_message", "message": "Detectamos 2 cuellos de botella en layout."}}),
            ]) + "\n",
            encoding="utf-8",
        )
        # Default: disabled -> no codex origin sessions indexed
        snap0 = self._run_cli("snapshot")
        self.assertFalse(any(c.get("origin") == "codex" for c in snap0["agentConversations"]))

        # Enable Codex indexing -> listed by reference, zero copy into marea data dir
        en = self._run_cli("mutate", {"op": "set_codex_context_indexing", "enabled": True})
        self.assertTrue(en["ok"])
        codex_convs = [c for c in en["snapshot"]["agentConversations"] if c.get("origin") == "codex"]
        self.assertEqual(len(codex_convs), 1)
        self.assertEqual(Path(codex_convs[0]["path"]), jsonl_path)
        self.assertFalse((conv_dir / jsonl_path.name).exists())

        # Create session 2 and attach the Codex conversation as accumulated context
        s2 = self._run_cli("mutate", {"op": "create_session", "name": "Revisión 2"})
        s2_id = s2["snapshot"]["activeSessionId"]
        att = self._run_cli("mutate", {
            "op": "attach_conversation",
            "sessionId": s2_id,
            "conversationId": codex_convs[0]["id"],
            "origin": "codex",
            "title": codex_convs[0]["title"],
            "path": codex_convs[0]["path"],
        })
        self.assertTrue(att["ok"])
        s2_after = next(s for s in att["snapshot"]["sessions"] if s["id"] == s2_id)
        self.assertEqual(len(s2_after["attachedConversationRefs"]), 1)

        bundle = subprocess.run(
            [sys.executable, str(PLUGIN_DIR / "marea_core.py"), "context-bundle", "--session-id", s2_id],
            text=True, capture_output=True, check=True,
        )
        bundle_data = json.loads(bundle.stdout)
        self.assertIn("cuellos de botella", bundle_data["contextBlock"])
        self.assertIn("conversacion", bundle_data["contextBlock"].lower())

        # Detach + wipe_all cleans Marea conversations dir
        det = self._run_cli("mutate", {"op": "detach_conversation", "sessionId": s2_id, "conversationId": codex_convs[0]["id"]})
        self.assertTrue(det["ok"])
        s2_det = next(s for s in det["snapshot"]["sessions"] if s["id"] == s2_id)
        self.assertEqual(len(s2_det["attachedConversationRefs"]), 0)
        wiped = self._run_cli("mutate", {"op": "wipe_all"})
        self.assertTrue(wiped["ok"])
        self.assertFalse(conv_file.exists())

    def _build_minimal_jpeg_with_exif(self, path: Path) -> None:
        import struct
        # Minimal TIFF IFD0 + ExifIFD with Model="MareaCam" & DateTimeOriginal="2026:12:17 09:30:00"
        tiff_body = bytearray()
        def _pack_ifd(entries: list[tuple[int, int, bytes]]) -> tuple[bytes, bytes]:
            # Build relative after header when fixed size known
            return b"", b""
        # Construct deterministic little-endian TIFF header + IFD0 (1 tag: Model 0x0110) + ExifIFD (1 tag: DateTimeOriginal 0x9003)
        model_val = b"MareaCam\x00"
        dt_val = b"2026:12:17 09:30:00\x00"
        # Header (8 bytes) -> IFD0 at 8: count=2 (Model 0x0110, ExifOffset 0x8769) => 2 + 24 + 4 = 30 bytes -> ends at 38
        model_off = 38
        exif_ifd_off = model_off + len(model_val)  # 47
        # ExifIFD at 47: count=1 (DateTimeOriginal 0x9003) => 2 + 12 + 4 = 18 bytes -> ends at 65
        dt_off = exif_ifd_off + 18  # 65
        tiff = bytearray(b"II" + struct.pack("<HI", 42, 8))
        tiff += struct.pack("<H", 2)
        tiff += struct.pack("<HHII", 0x0110, 2, len(model_val), model_off)
        tiff += struct.pack("<HHII", 0x8769, 4, 1, exif_ifd_off)
        tiff += struct.pack("<I", 0)
        tiff += model_val
        tiff += struct.pack("<H", 1)
        tiff += struct.pack("<HHII", 0x9003, 2, len(dt_val), dt_off)
        tiff += struct.pack("<I", 0)
        tiff += dt_val
        app1_payload = b"Exif\x00\x00" + bytes(tiff)
        jpeg = b"\xff\xd8\xff\xe1" + struct.pack(">H", len(app1_payload) + 2) + app1_payload + b"\xff\xd9"
        path.write_bytes(jpeg)

    def test_connectors_ics_vcf_exif_fts5_and_knowledge_graph(self) -> None:
        ics_path = Path(self.home) / "agenda.ics"
        ics_path.write_text(
            "BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nUID:ev-1\r\nSUMMARY:Reunión Marea\r\n"
            "DTSTART:20261217T103000Z\r\nLOCATION:Sala Norte\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n",
            encoding="utf-8",
        )
        vcf_path = Path(self.home) / "contactos.vcf"
        vcf_path.write_text(
            "BEGIN:VCARD\r\nFN:Laura Gómez\r\nTEL;TYPE=CELL:+34 600 111 222\r\n"
            "EMAIL:laura@ejemplo.local\r\nORG:Marea Lab\r\nEND:VCARD\r\n",
            encoding="utf-8",
        )
        photos_dir = Path(self.home) / "fotos"
        photos_dir.mkdir(exist_ok=True)
        self._build_minimal_jpeg_with_exif(photos_dir / "recuerdo.jpg")

        # Unsafe http:// CalDAV rejected cleanly
        bad_cal = self._run_cli("mutate", {
            "op": "configure_calendar", "enabled": True,
            "localIcsPaths": [str(ics_path)], "caldavUrl": "http://insecure.local/cal",
        })
        self.assertFalse(bad_cal["ok"])

        cal_cfg = self._run_cli("mutate", {"op": "configure_calendar", "enabled": True, "localIcsPaths": [str(ics_path)]})
        self.assertTrue(cal_cfg["ok"])
        cal_res = self._run_cli("mutate", {"op": "sync_calendar"})
        self.assertTrue(cal_res["ok"])
        self.assertEqual(len(cal_res["snapshot"]["connectors"]["calendar"]["events"]), 1)
        self.assertEqual(cal_res["snapshot"]["connectors"]["calendar"]["events"][0]["title"], "Reunión Marea")

        con_cfg = self._run_cli("mutate", {"op": "configure_contacts", "enabled": True, "localVcfPaths": [str(vcf_path)]})
        self.assertTrue(con_cfg["ok"])
        con_res = self._run_cli("mutate", {"op": "sync_contacts"})
        self.assertTrue(con_res["ok"])
        self.assertEqual(con_res["snapshot"]["connectors"]["contacts"]["items"][0]["name"], "Laura Gómez")

        pho_res = self._run_cli("mutate", {"op": "configure_photos", "enabled": True, "folders": [str(photos_dir)]})
        self.assertTrue(pho_res["ok"])
        photo_items = pho_res["snapshot"]["connectors"]["photos"]["items"]
        self.assertEqual(len(photo_items), 1)
        self.assertEqual(photo_items[0]["takenAt"], "2026-12-17")
        self.assertEqual(photo_items[0]["camera"], "MareaCam")

        # FTS5 indexes all three connectors!
        self.assertTrue(any(h["kind"] == "contact" for h in self._search_cli("Laura")["hits"]))
        self.assertTrue(any(h["kind"] == "calendar_event" for h in self._search_cli("Reunión")["hits"]))
        self.assertTrue(any(h["kind"] == "photo" for h in self._search_cli("MareaCam")["hits"]))

        # Knowledge graph links sessions, connectors, roles, notes, sources
        graph = self._run_cli("graph")
        node_kinds = {n["kind"] for n in graph["nodes"]}
        self.assertIn("session", node_kinds)
        self.assertIn("role", node_kinds)
        self.assertIn("connector", node_kinds)
        self.assertTrue(len(graph["edges"]) > 0)

        eco = self._run_cli("mutate", {"op": "set_ecosystem", "ecosystem": "apple"})
        self.assertTrue(eco["ok"])
        self.assertEqual(eco["snapshot"]["connectors"]["ecosystem"], "apple")

    def test_dashboard_widgets_calendar_events_todo_due_date_and_tray_batch(self) -> None:
        # Dashboard widgets customization + reset
        dw = self._run_cli("mutate", {
            "op": "set_dashboard_widgets",
            "widgets": [{"id": "tray", "span": 2}, {"id": "ai", "span": 1}],
        })
        self.assertTrue(dw["ok"])
        self.assertEqual(dw["snapshot"]["dashboardWidgets"], [{"id": "tray", "span": 2}, {"id": "ai", "span": 1}])
        dw_rst = self._run_cli("mutate", {"op": "set_dashboard_widgets", "reset": True})
        self.assertTrue(dw_rst["ok"])
        self.assertEqual(len(dw_rst["snapshot"]["dashboardWidgets"]), 5)

        # Calendar local event add -> move -> delete + todo dueDate assignment
        ev_add = self._run_cli("mutate", {
            "op": "add_calendar_event",
            "title": "Revisión diseño",
            "date": "2026-12-18",
            "time": "10:30",
            "durationMin": 45,
            "location": "Studio",
        })
        self.assertTrue(ev_add["ok"])
        evs = ev_add["snapshot"]["connectors"]["calendar"]["events"]
        self.assertEqual(len(evs), 1)
        ev_id = evs[0]["id"]
        ev_mv = self._run_cli("mutate", {"op": "move_calendar_event", "eventId": ev_id, "date": "2026-12-19", "time": "14:00"})
        self.assertTrue(ev_mv["ok"])
        self.assertEqual(ev_mv["snapshot"]["connectors"]["calendar"]["events"][0]["date"], "2026-12-19")
        self.assertEqual(ev_mv["snapshot"]["connectors"]["calendar"]["events"][0]["time"], "14:00")
        ev_del = self._run_cli("mutate", {"op": "delete_calendar_event", "eventId": ev_id})
        self.assertTrue(ev_del["ok"])
        self.assertEqual(len(ev_del["snapshot"]["connectors"]["calendar"]["events"]), 0)

        td = self._run_cli("mutate", {"op": "add_todo", "text": "Mover al viernes"})
        tid = td["snapshot"]["todos"][0]["id"]
        td_mv = self._run_cli("mutate", {"op": "set_todo_due_date", "todoId": tid, "dueDate": "2026-12-19"})
        self.assertTrue(td_mv["ok"])
        self.assertEqual(td_mv["snapshot"]["todos"][0]["dueDate"], "2026-12-19")

        # Tray batch removal (for whole-folder drag-out auto-clean)
        t1 = self._run_cli("mutate", {"op": "add_tray_snippet", "text": "Uno"})
        t2 = self._run_cli("mutate", {"op": "add_tray_snippet", "text": "Dos"})
        ids = [x["id"] for x in t2["snapshot"]["tray"]]
        self.assertEqual(len(ids), 2)
        rm_b = self._run_cli("mutate", {"op": "remove_tray_batch", "trayIds": ids})
        self.assertTrue(rm_b["ok"])
        self.assertEqual(len(rm_b["snapshot"]["tray"]), 0)

    def test_personal_os_pillars_habits_pomodoro_finance_health_and_delta_backup(self) -> None:
        # 3-pillar task creation + persistence
        td = self._run_cli("mutate", {"op": "add_todo", "text": "Estudiar arquitectura", "pillar": "work", "dueDate": "2026-12-18"})
        self.assertTrue(td["ok"])
        self.assertEqual(td["snapshot"]["todos"][0]["pillar"], "work")

        # Habit dot tracker add + toggle day + delete
        hb = self._run_cli("mutate", {"op": "add_habit", "name": "Meditar 10m", "pillar": "personal", "color": "#4f8cff"})
        self.assertTrue(hb["ok"])
        hid = hb["snapshot"]["habits"][-1]["id"]
        tg = self._run_cli("mutate", {"op": "toggle_habit_day", "habitId": hid, "date": "2026-12-17"})
        self.assertTrue(tg["ok"])
        target_h = next(h for h in tg["snapshot"]["habits"] if h["id"] == hid)
        self.assertIn("2026-12-17", target_h["daysCompleted"])

        # Pomodoro logging
        pm = self._run_cli("mutate", {"op": "log_pomodoro", "minutes": 25, "label": "Deep work"})
        self.assertTrue(pm["ok"])
        self.assertEqual(pm["snapshot"]["pomodoro"]["sessions"][0]["minutes"], 25)

        # Finance ledger + asset monitor
        fe = self._run_cli("mutate", {"op": "add_finance_entry", "kind": "income", "title": "Proyecto freelance", "amount": 450.5, "category": "Trabajo"})
        self.assertTrue(fe["ok"])
        self.assertEqual(fe["snapshot"]["finance"]["entries"][0]["amount"], 450.5)
        fa = self._run_cli("mutate", {"op": "upsert_finance_asset", "symbol": "BTC", "name": "Bitcoin", "amount": 0.05, "unitPrice": 90000})
        self.assertTrue(fa["ok"])
        self.assertEqual(fa["snapshot"]["finance"]["watchlist"][0]["symbol"], "BTC")

        # Health daily metrics
        hl = self._run_cli("mutate", {"op": "log_health_day", "date": "2026-12-17", "sleepHours": 7.5, "steps": 8400, "heartRate": 64, "mood": "Enérgico"})
        self.assertTrue(hl["ok"])
        self.assertEqual(hl["snapshot"]["health"]["entries"][0]["steps"], 8400)

        # Incremental Delta Backup: first snapshot copies modified files; second skips unchanged!
        bk1 = self._run_cli("mutate", {"op": "export_delta_backup"})
        self.assertTrue(bk1["ok"])
        self.assertGreaterEqual(bk1["snapshot"]["backups"]["history"][0]["copied"], 1)
        bk2 = self._run_cli("mutate", {"op": "export_delta_backup"})
        self.assertTrue(bk2["ok"])
        self.assertGreaterEqual(bk2["snapshot"]["backups"]["history"][0]["unchanged"], 1)
        self.assertEqual(bk2["snapshot"]["backups"]["history"][0]["copied"], 0)

    def test_kurove_multi_runtime_parallel_orchestration_and_os_actions(self) -> None:
        (self.home / ".codex").mkdir(parents=True, exist_ok=True)
        (self.home / ".codex/auth.json").write_text("{}", encoding="utf-8")
        fake_codex = self.root / "codex-orch"
        fake_codex.write_text(
            "#!/usr/bin/env python3\n"
            "import json, sys\n"
            "p = sys.stdin.read()\n"
            "if '<kurove_plan>' in p:\n"
            "    msg = '<kurove_plan>[{\"roleId\":\"marea-research\",\"task\":\"Analiza riesgos\"},{\"roleId\":\"marea-writer\",\"task\":\"Redacta resumen\"}]</kurove_plan>'\n"
            "elif '<reportes_subagentes>' in p:\n"
            "    msg = 'Síntesis maestra lista.\\n<marea_action>{\"type\":\"add_todo\",\"title\":\"Crear pendiente\",\"reason\":\"Plan\",\"params\":{\"text\":\"Revisar arquitectura\",\"pillar\":\"work\",\"dueDate\":\"2026-12-20\",\"priority\":\"high\"}}</marea_action>'\n"
            "else:\n"
            "    msg = 'Aporte especializado de subagente.'\n"
            "print(json.dumps({'type': 'item.completed', 'item': {'type': 'agent_message', 'text': msg}}))\n",
            encoding="utf-8",
        )
        fake_codex.chmod(0o755)
        fake_claude = self.root / "claude-fake"
        fake_claude.write_text(
            "#!/usr/bin/env python3\n"
            "import json, sys\n"
            "_ = sys.stdin.read()\n"
            "print(json.dumps({'type': 'stream_event', 'event': {'type': 'content_block_delta', 'delta': {'type': 'text_delta', 'text': 'Análisis Claude.'}}}))\n"
            "print(json.dumps({'type': 'result', 'is_error': False, 'result': 'Análisis Claude.'}))\n",
            encoding="utf-8",
        )
        fake_claude.chmod(0o755)
        (self.home / ".claude.json").write_text("{}", encoding="utf-8")

        old_codex = os.environ.get("MAREA_CODEX_BIN")
        old_claude = os.environ.get("MAREA_CLAUDE_BIN")
        os.environ["MAREA_CODEX_BIN"] = str(fake_codex)
        os.environ["MAREA_CLAUDE_BIN"] = str(fake_claude)
        try:
            snap = self._run_cli("snapshot")
            rt_ids = {r["id"]: r for r in snap["runtimes"]["runtimes"]}
            self.assertTrue(rt_ids["codex"]["ready"])
            self.assertTrue(rt_ids["claude"]["ready"])
            self.assertTrue(rt_ids["claude"]["authorized"])

            # Assign Claude runtime to marea-research role and verify persistence
            r_upd = self._run_cli("mutate", {
                "op": "save_role", "id": "marea-research", "name": "Brújula",
                "title": "Análisis con fuentes", "instructions": "Analiza con Claude.", "runtime": "claude",
            })
            self.assertTrue(r_upd["ok"])
            self.assertEqual(next(r for r in r_upd["snapshot"]["roles"] if r["id"] == "marea-research")["runtime"], "claude")

            # Run parallel Orquesta mode
            proc = subprocess.run(
                [sys.executable, str(PLUGIN_DIR / "marea_core.py"), "run-room", "--stdin-json"],
                input=json.dumps({
                    "prompt": "Organiza arquitectura y plan",
                    "roleIds": ["marea-research", "marea-writer", "marea-lead"],
                    "mode": "orchestrate",
                }) + "\n",
                text=True, capture_output=True, check=False,
            )
            self.assertEqual(proc.returncode, 0, proc.stderr + proc.stdout)
            events = [json.loads(line) for line in proc.stdout.splitlines() if line.strip()]
            done_ev = next(e for e in events if e["type"] == "done")
            contribs = done_ev["assistantMessage"]["roomContributions"]
            self.assertEqual(len(contribs), 3)
            self.assertTrue(any(c.get("runtime") == "claude" and "Claude" in c.get("text", "") for c in contribs))
            self.assertIsNotNone(done_ev["proposedApproval"])

            # Approve add_todo action proposed by Kurove AI
            apr = self._run_cli("mutate", {"op": "resolve_approval", "approvalId": done_ev["proposedApproval"]["id"], "decision": "approve"})
            self.assertTrue(apr["ok"])
            self.assertTrue(any(t["text"] == "Revisar arquitectura" and t["pillar"] == "work" for t in apr["snapshot"]["todos"]))

            # Validate finance action proposal & execution
            val_fin = marea_core.validate_proposed_action({
                "type": "add_finance_entry",
                "params": {"kind": "expense", "title": "Servidor", "amount": 19.5, "category": "Trabajo"},
            })
            self.assertIsNotNone(val_fin)
        finally:
            if old_codex is None:
                os.environ.pop("MAREA_CODEX_BIN", None)
            else:
                os.environ["MAREA_CODEX_BIN"] = old_codex
            if old_claude is None:
                os.environ.pop("MAREA_CLAUDE_BIN", None)
            else:
                os.environ["MAREA_CLAUDE_BIN"] = old_claude

    def _search_cli(self, query: str, limit: int = 30) -> dict:
        proc = subprocess.run(
            [sys.executable, str(PLUGIN_DIR / "marea_core.py"), "search", "--query", query, "--limit", str(limit)],
            text=True,
            capture_output=True,
            check=False,
        )
        self.assertEqual(proc.returncode, 0, proc.stderr + proc.stdout)
        return json.loads(proc.stdout)

    def _run_cli(self, command: str, payload: dict | None = None) -> dict:
        args = [sys.executable, str(PLUGIN_DIR / "marea_core.py"), command]
        stdin_text = None
        if payload is not None:
            args.append("--stdin-json")
            stdin_text = json.dumps(payload) + "\n"
        proc = subprocess.run(args, input=stdin_text, text=True, capture_output=True, check=False)
        return json.loads(proc.stdout)


def stat_mode(path: Path) -> int:
    return path.stat().st_mode & 0o777


if __name__ == "__main__":
    unittest.main()
