#!/usr/bin/env python3
"""Offscreen Quickshell integration & visual tests for Marea's notch UI."""

from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PLUGIN_DIR = ROOT / "plugin"
SHELL = Path(os.environ.get("OMARCHY_SHELL", "/usr/share/omarchy/shell"))


def make_fake_codex(directory: Path) -> Path:
    script = directory / "fake-codex"
    script.write_text(
        """#!/usr/bin/env python3
import json, os, sys, time
prompt = sys.stdin.read()
mode_file = os.environ["MAREA_FAKE_MODE_FILE"]
mode = open(mode_file, encoding="utf-8").read().strip() if os.path.exists(mode_file) else "ok"
if mode == "error":
    print(json.dumps({"type": "error", "message": "Fallo controlado de prueba"}))
    sys.exit(1)
if mode == "sleep":
    time.sleep(15)
    sys.exit(0)
if mode == "action_and_cite":
    assert "Objetivo Beta" in prompt, "Context source missing from prompt"
    text = (
        "Revisé el objetivo en tus notas [Fuente: notas.txt] y preparé el resumen.\\n"
        '<marea_canvas>{"kind":"checklist","title":"Pasos Beta","items":[{"text":"Revisar notas.txt"},{"text":"Confirmar envío"}]}</marea_canvas>'
        '<marea_action>{"type":"save_note","title":"Guardar resumen beta","reason":"Conservar el resumen del objetivo","params":{"filename":"resumen-beta.md","content":"Objetivo Beta verificado."}}</marea_action>'
    )
    print(json.dumps({"type": "item.completed", "item": {"type": "agent_message", "text": text}}))
    sys.exit(0)
if mode == "room":
    role_tag = "Sala"
    if "[Rol activo: Brújula" in prompt:
        role_tag = "Brújula analizó [Fuente: notas.txt]."
    elif "[Rol activo: Pluma" in prompt:
        role_tag = "Pluma sintetizó el borrador."
    else:
        role_tag = "Síntesis final coordinada de la sala."
    print(json.dumps({"type": "item.completed", "item": {"type": "agent_message", "text": role_tag}}))
    sys.exit(0)
print(json.dumps({"type": "item.completed", "item": {"type": "agent_message", "text": "Respuesta verificada en interfaz."}}))
""",
        encoding="utf-8",
    )
    script.chmod(0o755)
    return script


