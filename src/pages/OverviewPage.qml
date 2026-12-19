import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts
import ".."
import "../MareaFormat.js" as MareaFormat

ColumnLayout {
    id: page
    required property var win
    readonly property bool inputFocused: composer.activeFocus || quickTodoField.activeFocus
    property alias composerText: composer.text
    property bool customizeWidgets: false
    property string aiExecMode: "orchestrate" // "direct" | "room" | "orchestrate"

    function clearInputFocus() {
        composer.focus = false
        quickTodoField.focus = false
    }

    function todayIso() {
        const d = new Date()
        const m = d.getMonth() + 1
        const day = d.getDate()
        return d.getFullYear() + "-" + (m < 10 ? "0" : "") + m + "-" + (day < 10 ? "0" : "") + day
    }

    function pillarColor(p) {
        if (p === "work") return theme.accent
        if (p === "hobbies") return "#2ec4b6"
        return "#4f8cff"
    }

    readonly property color bentoCard: theme.light ? "#ffffff" : page.win.surface
    readonly property color bentoInner: theme.light ? "#f3f4f6" : page.win.surfaceRaised
    readonly property color heroBg: theme.light ? "#141518" : "#070709"
    readonly property color heroFg: "#f5f4f0"
    readonly property color heroMuted: Qt.rgba(0.96, 0.96, 0.94, 0.65)
    readonly property color heroTile1: theme.light ? "#262932" : "#16181f"
    readonly property color heroTile2: theme.light ? "#2d313b" : "#1c1f27"
    readonly property color heroTile3: theme.light ? "#1f2b26" : "#17211d"

    readonly property var widgetCatalog: [
        { id: "ai", title: qsTr("Kurove AI Orquesta") },
        { id: "tray", title: qsTr("Carpetas Tray") },
        { id: "reports", title: qsTr("Reportes y Panorama") },
        { id: "habits", title: qsTr("Hábitos Dot-Tracker") },
        { id: "pomodoro", title: qsTr("Pomodoro") },
        { id: "finance", title: qsTr("Finanzas") },
        { id: "health", title: qsTr("Salud") },
        { id: "music", title: qsTr("Servicios Conectados") },
        { id: "decisions", title: qsTr("Decisiones pendientes") },
        { id: "roles", title: qsTr("Subagentes") }
    ]

    readonly property var activeWidgets: {
        const raw = backend.dashboardWidgets
        if (raw && raw.length > 0) return raw
        return [
            { id: "ai", span: 2 },
            { id: "tray", span: 2 },
            { id: "decisions", span: 1 },
            { id: "roles", span: 1 },
            { id: "reports", span: 2 }
        ]
    }

    function hasWidget(wid) {
        for (let i = 0; i < activeWidgets.length; i++)
            if (activeWidgets[i].id === wid) return true
        return false
    }

    function widgetSpan(wid) {
        for (let i = 0; i < activeWidgets.length; i++)
            if (activeWidgets[i].id === wid) return activeWidgets[i].span >= 2 ? 2 : 1
        return 1
    }

    function widgetOrder(wid) {
        for (let i = 0; i < activeWidgets.length; i++)
            if (activeWidgets[i].id === wid) return i
        return -1
    }

    function toggleWidgetSpan(wid) {
        const next = activeWidgets.map(w => ({ id: w.id, span: w.id === wid ? (w.span >= 2 ? 1 : 2) : w.span }))
        backend.setDashboardWidgets(next)
    }

    function moveWidget(wid, delta) {
        const next = activeWidgets.map(w => ({ id: w.id, span: w.span }))
        const idx = widgetOrder(wid)
        const dst = idx + delta
        if (idx < 0 || dst < 0 || dst >= next.length) return
        const tmp = next[dst]
        next[dst] = next[idx]
        next[idx] = tmp
        backend.setDashboardWidgets(next)
    }

    function removeWidget(wid) {
        if (activeWidgets.length <= 1) return
        backend.setDashboardWidgets(activeWidgets.filter(w => w.id !== wid))
    }

    function addWidget(wid) {
        if (hasWidget(wid)) return
        const next = activeWidgets.map(w => ({ id: w.id, span: w.span }))
        next.push({ id: wid, span: wid === "reports" || wid === "ai" ? 2 : 1 })
        backend.setDashboardWidgets(next)
    }

    readonly property var allCalEvents: (backend.connectors.calendar || ({})).events || []
    readonly property var todayEvents: {
        const today = todayIso()
        return allCalEvents.filter(e => String(e.date || "") === today)
    }
    readonly property var openTodos: backend.todos.filter(t => !t.done)
    readonly property int doneTodosCount: Math.max(0, backend.todos.length - openTodos.length)
    readonly property real completionRatio: {
        const total = backend.todos.length + todayEvents.length + backend.reminders.length
        if (total === 0) return 0.0
        return Math.min(1.0, doneTodosCount / Math.max(1, backend.todos.length))
    }
    readonly property int monthPercent: Math.round(completionRatio * 100)

    readonly property var finEntries: (backend.finance && backend.finance.entries) ? backend.finance.entries : []
    readonly property var finWatchlist: (backend.finance && backend.finance.watchlist) ? backend.finance.watchlist : []
    readonly property real totalIncome: {
        let s = 0
        for (let i = 0; i < finEntries.length; i++) if (finEntries[i].kind === "income") s += Number(finEntries[i].amount || 0)
        return s
    }
    readonly property real totalExpense: {
        let s = 0
        for (let i = 0; i < finEntries.length; i++) if (finEntries[i].kind !== "income") s += Number(finEntries[i].amount || 0)
        return s
    }
    readonly property real netBalance: totalIncome - totalExpense
    readonly property real portfolioTotal: {
        let s = 0
        for (let i = 0; i < finWatchlist.length; i++) s += Number(finWatchlist[i].amount || 0) * Number(finWatchlist[i].unitPrice || 0)
        return s
    }
    readonly property var healthEntries: (backend.health && backend.health.entries) ? backend.health.entries : []
    readonly property var latestHealth: healthEntries.length > 0 ? healthEntries[0] : ({ sleepHours: 0, steps: 0, heartRate: 0 })
    readonly property int todayPomoMinutes: {
        const today = todayIso()
        const list = (backend.pomodoro && backend.pomodoro.sessions) ? backend.pomodoro.sessions : []
        let m = 0
        for (let i = 0; i < list.length; i++) if (String(list[i].date || "") === today) m += Number(list[i].minutes || 0)
        return m
    }

    FileDialog {
        id: overviewTrayFileDialog
        title: qsTr("Añadir archivo a Carpetas Tray")
        onAccepted: {
            if (selectedFile)
                backend.addTrayFile(String(selectedFile))
        }
    }

    Flickable {
        id: studioScroll
        Layout.fillWidth: true
        Layout.fillHeight: true
        contentHeight: studioMainCol.implicitHeight + 24
        contentWidth: width
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        ColumnLayout {
            id: studioMainCol
            width: studioScroll.width
            spacing: 14

            // Priority Decision Banner (surfaces immediately at top when an agent action awaits approval)
            Rectangle {
                visible: backend.pendingCount > 0
                Layout.fillWidth: true
                implicitHeight: pendingBannerRow.implicitHeight + 18
                radius: 16
                color: page.bentoCard
                border.color: page.win.warm
                border.width: 1.5
                RowLayout {
                    id: pendingBannerRow
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 12
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Label {
                            textFormat: Text.PlainText
                            text: qsTr("Necesita tu decisión") + " · " + (backend.approvals.length > 0 ? String(backend.approvals[0].title || "") : "")
                            color: theme.foreground
                            font.pixelSize: 12
                            font.bold: true
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                        Label {
                            textFormat: Text.PlainText
                            text: backend.approvals.length > 0 ? String(backend.approvals[0].preview || "") : ""
                            color: page.win.softText
                            font.pixelSize: 10
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                    }
                    MareaButton { objectName: "approveButton"; primary: true; text: qsTr("Aprobar y ejecutar"); onClicked: backend.approve() }
                    MareaButton { objectName: "dismissButton"; text: qsTr("Rechazar"); onClicked: backend.dismissApproval() }
                }
            }

            // Customizer Drawer
            Rectangle {
                visible: page.customizeWidgets
                Layout.fillWidth: true
                implicitHeight: customDrawerCol.implicitHeight + 20
                radius: 18
                color: page.bentoCard
                border.color: theme.accent
                border.width: 1
                ColumnLayout {
                    id: customDrawerCol
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 8
                    RowLayout {
                        Layout.fillWidth: true
                        Label {
                            textFormat: Text.PlainText
                            Layout.fillWidth: true
                            text: qsTr("Personalizar módulos de Inicio (1x / 2x)")
                            color: theme.foreground
                            font.pixelSize: 12
                            font.bold: true
                        }
                        MareaButton { text: qsTr("Restaurar orden"); onClicked: backend.resetDashboardWidgets() }
                    }
                    Flow {
                        Layout.fillWidth: true
                        spacing: 6
                        Repeater {
                            model: page.widgetCatalog
                            delegate: MareaButton {
                                required property var modelData
                                readonly property bool added: page.hasWidget(modelData.id)
                                text: (added ? "✓ " : "+ ") + modelData.title
                                highlighted: added
                                onClicked: added ? page.removeWidget(modelData.id) : page.addWidget(modelData.id)
                            }
                        }
                    }
                }
            }

            // ROW 1: UNIFIED COMMAND CENTER HERO ROW
            // Card 1: Dark Overview Hero | Card 2: Agenda, Recordatorios & Pendientes | Card 3: Finanzas, Salud & Servicios
            GridLayout {
                Layout.fillWidth: true
                columns: page.win.wideLayout ? 3 : 1
                columnSpacing: 14
                rowSpacing: 14

                // CARD 1: Inverted Charcoal Hero ("Resumen del día" + Real Progress + 3 Unified Tiles)
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredWidth: page.win.wideLayout ? Math.round(studioMainCol.width * 0.31) : studioMainCol.width
                    implicitHeight: 242
                    radius: 22
                    color: page.heroBg
                    border.color: theme.light ? "#1f2128" : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.18)
                    border.width: 1

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 16
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                Label { textFormat: Text.PlainText; text: qsTr("Resumen del día"); color: page.heroFg; font.pixelSize: 13; font.weight: Font.DemiBold }
                                Label { textFormat: Text.PlainText; text: page.todayIso() + " · " + backend.activeEcosystem.toUpperCase(); color: page.heroMuted; font.pixelSize: 9 }
                            }
                            Rectangle {
                                objectName: "customizeWidgetsBtn"
                                height: 26
                                width: custRow.implicitWidth + 14
                                radius: 13
                                color: page.customizeWidgets ? theme.accent : Qt.rgba(page.heroFg.r, page.heroFg.g, page.heroFg.b, 0.14)
                                Row {
                                    id: custRow; anchors.centerIn: parent; spacing: 4
                                    Label { textFormat: Text.PlainText; text: "⚙"; color: page.customizeWidgets ? theme.accentForeground : page.heroFg; font.pixelSize: 11 }
                                    Label { textFormat: Text.PlainText; text: qsTr("Widgets"); color: page.customizeWidgets ? theme.accentForeground : page.heroFg; font.pixelSize: 10; font.bold: true }
                                }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: page.customizeWidgets = !page.customizeWidgets }
                            }
                        }

                        // Real Progress Stats
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 14
                            ColumnLayout {
                                spacing: 0
                                Label { textFormat: Text.PlainText; text: String(page.doneTodosCount); color: page.heroFg; font.pixelSize: 26; font.bold: true }
                                Label { textFormat: Text.PlainText; text: qsTr("Hechas"); color: page.heroMuted; font.pixelSize: 9 }
                            }
                            Rectangle { width: 1; height: 26; color: Qt.rgba(page.heroFg.r, page.heroFg.g, page.heroFg.b, 0.22) }
                            ColumnLayout {
                                spacing: 0
                                Label { textFormat: Text.PlainText; text: String(page.openTodos.length + backend.reminders.length); color: page.heroFg; font.pixelSize: 26; font.bold: true }
                                Label { textFormat: Text.PlainText; text: qsTr("Pendientes + Rec."); color: page.heroMuted; font.pixelSize: 9 }
                            }
                            Item { Layout.fillWidth: true }
                            Label { textFormat: Text.PlainText; text: page.monthPercent + "%"; color: theme.accent; font.pixelSize: 15; font.bold: true }
                        }

                        // Progress Bar
                        Rectangle {
                            Layout.fillWidth: true; height: 8; radius: 4
                            color: Qt.rgba(page.heroFg.r, page.heroFg.g, page.heroFg.b, 0.14)
                            Rectangle {
                                width: parent.width * Math.max(0.06, page.completionRatio)
                                height: parent.height; radius: 4
                                color: theme.accent
                                Behavior on width { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
                            }
                        }

                        // 3 Unified Quick-Jump Tiles
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: 8
                            Repeater {
                                model: [
                                    { n: String(page.todayEvents.length), lbl: qsTr("Eventos hoy"), bg: page.heroTile1, fg: page.heroFg, target: "calendar", subtab: "" },
                                    { n: String(backend.tray.length), lbl: qsTr("Tray"), bg: page.heroTile2, fg: page.heroFg, target: "tray", subtab: "" },
                                    { n: "$" + Math.round(page.netBalance), lbl: qsTr("Balance"), bg: page.heroTile3, fg: page.netBalance >= 0 ? page.win.green : page.win.red, target: "life", subtab: "finance" }
                                ]
                                delegate: Rectangle {
                                    required property var modelData
                                    Layout.fillWidth: true; Layout.fillHeight: true; radius: 14
                                    color: modelData.bg
                                    border.color: Qt.rgba(1, 1, 1, 0.08)
                                    ColumnLayout {
                                        anchors.centerIn: parent; spacing: 2
                                        Label { Layout.alignment: Qt.AlignHCenter; textFormat: Text.PlainText; text: modelData.n; color: modelData.fg; font.pixelSize: 17; font.bold: true }
                                        Label { Layout.alignment: Qt.AlignHCenter; textFormat: Text.PlainText; text: modelData.lbl; color: page.heroMuted; font.pixelSize: 9; font.bold: true }
                                    }
                                    MouseArea {
                                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (modelData.subtab) page.win.lifeTab = modelData.subtab
                                            page.win.navigate(modelData.target)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // CARD 2: UNIFIED AGENDA, REMINDERS & TODOS FEED
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredWidth: page.win.wideLayout ? Math.round(studioMainCol.width * 0.36) : studioMainCol.width
                    implicitHeight: 242
                    radius: 22
                    color: page.bentoCard
                    border.color: page.win.line
                    border.width: 1

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 16
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: qsTr("Hoy: Agenda y pendientes"); color: theme.foreground; font.pixelSize: 14; font.weight: Font.DemiBold }
                            Label {
                                textFormat: Text.PlainText; text: qsTr("Calendario ›"); color: page.win.accentInk; font.pixelSize: 10; font.bold: true
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: page.win.navigate("calendar") }
                            }
                        }

                        // Unified scrollable feed: Today's Events + Reminders + Open Todos
                        Flickable {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            contentHeight: unifiedFeedCol.implicitHeight
                            contentWidth: width
                            clip: true
                            ColumnLayout {
                                id: unifiedFeedCol
                                width: parent.width
                                spacing: 5

                                Label {
                                    visible: page.todayEvents.length === 0 && backend.reminders.length === 0 && page.openTodos.length === 0
                                    Layout.fillWidth: true; wrapMode: Text.Wrap; textFormat: Text.PlainText
                                    text: qsTr("Día despejado. Añade un pendiente abajo o programa un evento en Calendario.")
                                    color: page.win.softText; font.pixelSize: 11
                                }

                                Repeater {
                                    model: page.todayEvents.slice(0, 3)
                                    delegate: Rectangle {
                                        required property var modelData
                                        Layout.fillWidth: true; height: 28; radius: 8; color: page.bentoInner
                                        RowLayout {
                                            anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; spacing: 6
                                            Rectangle { width: 6; height: 14; radius: 3; color: page.pillarColor(modelData.category) }
                                            Label { textFormat: Text.PlainText; text: String(modelData.time || "Hoy"); color: page.win.accentInk; font.pixelSize: 9; font.bold: true }
                                            Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: String(modelData.title || ""); color: theme.foreground; font.pixelSize: 11; elide: Text.ElideRight }
                                        }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: page.win.navigate("calendar") }
                                    }
                                }

                                Repeater {
                                    model: backend.reminders.slice(0, 2)
                                    delegate: Rectangle {
                                        required property var modelData
                                        Layout.fillWidth: true; height: 28; radius: 8; color: page.bentoInner
                                        RowLayout {
                                            anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; spacing: 6
                                            Label { textFormat: Text.PlainText; text: "⏰"; font.pixelSize: 10 }
                                            Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: String(modelData.label || qsTr("Recordatorio")); color: theme.foreground; font.pixelSize: 11; elide: Text.ElideRight }
                                            Label { textFormat: Text.PlainText; text: String(modelData.remaining || modelData.atTime || ""); color: page.win.warm; font.pixelSize: 9; font.bold: true }
                                        }
                                    }
                                }

                                Repeater {
                                    model: page.openTodos.slice(0, 4)
                                    delegate: Rectangle {
                                        required property var modelData
                                        Layout.fillWidth: true; height: 28; radius: 8; color: page.bentoInner
                                        RowLayout {
                                            anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; spacing: 6
                                            Rectangle {
                                                width: 14; height: 14; radius: 7
                                                color: "transparent"; border.color: page.pillarColor(modelData.pillar); border.width: 1.5
                                            }
                                            Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: String(modelData.text || ""); color: theme.foreground; font.pixelSize: 11; elide: Text.ElideRight }
                                            Label { textFormat: Text.PlainText; text: String(modelData.dueDate || qsTr("Pend.")); color: page.win.softText; font.pixelSize: 9 }
                                        }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: backend.toggleTodoItem(String(modelData.id || "")) }
                                    }
                                }
                            }
                        }

                        // Compact 1-line Quick-Add (Todo or 15m Reminder)
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            MareaField {
                                id: quickTodoField
                                Layout.fillWidth: true
                                placeholderText: qsTr("+ Pendiente o aviso rápido…")
                                onAccepted: {
                                    if (text.trim().length > 0) {
                                        backend.addTodoForDate(text.trim(), page.todayIso(), "normal")
                                        text = ""
                                    }
                                }
                            }
                            MareaButton {
                                text: "+ " + qsTr("Tarea")
                                primary: true
                                enabled: quickTodoField.text.trim().length > 0
                                onClicked: {
                                    backend.addTodoForDate(quickTodoField.text.trim(), page.todayIso(), "normal")
                                    quickTodoField.text = ""
                                }
                            }
                            MareaButton {
                                text: "⏰ 15m"
                                enabled: quickTodoField.text.trim().length > 0
                                onClicked: {
                                    backend.createReminder(15, quickTodoField.text.trim())
                                    quickTodoField.text = ""
                                }
                            }
                        }
                    }
                }

                // CARD 3: UNIFIED PERSONAL PULSE (Finanzas + Salud + Pomodoro + Servicios)
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredWidth: page.win.wideLayout ? Math.round(studioMainCol.width * 0.30) : studioMainCol.width
                    implicitHeight: 242
                    radius: 22
                    color: page.bentoCard
                    border.color: page.win.line
                    border.width: 1

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 16
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true
                            Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: qsTr("Finanzas y pulso"); color: theme.foreground; font.pixelSize: 14; font.weight: Font.DemiBold }
                            Label {
                                textFormat: Text.PlainText; text: qsTr("Detalle ›"); color: page.win.accentInk; font.pixelSize: 10; font.bold: true
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { page.win.lifeTab = "finance"; page.win.navigate("life") } }
                            }
                        }

                        // Finance Summary Strip
                        Rectangle {
                            Layout.fillWidth: true; height: 68; radius: 14; color: page.bentoInner
                            RowLayout {
                                anchors.fill: parent; anchors.margins: 12; spacing: 10
                                ColumnLayout {
                                    Layout.fillWidth: true; spacing: 1
                                    Label { textFormat: Text.PlainText; text: qsTr("Balance neto"); color: page.win.softText; font.pixelSize: 9 }
                                    Label {
                                        textFormat: Text.PlainText
                                        text: (page.netBalance >= 0 ? "+$" : "-$") + Math.abs(page.netBalance).toFixed(2)
                                        color: page.netBalance >= 0 ? page.win.green : page.win.red
                                        font.pixelSize: 18; font.bold: true
                                    }
                                }
                                ColumnLayout {
                                    spacing: 2
                                    Label { textFormat: Text.PlainText; text: "↑ $" + page.totalIncome.toFixed(0); color: page.win.green; font.pixelSize: 10; font.bold: true }
                                    Label { textFormat: Text.PlainText; text: "↓ $" + page.totalExpense.toFixed(0); color: page.win.red; font.pixelSize: 10; font.bold: true }
                                    Label { textFormat: Text.PlainText; text: "◈ $" + page.portfolioTotal.toFixed(0); color: page.win.softText; font.pixelSize: 9 }
                                }
                            }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { page.win.lifeTab = "finance"; page.win.navigate("life") } }
                        }

                        // Health + Focus Mini Row
                        RowLayout {
                            Layout.fillWidth: true; spacing: 8
                            Rectangle {
                                Layout.fillWidth: true; height: 52; radius: 12; color: page.bentoInner
                                ColumnLayout {
                                    anchors.centerIn: parent; spacing: 1
                                    Label { Layout.alignment: Qt.AlignHCenter; textFormat: Text.PlainText; text: qsTr("Salud"); color: page.win.softText; font.pixelSize: 9 }
                                    Label { Layout.alignment: Qt.AlignHCenter; textFormat: Text.PlainText; text: Number(page.latestHealth.sleepHours || 0) + "h · " + Number(page.latestHealth.steps || 0) + "p"; color: theme.foreground; font.pixelSize: 11; font.bold: true }
                                }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { page.win.lifeTab = "health"; page.win.navigate("life") } }
                            }
                            Rectangle {
                                Layout.fillWidth: true; height: 52; radius: 12; color: page.bentoInner
                                ColumnLayout {
                                    anchors.centerIn: parent; spacing: 1
                                    Label { Layout.alignment: Qt.AlignHCenter; textFormat: Text.PlainText; text: qsTr("Enfoque hoy"); color: page.win.softText; font.pixelSize: 9 }
                                    Label { Layout.alignment: Qt.AlignHCenter; textFormat: Text.PlainText; text: page.todayPomoMinutes + " min"; color: theme.accent; font.pixelSize: 12; font.bold: true }
                                }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: backend.logPomodoro(25, qsTr("Enfoque")) }
                            }
                        }

                        // Connected Services Status Strip
                        Flow {
                            Layout.fillWidth: true
                            spacing: 5
                            Repeater {
                                model: (backend.runtimes.runtimes || []).filter(r => r.ready || r.installed).slice(0, 4)
                                delegate: Rectangle {
                                    required property var modelData
                                    width: srvLbl.implicitWidth + 14; height: 22; radius: 11
                                    color: modelData.authorized ? Qt.rgba(page.win.green.r, page.win.green.g, page.win.green.b, 0.14) : page.bentoInner
                                    border.color: modelData.authorized ? page.win.green : page.win.line
                                    Label {
                                        id: srvLbl; anchors.centerIn: parent; textFormat: Text.PlainText
                                        text: (modelData.authorized ? "● " : "○ ") + String(modelData.name || "")
                                        color: modelData.authorized ? page.win.green : page.win.softText
                                        font.pixelSize: 9; font.bold: modelData.authorized
                                    }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: page.win.navigate("agents") }
                                }
                            }
                        }
                    }
                }
            }

            // ROW 2: MODULAR BENTO GRID (AI Studio Orquesta, Carpetas Tray, Reportes reales, Decisiones, Roles, Finanzas, Salud...)
            GridLayout {
                id: widgetsGrid
                Layout.fillWidth: true
                columns: page.win.wideLayout ? 2 : 1
                columnSpacing: 14
                rowSpacing: 14

                // WIDGET: Kurove AI Studio (Directo | Sala | Orquesta Paralela)
                Rectangle {
                    visible: page.hasWidget("ai")
                    Layout.fillWidth: true
                    Layout.columnSpan: page.win.wideLayout ? page.widgetSpan("ai") : 1
                    implicitHeight: aiCol.implicitHeight + 24
                    radius: 20
                    color: page.bentoCard
                    border.color: backend.working ? theme.accent : page.win.line
                    ColumnLayout {
                        id: aiCol
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 8
                        RowLayout {
                            Layout.fillWidth: true
                            Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: qsTr("Kurove AI · ") + String(backend.activeSession.name || qsTr("Sesión principal")); color: theme.foreground; font.bold: true; font.pixelSize: 13 }
                            MareaButton { text: qsTr("Abrir Orquesta →"); onClicked: page.win.navigate("agents") }
                            Flow {
                                visible: page.customizeWidgets
                                spacing: 4
                                MareaButton { text: page.widgetSpan("ai") === 2 ? "1x" : "2x"; onClicked: page.toggleWidgetSpan("ai") }
                                MareaButton { text: "‹"; onClicked: page.moveWidget("ai", -1) }
                                MareaButton { text: "›"; onClicked: page.moveWidget("ai", 1) }
                                MareaButton { text: "×"; onClicked: page.removeWidget("ai") }
                            }
                        }

                        Flow {
                            Layout.fillWidth: true
                            spacing: 6
                            MareaButton { visible: backend.availableModels.length > 0; text: backend.activeRuntime.toUpperCase() + " · " + (backend.activeModel || qsTr("Modelo")); onClicked: backend.cycleModel() }
                            MareaButton { visible: backend.availableModels.length > 0; text: page.win.effortLabel(backend.activeEffort); onClicked: backend.cycleEffort() }
                            MareaButton { text: qsTr("Directo"); highlighted: !page.win.roomMode && page.aiExecMode === "direct"; onClicked: { page.win.roomMode = false; page.aiExecMode = "direct" } }
                            MareaButton { text: qsTr("Sala (%1)").arg(page.win.roomRoleIds.length); highlighted: page.win.roomMode || page.aiExecMode === "room"; onClicked: { page.win.roomMode = true; page.aiExecMode = "room" } }
                            MareaButton { text: "✦ " + qsTr("Orquesta"); highlighted: !page.win.roomMode && page.aiExecMode === "orchestrate"; onClicked: { page.win.roomMode = false; page.aiExecMode = "orchestrate" } }
                            MareaButton { visible: backend.conversation.length > 0 && !backend.working; text: qsTr("Limpiar"); onClicked: backend.clearSession(backend.activeSession.id) }
                            MareaButton { visible: backend.working; text: qsTr("Cancelar"); onClicked: backend.cancelTurn() }
                        }

                        Flow {
                            visible: page.win.roomMode || page.aiExecMode === "orchestrate"
                            Layout.fillWidth: true
                            spacing: 6
                            Repeater {
                                model: backend.roles
                                delegate: MareaButton {
                                    required property var modelData
                                    readonly property int ord: (page.win.roomRoleIds || []).indexOf(modelData.id) + 1
                                    text: (ord > 0 ? ord + ". " : "") + String(modelData.glyph || "✦") + " " + String(modelData.name || "")
                                    highlighted: ord > 0
                                    onClicked: page.win.toggleDesktopRoomRole(modelData.id)
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: Math.max(115, Math.min(230, desktopChatCol.implicitHeight + 20))
                            radius: 14
                            color: page.bentoInner
                            border.color: page.win.line
                            Flickable {
                                id: desktopChatFlick
                                anchors.fill: parent
                                anchors.margins: 10
                                contentHeight: desktopChatCol.implicitHeight
                                contentWidth: width
                                clip: true
                                Connections {
                                    target: backend
                                    function onStateChanged() { Qt.callLater(() => { desktopChatFlick.contentY = Math.max(0, desktopChatFlick.contentHeight - desktopChatFlick.height) }) }
                                    function onStreamingTextChanged() { Qt.callLater(() => { desktopChatFlick.contentY = Math.max(0, desktopChatFlick.contentHeight - desktopChatFlick.height) }) }
                                }
                                Column {
                                    id: desktopChatCol
                                    width: parent.width
                                    spacing: 8
                                    Label {
                                        visible: backend.conversation.length === 0 && !(backend.working && backend.streamingText.length > 0)
                                        width: parent.width; wrapMode: Text.Wrap; textFormat: Text.PlainText
                                        text: qsTr("Sesión lista. En modo Orquesta, Kurove divide el objetivo entre subagentes paralelos y sintetiza la mejor solución.")
                                        color: page.win.softText; font.pixelSize: 11
                                    }
                                    Repeater {
                                        model: backend.conversation
                                        delegate: Rectangle {
                                            required property var modelData
                                            readonly property bool isUser: modelData.role === "user"
                                            width: parent.width; implicitHeight: dMsgCol.implicitHeight + 16; radius: 10
                                            color: isUser ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.14) : page.bentoCard
                                            border.color: page.win.line
                                            ColumnLayout {
                                                id: dMsgCol; anchors.fill: parent; anchors.margins: 8; spacing: 5
                                                Flow {
                                                    Layout.fillWidth: true; spacing: 8
                                                    Label { textFormat: Text.PlainText; text: isUser ? qsTr("Tú") : String(modelData.roleName || "Kurove"); color: theme.foreground; font.pixelSize: 10; font.bold: true }
                                                    MareaButton { visible: !isUser; text: qsTr("Guardar nota"); onClicked: backend.saveNoteDirect("respuesta-" + String(modelData.id || "kurove") + ".md", String(modelData.text || "")) }
                                                }
                                                TextEdit {
                                                    Layout.fillWidth: true; readOnly: true; selectByMouse: true; activeFocusOnTab: false
                                                    textFormat: isUser ? TextEdit.PlainText : TextEdit.RichText; wrapMode: TextEdit.Wrap; color: theme.foreground; font.pixelSize: 12
                                                    text: isUser ? String(modelData.text || "") : MareaFormat.toSafeRichText(modelData.text || "", page.win.accentInk.toString(), page.win.softText.toString(), page.win.surface.toString())
                                                }
                                                CanvasCard {
                                                    visible: Boolean(modelData.canvas); Layout.fillWidth: true; canvasData: modelData.canvas || ({})
                                                    ink: theme.foreground; muted: page.win.softText; rim: page.win.line; fillColor: page.win.surface; tileColor: page.win.surfaceRaised; accentInk: page.win.accentInk; selectedFill: page.win.selectedFill; radiusPx: page.win.cardRadius
                                                    onToggleItem: idx => backend.toggleCanvasItem(String(modelData.id || ""), idx)
                                                    onSaveAsNote: backend.saveNoteDirect(String(modelData.canvas?.title || "lienzo") + ".md", page.win.desktopCanvasMarkdown(modelData.canvas))
                                                }
                                            }
                                        }
                                    }
                                    Rectangle {
                                        objectName: "streamingMessageCard"
                                        visible: backend.working && backend.streamingText.length > 0
                                        width: parent.width; implicitHeight: streamMsgCol.implicitHeight + 16; radius: 10; color: page.bentoCard; border.color: theme.accent
                                        ColumnLayout {
                                            id: streamMsgCol; anchors.fill: parent; anchors.margins: 8; spacing: 4
                                            Label { textFormat: Text.PlainText; text: (backend.streamingRoleName || "Kurove") + " · " + qsTr("Escribiendo…"); color: page.win.accentInk; font.pixelSize: 10; font.bold: true }
                                            TextEdit {
                                                objectName: "streamingTextDisplay"; Layout.fillWidth: true; readOnly: true; selectByMouse: true; activeFocusOnTab: false
                                                textFormat: TextEdit.RichText; wrapMode: TextEdit.Wrap; color: theme.foreground; font.pixelSize: 12
                                                text: MareaFormat.toSafeRichText(backend.streamingText, page.win.accentInk.toString(), page.win.softText.toString(), page.win.surface.toString())
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Composer Bar
                        Rectangle {
                            Layout.fillWidth: true; Layout.preferredHeight: 46; radius: 14; color: page.bentoInner
                            border.color: backend.composerFocused ? theme.accent : page.win.line
                            border.width: backend.composerFocused ? 2 : 1
                            RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 8; spacing: 8
                                Label { textFormat: Text.PlainText; text: "✦"; color: theme.accent; font.pixelSize: 14 }
                                TextField {
                                    id: composer; objectName: "composer"; Layout.fillWidth: true
                                    placeholderText: qsTr("Escribe a %1 (%2)…").arg(String(backend.activeRole.name || "Kurove")).arg(backend.activeRuntime.toUpperCase())
                                    placeholderTextColor: page.win.softText; color: theme.foreground; font.pixelSize: 12; maximumLength: 4000; background: Item {}
                                    onActiveFocusChanged: backend.composerFocused = activeFocus
                                    onAccepted: {
                                        if (!backend.working && text.trim().length > 0) {
                                            const q = text; text = ""
                                            if (page.win.roomMode) backend.sendRoom(q, page.win.roomRoleIds)
                                            else if (page.aiExecMode === "orchestrate") backend.sendOrchestration(q, page.win.roomRoleIds)
                                            else backend.sendMessage(q)
                                            focus = false
                                        }
                                    }
                                }
                                Rectangle {
                                    objectName: "sendButton"; Layout.preferredWidth: 32; Layout.preferredHeight: 32; radius: 16
                                    readonly property bool canSend: !backend.working && composer.text.trim().length > 0
                                    color: canSend ? theme.foreground : page.win.buttonFill
                                    Label { anchors.centerIn: parent; textFormat: Text.PlainText; text: backend.working ? "•••" : "↑"; color: parent.canSend ? theme.background : page.win.softText; font.pixelSize: 13; font.bold: true }
                                    MouseArea {
                                        anchors.fill: parent; cursorShape: parent.canSend ? Qt.PointingHandCursor : Qt.ArrowCursor; enabled: parent.canSend
                                        onClicked: {
                                            const q = composer.text; composer.text = ""
                                            if (page.win.roomMode) backend.sendRoom(q, page.win.roomRoleIds)
                                            else if (page.aiExecMode === "orchestrate") backend.sendOrchestration(q, page.win.roomRoleIds)
                                            else backend.sendMessage(q)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // WIDGET: Carpetas Tray
                Rectangle {
                    visible: page.hasWidget("tray")
                    Layout.fillWidth: true
                    Layout.columnSpan: page.win.wideLayout ? page.widgetSpan("tray") : 1
                    implicitHeight: trayWrapCol.implicitHeight + 22
                    radius: 20
                    color: page.bentoCard
                    border.color: page.win.line
                    ColumnLayout {
                        id: trayWrapCol
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 8
                        RowLayout {
                            Layout.fillWidth: true
                            Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: qsTr("Carpetas Tray"); color: theme.foreground; font.pixelSize: 13; font.bold: true }
                            Flow {
                                visible: page.customizeWidgets
                                spacing: 4
                                MareaButton { text: page.widgetSpan("tray") === 2 ? "1x" : "2x"; onClicked: page.toggleWidgetSpan("tray") }
                                MareaButton { text: "‹"; onClicked: page.moveWidget("tray", -1) }
                                MareaButton { text: "›"; onClicked: page.moveWidget("tray", 1) }
                                MareaButton { text: "×"; onClicked: page.removeWidget("tray") }
                            }
                        }
                        DropTrayShelf {
                            Layout.fillWidth: true
                            trayItems: backend.tray
                            ink: theme.foreground; muted: page.win.softText; rim: page.win.line
                            cardFill: page.bentoInner; buttonFill: page.win.buttonFill; hoverFill: page.win.hoverFill
                            selectedFill: page.win.selectedFill; accentInk: page.win.accentInk; radiusPx: 14
                            onFilesDropped: urls => page.win.handleTrayDropUrls(urls)
                            onPickFileRequested: overviewTrayFileDialog.open()
                            onPasteClipboardRequested: backend.pasteTrayFromClipboard()
                            onAttachItemRequested: item => { if (item && item.path) backend.addSource(item.path) }
                            onAskWithItemRequested: item => {
                                if (item && item.path) backend.addSource(item.path)
                                composer.text = qsTr("Analiza «%1» citando [Fuente: %1]: ").arg(String(item?.name || "archivo"))
                                composer.forceActiveFocus()
                            }
                            onCopyItemRequested: item => backend.copyToClipboard(
                                item && item.kind === "snippet"
                                    ? String(item.preview || item.path || item.name || "")
                                    : String(item?.path || item?.preview || item?.name || "")
                            )
                            onRemoveItemRequested: trayId => backend.removeTrayItem(trayId)
                            onRemoveBatchRequested: ids => backend.removeTrayBatch(ids)
                            onClearRequested: backend.clearTray()
                        }
                    }
                }

                // WIDGET: Reportes y Panorama (Real Activity Chart)
                Rectangle {
                    visible: page.hasWidget("reports")
                    Layout.fillWidth: true
                    Layout.columnSpan: page.win.wideLayout ? page.widgetSpan("reports") : 1
                    implicitHeight: repCol.implicitHeight + 22
                    radius: 20
                    color: page.bentoCard
                    border.color: page.win.line
                    ColumnLayout {
                        id: repCol
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 8
                        RowLayout {
                            Layout.fillWidth: true
                            Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: qsTr("Reportes y panorama"); color: theme.foreground; font.pixelSize: 13; font.bold: true }
                            Flow {
                                visible: page.customizeWidgets
                                spacing: 4
                                MareaButton { text: page.widgetSpan("reports") === 2 ? "1x" : "2x"; onClicked: page.toggleWidgetSpan("reports") }
                                MareaButton { text: "‹"; onClicked: page.moveWidget("reports", -1) }
                                MareaButton { text: "›"; onClicked: page.moveWidget("reports", 1) }
                                MareaButton { text: "×"; onClicked: page.removeWidget("reports") }
                            }
                        }
                        DashboardActivityChart { Layout.fillWidth: true; win: page.win }
                    }
                }

                // WIDGET: Decisiones
                Rectangle {
                    visible: page.hasWidget("decisions")
                    Layout.fillWidth: true
                    Layout.columnSpan: page.win.wideLayout ? page.widgetSpan("decisions") : 1
                    implicitHeight: decSideCol.implicitHeight + 22
                    radius: 20
                    color: page.bentoCard
                    border.color: backend.pendingCount > 0 ? page.win.warm : page.win.line
                    ColumnLayout {
                        id: decSideCol
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 7
                        RowLayout {
                            Layout.fillWidth: true
                            Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: qsTr("Necesita tu decisión"); color: theme.foreground; font.pixelSize: 13; font.bold: true }
                            Flow {
                                visible: page.customizeWidgets
                                spacing: 4
                                MareaButton { text: page.widgetSpan("decisions") === 2 ? "1x" : "2x"; onClicked: page.toggleWidgetSpan("decisions") }
                                MareaButton { text: "‹"; onClicked: page.moveWidget("decisions", -1) }
                                MareaButton { text: "›"; onClicked: page.moveWidget("decisions", 1) }
                                MareaButton { text: "×"; onClicked: page.removeWidget("decisions") }
                            }
                        }
                        Label {
                            textFormat: Text.PlainText; visible: backend.pendingCount === 0; Layout.fillWidth: true; wrapMode: Text.Wrap
                            text: qsTr("No hay acciones esperando aprobación. Las propuestas de los agentes aparecen aquí.")
                            color: page.win.softText; font.pixelSize: 10
                        }
                        Label { textFormat: Text.PlainText; visible: backend.pendingCount > 0; Layout.fillWidth: true; wrapMode: Text.Wrap; text: backend.approvals.length > 0 ? String(backend.approvals[0].title || "") : ""; color: theme.foreground; font.pixelSize: 12; font.bold: true }
                        Flow {
                            visible: backend.pendingCount > 0; Layout.fillWidth: true; spacing: 8
                            MareaButton { objectName: "decisionsApproveButton"; primary: true; text: qsTr("Aprobar y ejecutar"); onClicked: backend.approve() }
                            MareaButton { objectName: "decisionsDismissButton"; text: qsTr("Rechazar"); onClicked: backend.dismissApproval() }
                        }
                    }
                }

                // WIDGET: Roles del espacio
                Rectangle {
                    visible: page.hasWidget("roles")
                    Layout.fillWidth: true
                    Layout.columnSpan: page.win.wideLayout ? page.widgetSpan("roles") : 1
                    implicitHeight: roleSideCol.implicitHeight + 22
                    radius: 20
                    color: page.bentoCard
                    border.color: page.win.line
                    ColumnLayout {
                        id: roleSideCol
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 7
                        RowLayout {
                            Layout.fillWidth: true
                            Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: qsTr("Subagentes activos"); color: theme.foreground; font.pixelSize: 13; font.bold: true }
                            Flow {
                                visible: page.customizeWidgets
                                spacing: 4
                                MareaButton { text: page.widgetSpan("roles") === 2 ? "1x" : "2x"; onClicked: page.toggleWidgetSpan("roles") }
                                MareaButton { text: "‹"; onClicked: page.moveWidget("roles", -1) }
                                MareaButton { text: "›"; onClicked: page.moveWidget("roles", 1) }
                                MareaButton { text: "×"; onClicked: page.removeWidget("roles") }
                            }
                        }
                        Flow {
                            Layout.fillWidth: true
                            spacing: 6
                            Repeater {
                                model: backend.roles
                                delegate: MareaButton {
                                    required property var modelData
                                    text: String(modelData.glyph || "✦") + " " + String(modelData.name || "")
                                    highlighted: backend.activeRole.id === modelData.id
                                    onClicked: backend.setSessionRole(modelData.id)
                                }
                            }
                        }
                    }
                }

                // Optional toggleable widgets (Habits, Pomodoro, Finance, Health, Services)
                Rectangle {
                    visible: page.hasWidget("habits")
                    Layout.fillWidth: true
                    Layout.columnSpan: page.win.wideLayout ? page.widgetSpan("habits") : 1
                    implicitHeight: habWCol.implicitHeight + 22
                    radius: 20; color: page.bentoCard; border.color: page.win.line
                    ColumnLayout {
                        id: habWCol; anchors.fill: parent; anchors.margins: 12; spacing: 8
                        RowLayout {
                            Layout.fillWidth: true
                            Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: qsTr("Hábitos Dot-Tracker"); color: theme.foreground; font.pixelSize: 13; font.bold: true }
                            MareaButton { text: qsTr("Abrir →"); onClicked: page.win.navigate("life") }
                            MareaButton { visible: page.customizeWidgets; text: "×"; onClicked: page.removeWidget("habits") }
                        }
                        Repeater {
                            model: backend.habits.slice(0, 3)
                            delegate: RowLayout {
                                required property var modelData
                                Layout.fillWidth: true
                                Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: String(modelData.name || ""); color: theme.foreground; font.pixelSize: 11; elide: Text.ElideRight }
                                Label { textFormat: Text.PlainText; text: (modelData.daysCompleted || []).length + " d"; color: theme.accent; font.pixelSize: 10; font.bold: true }
                                MareaButton { text: "✓ " + qsTr("Hoy"); onClicked: backend.toggleHabitDay(String(modelData.id || ""), page.todayIso()) }
                            }
                        }
                    }
                }

                Rectangle {
                    visible: page.hasWidget("pomodoro")
                    Layout.fillWidth: true
                    Layout.columnSpan: page.win.wideLayout ? page.widgetSpan("pomodoro") : 1
                    implicitHeight: 96; radius: 20; color: page.heroBg; border.color: page.win.line
                    RowLayout {
                        anchors.fill: parent; anchors.margins: 14; spacing: 10
                        ColumnLayout {
                            Layout.fillWidth: true
                            Label { textFormat: Text.PlainText; text: qsTr("Pomodoro"); color: page.heroFg; font.pixelSize: 13; font.bold: true }
                            Label { textFormat: Text.PlainText; text: qsTr("%1 min hoy").arg(page.todayPomoMinutes); color: page.heroMuted; font.pixelSize: 10 }
                        }
                        MareaButton { primary: true; text: "+ 25m"; onClicked: backend.logPomodoro(25, qsTr("Enfoque")) }
                        MareaButton { text: qsTr("Abrir"); onClicked: page.win.navigate("life") }
                        MareaButton { visible: page.customizeWidgets; text: "×"; onClicked: page.removeWidget("pomodoro") }
                    }
                }

                Rectangle {
                    visible: page.hasWidget("finance")
                    Layout.fillWidth: true
                    Layout.columnSpan: page.win.wideLayout ? page.widgetSpan("finance") : 1
                    implicitHeight: 96; radius: 20; color: page.bentoCard; border.color: page.win.line
                    RowLayout {
                        anchors.fill: parent; anchors.margins: 14; spacing: 10
                        ColumnLayout {
                            Layout.fillWidth: true
                            Label { textFormat: Text.PlainText; text: qsTr("Finanzas y activos"); color: theme.foreground; font.pixelSize: 13; font.bold: true }
                            Label { textFormat: Text.PlainText; text: qsTr("Balance: $%1 · %2 activos").arg(page.netBalance.toFixed(2)).arg(page.finWatchlist.length); color: page.win.softText; font.pixelSize: 10 }
                        }
                        MareaButton { text: qsTr("Gestionar →"); onClicked: { page.win.lifeTab = "finance"; page.win.navigate("life") } }
                        MareaButton { visible: page.customizeWidgets; text: "×"; onClicked: page.removeWidget("finance") }
                    }
                }

                Rectangle {
                    visible: page.hasWidget("health")
                    Layout.fillWidth: true
                    Layout.columnSpan: page.win.wideLayout ? page.widgetSpan("health") : 1
                    implicitHeight: 96; radius: 20; color: page.bentoCard; border.color: page.win.line
                    RowLayout {
                        anchors.fill: parent; anchors.margins: 14; spacing: 10
                        ColumnLayout {
                            Layout.fillWidth: true
                            Label { textFormat: Text.PlainText; text: qsTr("Salud diaria"); color: theme.foreground; font.pixelSize: 13; font.bold: true }
                            Label {
                                textFormat: Text.PlainText
                                text: page.healthEntries.length > 0 ? (Number(page.latestHealth.sleepHours || 0) + "h sueño · " + Number(page.latestHealth.steps || 0) + " pasos") : qsTr("Registra sueño, pasos y pulso")
                                color: page.win.softText; font.pixelSize: 10
                            }
                        }
                        MareaButton { text: qsTr("Registrar →"); onClicked: { page.win.lifeTab = "health"; page.win.navigate("life") } }
                        MareaButton { visible: page.customizeWidgets; text: "×"; onClicked: page.removeWidget("health") }
                    }
                }

                Rectangle {
                    visible: page.hasWidget("music")
                    Layout.fillWidth: true
                    Layout.columnSpan: page.win.wideLayout ? page.widgetSpan("music") : 1
                    implicitHeight: 96; radius: 20; color: page.bentoCard; border.color: page.win.line
                    RowLayout {
                        anchors.fill: parent; anchors.margins: 14; spacing: 10
                        ColumnLayout {
                            Layout.fillWidth: true
                            Label { textFormat: Text.PlainText; text: qsTr("Servicios unificados"); color: theme.foreground; font.pixelSize: 13; font.bold: true }
                            Label { textFormat: Text.PlainText; text: qsTr("Apple · Google · Omarchy · Motores AI"); color: page.win.softText; font.pixelSize: 10; elide: Text.ElideRight; Layout.fillWidth: true }
                        }
                        MareaButton { text: qsTr("Configurar →"); onClicked: page.win.navigate("connectors") }
                        MareaButton { visible: page.customizeWidgets; text: "×"; onClicked: page.removeWidget("music") }
                    }
                }
            }
        }
    }
}
