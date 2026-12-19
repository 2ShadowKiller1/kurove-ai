import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Mpris
import qs.Commons
import qs.Commons as Commons
import "pages" as Pages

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
  property int maxPanelHeight: Style.space(580)

  signal shapeSelected(string value)
  signal weatherReceived(string value)
  signal mprisIdentitySelected(string value)
  signal openDesktopWorkspace()
  signal restoreDraft(string draft)
  signal clearDraft()
  signal dismissed()

  function _srgb(c) { return c <= 0.03928 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4) }
  function _lum(col) { return 0.2126 * _srgb(col.r) + 0.7152 * _srgb(col.g) + 0.0722 * _srgb(col.b) }
  function _contrast(a, b) {
    const la = _lum(a), lb = _lum(b)
    return (Math.max(la, lb) + 0.05) / (Math.min(la, lb) + 0.05)
  }
  function _blend(a, b, t) {
    return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, 1)
  }
  function _bestBw(bg) {
    const dark = Qt.rgba(0.063, 0.071, 0.078, 1)
    const light = Qt.rgba(0.969, 0.973, 0.980, 1)
    return _contrast(bg, dark) >= _contrast(bg, light) ? dark : light
  }
  function _bestOn(bg, pref1, pref2) {
    if (_contrast(pref1, bg) >= 4.5) return pref1
    if (_contrast(pref2, bg) >= 4.5) return pref2
    return _bestBw(bg)
  }
  function _ensureReadable(tint, bg, minRatio) {
    if (_contrast(tint, bg) >= minRatio) return tint
    const target = _contrast(ink, bg) >= minRatio ? ink : _bestBw(bg)
    for (let step = 1; step <= 10; step++) {
      const candidate = _blend(tint, target, step / 10)
      if (_contrast(candidate, bg) >= minRatio) return candidate
    }
    return target
  }

  readonly property color themedSurface: Commons.Color.popups.background
  readonly property color surface: "#000000"
  readonly property color ink: "#FFFFFF"
  readonly property color rim: "#26262A"
  readonly property color cardFill: "#121214"
  readonly property color buttonFill: "#1C1C1E"
  readonly property color hoverFill: "#2A2A2E"
  readonly property color muted: "#98989F"
  readonly property color rawAccent: Commons.Color.accent
  readonly property color selectedFill: "#2A2A2F"
  readonly property color accentInk: _ensureReadable(rawAccent, buttonFill, 4.5)
  readonly property color selectedInk: "#FFFFFF"
  readonly property color warnTint: _ensureReadable(Commons.Color.warning ?? "#e0af68", cardFill, 4.5)
  readonly property color errTint: _ensureReadable(Commons.Color.urgent ?? "#f7768e", cardFill, 4.5)

  readonly property var locale: {
    const sys = Qt.locale()
    return sys.name.startsWith("es") ? sys : Qt.locale("es_ES")
  }
  readonly property date clockDate: clock.date
  readonly property bool compactHeader: width <= Style.space(460)
  readonly property int headerReserve: headerGrid.implicitHeight + (paletteOpen ? palRect.implicitHeight + layoutRoot.spacing : 0) + layoutRoot.spacing * 2 + 2
  readonly property int pageMaxHeight: Math.max(Style.space(220), maxPanelHeight - headerReserve)
  readonly property var weatherParts: lastWeatherStatus.split(/\s*·\s*/)
  readonly property int cornerPx: root.shape === "square" ? 0 : Style.space(12)
  readonly property var week: {
    const now = clock.date
    const monday = now.getDate() - (now.getDay() + 6) % 7
    return Array.from({ length: 7 }, (_, day) => new Date(now.getFullYear(), now.getMonth(), monday + day))
  }

  // Keep the notch open whenever the user is typing, waiting for Codex, dragging out, or editing drawers.
  readonly property bool aiRunning: bridge.aiRunning
  readonly property bool mutateBusy: bridge.mutateBusy
  readonly property bool weatherRunning: bridge.weatherRunning
  readonly property bool weatherFailed: bridge.weatherFailed
  readonly property bool reminderListRunning: bridge.reminderListRunning
  readonly property bool reminderCreateRunning: bridge.reminderCreateRunning
  property bool trayDraggingOut: false
  property bool trayFolderOpen: false
  property bool trayShelfDragActive: false
  property bool mirrorActive: false
  property bool nookCustomizeOpen: false
  readonly property bool holdOpen: aiRunning || editingInput || fileBrowserOpen || roleEditorOpen || confirmWipeOpen || sessionRenameOpen || quickNoteOpen || routineEditorOpen || paletteOpen || trayDraggingOut || (page === "tray" && (trayFolderOpen || trayShelfDragActive)) || nookCustomizeOpen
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
  property var _pendingNookWidgets: null
  readonly property var nookWidgets: _pendingNookWidgets !== null ? _pendingNookWidgets : (snapshot?.nookWidgets ?? ["media", "calendar", "mirror"])
  readonly property var todos: snapshot?.todos ?? []
  property int pendingApprovalsCount: snapshot?.pendingApprovalsCount ?? 0
  property var runtimesInfo: snapshot?.runtimes ?? ({ codexReady: false, models: [], runtimes: [], defaultModel: "", defaultEffort: "medium" })
  readonly property var connectorsInfo: snapshot?.connectors ?? ({ ecosystem: "omarchy", context: { indexCodexSessions: false }, calendar: { enabled: false, events: [] }, contacts: { enabled: false, items: [] }, photos: { enabled: false, items: [] } })
  readonly property var agentConversations: snapshot?.agentConversations ?? []
  readonly property var knowledgeGraph: snapshot?.knowledgeGraph ?? ({ nodes: [], edges: [] })
  readonly property string conversationsDir: snapshot?.conversationsDir ?? ""
  property string activeSessionId: snapshot?.activeSessionId ?? ""
  readonly property var activeSession: findById(sessions, activeSessionId) ?? (sessions.length > 0 ? sessions[0] : null)
  readonly property var activeRole: findById(roles, activeSession?.roleId ?? "") ?? (roles.length > 0 ? roles[0] : null)
  readonly property var conversation: activeSession?.messages ?? []
  readonly property var availableModels: runtimesInfo?.allModels && runtimesInfo.allModels.length > 0 ? runtimesInfo.allModels : (runtimesInfo?.models ?? [])
  readonly property string activeRuntimeId: {
    const sr = String(activeSession?.runtime || "auto")
    if (sr && sr !== "auto") return sr
    const rr = String(activeRole?.runtime || "auto")
    if (rr && rr !== "auto") return rr
    return String(runtimesInfo?.activeRuntime || "codex")
  }
  readonly property string activeModelId: (activeSession?.model || activeRole?.model || runtimesInfo?.defaultModel || "")
  readonly property string activeEffort: (activeSession?.reasoningEffort || activeRole?.reasoningEffort || runtimesInfo?.defaultEffort || "medium")
  readonly property string storageWarning: snapshot?.storageWarning ?? ""

  // Collaborative Room & Orchestrator UI state.
  property bool roomMode: false
  property bool orchestrateMode: false
  property var roomRoleIds: ["marea-research", "marea-writer", "marea-lead"]
  property var roomLiveSteps: []
  property var expandedRoomMessageIds: ({})
  property string inspectedSourceKey: ""

  // Transient UI state.
  property var reminders: []
  property string reminderFeedback: ""
  property string batteryStatus: ""
  property int focusPresetSec: 25 * 60
  property int focusRemainingSec: 25 * 60
  property bool focusRunning: false
  property string focusPhase: "Enfoque"
  property string pendingPromptText: ""
  property string lastSubmittedDraft: ""
  property string aiFeedback: ""
  property string aiFeedbackTone: "muted"
  property string aiStreamStatus: ""
  property string streamingText: ""
  property string streamingRoleName: ""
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
  property var searchHits: []
  property bool searchBusy: false
  property string searchError: ""
  property int _searchReqToken: 0
  property string _pendingSearchQuery: ""
  property int mediaTick: 0
  property int desiredHeight: Math.max(Style.space(116), layoutRoot.implicitHeight)

  // PipeWire default audio sink volume.
  property real sinkVolume: 0.5
  property bool sinkMuted: false
  property bool sinkAvailable: false
  property bool sinkSliderPressed: false
  property bool _pendingVolWrite: false
  property real _pendingVolValue: 0.5
  readonly property string wpctlCommand: Quickshell.env("MAREA_WPCTL_BIN") || "wpctl"

  // Live local media player (passive MPRIS binding).
  readonly property string systemUserName: {
    const raw = String(Quickshell.env("USER") || "Usuario").trim()
    return raw ? (raw.charAt(0).toUpperCase() + raw.slice(1)) : "Usuario"
  }
  property string selectedMprisIdentity: ""
  function _isAudiblePlayer(p) {
    if (!p) return false
    if (p.isPlaying) return true
    const id = String(p.identity || p.dbusName || "").toLowerCase()
    const isBrowser = id.indexOf("chrom") !== -1 || id.indexOf("firefox") !== -1 || id.indexOf("brave") !== -1 || id.indexOf("edge") !== -1
    if (isBrowser) return false
    return Boolean(String(p.trackTitle || "").trim() || String(p.trackArtist || "").trim())
  }
  readonly property var mprisPlayers: {
    const raw = Mpris.players ? Mpris.players.values : []
    const out = []
    for (let i = 0; i < raw.length; i++) if (_isAudiblePlayer(raw[i])) out.push(raw[i])
    return out
  }
  function playerIdentityKey(p) { return p ? String(p.identity || p.dbusName || "") : "" }
  readonly property var activePlayer: {
    if (selectedMprisIdentity !== "") {
      for (let i = 0; i < mprisPlayers.length; i++) {
        const p = mprisPlayers[i]
        if (p && playerIdentityKey(p) === selectedMprisIdentity) return p
      }
    }
    for (let i = 0; i < mprisPlayers.length; i++) if (mprisPlayers[i]?.isPlaying) return mprisPlayers[i]
    return mprisPlayers.length > 0 ? mprisPlayers[0] : null
  }
  readonly property bool hasMedia: !!activePlayer && (Boolean(activePlayer.isPlaying) || Boolean(String(activePlayer.trackTitle || "").trim() || String(activePlayer.trackArtist || "").trim()))
  readonly property bool hasTrackProgress: hasMedia && Boolean(activePlayer?.positionSupported && activePlayer?.lengthSupported && Number(activePlayer?.length ?? 0) > 0)
  readonly property real trackLengthSec: hasTrackProgress ? Number(activePlayer?.length ?? 0) : 0
  readonly property real trackPosSec: {
    void root.mediaTick
    return hasTrackProgress ? Math.max(0, Math.min(trackLengthSec, Number(activePlayer?.position ?? 0))) : 0
  }

  implicitWidth: Math.min(Style.space(820), parent?.width ?? Style.space(820))
  implicitHeight: desiredHeight

  Component.onCompleted: {
    refreshSnapshot()
    if (expanded && page === "home") refreshSinkVolume()
  }

  onExpandedChanged: {
    if (expanded) {
      refreshSnapshot()
      if (page === "home") {
        refreshSinkVolume()
        if (hasNookWidget("reminders") || hasNookWidget("calendar")) bridge.refreshReminders(true)
        if (hasNookWidget("actions")) bridge.refreshBatteryStatus()
      }
      if (page === "agenda") bridge.refreshReminders(false)
      if (!editingInput) Qt.callLater(() => root.forceActiveFocus())
    } else {
      fileBrowserOpen = false; roleEditorOpen = false; confirmWipeOpen = false
      sessionRenameOpen = false; quickNoteOpen = false; routineEditorOpen = false
      paletteOpen = false; trayDraggingOut = false; trayFolderOpen = false; trayShelfDragActive = false; mirrorActive = false; nookCustomizeOpen = false
    }
  }

  onPageChanged: {
    coreFeedback = ""
    if (page !== "home") { mirrorActive = false; nookCustomizeOpen = false }
    if (expanded && page === "home") {
      refreshSinkVolume()
      if (hasNookWidget("reminders") || hasNookWidget("calendar")) bridge.refreshReminders(true)
      if (hasNookWidget("actions")) bridge.refreshBatteryStatus()
    }
    if (page === "agenda") bridge.refreshReminders(false)
    if (page === "assistant") scrollConversationToEnd()
  }

  onStreamingTextChanged: if (page === "assistant" && streamingText !== "") scrollConversationToEnd()

  onPaletteOpenChanged: {
    if (!paletteOpen) {
      bridge.stopSearchDebounce()
      _searchReqToken++
      _pendingSearchQuery = ""
      searchBusy = false; searchError = ""; searchHits = []
    }
  }

  onPaletteQueryChanged: {
    const clean = paletteQuery.trim()
    _searchReqToken++
    if (!clean) {
      bridge.stopSearchDebounce()
      _pendingSearchQuery = ""
      searchBusy = false; searchError = ""; searchHits = []
      return
    }
    searchBusy = true
    searchError = ""
    bridge.restartSearchDebounce()
  }

  onSnapshotChanged: {
    if (bridge.mutationQueue.length === 0) _pendingNookWidgets = null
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

  function asList(v) { return (v && typeof v !== "string" && typeof v.length === "number") ? v : [] }
  function findById(list, idValue) {
    if (!asList(list).length || !idValue) return null
    for (let i = 0; i < list.length; i++) if (list[i]?.id === idValue) return list[i]
    return null
  }
  function hasSourceAttached(sourceId) { return (activeSession?.attachedSourceIds ?? []).indexOf(sourceId) !== -1 }
  function hasConversationAttached(convId) {
    const refs = activeSession?.attachedConversationRefs ?? []
    for (let i = 0; i < refs.length; i++) if (refs[i]?.id === convId) return true
    return false
  }
  function openDashboardSection(section) {
    openDesktopWorkspace()
    const clean = String(section || "overview").replace(/[^a-zA-Z0-9_-]/g, "")
    launch('"$HOME/.local/bin/marea" --workspace --section ' + clean)
  }
  function approvalForId(aid) { return findById(approvals, aid) }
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
    return Qt.rgba(surface.r + (tint.r - surface.r) * amount, surface.g + (tint.g - surface.g) * amount, surface.b + (tint.b - surface.b) * amount, 1)
  }
  function copyPlainText(value) {
    clipboardSink.text = String(value || "")
    clipboardSink.selectAll()
    clipboardSink.copy()
    coreFeedback = "Copiado al portapapeles."
  }
  function copyTrayItem(item) { bridge.copyTrayItem(item) }
  function refreshSinkVolume() { bridge.refreshSinkVolume() }
  function queueSinkVolumeWrite(val) { bridge.queueSinkVolumeWrite(val) }
  function toggleSinkMute() { bridge.toggleSinkMute() }
  function refreshSnapshot() { bridge.refreshSnapshot() }
  function mutateStore(payload) { bridge.mutateStore(payload) }
  function openBrowserAt(path) { bridge.openBrowserAt(path) }
  function pasteFromClipboard() { bridge.pasteFromClipboard() }
  function fetchWeather() { bridge.fetchWeather() }
  function refreshReminders(quiet) { bridge.refreshReminders(Boolean(quiet)) }
  function scheduleReminder(minutesStr, msg) { bridge.scheduleReminder(minutesStr, msg) }
  function clearReminders() { bridge.clearReminders() }
  function refreshBatteryStatus() { bridge.refreshBatteryStatus() }
  function launch(command) { bridge.launchSystem(command) }

  readonly property var nookWidgetCatalog: [
    { id: "media", icon: "󰎈", name: "Multimedia y audio", desc: "Carátula, controles MPRIS y volumen" },
    { id: "calendar", icon: "󰃭", name: "Calendario", desc: "Tira de días elegante y eventos de hoy" },
    { id: "todos", icon: "󰄬", name: "Tareas pendientes", desc: "Checklist rápido persistente" },
    { id: "reminders", icon: "󰢌", name: "Recordatorios", desc: "Temporizadores y alertas omarchy" },
    { id: "focus", icon: "󰔟", name: "Enfoque (Pomodoro)", desc: "Bloques de 25m / 5m / 15m con aviso" },
    { id: "actions", icon: "󰄀", name: "Acciones y sistema", desc: "Capturas, clima y batería" },
    { id: "tray", icon: "󰆓", name: "Bandeja rápida", desc: "Últimos archivos y recortes" },
    { id: "mirror", icon: "󰖠", name: "Espejo de cámara", desc: "Vista circular opt-in" }
  ]

  function nookWidgetMeta(widgetId) {
    for (let i = 0; i < nookWidgetCatalog.length; i++) {
      if (nookWidgetCatalog[i].id === widgetId) return nookWidgetCatalog[i]
    }
    return { id: widgetId, icon: "✦", name: widgetId, desc: "" }
  }
  function hasNookWidget(widgetId) { return asList(nookWidgets).indexOf(widgetId) !== -1 }
  function addNookWidget(widgetId) {
    const cur = asList(nookWidgets).slice()
    if (cur.indexOf(widgetId) !== -1) return
    cur.push(widgetId)
    _pendingNookWidgets = cur
    mutateStore({ op: "set_nook_widgets", widgets: cur })
  }
  function removeNookWidget(widgetId) {
    const cur = asList(nookWidgets).slice()
    if (cur.length <= 1) { coreFeedback = "El Nook necesita al menos un widget activo."; return }
    const next = cur.filter(w => w !== widgetId)
    if (widgetId === "mirror") mirrorActive = false
    _pendingNookWidgets = next
    mutateStore({ op: "set_nook_widgets", widgets: next })
  }
  function moveNookWidget(widgetId, delta) {
    const cur = asList(nookWidgets).slice()
    const idx = cur.indexOf(widgetId)
    const dst = idx + delta
    if (idx < 0 || dst < 0 || dst >= cur.length) return
    const tmp = cur[dst]
    cur[dst] = cur[idx]
    cur[idx] = tmp
    _pendingNookWidgets = cur
    mutateStore({ op: "set_nook_widgets", widgets: cur })
  }
  function resetNookWidgets() {
    _pendingNookWidgets = ["media", "calendar", "mirror"]
    mutateStore({ op: "set_nook_widgets", reset: true })
  }
  function setFocusPreset(minutes, phaseName) {
    focusRunning = false
    focusPhase = phaseName || "Enfoque"
    focusPresetSec = Math.max(60, Math.round(Number(minutes || 25) * 60))
    focusRemainingSec = focusPresetSec
  }
  function toggleFocusRunning() {
    if (focusRemainingSec <= 0) focusRemainingSec = focusPresetSec
    focusRunning = !focusRunning
  }
  function resetFocusTimer() {
    focusRunning = false
    focusRemainingSec = focusPresetSec
  }
  function cancelAiRequest() { bridge.cancelAiRequest() }
  function scrollConversationToEnd() {
    Qt.callLater(() => {
      if (root.chatScroller) root.chatScroller.contentY = Math.max(0, root.chatScroller.contentHeight - root.chatScroller.height)
    })
  }
  function openSessionById(sid) {
    if (!sid) return
    mutateStore({ op: "select_session", sessionId: String(sid) })
    page = "assistant"
  }
  function openSearchHit(hit) {
    paletteOpen = false
    if (!hit) return
    const k = String(hit.kind || "").toLowerCase()
    if (k === "session" || k === "message") {
      if (hit.sessionId) mutateStore({ op: "select_session", sessionId: String(hit.sessionId) })
      page = "assistant"
    } else if (k === "note") {
      previewNoteName = String(hit.sourceName || hit.title || hit.id || "")
      page = "context"
    } else if (k === "source") {
      page = "context"
    } else if (k === "routine") {
      page = "agenda"
    } else if (k === "audit") {
      page = "decisions"
    }
  }
  function handleDropUrls(urls) {
    if (!urls) return
    paletteOpen = false; quickNoteOpen = false; routineEditorOpen = false
    fileBrowserOpen = false; roleEditorOpen = false; sessionRenameOpen = false; confirmWipeOpen = false
    page = "tray"
    const arr = asList(urls).length ? urls : [urls]
    for (let i = 0; i < arr.length; i++) {
      const val = String(arr[i] || "").trim()
      if (!val) continue
      if (val.indexOf("text:") === 0) mutateStore({ op: "add_tray_snippet", text: val.slice(5) })
      else mutateStore({ op: "add_tray_file", path: val })
    }
  }
  function toggleRoomRole(rid) {
    let next = (roomRoleIds || []).slice()
    const idx = next.indexOf(rid)
    if (idx !== -1) {
      if (next.length <= 2) { coreFeedback = "La sala necesita al menos 2 roles."; return }
      next.splice(idx, 1)
    } else {
      if (next.length >= 4) next.shift()
      next.push(rid)
    }
    roomRoleIds = next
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
    if (!question || aiRunning) return
    aiTimedOut = false; aiCancelledByUser = false; lastTurnOutcome = ""
    roomLiveSteps = []; streamingText = ""; streamingRoleName = ""; aiFeedbackTone = "muted"
    const useRoom = (roomMode || orchestrateMode) && selectedRoomRoleObjects().length >= 2
    aiFeedback = orchestrateMode ? ("Kurove orquestando subagentes (" + activeRuntimeId + ")…")
      : (useRoom ? ("Iniciando sala colaborativa (" + activeRuntimeId + ")…") : ("Consultando " + activeRuntimeId + "…"))
    aiStreamStatus = aiFeedback; pendingPromptText = question; lastSubmittedDraft = question
    clearDraft()
    const req = {
      sessionId: activeSessionId, prompt: question,
      runtime: activeRuntimeId,
      model: activeSession?.model || activeRole?.model || "",
      reasoningEffort: activeEffort, timeoutSec: Math.max(1, Math.round(root.requestTimeoutMs / 1000))
    }
    if (useRoom) {
      req.roleIds = root.roomRoleIds.slice()
      req.mode = orchestrateMode ? "orchestrate" : "sequential"
    }
    bridge.startAiCommand(["python3", root.coreScriptPath, useRoom ? "run-room" : "run-turn", "--stdin-json"], JSON.stringify(req) + "\n")
    scrollConversationToEnd()
  }
  function cycleRuntime() {
    const rts = (runtimesInfo?.runtimes || []).filter(r => r.authorized || r.ready).map(r => r.id)
    if (rts.length === 0) return
    const idx = rts.indexOf(activeRuntimeId)
    const next = rts[(idx + 1) % rts.length]
    mutateStore({ op: "update_session", sessionId: activeSessionId, runtime: next })
  }
  function askRoom(text) {
    const prev = roomMode; roomMode = true
    askMarea(text)
    if (!aiRunning) roomMode = prev
  }
  function runRoutineNow(routineId) {
    if (aiRunning || !routineId) return
    aiTimedOut = false; aiCancelledByUser = false; lastTurnOutcome = ""
    roomLiveSteps = []; streamingText = ""; streamingRoleName = ""; aiFeedbackTone = "muted"
    aiFeedback = "Ejecutando rutina visible…"; aiStreamStatus = aiFeedback
    bridge.startAiCommand(["python3", root.coreScriptPath, "run-routine", "--routine-id", String(routineId)], "")
  }
  function cycleModel(step) {
    if (!availableModels || availableModels.length === 0) return
    const ids = availableModels.map(m => m.id)
    const idx = ids.indexOf(activeModelId)
    mutateStore({ op: "update_session", sessionId: activeSessionId, model: ids[idx < 0 ? 0 : (idx + step + ids.length) % ids.length] })
  }
  function cycleEffort() {
    const order = ["low", "medium", "high"]
    mutateStore({ op: "update_session", sessionId: activeSessionId, reasoningEffort: order[(order.indexOf(activeEffort) + 1) % order.length] })
  }
  function cycleSession(step) {
    if (!sessions || sessions.length <= 1) return
    const ids = sessions.map(s => s.id)
    mutateStore({ op: "select_session", sessionId: ids[(Math.max(0, ids.indexOf(activeSessionId)) + step + ids.length) % ids.length] })
  }
  function cycleRole(step) {
    if (!roles || roles.length <= 1) return
    const ids = roles.map(r => r.id)
    mutateStore({ op: "update_session", sessionId: activeSessionId, roleId: ids[(Math.max(0, ids.indexOf(activeRole?.id ?? "")) + step + ids.length) % ids.length] })
  }
  function effortLabel(effort) { return effort === "low" ? "Rápido" : effort === "high" ? "Profundo" : "Equilibrado" }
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
      for (let i = 0; i < metrics.length; i++) lines.push("- **" + metrics[i].label + ":** " + metrics[i].value)
    }
    const citems = asList(canvasObj.items)
    if (citems.length > 0) {
      lines.push("")
      for (let i = 0; i < citems.length; i++) {
        const it = citems[i]
        lines.push((canvasObj.kind === "checklist" ? (it.done ? "- [x] " : "- [ ] ") : "- ") + it.text + (it.note ? " — " + it.note : ""))
      }
    }
    const cols = asList(canvasObj.columns), rows = asList(canvasObj.rows)
    if (cols.length >= 2 && rows.length > 0) {
      lines.push("", "| " + cols.join(" | ") + " |", "| " + Array.from({ length: cols.length }, () => "---").join(" | ") + " |")
      for (let r = 0; r < rows.length; r++) {
        const rowArr = asList(rows[r])
        lines.push("| " + Array.from({ length: rowArr.length }, (_, k) => rowArr[k]).join(" | ") + " |")
      }
    }
    return lines.join("\n")
  }

  TextEdit { id: clipboardSink; visible: false; width: 0; height: 0 }

  Shortcut { sequence: "Ctrl+K"; enabled: root.expanded; onActivated: { root.paletteQuery = ""; root.paletteOpen = !root.paletteOpen } }
  Shortcut { sequence: "Alt+1"; enabled: root.expanded; onActivated: { root.paletteOpen = false; root.page = "home" } }
  Shortcut { sequence: "Alt+2"; enabled: root.expanded; onActivated: { root.paletteOpen = false; root.page = "assistant" } }
  Shortcut { sequence: "Alt+3"; enabled: root.expanded; onActivated: { root.paletteOpen = false; root.page = "decisions" } }
  Shortcut { sequence: "Alt+4"; enabled: root.expanded; onActivated: { root.paletteOpen = false; root.page = "context" } }
  Shortcut { sequence: "Alt+5"; enabled: root.expanded; onActivated: { root.paletteOpen = false; root.page = "agenda" } }
  Shortcut { sequence: "Alt+6"; enabled: root.expanded; onActivated: { root.paletteOpen = false; root.page = "tools" } }
  Shortcut { sequence: "Alt+7"; enabled: root.expanded; onActivated: { root.paletteOpen = false; root.page = "tray" } }

  SystemClock { id: clock; precision: SystemClock.Minutes }

  Timer {
    interval: 1000
    repeat: true
    running: root.expanded && root.page === "home" && root.hasTrackProgress && Boolean(root.activePlayer?.isPlaying)
    onTriggered: root.mediaTick++
  }

  Timer {
    id: focusCountdownTimer
    interval: 1000
    repeat: true
    running: root.focusRunning
    onTriggered: {
      if (root.focusRemainingSec > 1) {
        root.focusRemainingSec--
      } else {
        root.focusRemainingSec = 0
        root.focusRunning = false
        bridge.sendNotification("Kurove · " + root.focusPhase, "Bloque completado.")
      }
    }
  }

  Pages.MareaBridge { id: bridge; app: root }

  Keys.onEscapePressed: event => {
    event.accepted = true
    if (root.paletteOpen) { root.paletteOpen = false; root.forceActiveFocus(); return }
    if (root.nookCustomizeOpen) { root.nookCustomizeOpen = false; root.forceActiveFocus(); return }
    if (root.quickNoteOpen) { root.quickNoteOpen = false; root.forceActiveFocus(); return }
    if (root.routineEditorOpen) { root.editingRoutineId = ""; root.routineEditorOpen = false; root.forceActiveFocus(); return }
    if (root.fileBrowserOpen) { root.fileBrowserOpen = false; root.forceActiveFocus(); return }
    if (root.roleEditorOpen) { root.roleEditorOpen = false; root.forceActiveFocus(); return }
    if (root.sessionRenameOpen) { root.sessionRenameOpen = false; root.forceActiveFocus(); return }
    if (root.confirmWipeOpen) { root.confirmWipeOpen = false; root.forceActiveFocus(); return }
    if (root.page === "settings") { root.page = "home"; root.forceActiveFocus(); return }
    root.dismissed()
  }

  ColumnLayout {
    id: layoutRoot
    anchors.fill: parent
    spacing: Style.space(8)
    opacity: root.expanded ? Math.max(0, Math.min(1, (root.fullness - 0.35) / 0.65)) : 0

    GridLayout {
      id: headerGrid
      Layout.fillWidth: true
      columns: 2
      columnSpacing: Style.space(6)
      rowSpacing: Style.space(5)

      Flow {
        Layout.row: 0
        Layout.column: 0
        Layout.fillWidth: true
        spacing: Style.space(4)
        Repeater {
          model: {
            const list = [
              { page: "home", icon: "󰌵", name: "Nook" },
              { page: "tray", icon: "󰆓", name: root.trayItems.length > 0 ? ("Tray (" + root.trayItems.length + ")") : "Tray" },
              { page: "assistant", icon: "󰚩", name: "Kurove AI" }
            ]
            if (root.pendingApprovalsCount > 0) {
              list.push({ page: "decisions", icon: "󰄬", name: "Decisiones (" + root.pendingApprovalsCount + ")" })
            }
            return list
          }
          Pages.MareaKit.KitButton {
            required property var modelData
            objectName: "nav_" + modelData.page
            app: root
            text: modelData.name
            glyph: modelData.icon
            quiet: true
            horizontalPadding: root.compactHeader ? Style.space(7) : Style.space(9)
            verticalPadding: Style.space(4)
            selected: root.page === modelData.page
            highlightWarn: modelData.page === "decisions" && root.pendingApprovalsCount > 0
            onClicked: { root.paletteOpen = false; root.page = modelData.page }
          }
        }
      }

      RowLayout {
        Layout.row: 0
        Layout.column: 1
        Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
        spacing: Style.space(2)
        Rectangle {
          visible: root.aiRunning
          width: Style.space(7); height: Style.space(7); radius: width / 2
          color: root.accentInk
          SequentialAnimation on opacity {
            running: root.aiRunning && Style.duration(900) > 0 && !Style.reduceMotion
            loops: Animation.Infinite
            NumberAnimation { from: 1; to: 0.25; duration: Style.duration(700); easing.type: Easing.InOutSine }
            NumberAnimation { from: 0.25; to: 1; duration: Style.duration(700); easing.type: Easing.InOutSine }
          }
        }
        Pages.MareaKit.KitButton {
          objectName: "nookCustomizeBtn"
          visible: root.page === "home"
          app: root; glyph: "󰕮"; quiet: true; selected: root.nookCustomizeOpen
          horizontalPadding: Style.space(6)
          verticalPadding: Style.space(4)
          accessibleLabel: "Personalizar widgets del Nook"
          onClicked: { root.paletteOpen = false; root.nookCustomizeOpen = !root.nookCustomizeOpen }
        }
        Pages.MareaKit.KitButton {
          objectName: "paletteToggleBtn"
          app: root; glyph: "󰍉"; quiet: true; selected: root.paletteOpen
          horizontalPadding: Style.space(6)
          verticalPadding: Style.space(4)
          accessibleLabel: "Paleta rápida (Ctrl+K)"
          onClicked: { root.paletteQuery = ""; root.paletteOpen = !root.paletteOpen }
        }
        Pages.MareaKit.KitButton {
          objectName: "workspaceBtn"
          app: root; glyph: "󰏌"; quiet: true
          horizontalPadding: Style.space(6)
          verticalPadding: Style.space(4)
          accessibleLabel: "Abrir ventana completa de Kurove"
          onClicked: { root.openDashboardSection("overview") }
        }
        Pages.MareaKit.KitButton {
          objectName: "settingsBtn"
          app: root; glyph: "󰒓"; quiet: true; selected: root.page === "settings"
          horizontalPadding: Style.space(6)
          verticalPadding: Style.space(4)
          accessibleLabel: "Ajustes"
          onClicked: { root.paletteOpen = false; root.page = "settings" }
        }
      }
    }

    // Secondary workspace strip shown only when browsing deeper sections outside Nook / Tray.
    Flow {
      visible: root.page !== "home" && root.page !== "tray"
      Layout.fillWidth: true
      spacing: Style.space(4)
      Repeater {
        model: [
          { page: "decisions", icon: "󰄬", name: root.pendingApprovalsCount > 0 ? "Decisiones (" + root.pendingApprovalsCount + ")" : "Decisiones" },
          { page: "context", icon: "󰈙", name: "Contexto" },
          { page: "agenda", icon: "󰃭", name: "Agenda" },
          { page: "tools", icon: "󰄀", name: "Más" }
        ].filter(item => !(item.page === "decisions" && root.pendingApprovalsCount > 0))
        Pages.MareaKit.KitButton {
          required property var modelData
          objectName: "subnav_" + modelData.page
          app: root
          text: modelData.name
          glyph: modelData.icon
          quiet: true
          horizontalPadding: Style.space(7)
          selected: root.page === modelData.page
          highlightWarn: modelData.page === "decisions" && root.pendingApprovalsCount > 0
          onClicked: { root.paletteOpen = false; root.page = modelData.page }
        }
      }
    }

    Rectangle {
      visible: root.page !== "home" && root.page !== "tray"
      Layout.fillWidth: true; Layout.preferredHeight: 1; color: root.rim; opacity: 0.7
    }

    Pages.CommandPalette { id: palRect; app: root }

    Item {
      Layout.fillWidth: true
      Layout.fillHeight: true
      implicitHeight: pageLoader.item ? Math.min(pageLoader.item.implicitHeight, root.pageMaxHeight) : Style.space(120)
      Loader {
        id: pageLoader
        anchors.fill: parent
        sourceComponent: ({
          home: homePageComp, tray: trayPageComp, assistant: assistantPageComp, decisions: decisionsPageComp,
          context: contextPageComp, agenda: agendaPageComp, tools: toolsPageComp, settings: settingsPageComp
        })[root.page] ?? homePageComp
        onLoaded: {
          if (!root.expanded || Style.duration(180) === 0 || Style.reduceMotion) return
          item.opacity = 0
          item.scale = 0.985
          item.y = Style.space(5)
          pageEntrance.restart()
        }
        ParallelAnimation {
          id: pageEntrance
          NumberAnimation {
            target: pageLoader.item
            property: "opacity"
            from: 0; to: 1
            duration: Style.duration(180)
            easing.type: Easing.Bezier
            easing.bezierCurve: Style.easeOut
          }
          NumberAnimation {
            target: pageLoader.item
            property: "scale"
            from: 0.985; to: 1.0
            duration: Style.duration(180)
            easing.type: Easing.Bezier
            easing.bezierCurve: Style.easeOut
          }
          NumberAnimation {
            target: pageLoader.item
            property: "y"
            from: Style.space(5); to: 0
            duration: Style.duration(180)
            easing.type: Easing.Bezier
            easing.bezierCurve: Style.easeOut
          }
        }
      }
    }
  }

  Component { id: homePageComp; Pages.HomePage { app: root } }
  Component { id: trayPageComp; Pages.TrayPage { app: root } }
  Component { id: assistantPageComp; Pages.AssistantPage { app: root } }
  Component { id: decisionsPageComp; Pages.DecisionsPage { app: root } }
  Component { id: contextPageComp; Pages.ContextPage { app: root } }
  Component { id: agendaPageComp; Pages.AgendaPage { app: root } }
  Component { id: toolsPageComp; Pages.ToolsPage { app: root } }
  Component { id: settingsPageComp; Pages.SettingsPage { app: root } }
}
