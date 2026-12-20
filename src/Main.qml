import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import "pages" as Pages
import "pages/MareaUtils.js" as Utils

ApplicationWindow {
    id: win
    property int surfaceMode: backend.initialSurfaceMode
    width: surfaceMode === 2 ? 1280 : 540
    height: surfaceMode === 2 ? 800 : 82
    minimumWidth: surfaceMode === 2 ? 360 : 500
    minimumHeight: surfaceMode === 2 ? 480 : (surfaceMode === 1 ? 390 : 70)
    visible: true
    title: surfaceMode === 2 ? "Kurove AI" : qsTr("Kurove AI Notch")
    flags: surfaceMode === 2 ? Qt.Window
                             : Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
    color: surfaceMode === 2 ? theme.background : "transparent"

    Material.theme: theme.light ? Material.Light : Material.Dark
    Material.accent: theme.accent
    Material.background: theme.background
    Material.foreground: theme.foreground

    readonly property bool rightToLeft: Qt.application.layoutDirection === Qt.RightToLeft
    readonly property bool wideLayout: width >= 820
    readonly property bool narrowLayout: width <= 430
    readonly property int cardRadius: theme.radius > 0 ? Math.min(theme.radius, 12) : 10
    readonly property color surface: Utils.mixColor(theme.background, theme.foreground, theme.light ? 0.045 : 0.055)
    readonly property color surfaceAlt: Utils.mixColor(theme.background, theme.foreground, theme.light ? 0.025 : 0.035)
    readonly property color surfaceRaised: Utils.mixColor(theme.background, theme.foreground, theme.light ? 0.09 : 0.105)
    readonly property color cardFill: Utils.mixColor(theme.background, theme.foreground, theme.light ? 0.06 : 0.07)
    readonly property color buttonFill: Utils.mixColor(theme.background, theme.foreground, theme.light ? 0.10 : 0.12)
    readonly property color hoverFill: Utils.mixColor(theme.background, theme.foreground, theme.light ? 0.16 : 0.19)
    readonly property color softText: Utils.mixColor(theme.background, theme.foreground, theme.light ? 0.66 : 0.68)
    readonly property color line: Utils.mixColor(theme.background, theme.foreground, theme.light ? 0.18 : 0.19)
    readonly property color selectedFill: Utils.mixColor(surface, theme.accent, theme.light ? 0.14 : 0.18)
    readonly property color accentInk: Utils.readableInk(theme.accent, selectedFill, theme.foreground)
    readonly property color badgeInk: theme.accentForeground
    readonly property color warm: Utils.readableInk(theme.colors.orange || theme.colors.yellow || "#e4ad61", surface, theme.foreground)
    readonly property color green: Utils.readableInk(theme.colors.green || "#8dbd9a", surface, theme.foreground)
    readonly property color red: Utils.readableInk(theme.colors.red || "#df8178", surface, theme.foreground)
    property string searchText: ""
    readonly property bool compact: height < 820
    readonly property bool typing: overviewPage.inputFocused || topSearch.activeFocus || sectionSearch.activeFocus
                                   || calendarPage.inputFocused || lifePage.inputFocused || brainPage.inputFocused || routinesPage.inputFocused
                                   || agentsPage.inputFocused || agentName.activeFocus || agentTitle.activeFocus || agentInstructions.activeFocus || spotlightPalette.opened
    property bool confirmWipeOpen: false
    property string editingRoleId: ""
    property string editingRoleRuntime: "auto"
    property int reminderMinutesValue: 15
    property bool roomMode: false
    property var roomRoleIds: ["marea-research", "marea-writer", "marea-lead"]
    property var expandedRoomMsgs: ({})
    property string viewingNoteName: ""
    property string lifeTab: "all"

    readonly property string activeTitle: backend.currentSection === "calendar" ? qsTr("Calendario, recordatorios y pendientes")
                                              : backend.currentSection === "life" ? qsTr("Finanzas, hábitos y salud")
                                              : backend.currentSection === "tray" ? qsTr("Carpetas Tray")
                                              : backend.currentSection === "inbox" ? qsTr("Necesita tu decisión")
                                              : backend.currentSection === "agents" ? qsTr("Kurove AI · Orquesta y motores")
                                              : backend.currentSection === "brain" ? qsTr("Notas Pro y contexto")
                                              : backend.currentSection === "routines" ? qsTr("Rutinas automáticas")
                                              : backend.currentSection === "connectors" ? qsTr("Servicios unificados y respaldo")
                                              : qsTr("Resultados de búsqueda")

    function handleTrayDropUrls(urls) {
        if (!urls) return
        const arr = (urls && typeof urls !== "string" && typeof urls.length === "number") ? urls : [urls]
        for (let i = 0; i < arr.length; i++) {
            const val = String(arr[i] || "").trim()
            if (!val) continue
            if (val.indexOf("text:") === 0) backend.addTraySnippet(val.slice(5))
            else backend.addTrayFile(val)
        }
    }

    function syncDesktopRoomRoles() {
        const list = backend.roles
        if (!list || list.length === 0) return
        const valid = new Set(list.map(r => r.id))
        const kept = (roomRoleIds || []).filter(id => valid.has(id))
        if (kept.length >= 2) {
            if (kept.length !== roomRoleIds.length) roomRoleIds = kept
            return
        }
        const defaults = []
        for (let i = 0; i < list.length && defaults.length < 3; i++)
            if (list[i].id !== "marea-lead") defaults.push(list[i].id)
        if (valid.has("marea-lead")) defaults.push("marea-lead")
        roomRoleIds = defaults
    }

    function toggleDesktopRoomRole(rid) {
        const next = (roomRoleIds || []).slice()
        const idx = next.indexOf(rid)
        if (idx !== -1) {
            if (next.length <= 2) return
            next.splice(idx, 1)
        } else {
            if (next.length >= 4) next.shift()
            next.push(rid)
        }
        roomRoleIds = next
    }

    function toggleDesktopRoomExpanded(msgId) {
        const next = Object.assign({}, expandedRoomMsgs)
        next[msgId] = !next[msgId]
        expandedRoomMsgs = next
    }

    function desktopCanvasMarkdown(canvasObj) {
        if (!canvasObj) return ""
        const out = ["# " + String(canvasObj.title || qsTr("Lienzo"))]
        if (canvasObj.subtitle) out.push("", String(canvasObj.subtitle))
        const items = canvasObj.items
        if (items && typeof items !== "string" && typeof items.length === "number") {
            out.push("")
            for (let i = 0; i < items.length; i++) {
                const it = items[i]
                out.push((canvasObj.kind === "checklist" ? (it.done ? "- [x] " : "- [ ] ") : "- ") + String(it.text || ""))
            }
        }
        return out.join("\n")
    }

    function setSurfaceMode(mode) {
        surfaceMode = mode
        if (mode === 2) {
            minimumWidth = 360; minimumHeight = 480; width = 1280; height = 800
            windowController.unpin()
        } else {
            minimumWidth = 500; minimumHeight = mode === 1 ? 390 : 70
            width = mode === 1 ? 700 : 540; height = mode === 1 ? 430 : 82
            windowController.setPanelSize(width, height)
            windowController.pin()
            notchPositionTimer.restart()
        }
    }

    Timer { id: notchPositionTimer; interval: 180; repeat: false; onTriggered: windowController.positionAtTopCenter() }
    Timer { id: searchDebounceTimer; interval: 120; repeat: false; onTriggered: backend.runSearch(win.searchText) }

    function updateSearchQuery(textValue, immediate) {
        win.searchText = textValue
        const trimmed = textValue.trim()
        if (trimmed.length === 0) { searchDebounceTimer.stop(); backend.clearSearch(); return }
        if (immediate) { searchDebounceTimer.stop(); backend.runSearch(trimmed) }
        else { backend.clearSearch(); searchDebounceTimer.restart() }
    }

    function searchKindLabel(kind) {
        if (kind === "session") return qsTr("Sesión")
        if (kind === "message") return qsTr("Mensaje")
        if (kind === "note") return qsTr("Nota")
        if (kind === "source") return qsTr("Fuente")
        if (kind === "routine") return qsTr("Rutina")
        if (kind === "audit") return qsTr("Auditoría")
        if (kind === "role") return qsTr("Rol")
        if (kind === "approval") return qsTr("Decisión")
        return String(kind || "")
    }

    function searchKindIcon(kind) {
        if (kind === "session") return "≈"
        if (kind === "message" || kind === "role") return "✦"
        if (kind === "note") return "✎"
        if (kind === "source") return "◈"
        if (kind === "routine") return "↻"
        if (kind === "audit" || kind === "approval") return "↗"
        return "·"
    }

    function openSearchHit(hit) {
        if (!hit) return
        const kind = String(hit.kind || "")
        if (kind === "message" || kind === "session") {
            const sid = String(hit.sessionId || hit.id || "")
            if (sid) backend.selectSession(sid)
            win.navigate("overview")
        } else if (kind === "note") {
            win.viewingNoteName = String(hit.id || hit.title || "")
            win.navigate("brain")
        } else if (kind === "source") win.navigate("brain")
        else if (kind === "routine") win.navigate("routines")
        else if (kind === "audit" || kind === "approval") win.navigate("inbox")
        else if (kind === "role") { if (hit.id) backend.setSessionRole(String(hit.id)); win.navigate("overview") }
        else if (hit.section) win.navigate(String(hit.section))
    }

    function navigate(section) {
        overviewPage.clearInputFocus()
        sectionSearch.focus = false
        backend.selectSection(section)
        if (section === "routines") backend.refreshReminders()
    }

    function searchMatches() {
        const q = searchText.trim().toLowerCase()
        const out = []
        const add = function (kind, id, sessionId, icon, title, detail, section, actionLabel, tone) {
            if (!q || title.toLowerCase().includes(q) || detail.toLowerCase().includes(q)) {
                out.push({
                    kind: kind, kindLabel: win.searchKindLabel(kind), id: String(id || ""), sessionId: String(sessionId || ""),
                    icon: icon, title: title, detail: detail, section: section, actionLabel: actionLabel, tone: tone
                })
            }
        }
        for (let i = 0; i < backend.sessions.length; i++) {
            const s = backend.sessions[i]
            add("session", s.id, s.id, "≈", String(s.name || ""), qsTr("Sesión · %1 mensajes").arg((s.messages || []).length), "overview", qsTr("Abrir"), "normal")
        }
        for (let i = 0; i < backend.roles.length; i++) {
            const r = backend.roles[i]
            add("role", r.id, "", String(r.glyph || "✦"), String(r.name || "") + " · " + String(r.title || ""), String(r.instructions || ""), "agents", qsTr("Usar"), "normal")
        }
        for (let i = 0; i < backend.sources.length; i++) {
            const src = backend.sources[i]
            add("source", src.id, "", "◈", String(src.name || ""), String(src.path || ""), "brain", qsTr("Ver"), "normal")
        }
        for (let i = 0; i < backend.approvals.length; i++) {
            const apr = backend.approvals[i]
            add("approval", apr.id, "", "↗", String(apr.title || ""), String(apr.preview || ""), "inbox", qsTr("Revisar"), apr.status === "pending" ? "warm" : "normal")
        }
        for (let i = 0; i < backend.notes.length; i++) {
            const n = backend.notes[i]
            add("note", n.name, "", "✎", String(n.name || ""), String(n.preview || ""), "brain", qsTr("Ver"), "normal")
        }
        for (let i = 0; i < backend.routines.length; i++) {
            const r = backend.routines[i]
            add("routine", r.id, "", "↻", String(r.name || ""), String(r.prompt || ""), "routines", qsTr("Abrir"), "normal")
        }
        return out
    }

    function searchDisplayHits() {
        const q = win.searchText.trim()
        if (q.length === 0) return win.searchMatches()
        const out = []
        const seen = ({})
        const fts = backend.searchResults || []
        for (let i = 0; i < fts.length; i++) {
            const h = fts[i]
            const kind = String(h.kind || "")
            const hid = String(h.id || h.title || i)
            const k = kind + ":" + hid
            if (seen[k]) continue
            seen[k] = true
            const meta = []
            if (h.sourceName) meta.push(String(h.sourceName))
            if (h.updatedAt) meta.push(String(h.updatedAt).slice(0, 16))
            out.push({
                kind: kind, kindLabel: win.searchKindLabel(kind), id: hid, sessionId: String(h.sessionId || ""),
                icon: win.searchKindIcon(kind), title: String(h.title || ""), detail: String(h.snippet || meta.join(" · ") || ""),
                actionLabel: kind === "role" ? qsTr("Usar") : (kind === "note" || kind === "source") ? qsTr("Ver")
                           : (kind === "audit" || kind === "approval") ? qsTr("Revisar") : qsTr("Abrir"),
                section: (kind === "note" || kind === "source") ? "brain" : kind === "routine" ? "routines"
                       : (kind === "audit" || kind === "approval") ? "inbox" : "overview",
                tone: "normal"
            })
        }
        const local = win.searchMatches()
        for (let j = 0; j < local.length; j++) {
            const m = local[j]
            const k2 = String(m.kind || "") + ":" + String(m.id || m.title || j)
            if (seen[k2]) continue
            seen[k2] = true
            out.push(m)
        }
        return out
    }

    function effortLabel(effort) { return effort === "low" ? qsTr("Rápido") : effort === "high" ? qsTr("Profundo") : qsTr("Equilibrado") }
    function approvalStatusLabel(status) {
        return status === "approved" ? qsTr("Aprobada") : status === "rejected" ? qsTr("Rechazada")
             : status === "failed" ? qsTr("Error") : qsTr("Pendiente")
    }

    function openRoleEditor(roleObj) {
        editingRoleId = roleObj ? String(roleObj.id || "") : ""
        editingRoleRuntime = roleObj ? String(roleObj.runtime || "auto") : "auto"
        agentName.text = roleObj ? String(roleObj.name || "") : ""
        agentTitle.text = roleObj ? String(roleObj.title || "") : ""
        agentInstructions.text = roleObj ? String(roleObj.instructions || "") : ""
        newAgentDialog.open()
    }

    Connections {
        target: backend
        function onDraftRestoreChanged() {
            if (backend.draftRestore && overviewPage.composerText.trim() === "")
                overviewPage.composerText = backend.draftRestore
        }
        function onStateChanged() { win.syncDesktopRoomRoles() }
    }

    Shortcut { sequence: "Ctrl+Space"; onActivated: win.setSurfaceMode(win.surfaceMode === 0 ? 1 : 0) }
    Shortcut { sequence: "Ctrl+Shift+Space"; onActivated: win.setSurfaceMode(win.surfaceMode === 2 ? 0 : 2) }
    Shortcut { sequence: "Escape"; enabled: win.surfaceMode === 1; onActivated: win.setSurfaceMode(0) }
    Shortcut { sequence: "?"; enabled: !win.typing; onActivated: shortcuts.opened ? shortcuts.close() : shortcuts.open() }
    Shortcut { sequence: "Q"; enabled: !win.typing; onActivated: Qt.quit() }
    Shortcut { sequence: "Ctrl+1"; enabled: !win.typing; onActivated: win.navigate("overview") }
    Shortcut { sequence: "Ctrl+2"; enabled: !win.typing; onActivated: win.navigate("inbox") }
    Shortcut { sequence: "Ctrl+3"; enabled: !win.typing; onActivated: win.navigate("agents") }
    Shortcut { sequence: "Ctrl+4"; enabled: !win.typing; onActivated: win.navigate("brain") }
    Shortcut { sequence: "Ctrl+5"; enabled: !win.typing; onActivated: win.navigate("routines") }
    Shortcut { sequence: "Ctrl+6"; enabled: !win.typing; onActivated: win.navigate("connectors") }
    Shortcut { sequence: "Ctrl+N"; enabled: !win.typing && backend.currentSection === "agents"; onActivated: win.openRoleEditor(null) }
    Shortcut { sequence: "Ctrl+K"; enabled: win.surfaceMode === 2; onActivated: spotlightPalette.opened ? spotlightPalette.close() : spotlightPalette.open() }
    Pages.SpotlightPalette { id: spotlightPalette; win: win }

    Rectangle {
        visible: win.surfaceMode === 2
        anchors.fill: parent
        color: win.wideLayout ? Utils.mixColor(theme.background, theme.foreground, theme.light ? 0.065 : 0.025) : theme.background
        LayoutMirroring.enabled: win.rightToLeft
        LayoutMirroring.childrenInherit: true

        GridLayout {
            anchors.fill: parent
            anchors.margins: win.wideLayout ? 14 : 0
            columns: win.wideLayout ? 2 : 1
            columnSpacing: 16
            rowSpacing: 0

            // LEFT FLOATING SIDEBAR (Growth layout) / TOP HEADER ON NARROW
            Pages.NavSidebar {
                id: navSidebar
                win: win
                Layout.fillWidth: !win.wideLayout
                Layout.preferredWidth: win.wideLayout ? 212 : -1
                Layout.fillHeight: win.wideLayout
                Layout.preferredHeight: win.wideLayout ? -1 : implicitHeight
            }

            // RIGHT WORKSPACE STAGE (Top Greeting/Controls + Active View)
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.margins: win.wideLayout ? 4 : 10
                spacing: 12

                // Growth Workspace Top Header: Title | + Nueva | Search | Bell (nav-inbox) | Profile
                GridLayout {
                    Layout.fillWidth: true
                    columns: win.narrowLayout ? 1 : 2
                    columnSpacing: 12
                    rowSpacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Label {
                                textFormat: Text.PlainText
                                objectName: "sectionHeading"
                                Layout.fillWidth: true
                                text: backend.currentSection === "overview" ? qsTr("Hola, Espacio Kurove") : win.activeTitle
                                color: theme.foreground
                                font.pixelSize: win.narrowLayout ? 20 : 24
                                font.weight: Font.Bold
                                elide: Text.ElideRight
                            }
                            Label {
                                textFormat: Text.PlainText
                                Layout.fillWidth: true
                                color: win.softText
                                font.pixelSize: 11
                                elide: Text.ElideRight
                                text: backend.currentSection === "overview" ? (qsTr("Centro unificado · ") + backend.activeEcosystem.toUpperCase() + " · " + backend.activeRuntime.toUpperCase())
                                    : backend.currentSection === "calendar" ? qsTr("Eventos sincronizados, recordatorios del sistema y pendientes arrastrables en un solo lugar.")
                                    : backend.currentSection === "life" ? qsTr("Control financiero, tareas por pilar, dot-trackers de hábitos, Pomodoro y salud diaria.")
                                    : backend.currentSection === "tray" ? qsTr("Archivos organizados por tipo en carpetas animadas listos para usar o sacar al escritorio.")
                                    : backend.currentSection === "inbox" ? qsTr("Toda acción propuesta por Kurove AI se revisa y aprueba aquí antes de ejecutarse.")
                                    : backend.currentSection === "agents" ? qsTr("Orquestador Kurove AI con subagentes paralelos y motores Codex, Claude, OpenCode y Gemini.")
                                    : backend.currentSection === "brain" ? qsTr("Fuentes, Notas Pro con trazo libre, conversaciones guardadas y red neuronal local.")
                                    : backend.currentSection === "routines" ? qsTr("Flujos automáticos opt-in ejecutados en segundo plano.")
                                    : backend.currentSection === "connectors" ? qsTr("Apple, Google, Omarchy, motores AI y respaldos incrementales unificados.")
                                    : qsTr("Coincidencias reales en sesiones, roles, fuentes y decisiones.")
                            }
                        }
                        Pages.MareaButton {
                            objectName: "createAgentButton"
                            primary: true
                            visible: backend.currentSection === "agents"
                            text: "+ " + qsTr("Nuevo rol")
                            onClicked: win.openRoleEditor(null)
                        }
                    }

                    RowLayout {
                        Layout.alignment: win.narrowLayout ? Qt.AlignLeft : (Qt.AlignRight | Qt.AlignVCenter)
                        spacing: 8

                        // + Nueva unified quick-create pill
                        Rectangle {
                            id: quickNewBtn
                            visible: !win.narrowLayout
                            height: 36
                            width: newSessLbl.implicitWidth + 24
                            radius: 18
                            color: theme.foreground
                            Label {
                                id: newSessLbl
                                anchors.centerIn: parent
                                textFormat: Text.PlainText
                                text: "+ " + qsTr("Nueva")
                                color: theme.background
                                font.pixelSize: 11
                                font.bold: true
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: quickNewMenu.opened ? quickNewMenu.close() : quickNewMenu.open()
                            }
                            Menu {
                                id: quickNewMenu
                                y: quickNewBtn.height + 6
                                MenuItem {
                                    text: qsTr("Sesión Kurove AI")
                                    onTriggered: {
                                        backend.createSession(qsTr("Sesión %1").arg(backend.sessions.length + 1))
                                        win.navigate("agents")
                                    }
                                }
                                MenuItem {
                                    text: qsTr("Evento en Calendario")
                                    onTriggered: win.navigate("calendar")
                                }
                                MenuItem {
                                    text: qsTr("Pendiente o Hábito")
                                    onTriggered: { win.lifeTab = "tasks"; win.navigate("life") }
                                }
                                MenuItem {
                                    text: qsTr("Movimiento financiero")
                                    onTriggered: { win.lifeTab = "finance"; win.navigate("life") }
                                }
                                MenuItem {
                                    text: qsTr("Nota Pro")
                                    onTriggered: win.navigate("brain")
                                }
                            }
                        }

                        // Global Search pill
                        Pages.MareaField {
                            id: topSearch
                            objectName: "topSearch"
                            Layout.fillWidth: win.narrowLayout
                            Layout.preferredWidth: win.narrowLayout ? -1 : 170
                            implicitHeight: 36
                            placeholderText: qsTr("Buscar…")
                            text: win.searchText
                            font.pixelSize: 11
                            onAccepted: {
                                win.updateSearchQuery(text, true)
                                if (win.searchText.trim().length > 0)
                                    win.navigate("search")
                            }
                            onTextEdited: win.updateSearchQuery(text, false)
                        }

                        // Bell Notification button (objectName: "nav-inbox")
                        Rectangle {
                            objectName: "nav-inbox"
                            readonly property bool active: backend.currentSection === "inbox"
                            width: 36
                            height: 36
                            radius: 18
                            color: active ? theme.foreground : (theme.light ? "#ffffff" : win.surface)
                            border.color: activeFocus ? theme.accent : win.line
                            border.width: activeFocus ? 2 : 1
                            activeFocusOnTab: true
                            Accessible.role: Accessible.Button
                            Accessible.name: qsTr("Necesita tu decisión")
                            Keys.onReturnPressed: event => { win.navigate("inbox"); event.accepted = true }
                            Keys.onSpacePressed: event => { win.navigate("inbox"); event.accepted = true }
                            Canvas {
                                anchors.centerIn: parent
                                width: 16; height: 16
                                property color strokeCol: parent.active ? theme.background : theme.foreground
                                onStrokeColChanged: requestPaint()
                                onPaint: {
                                    const ctx = getContext("2d")
                                    ctx.clearRect(0, 0, width, height)
                                    ctx.strokeStyle = strokeCol
                                    ctx.lineWidth = 1.6
                                    ctx.lineCap = "round"
                                    ctx.lineJoin = "round"
                                    ctx.beginPath()
                                    ctx.moveTo(4.2, 11.2)
                                    ctx.lineTo(11.8, 11.2)
                                    ctx.lineTo(11.0, 9.6)
                                    ctx.lineTo(11.0, 6.6)
                                    ctx.arc(8.0, 6.6, 3.0, 0, Math.PI, true)
                                    ctx.lineTo(5.0, 9.6)
                                    ctx.closePath()
                                    ctx.stroke()
                                    ctx.beginPath()
                                    ctx.arc(8.0, 12.6, 1.0, 0, Math.PI * 2, false)
                                    ctx.stroke()
                                }
                            }
                            Rectangle {
                                visible: backend.pendingCount > 0
                                anchors.top: parent.top; anchors.right: parent.right
                                width: 16; height: 16; radius: 8; color: theme.accent
                                Label { anchors.centerIn: parent; textFormat: Text.PlainText; text: String(backend.pendingCount); color: theme.accentForeground; font.pixelSize: 9; font.bold: true }
                            }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: win.navigate("inbox") }
                        }

                        // Compact Avatar / Active Role Chip
                        Rectangle {
                            visible: !win.narrowLayout
                            width: 36; height: 36; radius: 18
                            color: theme.light ? "#ffffff" : win.surface
                            border.color: win.line
                            Label {
                                anchors.centerIn: parent
                                textFormat: Text.PlainText
                                text: String(backend.activeRole.glyph || "✦")
                                color: theme.accent
                                font.pixelSize: 15
                            }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: win.navigate("agents") }
                        }
                    }
                }

                Label {
                    textFormat: Text.PlainText
                    visible: backend.errorText !== "" || backend.notice !== ""
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    color: backend.errorText !== "" ? win.red : win.accentInk
                    font.pixelSize: 11
                    text: backend.errorText || backend.notice
                }

                Pages.MareaField {
                    id: sectionSearch
                    objectName: "sectionSearch"
                    Layout.fillWidth: true
                    placeholderText: qsTr("Buscar en esta vista…")
                    text: win.searchText
                    visible: backend.currentSection === "search"
                    onTextEdited: win.updateSearchQuery(text, false)
                    onAccepted: { win.updateSearchQuery(text, true); win.navigate("search") }
                }

                // Active Section Stage
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    Pages.OverviewPage { id: overviewPage; win: win; visible: backend.currentSection === "overview"; anchors.fill: parent }
                    Pages.CalendarPage { id: calendarPage; win: win; visible: backend.currentSection === "calendar"; anchors.fill: parent }
                    Pages.LifePage { id: lifePage; win: win; visible: backend.currentSection === "life"; anchors.fill: parent }
                    Pages.TrayDashboardPage { win: win; visible: backend.currentSection === "tray"; anchors.fill: parent }
                    Pages.InboxPage { win: win; visible: backend.currentSection === "inbox"; anchors.fill: parent }
                    Pages.AgentsPage { id: agentsPage; win: win; visible: backend.currentSection === "agents"; anchors.fill: parent }
                    Pages.BrainPage { id: brainPage; win: win; visible: backend.currentSection === "brain"; anchors.fill: parent }
                    Pages.RoutinesPage { id: routinesPage; win: win; visible: backend.currentSection === "routines"; anchors.fill: parent }
                    Pages.ConnectorsPage { id: connectorsPage; win: win; visible: backend.currentSection === "connectors"; anchors.fill: parent }
                    Pages.SearchPage { win: win; visible: backend.currentSection === "search"; anchors.fill: parent }
                }
            }
        }
    }

    Pages.CompactNotch { win: win; anchors.fill: parent; visible: win.surfaceMode !== 2 }

    Popup {
        id: shortcuts; objectName: "help"; anchors.centerIn: Overlay.overlay; width: Math.min(360, win.width - 28)
        modal: true; focus: true; padding: win.narrowLayout ? 14 : 22
        background: Rectangle { color: win.surface; border.color: win.line; radius: theme.radius }
        ColumnLayout {
            width: parent.width; spacing: 11
            Label { textFormat: Text.PlainText; text: qsTr("Atajos"); color: theme.foreground; font.pixelSize: 17; font.weight: Font.DemiBold }
            Repeater {
                model: [
                    { keys: "Ctrl + 1–5", action: qsTr("Cambiar de sección") },
                    { keys: "Ctrl + N", action: qsTr("Crear un rol nuevo") },
                    { keys: "?", action: qsTr("Mostrar estos atajos") },
                    { keys: "Q", action: qsTr("Salir") }
                ]
                delegate: RowLayout {
                    required property var modelData; Layout.fillWidth: true; spacing: 16
                    Label { textFormat: Text.PlainText; Layout.preferredWidth: 75; text: modelData.keys; color: win.accentInk; font.pixelSize: 11; font.bold: true }
                    Label { textFormat: Text.PlainText; Layout.fillWidth: true; wrapMode: Text.Wrap; text: modelData.action; color: theme.foreground; font.pixelSize: 11 }
                }
            }
        }
    }

    Dialog {
        id: newAgentDialog; objectName: "newAgentDialog"; anchors.centerIn: Overlay.overlay; modal: true
        title: win.editingRoleId !== "" ? qsTr("Editar rol") : qsTr("Nuevo rol")
        standardButtons: Dialog.Ok | Dialog.Cancel; Material.roundedScale: theme.radius
        background: Rectangle { color: win.surface; border.color: win.line; radius: theme.radius }
        onOpened: agentName.forceActiveFocus()
        onAccepted: {
            const name = agentName.text.trim()
            const instr = agentInstructions.text.trim() || qsTr("Responde en español con claridad y precisión.")
            if (name.length > 0) { backend.saveRole(win.editingRoleId, name, agentTitle.text.trim(), instr, win.editingRoleRuntime); win.navigate("agents") }
        }
        ColumnLayout {
            spacing: 8; width: Math.min(360, win.width - 64)
            Pages.MareaField { id: agentName; objectName: "agentName"; Layout.fillWidth: true; placeholderText: qsTr("Nombre del rol (ej. Editor)"); onAccepted: newAgentDialog.accept() }
            Pages.MareaField { id: agentTitle; Layout.fillWidth: true; placeholderText: qsTr("Especialidad") }
            Pages.MareaField { id: agentInstructions; Layout.fillWidth: true; placeholderText: qsTr("Instrucciones del rol…") }
            Flow {
                Layout.fillWidth: true
                spacing: 6
                Repeater {
                    model: ["auto", "codex", "claude", "opencode", "gemini"]
                    delegate: Pages.MareaButton {
                        required property string modelData
                        text: modelData.toUpperCase()
                        highlighted: win.editingRoleRuntime === modelData
                        onClicked: win.editingRoleRuntime = modelData
                    }
                }
            }
        }
    }
}