def run_harness(real_codex: bool = False, save_shots_dir: Path | None = None) -> int:
    if not shutil.which("quickshell"):
        raise SystemExit("quickshell not installed")
    if not SHELL.is_dir():
        raise SystemExit(f"Omarchy shell not found at {SHELL}")

    with tempfile.TemporaryDirectory(prefix="marea-qml-test-") as tmp:
        root = Path(tmp)
        harness = root / "harness"
        harness.mkdir()
        home = root / "home"
        home.mkdir()
        data_dir = root / "data"
        state_dir = root / "state"
        runtime_dir = root / "runtime"
        runtime_dir.mkdir(mode=0o700)

        # Fake Omarchy current theme (dark initially, switchable to light for screenshots).
        theme_dir = home / ".local/state/omarchy/current/theme"
        theme_dir.mkdir(parents=True)
        (theme_dir / "colors.toml").write_text(
            'background = "#101315"\nforeground = "#e6e8ea"\naccent = "#7aa2f7"\nurgent = "#f7768e"\nwarning = "#e0af68"\nmuted = "#7b8491"\n',
            encoding="utf-8",
        )
        (home / ".config/omarchy").mkdir(parents=True)
        (home / ".config/omarchy/language").write_text("es\n", encoding="utf-8")

        # Sample local source file in $HOME.
        notes_file = home / "notas.txt"
        notes_file.write_text("Objetivo Beta: validar chat AI, citas y aprobaciones.\n", encoding="utf-8")

        # Copy plugin files into harness and link Commons/Ui.
        for name in (
            "NotchContent.qml",
            "Panel.qml",
            "BarWidget.qml",
            "CanvasCard.qml",
            "DropTrayShelf.qml",
            "MareaFormat.js",
            "marea_core.py",
            "manifest.json",
        ):
            shutil.copy(PLUGIN_DIR / name, harness / name)
        (harness / "Commons").symlink_to(SHELL / "Commons")
        (harness / "Ui").symlink_to(SHELL / "Ui")

        mode_file = root / "fake_mode.txt"
        mode_file.write_text("action_and_cite", encoding="utf-8")
        fake_codex = make_fake_codex(root)

        shots_dir = save_shots_dir or (root / "shots")
        shots_dir.mkdir(parents=True, exist_ok=True)

        shell_qml = harness / "shell.qml"
        shell_qml.write_text(
            r"""import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons as Commons

ShellRoot {
  id: testRoot
  property int failed: 0
  property int passed: 0
  readonly property bool useRealCodex: Quickshell.env("MAREA_REAL_CODEX") === "1"
  readonly property string modeFile: Quickshell.env("MAREA_FAKE_MODE_FILE")
  readonly property string homeDir: Quickshell.env("HOME")
  readonly property string shotsDir: Quickshell.env("MAREA_SHOTS_DIR")

  function check(cond, name) {
    if (cond) {
      passed++
      console.log("CHECK_PASS " + name)
    } else {
      failed++
      console.log("CHECK_FAIL " + name)
    }
  }

  QtObject {
    id: fakeBar
    property int barSize: 28
    property string position: "top"
    property string fontFamily: "sans-serif"
    property color barForeground: "#e6e8ea"
    function run(cmd) { console.log("BAR_RUN " + cmd) }
  }

  Process {
    id: helperProc
    stdout: StdioCollector { waitForEnd: true }
  }

  function setFakeMode(mode) {
    helperProc.command = ["bash", "-c", 'printf "%s" "$1" > "$2"', "bash", mode, modeFile]
    helperProc.running = true
  }

  function setLightTheme(light) {
    const body = light
      ? 'mode = "light"\nbackground = "#f4f6f8"\nforeground = "#181c20"\naccent = "#2457d6"\nurgent = "#c93b4b"\nwarning = "#a66c00"\nmuted = "#5e6773"\n'
      : 'mode = "dark"\nbackground = "#101315"\nforeground = "#e6e8ea"\naccent = "#7aa2f7"\nurgent = "#f7768e"\nwarning = "#e0af68"\nmuted = "#7b8491"\n'
    Commons.Color.loadColors(body)
  }

  Window {
    id: win
    visible: true
    width: 840
    height: 640
    color: "#090b0d"

    Rectangle {
      id: notchFrame
      anchors.top: parent.top
      anchors.horizontalCenter: parent.horizontalCenter
      width: Math.min(parent.width, 820)
      height: Math.min(620, content.desiredHeight + 28)
      radius: 26
      color: content.surface
      border.color: content.rim
      border.width: 1

      NotchContent {
        id: content
        x: 24
        y: 8
        width: parent.width - 48
        height: parent.height - 20
        bar: fakeBar
        shape: "round"
        expanded: true
        lastWeatherStatus: "Lima · 22°C · 10 km/h"
        coreScriptPath: Quickshell.env("MAREA_CORE_PATH")
        requestTimeoutMs: 1200
        onRestoreDraft: draft => console.log("RESTORED_DRAFT " + draft)
      }
    }
  }

  property int phase: 0
  property int ticksInPhase: 0
  property string capturedDraft: ""

  function nextPhase(n) {
    phase = n
    ticksInPhase = 0
  }

  Connections {
    target: content
    function onRestoreDraft(d) { testRoot.capturedDraft = d }
  }

  Timer {
    id: runner
    interval: 150
    repeat: true
    running: true
    onTriggered: {
      testRoot.ticksInPhase++
      if (testRoot.useRealCodex) {
        if (testRoot.phase === 0) {
          if (!content.snapshot && testRoot.ticksInPhase < 30) return
          testRoot.check(Boolean(content.snapshot), "snapshot_loaded")
          testRoot.check(content.runtimesInfo.codexReady === true, "codex_ready_detected")
          content.requestTimeoutMs = 30000
          content.page = "assistant"
          content.askMarea("Responde exactamente con: QML-REAL-OK")
          testRoot.check(content.holdOpen === true, "holdOpen_while_running")
          testRoot.nextPhase(1)
        } else if (testRoot.phase === 1) {
          if (content.aiRunning && testRoot.ticksInPhase < 180) return
          testRoot.check(content.conversation.length === 2, "real_codex_conversation_rendered")
          testRoot.check(content.conversation.length >= 2 && content.conversation[1].text.indexOf("QML-REAL-OK") !== -1, "real_codex_text_matches")
          testRoot.check(content.holdOpen === false, "holdOpen_released_after_turn")
          console.log("TESTS_DONE passed=" + testRoot.passed + " failed=" + testRoot.failed)
          Qt.quit()
        }
        return
      }

      // Deterministic full suite (state-driven).
      if (testRoot.phase === 0) {
        if (!content.snapshot && testRoot.ticksInPhase < 30) return
        testRoot.check(Boolean(content.snapshot), "snapshot_loaded")
        testRoot.check(content.sessions.length >= 1, "default_session_exists")
        testRoot.check(content.roles.length >= 1, "default_role_exists")
        notchFrame.grabToImage(res => res.saveToFile(testRoot.shotsDir + "/01-home-dark.png"))
        content.mutateStore({ op: "save_role", name: "Editor", title: "Síntesis", instructions: "Resume en 2 líneas." })
        testRoot.nextPhase(1)
      } else if (testRoot.phase === 1) {
        if (content.mutateBusy && testRoot.ticksInPhase < 20) return
        const customRole = content.roles.find(r => r.name === "Editor")
        testRoot.check(Boolean(customRole), "custom_role_created")
        content.mutateStore({ op: "create_session", name: "Proyecto Alfa", roleId: customRole ? customRole.id : "marea-lead" })
        testRoot.nextPhase(2)
      } else if (testRoot.phase === 2) {
        if (content.mutateBusy && testRoot.ticksInPhase < 20) return
        testRoot.check(content.activeSession && content.activeSession.name === "Proyecto Alfa", "named_session_created")
        content.mutateStore({ op: "add_source", path: testRoot.homeDir + "/.ssh/id_rsa", sessionId: content.activeSessionId })
        testRoot.nextPhase(3)
      } else if (testRoot.phase === 3) {
        if (content.mutateBusy && testRoot.ticksInPhase < 20) return
        testRoot.check(content.sources.length === 0, "sensitive_source_blocked")
        content.mutateStore({ op: "add_source", path: testRoot.homeDir + "/notas.txt", sessionId: content.activeSessionId })
        testRoot.nextPhase(4)
      } else if (testRoot.phase === 4) {
        if (content.mutateBusy && testRoot.ticksInPhase < 20) return
        testRoot.check(content.sources.length === 1, "valid_source_attached")
        testRoot.check(content.sources.length > 0 && content.hasSourceAttached(content.sources[0].id), "source_bound_to_session")
        content.page = "context"
        testRoot.nextPhase(5)
      } else if (testRoot.phase === 5) {
        if (testRoot.ticksInPhase < 3) return
        notchFrame.grabToImage(res => {
          res.saveToFile(testRoot.shotsDir + "/02-context-dark.png")
          content.page = "assistant"
          testRoot.nextPhase(6)
        })
        testRoot.nextPhase(50)
      } else if (testRoot.phase === 6) {
        if (testRoot.ticksInPhase < 2) return
        content.askMarea("Resume las notas y propón guardar")
        testRoot.check(content.holdOpen === true, "holdOpen_active_during_ai")
        testRoot.nextPhase(7)
      } else if (testRoot.phase === 7) {
        if (content.aiRunning && testRoot.ticksInPhase < 30) return
        testRoot.check(!content.aiRunning && content.conversation.length === 2, "assistant_reply_rendered")
        testRoot.check(content.conversation.length >= 2 && content.conversation[1].citedSources.length === 1 && content.conversation[1].citedSources[0].name === "notas.txt", "source_citation_parsed")
        testRoot.check(content.conversation.length >= 2 && content.conversation[1].canvas && content.conversation[1].canvas.items.length === 2, "canvas_card_parsed")
        testRoot.check(content.pendingApprovalsCount === 1, "proposed_action_queued")
        content.mutateStore({ op: "toggle_canvas_item", sessionId: content.activeSessionId, messageId: content.conversation[1].id, index: 0 })
        testRoot.nextPhase(8)
      } else if (testRoot.phase === 8) {
        if (content.mutateBusy || testRoot.ticksInPhase < 3) return
        testRoot.check(content.conversation[1].canvas.items[0].done === true, "canvas_item_toggled")
        notchFrame.grabToImage(res => {
          res.saveToFile(testRoot.shotsDir + "/03-assistant-dark.png")
          content.page = "decisions"
          testRoot.nextPhase(9)
        })
        testRoot.nextPhase(50)
      } else if (testRoot.phase === 9) {
        if (testRoot.ticksInPhase < 3) return
        notchFrame.grabToImage(res => {
          res.saveToFile(testRoot.shotsDir + "/04-decisions-dark.png")
          const aid = content.approvals[0].id
          content.mutateStore({ op: "resolve_approval", approvalId: aid, decision: "approve" })
          testRoot.nextPhase(10)
        })
        testRoot.nextPhase(50)
      } else if (testRoot.phase === 10) {
        if (content.mutateBusy && testRoot.ticksInPhase < 20) return
        testRoot.check(content.pendingApprovalsCount === 0, "approval_resolved")
        testRoot.check(content.auditEntries.length >= 1 && content.auditEntries[0].decision === "approved", "audit_logged")
        content.page = "assistant"
        testRoot.capturedDraft = ""
        testRoot.setFakeMode("error")
        testRoot.nextPhase(11)
      } else if (testRoot.phase === 11) {
        if (helperProc.running || testRoot.ticksInPhase < 2) return
        content.askMarea("Prompt que fallará")
        testRoot.nextPhase(12)
      } else if (testRoot.phase === 12) {
        if (content.aiRunning && testRoot.ticksInPhase < 30) return
        testRoot.check(!content.aiRunning && content.lastTurnOutcome === "error", "error_state_recorded")
        testRoot.check(content.aiFeedback.indexOf("Fallo controlado") !== -1, "error_message_visible")
        testRoot.check(testRoot.capturedDraft === "Prompt que fallará", "draft_restored_on_error")
        testRoot.capturedDraft = ""
        testRoot.setFakeMode("sleep")
        testRoot.nextPhase(13)
      } else if (testRoot.phase === 13) {
        if (helperProc.running || testRoot.ticksInPhase < 2) return
        content.askMarea("Prompt cancelable")
        testRoot.nextPhase(14)
      } else if (testRoot.phase === 14) {
        if (testRoot.ticksInPhase < 3) return
        testRoot.check(content.aiRunning === true, "sleep_turn_running_before_cancel")
        content.cancelAiRequest()
        testRoot.nextPhase(15)
      } else if (testRoot.phase === 15) {
        if (content.aiRunning && testRoot.ticksInPhase < 30) return
        testRoot.check(!content.aiRunning && content.lastTurnOutcome === "cancelled", "cancel_state_recorded")
        testRoot.check(content.aiFeedback.indexOf("cancelada") !== -1, "cancel_feedback_visible")
        testRoot.check(testRoot.capturedDraft === "Prompt cancelable", "draft_restored_on_cancel")
        testRoot.capturedDraft = ""
        content.askMarea("Prompt que expira")
        testRoot.nextPhase(16)
      } else if (testRoot.phase === 16) {
        if (content.aiRunning && testRoot.ticksInPhase < 40) return
        testRoot.check(!content.aiRunning && content.lastTurnOutcome === "timeout", "timeout_state_recorded")
        testRoot.check(content.aiFeedback.indexOf("tiempo límite") !== -1, "timeout_feedback_persists_after_exit")
        testRoot.check(testRoot.capturedDraft === "Prompt que expira", "draft_restored_on_timeout")
        content.handleDropUrls(["file://" + testRoot.homeDir + "/notas.txt"])
        testRoot.setFakeMode("room")
        content.requestTimeoutMs = 5000
        testRoot.nextPhase(20)
      } else if (testRoot.phase === 20) {
        if (helperProc.running || content.mutateBusy || testRoot.ticksInPhase < 2) return
        testRoot.check(content.trayItems.length === 1, "tray_file_dropped")
        content.askRoom("Plan colaborativo")
        testRoot.nextPhase(21)
      } else if (testRoot.phase === 21) {
        if (content.aiRunning && testRoot.ticksInPhase < 40) return
        const lastMsg = content.conversation[content.conversation.length - 1]
        testRoot.check(!content.aiRunning && lastMsg && lastMsg.roomContributions && lastMsg.roomContributions.length >= 2, "room_contributions_rendered")
        testRoot.setLightTheme(true)
        testRoot.nextPhase(17)
      } else if (testRoot.phase === 17) {
        if (testRoot.ticksInPhase < 3) return
        notchFrame.grabToImage(res => {
          res.saveToFile(testRoot.shotsDir + "/05-assistant-light.png")
          win.width = 430
          testRoot.nextPhase(18)
        })
        testRoot.nextPhase(50)
      } else if (testRoot.phase === 18) {
        if (testRoot.ticksInPhase < 3) return
        notchFrame.grabToImage(res => {
          res.saveToFile(testRoot.shotsDir + "/06-assistant-narrow.png")
          testRoot.nextPhase(19)
        })
        testRoot.nextPhase(50)
      } else if (testRoot.phase === 19) {
        console.log("TESTS_DONE passed=" + testRoot.passed + " failed=" + testRoot.failed)
        Qt.quit()
      }
    }
  }
}
""",
            encoding="utf-8",
        )

        env = dict(os.environ)
        env.pop("WAYLAND_DISPLAY", None)
        env.pop("DISPLAY", None)
        env.pop("QT_QPA_PLATFORMTHEME", None)
        env.update(
            {
                "QT_QPA_PLATFORM": "offscreen",
                "QT_QUICK_BACKEND": "software",
                "XDG_RUNTIME_DIR": str(runtime_dir),
                "HOME": str(home),
                "MAREA_DATA_DIR": str(data_dir),
                "MAREA_STATE_DIR": str(state_dir),
                "MAREA_CORE_PATH": str(harness / "marea_core.py"),
                "MAREA_SHOTS_DIR": str(shots_dir),
                "MAREA_FAKE_MODE_FILE": str(mode_file),
                "MAREA_REAL_CODEX": "1" if real_codex else "0",
            }
        )
        if real_codex:
            # Real codex auth lives in user's real ~/.codex
            env["CODEX_HOME"] = str(Path.home() / ".codex")
            env["MAREA_CODEX_BIN"] = str(Path.home() / ".local/state/omarchy/agent-accounts/bin/codex")
        else:
            env["MAREA_ALLOW_FAKE_CODEX"] = "1"
            env["MAREA_CODEX_BIN"] = str(fake_codex)

        proc = subprocess.Popen(
            ["quickshell", "--no-color", "-p", str(harness)],
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            env=env,
        )
        lines: list[str] = []
        assert proc.stdout is not None
        try:
            for line in proc.stdout:
                lines.append(line.rstrip())
                if "TESTS_DONE" in line:
                    break
        finally:
            proc.terminate()
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait(timeout=3)

        output = "\n".join(lines)
        print(output)

        # Fail on any Marea QML warning/error.
        qml_issues = [
            l for l in lines
            if ("WARN" in l or "ERROR" in l)
            and any(
                tag in l
                for tag in (
                    "NotchContent.qml",
                    "Panel.qml",
                    "BarWidget.qml",
                    "CanvasCard.qml",
                    "DropTrayShelf.qml",
                    "MareaFormat.js",
                    "shell.qml",
                )
            )
            and "Signal QQmlEngine::quit()" not in l
        ]
        if qml_issues:
            print("QML ISSUES DETECTED:")
            for issue in qml_issues:
                print(" ", issue)
            return 1

        if not real_codex:
            note_created = data_dir / "notes/resumen-beta.md"
            if not note_created.is_file():
                print(f"MISSING CREATED NOTE: {note_created}")
                return 1

        done_lines = [l for l in lines if "TESTS_DONE" in l]
        if not done_lines:
            print("HARNESS DID NOT COMPLETE")
            return 1
        if "failed=0" not in done_lines[-1]:
            return 1
    return 0


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--real-codex", action="store_true")
    parser.add_argument("--shots-dir", default="")
    args = parser.parse_args()
    shots = Path(args.shots_dir) if args.shots_dir else None
    return run_harness(real_codex=args.real_codex, save_shots_dir=shots)


if __name__ == "__main__":
    raise SystemExit(main())
