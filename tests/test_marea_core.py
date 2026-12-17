#!/usr/bin/env python3
"""Unit and integration tests for plugin/marea_core.py."""

from __future__ import annotations

import json
import os
import signal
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
            "MAREA_DATA_DIR": str(self.data),
            "MAREA_STATE_DIR": str(self.state),
            "MAREA_ALLOW_FAKE_CODEX": "1",
        }
        self.old_env = {k: os.environ.get(k) for k in self.env_patch}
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
