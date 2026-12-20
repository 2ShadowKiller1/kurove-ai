import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons

Item {
  id: bridge
  required property var app

  visible: false
  width: 0
  height: 0

  readonly property bool aiRunning: aiRequest.running || (app?.pendingPromptText ?? "") !== ""
  readonly property bool mutateBusy: mutateProc.running
  readonly property bool weatherRunning: weatherProc.running
  readonly property bool weatherFailed: weatherProc.failed
  readonly property bool reminderListRunning: reminderListProc.running
  readonly property bool reminderCreateRunning: reminderCreateProc.running

  property var mutationQueue: []

  function refreshSnapshot() {
    if (!snapshotProc.running) snapshotProc.running = true
  }

  function mutateStore(payload) {
    app.coreFeedback = ""
    if (mutateProc.running) {
      mutationQueue = mutationQueue.concat([payload])
      return
    }
    mutateProc.pendingPayload = JSON.stringify(payload) + "\n"
    mutateProc.running = true
  }

  function openBrowserAt(path) {
    dirProc.command = ["python3", app.coreScriptPath, "list-dir", "--path", String(path || "")]
    dirProc.running = true
    app.fileBrowserOpen = true
  }

  function pasteFromClipboard() {
    if (!pasteProc.running) pasteProc.running = true
  }

  function copyTrayItem(item) {
    if (!item) return
    const payload = item.kind === "snippet"
      ? String(item.preview || item.path || item.name || "")
      : String(item.path || item.preview || item.name || "")
    if (!payload) return
    if (!copyProc.running) {
      copyProc.pendingText = payload
      copyProc.lastTriedText = payload
      copyProc.stdinEnabled = true
      copyProc.running = true
    } else {
      app.copyPlainText(payload)
    }
  }

  function refreshSinkVolume() {
    if (!app.expanded || app.page !== "home" || sinkReadProc.running) return
    sinkReadProc.running = true
  }

  function queueSinkVolumeWrite(val) {
    const num = Number(val)
    if (!isFinite(num)) return
    const clamped = Math.max(0.0, Math.min(1.0, num))
    app.sinkVolume = clamped
    app._pendingVolValue = clamped
    app._pendingVolWrite = true
    volumeDebounceTimer.restart()
  }

  function toggleSinkMute() {
    if (!sinkMuteProc.running) sinkMuteProc.running = true
  }

  function restartSearchDebounce() {
    searchDebounceTimer.restart()
  }

  function stopSearchDebounce() {
    searchDebounceTimer.stop()
  }

  function dispatchSearch(q) {
    const clean = String(q || "").trim()
    if (!clean) {
      app.searchBusy = false
      app.searchHits = []
      app.searchError = ""
      return
    }
    if (searchProc.running) {
      app._pendingSearchQuery = clean
      return
    }
    app._searchReqToken++
    searchProc.reqToken = app._searchReqToken
    searchProc.pendingPayload = JSON.stringify({ query: clean, limit: 12 }) + "\n"
    searchProc.stdinEnabled = true
    searchProc.running = true
  }

  function startAiCommand(command, payloadJson) {
    aiRequest.pendingPayload = payloadJson || ""
    aiRequest.command = command
    aiRequest.running = true
  }

  function cancelAiRequest() {
    if (!aiRequest.running) return
    app.aiCancelledByUser = true
    app.aiTimedOut = false
    requestTimeout.stop()
    aiRequest.running = false
    app.pendingPromptText = ""
    app.aiStreamStatus = ""
    app.streamingText = ""
    app.streamingRoleName = ""
    app.roomLiveSteps = []
    app.aiFeedbackTone = "warn"
    app.aiFeedback = "Consulta cancelada. Puedes editar tu mensaje o enviarlo de nuevo."
    app.lastTurnOutcome = "cancelled"
    if (app.lastSubmittedDraft !== "") app.restoreDraft(app.lastSubmittedDraft)
  }

  function launchSystem(command) {
    if (!app.bar || systemAction.running) return
    systemAction.command = command
    app.dismissed()
    systemAction.start()
  }

  function fetchWeather() {
    if (!weatherProc.running) weatherProc.running = true
  }

  function refreshReminders(quiet) {
    reminderListProc.quietMode = Boolean(quiet)
    if (!reminderListProc.running) reminderListProc.running = true
  }

  function scheduleReminder(minutesStr, messageText) {
    if (reminderCreateProc.running) return
    app.reminderFeedback = ""
    reminderCreateProc.command = ["omarchy-reminder", String(minutesStr), String(messageText)]
    reminderCreateProc.running = true
  }

  function clearReminders() {
    if (reminderClearProc.running) return
    reminderClearProc.running = true
  }

  function refreshBatteryStatus() {
    if (!batteryProc.running) batteryProc.running = true
  }

  function sendNotification(title, body) {
    if (notifyProc.running) return
    notifyProc.command = ["omarchy-notification-send", "-g", "󰔟", String(title || "Kurove AI"), String(body || "")]
    notifyProc.running = true
  }

  Timer {
    id: systemAction
    property string command
    interval: Style.duration(150) + 50
    onTriggered: bridge.app.bar?.run(command)
  }

  Process {
    id: snapshotProc
    command: ["python3", bridge.app.coreScriptPath, "snapshot"]
    stdout: StdioCollector { id: snapshotOut; waitForEnd: true }
    stderr: StdioCollector { id: snapshotErr; waitForEnd: true }
    onExited: (code, exitStatus) => {
      if (code === 0 && exitStatus === 0) {
        try {
          bridge.app.snapshot = JSON.parse(snapshotOut.text)
        } catch (e) {
          bridge.app.coreFeedback = "No se pudo leer el estado local de Kurove AI."
        }
      } else {
        const err = snapshotErr.text.trim()
        if (err) bridge.app.coreFeedback = err.slice(0, 180)
      }
    }
  }

  Process {
    id: mutateProc
    property string pendingPayload: ""
    command: ["python3", bridge.app.coreScriptPath, "mutate", "--stdin-json"]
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
        if (res.snapshot) bridge.app.snapshot = res.snapshot
        if (res.message) bridge.app.coreFeedback = String(res.message).slice(0, 220)
        if (!res.ok && !res.message) bridge.app.coreFeedback = "No se pudo completar la operación."
      } catch (e) {
        const err = mutateErr.text.trim()
        bridge.app.coreFeedback = err ? err.slice(0, 180) : "Error al guardar los datos locales."
      }
      if (bridge.mutationQueue.length > 0) {
        const next = bridge.mutationQueue[0]
        bridge.mutationQueue = bridge.mutationQueue.slice(1)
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
          if (parsed.ok) bridge.app.dirListing = parsed
          else bridge.app.coreFeedback = String(parsed.error || "No se pudo listar la carpeta.")
        } catch (e) {
          bridge.app.coreFeedback = "No se pudo leer la carpeta."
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
        bridge.mutateStore({ op: "add_tray_snippet", text: pasteOut.text })
      } else {
        bridge.app.coreFeedback = "El portapapeles no tiene texto disponible."
      }
    }
  }

  Process {
    id: copyProc
    property string pendingText: ""
    property string lastTriedText: ""
    command: ["wl-copy"]
    stdinEnabled: true
    onStarted: {
      if (pendingText !== "") {
        write(pendingText)
        pendingText = ""
      }
      stdinEnabled = false
    }
    onExited: (code, exitStatus) => {
      if (code === 0 && exitStatus === 0) {
        bridge.app.coreFeedback = "Copiado al portapapeles."
      } else if (lastTriedText !== "") {
        bridge.app.copyPlainText(lastTriedText)
      }
      lastTriedText = ""
    }
  }

  Timer {
    id: searchDebounceTimer
    interval: 120
    repeat: false
    onTriggered: bridge.dispatchSearch(bridge.app.paletteQuery)
  }

  Process {
    id: searchProc
    property string pendingPayload: ""
    property int reqToken: 0
    command: ["python3", bridge.app.coreScriptPath, "search", "--stdin-json"]
    stdinEnabled: true
    stdout: StdioCollector { id: searchOut; waitForEnd: true }
    stderr: StdioCollector { id: searchErr; waitForEnd: true }
    onStarted: {
      if (pendingPayload !== "") {
        write(pendingPayload)
        pendingPayload = ""
      }
      stdinEnabled = false
    }
    onExited: (code, exitStatus) => {
      if (reqToken === bridge.app._searchReqToken) {
        bridge.app.searchBusy = false
        if (code === 0 && exitStatus === 0) {
          try {
            const res = JSON.parse(searchOut.text)
            if (res && res.ok) {
              bridge.app.searchHits = Array.isArray(res.hits) ? res.hits.slice(0, 12) : []
              bridge.app.searchError = ""
            } else {
              bridge.app.searchHits = []
              bridge.app.searchError = String(res?.message || res?.error || "").trim() || "No se pudo completar la búsqueda local."
            }
          } catch (e) {
            bridge.app.searchHits = []
            bridge.app.searchError = "No se pudo leer la búsqueda local."
          }
        } else {
          bridge.app.searchHits = []
          let errMsg = ""
          try {
            const res = JSON.parse(searchOut.text)
            errMsg = String(res?.message || res?.error || "").trim()
          } catch (e) {
            errMsg = ""
          }
          if (!errMsg) {
            const stderrText = String(searchErr.text || "").trim()
            if (stderrText) errMsg = stderrText.slice(0, 180)
          }
          bridge.app.searchError = errMsg || "No se pudo ejecutar la búsqueda local."
        }
      }
      if (bridge.app._pendingSearchQuery !== "") {
        const nextQ = bridge.app._pendingSearchQuery
        bridge.app._pendingSearchQuery = ""
        bridge.dispatchSearch(nextQ)
      }
    }
  }

  Process {
    id: sinkReadProc
    command: ["env", "LC_ALL=C", bridge.app.wpctlCommand, "get-volume", "@DEFAULT_AUDIO_SINK@"]
    stdout: StdioCollector { id: sinkReadOut; waitForEnd: true }
    stderr: StdioCollector { id: sinkReadErr; waitForEnd: true }
    onExited: (code, exitStatus) => {
      if (code !== 0 || exitStatus !== 0) {
        bridge.app.sinkAvailable = false
        return
      }
      const txt = String(sinkReadOut.text || "")
      const m = txt.match(/Volume:\s*([0-9]+(?:\.[0-9]+)?)/)
      if (!m) {
        bridge.app.sinkAvailable = false
        return
      }
      const parsed = Math.max(0.0, Math.min(1.0, Number(m[1])))
      bridge.app.sinkMuted = /\[MUTED\]/.test(txt)
      if (!bridge.app.sinkSliderPressed && !volumeDebounceTimer.running && !sinkWriteProc.running && !bridge.app._pendingVolWrite) {
        bridge.app.sinkVolume = parsed
      }
      bridge.app.sinkAvailable = true
    }
  }

  Timer {
    id: volumeDebounceTimer
    interval: 60
    repeat: false
    onTriggered: {
      if (sinkWriteProc.running || !bridge.app._pendingVolWrite) return
      const v = Math.max(0.0, Math.min(1.0, bridge.app._pendingVolValue))
      bridge.app._pendingVolWrite = false
      sinkWriteProc.command = ["env", "LC_ALL=C", bridge.app.wpctlCommand, "set-volume", "@DEFAULT_AUDIO_SINK@", v.toFixed(2)]
      sinkWriteProc.running = true
    }
  }

  Process {
    id: sinkWriteProc
    onExited: (code, exitStatus) => {
      if (bridge.app._pendingVolWrite) {
        const v = Math.max(0.0, Math.min(1.0, bridge.app._pendingVolValue))
        bridge.app._pendingVolWrite = false
        sinkWriteProc.command = ["env", "LC_ALL=C", bridge.app.wpctlCommand, "set-volume", "@DEFAULT_AUDIO_SINK@", v.toFixed(2)]
        sinkWriteProc.running = true
      }
    }
  }

  Process {
    id: sinkMuteProc
    command: ["env", "LC_ALL=C", bridge.app.wpctlCommand, "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"]
    onExited: (code, exitStatus) => {
      if (code === 0 && exitStatus === 0) {
        bridge.app.sinkMuted = !bridge.app.sinkMuted
        bridge.refreshSinkVolume()
      }
    }
  }

  Process {
    id: weatherProc
    property bool failed: false
    command: ["omarchy-weather-status"]
    stdout: StdioCollector { id: weatherOutput; waitForEnd: true }
    onExited: (code, exitStatus) => {
      const status = weatherOutput.text.replace(/[\u0000-\u001f\u007f]/g, " ").trim().slice(0, 120)
      failed = code !== 0 || exitStatus !== 0 || !status
      if (!failed) bridge.app.weatherReceived(status)
    }
  }

  Process {
    id: reminderListProc
    property bool quietMode: false
    command: ["omarchy-reminder", "show", "--json"]
    stdout: StdioCollector { id: reminderOutput; waitForEnd: true }
    onExited: (code, exitStatus) => {
      try {
        if (code !== 0 || exitStatus !== 0) throw new Error()
        const data = JSON.parse(reminderOutput.text)
        bridge.app.reminders = Array.isArray(data.reminders) ? data.reminders.slice(0, 20) : []
        if (!quietMode) bridge.app.reminderFeedback = ""
      } catch (error) {
        bridge.app.reminders = []
        if (!quietMode) bridge.app.reminderFeedback = "No se pudieron leer los recordatorios."
      }
      quietMode = false
    }
  }

  Process {
    id: reminderCreateProc
    onExited: (code, exitStatus) => {
      bridge.app.reminderFeedback = code === 0 && exitStatus === 0
        ? "Recordatorio programado." : "No se pudo programar el recordatorio."
      if (code === 0 && exitStatus === 0 && !reminderListProc.running) {
        reminderListProc.quietMode = false
        reminderListProc.running = true
      }
    }
  }

  Process {
    id: reminderClearProc
    command: ["omarchy-reminder", "clear"]
    onExited: (code, exitStatus) => {
      if (code === 0 && exitStatus === 0) {
        bridge.app.reminders = []
        bridge.app.reminderFeedback = "Recordatorios cancelados."
      }
    }
  }

  Process {
    id: batteryProc
    command: ["omarchy-battery-status"]
    stdout: StdioCollector { id: batteryOutput; waitForEnd: true }
    onExited: (code, exitStatus) => {
      if (code === 0 && exitStatus === 0) {
        bridge.app.batteryStatus = batteryOutput.text.replace(/[\u0000-\u001f\u007f]/g, " ").trim().slice(0, 80)
      } else {
        bridge.app.batteryStatus = ""
      }
    }
  }

  Process {
    id: notifyProc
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
      bridge.app.streamingText = ""
      bridge.app.streamingRoleName = ""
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
          bridge.app.aiStreamStatus = String(ev.message || "Consultando Codex…")
          bridge.app.aiFeedback = bridge.app.aiStreamStatus
          bridge.app.aiFeedbackTone = "muted"
        } else if (ev.type === "delta") {
          if (typeof ev.text === "string" && ev.text.length > 0) {
            bridge.app.streamingText += ev.text
          }
          if (ev.roleName) bridge.app.streamingRoleName = String(ev.roleName)
          bridge.app.scrollConversationToEnd()
        } else if (ev.type === "room_start") {
          const list = Array.isArray(ev.roles) ? ev.roles : []
          bridge.app.roomLiveSteps = list.map(r => ({
            roleId: r.id,
            roleName: r.name,
            glyph: r.glyph,
            state: "pending",
            preview: ""
          }))
        } else if (ev.type === "room_step") {
          bridge.app.streamingText = ""
          bridge.app.streamingRoleName = String(ev.roleName || "")
          bridge.app.aiStreamStatus = String(ev.message || "Sala en progreso…")
          bridge.app.aiFeedback = bridge.app.aiStreamStatus
          bridge.app.aiFeedbackTone = "muted"
          bridge.app.roomLiveSteps = (bridge.app.roomLiveSteps || []).map(item =>
            item.roleId === ev.roleId ? Object.assign({}, item, { state: "running" }) : item
          )
        } else if (ev.type === "room_contribution") {
          bridge.app.streamingText = ""
          const c = ev.contribution || {}
          bridge.app.roomLiveSteps = (bridge.app.roomLiveSteps || []).map(item =>
            item.roleId === c.roleId
              ? Object.assign({}, item, { state: "done", preview: String(c.text || "").slice(0, 140) })
              : item
          )
        } else if (ev.type === "done") {
          aiRequest.sawDoneEvent = true
          if (ev.snapshot) bridge.app.snapshot = ev.snapshot
          bridge.app.pendingPromptText = ""
          bridge.app.lastSubmittedDraft = ""
          bridge.app.streamingText = ""
          bridge.app.streamingRoleName = ""
          bridge.app.aiFeedback = ""
          bridge.app.aiStreamStatus = ""
          bridge.app.roomLiveSteps = []
          bridge.app.lastTurnOutcome = "done"
          bridge.app.scrollConversationToEnd()
        } else if (ev.type === "cancelled") {
          bridge.app.streamingText = ""
          bridge.app.streamingRoleName = ""
          aiRequest.streamError = String(ev.message || "Consulta cancelada.")
          aiRequest.streamErrorCode = "cancelled"
        } else if (ev.type === "error") {
          bridge.app.streamingText = ""
          bridge.app.streamingRoleName = ""
          aiRequest.streamError = String(ev.message || "No se pudo obtener respuesta de Codex.")
          aiRequest.streamErrorCode = String(ev.code || "error")
        }
      }
    }
    stderr: StdioCollector { id: aiError; waitForEnd: true }
    onExited: (code, exitStatus) => {
      requestTimeout.stop()
      bridge.app.aiStreamStatus = ""
      bridge.app.pendingPromptText = ""
      bridge.app.streamingText = ""
      bridge.app.streamingRoleName = ""
      if (bridge.app.aiTimedOut || aiRequest.streamErrorCode === "timeout") {
        bridge.app.roomLiveSteps = []
        bridge.app.aiFeedbackTone = "error"
        bridge.app.aiFeedback = aiRequest.streamError || "La consulta superó el tiempo límite y se canceló. Tu texto se conserva abajo."
        bridge.app.lastTurnOutcome = "timeout"
        if (bridge.app.lastSubmittedDraft !== "") bridge.app.restoreDraft(bridge.app.lastSubmittedDraft)
        return
      }
      if (bridge.app.aiCancelledByUser || aiRequest.streamErrorCode === "cancelled") {
        bridge.app.roomLiveSteps = []
        bridge.app.aiFeedbackTone = "warn"
        bridge.app.aiFeedback = "Consulta cancelada. Tu texto se conserva para editar o reenviar."
        bridge.app.lastTurnOutcome = "cancelled"
        if (bridge.app.lastSubmittedDraft !== "") bridge.app.restoreDraft(bridge.app.lastSubmittedDraft)
        return
      }
      if (sawDoneEvent && code === 0 && exitStatus === 0) {
        return
      }
      bridge.app.roomLiveSteps = []
      const errText = streamError || aiError.text.trim().slice(0, 220) || "No se pudo obtener respuesta. Comprueba Codex."
      bridge.app.aiFeedbackTone = "error"
      bridge.app.aiFeedback = errText
      bridge.app.lastTurnOutcome = "error"
      if (bridge.app.lastSubmittedDraft !== "") bridge.app.restoreDraft(bridge.app.lastSubmittedDraft)
    }
    onRunningChanged: if (running) requestTimeout.restart()
  }

  Timer {
    id: requestTimeout
    interval: bridge.app.requestTimeoutMs
    onTriggered: {
      if (!aiRequest.running) return
      bridge.app.aiTimedOut = true
      bridge.app.aiCancelledByUser = false
      aiRequest.running = false
      bridge.app.pendingPromptText = ""
      bridge.app.streamingText = ""
      bridge.app.streamingRoleName = ""
      bridge.app.roomLiveSteps = []
      bridge.app.aiFeedbackTone = "error"
      bridge.app.aiFeedback = "La consulta superó el tiempo límite y se canceló. Tu texto se conserva abajo."
      bridge.app.lastTurnOutcome = "timeout"
      if (bridge.app.lastSubmittedDraft !== "") bridge.app.restoreDraft(bridge.app.lastSubmittedDraft)
    }
  }
}
