import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "MareaUtils.js" as Utils

Flickable {
    id: page
    required property var win
    readonly property bool inputFocused: newTodoTxt.activeFocus || newHabTxt.activeFocus
                                        || finTitleInput.activeFocus || finAmtInput.activeFocus
                                        || astSymInput.activeFocus || astAmtInput.activeFocus || astPriceInput.activeFocus
                                        || hlSleepInput.activeFocus || hlStepsInput.activeFocus || hlHrInput.activeFocus

    property string selectedPillar: "personal" // "personal" | "work" | "hobbies"
    property int pomoTotalSec: 25 * 60
    property int pomoRemainSec: 25 * 60
    property bool pomoRunning: false
    property string pomoPhase: qsTr("Enfoque")
    property string finKind: "expense" // "income" | "expense"
    property string finCategory: "General"
    property string healthMood: qsTr("Bien")

    readonly property color cardBg: theme.light ? "#ffffff" : page.win.surface
    readonly property color cardInner: theme.light ? "#f3f4f6" : page.win.surfaceRaised

    function todayIso() {
        const d = new Date()
        const m = d.getMonth() + 1
        const day = d.getDate()
        return d.getFullYear() + "-" + (m < 10 ? "0" : "") + m + "-" + (day < 10 ? "0" : "") + day
    }

    readonly property var recentDays: {
        const out = []
        const now = new Date()
        for (let i = 13; i >= 0; i--) {
            const d = new Date(now.getFullYear(), now.getMonth(), now.getDate() - i)
            const m = d.getMonth() + 1
            const day = d.getDate()
            out.push({
                iso: d.getFullYear() + "-" + (m < 10 ? "0" : "") + m + "-" + (day < 10 ? "0" : "") + day,
                shortDay: Utils.weekdayShortEs(d).slice(0, 1)
            })
        }
        return out
    }

    function pillarColor(p) {
        if (p === "work") return theme.accent
        if (p === "hobbies") return "#2ec4b6"
        return "#4f8cff"
    }

    function pillarLabel(p) {
        if (p === "work") return qsTr("Trabajo / Estudio")
        if (p === "hobbies") return qsTr("Hobbies")
        return qsTr("Personal")
    }

    function todosForPillar(p) {
        const out = []
        for (let i = 0; i < backend.todos.length; i++) {
            const td = backend.todos[i]
            if (String(td.pillar || "personal") === p) out.push(td)
        }
        return out
    }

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
    readonly property real portfolioTotal: {
        let s = 0
        for (let i = 0; i < finWatchlist.length; i++) s += Number(finWatchlist[i].amount || 0) * Number(finWatchlist[i].unitPrice || 0)
        return s
    }
    readonly property var healthEntries: (backend.health && backend.health.entries) ? backend.health.entries : []
    readonly property var latestHealth: healthEntries.length > 0 ? healthEntries[0] : ({ sleepHours: 0, steps: 0, heartRate: 0, mood: qsTr("Sin registro") })
    readonly property var pomoSessions: (backend.pomodoro && backend.pomodoro.sessions) ? backend.pomodoro.sessions : []
    readonly property int todayPomoMinutes: {
        const today = todayIso()
        let m = 0
        for (let i = 0; i < pomoSessions.length; i++)
            if (String(pomoSessions[i].date || "") === today) m += Number(pomoSessions[i].minutes || 0)
        return m
    }

    Timer {
        interval: 1000
        repeat: true
        running: page.pomoRunning
        onTriggered: {
            if (page.pomoRemainSec > 1) {
                page.pomoRemainSec--
            } else {
                page.pomoRunning = false
                const mins = Math.max(1, Math.round(page.pomoTotalSec / 60))
                page.pomoRemainSec = page.pomoTotalSec
                backend.logPomodoro(mins, page.pomoPhase)
                backend.createReminder(0, page.pomoPhase + " (" + mins + "m) completado")
            }
        }
    }

    contentHeight: lifeCol.implicitHeight + 24
    contentWidth: width
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

    ColumnLayout {
        id: lifeCol
        width: page.width
        spacing: 14

        // Sub-navigation Filter Strip (Todo | Tareas y Hábitos | Finanzas | Salud)
        Flow {
            Layout.fillWidth: true
            spacing: 6
            Repeater {
                model: [
                    { id: "all", label: qsTr("Todo") },
                    { id: "tasks", label: qsTr("Tareas y Hábitos") },
                    { id: "finance", label: qsTr("Finanzas y Portafolio") },
                    { id: "health", label: qsTr("Salud y Enfoque") }
                ]
                delegate: MareaButton {
                    required property var modelData
                    text: modelData.label
                    highlighted: page.win.lifeTab === modelData.id
                    onClicked: page.win.lifeTab = modelData.id
                }
            }
        }

        // ROW 1: 3-Pillar Task Summary + Integrated Pomodoro Timer
        GridLayout {
            visible: page.win.lifeTab === "all" || page.win.lifeTab === "tasks" || page.win.lifeTab === "health"
            Layout.fillWidth: true
            columns: page.win.wideLayout ? 2 : 1
            columnSpacing: 14
            rowSpacing: 14

            // LEFT: 3-Pillar Segmented Tasks (Personal | Trabajo / Estudio | Hobbies)
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredWidth: page.win.wideLayout ? Math.round(lifeCol.width * 0.62) : lifeCol.width
                implicitHeight: Math.max(240, tasksCol.implicitHeight + 28)
                radius: 20
                color: page.cardBg
                border.color: page.win.line

                ColumnLayout {
                    id: tasksCol
                    anchors.fill: parent
                    anchors.margins: 16
                    spacing: 10

                    RowLayout {
                        Layout.fillWidth: true
                        Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: qsTr("Tareas por pilar"); color: theme.foreground; font.pixelSize: 15; font.bold: true }
                        MareaButton { text: qsTr("Limpiar hechas"); onClicked: backend.clearDoneTodos() }
                    }

                    // 3 Pillar Cards selector
                    GridLayout {
                        Layout.fillWidth: true
                        columns: page.win.narrowLayout ? 1 : 3
                        columnSpacing: 8
                        rowSpacing: 8
                        Repeater {
                            model: ["personal", "work", "hobbies"]
                            delegate: Rectangle {
                                required property string modelData
                                readonly property bool active: page.selectedPillar === modelData
                                readonly property var plist: page.todosForPillar(modelData)
                                readonly property int openCnt: plist.filter(x => !x.done).length
                                Layout.fillWidth: true
                                height: 58
                                radius: 14
                                color: active ? Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.08) : page.cardInner
                                border.color: active ? page.pillarColor(modelData) : page.win.line
                                border.width: active ? 1.5 : 1
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    spacing: 8
                                    Rectangle { width: 8; height: 28; radius: 4; color: page.pillarColor(modelData) }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 1
                                        Label { textFormat: Text.PlainText; text: page.pillarLabel(modelData); color: theme.foreground; font.pixelSize: 11; font.bold: true; elide: Text.ElideRight; Layout.fillWidth: true }
                                        Label { textFormat: Text.PlainText; text: qsTr("%1 pendientes · %2 total").arg(openCnt).arg(plist.length); color: page.win.softText; font.pixelSize: 9 }
                                    }
                                }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: page.selectedPillar = modelData }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        MareaField {
                            id: newTodoTxt
                            objectName: "lifeNewTodoInput"
                            Layout.fillWidth: true
                            placeholderText: qsTr("Nueva tarea en %1…").arg(page.pillarLabel(page.selectedPillar))
                            onAccepted: {
                                if (text.trim()) {
                                    backend.addTodoWithPillar(text.trim(), page.todayIso(), page.selectedPillar, "normal")
                                    text = ""
                                }
                            }
                        }
                        MareaButton {
                            objectName: "lifeAddTodoBtn"
                            primary: true
                            text: "+ " + qsTr("Añadir")
                            enabled: newTodoTxt.text.trim().length > 0
                            onClicked: {
                                backend.addTodoWithPillar(newTodoTxt.text.trim(), page.todayIso(), page.selectedPillar, "normal")
                                newTodoTxt.text = ""
                            }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Repeater {
                            model: page.todosForPillar(page.selectedPillar).slice(0, 6)
                            delegate: Rectangle {
                                required property var modelData
                                Layout.fillWidth: true
                                height: 36
                                radius: 10
                                color: page.cardInner
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 8
                                    spacing: 8
                                    Rectangle {
                                        width: 16; height: 16; radius: 8
                                        color: modelData.done ? page.pillarColor(page.selectedPillar) : "transparent"
                                        border.color: modelData.done ? page.pillarColor(page.selectedPillar) : page.win.softText
                                        Label { anchors.centerIn: parent; textFormat: Text.PlainText; text: "✓"; color: "#ffffff"; font.pixelSize: 9; visible: Boolean(modelData.done) }
                                    }
                                    Label {
                                        Layout.fillWidth: true
                                        textFormat: Text.PlainText
                                        text: String(modelData.text || "")
                                        color: modelData.done ? page.win.softText : theme.foreground
                                        font.pixelSize: 11
                                        font.strikeout: Boolean(modelData.done)
                                        elide: Text.ElideRight
                                    }
                                    Label { textFormat: Text.PlainText; text: String(modelData.dueDate || ""); color: page.win.softText; font.pixelSize: 9 }
                                    MareaButton { text: "×"; onClicked: backend.deleteTodoItem(String(modelData.id || "")) }
                                }
                                MouseArea { anchors.fill: parent; z: -1; cursorShape: Qt.PointingHandCursor; onClicked: backend.toggleTodoItem(String(modelData.id || "")) }
                            }
                        }
                    }
                }
            }

            // RIGHT: Integrated Pomodoro Focus Timer
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredWidth: page.win.wideLayout ? Math.round(lifeCol.width * 0.35) : lifeCol.width
                implicitHeight: Math.max(240, pomoCol.implicitHeight + 28)
                radius: 20
                color: theme.light ? "#141518" : "#08090c"
                border.color: page.pomoRunning ? theme.accent : page.win.line

                ColumnLayout {
                    id: pomoCol
                    anchors.fill: parent
                    anchors.margins: 16
                    spacing: 10

                    RowLayout {
                        Layout.fillWidth: true
                        Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: qsTr("Pomodoro"); color: "#f5f4f0"; font.pixelSize: 15; font.bold: true }
                        Label { textFormat: Text.PlainText; text: qsTr("%1m hoy").arg(page.todayPomoMinutes); color: theme.accent; font.pixelSize: 11; font.bold: true }
                    }

                    // Circular Countdown Ring
                    Item {
                        Layout.alignment: Qt.AlignHCenter
                        width: 118; height: 118
                        Canvas {
                            anchors.fill: parent
                            property real prog: page.pomoTotalSec > 0 ? (page.pomoRemainSec / page.pomoTotalSec) : 1.0
                            property color ringCol: theme.accent
                            onProgChanged: requestPaint()
                            onPaint: {
                                const ctx = getContext("2d")
                                const cx = width / 2, cy = height / 2
                                ctx.clearRect(0, 0, width, height)
                                ctx.beginPath()
                                ctx.arc(cx, cy, 48, 0, Math.PI * 2, false)
                                ctx.strokeStyle = "rgba(255,255,255,0.14)"
                                ctx.lineWidth = 7
                                ctx.stroke()
                                ctx.beginPath()
                                ctx.arc(cx, cy, 48, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * prog, false)
                                ctx.strokeStyle = ringCol
                                ctx.lineCap = "round"
                                ctx.lineWidth = 7
                                ctx.stroke()
                            }
                        }
                        Column {
                            anchors.centerIn: parent
                            spacing: 1
                            Label {
                                anchors.horizontalCenter: parent.horizontalCenter
                                textFormat: Text.PlainText
                                text: {
                                    const m = Math.floor(page.pomoRemainSec / 60)
                                    const s = page.pomoRemainSec % 60
                                    return (m < 10 ? "0" : "") + m + ":" + (s < 10 ? "0" : "") + s
                                }
                                color: "#ffffff"
                                font.pixelSize: 22
                                font.bold: true
                            }
                            Label {
                                anchors.horizontalCenter: parent.horizontalCenter
                                textFormat: Text.PlainText
                                text: page.pomoPhase
                                color: "#a1a6b0"
                                font.pixelSize: 9
                            }
                        }
                    }

                    Flow {
                        Layout.alignment: Qt.AlignHCenter
                        spacing: 6
                        MareaButton { text: "25m"; onClicked: { page.pomoRunning = false; page.pomoTotalSec = 1500; page.pomoRemainSec = 1500; page.pomoPhase = qsTr("Enfoque") } }
                        MareaButton { text: "5m"; onClicked: { page.pomoRunning = false; page.pomoTotalSec = 300; page.pomoRemainSec = 300; page.pomoPhase = qsTr("Pausa") } }
                        MareaButton { text: "15m"; onClicked: { page.pomoRunning = false; page.pomoTotalSec = 900; page.pomoRemainSec = 900; page.pomoPhase = qsTr("Repaso") } }
                    }

                    RowLayout {
                        Layout.alignment: Qt.AlignHCenter
                        spacing: 8
                        MareaButton {
                            objectName: "pomoToggleBtn"
                            primary: true
                            text: page.pomoRunning ? qsTr("Pausar") : qsTr("Iniciar")
                            onClicked: page.pomoRunning = !page.pomoRunning
                        }
                        MareaButton {
                            objectName: "pomoLogBtn"
                            text: qsTr("+ Registrar")
                            onClicked: backend.logPomodoro(Math.max(1, Math.round(page.pomoTotalSec / 60)), page.pomoPhase)
                        }
                    }
                }
            }
        }

        // ROW 2: Colored Dot-Tracker Habits Matrix (14-day grid per habit)
        Rectangle {
            visible: page.win.lifeTab === "all" || page.win.lifeTab === "tasks"
            Layout.fillWidth: true
            implicitHeight: habCol.implicitHeight + 28
            radius: 20
            color: page.cardBg
            border.color: page.win.line

            ColumnLayout {
                id: habCol
                anchors.fill: parent
                anchors.margins: 16
                spacing: 10

                GridLayout {
                    Layout.fillWidth: true
                    columns: page.win.wideLayout ? 2 : 1
                    columnSpacing: 10
                    rowSpacing: 8
                    Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: qsTr("Hábitos y constancia (Dot Tracker 14 días)"); color: theme.foreground; font.pixelSize: 15; font.bold: true }
                    RowLayout {
                        spacing: 6
                        MareaField { id: newHabTxt; objectName: "newHabitInput"; Layout.preferredWidth: 190; placeholderText: qsTr("Nuevo hábito…") }
                        MareaButton {
                            objectName: "addHabitBtn"
                            primary: true
                            text: "+ " + qsTr("Hábito")
                            enabled: newHabTxt.text.trim().length > 0
                            onClicked: {
                                backend.addHabit(newHabTxt.text.trim(), page.selectedPillar, page.pillarColor(page.selectedPillar))
                                newHabTxt.text = ""
                            }
                        }
                    }
                }

                Repeater {
                    model: backend.habits
                    delegate: Rectangle {
                        id: habRowCard
                        required property var modelData
                        readonly property var completedSet: {
                            const s = {}
                            const arr = modelData.daysCompleted || []
                            for (let i = 0; i < arr.length; i++) s[String(arr[i])] = true
                            return s
                        }
                        Layout.fillWidth: true
                        implicitHeight: habInnerRow.implicitHeight + 16
                        radius: 14
                        color: page.cardInner
                        RowLayout {
                            id: habInnerRow
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 12
                            ColumnLayout {
                                Layout.preferredWidth: 160
                                spacing: 1
                                Label { textFormat: Text.PlainText; text: String(habRowCard.modelData.name || ""); color: theme.foreground; font.pixelSize: 12; font.bold: true; elide: Text.ElideRight; Layout.fillWidth: true }
                                Label { textFormat: Text.PlainText; text: qsTr("%1 días marcados").arg((habRowCard.modelData.daysCompleted || []).length); color: page.win.softText; font.pixelSize: 9 }
                            }
                            Flow {
                                Layout.fillWidth: true
                                spacing: 6
                                Repeater {
                                    model: page.recentDays
                                    delegate: Rectangle {
                                        required property var modelData
                                        readonly property bool doneDay: Boolean(habRowCard.completedSet[modelData.iso])
                                        width: 22; height: 22; radius: 11
                                        color: doneDay ? String(habRowCard.modelData.color || theme.accent) : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.08)
                                        border.color: doneDay ? "transparent" : page.win.line
                                        Label { anchors.centerIn: parent; textFormat: Text.PlainText; text: modelData.shortDay; color: doneDay ? "#ffffff" : page.win.softText; font.pixelSize: 8; font.bold: doneDay }
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: backend.toggleHabitDay(String(habRowCard.modelData.id || ""), modelData.iso)
                                        }
                                    }
                                }
                            }
                            MareaButton { text: "×"; onClicked: backend.deleteHabit(String(habRowCard.modelData.id || "")) }
                        }
                    }
                }
            }
        }

        // ROW 3: Finanzas Locales + Salud Diaria
        GridLayout {
            visible: page.win.lifeTab === "all" || page.win.lifeTab === "finance" || page.win.lifeTab === "health"
            Layout.fillWidth: true
            columns: page.win.wideLayout && page.win.lifeTab === "all" ? 2 : 1
            columnSpacing: 14
            rowSpacing: 14

            // FINANZAS MODULE
            Rectangle {
                visible: page.win.lifeTab === "all" || page.win.lifeTab === "finance"
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                implicitHeight: finCol.implicitHeight + 28
                radius: 20
                color: page.cardBg
                border.color: page.win.line
                ColumnLayout {
                    id: finCol
                    anchors.fill: parent
                    anchors.margins: 16
                    spacing: 12
                    RowLayout {
                        Layout.fillWidth: true
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            Label { textFormat: Text.PlainText; text: qsTr("Finanzas y portafolio local"); color: theme.foreground; font.pixelSize: 15; font.bold: true }
                            Label { textFormat: Text.PlainText; text: qsTr("Flujo mensual, categorías y seguimiento de activos"); color: page.win.softText; font.pixelSize: 10 }
                        }
                        Rectangle {
                            width: balBadgeLbl.implicitWidth + 16; height: 28; radius: 14
                            color: (page.totalIncome - page.totalExpense) >= 0 ? Qt.rgba(page.win.green.r, page.win.green.g, page.win.green.b, 0.14) : Qt.rgba(page.win.red.r, page.win.red.g, page.win.red.b, 0.14)
                            Label {
                                id: balBadgeLbl; anchors.centerIn: parent; textFormat: Text.PlainText
                                text: qsTr("Balance: $%1").arg((page.totalIncome - page.totalExpense).toFixed(2))
                                color: (page.totalIncome - page.totalExpense) >= 0 ? page.win.green : page.win.red
                                font.pixelSize: 11; font.bold: true
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Rectangle {
                            Layout.fillWidth: true; height: 54; radius: 12; color: page.cardInner
                            Column { anchors.centerIn: parent; Label { textFormat: Text.PlainText; text: qsTr("Ingresos"); color: page.win.softText; font.pixelSize: 9 } Label { textFormat: Text.PlainText; text: "+$" + page.totalIncome.toFixed(2); color: page.win.green; font.pixelSize: 14; font.bold: true } }
                        }
                        Rectangle {
                            Layout.fillWidth: true; height: 54; radius: 12; color: page.cardInner
                            Column { anchors.centerIn: parent; Label { textFormat: Text.PlainText; text: qsTr("Gastos"); color: page.win.softText; font.pixelSize: 9 } Label { textFormat: Text.PlainText; text: "-$" + page.totalExpense.toFixed(2); color: page.win.red; font.pixelSize: 14; font.bold: true } }
                        }
                        Rectangle {
                            Layout.fillWidth: true; height: 54; radius: 12; color: page.cardInner
                            Column { anchors.centerIn: parent; Label { textFormat: Text.PlainText; text: qsTr("Activos / Cripto"); color: page.win.softText; font.pixelSize: 9 } Label { textFormat: Text.PlainText; text: "$" + page.portfolioTotal.toFixed(2); color: theme.foreground; font.pixelSize: 14; font.bold: true } }
                        }
                    }

                    // Cashflow ratio visual bar
                    Rectangle {
                        Layout.fillWidth: true; height: 8; radius: 4; color: page.cardInner
                        readonly property real totalFlow: Math.max(1, page.totalIncome + page.totalExpense)
                        Row {
                            anchors.fill: parent
                            Rectangle {
                                width: parent.width * (page.totalIncome / parent.parent.totalFlow)
                                height: parent.height; radius: 4; color: page.win.green
                            }
                            Rectangle {
                                width: parent.width * (page.totalExpense / parent.parent.totalFlow)
                                height: parent.height; radius: 4; color: page.win.red
                            }
                        }
                    }

                    // Clean 2-row Transaction Form with Categories
                    Flow {
                        Layout.fillWidth: true; spacing: 6
                        MareaButton { text: qsTr("Gasto"); highlighted: page.finKind === "expense"; onClicked: page.finKind = "expense" }
                        MareaButton { text: qsTr("Ingreso"); highlighted: page.finKind === "income"; onClicked: page.finKind = "income" }
                        Repeater {
                            model: ["General", "Vivienda", "Comida", "Trabajo", "Suscripciones", "Inversión"]
                            delegate: MareaButton {
                                required property string modelData
                                text: modelData
                                highlighted: page.finCategory === modelData
                                onClicked: page.finCategory = modelData
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true; spacing: 8
                        MareaField { id: finTitleInput; objectName: "finTitleInput"; Layout.fillWidth: true; placeholderText: qsTr("Concepto (ej. Supermercado, Nómina)…") }
                        MareaField { id: finAmtInput; objectName: "finAmtInput"; Layout.preferredWidth: 100; placeholderText: "0.00" }
                        MareaButton {
                            objectName: "addFinanceBtn"; primary: true; text: qsTr("Registrar")
                            enabled: finTitleInput.text.trim().length > 0 && Number(finAmtInput.text) > 0
                            onClicked: {
                                backend.addFinanceEntry(page.finKind, finTitleInput.text.trim(), Number(finAmtInput.text), page.finCategory, page.todayIso())
                                finTitleInput.text = ""; finAmtInput.text = ""
                            }
                        }
                    }

                    // Clean Asset / Crypto Watchlist Form
                    RowLayout {
                        Layout.fillWidth: true; spacing: 8
                        MareaField { id: astSymInput; Layout.preferredWidth: 84; placeholderText: "BTC" }
                        MareaField { id: astAmtInput; Layout.fillWidth: true; placeholderText: qsTr("Cantidad") }
                        MareaField { id: astPriceInput; Layout.fillWidth: true; placeholderText: qsTr("Precio USD") }
                        MareaButton {
                            text: "+ " + qsTr("Activo")
                            enabled: astSymInput.text.trim().length > 0
                            onClicked: {
                                backend.upsertFinanceAsset(astSymInput.text.trim(), astSymInput.text.trim(), Number(astAmtInput.text || 0), Number(astPriceInput.text || 0))
                                astSymInput.text = ""; astAmtInput.text = ""; astPriceInput.text = ""
                            }
                        }
                    }

                    // Assets List
                    ColumnLayout {
                        visible: page.finWatchlist.length > 0
                        Layout.fillWidth: true; spacing: 4
                        Label { textFormat: Text.PlainText; text: qsTr("Portafolio / Activos"); color: page.win.softText; font.pixelSize: 10; font.bold: true }
                        Repeater {
                            model: page.finWatchlist
                            delegate: Rectangle {
                                required property var modelData
                                Layout.fillWidth: true; height: 32; radius: 8; color: page.cardInner
                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 6; spacing: 8
                                    Label { textFormat: Text.PlainText; text: String(modelData.symbol || ""); color: theme.accent; font.pixelSize: 11; font.bold: true }
                                    Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: Number(modelData.amount || 0) + " × $" + Number(modelData.unitPrice || 0).toFixed(2); color: page.win.softText; font.pixelSize: 10 }
                                    Label { textFormat: Text.PlainText; text: "$" + (Number(modelData.amount || 0) * Number(modelData.unitPrice || 0)).toFixed(2); color: theme.foreground; font.pixelSize: 11; font.bold: true }
                                    MareaButton { text: "×"; onClicked: backend.deleteFinanceAsset(String(modelData.id || "")) }
                                }
                            }
                        }
                    }

                    // Recent Entries List
                    ColumnLayout {
                        visible: page.finEntries.length > 0
                        Layout.fillWidth: true; spacing: 4
                        Label { textFormat: Text.PlainText; text: qsTr("Movimientos recientes"); color: page.win.softText; font.pixelSize: 10; font.bold: true }
                        Repeater {
                            model: page.finEntries.slice(0, 8)
                            delegate: Rectangle {
                                required property var modelData
                                Layout.fillWidth: true; height: 34; radius: 8; color: page.cardInner
                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 6; spacing: 8
                                    Label { textFormat: Text.PlainText; text: String(modelData.category || "General"); color: page.win.accentInk; font.pixelSize: 9; font.bold: true }
                                    Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: String(modelData.title || ""); color: theme.foreground; font.pixelSize: 11; elide: Text.ElideRight }
                                    Label { textFormat: Text.PlainText; text: String(modelData.date || ""); color: page.win.softText; font.pixelSize: 9 }
                                    Label { textFormat: Text.PlainText; text: (modelData.kind === "income" ? "+$" : "-$") + Number(modelData.amount || 0).toFixed(2); color: modelData.kind === "income" ? page.win.green : page.win.red; font.pixelSize: 11; font.bold: true }
                                    MareaButton { text: "×"; onClicked: backend.deleteFinanceEntry(String(modelData.id || "")) }
                                }
                            }
                        }
                    }
                }
            }

            // SALUD MODULE
            Rectangle {
                visible: page.win.lifeTab === "all" || page.win.lifeTab === "health"
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                implicitHeight: hlCol.implicitHeight + 28
                radius: 20
                color: page.cardBg
                border.color: page.win.line
                ColumnLayout {
                    id: hlCol
                    anchors.fill: parent
                    anchors.margins: 16
                    spacing: 12
                    RowLayout {
                        Layout.fillWidth: true
                        Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: qsTr("Salud y bienestar diario"); color: theme.foreground; font.pixelSize: 15; font.bold: true }
                        Label { textFormat: Text.PlainText; text: String(page.latestHealth.mood || ""); color: page.win.accentInk; font.pixelSize: 11; font.bold: true }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Rectangle {
                            Layout.fillWidth: true; height: 56; radius: 12; color: page.cardInner
                            Column { anchors.centerIn: parent; Label { textFormat: Text.PlainText; text: qsTr("Sueño"); color: page.win.softText; font.pixelSize: 9 } Label { textFormat: Text.PlainText; text: Number(page.latestHealth.sleepHours || 0) + " h"; color: theme.foreground; font.pixelSize: 15; font.bold: true } }
                        }
                        Rectangle {
                            Layout.fillWidth: true; height: 56; radius: 12; color: page.cardInner
                            Column { anchors.centerIn: parent; Label { textFormat: Text.PlainText; text: qsTr("Pasos"); color: page.win.softText; font.pixelSize: 9 } Label { textFormat: Text.PlainText; text: String(page.latestHealth.steps || 0); color: theme.foreground; font.pixelSize: 15; font.bold: true } }
                        }
                        Rectangle {
                            Layout.fillWidth: true; height: 56; radius: 12; color: page.cardInner
                            Column { anchors.centerIn: parent; Label { textFormat: Text.PlainText; text: qsTr("Pulso"); color: page.win.softText; font.pixelSize: 9 } Label { textFormat: Text.PlainText; text: Number(page.latestHealth.heartRate || 0) + " lpm"; color: page.win.accentInk; font.pixelSize: 15; font.bold: true } }
                        }
                    }
                    Flow {
                        Layout.fillWidth: true; spacing: 6
                        Repeater {
                            model: [qsTr("Excelente"), qsTr("Bien"), qsTr("Cansado"), qsTr("Estresado")]
                            delegate: MareaButton {
                                required property string modelData
                                text: modelData
                                highlighted: page.healthMood === modelData
                                onClicked: page.healthMood = modelData
                            }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true; spacing: 8
                        MareaField { id: hlSleepInput; objectName: "hlSleepInput"; Layout.fillWidth: true; placeholderText: qsTr("Sueño (h)") }
                        MareaField { id: hlStepsInput; objectName: "hlStepsInput"; Layout.fillWidth: true; placeholderText: qsTr("Pasos") }
                        MareaField { id: hlHrInput; objectName: "hlHrInput"; Layout.fillWidth: true; placeholderText: qsTr("BPM") }
                        MareaButton {
                            objectName: "logHealthBtn"; primary: true; text: qsTr("Guardar salud")
                            onClicked: {
                                backend.logHealthDay(page.todayIso(), Number(hlSleepInput.text || 7.5), Number(hlStepsInput.text || 6000), Number(hlHrInput.text || 68), page.healthMood)
                                hlSleepInput.text = ""; hlStepsInput.text = ""; hlHrInput.text = ""
                            }
                        }
                    }
                    ColumnLayout {
                        visible: page.healthEntries.length > 0
                        Layout.fillWidth: true; spacing: 4
                        Label { textFormat: Text.PlainText; text: qsTr("Últimos registros"); color: page.win.softText; font.pixelSize: 10; font.bold: true }
                        Repeater {
                            model: page.healthEntries.slice(0, 5)
                            delegate: Rectangle {
                                required property var modelData
                                Layout.fillWidth: true; height: 30; radius: 8; color: page.cardInner
                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 8
                                    Label { textFormat: Text.PlainText; text: String(modelData.date || ""); color: page.win.softText; font.pixelSize: 9; font.bold: true }
                                    Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: Number(modelData.sleepHours || 0) + "h sueño · " + Number(modelData.steps || 0) + " pasos · " + Number(modelData.heartRate || 0) + " lpm"; color: theme.foreground; font.pixelSize: 10 }
                                    Label { textFormat: Text.PlainText; text: String(modelData.mood || ""); color: page.win.accentInk; font.pixelSize: 9 }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
