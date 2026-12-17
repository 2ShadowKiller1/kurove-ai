import QtQuick
import QtQuick.Controls.Basic as Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import qs.Commons
import qs.Commons as Commons
import "." as Marea
import "MareaFormat.js" as MareaFormat

Item {
  id: root

  required property QtObject bar
  required property string shape
  required property bool expanded
  required property string lastWeatherStatus
  property string coreScriptPath: Qt.resolvedUrl("marea_core.py").toString().replace(/^file:\/\//, "")
  property int requestTimeoutMs: 120000
  property string page: "home"
  property real fullness: 1

  signal shapeSelected(string value)
  signal weatherReceived(string value)
  signal openDesktopWorkspace()
  signal restoreDraft(string draft)
  signal clearDraft()
  signal dismissed()

  readonly property color themedSurface: Commons.Color.popups.background
  readonly property color surface: Qt.rgba(themedSurface.r, themedSurface.g, themedSurface.b, 0.98)
  readonly property color ink: Commons.Color.popups.text
  readonly property color muted: shade(ink, 0.66)
  readonly property color rim: shade(ink, 0.16)
  readonly property color cardFill: shade(ink, 0.06)
  readonly property color buttonFill: shade(ink, 0.11)
  readonly property color hoverFill: shade(ink, 0.19)
  readonly property color selectedFill: shade(Commons.Color.accent, 0.34)
  readonly property color accentInk: Commons.Color.accent
  readonly property color warnTint: Commons.Color.warning ?? "#c4a35a"
  readonly property color errTint: Commons.Color.urgent ?? "#a55555"
  readonly property var locale: Qt.locale("es_PE")
  readonly property var weatherParts: lastWeatherStatus.split(/\s*·\s*/)
  readonly property int cornerPx: root.shape === "square" ? 0 : Style.space(12)
  readonly property var week: {
    const now = clock.date
    const monday = now.getDate() - (now.getDay() + 6) % 7
    return Array.from({ length: 7 }, (_, day) =>
      new Date(now.getFullYear(), now.getMonth(), monday + day))
  }

  // Keep the notch open whenever the user is typing, waiting for Codex, or editing drawers.
  readonly property bool aiRunning: aiRequest.running || pendingPromptText !== ""
  readonly property bool holdOpen: aiRunning || editingInput || fileBrowserOpen || roleEditorOpen || confirmWipeOpen || sessionRenameOpen || quickNoteOpen || routineEditorOpen || paletteOpen
  readonly property bool mutateBusy: mutateProc.running
  property bool editingInput: false
  property var chatScroller: null

  // Shared persisted workspace state loaded asynchronously via marea_core.py.
  property var snapshot: null
  property var sessions: snapshot?.sessions ?? []
  property var roles: snapshot?.roles ?? []
  property var sources: snapshot?.sources ?? []
  property var trayItems: snapshot?.tray ?? []
  property var savedNotes: snapshot?.notes ?? []
  property var routines: snapshot?.routines ?? []
  property var approvals: snapshot?.approvals ?? []
  property var auditEntries: snapshot?.audit ?? []
  property int pendingApprovalsCount: snapshot?.pendingApprovalsCount ?? 0
  property var runtimesInfo: snapshot?.runtimes ?? ({ codexReady: false, models: [], runtimes: [], defaultModel: "", defaultEffort: "medium" })
  property string activeSessionId: snapshot?.activeSessionId ?? ""
  readonly property var activeSession: findById(sessions, activeSessionId) ?? (sessions.length > 0 ? sessions[0] : null)
  readonly property var activeRole: findById(roles, activeSession?.roleId ?? "") ?? (roles.length > 0 ? roles[0] : null)
  readonly property var conversation: activeSession?.messages ?? []
  readonly property var availableModels: runtimesInfo?.models ?? []
  readonly property string activeModelId: (activeSession?.model || activeRole?.model || runtimesInfo?.defaultModel || "")
  readonly property string activeEffort: (activeSession?.reasoningEffort || activeRole?.reasoningEffort || runtimesInfo?.defaultEffort || "medium")
  readonly property string storageWarning: snapshot?.storageWarning ?? ""

  // Collaborative Room & Rich Assistant UI state.
  property bool roomMode: false
  property var roomRoleIds: ["marea-research", "marea-writer", "marea-lead"]
  property var roomLiveSteps: []
  property var expandedRoomMessageIds: ({})
  property string inspectedSourceKey: ""

  // Transient UI state.
  property var reminders: []
  property string reminderFeedback: ""
  property string pendingPromptText: ""
  property string lastSubmittedDraft: ""
  property string aiFeedback: ""
  property string aiFeedbackTone: "muted" // muted | warn | error
  property string aiStreamStatus: ""
  property string lastTurnOutcome: ""
  property bool aiTimedOut: false
  property bool aiCancelledByUser: false
  property string coreFeedback: ""
  property bool sessionRenameOpen: false
  property bool roleEditorOpen: false
  property string editingRoleId: ""
  property bool fileBrowserOpen: false
  property var dirListing: ({ path: "", parent: "", home: "", notesDir: "", entries: [] })
  property bool confirmWipeOpen: false
  property bool quickNoteOpen: false
  property string previewNoteName: ""
  property bool routineEditorOpen: false
  property string editingRoutineId: ""
  property bool paletteOpen: false
  property string paletteQuery: ""
  property int mediaTick: 0
  property int desiredHeight: Math.max(Style.space(220), layoutRoot.implicitHeight)

  // Live local media player (passive MPRIS binding; position ticks only while Home is open and playing).
  readonly property var mprisPlayers: Mpris.players ? Mpris.players.values : []
  readonly property var activePlayer: {
    for (let i = 0; i < mprisPlayers.length; i++) {
      const p = mprisPlayers[i]
      if (p && p.isPlaying) return p
    }
    for (let i = 0; i < mprisPlayers.length; i++) {
      const p = mprisPlayers[i]
      if (p && (p.trackTitle || p.trackArtist)) return p
    }
    return null
  }
  readonly property bool hasMedia: !!activePlayer && Boolean(activePlayer.trackTitle || activePlayer.trackArtist)
  readonly property bool hasTrackProgress: hasMedia &&
    Boolean(activePlayer?.positionSupported && activePlayer?.lengthSupported && Number(activePlayer?.length ?? 0) > 0)
  readonly property real trackLengthSec: hasTrackProgress ? Number(activePlayer?.length ?? 0) : 0
  readonly property real trackPosSec: {
    void root.mediaTick
    if (!hasTrackProgress) return 0
    return Math.max(0, Math.min(trackLengthSec, Number(activePlayer?.position ?? 0)))
  }

  implicitWidth: Math.min(Style.space(820), parent?.width ?? Style.space(820))
  implicitHeight: desiredHeight

  Component.onCompleted: refreshSnapshot()

  onExpandedChanged: {
    if (expanded) {
      refreshSnapshot()
      if (page === "agenda" && !reminderList.running) reminderList.running = true
    } else {
      fileBrowserOpen = false
      roleEditorOpen = false
      confirmWipeOpen = false
      sessionRenameOpen = false
      quickNoteOpen = false
      routineEditorOpen = false
      paletteOpen = false
    }
  }

  onPageChanged: {
    coreFeedback = ""
    if (page === "agenda" && !reminderList.running) reminderList.running = true
    if (page === "assistant") scrollConversationToEnd()
  }

  onRolesChanged: syncRoomDefaults()

  function syncRoomDefaults() {
    if (!Array.isArray(roles) || roles.length === 0) return
    const valid = new Set(roles.map(r => r.id))
    let kept = (roomRoleIds || []).filter(id => valid.has(id))
    if (kept.length >= 2) {
      if (kept.length !== roomRoleIds.length) roomRoleIds = kept
      return
    }
    const defaults = []
    for (let i = 0; i < roles.length && defaults.length < 3; i++) {
      if (roles[i].id !== "marea-lead") defaults.push(roles[i].id)
    }
    if (valid.has("marea-lead")) defaults.push("marea-lead")
    roomRoleIds = defaults
  }

  function asList(v) {
    return (v && typeof v !== "string" && typeof v.length === "number") ? v : []
  }

  function findById(list, idValue) {
    if (!asList(list).length || !idValue) return null
    for (let i = 0; i < list.length; i++) {
      if (list[i] && list[i].id === idValue) return list[i]
    }
    return null
  }

  function hasSourceAttached(sourceId) {
    const attached = activeSession?.attachedSourceIds ?? []
    return attached.indexOf(sourceId) !== -1
  }

  function approvalForId(aid) {
    return findById(approvals, aid)
  }

  function sourceSnippetForName(name) {
    const clean = String(name || "")
    const src = sources.find(s => s.name === clean)
    const note = savedNotes.find(n => n.name === clean)
    const tray = trayItems.find(t => t.name === clean)
    if (src && note) return { name: clean, path: src.path, preview: note.preview || note.excerpt }
    if (src && tray) return { name: clean, path: src.path, preview: tray.preview }
    if (src) return { name: clean, path: src.path, preview: "Archivo local autorizado (" + src.sizeBytes + " B)." }
    return { name: clean, path: "", preview: "Fuente citada de esta sesión." }
  }

  function shade(tint, amount) {
    return Qt.rgba(surface.r + (tint.r - surface.r) * amount,
                   surface.g + (tint.g - surface.g) * amount,
                   surface.b + (tint.b - surface.b) * amount, 1)
  }

  function copyPlainText(value) {
    clipboardSink.text = String(value || "")
    clipboardSink.selectAll()
    clipboardSink.copy()
    coreFeedback = "Copiado al portapapeles."
  }

  function scrollConversationToEnd() {
    Qt.callLater(() => {
      if (root.chatScroller)
        root.chatScroller.contentY = Math.max(0, root.chatScroller.contentHeight - root.chatScroller.height)
    })
  }

  function refreshSnapshot() {
    if (!snapshotProc.running) snapshotProc.running = true
  }

  property var mutationQueue: []

  function mutateStore(payload) {
    coreFeedback = ""
    if (mutateProc.running) {
      mutationQueue = mutationQueue.concat([payload])
      return
    }
    mutateProc.pendingPayload = JSON.stringify(payload) + "\n"
    mutateProc.running = true
  }

  function openBrowserAt(path) {
    dirProc.command = ["python3", root.coreScriptPath, "list-dir", "--path", String(path || "")]
    dirProc.running = true
    fileBrowserOpen = true
  }

  function handleDropUrls(urls) {
    if (!urls) return
    const arr = Array.isArray(urls) ? urls : [urls]
    for (let i = 0; i < arr.length; i++) {
      const val = String(arr[i] || "").trim()
      if (!val) continue
      if (val.indexOf("text:") === 0) {
        mutateStore({ op: "add_tray_snippet", text: val.slice(5) })
      } else {
        mutateStore({ op: "add_tray_file", path: val })
      }
    }
  }

  function pasteFromClipboard() {
    if (pasteProc.running) return
    pasteProc.running = true
  }

  function toggleRoomRole(rid) {
    let next = (roomRoleIds || []).slice()
    const idx = next.indexOf(rid)
    if (idx !== -1) {
      if (next.length <= 2) {
        coreFeedback = "La sala necesita al menos 2 roles."
        return
      }
      next.splice(idx, 1)
    } else {
      if (next.length >= 4) next.shift()
      next.push(rid)
    }
    roomRoleIds = next
  }

  function roomRoleActive(rid) {
    return (roomRoleIds || []).indexOf(rid) !== -1
  }

  function selectedRoomRoleObjects() {
    const out = []
    for (let i = 0; i < (roomRoleIds || []).length; i++) {
      const r = findById(roles, roomRoleIds[i])
      if (r) out.push(r)
    }
    return out
  }

  function askMarea(text) {
    const question = String(text || "").trim().slice(0, 4000)
    if (!question || aiRequest.running) return
    aiTimedOut = false
    aiCancelledByUser = false
    lastTurnOutcome = ""
    roomLiveSteps = []
    aiFeedbackTone = "muted"
    const useRoom = root.roomMode && selectedRoomRoleObjects().length >= 2
    aiFeedback = useRoom ? "Iniciando sala colaborativa con Codex…" : "Iniciando consulta segura con Codex…"
    aiStreamStatus = aiFeedback
    pendingPromptText = question
    lastSubmittedDraft = question
    clearDraft()
    const req = {
      sessionId: activeSessionId,
      prompt: question,
      model: activeSession?.model || activeRole?.model || "",
      reasoningEffort: activeEffort,
      timeoutSec: Math.max(1, Math.round(root.requestTimeoutMs / 1000))
    }
    if (useRoom) req.roleIds = root.roomRoleIds.slice()
    aiRequest.pendingPayload = JSON.stringify(req) + "\n"
    aiRequest.command = ["python3", root.coreScriptPath, useRoom ? "run-room" : "run-turn", "--stdin-json"]
    aiRequest.running = true
    scrollConversationToEnd()
  }

  function askRoom(text) {
    const prev = roomMode
    roomMode = true
    askMarea(text)
    if (!aiRequest.running) roomMode = prev
  }

  function runRoutineNow(routineId) {
    if (aiRequest.running || !routineId) return
    aiTimedOut = false
    aiCancelledByUser = false
    lastTurnOutcome = ""
    roomLiveSteps = []
    aiFeedbackTone = "muted"
    aiFeedback = "Ejecutando rutina visible…"
    aiStreamStatus = aiFeedback
    aiRequest.pendingPayload = ""
    aiRequest.command = ["python3", root.coreScriptPath, "run-routine", "--routine-id", String(routineId)]
    aiRequest.running = true
  }

  function cancelAiRequest() {
    if (!aiRequest.running) return
    aiCancelledByUser = true
    aiTimedOut = false
    requestTimeout.stop()
    aiRequest.running = false
    pendingPromptText = ""
    aiStreamStatus = ""
    roomLiveSteps = []
    aiFeedbackTone = "warn"
    aiFeedback = "Consulta cancelada. Puedes editar tu mensaje o enviarlo de nuevo."
    lastTurnOutcome = "cancelled"
    if (lastSubmittedDraft !== "") restoreDraft(lastSubmittedDraft)
  }

  function launch(command) {
    if (!bar || systemAction.running) return
    systemAction.command = command
    dismissed()
    systemAction.start()
  }

  function cycleModel(step) {
    if (!availableModels || availableModels.length === 0) return
    const ids = availableModels.map(m => m.id)
    const idx = ids.indexOf(activeModelId)
    const nextIdx = (idx < 0 ? 0 : (idx + step + ids.length) % ids.length)
    mutateStore({ op: "update_session", sessionId: activeSessionId, model: ids[nextIdx] })
  }

  function cycleEffort() {
    const order = ["low", "medium", "high"]
    const idx = order.indexOf(activeEffort)
    const next = order[(idx + 1) % order.length]
    mutateStore({ op: "update_session", sessionId: activeSessionId, reasoningEffort: next })
  }

  function cycleSession(step) {
    if (!sessions || sessions.length <= 1) return
    const ids = sessions.map(s => s.id)
    const idx = Math.max(0, ids.indexOf(activeSessionId))
    const nextIdx = (idx + step + ids.length) % ids.length
    mutateStore({ op: "select_session", sessionId: ids[nextIdx] })
  }

  function cycleRole(step) {
    if (!roles || roles.length <= 1) return
    const ids = roles.map(r => r.id)
    const idx = Math.max(0, ids.indexOf(activeRole?.id ?? ""))
    const nextIdx = (idx + step + ids.length) % ids.length
    mutateStore({ op: "update_session", sessionId: activeSessionId, roleId: ids[nextIdx] })
  }

  function effortLabel(effort) {
    return effort === "low" ? "Rápido" : effort === "high" ? "Profundo" : "Equilibrado"
  }

  function toggleRoomExpanded(msgId) {
    const next = Object.assign({}, expandedRoomMessageIds)
    next[msgId] = !next[msgId]
    expandedRoomMessageIds = next
  }

  function canvasMarkdown(canvasObj) {
    if (!canvasObj) return ""
    const lines = ["# " + String(canvasObj.title || "Lienzo")]
    if (canvasObj.subtitle) lines.push("", String(canvasObj.subtitle))
    const metrics = asList(canvasObj.metrics)
    if (metrics.length > 0) {
      lines.push("")
      for (let i = 0; i < metrics.length; i++)
        lines.push("- **" + metrics[i].label + ":** " + metrics[i].value)
    }
    const citems = asList(canvasObj.items)
    if (citems.length > 0) {
      lines.push("")
      for (let i = 0; i < citems.length; i++) {
        const it = citems[i]
        const prefix = canvasObj.kind === "checklist" ? (it.done ? "- [x] " : "- [ ] ") : "- "
        lines.push(prefix + it.text + (it.note ? " — " + it.note : ""))
      }
    }
    const cols = asList(canvasObj.columns)
    const rows = asList(canvasObj.rows)
    if (cols.length >= 2 && rows.length > 0) {
      lines.push("", "| " + cols.join(" | ") + " |")
      lines.push("| " + Array.from({ length: cols.length }, () => "---").join(" | ") + " |")
      for (let r = 0; r < rows.length; r++) {
        const rowArr = asList(rows[r])
        lines.push("| " + Array.from({ length: rowArr.length }, (_, k) => rowArr[k]).join(" | ") + " |")
      }
    }
    return lines.join("\n")
  }

  function paletteItems() {
    const q = paletteQuery.trim().toLowerCase()
    const items = []
    function pushItem(kind, title, sub, act) {
      if (!q || title.toLowerCase().includes(q) || sub.toLowerCase().includes(q) || kind.toLowerCase().includes(q))
        items.push({ kind: kind, title: title, sub: sub, act: act })
    }
    pushItem("Vista", "Inicio · Nook y Bandeja", "Reproductor, calendario, recortes y atajos", { type: "page", value: "home" })
    pushItem("Vista", "Marea AI · Chat y Sala", "Conversación, roles editables y Lienzo", { type: "page", value: "assistant" })
    pushItem("Vista", "Decisiones · Aprobaciones", "Solicitudes pendientes y auditoría", { type: "page", value: "decisions" })
    pushItem("Vista", "Contexto · Fuentes y Notas", "Archivos locales y notas guardadas", { type: "page", value: "context" })
    pushItem("Vista", "Agenda · Recordatorios y Rutinas", "Calendario mensual, avisos y rutinas", { type: "page", value: "agenda" })
    pushItem("Acción", "Nueva sesión de chat", "Crear conversación independiente", { type: "new_session" })
    pushItem("Acción", "Activar modo Sala colaborativa", "Combinar varios roles sobre un objetivo", { type: "room_mode" })
    pushItem("Acción", "Pegar del portapapeles a Bandeja", "Solo lectura explícita mediante wl-paste", { type: "paste_tray" })
    for (let i = 0; i < sessions.length; i++) {
      const s = sessions[i]
      pushItem("Sesión", String(s.name || ""), (s.messages?.length ?? 0) + " mensajes", { type: "session", id: s.id })
    }
    for (let i = 0; i < roles.length; i++) {
      const r = roles[i]
      pushItem("Rol", r.glyph + " " + r.name, r.title, { type: "role", id: r.id })
    }
    for (let i = 0; i < savedNotes.length; i++) {
      const n = savedNotes[i]
      pushItem("Nota", n.name, n.preview || "Nota local en Marea", { type: "note", name: n.name })
    }
    for (let i = 0; i < routines.length; i++) {
      const rtn = routines[i]
      pushItem("Rutina", rtn.name, rtn.prompt, { type: "routine", id: rtn.id })
    }
    return items.slice(0, 14)
  }

  function runPaletteAction(act) {
    paletteOpen = false
    if (!act) return
    if (act.type === "page") root.page = act.value
    else if (act.type === "new_session") {
      root.page = "assistant"
      root.mutateStore({ op: "create_session", name: "Sesión " + (root.sessions.length + 1), roleId: root.activeRole?.id ?? "marea-lead" })
    } else if (act.type === "room_mode") {
      root.roomMode = true
      root.page = "assistant"
    } else if (act.type === "paste_tray") {
      root.pasteFromClipboard()
    } else if (act.type === "session") {
      root.mutateStore({ op: "select_session", sessionId: act.id })
      root.page = "assistant"
    } else if (act.type === "role") {
      root.roomMode = false
      root.mutateStore({ op: "update_session", sessionId: root.activeSessionId, roleId: act.id })
      root.page = "assistant"
    } else if (act.type === "note") {
      root.previewNoteName = act.name
      root.page = "context"
    } else if (act.type === "routine") {
      root.page = "agenda"
      root.runRoutineNow(act.id)
    }
  }

  // Hidden helper for clean clipboard copy without external process spawn.
  TextEdit {
    id: clipboardSink
    visible: false
    width: 0
    height: 0
  }

  // Keyboard shortcuts across pages and palette.
  Shortcut { sequence: "Ctrl+K"; enabled: root.expanded; onActivated: { root.paletteQuery = ""; root.paletteOpen = !root.paletteOpen } }
  Shortcut { sequence: "Alt+1"; enabled: root.expanded; onActivated: root.page = "home" }
  Shortcut { sequence: "Alt+2"; enabled: root.expanded; onActivated: root.page = "assistant" }
  Shortcut { sequence: "Alt+3"; enabled: root.expanded; onActivated: root.page = "decisions" }
  Shortcut { sequence: "Alt+4"; enabled: root.expanded; onActivated: root.page = "context" }
  Shortcut { sequence: "Alt+5"; enabled: root.expanded; onActivated: root.page = "agenda" }
  Shortcut { sequence: "Alt+6"; enabled: root.expanded; onActivated: root.page = "tools" }

  Timer {
    id: systemAction
    property string command
    interval: Style.duration(150) + 50
    onTriggered: root.bar?.run(command)
  }

  SystemClock {
    id: clock
    precision: SystemClock.Minutes
  }

  Timer {
    interval: 1000
    repeat: true
    running: root.expanded && root.page === "home" && root.hasTrackProgress && Boolean(root.activePlayer?.isPlaying)
    onTriggered: root.mediaTick++
  }

  Process {
    id: snapshotProc
    command: ["python3", root.coreScriptPath, "snapshot"]
    stdout: StdioCollector { id: snapshotOut; waitForEnd: true }
    stderr: StdioCollector { id: snapshotErr; waitForEnd: true }
    onExited: (code, exitStatus) => {
      if (code === 0 && exitStatus === 0) {
        try {
          root.snapshot = JSON.parse(snapshotOut.text)
        } catch (e) {
          root.coreFeedback = "No se pudo leer el estado local de Marea."
        }
      } else {
        const err = snapshotErr.text.trim()
        if (err) root.coreFeedback = err.slice(0, 180)
      }
    }
  }

  Process {
    id: mutateProc
    property string pendingPayload: ""
    command: ["python3", root.coreScriptPath, "mutate", "--stdin-json"]
    stdinEnabled: true
    stdout: StdioCollector { id: mutateOut; waitForEnd: true }
    stderr: StdioCollector { id: mutateErr; waitForEnd: true }
    onStarted: {
      if (pendingPayload !== "") {
        write(pendingPayload)
        pendingPayload = ""
      }
    }
    onExited: (code, exitStatus) => {
      try {
        const res = JSON.parse(mutateOut.text)
        if (res.snapshot) root.snapshot = res.snapshot
        if (res.message) root.coreFeedback = String(res.message).slice(0, 220)
        if (!res.ok && !res.message) root.coreFeedback = "No se pudo completar la operación."
      } catch (e) {
        const err = mutateErr.text.trim()
        root.coreFeedback = err ? err.slice(0, 180) : "Error al guardar los datos locales."
      }
      if (root.mutationQueue.length > 0) {
        const next = root.mutationQueue[0]
        root.mutationQueue = root.mutationQueue.slice(1)
        mutateProc.pendingPayload = JSON.stringify(next) + "\n"
        mutateProc.running = true
      }
    }
  }

  Process {
    id: dirProc
    stdout: StdioCollector { id: dirOut; waitForEnd: true }
    onExited: (code, exitStatus) => {
      if (code === 0 && exitStatus === 0) {
        try {
          const parsed = JSON.parse(dirOut.text)
          if (parsed.ok) root.dirListing = parsed
          else root.coreFeedback = String(parsed.error || "No se pudo listar la carpeta.")
        } catch (e) {
          root.coreFeedback = "No se pudo leer la carpeta."
        }
      }
    }
  }

  Process {
    id: pasteProc
    command: ["wl-paste", "--no-newline"]
    stdout: StdioCollector { id: pasteOut; waitForEnd: true }
    stderr: StdioCollector { id: pasteErr; waitForEnd: true }
    onExited: (code, exitStatus) => {
      if (code === 0 && exitStatus === 0 && pasteOut.text.trim() !== "") {
        root.mutateStore({ op: "add_tray_snippet", text: pasteOut.text })
      } else {
        root.coreFeedback = "El portapapeles no tiene texto disponible."
      }
    }
  }

  Process {
    id: weather
    property bool failed: false
    command: ["omarchy-weather-status"]
    stdout: StdioCollector { id: weatherOutput; waitForEnd: true }
    onExited: (code, exitStatus) => {
      const status = weatherOutput.text.replace(/[\u0000-\u001f\u007f]/g, " ").trim().slice(0, 120)
      failed = code !== 0 || exitStatus !== 0 || !status
      if (!failed) root.weatherReceived(status)
    }
  }

  Process {
    id: reminderList
    command: ["omarchy-reminder", "show", "--json"]
    stdout: StdioCollector { id: reminderOutput; waitForEnd: true }
    onExited: (code, exitStatus) => {
      try {
        if (code !== 0 || exitStatus !== 0) throw new Error()
        const data = JSON.parse(reminderOutput.text)
        root.reminders = Array.isArray(data.reminders) ? data.reminders.slice(0, 20) : []
        root.reminderFeedback = ""
      } catch (error) {
        root.reminders = []
        root.reminderFeedback = "No se pudieron leer los recordatorios."
      }
    }
  }

  Process {
    id: reminderCreate
    onExited: (code, exitStatus) => {
      root.reminderFeedback = code === 0 && exitStatus === 0
        ? "Recordatorio programado." : "No se pudo programar el recordatorio."
      if (code === 0 && exitStatus === 0 && !reminderList.running) reminderList.running = true
    }
  }

  Process {
    id: aiRequest
    property string pendingPayload: ""
    property bool sawDoneEvent: false
    property string streamError: ""
    property string streamErrorCode: ""
    stdinEnabled: true
    onStarted: {
      sawDoneEvent = false
      streamError = ""
      streamErrorCode = ""
      if (pendingPayload !== "") {
        write(pendingPayload)
        pendingPayload = ""
      }
    }
    stdout: SplitParser {
      onRead: data => {
        const line = String(data || "").trim()
        if (!line) return
        let ev
        try {
          ev = JSON.parse(line)
        } catch (e) {
          return
        }
        if (ev.type === "status") {
          root.aiStreamStatus = String(ev.message || "Consultando Codex…")
          root.aiFeedback = root.aiStreamStatus
          root.aiFeedbackTone = "muted"
        } else if (ev.type === "room_start") {
          const list = Array.isArray(ev.roles) ? ev.roles : []
          root.roomLiveSteps = list.map(r => ({
            roleId: r.id,
            roleName: r.name,
            glyph: r.glyph,
            state: "pending",
            preview: ""
          }))
        } else if (ev.type === "room_step") {
          root.aiStreamStatus = String(ev.message || "Sala en progreso…")
          root.aiFeedback = root.aiStreamStatus
          root.aiFeedbackTone = "muted"
          root.roomLiveSteps = (root.roomLiveSteps || []).map(item =>
            item.roleId === ev.roleId ? Object.assign({}, item, { state: "running" }) : item
          )
        } else if (ev.type === "room_contribution") {
          const c = ev.contribution || {}
          root.roomLiveSteps = (root.roomLiveSteps || []).map(item =>
            item.roleId === c.roleId
              ? Object.assign({}, item, { state: "done", preview: String(c.text || "").slice(0, 140) })
              : item
          )
        } else if (ev.type === "done") {
          aiRequest.sawDoneEvent = true
          if (ev.snapshot) root.snapshot = ev.snapshot
          root.pendingPromptText = ""
          root.lastSubmittedDraft = ""
          root.aiFeedback = ""
          root.aiStreamStatus = ""
          root.roomLiveSteps = []
          root.lastTurnOutcome = "done"
          root.scrollConversationToEnd()
        } else if (ev.type === "cancelled") {
          aiRequest.streamError = String(ev.message || "Consulta cancelada.")
          aiRequest.streamErrorCode = "cancelled"
        } else if (ev.type === "error") {
          aiRequest.streamError = String(ev.message || "No se pudo obtener respuesta de Codex.")
          aiRequest.streamErrorCode = String(ev.code || "error")
        }
      }
    }
    stderr: StdioCollector { id: aiError; waitForEnd: true }
    onExited: (code, exitStatus) => {
      requestTimeout.stop()
      root.aiStreamStatus = ""
      root.pendingPromptText = ""
      if (root.aiTimedOut || aiRequest.streamErrorCode === "timeout") {
        root.roomLiveSteps = []
        root.aiFeedbackTone = "error"
        root.aiFeedback = aiRequest.streamError || "La consulta superó el tiempo límite y se canceló. Tu texto se conserva abajo."
        root.lastTurnOutcome = "timeout"
        if (root.lastSubmittedDraft !== "") root.restoreDraft(root.lastSubmittedDraft)
        return
      }
      if (root.aiCancelledByUser || aiRequest.streamErrorCode === "cancelled") {
        root.roomLiveSteps = []
        root.aiFeedbackTone = "warn"
        root.aiFeedback = "Consulta cancelada. Tu texto se conserva para editar o reenviar."
        root.lastTurnOutcome = "cancelled"
        if (root.lastSubmittedDraft !== "") root.restoreDraft(root.lastSubmittedDraft)
        return
      }
      if (sawDoneEvent && code === 0 && exitStatus === 0) {
        return
      }
      root.roomLiveSteps = []
      const errText = streamError || aiError.text.trim().slice(0, 220) || "No se pudo obtener respuesta. Comprueba Codex."
      root.aiFeedbackTone = "error"
      root.aiFeedback = errText
      root.lastTurnOutcome = "error"
      if (root.lastSubmittedDraft !== "") root.restoreDraft(root.lastSubmittedDraft)
    }
    onRunningChanged: if (running) requestTimeout.restart()
  }

  Timer {
    id: requestTimeout
    interval: root.requestTimeoutMs
    onTriggered: {
      if (!aiRequest.running) return
      root.aiTimedOut = true
      root.aiCancelledByUser = false
      aiRequest.running = false
      root.pendingPromptText = ""
      root.roomLiveSteps = []
      root.aiFeedbackTone = "error"
      root.aiFeedback = "La consulta superó el tiempo límite y se canceló. Tu texto se conserva abajo."
      root.lastTurnOutcome = "timeout"
      if (root.lastSubmittedDraft !== "") root.restoreDraft(root.lastSubmittedDraft)
    }
  }

  ColumnLayout {
    id: layoutRoot
    anchors.fill: parent
    spacing: Style.space(9)
    opacity: root.expanded ? Math.max(0, Math.min(1, (root.fullness - 0.35) / 0.65)) : 0
    Keys.onEscapePressed: {
      if (root.paletteOpen) { root.paletteOpen = false; return }
      if (root.quickNoteOpen) { root.quickNoteOpen = false; return }
      if (root.routineEditorOpen) { root.routineEditorOpen = false; return }
      if (root.fileBrowserOpen) { root.fileBrowserOpen = false; return }
      if (root.roleEditorOpen) { root.roleEditorOpen = false; return }
      if (root.sessionRenameOpen) { root.sessionRenameOpen = false; return }
      if (root.confirmWipeOpen) { root.confirmWipeOpen = false; return }
      root.dismissed()
    }

    // Top NotchNook-style header bar with navigation pills, Ctrl+K finder, and workspace launch.
    RowLayout {
      Layout.fillWidth: true
      spacing: Style.space(6)

      Row {
        spacing: Style.space(6)
        Layout.alignment: Qt.AlignVCenter
        Rectangle {
          width: Style.space(22)
          height: Style.space(22)
          radius: root.shape === "square" ? 0 : Style.space(7)
          color: root.selectedFill
          Label {
            anchors.centerIn: parent
            text: "≈"
            font.bold: true
            font.pixelSize: Style.space(13)
            color: root.accentInk
          }
        }
        Rectangle {
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(7)
          height: Style.space(7)
          radius: width / 2
          color: root.aiRunning ? root.accentInk : root.pendingApprovalsCount > 0 ? root.warnTint : root.rim
          SequentialAnimation on opacity {
            running: root.aiRunning && Style.duration(900) > 0 && !Style.reduceMotion
            loops: Animation.Infinite
            NumberAnimation { from: 1; to: 0.25; duration: Style.duration(700); easing.type: Easing.InOutSine }
            NumberAnimation { from: 0.25; to: 1; duration: Style.duration(700); easing.type: Easing.InOutSine }
          }
        }
      }

      Flow {
        Layout.fillWidth: true
        spacing: Style.space(3)
        Repeater {
          model: [
            { page: "home", icon: "󰋜", name: "Inicio" },
            { page: "assistant", icon: "󰚩", name: "Marea AI" },
            { page: "decisions", icon: "󰄬", name: root.pendingApprovalsCount > 0 ? "Decisiones (" + root.pendingApprovalsCount + ")" : "Decisiones" },
            { page: "context", icon: "󰈙", name: "Contexto" },
            { page: "agenda", icon: "󰃭", name: "Agenda" },
            { page: "tools", icon: "󰄀", name: "Más" }
          ]
          KitButton {
            required property var modelData
            text: modelData.name
            glyph: modelData.icon
            quiet: true
            selected: root.page === modelData.page
            highlightWarn: modelData.page === "decisions" && root.pendingApprovalsCount > 0
            onClicked: {
              root.paletteOpen = false
              root.page = modelData.page
            }
          }
        }
      }

      KitButton {
        glyph: "󰍉"
        quiet: true
        selected: root.paletteOpen
        Accessible.name: "Paleta rápida (Ctrl+K)"
        onClicked: {
          root.paletteQuery = ""
          root.paletteOpen = !root.paletteOpen
        }
      }
      KitButton {
        glyph: "󰏌"
        text: "Espacio"
        quiet: true
        Accessible.name: "Abrir ventana completa de Marea"
        onClicked: {
          root.openDesktopWorkspace()
          root.launch('"$HOME/.local/bin/marea" --workspace')
        }
      }
      KitButton {
        glyph: "󰒓"
        quiet: true
        selected: root.page === "settings"
        Accessible.name: "Ajustes"
        onClicked: {
          root.paletteOpen = false
          root.page = "settings"
        }
      }
      KitButton {
        glyph: "󰅃"
        quiet: true
        Accessible.name: "Cerrar notch"
        onClicked: root.dismissed()
      }
    }

    // Subtle hairline separator for header hierarchy.
    Rectangle {
      Layout.fillWidth: true
      height: 1
      color: root.rim
      opacity: 0.7
    }

    // Keyboard-first Ctrl+K command & jump palette.
    Rectangle {
      visible: root.paletteOpen
      Layout.fillWidth: true
      implicitHeight: palCol.implicitHeight + Style.space(12)
      radius: root.shape === "square" ? 0 : Style.space(11)
      color: root.cardFill
      border.color: root.accentInk
      border.width: 1
      ColumnLayout {
        id: palCol
        anchors.fill: parent
        anchors.margins: Style.space(7)
        spacing: Style.space(5)
        Controls.TextField {
          id: palInput
          Layout.fillWidth: true
          text: root.paletteQuery
          placeholderText: "Ir a vista, sesión, rol, nota o rutina…"
          color: root.ink
          placeholderTextColor: root.muted
          padding: Style.space(6)
          onTextChanged: root.paletteQuery = text
          onActiveFocusChanged: root.editingInput = activeFocus
          onAccepted: {
            const matches = root.paletteItems()
            if (matches.length > 0) root.runPaletteAction(matches[0].act)
          }
          background: Rectangle {
            radius: root.shape === "square" ? 0 : Style.space(8)
            color: root.buttonFill
            border.color: root.rim
            border.width: 1
          }
          Connections {
            target: root
            function onPaletteOpenChanged() {
              if (root.paletteOpen) Qt.callLater(() => palInput.forceActiveFocus())
            }
          }
        }
        Flow {
          Layout.fillWidth: true
          spacing: Style.space(4)
          Repeater {
            model: root.paletteItems()
            KitButton {
              required property var modelData
              text: modelData.kind + ": " + modelData.title
              subtle: true
              onClicked: root.runPaletteAction(modelData.act)
            }
          }
        }
      }
    }

    // Main content area: pages adapt cleanly to the bounded notch height.
    Item {
      Layout.fillWidth: true
      Layout.fillHeight: true
      implicitHeight: pageLoader.item ? pageLoader.item.implicitHeight : Style.space(180)

      Loader {
        id: pageLoader
        anchors.fill: parent
        sourceComponent: ({
          home: homePage,
          assistant: assistantPage,
          decisions: decisionsPage,
          context: contextPage,
          agenda: agendaPage,
          tools: toolsPage,
          settings: settingsPage
        })[root.page] ?? homePage
        onLoaded: {
          if (!root.expanded || Style.duration(120) === 0 || Style.reduceMotion) return
          item.opacity = 0
          pageEntrance.restart()
        }
        NumberAnimation {
          id: pageEntrance
          target: pageLoader.item
          property: "opacity"
          from: 0
          to: 1
          duration: Style.duration(120)
          easing.type: Easing.OutCubic
        }
      }
    }
  }

  // -------------------- PAGE: INICIO (NotchNook Bento + Bandeja + Atajos reales) --------------------
  Component {
    id: homePage
    Flickable {
      implicitHeight: Math.min(homeCol.implicitHeight, Style.space(420))
      contentHeight: homeCol.implicitHeight
      contentWidth: width
      clip: true
      boundsBehavior: Flickable.StopAtBounds

      ColumnLayout {
        id: homeCol
        width: parent.width
        spacing: Style.space(8)

        GridLayout {
          Layout.fillWidth: true
          columns: width >= Style.space(540) ? 3 : width >= Style.space(340) ? 2 : 1
          columnSpacing: Style.space(8)
          rowSpacing: Style.space(8)

          // Tile 1: Real MPRIS Media Player with Album Backdrop & Live Progress.
          Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredWidth: Style.space(220)
            implicitHeight: mediaTileCol.implicitHeight + Style.space(16)
            radius: root.shape === "square" ? 0 : Style.space(14)
            color: root.cardFill
            border.color: root.rim
            border.width: 1
            clip: true

            Image {
              anchors.fill: parent
              visible: root.hasMedia && Boolean(root.activePlayer?.trackArtUrl)
              source: root.activePlayer?.trackArtUrl ?? ""
              fillMode: Image.PreserveAspectCrop
              opacity: 0.14
              asynchronous: true
            }

            ColumnLayout {
              id: mediaTileCol
              anchors.fill: parent
              anchors.margins: Style.space(8)
              spacing: Style.space(6)

              RowLayout {
                Layout.fillWidth: true
                spacing: Style.space(8)
                Rectangle {
                  Layout.preferredWidth: Style.space(44)
                  Layout.preferredHeight: Style.space(44)
                  radius: root.shape === "square" ? 0 : Style.space(9)
                  color: root.selectedFill
                  clip: true
                  Image {
                    anchors.fill: parent
                    visible: root.hasMedia && Boolean(root.activePlayer?.trackArtUrl)
                    source: root.activePlayer?.trackArtUrl ?? ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                  }
                  Label {
                    anchors.centerIn: parent
                    visible: !root.hasMedia || !root.activePlayer?.trackArtUrl
                    text: root.hasMedia ? "󰎈" : "󰚩"
                    font.family: Style.font.family
                    font.pixelSize: Style.space(20)
                    color: root.accentInk
                  }
                }
                ColumnLayout {
                  Layout.fillWidth: true
                  spacing: Style.space(2)
                  Label {
                    Layout.fillWidth: true
                    text: root.hasMedia ? (root.activePlayer.trackTitle || "Reproduciendo") : (root.activeSession?.name ?? "Marea AI")
                    font.bold: true
                    font.pixelSize: Style.space(12)
                    elide: Text.ElideRight
                  }
                  Label {
                    Layout.fillWidth: true
                    text: root.hasMedia
                      ? (root.activePlayer.trackArtist || root.activePlayer.identity || "Multimedia local")
                      : (root.runtimesInfo?.codexReady ? ("Codex · " + (root.activeRole?.name ?? "Marea")) : "Codex sin sesión")
                    color: root.muted
                    font.pixelSize: Style.space(11)
                    elide: Text.ElideRight
                  }
                }
              }

              // Real MPRIS progress track + seek when player reports length/position.
              ColumnLayout {
                Layout.fillWidth: true
                visible: root.hasTrackProgress
                spacing: 3
                Rectangle {
                  id: seekTrack
                  Layout.fillWidth: true
                  height: Style.space(4)
                  radius: height / 2
                  color: root.buttonFill
                  Rectangle {
                    width: seekTrack.width * Math.max(0, Math.min(1, root.trackPosSec / Math.max(1, root.trackLengthSec)))
                    height: parent.height
                    radius: height / 2
                    color: root.accentInk
                  }
                  MouseArea {
                    anchors.fill: parent
                    anchors.topMargin: -4
                    anchors.bottomMargin: -4
                    enabled: Boolean(root.activePlayer?.canSeek)
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: mouse => {
                      if (!root.activePlayer || !root.activePlayer.canSeek) return
                      const ratio = Math.max(0, Math.min(1, mouse.x / Math.max(1, width)))
                      root.activePlayer.position = ratio * root.trackLengthSec
                      root.mediaTick++
                    }
                  }
                }
                RowLayout {
                  Layout.fillWidth: true
                  Label {
                    text: MareaFormat.formatSeconds(root.trackPosSec)
                    color: root.muted
                    font.pixelSize: Style.space(9)
                  }
                  Item { Layout.fillWidth: true }
                  Label {
                    text: MareaFormat.formatSeconds(root.trackLengthSec)
                    color: root.muted
                    font.pixelSize: Style.space(9)
                  }
                }
              }

              RowLayout {
                Layout.fillWidth: true
                spacing: Style.space(5)
                visible: root.hasMedia
                KitButton {
                  glyph: "󰒮"
                  quiet: true
                  enabled: Boolean(root.activePlayer?.canGoPrevious)
                  Accessible.name: "Anterior"
                  onClicked: root.activePlayer?.previous()
                }
                KitButton {
                  glyph: root.activePlayer?.isPlaying ? "󰏤" : "󰐊"
                  selected: Boolean(root.activePlayer?.isPlaying)
                  enabled: Boolean(root.activePlayer?.canTogglePlaying || root.activePlayer?.canPlay || root.activePlayer?.canPause)
                  Accessible.name: root.activePlayer?.isPlaying ? "Pausar" : "Reproducir"
                  onClicked: root.activePlayer?.togglePlaying()
                }
                KitButton {
                  glyph: "󰒭"
                  quiet: true
                  enabled: Boolean(root.activePlayer?.canGoNext)
                  Accessible.name: "Siguiente"
                  onClicked: root.activePlayer?.next()
                }
                Item { Layout.fillWidth: true }
              }

              RowLayout {
                Layout.fillWidth: true
                visible: !root.hasMedia
                spacing: Style.space(5)
                KitButton {
                  text: "Chat AI"
                  glyph: "󰚩"
                  onClicked: root.page = "assistant"
                }
                KitButton {
                  text: "Sala"
                  subtle: true
                  onClicked: {
                    root.roomMode = true
                    root.page = "assistant"
                  }
                }
              }
            }
          }

          // Tile 2: Explicit Weather + Real NotchNook Utility Shortcuts.
          Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredWidth: Style.space(200)
            implicitHeight: utilTileCol.implicitHeight + Style.space(16)
            radius: root.shape === "square" ? 0 : Style.space(14)
            color: root.cardFill
            border.color: root.rim
            border.width: 1

            ColumnLayout {
              id: utilTileCol
              anchors.fill: parent
              anchors.margins: Style.space(8)
              spacing: Style.space(6)

              RowLayout {
                Layout.fillWidth: true
                Label {
                  text: "󰖐"
                  font.family: Style.font.family
                  font.pixelSize: Style.space(15)
                  color: root.accentInk
                }
                Label {
                  Layout.fillWidth: true
                  text: root.lastWeatherStatus ? root.weatherParts[0] : "Atajos y clima"
                  font.bold: true
                  font.pixelSize: Style.space(12)
                  elide: Text.ElideRight
                }
                KitButton {
                  text: weather.running ? "…" : (root.lastWeatherStatus ? "↻" : "Clima")
                  quiet: true
                  enabled: !weather.running
                  onClicked: weather.running = true
                }
              }
              Label {
                visible: root.lastWeatherStatus !== "" || weather.failed
                Layout.fillWidth: true
                text: weather.failed ? "No se pudo consultar el clima" : root.weatherParts.slice(1).join(" · ")
                color: root.muted
                font.pixelSize: Style.space(10)
                elide: Text.ElideRight
              }
              Flow {
                Layout.fillWidth: true
                spacing: Style.space(4)
                KitButton {
                  glyph: "󰄀"
                  text: "Captura"
                  onClicked: root.launch("omarchy-capture-screenshot")
                }
                KitButton {
                  glyph: "󰑊"
                  text: "Grabar"
                  quiet: true
                  onClicked: root.launch("omarchy-capture-screenrecording")
                }
                KitButton {
                  glyph: "󰔟"
                  text: "Foco 25m"
                  quiet: true
                  enabled: !reminderCreate.running
                  onClicked: {
                    reminderCreate.command = ["omarchy-reminder", "25", "Fin de bloque de foco (Marea)"]
                    reminderCreate.running = true
                    root.page = "agenda"
                  }
                }
                KitButton {
                  glyph: "󰏫"
                  text: "Nota"
                  quiet: true
                  selected: root.quickNoteOpen
                  onClicked: root.quickNoteOpen = !root.quickNoteOpen
                }
              }
            }
          }

          // Tile 3: Week Calendar + Clock.
          Rectangle {
            Layout.columnSpan: parent.columns === 2 ? 2 : 1
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredWidth: Style.space(220)
            implicitHeight: calTileCol.implicitHeight + Style.space(16)
            radius: root.shape === "square" ? 0 : Style.space(14)
            color: root.cardFill
            border.color: root.rim
            border.width: 1

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: root.page = "agenda"
            }

            ColumnLayout {
              id: calTileCol
              anchors.fill: parent
              anchors.margins: Style.space(8)
              spacing: Style.space(5)

              RowLayout {
                Layout.fillWidth: true
                Label {
                  text: clock.date.toLocaleDateString(root.locale, "MMMM")
                  font.capitalization: Font.Capitalize
                  font.bold: true
                  font.pixelSize: Style.space(12)
                }
                Label {
                  text: clock.date.toLocaleDateString(root.locale, "yyyy")
                  color: root.muted
                  font.pixelSize: Style.space(11)
                }
                Item { Layout.fillWidth: true }
                Label {
                  text: clock.date.toLocaleTimeString(root.locale, "HH:mm")
                  font.pixelSize: Style.space(19)
                  font.weight: Font.DemiBold
                }
              }

              Row {
                Layout.fillWidth: true
                spacing: 2
                Repeater {
                  model: root.week
                  delegate: Rectangle {
                    required property var modelData
                    readonly property bool today: modelData.getDate() === clock.date.getDate() && modelData.getMonth() === clock.date.getMonth()
                    width: Math.floor((parent.width - 12) / 7)
                    height: Style.space(33)
                    radius: root.shape === "square" ? 0 : Style.space(7)
                    color: today ? root.selectedFill : "transparent"
                    Column {
                      anchors.centerIn: parent
                      spacing: 1
                      Label {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: modelData.toLocaleDateString(root.locale, "ddd").slice(0, 2)
                        color: today ? root.ink : root.muted
                        font.pixelSize: Style.space(9)
                      }
                      Label {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: modelData.getDate()
                        font.pixelSize: Style.space(11)
                        font.bold: today
                      }
                    }
                  }
                }
              }
            }
          }
        }

        // Inline quick note drawer triggered from Tile 2 ("Nota").
        Rectangle {
          visible: root.quickNoteOpen
          Layout.fillWidth: true
          implicitHeight: qNoteCol.implicitHeight + Style.space(12)
          radius: root.shape === "square" ? 0 : Style.space(10)
          color: root.cardFill
          border.color: root.accentInk
          border.width: 1
          ColumnLayout {
            id: qNoteCol
            anchors.fill: parent
            anchors.margins: Style.space(6)
            spacing: Style.space(5)
            RowLayout {
              Layout.fillWidth: true
              Label { Layout.fillWidth: true; text: "Nota rápida local (~/.local/share/marea/notes/)"; font.bold: true; font.pixelSize: Style.space(11) }
              KitButton { text: "Cerrar"; quiet: true; onClicked: root.quickNoteOpen = false }
            }
            RowLayout {
              Layout.fillWidth: true
              spacing: Style.space(5)
              Controls.TextField {
                id: quickNoteTitle
                Layout.preferredWidth: Style.space(150)
                placeholderText: "archivo.md"
                color: root.ink
                placeholderTextColor: root.muted
                padding: Style.space(6)
                onActiveFocusChanged: root.editingInput = activeFocus
                background: Rectangle { radius: root.shape === "square" ? 0 : Style.space(7); color: root.buttonFill }
              }
              Controls.TextField {
                id: quickNoteBody
                Layout.fillWidth: true
                placeholderText: "Contenido breve de la nota…"
                color: root.ink
                placeholderTextColor: root.muted
                padding: Style.space(6)
                onActiveFocusChanged: root.editingInput = activeFocus
                background: Rectangle { radius: root.shape === "square" ? 0 : Style.space(7); color: root.buttonFill }
              }
              KitButton {
                text: "Guardar"
                enabled: quickNoteBody.text.trim() !== ""
                onClicked: {
                  root.mutateStore({
                    op: "save_note_direct",
                    filename: quickNoteTitle.text.trim(),
                    content: quickNoteBody.text.trim()
                  })
                  quickNoteTitle.text = ""
                  quickNoteBody.text = ""
                  root.quickNoteOpen = false
                }
              }
            }
          }
        }

        // NotchNook-style File & Snippet Drop Shelf ("Bandeja local").
        Marea.DropTrayShelf {
          Layout.fillWidth: true
          trayItems: root.trayItems
          ink: root.ink
          muted: root.muted
          rim: root.rim
          cardFill: root.cardFill
          buttonFill: root.buttonFill
          hoverFill: root.hoverFill
          selectedFill: root.selectedFill
          accentInk: root.accentInk
          radiusPx: root.shape === "square" ? 0 : Style.space(12)
          onFilesDropped: urls => root.handleDropUrls(urls)
          onPickFileRequested: {
            root.page = "context"
            root.openBrowserAt("")
          }
          onPasteClipboardRequested: root.pasteFromClipboard()
          onAttachItemRequested: item => root.mutateStore({ op: "add_source", path: item.path, sessionId: root.activeSessionId })
          onAskWithItemRequested: item => {
            root.mutateStore({ op: "add_source", path: item.path, sessionId: root.activeSessionId })
            root.page = "assistant"
            root.restoreDraft("Analiza «" + item.name + "» citando [Fuente: " + item.name + "]: ")
          }
          onRemoveItemRequested: tid => root.mutateStore({ op: "remove_tray_item", trayId: tid })
          onClearRequested: root.mutateStore({ op: "clear_tray" })
        }

        Label {
          visible: root.coreFeedback !== ""
          Layout.fillWidth: true
          text: root.coreFeedback
          color: root.accentInk
          font.pixelSize: Style.space(10)
          wrapMode: Text.Wrap
        }

        // Quick jump banner when an agent proposes an action.
        Rectangle {
          visible: root.pendingApprovalsCount > 0
          Layout.fillWidth: true
          implicitHeight: pendingRow.implicitHeight + Style.space(12)
          radius: root.shape === "square" ? 0 : Style.space(11)
          color: shade(root.warnTint, 0.16)
          border.color: shade(root.warnTint, 0.45)
          border.width: 1
          RowLayout {
            id: pendingRow
            anchors.fill: parent
            anchors.margins: Style.space(6)
            spacing: Style.space(8)
            Label {
              text: "󰀨"
              font.family: Style.font.family
              color: root.warnTint
              font.pixelSize: Style.space(15)
            }
            Label {
              Layout.fillWidth: true
              text: root.pendingApprovalsCount === 1
                ? ("Esperando tu aprobación: " + (root.approvals[0]?.title ?? "Acción propuesta"))
                : (root.pendingApprovalsCount + " acciones propuestas esperan tu aprobación")
              font.pixelSize: Style.space(12)
              elide: Text.ElideRight
            }
            KitButton {
              text: "Revisar"
              onClicked: root.page = "decisions"
            }
          }
        }

        // Quick AI launcher directly from Inicio.
        RowLayout {
          Layout.fillWidth: true
          spacing: Style.space(6)
          Controls.TextField {
            id: quickPrompt
            Layout.fillWidth: true
            placeholderText: root.roomMode
              ? "Plantear objetivo a la Sala (" + root.selectedRoomRoleObjects().map(r => r.name).join(" + ") + ")…"
              : "Preguntar o pedir algo a Marea…"
            maximumLength: 4000
            color: root.ink
            placeholderTextColor: root.muted
            padding: Style.space(8)
            onActiveFocusChanged: root.editingInput = activeFocus
            onAccepted: {
              const txt = text.trim()
              if (!txt || root.aiRunning) return
              text = ""
              root.page = "assistant"
              root.askMarea(txt)
            }
            background: Rectangle {
              radius: root.shape === "square" ? 0 : Style.space(9)
              color: quickPrompt.activeFocus ? root.hoverFill : root.buttonFill
              border.color: quickPrompt.activeFocus ? root.accentInk : root.rim
              border.width: 1
            }
          }
          KitButton {
            text: root.roomMode ? "Sala" : "Enviar"
            glyph: "󰁔"
            enabled: !root.aiRunning && quickPrompt.text.trim() !== ""
            onClicked: {
              const txt = quickPrompt.text.trim()
              quickPrompt.text = ""
              root.page = "assistant"
              root.askMarea(txt)
            }
          }
        }
      }
    }
  }

  // -------------------- PAGE: MAREA AI (Directo | Sala, Roles, Lienzo, Chat) --------------------
  Component {
    id: assistantPage
    ColumnLayout {
      id: assistantRoot
      spacing: Style.space(7)

      // Session / Mode / Role / Context bar.
      Flow {
        Layout.fillWidth: true
        spacing: Style.space(4)

        KitButton {
          text: root.activeSession?.name ?? "Sesión"
          glyph: "󰭹"
          onClicked: root.cycleSession(1)
          Accessible.name: "Cambiar sesión (" + root.sessions.length + ")"
        }
        KitButton {
          glyph: "󰐕"
          subtle: true
          Accessible.name: "Nueva sesión"
          onClicked: root.mutateStore({ op: "create_session", name: "Sesión " + (root.sessions.length + 1), roleId: root.activeRole?.id ?? "marea-lead" })
        }
        KitButton {
          glyph: "󰏫"
          subtle: true
          selected: root.sessionRenameOpen
          Accessible.name: "Renombrar sesión"
          onClicked: root.sessionRenameOpen = !root.sessionRenameOpen
        }
        KitButton {
          text: "Directo"
          selected: !root.roomMode
          quiet: root.roomMode
          onClicked: root.roomMode = false
        }
        KitButton {
          text: "Sala (" + root.selectedRoomRoleObjects().length + ")"
          glyph: "󰡉"
          selected: root.roomMode
          quiet: !root.roomMode
          onClicked: root.roomMode = true
        }
        KitButton {
          visible: !root.roomMode
          text: root.activeRole?.name ?? "Marea"
          glyph: root.activeRole?.glyph ?? "≈"
          onClicked: root.cycleRole(1)
          Accessible.name: "Cambiar rol activo"
        }
        KitButton {
          text: "Roles"
          subtle: true
          selected: root.roleEditorOpen
          onClicked: root.roleEditorOpen = !root.roleEditorOpen
        }
        KitButton {
          readonly property int srcCount: root.activeSession?.attachedSourceIds?.length ?? 0
          text: srcCount === 1 ? "1 fuente" : (srcCount + " fuentes")
          glyph: "󰈙"
          subtle: true
          onClicked: root.page = "context"
        }
      }

      // Multi-role selector strip when Sala colaborativa is active.
      Rectangle {
        visible: root.roomMode
        Layout.fillWidth: true
        implicitHeight: roomStripCol.implicitHeight + Style.space(10)
        radius: root.shape === "square" ? 0 : Style.space(9)
        color: root.cardFill
        border.color: root.rim
        border.width: 1
        ColumnLayout {
          id: roomStripCol
          anchors.fill: parent
          anchors.margins: Style.space(5)
          spacing: Style.space(4)
          Label {
            text: "Participantes en orden (2–4 roles; el último sintetiza):"
            color: root.muted
            font.pixelSize: Style.space(10)
          }
          Flow {
            Layout.fillWidth: true
            spacing: Style.space(4)
            Repeater {
              model: root.roles
              KitButton {
                required property var modelData
                readonly property int orderNum: (root.roomRoleIds || []).indexOf(modelData.id) + 1
                text: (orderNum > 0 ? orderNum + ". " : "") + modelData.glyph + " " + modelData.name
                selected: orderNum > 0
                quiet: orderNum === 0
                onClicked: root.toggleRoomRole(modelData.id)
              }
            }
          }
        }
      }

      // Runtime, Model, Effort & Trust bar.
      RowLayout {
        Layout.fillWidth: true
        spacing: Style.space(5)
        Label {
          text: root.runtimesInfo?.codexReady ? "Codex · Solo lectura aislada" : "Codex no disponible"
          color: root.runtimesInfo?.codexReady ? root.muted : root.errTint
          font.pixelSize: Style.space(10)
        }
        Item { Layout.fillWidth: true }
        KitButton {
          visible: root.availableModels.length > 0
          text: root.activeModelId || "predeterminado"
          quiet: true
          onClicked: root.cycleModel(1)
          Accessible.name: "Cambiar modelo de Codex"
        }
        KitButton {
          visible: root.availableModels.length > 0
          text: root.effortLabel(root.activeEffort)
          quiet: true
          onClicked: root.cycleEffort()
          Accessible.name: "Cambiar esfuerzo de razonamiento"
        }
      }

      // Inline session rename / delete bar.
      Rectangle {
        visible: root.sessionRenameOpen
        Layout.fillWidth: true
        implicitHeight: renameRow.implicitHeight + Style.space(12)
        radius: root.shape === "square" ? 0 : Style.space(10)
        color: root.cardFill
        border.color: root.rim
        border.width: 1
        RowLayout {
          id: renameRow
          anchors.fill: parent
          anchors.margins: Style.space(6)
          spacing: Style.space(6)
          Controls.TextField {
            id: sessionNameField
            Layout.fillWidth: true
            text: root.activeSession?.name ?? ""
            placeholderText: "Nombre de la sesión"
            maximumLength: 80
            color: root.ink
            placeholderTextColor: root.muted
            padding: Style.space(6)
            onActiveFocusChanged: root.editingInput = activeFocus
            onAccepted: {
              if (text.trim()) root.mutateStore({ op: "update_session", sessionId: root.activeSessionId, name: text.trim() })
              root.sessionRenameOpen = false
            }
            background: Rectangle {
              radius: root.shape === "square" ? 0 : Style.space(7)
              color: root.buttonFill
            }
          }
          KitButton {
            text: "Guardar"
            onClicked: {
              if (sessionNameField.text.trim())
                root.mutateStore({ op: "update_session", sessionId: root.activeSessionId, name: sessionNameField.text.trim() })
              root.sessionRenameOpen = false
            }
          }
          KitButton {
            text: "Borrar sesión"
            quiet: true
            onClicked: {
              root.sessionRenameOpen = false
              root.mutateStore({ op: "delete_session", sessionId: root.activeSessionId })
            }
          }
        }
      }

      // Inline editable role drawer.
      Rectangle {
        visible: root.roleEditorOpen
        Layout.fillWidth: true
        implicitHeight: roleEditorCol.implicitHeight + Style.space(14)
        radius: root.shape === "square" ? 0 : Style.space(10)
        color: root.cardFill
        border.color: root.rim
        border.width: 1
        ColumnLayout {
          id: roleEditorCol
          anchors.fill: parent
          anchors.margins: Style.space(7)
          spacing: Style.space(6)
          RowLayout {
            Layout.fillWidth: true
            Label { Layout.fillWidth: true; text: root.editingRoleId ? "Editar rol" : "Roles del espacio"; font.bold: true; font.pixelSize: Style.space(12) }
            KitButton {
              text: "Sugeridos"
              quiet: true
              onClicked: root.mutateStore({ op: "restore_starter_roles" })
            }
            KitButton {
              text: "Nuevo rol"
              quiet: true
              onClicked: {
                root.editingRoleId = ""
                roleNameField.text = ""
                roleTitleField.text = ""
                roleInstrField.text = ""
              }
            }
            KitButton { text: "Listo"; quiet: true; onClicked: root.roleEditorOpen = false }
          }
          Flow {
            Layout.fillWidth: true
            spacing: Style.space(4)
            Repeater {
              model: root.roles
              KitButton {
                required property var modelData
                text: modelData.glyph + " " + modelData.name + " · " + modelData.title
                selected: root.editingRoleId === modelData.id
                quiet: root.editingRoleId !== modelData.id
                onClicked: {
                  root.editingRoleId = modelData.id
                  roleNameField.text = modelData.name
                  roleTitleField.text = modelData.title
                  roleInstrField.text = modelData.instructions
                }
              }
            }
          }
          RowLayout {
            Layout.fillWidth: true
            spacing: Style.space(6)
            Controls.TextField {
              id: roleNameField
              Layout.preferredWidth: Style.space(150)
              placeholderText: "Nombre (ej. Notas)"
              maximumLength: 48
              color: root.ink
              placeholderTextColor: root.muted
              padding: Style.space(6)
              onActiveFocusChanged: root.editingInput = activeFocus
              background: Rectangle { radius: root.shape === "square" ? 0 : Style.space(7); color: root.buttonFill }
            }
            Controls.TextField {
              id: roleTitleField
              Layout.fillWidth: true
              placeholderText: "Especialidad (ej. Síntesis y orden)"
              maximumLength: 64
              color: root.ink
              placeholderTextColor: root.muted
              padding: Style.space(6)
              onActiveFocusChanged: root.editingInput = activeFocus
              background: Rectangle { radius: root.shape === "square" ? 0 : Style.space(7); color: root.buttonFill }
            }
          }
          Controls.TextField {
            id: roleInstrField
            Layout.fillWidth: true
            placeholderText: "Instrucciones del rol en español…"
            maximumLength: 2000
            color: root.ink
            placeholderTextColor: root.muted
            padding: Style.space(6)
            onActiveFocusChanged: root.editingInput = activeFocus
            background: Rectangle { radius: root.shape === "square" ? 0 : Style.space(7); color: root.buttonFill }
          }
          RowLayout {
            Layout.fillWidth: true
            KitButton {
              text: root.editingRoleId ? "Guardar cambios" : "Crear rol"
              enabled: roleNameField.text.trim() !== "" && roleInstrField.text.trim() !== ""
              onClicked: {
                root.mutateStore({
                  op: "save_role",
                  id: root.editingRoleId,
                  name: roleNameField.text.trim(),
                  title: roleTitleField.text.trim(),
                  instructions: roleInstrField.text.trim()
                })
                root.roleEditorOpen = false
              }
            }
            KitButton {
              visible: root.editingRoleId !== "" && root.editingRoleId !== "marea-lead"
              text: "Eliminar rol"
              quiet: true
              onClicked: {
                root.mutateStore({ op: "delete_role", roleId: root.editingRoleId })
                root.editingRoleId = ""
              }
            }
          }
        }
      }

      // Conversation scroller.
      Flickable {
        id: chatFlickable
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumHeight: Style.space(185)
        Layout.preferredHeight: Math.min(Style.space(310), Math.max(Style.space(185), chatCol.implicitHeight + Style.space(8)))
        contentHeight: chatCol.implicitHeight
        contentWidth: width
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Component.onCompleted: root.chatScroller = chatFlickable
        Component.onDestruction: if (root.chatScroller === chatFlickable) root.chatScroller = null

        Column {
          id: chatCol
          width: parent.width
          spacing: Style.space(7)

          // Explicit privacy/disclosure empty state.
          Rectangle {
            visible: root.conversation.length === 0 && root.pendingPromptText === ""
            width: parent.width
            implicitHeight: emptyChatCol.implicitHeight + Style.space(18)
            radius: root.shape === "square" ? 0 : Style.space(12)
            color: root.cardFill
            border.color: root.rim
            border.width: 1

            ColumnLayout {
              id: emptyChatCol
              anchors.fill: parent
              anchors.margins: Style.space(9)
              spacing: Style.space(6)
              Label {
                Layout.fillWidth: true
                text: root.roomMode
                  ? ("Sala lista · " + root.selectedRoomRoleObjects().map(r => r.glyph + " " + r.name).join(" → "))
                  : ((root.activeRole?.name ?? "Marea") + " · " + (root.activeRole?.title ?? "Coordinadora personal"))
                font.bold: true
                font.pixelSize: Style.space(13)
              }
              Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: root.muted
                font.pixelSize: Style.space(11)
                text: "Tus mensajes, el historial reciente y las fuentes que habilites se envían a Codex (OpenAI). Ejecución efímera en solo lectura aislada. Persistencia local en ~/.local/share/marea/."
              }
              Flow {
                Layout.fillWidth: true
                spacing: Style.space(5)
                Repeater {
                  model: [
                    "Crea una lista interactiva (<marea_canvas>) con 4 prioridades de hoy",
                    "Propón un recordatorio en 20 min para revisar Marea",
                    "Resume el contexto adjunto citando fuentes [Fuente: ...]"
                  ]
                  KitButton {
                    required property string modelData
                    text: modelData
                    quiet: true
                    enabled: !root.aiRunning
                    onClicked: root.askMarea(modelData)
                  }
                }
              }
            }
          }

          Repeater {
            model: root.conversation
            Rectangle {
              required property var modelData
              readonly property bool isUser: modelData.role === "user"
              readonly property var linkedApproval: modelData.approvalId ? root.approvalForId(modelData.approvalId) : null
              readonly property var roomContribs: root.asList(modelData.roomContributions)
              readonly property bool showContribs: Boolean(root.expandedRoomMessageIds[modelData.id])
              width: parent.width
              implicitHeight: msgInner.implicitHeight + Style.space(14)
              radius: root.shape === "square" ? 0 : Style.space(11)
              color: isUser ? root.selectedFill : root.cardFill
              border.color: root.rim
              border.width: 1

              ColumnLayout {
                id: msgInner
                anchors.fill: parent
                anchors.margins: Style.space(7)
                spacing: Style.space(5)

                RowLayout {
                  Layout.fillWidth: true
                  spacing: Style.space(5)
                  Label {
                    text: isUser ? "Tú" : (modelData.roleName || "Marea")
                    font.bold: true
                    font.pixelSize: Style.space(11)
                  }
                  Label {
                    visible: !isUser && Boolean(modelData.model)
                    text: "· " + String(modelData.model || "")
                    color: root.muted
                    font.pixelSize: Style.space(10)
                  }
                  Item { Layout.fillWidth: true }
                  Label {
                    visible: (modelData.sentSources?.length ?? 0) > 0
                    text: modelData.sentSources.length === 1 ? "1 fuente" : (modelData.sentSources.length + " fuentes")
                    color: root.muted
                    font.pixelSize: Style.space(10)
                  }
                  KitButton {
                    visible: !isUser
                    text: "Copiar"
                    quiet: true
                    onClicked: root.copyPlainText(modelData.text)
                  }
                  KitButton {
                    visible: !isUser
                    text: "Nota"
                    quiet: true
                    onClicked: root.mutateStore({
                      op: "save_note_direct",
                      filename: "respuesta-" + String(modelData.id || "marea") + ".md",
                      content: String(modelData.text || "")
                    })
                  }
                }

                // Expandable collaborative Room breakdown.
                ColumnLayout {
                  visible: roomContribs.length > 0
                  Layout.fillWidth: true
                  spacing: Style.space(4)
                  KitButton {
                    text: showContribs ? ("Ocultar aportes de sala (" + roomContribs.length + ")") : ("Ver aportes de sala (" + roomContribs.length + ")")
                    subtle: true
                    onClicked: root.toggleRoomExpanded(modelData.id)
                  }
                  Repeater {
                    model: showContribs ? roomContribs : []
                    Rectangle {
                      required property var modelData
                      Layout.fillWidth: true
                      implicitHeight: rcCol.implicitHeight + Style.space(10)
                      radius: root.shape === "square" ? 0 : Style.space(8)
                      color: root.buttonFill
                      ColumnLayout {
                        id: rcCol
                        anchors.fill: parent
                        anchors.margins: Style.space(5)
                        spacing: 2
                        Label {
                          text: String(modelData.glyph || "✦") + " " + String(modelData.roleName || "")
                          font.bold: true
                          color: root.accentInk
                          font.pixelSize: Style.space(10)
                        }
                        Label {
                          Layout.fillWidth: true
                          text: String(modelData.text || "")
                          font.pixelSize: Style.space(11)
                          wrapMode: Text.Wrap
                        }
                      }
                    }
                  }
                }

                TextEdit {
                  Layout.fillWidth: true
                  readOnly: true
                  selectByMouse: true
                  activeFocusOnTab: false
                  textFormat: isUser ? TextEdit.PlainText : TextEdit.RichText
                  wrapMode: TextEdit.Wrap
                  color: root.ink
                  selectedTextColor: root.surface
                  selectionColor: root.accentInk
                  font.family: "sans-serif"
                  font.pixelSize: Style.space(12)
                  text: isUser
                    ? String(modelData.text ?? "").slice(0, 12000)
                    : MareaFormat.toSafeRichText(modelData.text ?? "", root.accentInk.toString(), root.muted.toString(), root.buttonFill.toString())
                }

                // Declarative interactive Canvas / Lienzo block.
                Marea.CanvasCard {
                  visible: Boolean(modelData.canvas)
                  Layout.fillWidth: true
                  canvasData: modelData.canvas ?? ({})
                  ink: root.ink
                  muted: root.muted
                  rim: root.rim
                  fillColor: root.buttonFill
                  tileColor: root.cardFill
                  accentInk: root.accentInk
                  selectedFill: root.selectedFill
                  radiusPx: root.shape === "square" ? 0 : Style.space(10)
                  onToggleItem: idx => root.mutateStore({
                    op: "toggle_canvas_item",
                    sessionId: root.activeSessionId,
                    messageId: modelData.id,
                    index: idx
                  })
                  onSaveAsNote: root.mutateStore({
                    op: "save_note_direct",
                    filename: String(modelData.canvas?.title || "lienzo") + ".md",
                    content: root.canvasMarkdown(modelData.canvas)
                  })
                }

                // Clickable cited local source attribution pills + inline snippet inspection.
                Flow {
                  visible: (modelData.citedSources?.length ?? 0) > 0
                  Layout.fillWidth: true
                  spacing: Style.space(4)
                  Repeater {
                    model: modelData.citedSources ?? []
                    KitButton {
                      required property var modelData
                      readonly property string key: String(modelData.name || "")
                      text: "Fuente: " + key
                      selected: root.inspectedSourceKey === key
                      subtle: root.inspectedSourceKey !== key
                      onClicked: root.inspectedSourceKey = (root.inspectedSourceKey === key ? "" : key)
                    }
                  }
                }
                Rectangle {
                  readonly property var activeCite: {
                    const cites = root.asList(modelData.citedSources)
                    if (!root.inspectedSourceKey || !cites.length) return null
                    for (let i = 0; i < cites.length; i++)
                      if (cites[i]?.name === root.inspectedSourceKey) return cites[i]
                    return null
                  }
                  visible: Boolean(activeCite)
                  Layout.fillWidth: true
                  implicitHeight: citePreviewLbl.implicitHeight + Style.space(10)
                  radius: root.shape === "square" ? 0 : Style.space(8)
                  color: root.buttonFill
                  border.color: root.accentInk
                  border.width: 1
                  Label {
                    id: citePreviewLbl
                    anchors.fill: parent
                    anchors.margins: Style.space(5)
                    wrapMode: Text.Wrap
                    font.pixelSize: Style.space(10)
                    color: root.muted
                    text: {
                      const info = root.sourceSnippetForName(root.inspectedSourceKey)
                      return info.path + "\n" + info.preview
                    }
                  }
                }

                // Inline proposed action awaiting explicit human approval.
                Rectangle {
                  visible: !!linkedApproval
                  Layout.fillWidth: true
                  implicitHeight: inlineAprCol.implicitHeight + Style.space(12)
                  radius: root.shape === "square" ? 0 : Style.space(9)
                  color: root.buttonFill
                  border.color: linkedApproval?.status === "pending" ? root.warnTint : root.rim
                  border.width: 1

                  ColumnLayout {
                    id: inlineAprCol
                    anchors.fill: parent
                    anchors.margins: Style.space(6)
                    spacing: Style.space(4)
                    RowLayout {
                      Layout.fillWidth: true
                      Label {
                        Layout.fillWidth: true
                        text: String(linkedApproval?.title ?? "")
                        font.bold: true
                        font.pixelSize: Style.space(11)
                      }
                      Label {
                        text: linkedApproval?.status === "pending" ? "Pendiente"
                          : linkedApproval?.status === "approved" ? "Aprobada"
                          : linkedApproval?.status === "rejected" ? "Rechazada" : "Error"
                        color: linkedApproval?.status === "pending" ? root.warnTint : root.muted
                        font.pixelSize: Style.space(10)
                      }
                    }
                    Label {
                      Layout.fillWidth: true
                      text: String(linkedApproval?.preview ?? "")
                      color: root.muted
                      font.pixelSize: Style.space(10)
                      wrapMode: Text.Wrap
                    }
                    RowLayout {
                      visible: linkedApproval?.status === "pending"
                      spacing: Style.space(5)
                      KitButton {
                        text: "Aprobar y ejecutar"
                        selected: true
                        onClicked: root.mutateStore({ op: "resolve_approval", approvalId: linkedApproval.id, decision: "approve" })
                      }
                      KitButton {
                        text: "Rechazar"
                        subtle: true
                        onClicked: root.mutateStore({ op: "resolve_approval", approvalId: linkedApproval.id, decision: "reject" })
                      }
                    }
                    Label {
                      visible: linkedApproval?.status !== "pending" && Boolean(linkedApproval?.resultMessage)
                      Layout.fillWidth: true
                      text: String(linkedApproval?.resultMessage ?? "")
                      color: root.muted
                      font.pixelSize: Style.space(10)
                      wrapMode: Text.Wrap
                    }
                  }
                }
              }
            }
          }

          // Pending turn + live Sala step indicators while waiting for Codex.
          Rectangle {
            visible: root.pendingPromptText !== ""
            width: parent.width
            implicitHeight: pendingTurnCol.implicitHeight + Style.space(14)
            radius: root.shape === "square" ? 0 : Style.space(11)
            color: root.selectedFill
            border.color: root.rim
            border.width: 1
            ColumnLayout {
              id: pendingTurnCol
              anchors.fill: parent
              anchors.margins: Style.space(7)
              spacing: Style.space(4)
              Label { text: "Tú"; font.bold: true; font.pixelSize: Style.space(11) }
              Label {
                Layout.fillWidth: true
                text: root.pendingPromptText
                wrapMode: Text.Wrap
                font.pixelSize: Style.space(12)
              }
              Flow {
                visible: root.roomLiveSteps.length > 0
                Layout.fillWidth: true
                spacing: Style.space(4)
                Repeater {
                  model: root.roomLiveSteps
                  Rectangle {
                    required property var modelData
                    implicitWidth: stepLbl.implicitWidth + Style.space(10)
                    implicitHeight: stepLbl.implicitHeight + Style.space(4)
                    radius: root.shape === "square" ? 0 : Style.space(6)
                    color: modelData.state === "done" ? root.buttonFill : modelData.state === "running" ? root.cardFill : "transparent"
                    border.color: modelData.state === "running" ? root.accentInk : root.rim
                    border.width: 1
                    Label {
                      id: stepLbl
                      anchors.centerIn: parent
                      text: (modelData.state === "done" ? "✓ " : modelData.state === "running" ? "◌ " : "· ") +
                            modelData.glyph + " " + modelData.roleName
                      font.pixelSize: Style.space(10)
                      color: modelData.state === "pending" ? root.muted : root.ink
                    }
                  }
                }
              }
            }
          }
        }
      }

      // Status / error / cancel / storage warning banner.
      Rectangle {
        visible: root.aiFeedback !== "" || root.coreFeedback !== "" || root.storageWarning !== ""
        Layout.fillWidth: true
        implicitHeight: fbRow.implicitHeight + Style.space(10)
        radius: root.shape === "square" ? 0 : Style.space(9)
        color: root.aiFeedbackTone === "error" ? shade(root.errTint, 0.16) : root.cardFill
        border.color: root.aiFeedbackTone === "error" ? shade(root.errTint, 0.45) : root.rim
        border.width: 1

        RowLayout {
          id: fbRow
          anchors.fill: parent
          anchors.margins: Style.space(5)
          spacing: Style.space(6)
          Label {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            font.pixelSize: Style.space(11)
            color: root.aiFeedbackTone === "error" ? root.errTint : root.muted
            text: root.aiFeedback || root.coreFeedback || root.storageWarning
          }
          KitButton {
            visible: !root.aiRunning && root.lastSubmittedDraft !== "" && (root.lastTurnOutcome === "error" || root.lastTurnOutcome === "timeout")
            text: "Reintentar"
            onClicked: root.askMarea(root.lastSubmittedDraft)
          }
          KitButton {
            visible: !root.aiRunning && (root.aiFeedback !== "" || root.coreFeedback !== "")
            text: "Ocultar"
            quiet: true
            onClicked: {
              root.aiFeedback = ""
              root.coreFeedback = ""
              root.lastTurnOutcome = ""
            }
          }
        }
      }

      // Multi-line pinned composer (Enter sends, Shift+Enter newline).
      RowLayout {
        Layout.fillWidth: true
        spacing: Style.space(6)
        Rectangle {
          Layout.fillWidth: true
          implicitHeight: Math.min(Style.space(86), Math.max(Style.space(34), promptField.implicitHeight + Style.space(6)))
          radius: root.shape === "square" ? 0 : Style.space(9)
          color: promptField.activeFocus ? root.hoverFill : root.buttonFill
          border.color: promptField.activeFocus ? root.accentInk : root.rim
          border.width: 1
          Flickable {
            anchors.fill: parent
            anchors.margins: Style.space(3)
            contentHeight: promptField.implicitHeight
            contentWidth: width
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Controls.TextArea {
              id: promptField
              objectName: "aiPromptField"
              width: parent.width
              wrapMode: TextEdit.Wrap
              placeholderText: root.roomMode
                ? "Objetivo para la Sala (Enter envía, Shift+Enter salto)…"
                : "Escribe a " + (root.activeRole?.name ?? "Marea") + " (Enter envía, Shift+Enter salto)…"
              color: root.ink
              placeholderTextColor: root.muted
              padding: Style.space(5)
              onActiveFocusChanged: root.editingInput = activeFocus
              onTextChanged: {
                if (text.length > 4000) text = text.slice(0, 4000)
                if (!root.aiRunning) root.lastSubmittedDraft = text
              }
              Keys.onReturnPressed: event => {
                if (event.modifiers & Qt.ShiftModifier) {
                  event.accepted = false
                  return
                }
                event.accepted = true
                if (!root.aiRunning && promptField.text.trim() !== "") {
                  const q = promptField.text
                  promptField.text = ""
                  root.askMarea(q)
                }
              }
              background: Item {}
              Connections {
                target: root
                function onRestoreDraft(draft) {
                  if (promptField.text.trim() === "" && draft) promptField.text = draft
                }
                function onClearDraft() {
                  promptField.text = ""
                }
              }
            }
          }
        }
        KitButton {
          objectName: "aiSendButton"
          text: root.aiRunning ? "Consultando…" : (root.roomMode ? "Sala" : "Enviar")
          enabled: !root.aiRunning && promptField.text.trim() !== ""
          onClicked: {
            const q = promptField.text
            promptField.text = ""
            root.askMarea(q)
          }
        }
        KitButton {
          objectName: "aiCancelButton"
          visible: root.aiRunning
          text: "Cancelar"
          onClicked: root.cancelAiRequest()
        }
        KitButton {
          visible: root.conversation.length > 0 && !root.aiRunning
          glyph: "󰃢"
          quiet: true
          Accessible.name: "Limpiar mensajes de esta sesión"
          onClicked: root.mutateStore({ op: "clear_session", sessionId: root.activeSessionId })
        }
      }
    }
  }

  // -------------------- PAGE: DECISIONES (Approvals + Audit) --------------------
  Component {
    id: decisionsPage
    Flickable {
      implicitHeight: Math.min(decCol.implicitHeight, Style.space(410))
      contentHeight: decCol.implicitHeight
      contentWidth: width
      clip: true
      boundsBehavior: Flickable.StopAtBounds

      ColumnLayout {
        id: decCol
        width: parent.width
        spacing: Style.space(8)

        RowLayout {
          Layout.fillWidth: true
          SectionTitle { Layout.fillWidth: true; text: "Necesita tu decisión" }
          KitButton {
            visible: root.approvals.some(a => a.status !== "pending")
            text: "Limpiar resueltas"
            quiet: true
            onClicked: root.mutateStore({ op: "clear_resolved_approvals" })
          }
        }
        Label {
          Layout.fillWidth: true
          wrapMode: Text.Wrap
          color: root.muted
          font.pixelSize: Style.space(11)
          text: "Ninguna acción se ejecuta sin tu aprobación explícita. Cada decisión queda registrada."
        }
        Label {
          visible: root.coreFeedback !== ""
          Layout.fillWidth: true
          wrapMode: Text.Wrap
          color: root.accentInk
          font.pixelSize: Style.space(11)
          text: root.coreFeedback
        }

        Rectangle {
          visible: root.approvals.length === 0
          Layout.fillWidth: true
          implicitHeight: emptyDecLbl.implicitHeight + Style.space(18)
          radius: root.shape === "square" ? 0 : Style.space(11)
          color: root.cardFill
          border.color: root.rim
          border.width: 1
          Label {
            id: emptyDecLbl
            anchors.fill: parent
            anchors.margins: Style.space(9)
            wrapMode: Text.Wrap
            color: root.muted
            font.pixelSize: Style.space(12)
            text: "No hay acciones propuestas. Pide a Marea AI guardar una nota, programar un recordatorio, capturar pantalla o preparar un borrador de correo."
          }
        }

        Repeater {
          model: root.approvals
          Rectangle {
            required property var modelData
            Layout.fillWidth: true
            implicitHeight: aprCardCol.implicitHeight + Style.space(14)
            radius: root.shape === "square" ? 0 : Style.space(11)
            color: root.cardFill
            border.color: modelData.status === "pending" ? root.warnTint : root.rim
            border.width: 1
            ColumnLayout {
              id: aprCardCol
              anchors.fill: parent
              anchors.margins: Style.space(7)
              spacing: Style.space(4)
              RowLayout {
                Layout.fillWidth: true
                Label {
                  Layout.fillWidth: true
                  text: String(modelData.roleName || "Marea") + " · " + String(modelData.title || "")
                  font.bold: true
                  font.pixelSize: Style.space(12)
                }
                Label {
                  text: modelData.status === "pending" ? "Pendiente"
                    : modelData.status === "approved" ? "Aprobada"
                    : modelData.status === "rejected" ? "Rechazada" : "Error"
                  color: modelData.status === "pending" ? root.warnTint : root.muted
                  font.pixelSize: Style.space(11)
                }
              }
              Label {
                visible: Boolean(modelData.reason)
                Layout.fillWidth: true
                text: String(modelData.reason || "")
                color: root.muted
                font.pixelSize: Style.space(11)
                wrapMode: Text.Wrap
              }
              Label {
                Layout.fillWidth: true
                text: "Acción exacta: " + String(modelData.preview || "")
                font.pixelSize: Style.space(11)
                wrapMode: Text.Wrap
              }
              RowLayout {
                visible: modelData.status === "pending"
                spacing: Style.space(6)
                KitButton {
                  text: "Aprobar y ejecutar"
                  selected: true
                  onClicked: root.mutateStore({ op: "resolve_approval", approvalId: modelData.id, decision: "approve" })
                }
                KitButton {
                  text: "Rechazar"
                  subtle: true
                  onClicked: root.mutateStore({ op: "resolve_approval", approvalId: modelData.id, decision: "reject" })
                }
              }
              Label {
                visible: modelData.status !== "pending" && Boolean(modelData.resultMessage)
                Layout.fillWidth: true
                text: String(modelData.resultMessage || "")
                color: root.muted
                font.pixelSize: Style.space(10)
                wrapMode: Text.Wrap
              }
            }
          }
        }

        SectionTitle {
          visible: root.auditEntries.length > 0
          text: "Registro de auditoría"
          font.pixelSize: Style.space(15)
        }
        Repeater {
          model: root.auditEntries.slice(0, 12)
          RowLayout {
            required property var modelData
            Layout.fillWidth: true
            spacing: Style.space(6)
            Label {
              text: modelData.decision === "approved" ? "✓" : modelData.decision === "rejected" ? "✕" : "!"
              color: modelData.decision === "approved" ? root.accentInk : root.muted
              font.bold: true
            }
            Label {
              Layout.fillWidth: true
              text: String(modelData.title || "") + " — " + String(modelData.result || "")
              color: root.muted
              font.pixelSize: Style.space(11)
              elide: Text.ElideRight
            }
          }
        }
      }
    }
  }

  // -------------------- PAGE: CONTEXTO (Explicit Local Sources + Notas Guardadas) --------------------
  Component {
    id: contextPage
    Flickable {
      implicitHeight: Math.min(ctxCol.implicitHeight, Style.space(410))
      contentHeight: ctxCol.implicitHeight
      contentWidth: width
      clip: true
      boundsBehavior: Flickable.StopAtBounds

      ColumnLayout {
        id: ctxCol
        width: parent.width
        spacing: Style.space(8)

        SectionTitle { text: "Contexto local seleccionado" }
        Label {
          Layout.fillWidth: true
          wrapMode: Text.Wrap
          color: root.muted
          font.pixelSize: Style.space(11)
          text: "Marea no lee archivos, correo, calendario ni pantalla por su cuenta. Solo se envía a Codex un extracto (máx. 8 000 car.) de las fuentes activadas para esta sesión."
        }

        RowLayout {
          Layout.fillWidth: true
          spacing: Style.space(6)
          Controls.TextField {
            id: sourcePathField
            Layout.fillWidth: true
            placeholderText: "Ruta de archivo local (ej. ~/Documentos/nota.md)"
            color: root.ink
            placeholderTextColor: root.muted
            padding: Style.space(7)
            onActiveFocusChanged: root.editingInput = activeFocus
            onAccepted: {
              if (text.trim()) {
                root.mutateStore({ op: "add_source", path: text.trim(), sessionId: root.activeSessionId })
                text = ""
              }
            }
            background: Rectangle { radius: root.shape === "square" ? 0 : Style.space(8); color: root.buttonFill }
          }
          KitButton {
            text: "Adjuntar"
            enabled: sourcePathField.text.trim() !== ""
            onClicked: {
              root.mutateStore({ op: "add_source", path: sourcePathField.text.trim(), sessionId: root.activeSessionId })
              sourcePathField.text = ""
            }
          }
          KitButton {
            text: root.fileBrowserOpen ? "Cerrar explorador" : "Explorar"
            quiet: true
            onClicked: {
              if (root.fileBrowserOpen) root.fileBrowserOpen = false
              else root.openBrowserAt("")
            }
          }
        }

        Label {
          visible: root.coreFeedback !== ""
          Layout.fillWidth: true
          wrapMode: Text.Wrap
          color: root.accentInk
          font.pixelSize: Style.space(11)
          text: root.coreFeedback
        }

        // Inline sandboxed local file browser (never spawns external window).
        Rectangle {
          visible: root.fileBrowserOpen
          Layout.fillWidth: true
          implicitHeight: browserCol.implicitHeight + Style.space(12)
          radius: root.shape === "square" ? 0 : Style.space(10)
          color: root.cardFill
          border.color: root.rim
          border.width: 1
          ColumnLayout {
            id: browserCol
            anchors.fill: parent
            anchors.margins: Style.space(6)
            spacing: Style.space(5)
            RowLayout {
              Layout.fillWidth: true
              spacing: Style.space(4)
              KitButton { text: "Subir"; quiet: true; onClicked: root.openBrowserAt(root.dirListing.parent) }
              KitButton { text: "Inicio"; quiet: true; onClicked: root.openBrowserAt(root.dirListing.home) }
              KitButton { text: "Notas Marea"; quiet: true; onClicked: root.openBrowserAt(root.dirListing.notesDir) }
              Label {
                Layout.fillWidth: true
                text: String(root.dirListing.path || "")
                color: root.muted
                font.pixelSize: Style.space(10)
                elide: Text.ElideMiddle
              }
            }
            Flickable {
              Layout.fillWidth: true
              Layout.preferredHeight: Style.space(145)
              contentHeight: dirEntriesCol.implicitHeight
              contentWidth: width
              clip: true
              Column {
                id: dirEntriesCol
                width: parent.width
                spacing: 2
                Repeater {
                  model: root.dirListing.entries ?? []
                  RowLayout {
                    required property var modelData
                    width: parent.width
                    KitButton {
                      Layout.fillWidth: true
                      quiet: true
                      glyph: modelData.isDir ? "󰉋" : "󰈙"
                      text: modelData.name + (modelData.isDir ? "/" : (" (" + modelData.sizeBytes + " B)"))
                      onClicked: {
                        if (modelData.isDir) root.openBrowserAt(modelData.path)
                        else {
                          root.mutateStore({ op: "add_source", path: modelData.path, sessionId: root.activeSessionId })
                          root.fileBrowserOpen = false
                        }
                      }
                    }
                  }
                }
              }
            }
          }
        }

        Label {
          visible: root.sources.length === 0
          color: root.muted
          font.pixelSize: Style.space(12)
          text: "No hay archivos locales adjuntados todavía."
        }

        Repeater {
          model: root.sources
          Rectangle {
            required property var modelData
            readonly property bool attached: root.hasSourceAttached(modelData.id)
            Layout.fillWidth: true
            implicitHeight: srcRow.implicitHeight + Style.space(12)
            radius: root.shape === "square" ? 0 : Style.space(10)
            color: root.cardFill
            border.color: attached ? root.accentInk : root.rim
            border.width: 1
            RowLayout {
              id: srcRow
              anchors.fill: parent
              anchors.margins: Style.space(6)
              spacing: Style.space(6)
              ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                Label {
                  Layout.fillWidth: true
                  text: String(modelData.name || "")
                  font.bold: true
                  font.pixelSize: Style.space(12)
                  elide: Text.ElideRight
                }
                Label {
                  Layout.fillWidth: true
                  text: String(modelData.path || "") + " · " + (attached ? "Solo lectura · Activa en esta sesión" : "Solo local · No se envía")
                  color: root.muted
                  font.pixelSize: Style.space(10)
                  elide: Text.ElideMiddle
                }
              }
              KitButton {
                text: attached ? "Activa" : "Incluir"
                selected: attached
                onClicked: root.mutateStore({ op: "toggle_source", sourceId: modelData.id, sessionId: root.activeSessionId })
              }
              KitButton {
                glyph: "󰆴"
                quiet: true
                Accessible.name: "Quitar fuente"
                onClicked: root.mutateStore({ op: "remove_source", sourceId: modelData.id })
              }
            }
          }
        }

        SectionTitle {
          text: "Notas guardadas en Marea (" + root.savedNotes.length + ")"
          font.pixelSize: Style.space(15)
        }
        Label {
          visible: root.savedNotes.length === 0
          color: root.muted
          font.pixelSize: Style.space(11)
          text: "Aún no hay notas en ~/.local/share/marea/notes/. Guarda respuestas desde el chat o usa el botón Nota en Inicio."
        }
        Repeater {
          model: root.savedNotes
          Rectangle {
            required property var modelData
            readonly property bool viewing: root.previewNoteName === modelData.name
            Layout.fillWidth: true
            implicitHeight: noteCol.implicitHeight + Style.space(12)
            radius: root.shape === "square" ? 0 : Style.space(10)
            color: root.cardFill
            border.color: viewing ? root.accentInk : root.rim
            border.width: 1
            ColumnLayout {
              id: noteCol
              anchors.fill: parent
              anchors.margins: Style.space(6)
              spacing: Style.space(4)
              RowLayout {
                Layout.fillWidth: true
                spacing: Style.space(6)
                ColumnLayout {
                  Layout.fillWidth: true
                  spacing: 1
                  Label {
                    Layout.fillWidth: true
                    text: String(modelData.name || "")
                    font.bold: true
                    font.pixelSize: Style.space(12)
                    elide: Text.ElideRight
                  }
                  Label {
                    Layout.fillWidth: true
                    text: String(modelData.updatedAt || "") + " · " + String(modelData.preview || "")
                    color: root.muted
                    font.pixelSize: Style.space(10)
                    elide: Text.ElideRight
                  }
                }
                KitButton {
                  text: viewing ? "Ocultar" : "Leer"
                  quiet: true
                  onClicked: root.previewNoteName = (viewing ? "" : modelData.name)
                }
                KitButton {
                  text: "Usar en AI"
                  onClicked: {
                    root.mutateStore({ op: "add_source", path: modelData.path, sessionId: root.activeSessionId })
                    root.page = "assistant"
                  }
                }
                KitButton {
                  glyph: "󰆴"
                  quiet: true
                  onClicked: root.mutateStore({ op: "delete_note", filename: modelData.name })
                }
              }
              Label {
                visible: viewing
                Layout.fillWidth: true
                text: String(modelData.excerpt || "")
                font.pixelSize: Style.space(11)
                wrapMode: Text.Wrap
              }
            }
          }
        }
      }
    }
  }

  // -------------------- PAGE: AGENDA (Calendario + Recordatorios + Rutinas Pausables) --------------------
  Component {
    id: agendaPage
    Flickable {
      implicitHeight: Math.min(agendaCol.implicitHeight, Style.space(410))
      contentHeight: agendaCol.implicitHeight
      contentWidth: width
      clip: true
      boundsBehavior: Flickable.StopAtBounds

      ColumnLayout {
        id: agendaCol
        width: parent.width
        spacing: Style.space(9)

        Column {
          id: calendar
          Layout.fillWidth: true
          property date month: new Date(clock.date.getFullYear(), clock.date.getMonth(), 1)
          readonly property int first: (month.getDay() + 6) % 7
          readonly property int days: new Date(month.getFullYear(), month.getMonth() + 1, 0).getDate()
          spacing: Style.space(6)
          function shift(offset) { month = new Date(month.getFullYear(), month.getMonth() + offset, 1) }

          RowLayout {
            width: parent.width
            SectionTitle {
              Layout.fillWidth: true
              text: calendar.month.toLocaleDateString(root.locale, "MMMM yyyy")
              font.capitalization: Font.Capitalize
            }
            KitButton { text: "‹"; Accessible.name: "Mes anterior"; onClicked: calendar.shift(-1) }
            KitButton { text: "Hoy"; onClicked: calendar.month = new Date(clock.date.getFullYear(), clock.date.getMonth(), 1) }
            KitButton { text: "›"; Accessible.name: "Mes siguiente"; onClicked: calendar.shift(1) }
          }
          Grid {
            width: parent.width
            columns: 7
            spacing: 2
            Repeater {
              model: ["Lun", "Mar", "Mié", "Jue", "Vie", "Sáb", "Dom"]
              Label {
                required property string modelData
                width: Math.floor((parent.width - 12) / 7)
                text: modelData
                color: root.muted
                font.pixelSize: Style.space(11)
                horizontalAlignment: Text.AlignHCenter
              }
            }
            Repeater {
              model: 7 * Math.ceil((calendar.first + calendar.days) / 7)
              Rectangle {
                required property int index
                readonly property int day: index - calendar.first + 1
                readonly property bool today: clock.date.getDate() === day &&
                  clock.date.getMonth() === calendar.month.getMonth() &&
                  clock.date.getFullYear() === calendar.month.getFullYear()
                width: Math.floor((parent.width - 12) / 7)
                height: Style.space(23)
                radius: root.shape === "square" ? 0 : Style.space(6)
                color: today ? root.selectedFill : "transparent"
                Label {
                  anchors.centerIn: parent
                  text: day >= 1 && day <= calendar.days ? String(day) : ""
                  font.pixelSize: Style.space(11)
                  font.bold: today
                }
              }
            }
          }
        }

        SectionTitle { text: "Recordatorios (omarchy-reminder)"; font.pixelSize: Style.space(15) }
        RowLayout {
          Layout.fillWidth: true
          spacing: Style.space(6)
          Controls.TextField {
            id: remMsg
            Layout.fillWidth: true
            placeholderText: "¿Qué quieres recordar?"
            maximumLength: 180
            color: root.ink
            placeholderTextColor: root.muted
            padding: Style.space(7)
            onActiveFocusChanged: root.editingInput = activeFocus
            background: Rectangle { radius: root.shape === "square" ? 0 : Style.space(7); color: root.buttonFill }
          }
          Controls.TextField {
            id: remMin
            Layout.preferredWidth: Style.space(48)
            text: "15"
            Accessible.name: "Minutos"
            color: root.ink
            padding: Style.space(7)
            inputMethodHints: Qt.ImhDigitsOnly
            validator: IntValidator { bottom: 1; top: 10080 }
            onActiveFocusChanged: root.editingInput = activeFocus
            background: Rectangle { radius: root.shape === "square" ? 0 : Style.space(7); color: root.buttonFill }
          }
          Label { text: "min"; color: root.muted; font.pixelSize: Style.space(11) }
          KitButton {
            text: "Programar"
            enabled: !reminderCreate.running && remMin.acceptableInput && remMsg.text.trim() !== ""
            onClicked: {
              root.reminderFeedback = ""
              reminderCreate.command = ["omarchy-reminder", String(Number(remMin.text)), remMsg.text.trim()]
              reminderCreate.running = true
              remMsg.text = ""
            }
          }
        }
        Label {
          visible: root.reminderFeedback !== "" || reminderCreate.running
          text: reminderCreate.running ? "Programando…" : root.reminderFeedback
          color: root.muted
          font.pixelSize: Style.space(11)
        }
        Label {
          visible: reminderList.running || root.reminders.length === 0
          text: reminderList.running ? "Cargando recordatorios…" : "Sin recordatorios pendientes."
          color: root.muted
          font.pixelSize: Style.space(11)
        }
        Repeater {
          model: root.reminders
          RowLayout {
            required property var modelData
            Layout.fillWidth: true
            Label { Layout.fillWidth: true; text: String(modelData.label ?? "").slice(0, 180); elide: Text.ElideRight; font.pixelSize: Style.space(12) }
            Label { text: String(modelData.atTime ?? "").slice(0, 8); color: root.muted; font.pixelSize: Style.space(11) }
          }
        }

        RowLayout {
          Layout.fillWidth: true
          SectionTitle { Layout.fillWidth: true; text: "Rutinas visibles (opt-in)"; font.pixelSize: Style.space(15) }
          KitButton {
            text: root.routineEditorOpen ? "Cerrar" : "+ Nueva rutina"
            onClicked: {
              root.editingRoutineId = ""
              rtnNameField.text = ""
              rtnPromptField.text = ""
              rtnSchedValField.text = "09:00"
              root.routineEditorOpen = !root.routineEditorOpen
            }
          }
        }
        Label {
          Layout.fillWidth: true
          wrapMode: Text.Wrap
          color: root.muted
          font.pixelSize: Style.space(10)
          text: "Las rutinas están en pausa por defecto y solo usan temporizadores de systemd --user visibles si tú los activas."
        }

        Rectangle {
          visible: root.routineEditorOpen
          Layout.fillWidth: true
          implicitHeight: rtnEditCol.implicitHeight + Style.space(12)
          radius: root.shape === "square" ? 0 : Style.space(10)
          color: root.cardFill
          border.color: root.accentInk
          border.width: 1
          property string pickedKind: "manual"
          ColumnLayout {
            id: rtnEditCol
            anchors.fill: parent
            anchors.margins: Style.space(6)
            spacing: Style.space(5)
            RowLayout {
              Layout.fillWidth: true
              spacing: Style.space(5)
              Controls.TextField {
                id: rtnNameField
                Layout.preferredWidth: Style.space(170)
                placeholderText: "Nombre (ej. Revisión)"
                color: root.ink
                placeholderTextColor: root.muted
                padding: Style.space(6)
                onActiveFocusChanged: root.editingInput = activeFocus
                background: Rectangle { radius: root.shape === "square" ? 0 : Style.space(7); color: root.buttonFill }
              }
              KitButton { text: "Manual"; selected: rtnEditCol.parent.pickedKind === "manual"; quiet: rtnEditCol.parent.pickedKind !== "manual"; onClicked: rtnEditCol.parent.pickedKind = "manual" }
              KitButton { text: "Diaria"; selected: rtnEditCol.parent.pickedKind === "daily_hhmm"; quiet: rtnEditCol.parent.pickedKind !== "daily_hhmm"; onClicked: rtnEditCol.parent.pickedKind = "daily_hhmm" }
              KitButton { text: "Cada N h"; selected: rtnEditCol.parent.pickedKind === "interval_hours"; quiet: rtnEditCol.parent.pickedKind !== "interval_hours"; onClicked: { rtnEditCol.parent.pickedKind = "interval_hours"; if (rtnSchedValField.text.indexOf(":") !== -1) rtnSchedValField.text = "6" } }
              Controls.TextField {
                id: rtnSchedValField
                visible: rtnEditCol.parent.pickedKind !== "manual"
                Layout.preferredWidth: Style.space(68)
                text: "09:00"
                color: root.ink
                padding: Style.space(6)
                onActiveFocusChanged: root.editingInput = activeFocus
                background: Rectangle { radius: root.shape === "square" ? 0 : Style.space(7); color: root.buttonFill }
              }
            }
            Controls.TextField {
              id: rtnPromptField
              Layout.fillWidth: true
              placeholderText: "Instrucción para la rutina…"
              color: root.ink
              placeholderTextColor: root.muted
              padding: Style.space(6)
              onActiveFocusChanged: root.editingInput = activeFocus
              background: Rectangle { radius: root.shape === "square" ? 0 : Style.space(7); color: root.buttonFill }
            }
            KitButton {
              text: "Guardar rutina"
              enabled: rtnNameField.text.trim() !== "" && rtnPromptField.text.trim() !== ""
              onClicked: {
                root.mutateStore({
                  op: "save_routine",
                  id: root.editingRoutineId,
                  name: rtnNameField.text.trim(),
                  prompt: rtnPromptField.text.trim(),
                  roleId: root.activeRole?.id ?? "marea-lead",
                  sourceIds: root.activeSession?.attachedSourceIds ?? [],
                  scheduleKind: rtnEditCol.parent.pickedKind,
                  scheduleValue: rtnSchedValField.text.trim()
                })
                root.routineEditorOpen = false
              }
            }
          }
        }

        Label {
          visible: root.routines.length === 0
          color: root.muted
          font.pixelSize: Style.space(11)
          text: "No has creado rutinas todavía."
        }
        Repeater {
          model: root.routines
          Rectangle {
            required property var modelData
            Layout.fillWidth: true
            implicitHeight: rtnCol.implicitHeight + Style.space(12)
            radius: root.shape === "square" ? 0 : Style.space(10)
            color: root.cardFill
            border.color: modelData.enabled ? root.accentInk : root.rim
            border.width: 1
            ColumnLayout {
              id: rtnCol
              anchors.fill: parent
              anchors.margins: Style.space(6)
              spacing: Style.space(4)
              RowLayout {
                Layout.fillWidth: true
                spacing: Style.space(5)
                ColumnLayout {
                  Layout.fillWidth: true
                  spacing: 1
                  Label {
                    Layout.fillWidth: true
                    text: String(modelData.name || "") + " · " + (modelData.scheduleKind === "manual" ? "Manual" : modelData.scheduleKind === "daily_hhmm" ? ("Diaria " + modelData.scheduleValue) : ("Cada " + modelData.scheduleValue + " h"))
                    font.bold: true
                    font.pixelSize: Style.space(12)
                    elide: Text.ElideRight
                  }
                  Label {
                    Layout.fillWidth: true
                    text: modelData.lastRunAt ? ("Última: " + modelData.lastStatus + " · " + modelData.lastSummary) : String(modelData.prompt || "")
                    color: root.muted
                    font.pixelSize: Style.space(10)
                    elide: Text.ElideRight
                  }
                }
                KitButton {
                  text: root.aiRunning ? "…" : "Ejecutar"
                  enabled: !root.aiRunning
                  onClicked: {
                    root.runRoutineNow(modelData.id)
                    root.page = "assistant"
                  }
                }
                KitButton {
                  visible: modelData.scheduleKind !== "manual"
                  text: modelData.enabled ? "Pausar" : "Programar"
                  selected: Boolean(modelData.enabled)
                  onClicked: root.mutateStore({ op: "toggle_routine_schedule", routineId: modelData.id, enabled: !modelData.enabled })
                }
                KitButton {
                  glyph: "󰆴"
                  quiet: true
                  onClicked: root.mutateStore({ op: "delete_routine", routineId: modelData.id })
                }
              }
            }
          }
        }
      }
    }
  }

  // -------------------- PAGE: MÁS (Captura, Correo, Runtimes, Atajos teclado) --------------------
  Component {
    id: toolsPage
    Flickable {
      implicitHeight: Math.min(toolsCol.implicitHeight, Style.space(390))
      contentHeight: toolsCol.implicitHeight
      contentWidth: width
      clip: true
      boundsBehavior: Flickable.StopAtBounds

      ColumnLayout {
        id: toolsCol
        width: parent.width
        spacing: Style.space(9)

        SectionTitle { text: "Captura rápida" }
        Flow {
          Layout.fillWidth: true
          spacing: Style.space(6)
          Repeater {
            model: [
              { icon: "󰄀", name: "Captura de pantalla", command: "omarchy-capture-screenshot" },
              { icon: "󰑊", name: "Grabar pantalla", command: "omarchy-capture-screenrecording" },
              { icon: "󰕧", name: "Grabar con cámara", command: "omarchy-capture-screenrecording --with-webcam" }
            ]
            KitButton {
              required property var modelData
              text: modelData.name
              glyph: modelData.icon
              onClicked: root.launch(modelData.command)
            }
          }
        }

        SectionTitle { text: "Correo"; font.pixelSize: Style.space(15) }
        Label {
          Layout.fillWidth: true
          wrapMode: Text.Wrap
          color: root.muted
          font.pixelSize: Style.space(11)
          text: "Marea no lee tu correo. Redactar abre tu aplicación predeterminada sin acceso al buzón."
        }
        KitButton { text: "Redactar correo"; glyph: "󰇮"; onClicked: root.launch("xdg-email mailto:") }

        SectionTitle { text: "Runtimes detectados"; font.pixelSize: Style.space(15) }
        Repeater {
          model: root.runtimesInfo?.runtimes ?? []
          RowLayout {
            required property var modelData
            Layout.fillWidth: true
            Label { text: String(modelData.name || ""); font.bold: true; font.pixelSize: Style.space(12) }
            Label {
              Layout.fillWidth: true
              text: String(modelData.statusText || "")
              color: modelData.ready ? root.accentInk : root.muted
              font.pixelSize: Style.space(11)
              elide: Text.ElideRight
            }
          }
        }

        SectionTitle { text: "Atajos de teclado"; font.pixelSize: Style.space(15) }
        Label {
          Layout.fillWidth: true
          wrapMode: Text.Wrap
          color: root.muted
          font.pixelSize: Style.space(11)
          text: "Ctrl+K paleta rápida · Alt+1..6 vistas · Enter enviar / Shift+Enter nueva línea · Esc cerrar cajones o notch · Arrastra archivos sobre la píldora superior para abrir la Bandeja."
        }
      }
    }
  }

  // -------------------- PAGE: AJUSTES (Esquinas, Almacenamiento y Privacidad) --------------------
  Component {
    id: settingsPage
    Flickable {
      implicitHeight: Math.min(setCol.implicitHeight, Style.space(390))
      contentHeight: setCol.implicitHeight
      contentWidth: width
      clip: true
      boundsBehavior: Flickable.StopAtBounds

      ColumnLayout {
        id: setCol
        width: parent.width
        spacing: Style.space(9)

        SectionTitle { text: "Aspecto del notch" }
        Label { text: "Esquinas"; color: root.muted; font.pixelSize: Style.space(11) }
        Flow {
          Layout.fillWidth: true
          spacing: Style.space(6)
          Repeater {
            model: [
              { value: "system", name: "Sistema" },
              { value: "square", name: "Rectas" },
              { value: "soft", name: "Suaves" },
              { value: "round", name: "Redondeadas" }
            ]
            KitButton {
              required property var modelData
              text: modelData.name
              selected: root.shape === modelData.value
              onClicked: root.shapeSelected(modelData.value)
            }
          }
        }

        SectionTitle { text: "Privacidad y datos locales"; font.pixelSize: Style.space(15) }
        Label {
          Layout.fillWidth: true
          wrapMode: Text.Wrap
          color: root.muted
          font.pixelSize: Style.space(11)
          text: "Las sesiones, roles, bandeja, notas, rutinas y auditoría se guardan localmente en: " + (root.snapshot?.dataDir ?? "~/.local/share/marea") + "\n" +
                "Las consultas AI se envían a Codex (OpenAI) en modo efímero (--ephemeral) y solo lectura aislada sin acceso a tu carpeta personal salvo las fuentes que adjuntes."
        }

        RowLayout {
          spacing: Style.space(6)
          KitButton {
            visible: !root.confirmWipeOpen
            text: "Borrar todo el historial local"
            onClicked: root.confirmWipeOpen = true
          }
          KitButton {
            visible: root.confirmWipeOpen
            text: "Confirmar borrado completo"
            highlightWarn: true
            onClicked: {
              root.confirmWipeOpen = false
              root.mutateStore({ op: "wipe_all" })
            }
          }
          KitButton {
            visible: root.confirmWipeOpen
            text: "Cancelar"
            quiet: true
            onClicked: root.confirmWipeOpen = false
          }
        }
      }
    }
  }

  component Label: Text {
    textFormat: Text.PlainText
    color: root.ink
    font.family: "sans-serif"
    font.pixelSize: Style.space(13)
  }

  component SectionTitle: Label {
    font.pixelSize: Style.space(18)
    font.weight: Font.DemiBold
  }

  component KitButton: Controls.Button {
    id: control
    property bool selected: false
    property bool quiet: false
    property bool subtle: false
    property bool highlightWarn: false
    property string glyph: ""

    horizontalPadding: Style.space(8)
    verticalPadding: Style.space(5)
    implicitHeight: Math.max(Style.space(26), contentItem.implicitHeight + verticalPadding * 2)
    hoverEnabled: true

    contentItem: RowLayout {
      spacing: Style.space(5)
      Label {
        Layout.alignment: Qt.AlignVCenter
        visible: control.glyph !== ""
        text: control.glyph
        font.family: Style.font.family
        font.pixelSize: Style.space(14)
        color: control.highlightWarn ? root.warnTint : ((control.quiet && !control.selected) ? root.muted : root.ink)
      }
      Label {
        Layout.alignment: Qt.AlignVCenter
        visible: control.text !== ""
        text: control.text
        font.pixelSize: Style.space(12)
        color: !control.enabled ? root.muted
          : control.highlightWarn ? root.warnTint
          : ((control.quiet && !control.selected) ? root.muted : root.ink)
      }
    }
    background: Rectangle {
      radius: root.shape === "square" ? 0 : height / 2
      border.width: control.visualFocus || control.highlightWarn || control.subtle ? 1 : 0
      border.color: control.highlightWarn ? root.warnTint : control.visualFocus ? root.accentInk : root.rim
      color: control.down || control.selected ? root.selectedFill
        : control.hovered || control.visualFocus ? root.hoverFill
        : control.quiet ? "transparent" : (control.subtle ? root.cardFill : root.buttonFill)
    }
  }
}
