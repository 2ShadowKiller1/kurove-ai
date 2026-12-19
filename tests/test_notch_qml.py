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
import threading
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
if mode == "stream_cancel":
    print(json.dumps({"type": "item.agent_message.delta", "delta": "Texto parcial vivo"}), flush=True)
    time.sleep(15)
    sys.exit(0)
if mode == "stream":
    chunks = [
        "Análisis en curso: ",
        "primer bloque.\\n<mar",
        'ea_action>{"type":"save_note","title":"Nota stream","reason":"Guardar stream","params":{"filename":"stream-ok.md","content":"Contenido stream"}}</marea_action>',
        "\\nSegundo bloque limpio.",
    ]
    for ch in chunks:
        print(json.dumps({"type": "item.agent_message.delta", "delta": ch}), flush=True)
        time.sleep(0.15)
    full_text = "".join(chunks)
    print(json.dumps({"type": "item.completed", "item": {"type": "agent_message", "text": full_text}}), flush=True)
    sys.exit(0)
if mode == "save_memory":
    text = (
        "Propongo guardar tu preferencia.\\n"
        '<marea_action>{"type":"save_memory","title":"Recordar idioma","reason":"Mantener español","params":{"key":"idioma_preferido","fact":"Responder siempre en español.","noteFile":"memoria.md"}}</marea_action>'
    )
    print(json.dumps({"type": "item.completed", "item": {"type": "agent_message", "text": text}}))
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


