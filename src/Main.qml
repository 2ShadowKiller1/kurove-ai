import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import "MareaFormat.js" as MareaFormat

ApplicationWindow {
    id: win
    property int surfaceMode: backend.initialSurfaceMode
    width: surfaceMode === 2 ? 1280 : 540
    height: surfaceMode === 2 ? 800 : 82
    minimumWidth: surfaceMode === 2 ? 1040 : 500
    minimumHeight: surfaceMode === 2 ? 680 : 70
    visible: true
    title: surfaceMode === 2 ? "Marea" : "Marea Notch"
    flags: surfaceMode === 2 ? Qt.Window
                             : Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
    color: surfaceMode === 2 ? theme.background : "transparent"

    Component.onCompleted: {
        if (surfaceMode === 2) {
            minimumWidth = 1040
            minimumHeight = 680
            width = 1280
            height = 800
        } else {
            minimumWidth = 500
            minimumHeight = 70
            width = 540
            height = 82
        }
    }

    Material.theme: theme.light ? Material.Light : Material.Dark
    Material.accent: theme.accent
    Material.background: theme.background
    Material.foreground: theme.foreground

    readonly property bool rightToLeft: Qt.application.layoutDirection === Qt.RightToLeft
    readonly property color surface: theme.colors.dark_background || "#1e1e1e"
    readonly property color surfaceRaised: theme.colors.lighter_background || "#303030"
    readonly property color softText: theme.light
                                               ? (theme.colors.dark_foreground || "#666666")
                                               : (theme.colors.dark_foreground || theme.colors.muted || "#999999")
    readonly property color line: theme.colors.selection || "#454545"
    readonly property color warm: theme.colors.yellow || "#e4ad61"
    readonly property color green: theme.colors.green || "#8dbd9a"
    readonly property color red: theme.colors.red || "#df8178"
    property string searchText: ""
    readonly property bool compact: height < 820
    readonly property bool typing: composer.activeFocus || topSearch.activeFocus || sectionSearch.activeFocus || sourcePathInput.activeFocus || routineNameInput.activeFocus || routinePromptInput.activeFocus
    property bool traySelected: false
    property bool confirmWipeOpen: false
    property string editingRoleId: ""
    property string editingSessionId: ""
    property int reminderMinutesValue: 15
    property bool roomMode: false
    property var roomRoleIds: ["marea-research", "marea-writer", "marea-lead"]
    property var expandedRoomMsgs: ({})
    property string viewingNoteName: ""
    property string routineScheduleKind: "manual"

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
        const out = ["# " + String(canvasObj.title || "Lienzo")]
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
            minimumWidth = 1040
            minimumHeight = 680
            width = 1280
            height = 800
            windowController.unpin()
        } else {
            minimumWidth = 500
            minimumHeight = mode === 1 ? 390 : 70
            width = mode === 1 ? 700 : 540
            height = mode === 1 ? 430 : 82
            windowController.setPanelSize(width, height)
            windowController.pin()
            notchPositionTimer.restart()
        }
    }

    Timer {
        id: notchPositionTimer
        interval: 180
        repeat: false
        onTriggered: windowController.positionAtTopCenter()
    }

    readonly property string activeTitle: backend.currentSection === "inbox" ? qsTr("Necesita tu decisión")
                                              : backend.currentSection === "agents" ? qsTr("Agentes y modelos")
                                              : backend.currentSection === "brain" ? qsTr("Contexto local")
                                              : backend.currentSection === "routines" ? qsTr("Agenda y rutinas")
                                              : qsTr("Resultados de búsqueda")

    function navigate(section) {
        composer.focus = false
        topSearch.focus = false
        sectionSearch.focus = false
        backend.selectSection(section)
        if (section === "routines")
            backend.refreshReminders()
    }

    function searchMatches() {
        const q = searchText.trim().toLowerCase()
        const out = []
        const add = function (icon, title, detail, section, action, actionLabel, tone) {
            if (!q || title.toLowerCase().includes(q) || detail.toLowerCase().includes(q))
                out.push({ icon: icon, title: title, detail: detail, section: section, action: action, actionLabel: actionLabel, tone: tone })
        }
        for (let i = 0; i < backend.sessions.length; i++) {
            const s = backend.sessions[i]
            add("≈", String(s.name || ""), qsTr("Sesión · %1 mensajes").arg((s.messages || []).length), "overview", "session:" + s.id, qsTr("Abrir"), "normal")
        }
        for (let i = 0; i < backend.roles.length; i++) {
            const r = backend.roles[i]
            add(String(r.glyph || "✦"), String(r.name || "") + " · " + String(r.title || ""), String(r.instructions || ""), "agents", "role:" + r.id, qsTr("Usar"), "normal")
        }
        for (let i = 0; i < backend.sources.length; i++) {
            const src = backend.sources[i]
            add("◈", String(src.name || ""), String(src.path || ""), "brain", "source:" + src.id, qsTr("Ver"), "normal")
        }
        for (let i = 0; i < backend.approvals.length; i++) {
            const apr = backend.approvals[i]
            add("↗", String(apr.title || ""), String(apr.preview || ""), "inbox", "inbox", qsTr("Revisar"), apr.status === "pending" ? "warm" : "normal")
        }
        for (let i = 0; i < backend.notes.length; i++) {
            const n = backend.notes[i]
            add("✎", String(n.name || ""), String(n.preview || ""), "brain", "note:" + n.name, qsTr("Ver"), "normal")
        }
        for (let i = 0; i < backend.routines.length; i++) {
            const r = backend.routines[i]
            add("↻", String(r.name || ""), String(r.prompt || ""), "routines", "routines", qsTr("Abrir"), "normal")
        }
        return out
    }

    function roleNameForId(rid) {
        for (let i = 0; i < backend.roles.length; i++)
            if (backend.roles[i].id === rid) return backend.roles[i].name
        return "Marea"
    }

    function effortLabel(effort) {
        return effort === "low" ? qsTr("Rápido") : effort === "high" ? qsTr("Profundo") : qsTr("Equilibrado")
    }

    function approvalStatusLabel(status) {
        if (status === "approved") return qsTr("Aprobada")
        if (status === "rejected") return qsTr("Rechazada")
        if (status === "failed") return qsTr("Error")
        return qsTr("Pendiente")
    }

    function openRoleEditor(roleObj) {
        if (roleObj) {
            editingRoleId = String(roleObj.id || "")
            agentName.text = String(roleObj.name || "")
            agentTitle.text = String(roleObj.title || "")
            agentInstructions.text = String(roleObj.instructions || "")
        } else {
            editingRoleId = ""
            agentName.text = ""
            agentTitle.text = ""
            agentInstructions.text = ""
        }
        newAgentDialog.open()
    }

    Connections {
        target: backend
        function onDraftRestoreChanged() {
            if (backend.draftRestore && composer.text.trim() === "")
                composer.text = backend.draftRestore
        }
        function onStateChanged() {
            win.syncDesktopRoomRoles()
        }
    }

    Shortcut { sequence: "Ctrl+Space"; onActivated: win.setSurfaceMode(win.surfaceMode === 0 ? 1 : 0) }
    Shortcut { sequence: "Ctrl+Shift+Space"; onActivated: win.setSurfaceMode(win.surfaceMode === 2 ? 0 : 2) }
    Shortcut { sequence: "Escape"; enabled: win.surfaceMode === 1; onActivated: win.setSurfaceMode(0) }
    Shortcut {
        sequence: "?"
        enabled: !win.typing
        onActivated: shortcuts.opened ? shortcuts.close() : shortcuts.open()
    }
    Shortcut { sequence: "Q"; enabled: !win.typing; onActivated: Qt.quit() }
    Shortcut { sequence: "Ctrl+1"; enabled: !win.typing; onActivated: win.navigate("overview") }
    Shortcut { sequence: "Ctrl+2"; enabled: !win.typing; onActivated: win.navigate("inbox") }
    Shortcut { sequence: "Ctrl+3"; enabled: !win.typing; onActivated: win.navigate("agents") }
    Shortcut { sequence: "Ctrl+4"; enabled: !win.typing; onActivated: win.navigate("brain") }
    Shortcut { sequence: "Ctrl+5"; enabled: !win.typing; onActivated: win.navigate("routines") }
    Shortcut { sequence: "Ctrl+N"; enabled: !win.typing && backend.currentSection === "agents"; onActivated: win.openRoleEditor(null) }

    // ======================== FULL DESKTOP WORKSPACE (SURFACE MODE 2) ========================
    Item {
        visible: win.surfaceMode === 2
        anchors.fill: parent
        LayoutMirroring.enabled: win.rightToLeft
        LayoutMirroring.childrenInherit: true

        RowLayout {
            anchors.fill: parent
            spacing: 0

            // Sidebar Navigation Rail.
            Rectangle {
                Layout.preferredWidth: 242
                Layout.fillHeight: true
                color: win.surface

                ColumnLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 18
                    anchors.rightMargin: 18
                    anchors.topMargin: 22
                    anchors.bottomMargin: 16
                    spacing: 0

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 11

                        Item {
                            Layout.preferredWidth: 34
                            Layout.preferredHeight: 34
                            Rectangle {
                                anchors.fill: parent
                                radius: 11
                                color: theme.accent
                                opacity: 0.18
                            }
                            Text {
                                anchors.centerIn: parent
                                textFormat: Text.PlainText
                                text: "≈"
                                color: theme.accent
                                font.pixelSize: 26
                                font.bold: true
                            }
                        }
                        ColumnLayout {
                            spacing: 1
                            Label {
                                textFormat: Text.PlainText
                                text: "marea"
                                font.pixelSize: 19
                                font.weight: Font.DemiBold
                                color: theme.foreground
                            }
                            Label {
                                textFormat: Text.PlainText
                                text: qsTr("ESPACIO PERSONAL")
                                font.pixelSize: 9
                                font.letterSpacing: 1.4
                                color: win.softText
                            }
                        }
                        Item { Layout.fillWidth: true }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.topMargin: 22
                        Layout.bottomMargin: 16
                        Layout.preferredHeight: 1
                        color: win.line
                        opacity: 0.55
                    }

                    Label {
                        textFormat: Text.PlainText
                        Layout.bottomMargin: 9
                        text: qsTr("TU ESPACIO")
                        color: win.softText
                        font.pixelSize: 10
                        font.letterSpacing: 1.2
                    }

                    Repeater {
                        model: [
                            { key: "overview", label: qsTr("Inicio"), glyph: "⌂", count: "" },
                            { key: "inbox", label: qsTr("Necesita tu decisión"), glyph: "◉", count: backend.pendingCount > 0 ? String(backend.pendingCount) : "" },
                            { key: "agents", label: qsTr("Agentes y modelos"), glyph: "✦", count: String(backend.roles.length) },
                            { key: "brain", label: qsTr("Contexto local"), glyph: "◈", count: backend.sources.length > 0 ? String(backend.sources.length) : "" },
                            { key: "routines", label: qsTr("Agenda y rutinas"), glyph: "↻", count: "" }
                        ]
                        delegate: Rectangle {
                            required property var modelData
                            objectName: "nav-" + modelData.key
                            Layout.fillWidth: true
                            Layout.preferredHeight: 42
                            Layout.bottomMargin: 3
                            radius: 10
                            color: backend.currentSection === modelData.key ? win.surfaceRaised : "transparent"
                            Behavior on color { ColorAnimation { duration: 180 } }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 11
                                anchors.rightMargin: 10
                                spacing: 11
                                Label {
                                    textFormat: Text.PlainText
                                    Layout.preferredWidth: 18
                                    text: modelData.glyph
                                    color: backend.currentSection === modelData.key ? theme.accent : win.softText
                                    font.pixelSize: 16
                                    horizontalAlignment: Text.AlignHCenter
                                }
                                Label {
                                    textFormat: Text.PlainText
                                    Layout.fillWidth: true
                                    text: modelData.label
                                    color: backend.currentSection === modelData.key ? theme.foreground : win.softText
                                    font.pixelSize: 12
                                    elide: Text.ElideRight
                                }
                                Rectangle {
                                    visible: modelData.count !== ""
                                    Layout.preferredWidth: 21
                                    Layout.preferredHeight: 20
                                    radius: 7
                                    color: modelData.key === "inbox" ? theme.accent : win.line
                                    Label {
                                        textFormat: Text.PlainText
                                        anchors.centerIn: parent
                                        text: modelData.count
                                        color: modelData.key === "inbox" ? theme.accentForeground : win.softText
                                        font.pixelSize: 10
                                        font.bold: true
                                    }
                                }
                            }
                            MouseArea {
                                anchors.fill: parent
                                onClicked: win.navigate(modelData.key)
                            }
                        }
                    }

                    Item { Layout.fillHeight: true }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 74
                        radius: 13
                        color: win.surfaceRaised

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 10
                            Rectangle {
                                Layout.preferredWidth: 31
                                Layout.preferredHeight: 31
                                radius: 16
                                color: backend.codexReady ? win.green : win.red
                                opacity: 0.16
                                Label {
                                    textFormat: Text.PlainText
                                    anchors.centerIn: parent
                                    text: "✦"
                                    color: backend.codexReady ? win.green : win.red
                                    font.pixelSize: 15
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Label {
                                    textFormat: Text.PlainText
                                    text: backend.codexReady ? qsTr("Codex activo") : qsTr("Codex sin sesión")
                                    color: theme.foreground
                                    font.pixelSize: 11
                                    font.weight: Font.Medium
                                }
                                Label {
                                    textFormat: Text.PlainText
                                    Layout.fillWidth: true
                                    text: qsTr("Solo lectura aislada")
                                    color: win.softText
                                    font.pixelSize: 9
                                    elide: Text.ElideRight
                                }
                            }
                            Rectangle {
                                Layout.preferredWidth: 7
                                Layout.preferredHeight: 7
                                radius: 4
                                color: backend.codexReady ? win.green : win.red
                            }
                        }
                    }

                    Label {
                        textFormat: Text.PlainText
                        Layout.topMargin: 10
                        Layout.fillWidth: true
                        text: backend.dataDir
                        color: win.softText
                        font.pixelSize: 9
                        elide: Text.ElideMiddle
                    }
                }
            }

            // Content Area.
            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                color: theme.background

                // ---------- OVERVIEW (Agently-style Home + Real Chat + Approvals + Context) ----------
                ColumnLayout {
                    visible: backend.currentSection === "overview"
                    anchors.fill: parent
                    anchors.leftMargin: 32
                    anchors.rightMargin: 32
                    anchors.topMargin: win.compact ? 14 : 20
                    anchors.bottomMargin: win.compact ? 12 : 16
                    spacing: 12

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        Label {
                            textFormat: Text.PlainText
                            Layout.fillWidth: true
                            text: qsTr("ESPACIO ACTIVO  /  ") + String(backend.activeSession.name || qsTr("Sesión principal"))
                            color: win.softText
                            font.pixelSize: 10
                            font.letterSpacing: 1.1
                            elide: Text.ElideRight
                        }
                        TextField {
                            id: topSearch
                            objectName: "topSearch"
                            Layout.preferredWidth: 260
                            Layout.preferredHeight: 32
                            placeholderText: qsTr("Buscar sesiones, roles o fuentes…")
                            text: win.searchText
                            font.pixelSize: 10
                            color: theme.foreground
                            background: Rectangle {
                                radius: 9
                                color: win.surface
                                border.color: topSearch.activeFocus ? theme.accent : win.line
                            }
                            onAccepted: {
                                win.searchText = text
                                if (win.searchText.trim().length > 0)
                                    win.navigate("search")
                            }
                            onTextEdited: win.searchText = text
                        }
                        Rectangle {
                            Layout.preferredHeight: 30
                            Layout.preferredWidth: statusRow.implicitWidth + 20
                            radius: 15
                            color: win.surface
                            border.color: win.line
                            border.width: 1
                            RowLayout {
                                id: statusRow
                                anchors.centerIn: parent
                                spacing: 6
                                Rectangle {
                                    Layout.preferredWidth: 6
                                    Layout.preferredHeight: 6
                                    radius: 4
                                    color: backend.working ? win.warm : backend.codexReady ? win.green : win.red
                                }
                                Label {
                                    textFormat: Text.PlainText
                                    text: backend.working ? qsTr("CODEX · EN CURSO")
                                        : backend.codexReady ? ("CODEX · " + (backend.activeModel || "listo"))
                                        : qsTr("CODEX · NO DISPONIBLE")
                                    color: win.softText
                                    font.pixelSize: 9
                                }
                            }
                        }
                    }

                    // Pulse & session bar.
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: win.compact ? 68 : 78
                        radius: 15
                        color: win.surface
                        border.color: win.line
                        border.width: 1

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 18
                            anchors.rightMargin: 18
                            spacing: 14

                            Item {
                                Layout.preferredWidth: 42
                                Layout.preferredHeight: 42
                                Rectangle {
                                    id: waveRing
                                    property real pulseScale: 0.88
                                    property real pulseOpacity: 0.4
                                    anchors.centerIn: parent
                                    width: 34
                                    height: 34
                                    radius: 17
                                    color: "transparent"
                                    border.width: 1
                                    border.color: theme.accent
                                    scale: pulseScale
                                    opacity: pulseOpacity
                                    SequentialAnimation {
                                        loops: Animation.Infinite
                                        running: backend.working
                                        ParallelAnimation {
                                            NumberAnimation { target: waveRing; property: "pulseScale"; from: 0.86; to: 1.28; duration: 1500; easing.type: Easing.OutCubic }
                                            NumberAnimation { target: waveRing; property: "pulseOpacity"; from: 0.55; to: 0.1; duration: 1500; easing.type: Easing.OutCubic }
                                        }
                                        ParallelAnimation {
                                            NumberAnimation { target: waveRing; property: "pulseScale"; from: 1.28; to: 0.86; duration: 1500; easing.type: Easing.InOutSine }
                                            NumberAnimation { target: waveRing; property: "pulseOpacity"; from: 0.1; to: 0.55; duration: 1500; easing.type: Easing.InOutSine }
                                        }
                                    }
                                }
                                Label {
                                    textFormat: Text.PlainText
                                    anchors.centerIn: parent
                                    text: String(backend.activeRole.glyph || "≈")
                                    color: theme.accent
                                    font.pixelSize: 22
                                    font.bold: true
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 3
                                Label {
                                    textFormat: Text.PlainText
                                    text: String(backend.activeRole.name || "Marea") + " · " + String(backend.activeRole.title || qsTr("Asistente principal"))
                                    color: theme.foreground
                                    font.pixelSize: 15
                                    font.weight: Font.DemiBold
                                }
                                Label {
                                    textFormat: Text.PlainText
                                    Layout.fillWidth: true
                                    text: backend.errorText.length > 0 ? backend.errorText
                                        : backend.notice.length > 0 ? backend.notice
                                        : qsTr("Las consultas e historial reciente de la sesión se envían a Codex. Sin acceso libre a tus archivos.")
                                    color: backend.errorText.length > 0 ? win.red : win.softText
                                    font.pixelSize: 11
                                    elide: Text.ElideRight
                                }
                            }
                            Button {
                                text: qsTr("Nueva sesión")
                                onClicked: backend.createSession(qsTr("Sesión %1").arg(backend.sessions.length + 1))
                            }
                            Button {
                                visible: backend.availableModels.length > 0
                                text: backend.activeModel || qsTr("Modelo")
                                onClicked: backend.cycleModel()
                            }
                            Button {
                                visible: backend.availableModels.length > 0
                                text: win.effortLabel(backend.activeEffort)
                                onClicked: backend.cycleEffort()
                            }
                            Button {
                                visible: backend.working
                                text: qsTr("Cancelar")
                                onClicked: backend.cancelTurn()
                            }
                        }
                    }

                    // Main Workspace Split: Left = Real Conversation + Composer, Right = Decisions + Roles + Context.
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 16

                        // Left Column: Conversation Thread + Composer.
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Layout.preferredWidth: 640
                            spacing: 10

                            // Session & Mode switcher pills.
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    Repeater {
                                        model: backend.sessions.slice(0, 5)
                                        delegate: Rectangle {
                                            required property var modelData
                                            readonly property bool active: modelData.id === backend.activeSession.id
                                            Layout.preferredWidth: Math.min(150, sLbl.implicitWidth + 22)
                                            Layout.preferredHeight: 28
                                            radius: 8
                                            color: active ? win.surfaceRaised : "transparent"
                                            border.color: active ? theme.accent : win.line
                                            Label {
                                                id: sLbl
                                                textFormat: Text.PlainText
                                                anchors.centerIn: parent
                                                width: parent.width - 14
                                                horizontalAlignment: Text.AlignHCenter
                                                text: String(modelData.name || "")
                                                color: active ? theme.foreground : win.softText
                                                font.pixelSize: 10
                                                elide: Text.ElideRight
                                            }
                                            MouseArea {
                                                anchors.fill: parent
                                                onClicked: backend.selectSession(modelData.id)
                                            }
                                        }
                                    }
                                    Item { Layout.fillWidth: true }
                                    Button {
                                        text: qsTr("Directo")
                                        highlighted: !win.roomMode
                                        onClicked: win.roomMode = false
                                    }
                                    Button {
                                        text: qsTr("Sala (%1)").arg(win.roomRoleIds.length)
                                        highlighted: win.roomMode
                                        onClicked: win.roomMode = true
                                    }
                                    Button {
                                        visible: backend.conversation.length > 0 && !backend.working
                                        text: qsTr("Limpiar")
                                        onClicked: backend.clearSession(backend.activeSession.id)
                                    }
                                }
                                Flow {
                                    visible: win.roomMode
                                    Layout.fillWidth: true
                                    spacing: 6
                                    Label {
                                        textFormat: Text.PlainText
                                        text: qsTr("Participantes en orden (2–4 roles):")
                                        color: win.softText
                                        font.pixelSize: 10
                                    }
                                    Repeater {
                                        model: backend.roles
                                        delegate: Button {
                                            required property var modelData
                                            readonly property int ord: (win.roomRoleIds || []).indexOf(modelData.id) + 1
                                            text: (ord > 0 ? ord + ". " : "") + String(modelData.glyph || "✦") + " " + String(modelData.name || "")
                                            highlighted: ord > 0
                                            onClicked: win.toggleDesktopRoomRole(modelData.id)
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                radius: 15
                                color: win.surface
                                border.color: win.line
                                border.width: 1

                                Flickable {
                                    id: desktopChatFlick
                                    anchors.fill: parent
                                    anchors.margins: 14
                                    contentHeight: desktopChatCol.implicitHeight
                                    contentWidth: width
                                    clip: true
                                    boundsBehavior: Flickable.StopAtBounds

                                    Connections {
                                        target: backend
                                        function onStateChanged() {
                                            Qt.callLater(() => {
                                                desktopChatFlick.contentY = Math.max(0, desktopChatFlick.contentHeight - desktopChatFlick.height)
                                            })
                                        }
                                    }

                                    Column {
                                        id: desktopChatCol
                                        width: parent.width
                                        spacing: 10

                                        ColumnLayout {
                                            visible: backend.conversation.length === 0
                                            width: parent.width
                                            spacing: 8
                                            Label {
                                                textFormat: Text.PlainText
                                                Layout.fillWidth: true
                                                text: qsTr("Sesión lista y guardada en tu equipo")
                                                color: theme.foreground
                                                font.pixelSize: 14
                                                font.weight: Font.DemiBold
                                            }
                                            Label {
                                                textFormat: Text.PlainText
                                                Layout.fillWidth: true
                                                wrapMode: Text.Wrap
                                                color: win.softText
                                                font.pixelSize: 11
                                                text: qsTr("Escribe abajo para consultar a Codex en modo efímero y solo lectura aislada. Si adjuntas archivos en Contexto local, solo esos extractos se incluirán y citarán.")
                                            }
                                        }

                                        Repeater {
                                            model: backend.conversation
                                            delegate: Rectangle {
                                                required property var modelData
                                                readonly property bool isUser: modelData.role === "user"
                                                readonly property var roomContribs: (modelData.roomContributions && typeof modelData.roomContributions.length === "number") ? modelData.roomContributions : []
                                                readonly property bool showContribs: Boolean(win.expandedRoomMsgs[modelData.id])
                                                width: parent.width
                                                implicitHeight: dMsgCol.implicitHeight + 18
                                                radius: 12
                                                color: isUser ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.16) : win.surfaceRaised
                                                border.color: win.line
                                                border.width: 1

                                                ColumnLayout {
                                                    id: dMsgCol
                                                    anchors.fill: parent
                                                    anchors.margins: 9
                                                    spacing: 6
                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Label {
                                                            textFormat: Text.PlainText
                                                            text: isUser ? qsTr("Tú") : String(modelData.roleName || "Marea")
                                                            color: theme.foreground
                                                            font.pixelSize: 10
                                                            font.bold: true
                                                        }
                                                        Label {
                                                            textFormat: Text.PlainText
                                                            visible: !isUser && Boolean(modelData.model)
                                                            text: "· " + String(modelData.model || "")
                                                            color: win.softText
                                                            font.pixelSize: 9
                                                        }
                                                        Item { Layout.fillWidth: true }
                                                        Label {
                                                            textFormat: Text.PlainText
                                                            visible: (modelData.citedSources || []).length > 0
                                                            text: qsTr("%1 fuentes citadas").arg((modelData.citedSources || []).length)
                                                            color: theme.accent
                                                            font.pixelSize: 9
                                                        }
                                                        Button {
                                                            visible: !isUser
                                                            text: qsTr("Guardar nota")
                                                            onClicked: backend.saveNoteDirect("respuesta-" + String(modelData.id || "marea") + ".md", String(modelData.text || ""))
                                                        }
                                                    }
                                                    ColumnLayout {
                                                        visible: roomContribs.length > 0
                                                        Layout.fillWidth: true
                                                        spacing: 5
                                                        Button {
                                                            text: qsTr("Aportes de la sala (%1)").arg(roomContribs.length)
                                                            onClicked: win.toggleDesktopRoomExpanded(modelData.id)
                                                        }
                                                        Repeater {
                                                            model: showContribs ? roomContribs : []
                                                            delegate: Rectangle {
                                                                required property var modelData
                                                                Layout.fillWidth: true
                                                                implicitHeight: dRcCol.implicitHeight + 12
                                                                radius: 8
                                                                color: win.surface
                                                                border.color: win.line
                                                                ColumnLayout {
                                                                    id: dRcCol
                                                                    anchors.fill: parent
                                                                    anchors.margins: 6
                                                                    spacing: 2
                                                                    Label { textFormat: Text.PlainText; text: String(modelData.glyph || "✦") + " " + String(modelData.roleName || ""); color: theme.accent; font.bold: true; font.pixelSize: 10 }
                                                                    Label { textFormat: Text.PlainText; Layout.fillWidth: true; wrapMode: Text.Wrap; text: String(modelData.text || ""); color: theme.foreground; font.pixelSize: 11 }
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
                                                        color: theme.foreground
                                                        font.pixelSize: 12
                                                        text: isUser
                                                            ? String(modelData.text || "")
                                                            : MareaFormat.toSafeRichText(modelData.text || "", theme.accent.toString(), win.softText.toString(), win.surface.toString())
                                                    }
                                                    CanvasCard {
                                                        visible: Boolean(modelData.canvas)
                                                        Layout.fillWidth: true
                                                        canvasData: modelData.canvas || ({})
                                                        ink: theme.foreground
                                                        muted: win.softText
                                                        rim: win.line
                                                        fillColor: win.surface
                                                        tileColor: win.surfaceRaised
                                                        accentInk: theme.accent
                                                        selectedFill: Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.22)
                                                        radiusPx: 10
                                                        onToggleItem: idx => backend.toggleCanvasItem(String(modelData.id || ""), idx)
                                                        onSaveAsNote: backend.saveNoteDirect(String(modelData.canvas?.title || "lienzo") + ".md", win.desktopCanvasMarkdown(modelData.canvas))
                                                    }
                                                }
                                            }
                                        }

                                        Flow {
                                            visible: backend.roomLiveSteps.length > 0 && backend.working
                                            width: parent.width
                                            spacing: 6
                                            Repeater {
                                                model: backend.roomLiveSteps
                                                delegate: Rectangle {
                                                    required property var modelData
                                                    implicitWidth: rLiveLbl.implicitWidth + 14
                                                    implicitHeight: rLiveLbl.implicitHeight + 8
                                                    radius: 8
                                                    color: win.surfaceRaised
                                                    border.color: modelData.state === "running" ? theme.accent : win.line
                                                    Label {
                                                        id: rLiveLbl
                                                        textFormat: Text.PlainText
                                                        anchors.centerIn: parent
                                                        text: (modelData.state === "done" ? "✓ " : modelData.state === "running" ? "◌ " : "· ") +
                                                              String(modelData.glyph || "✦") + " " + String(modelData.roleName || "")
                                                        color: theme.foreground
                                                        font.pixelSize: 10
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // Composer.
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 52
                                radius: 14
                                color: win.surface
                                border.color: backend.composerFocused ? theme.accent : win.line
                                border.width: backend.composerFocused ? 2 : 1
                                Behavior on border.color { ColorAnimation { duration: 150 } }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 15
                                    anchors.rightMargin: 10
                                    spacing: 10
                                    Label { textFormat: Text.PlainText; text: "✦"; color: theme.accent; font.pixelSize: 16 }
                                    TextField {
                                        id: composer
                                        objectName: "composer"
                                        Layout.fillWidth: true
                                        placeholderText: qsTr("Escribe a %1 (Codex)…").arg(String(backend.activeRole.name || "Marea"))
                                        color: theme.foreground
                                        font.pixelSize: 12
                                        maximumLength: 4000
                                        background: Item {}
                                        onActiveFocusChanged: backend.composerFocused = activeFocus
                                        onAccepted: {
                                            if (!backend.working && text.trim().length > 0) {
                                                const q = text
                                                text = ""
                                                if (win.roomMode) backend.sendRoom(q, win.roomRoleIds)
                                                else backend.sendMessage(q)
                                                focus = false
                                            }
                                        }
                                    }
                                    Rectangle {
                                        Layout.preferredWidth: 34
                                        Layout.preferredHeight: 34
                                        radius: 10
                                        color: backend.working ? win.surfaceRaised : theme.accent
                                        Label {
                                            textFormat: Text.PlainText
                                            anchors.centerIn: parent
                                            text: backend.working ? "…" : "↑"
                                            color: backend.working ? win.softText : theme.accentForeground
                                            font.pixelSize: 17
                                            font.bold: true
                                        }
                                        MouseArea {
                                            objectName: "sendButton"
                                            anchors.fill: parent
                                            enabled: !backend.working && composer.text.trim().length > 0
                                            onClicked: {
                                                const q = composer.text
                                                composer.text = ""
                                                if (win.roomMode) backend.sendRoom(q, win.roomRoleIds)
                                                else backend.sendMessage(q)
                                                composer.focus = false
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Right Column: Pending Decisions + Configured Roles + Local Context.
                        ColumnLayout {
                            Layout.preferredWidth: 285
                            Layout.minimumWidth: 250
                            Layout.maximumWidth: 320
                            Layout.fillHeight: true
                            spacing: 12

                            RowLayout {
                                Layout.fillWidth: true
                                Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: qsTr("Necesita tu decisión"); color: theme.foreground; font.pixelSize: 14; font.weight: Font.DemiBold }
                                Label { textFormat: Text.PlainText; text: backend.pendingCount > 0 ? qsTr("%1 pendiente").arg(backend.pendingCount) : qsTr("Al día"); color: backend.pendingCount > 0 ? win.warm : win.green; font.pixelSize: 10 }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: decSideCol.implicitHeight + 24
                                radius: 14
                                color: win.surface
                                border.color: backend.pendingCount > 0 ? win.warm : win.line
                                border.width: 1

                                ColumnLayout {
                                    id: decSideCol
                                    anchors.fill: parent
                                    anchors.margins: 12
                                    spacing: 8
                                    Label {
                                        textFormat: Text.PlainText
                                        visible: backend.pendingCount === 0
                                        Layout.fillWidth: true
                                        wrapMode: Text.Wrap
                                        text: qsTr("No hay acciones esperando aprobación. Las propuestas de los agentes aparecen aquí.")
                                        color: win.softText
                                        font.pixelSize: 11
                                    }
                                    Label {
                                        textFormat: Text.PlainText
                                        visible: backend.pendingCount > 0
                                        Layout.fillWidth: true
                                        wrapMode: Text.Wrap
                                        text: backend.approvals.length > 0 ? String(backend.approvals[0].title || "") : ""
                                        color: theme.foreground
                                        font.pixelSize: 12
                                        font.weight: Font.DemiBold
                                    }
                                    Label {
                                        textFormat: Text.PlainText
                                        visible: backend.pendingCount > 0
                                        Layout.fillWidth: true
                                        wrapMode: Text.Wrap
                                        text: backend.approvals.length > 0 ? String(backend.approvals[0].preview || "") : ""
                                        color: win.softText
                                        font.pixelSize: 10
                                    }
                                    RowLayout {
                                        visible: backend.pendingCount > 0
                                        spacing: 8
                                        Button {
                                            objectName: "approveButton"
                                            text: qsTr("Aprobar")
                                            onClicked: backend.approve()
                                        }
                                        Button {
                                            objectName: "dismissButton"
                                            text: qsTr("Rechazar")
                                            onClicked: backend.dismissApproval()
                                        }
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: qsTr("Roles del espacio"); color: theme.foreground; font.pixelSize: 14; font.weight: Font.DemiBold }
                                Label {
                                    textFormat: Text.PlainText
                                    text: qsTr("Editar →")
                                    color: theme.accent
                                    font.pixelSize: 10
                                    MouseArea { anchors.fill: parent; onClicked: win.navigate("agents") }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                radius: 14
                                color: win.surface
                                border.color: win.line
                                border.width: 1

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 12
                                    spacing: 6
                                    Repeater {
                                        model: backend.roles.slice(0, 5)
                                        delegate: RowLayout {
                                            required property var modelData
                                            Layout.fillWidth: true
                                            spacing: 8
                                            Label { textFormat: Text.PlainText; text: String(modelData.glyph || "✦"); color: theme.accent; font.pixelSize: 14 }
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 1
                                                Label { textFormat: Text.PlainText; text: String(modelData.name || ""); color: theme.foreground; font.pixelSize: 11; font.bold: true }
                                                Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: String(modelData.title || ""); color: win.softText; font.pixelSize: 9; elide: Text.ElideRight }
                                            }
                                            Button {
                                                text: backend.activeRole.id === modelData.id ? qsTr("Activo") : qsTr("Usar")
                                                enabled: backend.activeRole.id !== modelData.id
                                                onClicked: backend.setSessionRole(modelData.id)
                                            }
                                        }
                                    }
                                    Item { Layout.fillHeight: true }
                                    Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: win.line }
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Label {
                                            textFormat: Text.PlainText
                                            Layout.fillWidth: true
                                            text: qsTr("%1 fuentes locales").arg(backend.sources.length)
                                            color: win.softText
                                            font.pixelSize: 10
                                        }
                                        Button {
                                            text: qsTr("Contexto")
                                            onClicked: win.navigate("brain")
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ---------- SECONDARY SECTIONS (INBOX / AGENTS / BRAIN / ROUTINES / SEARCH) ----------
                ColumnLayout {
                    visible: backend.currentSection !== "overview"
                    anchors.fill: parent
                    anchors.leftMargin: 32
                    anchors.rightMargin: 32
                    anchors.topMargin: 22
                    anchors.bottomMargin: 22
                    spacing: 16

                    RowLayout {
                        Layout.fillWidth: true
                        Label {
                            textFormat: Text.PlainText
                            Layout.fillWidth: true
                            text: qsTr("ESPACIO PERSONAL  /  ") + win.activeTitle
                            color: win.softText
                            font.pixelSize: 10
                            font.letterSpacing: 0.7
                        }
                        TextField {
                            id: sectionSearch
                            objectName: "sectionSearch"
                            Layout.preferredWidth: 280
                            placeholderText: qsTr("Buscar en esta vista…")
                            text: win.searchText
                            visible: backend.currentSection === "search"
                            onTextEdited: win.searchText = text
                            onAccepted: win.navigate("search")
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 14
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            Label {
                                textFormat: Text.PlainText
                                objectName: "sectionHeading"
                                text: win.activeTitle
                                color: theme.foreground
                                font.pixelSize: 26
                                font.weight: Font.DemiBold
                            }
                            Label {
                                textFormat: Text.PlainText
                                Layout.fillWidth: true
                                text: backend.currentSection === "inbox" ? qsTr("Toda acción propuesta se revisa y aprueba aquí antes de ejecutarse.")
                                      : backend.currentSection === "agents" ? qsTr("Roles editables para Marea y runtimes o modelos realmente detectados.")
                                      : backend.currentSection === "brain" ? qsTr("Archivos locales seleccionados explícitamente por ti en modo solo lectura.")
                                      : backend.currentSection === "routines" ? qsTr("Recordatorios reales del sistema y rutinas locales opt-in.")
                                      : qsTr("Coincidencias reales en sesiones, roles, fuentes y decisiones.")
                                color: win.softText
                                font.pixelSize: 12
                                wrapMode: Text.Wrap
                            }
                        }
                        Rectangle {
                            objectName: "createAgentButton"
                            Layout.preferredWidth: 126
                            Layout.preferredHeight: 36
                            radius: 10
                            color: theme.accent
                            visible: backend.currentSection === "agents"
                            RowLayout {
                                anchors.centerIn: parent
                                spacing: 6
                                Label { textFormat: Text.PlainText; text: "+"; color: theme.accentForeground; font.pixelSize: 17 }
                                Label {
                                    textFormat: Text.PlainText
                                    text: qsTr("Nuevo rol")
                                    color: theme.accentForeground
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                }
                            }
                            MouseArea {
                                anchors.fill: parent
                                onClicked: win.openRoleEditor(null)
                            }
                        }
                    }

                    Label {
                        textFormat: Text.PlainText
                        visible: backend.errorText !== "" || backend.notice !== ""
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        color: backend.errorText !== "" ? win.red : theme.accent
                        font.pixelSize: 11
                        text: backend.errorText || backend.notice
                    }

                    // --- Section: INBOX (Approvals + Audit) ---
                    Flickable {
                        visible: backend.currentSection === "inbox"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        contentHeight: inboxCol.implicitHeight
                        contentWidth: width
                        clip: true
                        ColumnLayout {
                            id: inboxCol
                            width: parent.width
                            spacing: 10
                            RowLayout {
                                Layout.fillWidth: true
                                Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: qsTr("Solicitudes de acción"); color: theme.foreground; font.pixelSize: 14; font.bold: true }
                                Button {
                                    visible: backend.approvals.length > 0
                                    text: qsTr("Limpiar resueltas")
                                    onClicked: backend.clearResolvedApprovals()
                                }
                            }
                            Label {
                                textFormat: Text.PlainText
                                visible: backend.approvals.length === 0
                                text: qsTr("No hay solicitudes pendientes ni recientes.")
                                color: win.softText
                                font.pixelSize: 12
                            }
                            Repeater {
                                model: backend.approvals
                                delegate: Rectangle {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    implicitHeight: dAprCol.implicitHeight + 24
                                    radius: 13
                                    color: win.surface
                                    border.color: modelData.status === "pending" ? win.warm : win.line
                                    ColumnLayout {
                                        id: dAprCol
                                        anchors.fill: parent
                                        anchors.margins: 12
                                        spacing: 6
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: String(modelData.roleName || "Marea") + " · " + String(modelData.title || ""); color: theme.foreground; font.bold: true }
                                            Label { textFormat: Text.PlainText; text: win.approvalStatusLabel(modelData.status); color: modelData.status === "pending" ? win.warm : win.softText; font.pixelSize: 10 }
                                        }
                                        Label { textFormat: Text.PlainText; Layout.fillWidth: true; wrapMode: Text.Wrap; text: String(modelData.preview || ""); color: theme.foreground; font.pixelSize: 11 }
                                        Label { textFormat: Text.PlainText; visible: Boolean(modelData.resultMessage); Layout.fillWidth: true; wrapMode: Text.Wrap; text: String(modelData.resultMessage || ""); color: win.softText; font.pixelSize: 10 }
                                        RowLayout {
                                            visible: modelData.status === "pending"
                                            spacing: 8
                                            Button { text: qsTr("Aprobar y ejecutar"); onClicked: backend.approve(modelData.id) }
                                            Button { text: qsTr("Rechazar"); onClicked: backend.dismissApproval(modelData.id) }
                                        }
                                    }
                                }
                            }
                            Label {
                                textFormat: Text.PlainText
                                visible: backend.auditEntries.length > 0
                                Layout.topMargin: 10
                                text: qsTr("Registro de auditoría")
                                color: theme.foreground
                                font.pixelSize: 14
                                font.bold: true
                            }
                            Repeater {
                                model: backend.auditEntries
                                delegate: RowLayout {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    spacing: 8
                                    Label { textFormat: Text.PlainText; text: String(modelData.timestamp || "").slice(0, 19); color: win.softText; font.pixelSize: 10 }
                                    Label { textFormat: Text.PlainText; text: String(modelData.title || ""); color: theme.foreground; font.pixelSize: 11; font.bold: true }
                                    Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: String(modelData.result || ""); color: win.softText; font.pixelSize: 10; elide: Text.ElideRight }
                                }
                            }
                        }
                    }

                    // --- Section: AGENTS & MODELS ---
                    Flickable {
                        visible: backend.currentSection === "agents"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        contentHeight: agentsCol.implicitHeight
                        contentWidth: width
                        clip: true
                        ColumnLayout {
                            id: agentsCol
                            width: parent.width
                            spacing: 12

                            Repeater {
                                model: backend.roles
                                delegate: Rectangle {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    implicitHeight: roleCardCol.implicitHeight + 24
                                    radius: 14
                                    color: win.surface
                                    border.color: backend.activeRole.id === modelData.id ? theme.accent : win.line
                                    ColumnLayout {
                                        id: roleCardCol
                                        anchors.fill: parent
                                        anchors.margins: 12
                                        spacing: 6
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Label { textFormat: Text.PlainText; text: String(modelData.glyph || "✦"); color: theme.accent; font.pixelSize: 16 }
                                            Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: String(modelData.name || "") + " — " + String(modelData.title || ""); color: theme.foreground; font.bold: true; font.pixelSize: 13 }
                                            Button { text: qsTr("Usar"); enabled: backend.activeRole.id !== modelData.id; onClicked: backend.setSessionRole(modelData.id) }
                                            Button { text: qsTr("Editar"); onClicked: win.openRoleEditor(modelData) }
                                            Button { visible: !modelData.builtin; text: qsTr("Eliminar"); onClicked: backend.deleteRole(modelData.id) }
                                        }
                                        Label { textFormat: Text.PlainText; Layout.fillWidth: true; wrapMode: Text.Wrap; text: String(modelData.instructions || ""); color: win.softText; font.pixelSize: 11 }
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Label { textFormat: Text.PlainText; Layout.fillWidth: true; Layout.topMargin: 8; text: qsTr("Runtimes y modelos disponibles"); color: theme.foreground; font.pixelSize: 15; font.bold: true }
                                Button { text: qsTr("Restaurar roles sugeridos"); onClicked: backend.restoreStarterRoles() }
                            }
                            Repeater {
                                model: backend.runtimes.runtimes || []
                                delegate: Rectangle {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    implicitHeight: rtRow.implicitHeight + 20
                                    radius: 12
                                    color: win.surface
                                    border.color: win.line
                                    RowLayout {
                                        id: rtRow
                                        anchors.fill: parent
                                        anchors.margins: 10
                                        Label { textFormat: Text.PlainText; text: String(modelData.name || ""); color: theme.foreground; font.bold: true }
                                        Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: String(modelData.statusText || ""); color: modelData.ready ? win.green : win.softText; font.pixelSize: 11 }
                                    }
                                }
                            }
                            Flow {
                                visible: backend.availableModels.length > 0
                                Layout.fillWidth: true
                                spacing: 8
                                Repeater {
                                    model: backend.availableModels
                                    delegate: Button {
                                        required property var modelData
                                        text: String(modelData.id || "")
                                        highlighted: backend.activeModel === modelData.id
                                        onClicked: backend.setSessionModel(modelData.id)
                                    }
                                }
                            }
                        }
                    }

                    // --- Section: BRAIN / CONTEXT ---
                    Flickable {
                        visible: backend.currentSection === "brain"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        contentHeight: brainCol.implicitHeight
                        contentWidth: width
                        clip: true
                        ColumnLayout {
                            id: brainCol
                            width: parent.width
                            spacing: 10

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                TextField {
                                    id: sourcePathInput
                                    Layout.fillWidth: true
                                    placeholderText: qsTr("Ruta del archivo local para adjuntar…")
                                    onAccepted: {
                                        if (text.trim()) {
                                            backend.addSource(text.trim())
                                            text = ""
                                        }
                                    }
                                }
                                Button {
                                    text: qsTr("Adjuntar archivo")
                                    enabled: sourcePathInput.text.trim().length > 0
                                    onClicked: {
                                        backend.addSource(sourcePathInput.text.trim())
                                        sourcePathInput.text = ""
                                    }
                                }
                                Button {
                                    text: qsTr("Explorar")
                                    onClicked: backend.listDir("")
                                }
                            }

                            Rectangle {
                                visible: (backend.dirListing.entries || []).length > 0
                                Layout.fillWidth: true
                                implicitHeight: 190
                                radius: 12
                                color: win.surface
                                border.color: win.line
                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    spacing: 6
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Button { text: qsTr("Subir"); onClicked: backend.listDir(String(backend.dirListing.parent || "")) }
                                        Button { text: qsTr("Inicio"); onClicked: backend.listDir(String(backend.dirListing.home || "")) }
                                        Button { text: qsTr("Notas"); onClicked: backend.listDir(String(backend.dirListing.notesDir || "")) }
                                        Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: String(backend.dirListing.path || ""); color: win.softText; font.pixelSize: 10; elide: Text.ElideMiddle }
                                    }
                                    ListView {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        clip: true
                                        model: backend.dirListing.entries || []
                                        delegate: ItemDelegate {
                                            required property var modelData
                                            width: ListView.view.width
                                            text: (modelData.isDir ? "▸ " : "· ") + String(modelData.name || "")
                                            onClicked: {
                                                if (modelData.isDir) backend.listDir(String(modelData.path || ""))
                                                else backend.addSource(String(modelData.path || ""))
                                            }
                                        }
                                    }
                                }
                            }

                            Label {
                                textFormat: Text.PlainText
                                visible: backend.sources.length === 0
                                text: qsTr("No hay fuentes locales adjuntadas todavía.")
                                color: win.softText
                            }

                            Repeater {
                                model: backend.sources
                                delegate: Rectangle {
                                    required property var modelData
                                    readonly property bool attached: backend.hasSourceAttached(modelData.id)
                                    Layout.fillWidth: true
                                    implicitHeight: srcCardRow.implicitHeight + 20
                                    radius: 12
                                    color: win.surface
                                    border.color: attached ? theme.accent : win.line
                                    RowLayout {
                                        id: srcCardRow
                                        anchors.fill: parent
                                        anchors.margins: 10
                                        spacing: 10
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Label { textFormat: Text.PlainText; text: String(modelData.name || ""); color: theme.foreground; font.bold: true }
                                            Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: String(modelData.path || "") + " · " + (attached ? qsTr("Solo lectura · Incluida en sesión") : qsTr("Solo local · No se envía")); color: win.softText; font.pixelSize: 10; elide: Text.ElideMiddle }
                                        }
                                        Button { text: attached ? qsTr("Activa") : qsTr("Incluir"); onClicked: backend.toggleSource(modelData.id) }
                                        Button { text: qsTr("Quitar"); onClicked: backend.removeSource(modelData.id) }
                                    }
                                }
                            }

                            Label { textFormat: Text.PlainText; Layout.topMargin: 8; text: qsTr("Notas guardadas"); color: theme.foreground; font.bold: true; font.pixelSize: 14 }
                            Label { textFormat: Text.PlainText; visible: backend.notes.length === 0; text: qsTr("Sin notas guardadas todavía."); color: win.softText; font.pixelSize: 11 }
                            Repeater {
                                model: backend.notes
                                delegate: Rectangle {
                                    required property var modelData
                                    readonly property bool viewing: win.viewingNoteName === modelData.name
                                    Layout.fillWidth: true
                                    implicitHeight: nCardCol.implicitHeight + 18
                                    radius: 12
                                    color: win.surface
                                    border.color: viewing ? theme.accent : win.line
                                    ColumnLayout {
                                        id: nCardCol
                                        anchors.fill: parent
                                        anchors.margins: 9
                                        spacing: 4
                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                Label { textFormat: Text.PlainText; text: String(modelData.name || ""); color: theme.foreground; font.bold: true }
                                                Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: String(modelData.updatedAt || "") + " · " + String(modelData.preview || ""); color: win.softText; font.pixelSize: 10; elide: Text.ElideRight }
                                            }
                                            Button { text: viewing ? qsTr("Ocultar") : qsTr("Ver"); onClicked: win.viewingNoteName = (viewing ? "" : modelData.name) }
                                            Button { text: qsTr("Usa este archivo en AI"); onClicked: { backend.addSource(modelData.path); win.navigate("overview") } }
                                            Button { text: qsTr("Eliminar"); onClicked: backend.deleteNote(modelData.name) }
                                        }
                                        Label { textFormat: Text.PlainText; visible: viewing; Layout.fillWidth: true; wrapMode: Text.Wrap; text: String(modelData.excerpt || ""); color: theme.foreground; font.pixelSize: 11 }
                                    }
                                }
                            }

                            Label { textFormat: Text.PlainText; visible: backend.tray.length > 0; Layout.topMargin: 8; text: qsTr("Bandeja local"); color: theme.foreground; font.bold: true; font.pixelSize: 14 }
                            Repeater {
                                model: backend.tray
                                delegate: Rectangle {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    implicitHeight: trRow.implicitHeight + 18
                                    radius: 12
                                    color: win.surface
                                    border.color: win.line
                                    RowLayout {
                                        id: trRow
                                        anchors.fill: parent
                                        anchors.margins: 9
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            Label { textFormat: Text.PlainText; text: String(modelData.name || ""); color: theme.foreground; font.bold: true }
                                            Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: String(modelData.preview || ""); color: win.softText; font.pixelSize: 10; elide: Text.ElideRight }
                                        }
                                        Button { visible: Boolean(modelData.isText); text: qsTr("Incluir"); onClicked: backend.addSource(modelData.path) }
                                        Button { text: qsTr("Quitar"); onClicked: backend.removeTrayItem(modelData.id) }
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.topMargin: 12
                                implicitHeight: privCol.implicitHeight + 24
                                radius: 13
                                color: win.surface
                                border.color: win.line
                                ColumnLayout {
                                    id: privCol
                                    anchors.fill: parent
                                    anchors.margins: 12
                                    spacing: 8
                                    Label { textFormat: Text.PlainText; text: qsTr("Privacidad y borrado local"); color: theme.foreground; font.bold: true }
                                    Label { textFormat: Text.PlainText; Layout.fillWidth: true; wrapMode: Text.Wrap; text: qsTr("Ubicación de datos: %1").arg(backend.dataDir); color: win.softText; font.pixelSize: 11 }
                                    RowLayout {
                                        Button { visible: !win.confirmWipeOpen; text: qsTr("Borrar todo el historial local"); onClicked: win.confirmWipeOpen = true }
                                        Button { visible: win.confirmWipeOpen; text: qsTr("Confirmar borrado"); onClicked: { win.confirmWipeOpen = false; backend.wipeAll() } }
                                        Button { visible: win.confirmWipeOpen; text: qsTr("Cancelar"); onClicked: win.confirmWipeOpen = false }
                                    }
                                }
                            }
                        }
                    }

                    // --- Section: ROUTINES & AGENDA (Honest Real Status + System Reminders) ---
                    Flickable {
                        visible: backend.currentSection === "routines"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        contentHeight: routCol.implicitHeight
                        contentWidth: width
                        clip: true
                        ColumnLayout {
                            id: routCol
                            width: parent.width
                            spacing: 12

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: honestCol.implicitHeight + 24
                                radius: 14
                                color: win.surface
                                border.color: win.line
                                ColumnLayout {
                                    id: honestCol
                                    anchors.fill: parent
                                    anchors.margins: 12
                                    spacing: 8
                                    Label { textFormat: Text.PlainText; text: qsTr("Rutinas visibles"); color: theme.foreground; font.bold: true; font.pixelSize: 14 }
                                    Label { textFormat: Text.PlainText; Layout.fillWidth: true; wrapMode: Text.Wrap; text: qsTr("Las rutinas están en pausa por defecto y solo usan temporizadores de systemd --user si tú los activas."); color: win.softText; font.pixelSize: 11 }
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        TextField {
                                            id: routineNameInput
                                            Layout.preferredWidth: 190
                                            placeholderText: qsTr("Nombre de la rutina")
                                        }
                                        TextField {
                                            id: routinePromptInput
                                            Layout.fillWidth: true
                                            placeholderText: qsTr("Instrucción para la rutina…")
                                        }
                                        Button {
                                            text: qsTr("Crear rutina")
                                            enabled: routineNameInput.text.trim().length > 0 && routinePromptInput.text.trim().length > 0
                                            onClicked: {
                                                backend.saveRoutine("", routineNameInput.text.trim(), routinePromptInput.text.trim(),
                                                                    String(backend.activeRole.id || "marea-lead"), win.routineScheduleKind, "09:00")
                                                routineNameInput.text = ""
                                                routinePromptInput.text = ""
                                            }
                                        }
                                    }
                                    Label { textFormat: Text.PlainText; visible: backend.routines.length === 0; text: qsTr("Sin rutinas creadas todavía."); color: win.softText; font.pixelSize: 11 }
                                    Repeater {
                                        model: backend.routines
                                        delegate: Rectangle {
                                            required property var modelData
                                            Layout.fillWidth: true
                                            implicitHeight: drRow.implicitHeight + 16
                                            radius: 10
                                            color: win.surfaceRaised
                                            border.color: modelData.enabled ? theme.accent : win.line
                                            RowLayout {
                                                id: drRow
                                                anchors.fill: parent
                                                anchors.margins: 8
                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    Label { textFormat: Text.PlainText; text: String(modelData.name || ""); color: theme.foreground; font.bold: true }
                                                    Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: modelData.lastRunAt ? (String(modelData.lastStatus) + " · " + String(modelData.lastSummary)) : String(modelData.prompt || ""); color: win.softText; font.pixelSize: 10; elide: Text.ElideRight }
                                                }
                                                Button { text: qsTr("Ejecutar"); enabled: !backend.working; onClicked: { backend.runRoutine(modelData.id); win.navigate("overview") } }
                                                Button { visible: modelData.scheduleKind !== "manual"; text: modelData.enabled ? qsTr("Pausar") : qsTr("Programar (systemd)"); onClicked: backend.toggleRoutineSchedule(modelData.id, !modelData.enabled) }
                                                Button { text: qsTr("Eliminar"); onClicked: backend.deleteRoutine(modelData.id) }
                                            }
                                        }
                                    }
                                }
                            }

                            Label { textFormat: Text.PlainText; text: qsTr("Recordatorios reales del sistema (omarchy-reminder)"); color: theme.foreground; font.bold: true; font.pixelSize: 14 }
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                TextField {
                                    id: deskRemMsg
                                    Layout.fillWidth: true
                                    placeholderText: qsTr("Mensaje del recordatorio…")
                                }
                                Button {
                                    text: qsTr("Programar en 15 min")
                                    enabled: deskRemMsg.text.trim().length > 0
                                    onClicked: {
                                        backend.createReminder(win.reminderMinutesValue, deskRemMsg.text)
                                        deskRemMsg.text = ""
                                    }
                                }
                            }
                            Label { textFormat: Text.PlainText; visible: backend.reminders.length === 0; text: qsTr("Sin recordatorios pendientes."); color: win.softText; font.pixelSize: 11 }
                            Repeater {
                                model: backend.reminders
                                delegate: RowLayout {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: String(modelData.label || ""); color: theme.foreground }
                                    Label { textFormat: Text.PlainText; text: String(modelData.atTime || ""); color: win.softText }
                                }
                            }
                        }
                    }

                    // --- Section: SEARCH ---
                    ColumnLayout {
                        visible: backend.currentSection === "search"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 10
                        readonly property var hits: win.searchMatches()

                        Repeater {
                            model: parent.hits
                            delegate: Rectangle {
                                required property var modelData
                                Layout.fillWidth: true
                                implicitHeight: 68
                                radius: 12
                                color: win.surface
                                border.color: win.line
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.margins: 12
                                    spacing: 10
                                    Label { textFormat: Text.PlainText; text: modelData.icon; color: theme.accent; font.pixelSize: 16 }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Label { textFormat: Text.PlainText; text: modelData.title; color: theme.foreground; font.bold: true }
                                        Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: modelData.detail; color: win.softText; font.pixelSize: 10; elide: Text.ElideRight }
                                    }
                                    Button {
                                        text: modelData.actionLabel
                                        onClicked: {
                                            if (modelData.action.startsWith("session:")) {
                                                backend.selectSession(modelData.action.slice(8))
                                                win.navigate("overview")
                                            } else if (modelData.action.startsWith("role:")) {
                                                backend.setSessionRole(modelData.action.slice(5))
                                                win.navigate("overview")
                                            } else {
                                                win.navigate(modelData.section)
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Label {
                            textFormat: Text.PlainText
                            objectName: "searchEmptyState"
                            visible: parent.hits.length === 0
                            Layout.alignment: Qt.AlignHCenter | Qt.AlignTop
                            Layout.topMargin: 28
                            text: qsTr("No hay resultados para esta búsqueda.")
                            color: win.softText
                            font.pixelSize: 12
                        }
                    }
                }
            }
        }
    }

    // ======================== COMPACT WINDOW NOTCH (SURFACE MODE 0 / 1) ========================
    Item {
        id: notchSurface
        objectName: "notchSurface"
        anchors.fill: parent
        visible: win.surfaceMode !== 2

        Rectangle {
            anchors.fill: parent
            anchors.margins: 4
            radius: win.surfaceMode === 0 ? 40 : 27
            color: win.surface
            border.color: win.line
            border.width: 1
            Behavior on radius { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }
        }

        MouseArea {
            objectName: "notchExpandButton"
            anchors.fill: parent
            enabled: win.surfaceMode === 0
            onClicked: win.setSurfaceMode(1)
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.leftMargin: win.surfaceMode === 0 ? 22 : 18
            anchors.rightMargin: win.surfaceMode === 0 ? 20 : 18
            anchors.topMargin: win.surfaceMode === 0 ? 8 : 14
            anchors.bottomMargin: win.surfaceMode === 0 ? 8 : 14
            spacing: win.surfaceMode === 0 ? 0 : 11

            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: win.surfaceMode === 0 ? 64 : 34
                spacing: 10

                Rectangle {
                    Layout.preferredWidth: 33
                    Layout.preferredHeight: 33
                    radius: 12
                    color: theme.accent
                    opacity: 0.16
                    Label { textFormat: Text.PlainText; anchors.centerIn: parent; text: "≈"; color: theme.accent; font.pixelSize: 23; font.bold: true }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1
                    Label {
                        textFormat: Text.PlainText
                        text: win.surfaceMode === 0 ? "Marea" : String(backend.activeSession.name || "Marea")
                        color: theme.foreground
                        font.pixelSize: win.surfaceMode === 0 ? 12 : 13
                        font.weight: Font.DemiBold
                    }
                    Label {
                        textFormat: Text.PlainText
                        text: backend.pendingCount > 0 ? qsTr("%1 pendiente").arg(backend.pendingCount)
                             : backend.working ? qsTr("Consultando Codex…")
                             : String(backend.activeRole.name || "Marea")
                        color: backend.pendingCount > 0 ? win.warm : win.softText
                        font.pixelSize: 10
                        visible: win.surfaceMode === 1
                    }
                }
                Rectangle {
                    visible: win.surfaceMode === 1
                    Layout.preferredWidth: 29
                    Layout.preferredHeight: 29
                    radius: 10
                    color: win.surfaceRaised
                    Label { textFormat: Text.PlainText; anchors.centerIn: parent; text: "⌃"; color: win.softText; font.pixelSize: 13 }
                    MouseArea {
                        objectName: "notchCollapseButton"
                        anchors.fill: parent
                        onClicked: win.setSurfaceMode(0)
                    }
                }
            }

            RowLayout {
                visible: win.surfaceMode === 1
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 10

                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: 16
                    color: win.surfaceRaised
                    border.color: win.line
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 6
                        Label {
                            textFormat: Text.PlainText
                            text: backend.pendingCount > 0 ? String(backend.approvals[0].title || "") : qsTr("No hay decisiones pendientes")
                            color: theme.foreground
                            font.pixelSize: 12
                            font.bold: true
                        }
                        Label {
                            textFormat: Text.PlainText
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            wrapMode: Text.Wrap
                            text: backend.pendingCount > 0 ? String(backend.approvals[0].preview || "") : qsTr("Usa Abrir espacio para chatear, adjuntar contexto o gestionar roles.")
                            color: win.softText
                            font.pixelSize: 10
                        }
                        RowLayout {
                            spacing: 8
                            Button {
                                visible: backend.pendingCount > 0
                                text: qsTr("Aprobar")
                                onClicked: backend.approve()
                            }
                            Button {
                                text: qsTr("Abrir espacio")
                                onClicked: win.setSurfaceMode(2)
                            }
                        }
                    }
                }
            }
        }
    }

    Popup {
        id: shortcuts
        objectName: "help"
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        padding: 22
        background: Rectangle { color: win.surface; border.color: win.line; radius: theme.radius }
        ColumnLayout {
            spacing: 11
            Label { textFormat: Text.PlainText; text: qsTr("Atajos"); color: theme.foreground; font.pixelSize: 17; font.weight: Font.DemiBold }
            Repeater {
                model: [
                    { keys: "Ctrl + 1–5", action: qsTr("Cambiar de sección") },
                    { keys: "Ctrl + N", action: qsTr("Crear un rol nuevo") },
                    { keys: "?", action: qsTr("Mostrar estos atajos") },
                    { keys: "Q", action: qsTr("Salir") }
                ]
                delegate: RowLayout {
                    required property var modelData
                    spacing: 22
                    Label { textFormat: Text.PlainText; Layout.preferredWidth: 75; text: modelData.keys; color: theme.accent; font.pixelSize: 11; font.bold: true }
                    Label { textFormat: Text.PlainText; text: modelData.action; color: theme.foreground; font.pixelSize: 11 }
                }
            }
        }
    }

    Dialog {
        id: newAgentDialog
        objectName: "newAgentDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        title: win.editingRoleId !== "" ? qsTr("Editar rol") : qsTr("Nuevo rol")
        standardButtons: Dialog.Ok | Dialog.Cancel
        Material.roundedScale: theme.radius
        background: Rectangle { color: win.surface; border.color: win.line; radius: theme.radius }
        onOpened: agentName.forceActiveFocus()
        onAccepted: {
            const name = agentName.text.trim()
            const instr = agentInstructions.text.trim() || qsTr("Responde en español con claridad y precisión.")
            if (name.length > 0) {
                backend.saveRole(win.editingRoleId, name, agentTitle.text.trim(), instr)
                win.navigate("agents")
            }
        }
        ColumnLayout {
            spacing: 8
            width: 360
            TextField {
                id: agentName
                objectName: "agentName"
                Layout.fillWidth: true
                placeholderText: qsTr("Nombre del rol (ej. Editor)")
                onAccepted: newAgentDialog.accept()
            }
            TextField {
                id: agentTitle
                Layout.fillWidth: true
                placeholderText: qsTr("Especialidad")
            }
            TextField {
                id: agentInstructions
                Layout.fillWidth: true
                placeholderText: qsTr("Instrucciones del rol…")
            }
        }
    }
}