def make_fake_wpctl(directory: Path) -> Path:
    script = directory / "fake-wpctl"
    script.write_text(
        """#!/usr/bin/env python3
import json, os, sys
mode_file = os.environ["MAREA_WPCTL_MODE_FILE"]
state_file = os.environ["MAREA_WPCTL_STATE_FILE"]
mode = open(mode_file, encoding="utf-8").read().strip() if os.path.exists(mode_file) else "ok"
if mode == "missing":
    sys.stderr.write("wpctl not found\\n")
    sys.exit(127)
state = json.loads(open(state_file, encoding="utf-8").read()) if os.path.exists(state_file) else {"vol": 0.42, "muted": False}
cmd = sys.argv[1] if len(sys.argv) > 1 else ""
if cmd == "get-volume":
    suffix = " [MUTED]" if state.get("muted") else ""
    print(f"Volume: {float(state.get('vol', 0.42)):.2f}{suffix}")
    sys.exit(0)
if cmd == "set-volume":
    raw = float(sys.argv[3]) if len(sys.argv) > 3 else 0.5
    state["vol"] = max(0.0, min(1.0, raw))
    open(state_file, "w", encoding="utf-8").write(json.dumps(state))
    sys.exit(0)
if cmd == "set-mute":
    arg = sys.argv[3] if len(sys.argv) > 3 else "toggle"
    if arg == "toggle":
        state["muted"] = not bool(state.get("muted", False))
    elif arg in ("1", "true"):
        state["muted"] = True
    elif arg in ("0", "false"):
        state["muted"] = False
    open(state_file, "w", encoding="utf-8").write(json.dumps(state))
    sys.exit(0)
sys.exit(1)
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

        # Sample local source file and binary file in $HOME.
        notes_file = home / "notas.txt"
        notes_file.write_text("Objetivo Beta: validar chat AI, citas y aprobaciones.\n", encoding="utf-8")
        bin_file = home / "muestra.bin"
        bin_file.write_bytes(b"\x89PNG\r\n\x1a\n\x00\x01\x02")
        (home / "foto playa.png").write_bytes(b"\x89PNG\r\n\x1a\n")
        (home / "pista.mp3").write_bytes(b"ID3")

        # Provide configured Codex models cache for deterministic UI model picker tests.
        if not real_codex:
            codex_dir = home / ".codex"
            codex_dir.mkdir(parents=True, exist_ok=True)
            (codex_dir / "auth.json").write_text("{}", encoding="utf-8")
            (codex_dir / "config.toml").write_text(
                'model = "gpt-5.4"\nmodel_reasoning_effort = "medium"\n',
                encoding="utf-8",
            )
            (codex_dir / "models_cache.json").write_text(
                json.dumps(
                    {
                        "models": [
                            {
                                "slug": "gpt-5.4",
                                "display_name": "GPT-5.4",
                                "visibility": "list",
                                "supported_in_api": True,
                                "supported_reasoning_levels": [
                                    {"effort": "low"},
                                    {"effort": "medium"},
                                    {"effort": "high"},
                                ],
                            },
                            {
                                "slug": "gpt-5.4-mini",
                                "display_name": "GPT-5.4 Mini",
                                "visibility": "list",
                                "supported_in_api": True,
                                "supported_reasoning_levels": [
                                    {"effort": "low"},
                                    {"effort": "medium"},
                                ],
                            },
                        ]
                    }
                ),
                encoding="utf-8",
            )

        # Copy plugin files (including nested pages/) into harness and link Commons/Ui.
        for name in (
            "NotchContent.qml",
            "Panel.qml",
            "BarWidget.qml",
            "CanvasCard.qml",
            "DropTrayShelf.qml",
            "MareaFormat.js",
            "marea_core.py",
            "marea_connectors.py",
            "manifest.json",
        ):
            shutil.copy(PLUGIN_DIR / name, harness / name)
        if (PLUGIN_DIR / "pages").is_dir():
            shutil.copytree(PLUGIN_DIR / "pages", harness / "pages")
        (harness / "Commons").symlink_to(SHELL / "Commons")
        (harness / "Ui").symlink_to(SHELL / "Ui")

        mode_file = root / "fake_mode.txt"
        mode_file.write_text("action_and_cite", encoding="utf-8")
        fake_codex = make_fake_codex(root)
        wpctl_mode_file = root / "wpctl_mode.txt"
        wpctl_mode_file.write_text("ok", encoding="utf-8")
        wpctl_state_file = root / "wpctl_state.json"
        wpctl_state_file.write_text(json.dumps({"vol": 0.42, "muted": False}), encoding="utf-8")
        fake_wpctl = make_fake_wpctl(root)
        fail_search_core = root / "fail_search_core.py"
        fail_search_core.write_text(
            '#!/usr/bin/env python3\nimport json, sys\nsys.stdin.read()\nprint(json.dumps({"ok": False, "message": "Error controlado de búsqueda"}))\nsys.exit(1)\n',
            encoding="utf-8",
        )
        fail_search_core.chmod(0o755)

        shots_dir = save_shots_dir or (root / "shots")
        shots_dir.mkdir(parents=True, exist_ok=True)

        shell_qml = harness / "shell.qml"
        shell_qml.write_text(
            r"""import QtQuick
import QtQuick.Shapes
import QtTest
import Quickshell
import Quickshell.Io
import qs.Commons as Commons

ShellRoot {
  id: testRoot
  TestEvent { id: testEv }
  property int failed: 0
  property int passed: 0
  readonly property bool useRealCodex: Quickshell.env("MAREA_REAL_CODEX") === "1"
  readonly property string modeFile: Quickshell.env("MAREA_FAKE_MODE_FILE")
  readonly property string wpctlModeFile: Quickshell.env("MAREA_WPCTL_MODE_FILE")
  readonly property string homeDir: Quickshell.env("HOME")
  readonly property string shotsDir: Quickshell.env("MAREA_SHOTS_DIR")
  readonly property string realCorePath: Quickshell.env("MAREA_CORE_PATH")
  readonly property string failCorePath: Quickshell.env("MAREA_FAIL_CORE_PATH")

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
    property bool vertical: false
    property bool barHidden: false
    property bool sessionLocked: false
    property var shell: null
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

  function setWpctlMode(mode) {
    helperProc.command = ["bash", "-c", 'printf "%s" "$1" > "$2"', "bash", mode, wpctlModeFile]
    helperProc.running = true
  }

  function setLightTheme(light) {
    win.lightBg = light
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
    property bool lightBg: false
    color: lightBg ? "#dce6f2" : "#0b1118"

    Item {
      id: notchFrame
      anchors.top: parent.top
      anchors.horizontalCenter: parent.horizontalCenter
      readonly property bool compactNook: (content.page === "home" || content.page === "tray") && !content.paletteOpen
      readonly property int targetW: compactNook
        ? (content.page === "home" ? ((content.nookCustomizeOpen || (content.nookWidgets && content.nookWidgets.length >= 4)) ? 780 : ((content.nookWidgets && content.nookWidgets.length >= 3) ? 740 : 620)) : 620)
        : 820
      width: Math.min(parent.width, targetW)
      height: Math.min(620, content.desiredHeight + 20)
      readonly property int sidePad: win.width <= 460 ? 30 : 32

      Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
          id: testOutline
          readonly property real w: notchFrame.width
          readonly property real h: notchFrame.height
          readonly property real r: Math.min(h / 2, 28)
          readonly property real s: Math.min(w / 4, r * 0.78)
          fillColor: content.surface
          strokeColor: "transparent"
          strokeWidth: 0
          startX: 0
          startY: 0
          PathLine { x: testOutline.w; y: 0 }
          PathQuad { x: testOutline.w - testOutline.s; y: testOutline.s; controlX: x; controlY: 0 }
          PathLine { x: testOutline.w - testOutline.s; y: testOutline.h - testOutline.r }
          PathQuad { x: testOutline.w - testOutline.s - testOutline.r; y: testOutline.h; controlX: testOutline.w - testOutline.s; controlY: y }
          PathLine { x: testOutline.s + testOutline.r; y: testOutline.h }
          PathQuad { x: testOutline.s; y: testOutline.h - testOutline.r; controlX: x; controlY: testOutline.h }
          PathLine { x: testOutline.s; y: testOutline.s }
          PathQuad { x: 0; y: 0; controlX: testOutline.s; controlY: 0 }
        }
      }

      NotchContent {
        id: content
        x: notchFrame.sidePad
        y: 10
        width: parent.width - notchFrame.sidePad * 2
        height: parent.height - 20
        maxPanelHeight: 590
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
  property bool sawStreaming: false
  property bool streamingNoRawTags: true
  property string pendingMemoryApprovalId: ""

  function findItemWithProp(node, propName) {
    if (!node) return null
    if (node[propName] !== undefined) return node
    const kids = node.children || []
    for (let i = 0; i < kids.length; i++) {
      const found = findItemWithProp(kids[i], propName)
      if (found) return found
    }
    return null
  }

  function findByObjectName(node, name) {
    if (!node) return null
    if (node.objectName === name) return node
    const kids = node.children || []
    for (let i = 0; i < kids.length; i++) {
      const found = findByObjectName(kids[i], name)
      if (found) return found
    }
    return null
  }

  function nextPhase(n) {
    phase = n
    ticksInPhase = 0
  }

  Connections {
    target: content
    function onRestoreDraft(d) { testRoot.capturedDraft = d }
  }

  function findPageItem(node) {
    if (!node) return null
    const kids = node.children || []
    for (let i = 0; i < kids.length; i++) {
      const ch = kids[i]
      if (ch && ch.sourceComponent !== undefined && ch.item) return ch.item
      const found = findPageItem(ch)
      if (found) return found
    }
    return null
  }

  function pageOverflowPx(pageItem) {
    if (!pageItem) return 9999
    if (pageItem.contentItem) return pageItem.contentItem.childrenRect.width - pageItem.width
    return pageItem.childrenRect.width - pageItem.width
  }

  Timer {
    id: watchdogTimer
    interval: 90000
    running: true
    repeat: false
    onTriggered: {
      testRoot.failed++
      console.log("CHECK_FAIL harness_timeout_at_phase_" + testRoot.phase)
      console.log("TESTS_DONE passed=" + testRoot.passed + " failed=" + testRoot.failed)
      Qt.quit()
    }
  }

  Timer {
    id: runner
    property bool inTick: false
    interval: 150
    repeat: true
    running: true
    onTriggered: {
      if (inTick) return
      inTick = true
      try {
        testRoot._runTick()
      } finally {
        inTick = false
      }
    }
  }

  function _runTick() {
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
        if ((!content.snapshot || !content.sinkAvailable) && testRoot.ticksInPhase < 30) return
        testRoot.check(Boolean(content.snapshot), "snapshot_loaded")
        testRoot.check(content.sessions.length >= 1, "default_session_exists")
        testRoot.check(content.roles.length >= 1, "default_role_exists")
        testRoot.check(content.sinkAvailable === true && Math.abs(content.sinkVolume - 0.42) < 0.02 && content.sinkMuted === false, "wpctl_initial_volume")
        testRoot.check(content.mprisPlayers.length === 0 && content.activePlayer === null && !content.hasMedia, "mpris_empty_state")
        testRoot.check(content.playerIdentityKey({ identity: "Cider", dbusName: "org.mpris.MediaPlayer2.cider" }) === "Cider", "mpris_identity_key")
        content.selectedMprisIdentity = "Cider"
        testRoot.check(content.activePlayer === null, "mpris_missing_selected_safe")
        content.selectedMprisIdentity = ""
        notchFrame.grabToImage(res => {
          res.saveToFile(testRoot.shotsDir + "/01-home-dark.png")
          testRoot.check(content.nookWidgets.length === 3 && content.hasNookWidget("media") && content.hasNookWidget("calendar") && content.hasNookWidget("mirror"), "nook_default_widgets_loaded")
          testRoot.check(notchFrame.height <= 190, "nook_single_row_compact_height")
          testRoot.check(Boolean(testRoot.findByObjectName(content, "nookCalendarWidget")), "nook_calendar_widget_rendered")
          testRoot.check(Boolean(testRoot.findByObjectName(content, "nookMirrorWidget")), "nook_mirror_widget_rendered")
          const custBtn = testRoot.findByObjectName(content, "nookCustomizeBtn")
          testRoot.check(Boolean(custBtn), "nook_customize_btn_present")
          if (custBtn) custBtn.clicked()
          testRoot.nextPhase(250)
        })
        testRoot.nextPhase(50)
      } else if (testRoot.phase === 250) {
        if (testRoot.ticksInPhase < 2) return
        testRoot.check(content.nookCustomizeOpen === true && content.holdOpen === true, "nook_customizer_opened_holds_notch")
        const addTodosBtn = testRoot.findByObjectName(content, "nookAddWidget_todos")
        const addFocusBtn = testRoot.findByObjectName(content, "nookAddWidget_focus")
        testRoot.check(Boolean(addTodosBtn) && Boolean(addFocusBtn), "nook_customizer_available_widgets_listed")
        if (addTodosBtn) addTodosBtn.clicked()
        testRoot.nextPhase(252)
      } else if (testRoot.phase === 252) {
        if (testRoot.ticksInPhase < 2) return
        const addFocusBtn2 = testRoot.findByObjectName(content, "nookAddWidget_focus")
        if (addFocusBtn2) addFocusBtn2.clicked()
        testRoot.nextPhase(251)
      } else if (testRoot.phase === 251) {
        if (content.mutateBusy || testRoot.ticksInPhase < 3) return
        testRoot.check(content.hasNookWidget("todos") && content.hasNookWidget("focus"), "nook_widgets_added_persisted")
        testRoot.check(Boolean(testRoot.findByObjectName(content, "nookTodosWidget")), "nook_todos_widget_rendered")
        const focusToggle = testRoot.findByObjectName(content, "nookFocusToggleBtn")
        testRoot.check(Boolean(focusToggle), "nook_focus_widget_rendered")
        if (focusToggle) {
          focusToggle.clicked()
          testRoot.check(content.focusRunning === true, "nook_focus_timer_started")
          focusToggle.clicked()
          testRoot.check(content.focusRunning === false, "nook_focus_timer_paused")
        }
        const mirrorBtn = testRoot.findByObjectName(content, "nookMirrorBtn")
        testRoot.check(Boolean(mirrorBtn) && content.mirrorActive === false, "nook_mirror_default_off")
        if (mirrorBtn) mirrorBtn.clicked()
        testRoot.check(content.mirrorActive === true, "nook_mirror_toggles_on")
        content.page = "tray"
        testRoot.check(content.mirrorActive === false && content.nookCustomizeOpen === false, "nook_mirror_auto_off_on_page_leave")
        content.page = "home"
        const mirrorBtn2 = testRoot.findByObjectName(content, "nookMirrorBtn")
        if (mirrorBtn2) mirrorBtn2.clicked()
        content.expanded = false
        testRoot.check(content.mirrorActive === false, "nook_mirror_auto_off_on_collapse")
        content.expanded = true
        const todoInput = testRoot.findByObjectName(content, "nookTodoInput")
        const todoAddBtn = testRoot.findByObjectName(content, "nookTodoAddBtn")
        if (todoInput && todoAddBtn) {
          todoInput.text = "Revisar diseño Nook"
          todoAddBtn.clicked()
        }
        content.queueSinkVolumeWrite(1.45)
        content.toggleSinkMute()
        testRoot.nextPhase(27)
      } else if (testRoot.phase === 27) {
        if (content.mutateBusy || testRoot.ticksInPhase < 3) return
        testRoot.check(content.todos.length === 1 && content.todos[0].text === "Revisar diseño Nook", "nook_todo_added_via_ui")
        const todoToggle = testRoot.findByObjectName(content, "nookTodoToggle_0")
        if (todoToggle) todoToggle.clicked()
        testRoot.nextPhase(270)
      } else if (testRoot.phase === 270) {
        if (content.mutateBusy || testRoot.ticksInPhase < 2) return
        testRoot.check(content.todos.length === 1 && content.todos[0].done === true, "nook_todo_toggled_via_ui")
        const clrTodos = testRoot.findByObjectName(content, "nookTodoClearDoneBtn")
        if (clrTodos) clrTodos.clicked()
        content.resetNookWidgets()
        testRoot.nextPhase(271)
      } else if (testRoot.phase === 271) {
        if (content.mutateBusy || testRoot.ticksInPhase < 3) return
        testRoot.check(content.todos.length === 0, "nook_todo_cleared_via_ui")
        testRoot.check(content.nookWidgets.length === 3 && content.hasNookWidget("mirror") && !content.hasNookWidget("todos"), "nook_widgets_reset_to_defaults")
        testRoot.check(content.sinkVolume === 1.0, "wpctl_clamp_max_100")
        testRoot.check(content.sinkMuted === true, "wpctl_mute_toggled")
        testRoot.setWpctlMode("missing")
        testRoot.nextPhase(28)
      } else if (testRoot.phase === 28) {
        if (helperProc.running || testRoot.ticksInPhase < 2) return
        content.refreshSinkVolume()
        testRoot.nextPhase(29)
      } else if (testRoot.phase === 29) {
        if (testRoot.ticksInPhase < 3) return
        testRoot.check(content.sinkAvailable === false, "wpctl_missing_graceful")
        testRoot.setWpctlMode("ok")
        testRoot.nextPhase(30)
      } else if (testRoot.phase === 30) {
        if (helperProc.running || testRoot.ticksInPhase < 2) return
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
        content.page = "agenda"
        testRoot.nextPhase(22)
      } else if (testRoot.phase === 22) {
        if (testRoot.ticksInPhase < 3) return
        notchFrame.grabToImage(res => {
          res.saveToFile(testRoot.shotsDir + "/05-agenda-dark.png")
          content.page = "assistant"
          testRoot.capturedDraft = ""
          testRoot.setFakeMode("error")
          testRoot.nextPhase(11)
        })
        testRoot.nextPhase(50)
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
        content.paletteOpen = true
        testRoot.check(content.page === "assistant" && content.paletteOpen === true, "pre_drop_assistant_and_palette_open")
        content.handleDropUrls(["file://" + testRoot.homeDir + "/notas.txt"])
        testRoot.check(content.page === "tray", "drop_switches_page_to_tray")
        testRoot.check(content.paletteOpen === false, "drop_closes_palette")
        testRoot.setFakeMode("room")
        content.requestTimeoutMs = 5000
        testRoot.nextPhase(20)
      } else if (testRoot.phase === 20) {
        if (helperProc.running || content.mutateBusy || testRoot.ticksInPhase < 2) return
        testRoot.check(content.trayItems.length === 1, "tray_file_dropped")
        content.page = "assistant"
        content.askRoom("Plan colaborativo")
        testRoot.nextPhase(21)
      } else if (testRoot.phase === 21) {
        if (content.aiRunning && testRoot.ticksInPhase < 40) return
        const lastMsg = content.conversation[content.conversation.length - 1]
        testRoot.check(!content.aiRunning && lastMsg && lastMsg.roomContributions && lastMsg.roomContributions.length >= 2, "room_contributions_rendered")
        testRoot.setLightTheme(true)
        content.page = "tray"
        testRoot.nextPhase(17)
      } else if (testRoot.phase === 17) {
        if (testRoot.ticksInPhase < 3) return
        const shelf = testRoot.findItemWithProp(content, "draggingOut")
        const carrier = testRoot.findItemWithProp(shelf, "mareaTraySource")
        testRoot.check(Boolean(shelf) && Boolean(carrier), "tray_shelf_drag_carrier_present")
        testRoot.check(Boolean(carrier) && String(carrier.Drag.mimeData["text/uri-list"] || "").indexOf("file://") === 0 && String(carrier.Drag.mimeData["text/plain"] || "").indexOf("notas.txt") !== -1, "tray_drag_file_mime_data")
        if (shelf) {
          shelf._activeDragCount = 1
          testRoot.check(shelf.draggingOut === true && content.trayDraggingOut === true && content.holdOpen === true, "tray_drag_out_holds_open")
          shelf._activeDragCount = 0
          testRoot.check(shelf.draggingOut === false && content.trayDraggingOut === false, "tray_drag_out_releases_hold")
          shelf.copyItemRequested(content.trayItems[0])
        }
        testRoot.nextPhase(40)
      } else if (testRoot.phase === 40) {
        if (testRoot.ticksInPhase < 2) return
        testRoot.check(content.coreFeedback === "Copiado al portapapeles.", "tray_copy_fallback")
        notchFrame.grabToImage(res => {
          res.saveToFile(testRoot.shotsDir + "/01b-tray-light.png")
          content.page = "home"
          testRoot.nextPhase(48)
        })
        testRoot.nextPhase(50)
      } else if (testRoot.phase === 48) {
        if (testRoot.ticksInPhase < 3) return
        notchFrame.grabToImage(res => {
          res.saveToFile(testRoot.shotsDir + "/06-home-light.png")
          content.page = "assistant"
          testRoot.nextPhase(23)
        })
        testRoot.nextPhase(50)
      } else if (testRoot.phase === 23) {
        if (testRoot.ticksInPhase < 3) return
        notchFrame.grabToImage(res => {
          res.saveToFile(testRoot.shotsDir + "/07-assistant-light.png")
          win.width = 430
          content.page = "home"
          testRoot.nextPhase(18)
        })
        testRoot.nextPhase(50)
      } else if (testRoot.phase === 18) {
        if (testRoot.ticksInPhase < 4) return
        testRoot.check(content.compactHeader === true, "narrow_compact_header")
        notchFrame.grabToImage(res => {
          res.saveToFile(testRoot.shotsDir + "/08-home-narrow.png")
          content.page = "assistant"
          testRoot.nextPhase(24)
        })
        testRoot.nextPhase(50)
      } else if (testRoot.phase === 24) {
        if (testRoot.ticksInPhase < 4) return
        notchFrame.grabToImage(res => {
          res.saveToFile(testRoot.shotsDir + "/09-assistant-narrow.png")
          win.width = 360
          testRoot.nextPhase(25)
        })
        testRoot.nextPhase(50)
      } else if (testRoot.phase === 25) {
        if (testRoot.ticksInPhase < 4) return
        testRoot.check(content.compactHeader === true, "narrow_360_compact_header")
        const asstItem = testRoot.findPageItem(content)
        const asstScroller = content.chatScroller
        testRoot.check(Boolean(asstItem) && testRoot.pageOverflowPx(asstItem) <= 2, "narrow_360_assistant_no_overflow")
        testRoot.check(Boolean(asstScroller) && asstScroller.contentItem.childrenRect.width <= asstScroller.width + 2, "narrow_360_assistant_flickable_no_overflow")
        content.page = "context"
        testRoot.nextPhase(26)
      } else if (testRoot.phase === 26) {
        if (testRoot.ticksInPhase < 4) return
        const ctxItem = testRoot.findPageItem(content)
        testRoot.check(Boolean(ctxItem) && Boolean(ctxItem.contentItem) && ctxItem.contentItem.childrenRect.width <= ctxItem.width + 2, "narrow_360_context_no_overflow")
        win.width = 840
        testRoot.setLightTheme(false)
        content.page = "assistant"
        testRoot.setFakeMode("stream")
        content.requestTimeoutMs = 5000
        testRoot.nextPhase(31)
      } else if (testRoot.phase === 31) {
        if (helperProc.running || testRoot.ticksInPhase < 2) return
        testRoot.sawStreaming = false
        testRoot.streamingNoRawTags = true
        runner.interval = 75
        content.askMarea("Prueba streaming incremental")
        testRoot.nextPhase(32)
      } else if (testRoot.phase === 32) {
        if (content.aiRunning && testRoot.ticksInPhase < 80) {
          if (content.streamingText.length > 0) {
            testRoot.sawStreaming = true
            if (content.streamingText.indexOf("<mar") !== -1 || content.streamingText.indexOf("<marea_action") !== -1) {
              testRoot.streamingNoRawTags = false
            }
          }
          return
        }
        runner.interval = 150
        const streamLast = content.conversation[content.conversation.length - 1]
        testRoot.check(testRoot.sawStreaming === true, "streaming_deltas_observed")
        testRoot.check(testRoot.streamingNoRawTags === true, "streaming_tags_suppressed")
        testRoot.check(content.streamingText === "", "streaming_cleared_on_done")
        testRoot.check(Boolean(streamLast) && String(streamLast.text || "").indexOf("Segundo bloque limpio.") !== -1, "streaming_final_text_rendered")
        testRoot.setFakeMode("stream_cancel")
        testRoot.capturedDraft = ""
        testRoot.nextPhase(33)
      } else if (testRoot.phase === 33) {
        if (helperProc.running || testRoot.ticksInPhase < 2) return
        runner.interval = 75
        content.askMarea("Prompt stream cancelable")
        testRoot.nextPhase(34)
      } else if (testRoot.phase === 34) {
        if (content.streamingText.indexOf("Texto parcial vivo") === -1 && testRoot.ticksInPhase < 40) return
        testRoot.check(content.aiRunning && content.streamingText.indexOf("Texto parcial vivo") !== -1, "mid_stream_delta_visible")
        content.cancelAiRequest()
        testRoot.nextPhase(35)
      } else if (testRoot.phase === 35) {
        if (content.aiRunning && testRoot.ticksInPhase < 40) return
        runner.interval = 150
        testRoot.check(content.streamingText === "", "mid_stream_cancel_clears_streaming")
        testRoot.check(content.lastTurnOutcome === "cancelled", "mid_stream_cancel_outcome")
        testRoot.check(testRoot.capturedDraft === "Prompt stream cancelable", "mid_stream_cancel_restores_draft")
        testRoot.setFakeMode("save_memory")
        testRoot.nextPhase(36)
      } else if (testRoot.phase === 36) {
        if (helperProc.running || testRoot.ticksInPhase < 2) return
        content.askMarea("Recuerda mi idioma preferido")
        testRoot.nextPhase(37)
      } else if (testRoot.phase === 37) {
        if (content.aiRunning && testRoot.ticksInPhase < 40) return
        const memApr = content.approvals.find(a => a.status === "pending" && a.action && a.action.type === "save_memory")
        testRoot.check(Boolean(memApr) && memApr.action.params.key === "idioma_preferido" && memApr.action.params.noteFile === "memoria.md", "memory_proposal_queued")
        testRoot.pendingMemoryApprovalId = memApr ? memApr.id : ""
        content.page = "decisions"
        if (testRoot.pendingMemoryApprovalId) {
          content.mutateStore({ op: "resolve_approval", approvalId: testRoot.pendingMemoryApprovalId, decision: "reject" })
        }
        testRoot.nextPhase(38)
      } else if (testRoot.phase === 38) {
        if (content.mutateBusy || testRoot.ticksInPhase < 2) return
        testRoot.check(content.savedNotes.every(n => n.name !== "memoria.md"), "memory_reject_no_write")
        content.page = "assistant"
        content.askMarea("Recuerda mi idioma otra vez")
        testRoot.nextPhase(39)
      } else if (testRoot.phase === 39) {
        if (content.aiRunning && testRoot.ticksInPhase < 40) return
        const memApr2 = content.approvals.find(a => a.status === "pending" && a.action && a.action.type === "save_memory")
        testRoot.check(Boolean(memApr2), "memory_second_proposal_queued")
        if (memApr2) {
          content.mutateStore({ op: "resolve_approval", approvalId: memApr2.id, decision: "approve" })
        }
        testRoot.nextPhase(41)
      } else if (testRoot.phase === 41) {
        if (content.mutateBusy || testRoot.ticksInPhase < 2) return
        testRoot.check(content.savedNotes.some(n => n.name === "memoria.md"), "memory_approve_creates_note")
        content.paletteOpen = true
        content.paletteQuery = "Objetivo Beta"
        testRoot.nextPhase(42)
      } else if (testRoot.phase === 42) {
        if ((content.searchBusy || content.searchHits.length === 0) && testRoot.ticksInPhase < 25) return
        testRoot.check(content.searchHits.length > 0 && Boolean(content.searchHits[0].snippet), "fts5_palette_search_hits")
        content.coreScriptPath = testRoot.failCorePath
        content.paletteQuery = "fallo_busqueda"
        testRoot.nextPhase(46)
      } else if (testRoot.phase === 46) {
        if ((content.searchBusy || testRoot.ticksInPhase < 3) && testRoot.ticksInPhase < 25) return
        testRoot.check(!content.searchBusy && content.searchError.indexOf("Error controlado de búsqueda") !== -1, "fts5_search_error_visible")
        testRoot.check(content.searchHits.length === 0, "fts5_search_error_clears_hits")
        content.coreScriptPath = testRoot.realCorePath
        content.paletteQuery = "Objetivo Beta"
        testRoot.nextPhase(47)
      } else if (testRoot.phase === 47) {
        if ((content.searchBusy || content.searchHits.length === 0) && testRoot.ticksInPhase < 25) return
        testRoot.check(!content.searchBusy && content.searchError === "" && content.searchHits.length > 0, "fts5_search_recovers_after_error")
        content.paletteQuery = 'C++ "unclosed OR'
        testRoot.nextPhase(43)
      } else if (testRoot.phase === 43) {
        if ((content.searchBusy || testRoot.ticksInPhase < 4) && testRoot.ticksInPhase < 25) return
        testRoot.check(content.searchError === "", "fts5_special_chars_safe")
        content.paletteQuery = ""
        testRoot.nextPhase(44)
      } else if (testRoot.phase === 44) {
        if (testRoot.ticksInPhase < 2) return
        testRoot.check(content.searchHits.length === 0, "fts5_empty_query_clears")
        content.paletteOpen = false
        content.handleDropUrls(["text:Recorte de prueba drag-out"])
        testRoot.nextPhase(45)
      } else if (testRoot.phase === 45) {
        if (content.mutateBusy || testRoot.ticksInPhase < 3) return
        const shelf2 = testRoot.findItemWithProp(content, "draggingOut")
        const carrier2 = testRoot.findItemWithProp(shelf2, "mareaTraySource")
        testRoot.check(Boolean(carrier2) && String(carrier2.Drag.mimeData["text/plain"] || "").indexOf("Recorte de prueba drag-out") !== -1, "tray_drag_snippet_mime_data")
        // Simulated UI keyboard shortcuts Alt+1..6 and Ctrl+K.
        content.forceActiveFocus()
        testEv.keyClick(Qt.Key_2, Qt.AltModifier, 0)
        testRoot.check(content.page === "assistant", "shortcut_alt2_assistant")
        testEv.keyClick(Qt.Key_3, Qt.AltModifier, 0)
        testRoot.check(content.page === "decisions", "shortcut_alt3_decisions")
        testEv.keyClick(Qt.Key_4, Qt.AltModifier, 0)
        testRoot.check(content.page === "context", "shortcut_alt4_context")
        testEv.keyClick(Qt.Key_5, Qt.AltModifier, 0)
        testRoot.check(content.page === "agenda", "shortcut_alt5_agenda")
        testEv.keyClick(Qt.Key_6, Qt.AltModifier, 0)
        testRoot.check(content.page === "tools", "shortcut_alt6_tools")
        testEv.keyClick(Qt.Key_7, Qt.AltModifier, 0)
        testRoot.check(content.page === "tray", "shortcut_alt7_tray")
        testEv.keyClick(Qt.Key_1, Qt.AltModifier, 0)
        testRoot.check(content.page === "home", "shortcut_alt1_home")
        testEv.keyClick(Qt.Key_K, Qt.ControlModifier, 0)
        testRoot.check(content.paletteOpen === true, "shortcut_ctrl_k_opens_palette")
        testEv.keyClick(Qt.Key_K, Qt.ControlModifier, 0)
        testRoot.check(content.paletteOpen === false, "shortcut_ctrl_k_closes_palette")
        // Simulated Tab traversal & focus ring check on nav buttons.
        const navHome = testRoot.findByObjectName(content, "nav_home")
        const navTray = testRoot.findByObjectName(content, "nav_tray")
        testRoot.check(Boolean(navHome) && navHome.activeFocusOnTab === true, "nav_home_focus_on_tab")
        if (navHome) {
          navHome.forceActiveFocus()
          testEv.keyClick(Qt.Key_Tab, Qt.NoModifier, 0)
        }
        testRoot.check(Boolean(navTray) && navTray.activeFocus === true, "tab_traversal_moves_to_nav_tray")
        if (navTray) navTray.clicked()
        testRoot.nextPhase(60)
      } else if (testRoot.phase === 60) {
        if (testRoot.ticksInPhase < 2) return
        // DropTrayShelf keyboard + button interaction.
        const copyBtn0 = testRoot.findByObjectName(content, "trayCopyBtn_0")
        const attachBtn0 = testRoot.findByObjectName(content, "trayAttachBtn_0")
        const addFileBtn = testRoot.findByObjectName(content, "trayAddFileBtn")
        const pasteBtn = testRoot.findByObjectName(content, "trayPasteBtn")
        const clearBtn = testRoot.findByObjectName(content, "trayClearBtn")
        testRoot.check(Boolean(addFileBtn) && addFileBtn.activeFocusOnTab && Boolean(pasteBtn) && pasteBtn.activeFocusOnTab && Boolean(clearBtn) && clearBtn.activeFocusOnTab, "tray_header_buttons_focusable")
        testRoot.check(Boolean(copyBtn0) && copyBtn0.activeFocusOnTab && Boolean(attachBtn0) && attachBtn0.activeFocusOnTab, "tray_chip_buttons_focusable")
        if (copyBtn0) {
          copyBtn0.forceActiveFocus()
          testRoot.check(copyBtn0.background.border.width === 2, "tray_copy_button_visible_focus_ring")
          testEv.keyClick(Qt.Key_Return, Qt.NoModifier, 0)
        }
        testRoot.nextPhase(61)
      } else if (testRoot.phase === 61) {
        if (testRoot.ticksInPhase < 2) return
        testRoot.check(content.coreFeedback === "Copiado al portapapeles.", "tray_copy_activated_via_return_key")
        const attachBtn0 = testRoot.findByObjectName(content, "trayAttachBtn_0")
        if (attachBtn0) attachBtn0.clicked()
        testRoot.nextPhase(62)
      } else if (testRoot.phase === 62) {
        if (content.mutateBusy || testRoot.ticksInPhase < 2) return
        testRoot.check(content.sources.length >= 2, "tray_attach_button_adds_source")
        const rmBtn0 = testRoot.findByObjectName(content, "trayRemoveBtn_0")
        const prevCount = content.trayItems.length
        if (rmBtn0) rmBtn0.clicked()
        testRoot.nextPhase(63)
      } else if (testRoot.phase === 63) {
        if (content.mutateBusy || testRoot.ticksInPhase < 2) return
        testRoot.check(content.trayItems.length === 1, "tray_remove_button_removes_item")
        const clearBtn = testRoot.findByObjectName(content, "trayClearBtn")
        if (clearBtn) clearBtn.clicked()
        testRoot.nextPhase(64)
      } else if (testRoot.phase === 64) {
        if (content.mutateBusy || testRoot.ticksInPhase < 2) return
        testRoot.check(content.trayItems.length === 0, "tray_clear_button_clears_tray")
        // Navigate to Assistant via nav button click, toggle CanvasCard item via keyboard Space.
        const navAsst = testRoot.findByObjectName(content, "nav_assistant")
        if (navAsst) navAsst.clicked()
        testRoot.nextPhase(65)
      } else if (testRoot.phase === 65) {
        if (testRoot.ticksInPhase < 3) return
        const saveNoteBtn = testRoot.findByObjectName(content, "canvasSaveNoteBtn")
        const checkItem1 = testRoot.findByObjectName(content, "canvasChecklistItem_1")
        testRoot.check(Boolean(saveNoteBtn) && saveNoteBtn.activeFocusOnTab === true, "canvas_save_note_btn_focusable")
        testRoot.check(Boolean(checkItem1) && checkItem1.activeFocusOnTab === true, "canvas_checklist_row_focusable")
        if (checkItem1) {
          checkItem1.forceActiveFocus()
          testRoot.check(checkItem1.border.width === 2, "canvas_checklist_visible_focus_ring")
          testEv.keyClick(Qt.Key_Space, Qt.NoModifier, 0)
        }
        testRoot.nextPhase(66)
      } else if (testRoot.phase === 66) {
        if (content.mutateBusy || testRoot.ticksInPhase < 2) return
        testRoot.check(content.conversation.length >= 2 && content.conversation[1].canvas.items[1].done === true, "canvas_item_toggled_via_keyboard_space")
        // Sala role toggle + execution via real UI buttons.
        const roomBtn = testRoot.findByObjectName(content, "roomModeBtn")
        if (roomBtn) roomBtn.clicked()
        testRoot.nextPhase(67)
      } else if (testRoot.phase === 67) {
        if (testRoot.ticksInPhase < 2) return
        testRoot.check(content.roomMode === true, "sala_mode_toggled_via_ui_click")
        const chip = testRoot.findByObjectName(content, "roomRoleChip_marea-research")
        const beforeHas = content.roomRoleIds.indexOf("marea-research") !== -1
        if (chip) chip.clicked()
        const afterHas = content.roomRoleIds.indexOf("marea-research") !== -1
        testRoot.check(beforeHas !== afterHas || content.roomRoleIds.length === 2, "sala_role_chip_toggled_via_ui")
        if (!afterHas && chip) chip.clicked()
        testRoot.setFakeMode("room")
        testRoot.nextPhase(68)
      } else if (testRoot.phase === 68) {
        if (helperProc.running || testRoot.ticksInPhase < 2) return
        const promptField = testRoot.findByObjectName(content, "aiPromptField")
        const sendBtn = testRoot.findByObjectName(content, "aiSendButton")
        if (promptField) promptField.text = "Plan UI sala"
        if (sendBtn) sendBtn.clicked()
        testRoot.nextPhase(69)
      } else if (testRoot.phase === 69) {
        if (content.aiRunning && testRoot.ticksInPhase < 40) return
        const lastRoom = content.conversation[content.conversation.length - 1]
        testRoot.check(!content.aiRunning && lastRoom && lastRoom.roomContributions && lastRoom.roomContributions.length >= 2, "sala_executed_via_ui_send_button")
        // Agenda / Rutinas: create, Editar, cancel edit, edit model+schedule, run routine, inspect history.
        testEv.keyClick(Qt.Key_5, Qt.AltModifier, 0)
        testRoot.nextPhase(70)
      } else if (testRoot.phase === 70) {
        if (testRoot.ticksInPhase < 3) return
        const newBtn = testRoot.findByObjectName(content, "routineNewBtn")
        if (newBtn) newBtn.clicked()
        testRoot.nextPhase(71)
      } else if (testRoot.phase === 71) {
        if (testRoot.ticksInPhase < 2) return
        testRoot.check(content.routineEditorOpen === true, "routine_editor_opened_via_click")
        const nameField = testRoot.findByObjectName(content, "routineNameField")
        const promptField = testRoot.findByObjectName(content, "routinePromptField")
        const modelChip = testRoot.findByObjectName(content, "routineModelChip_gpt-5.4-mini")
        const dailyBtn = testRoot.findByObjectName(content, "routineSchedDailyBtn")
        const schedVal = testRoot.findByObjectName(content, "routineSchedValField")
        const saveBtn = testRoot.findByObjectName(content, "routineSaveBtn")
        testRoot.check(Boolean(modelChip), "routine_configured_model_chip_present")
        testRoot.check(Boolean(saveBtn) && saveBtn.text === "Crear rutina", "routine_create_button_label")
        if (nameField) nameField.text = "Revisión UI"
        if (promptField) promptField.text = "Resume objetivos"
        if (modelChip) modelChip.clicked()
        if (dailyBtn) dailyBtn.clicked()
        if (schedVal) schedVal.text = "08:30"
        if (content.sources.length > 0) {
          const srcChip = testRoot.findByObjectName(content, "routineSourceChip_" + content.sources[0].id)
          if (srcChip) srcChip.clicked()
        }
        if (saveBtn) saveBtn.clicked()
        testRoot.nextPhase(72)
      } else if (testRoot.phase === 72) {
        if (content.mutateBusy || testRoot.ticksInPhase < 2) return
        testRoot.check(content.routines.length === 1 && content.routines[0].name === "Revisión UI" && content.routines[0].model === "gpt-5.4-mini" && content.routines[0].scheduleKind === "daily_hhmm" && content.routines[0].scheduleValue === "08:30", "routine_created_with_model_schedule_sources")
        const editBtn = testRoot.findByObjectName(content, "routineEditBtn_0")
        if (editBtn) editBtn.clicked()
        testRoot.nextPhase(73)
      } else if (testRoot.phase === 73) {
        if (testRoot.ticksInPhase < 2) return
        const nameField = testRoot.findByObjectName(content, "routineNameField")
        const saveBtn = testRoot.findByObjectName(content, "routineSaveBtn")
        const cancelBtn = testRoot.findByObjectName(content, "routineCancelEditBtn")
        testRoot.check(content.routineEditorOpen === true && content.editingRoutineId === content.routines[0].id, "routine_edit_populated_id")
        testRoot.check(Boolean(nameField) && nameField.text === "Revisión UI" && Boolean(saveBtn) && saveBtn.text === "Guardar cambios", "routine_edit_populated_fields_and_label")
        if (nameField) nameField.text = "Cancelada"
        if (cancelBtn) cancelBtn.clicked()
        testRoot.nextPhase(74)
      } else if (testRoot.phase === 74) {
        if (testRoot.ticksInPhase < 2) return
        testRoot.check(content.routineEditorOpen === false && content.routines[0].name === "Revisión UI", "routine_cancel_edit_keeps_original")
        const editBtn = testRoot.findByObjectName(content, "routineEditBtn_0")
        if (editBtn) editBtn.clicked()
        testRoot.nextPhase(75)
      } else if (testRoot.phase === 75) {
        if (testRoot.ticksInPhase < 2) return
        const nameField = testRoot.findByObjectName(content, "routineNameField")
        const modelChip = testRoot.findByObjectName(content, "routineModelChip_gpt-5.4")
        const intervalBtn = testRoot.findByObjectName(content, "routineSchedIntervalBtn")
        const schedVal = testRoot.findByObjectName(content, "routineSchedValField")
        const saveBtn = testRoot.findByObjectName(content, "routineSaveBtn")
        if (nameField) nameField.text = "Revisión Editada"
        if (modelChip) modelChip.clicked()
        if (intervalBtn) intervalBtn.clicked()
        if (schedVal) schedVal.text = "4"
        if (saveBtn) saveBtn.clicked()
        testRoot.nextPhase(76)
      } else if (testRoot.phase === 76) {
        if (content.mutateBusy || testRoot.ticksInPhase < 2) return
        testRoot.check(content.routines[0].name === "Revisión Editada" && content.routines[0].model === "gpt-5.4" && content.routines[0].scheduleKind === "interval_hours" && content.routines[0].scheduleValue === "4", "routine_edited_model_and_schedule")
        testRoot.setFakeMode("ok")
        testRoot.nextPhase(77)
      } else if (testRoot.phase === 77) {
        if (helperProc.running || testRoot.ticksInPhase < 2) return
        const runBtn = testRoot.findByObjectName(content, "routineRunBtn_0")
        if (runBtn) runBtn.clicked()
        testRoot.nextPhase(78)
      } else if (testRoot.phase === 78) {
        if (content.aiRunning && testRoot.ticksInPhase < 40) return
        const rtn = content.routines[0]
        testRoot.check(!content.aiRunning && Boolean(rtn) && Array.isArray(rtn.history) && rtn.history.length >= 1 && rtn.history[0].status === "ok" && rtn.history[0].model === "gpt-5.4" && Boolean(rtn.history[0].sessionId), "routine_run_recorded_history")
        testEv.keyClick(Qt.Key_5, Qt.AltModifier, 0)
        testRoot.nextPhase(79)
      } else if (testRoot.phase === 79) {
        if (testRoot.ticksInPhase < 3) return
        const histBtn = testRoot.findByObjectName(content, "routineHistoryBtn_0")
        testRoot.check(Boolean(histBtn) && histBtn.visible === true, "routine_history_toggle_visible")
        if (histBtn) histBtn.clicked()
        testRoot.nextPhase(80)
      } else if (testRoot.phase === 80) {
        if (testRoot.ticksInPhase < 2) return
        const histList = testRoot.findByObjectName(content, "routineHistoryList_0")
        const openSessBtn = testRoot.findByObjectName(content, "routineHistoryOpenSessionBtn_0_0")
        testRoot.check(Boolean(histList) && histList.visible === true && Boolean(openSessBtn) && openSessBtn.visible === true, "routine_history_expanded_with_open_session")
        if (openSessBtn) openSessBtn.clicked()
        testRoot.nextPhase(81)
      } else if (testRoot.phase === 81) {
        if (content.mutateBusy || testRoot.ticksInPhase < 2) return
        testRoot.check(content.page === "assistant" && content.activeSessionId === content.routines[0].history[0].sessionId, "routine_history_open_session_switches_to_session")
        // Verify Folder Tray whole-folder drag-out multi-URI and Context unified conversations/graph button
        content.mutateStore({ op: "add_tray_file", path: testRoot.notesFilePath })
        content.mutateStore({ op: "add_tray_snippet", text: "Segundo recorte carpeta" })
        testRoot.nextPhase(82)
      } else if (testRoot.phase === 82) {
        if (content.mutateBusy || testRoot.ticksInPhase < 2) return
        content.page = "tray"
        testRoot.nextPhase(83)
      } else if (testRoot.phase === 83) {
        if (testRoot.ticksInPhase < 2) return
        const folderCard = testRoot.findByObjectName(content, "trayFolderCard")
        const folderCarrier = testRoot.findByObjectName(content, "trayFolderDragCarrier")
        testRoot.check(Boolean(folderCard) && Boolean(folderCarrier) && String(folderCarrier.Drag.mimeData["text/uri-list"] || "").indexOf("file://") === 0 && String(folderCarrier.Drag.mimeData["text/plain"] || "").indexOf("Segundo recorte carpeta") !== -1, "tray_folder_drag_carrier_and_multi_mime")
        content.page = "context"
        testRoot.nextPhase(84)
      } else if (testRoot.phase === 84) {
        if (testRoot.ticksInPhase < 2) return
        const convTabBtn = testRoot.findByObjectName(content, "ctxTabConversationsBtn")
        const graphBtn = testRoot.findByObjectName(content, "contextGraphBtn")
        testRoot.check(Boolean(convTabBtn) && Boolean(graphBtn), "context_tabs_and_graph_btn_present")
        if (convTabBtn) convTabBtn.clicked()
        content.mutateStore({ op: "create_session", name: "Sesión para acumular" })
        testRoot.nextPhase(85)
      } else if (testRoot.phase === 85) {
        if (content.mutateBusy || testRoot.ticksInPhase < 2) return
        let attachBtn = null
        const convs = content.agentConversations || []
        for (let i = 0; i < convs.length; i++) {
          if (convs[i]?.id !== content.activeSessionId) {
            attachBtn = testRoot.findByObjectName(content, "ctxAttachConvBtn_" + i)
            if (attachBtn) break
          }
        }
        testRoot.check(Boolean(attachBtn) && convs.length >= 2, "context_unified_conversations_listed")
        if (attachBtn) attachBtn.clicked()
        testRoot.nextPhase(86)
      } else if (testRoot.phase === 86) {
        if (content.mutateBusy || testRoot.ticksInPhase < 2) return
        const refs = content.activeSession?.attachedConversationRefs ?? []
        testRoot.check(refs.length >= 1, "context_conversation_accumulated_in_session")
        content.handleDropUrls(["file://" + testRoot.homeDir + "/foto playa.png", "file://" + testRoot.homeDir + "/pista.mp3"])
        testRoot.nextPhase(87)
      } else if (testRoot.phase === 87) {
        if ((content.mutateBusy || (content.trayItems || []).length < 3 || testRoot.ticksInPhase < 3) && testRoot.ticksInPhase < 40) return
        const imgCard = testRoot.findByObjectName(content, "trayFolderCard_images") || testRoot.findByObjectName(content, "trayFolderCard")
        const musCard = testRoot.findByObjectName(content, "trayFolderCard_music")
        const drawer = testRoot.findByObjectName(content, "trayFolderDrawer")
        const allCarrier = testRoot.findByObjectName(content, "trayFolderDragCarrier")
        const uriStr = allCarrier ? String(allCarrier.Drag.mimeData["text/uri-list"] || "") : ""
        testRoot.check(Boolean(imgCard) && Boolean(musCard) && Boolean(drawer) && uriStr.indexOf("foto%20playa.png") !== -1, "tray_category_folders_and_encoded_uris")
        // Verify Quick Look button opens Quick Look card cleanly & idle Chromium player stays hidden
        const qlBtn = testRoot.findByObjectName(content, "trayQuickLookBtn_0")
        if (qlBtn) qlBtn.clicked()
        const qlCard = testRoot.findByObjectName(content, "trayQuickLookCard")
        testRoot.check(Boolean(qlBtn) && Boolean(qlCard) && qlCard.visible === true, "tray_quick_look_opens")
        testRoot.check(content._isAudiblePlayer({ identity: "Chromium", isPlaying: false, trackTitle: "Chromium" }) === false, "chromium_idle_hidden")
        testRoot.check(content._isAudiblePlayer({ identity: "Chromium", isPlaying: true, trackTitle: "Lo-Fi Radio" }) === true, "chromium_active_audio_shown")
        if (qlBtn) qlBtn.clicked()
        if (testRoot.shotsDir) notchFrame.grabToImage(res => res.saveToFile(testRoot.shotsDir + "/01c-tray-folders.png"))
        testRoot.nextPhase(870)
      } else if (testRoot.phase === 870) {
        if (testRoot.ticksInPhase < 3) return
        // Clicking "+ Archivo" inside Tray must keep page === "tray" and open inline tray picker!
        const addBtn = testRoot.findByObjectName(content, "trayAddFileBtn")
        if (addBtn) addBtn.clicked()
        testRoot.nextPhase(88)
      } else if (testRoot.phase === 88) {
        if (testRoot.ticksInPhase < 2) return
        const inlineBrowser = testRoot.findByObjectName(content, "trayInlineFileBrowser")
        testRoot.check(content.page === "tray" && content.fileBrowserOpen === true && Boolean(inlineBrowser) && inlineBrowser.visible === true, "tray_add_file_stays_in_tray_inline")
        // Verify batch removal removes dragged items cleanly
        const batchIds = (content.trayItems || []).slice(0, 2).map(it => it.id)
        content.mutateStore({ op: "remove_tray_batch", trayIds: batchIds })
        testRoot.nextPhase(89)
      } else if (testRoot.phase === 89) {
        if (content.mutateBusy || testRoot.ticksInPhase < 2) return
        testRoot.check((content.trayItems || []).length <= 1, "tray_remove_batch_clears_dropped_items")
        testRoot.nextPhase(19)
      } else if (testRoot.phase === 19) {
        console.log("TESTS_DONE passed=" + testRoot.passed + " failed=" + testRoot.failed)
        Qt.quit()
      }
  }
}
""",
            encoding="utf-8",
        )

        env = dict(os.environ)
        env.pop("WAYLAND_DISPLAY", None)
        env.pop("DISPLAY", None)
        env.pop("DBUS_SESSION_BUS_ADDRESS", None)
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
                "MAREA_FAIL_CORE_PATH": str(fail_search_core),
                "MAREA_SHOTS_DIR": str(shots_dir),
                "MAREA_FAKE_MODE_FILE": str(mode_file),
                "MAREA_WPCTL_BIN": str(fake_wpctl),
                "MAREA_WPCTL_MODE_FILE": str(wpctl_mode_file),
                "MAREA_WPCTL_STATE_FILE": str(wpctl_state_file),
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
        timed_out = threading.Event()
        def _kill_on_timeout() -> None:
            timed_out.set()
            proc.kill()
        killer = threading.Timer(120.0, _kill_on_timeout)
        killer.start()
        try:
            for line in proc.stdout:
                lines.append(line.rstrip())
                if "TESTS_DONE" in line:
                    break
        finally:
            killer.cancel()
            proc.terminate()
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait(timeout=3)
        if timed_out.is_set():
            print("HARNESS PROCESS TIMED OUT (120s)")

        output = "\n".join(lines)
        print(output)

        # Fail on any Marea QML warning/error (including nested plugin/pages/*.qml).
        page_tags = tuple(p.name for p in (PLUGIN_DIR / "pages").glob("*.qml"))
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
                    "pages/",
                    "shell.qml",
                    *page_tags,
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
            memory_note = data_dir / "notes/memoria.md"
            if not memory_note.is_file():
                print(f"MISSING MEMORY NOTE: {memory_note}")
                return 1
            mem_body = memory_note.read_text(encoding="utf-8")
            if "<!-- marea:key=idioma_preferido -->" not in mem_body or "Responder siempre en español." not in mem_body:
                print(f"INVALID MEMORY NOTE CONTENT: {mem_body}")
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
