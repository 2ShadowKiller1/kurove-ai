import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "MareaUtils.js" as Utils

Flickable {
    id: page
    required property var win
    readonly property bool inputFocused: newEvTitle.activeFocus || newEvTime.activeFocus || newEvLoc.activeFocus || newTodoInput.activeFocus || newRemInput.activeFocus

    property string viewMode: "month" // "month" | "timeline"
    property string ecoFilter: "all" // "all" | "apple" | "google" | "local" | "todos"
    property date anchorDate: new Date()
    property string selectedIso: formatIso(new Date())
    property string createMode: "event" // "event" | "todo" | "reminder"
    property string newEvCat: "work" // "personal" | "work" | "hobbies"
    property string catFilter: "all" // "all" | "personal" | "work" | "hobbies"
    property int newRemMinutes: 15
    property string undoNotice: ""
    property var lastMoveUndo: null

    function categoryColor(cat) {
        const c = String(cat || "work").toLowerCase()
        if (c === "personal") return "#4f8cff"
        if (c === "hobbies") return "#2ec4b6"
        return theme.accent
    }

    function formatIso(d) {
        const y = d.getFullYear()
        const m = d.getMonth() + 1
        const day = d.getDate()
        return y + "-" + (m < 10 ? "0" : "") + m + "-" + (day < 10 ? "0" : "") + day
    }

    function shiftMonth(delta) {
        anchorDate = new Date(anchorDate.getFullYear(), anchorDate.getMonth() + delta, 1)
    }

    function shiftSelectedDay(delta) {
        const parts = selectedIso.split("-")
        if (parts.length !== 3) return
        const d = new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]) + delta)
        selectedIso = formatIso(d)
        anchorDate = new Date(d.getFullYear(), d.getMonth(), 1)
    }

    readonly property var allCalEvents: {
        const cal = backend.connectors.calendar || ({})
        return cal.events || []
    }

    readonly property var monthCells: {
        const year = anchorDate.getFullYear()
        const month = anchorDate.getMonth()
        const firstDay = new Date(year, month, 1)
        const mondayIndex = (firstDay.getDay() + 6) % 7 // Mon=0..Sun=6
        const start = new Date(year, month, 1 - mondayIndex)
        const todayIso = formatIso(new Date())
        const cells = []
        for (let i = 0; i < 42; i++) {
            const d = new Date(start.getFullYear(), start.getMonth(), start.getDate() + i)
            const iso = formatIso(d)
            const evs = []
            for (let j = 0; j < allCalEvents.length; j++) {
                const ev = allCalEvents[j]
                if (String(ev.date || "") === iso && (catFilter === "all" || String(ev.category || "work") === catFilter))
                    evs.push(ev)
            }
            const tlist = []
            for (let k = 0; k < backend.todos.length; k++) {
                const td = backend.todos[k]
                if (String(td.dueDate || "") === iso && (catFilter === "all" || String(td.pillar || "personal") === catFilter))
                    tlist.push(td)
            }
            cells.push({
                iso: iso,
                dayNum: d.getDate(),
                inMonth: d.getMonth() === month,
                isToday: iso === todayIso,
                events: evs,
                todos: tlist
            })
        }
        return cells
    }

    readonly property var dayStrip: {
        const parts = selectedIso.split("-")
        const base = parts.length === 3 ? new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2])) : new Date()
        const todayIso = formatIso(new Date())
        const out = []
        for (let delta = -2; delta <= 2; delta++) {
            const d = new Date(base.getFullYear(), base.getMonth(), base.getDate() + delta)
            const iso = formatIso(d)
            out.push({
                iso: iso,
                dayNum: d.getDate(),
                weekday: Utils.weekdayShortEs(d),
                isSelected: iso === selectedIso,
                isToday: iso === todayIso
            })
        }
        return out
    }

    readonly property var selectedDayEvents: {
        const out = []
        for (let i = 0; i < allCalEvents.length; i++) {
            const ev = allCalEvents[i]
            if (String(ev.date || "") === selectedIso) out.push(ev)
        }
        return out
    }

    readonly property var selectedDayTodos: {
        const out = []
        for (let i = 0; i < backend.todos.length; i++) {
            const td = backend.todos[i]
            if (String(td.dueDate || "") === selectedIso || (!td.dueDate && selectedIso === formatIso(new Date())))
                out.push(td)
        }
        return out
    }

    readonly property var timelineLanes: {
        const hoursStart = 8
        const lanes = [
            { title: qsTr("Eventos sincronizados"), sub: backend.activeEcosystem.toUpperCase(), items: [] },
            { title: qsTr("Pendientes del día"), sub: qsTr("%1 tarea(s)").arg(selectedDayTodos.length), items: [] },
            { title: qsTr("Recordatorios sistema"), sub: qsTr("%1 activo(s)").arg(backend.reminders.length), items: [] },
            { title: qsTr("Rutinas programadas"), sub: qsTr("%1 rutina(s)").arg(backend.routines.length), items: [] }
        ]
        for (let i = 0; i < selectedDayEvents.length; i++) {
            const ev = selectedDayEvents[i]
            const hm = String(ev.time || "09:00").split(":")
            const h = hm.length === 2 ? Number(hm[0]) + Number(hm[1]) / 60.0 : 9.0
            lanes[0].items.push({ id: ev.id, kind: "event", title: String(ev.title || ""), hour: Math.max(hoursStart, Math.min(19.5, h)), duration: Math.max(0.75, (Number(ev.durationMin || 60) / 60.0)), timeText: String(ev.time || "Todo el día"), dark: true, evObj: ev })
        }
        for (let i = 0; i < selectedDayTodos.length; i++) {
            const td = selectedDayTodos[i]
            lanes[1].items.push({ id: td.id, kind: "todo", title: String(td.text || ""), hour: 9 + (i * 1.6) % 9, duration: 1.5, timeText: td.priority === "high" ? qsTr("Prioridad") : qsTr("Hoy"), dark: !td.done })
        }
        for (let i = 0; i < backend.reminders.length; i++) {
            const rm = backend.reminders[i]
            lanes[2].items.push({ id: "rem-" + i, kind: "reminder", title: String(rm.label || qsTr("Recordatorio")), hour: 10 + (i * 2) % 8, duration: 1.2, timeText: String(rm.atTime || rm.remaining || ""), dark: false })
        }
        for (let i = 0; i < backend.routines.length; i++) {
            const rt = backend.routines[i]
            lanes[3].items.push({ id: rt.id, kind: "routine", title: String(rt.name || ""), hour: 14 + (i * 1.5) % 5, duration: 1.4, timeText: String(rt.scheduleValue || rt.scheduleKind || "Manual"), dark: Boolean(rt.enabled) })
        }
        return lanes
    }

    contentHeight: calMainCol.implicitHeight + 16
    contentWidth: width
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

    ColumnLayout {
        id: calMainCol
        width: page.width
        spacing: 14

        // Top Planner Strip matching Talmo Planner (Day pills + Ecosystem filters + View Toggle + Sync)
        GridLayout {
            Layout.fillWidth: true
            columns: page.win.wideLayout ? 2 : 1
            columnSpacing: 12
            rowSpacing: 8

            // Day Pill Strip (< Lun 15 ... Vie 19 >)
            Rectangle {
                Layout.fillWidth: !page.win.wideLayout
                implicitWidth: dayStripRow.implicitWidth + 12
                height: 44
                radius: 22
                color: page.win.surface
                border.color: page.win.line
                Row {
                    id: dayStripRow
                    anchors.centerIn: parent
                    spacing: 4
                    MareaButton { text: "‹"; onClicked: page.shiftSelectedDay(-1) }
                    Repeater {
                        model: page.dayStrip
                        delegate: Rectangle {
                            required property var modelData
                            width: 58
                            height: 34
                            radius: 17
                            color: modelData.isSelected ? theme.foreground : "transparent"
                            Column {
                                anchors.centerIn: parent
                                Label {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    textFormat: Text.PlainText
                                    text: modelData.weekday
                                    color: modelData.isSelected ? theme.background : page.win.softText
                                    font.pixelSize: 9
                                }
                                Label {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    textFormat: Text.PlainText
                                    text: modelData.isToday ? (modelData.dayNum + " ·") : String(modelData.dayNum)
                                    color: modelData.isSelected ? theme.background : theme.foreground
                                    font.pixelSize: 10
                                    font.bold: true
                                }
                            }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: page.selectedIso = modelData.iso }
                        }
                    }
                    MareaButton { text: "›"; onClicked: page.shiftSelectedDay(1) }
                }
            }

            Flow {
                Layout.fillWidth: true
                Layout.alignment: page.win.wideLayout ? Qt.AlignRight | Qt.AlignVCenter : Qt.AlignLeft
                spacing: 6
                MareaButton { text: qsTr("Todo"); highlighted: page.catFilter === "all"; onClicked: page.catFilter = "all" }
                MareaButton { text: qsTr("Personal"); highlighted: page.catFilter === "personal"; onClicked: page.catFilter = "personal" }
                MareaButton { text: qsTr("Trabajo"); highlighted: page.catFilter === "work"; onClicked: page.catFilter = "work" }
                MareaButton { text: qsTr("Hobbies"); highlighted: page.catFilter === "hobbies"; onClicked: page.catFilter = "hobbies" }
                MareaButton { objectName: "calViewMonthBtn"; text: qsTr("Mes"); highlighted: page.viewMode === "month"; onClicked: page.viewMode = "month" }
                MareaButton { objectName: "calViewTimelineBtn"; text: qsTr("Línea de tiempo"); highlighted: page.viewMode === "timeline"; onClicked: page.viewMode = "timeline" }
                MareaButton { text: qsTr("Hoy"); onClicked: { page.selectedIso = page.formatIso(new Date()); page.anchorDate = new Date() } }
                MareaButton { text: qsTr("Sincronizar"); primary: true; onClicked: backend.syncCalendar() }
            }
        }

        // Main Split: Left Calendar/Timeline (68%) + Right Side Panel "Ventana lateral" (32%)
        GridLayout {
            Layout.fillWidth: true
            columns: page.win.wideLayout ? 2 : 1
            columnSpacing: 14
            rowSpacing: 14

            // LEFT PANEL: Literal Monthly Grid OR Hourly Timeline
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredWidth: page.win.wideLayout ? Math.round(calMainCol.width * 0.67) : calMainCol.width
                Layout.alignment: Qt.AlignTop
                implicitHeight: leftCalCol.implicitHeight + 24
                radius: 18
                color: page.win.surface
                border.color: page.win.line
                border.width: 1

                ColumnLayout {
                    id: leftCalCol
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 10

                    RowLayout {
                        Layout.fillWidth: true
                        Label {
                            textFormat: Text.PlainText
                            Layout.fillWidth: true
                            text: Utils.monthYearEs(page.anchorDate)
                            color: theme.foreground
                            font.pixelSize: 16
                            font.weight: Font.Bold
                        }
                        MareaButton { text: "‹ " + qsTr("Mes"); visible: page.viewMode === "month"; onClicked: page.shiftMonth(-1) }
                        MareaButton { text: qsTr("Mes") + " ›"; visible: page.viewMode === "month"; onClicked: page.shiftMonth(1) }
                    }

                    // LITERAL MONTHLY CALENDAR GRID (with Drag-and-Drop onto any day!)
                    ColumnLayout {
                        visible: page.viewMode === "month"
                        Layout.fillWidth: true
                        spacing: 6

                        GridLayout {
                            Layout.fillWidth: true
                            columns: 7
                            columnSpacing: 6
                            Repeater {
                                model: [qsTr("Lun"), qsTr("Mar"), qsTr("Mié"), qsTr("Jue"), qsTr("Vie"), qsTr("Sáb"), qsTr("Dom")]
                                delegate: Label {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    textFormat: Text.PlainText
                                    text: modelData
                                    color: page.win.softText
                                    font.pixelSize: 10
                                    font.bold: true
                                }
                            }
                        }

                        GridLayout {
                            Layout.fillWidth: true
                            columns: 7
                            columnSpacing: 6
                            rowSpacing: 6
                            Repeater {
                                model: page.monthCells
                                delegate: Rectangle {
                                    id: dayCell
                                    required property var modelData
                                    readonly property bool selected: modelData.iso === page.selectedIso
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: page.win.narrowLayout ? 60 : 78
                                    radius: 12
                                    color: dayDrop.containsDrag ? page.win.selectedFill
                                         : selected ? theme.foreground
                                         : modelData.inMonth ? (theme.light ? "#ffffff" : page.win.surfaceAlt) : page.win.surfaceRaised
                                    border.color: dayDrop.containsDrag ? theme.accent : (modelData.isToday ? theme.accent : page.win.line)
                                    border.width: (modelData.isToday || dayDrop.containsDrag) ? 2 : 1
                                    opacity: modelData.inMonth ? 1.0 : 0.55

                                    DropArea {
                                        id: dayDrop
                                        anchors.fill: parent
                                        onDropped: drop => {
                                            if (drop.source && drop.source.calDragKind === "todo" && drop.source.calDragId) {
                                                backend.setTodoDueDate(String(drop.source.calDragId), dayCell.modelData.iso)
                                                page.selectedIso = dayCell.modelData.iso
                                                page.undoNotice = qsTr("Pendiente movido al %1").arg(dayCell.modelData.iso)
                                                drop.acceptProposedAction()
                                            } else if (drop.source && drop.source.calDragKind === "event" && drop.source.calDragId) {
                                                backend.moveCalendarEvent(String(drop.source.calDragId), dayCell.modelData.iso, String(drop.source.calDragTime || ""))
                                                page.selectedIso = dayCell.modelData.iso
                                                page.undoNotice = qsTr("Evento movido al %1").arg(dayCell.modelData.iso)
                                                drop.acceptProposedAction()
                                            } else if (drop.hasText && drop.text.trim()) {
                                                backend.addCalendarEvent(drop.text.trim(), dayCell.modelData.iso, "09:00", 60, "")
                                                page.selectedIso = dayCell.modelData.iso
                                                drop.acceptProposedAction()
                                            }
                                        }
                                    }

                                    ColumnLayout {
                                        anchors.fill: parent
                                        anchors.margins: 6
                                        spacing: 3
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Label {
                                                textFormat: Text.PlainText
                                                text: String(dayCell.modelData.dayNum)
                                                color: dayCell.selected ? theme.background : theme.foreground
                                                font.pixelSize: 11
                                                font.bold: dayCell.selected || dayCell.modelData.isToday
                                            }
                                            Item { Layout.fillWidth: true }
                                            Rectangle {
                                                visible: (dayCell.modelData.events.length + dayCell.modelData.todos.length) > 0
                                                width: 6; height: 6; radius: 3
                                                color: dayCell.selected ? theme.accent : theme.accent
                                            }
                                        }
                                        Repeater {
                                            model: dayCell.modelData.events.slice(0, 2)
                                            delegate: Rectangle {
                                                required property var modelData
                                                Layout.fillWidth: true
                                                height: 15
                                                radius: 4
                                                color: dayCell.selected ? Qt.rgba(theme.background.r, theme.background.g, theme.background.b, 0.18) : page.win.surfaceRaised
                                                Row {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 4
                                                    anchors.rightMargin: 4
                                                    spacing: 4
                                                    Rectangle {
                                                        width: 4; height: 9; radius: 2
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        color: page.categoryColor(modelData.category)
                                                    }
                                                    Label {
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        width: parent.width - 10
                                                        textFormat: Text.PlainText
                                                        text: String(modelData.title || "")
                                                        color: dayCell.selected ? theme.background : theme.foreground
                                                        font.pixelSize: 8
                                                        elide: Text.ElideRight
                                                    }
                                                }
                                            }
                                        }
                                        Label {
                                            visible: dayCell.modelData.todos.length > 0
                                            textFormat: Text.PlainText
                                            text: "+" + dayCell.modelData.todos.length + " " + qsTr("pend.")
                                            color: dayCell.selected ? theme.background : page.win.accentInk
                                            font.pixelSize: 8
                                        }
                                        Item { Layout.fillHeight: true }
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: page.selectedIso = dayCell.modelData.iso
                                    }
                                }
                            }
                        }
                    }

                    // TIMELINE PLANNER VIEW (Talmo Planner 08:00 - 19:00)
                    ColumnLayout {
                        visible: page.viewMode === "timeline"
                        Layout.fillWidth: true
                        spacing: 8

                        // Hour ticks header
                        RowLayout {
                            Layout.fillWidth: true
                            Item { Layout.preferredWidth: 120 }
                            Repeater {
                                model: ["08:00", "10:00", "12:00", "14:00", "16:00", "18:00"]
                                delegate: Label {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    textFormat: Text.PlainText
                                    text: modelData
                                    color: page.win.softText
                                    font.pixelSize: 9
                                }
                            }
                        }

                        Repeater {
                            model: page.timelineLanes
                            delegate: Rectangle {
                                id: laneRow
                                required property var modelData
                                Layout.fillWidth: true
                                height: 54
                                radius: 12
                                color: theme.background
                                border.color: page.win.line
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    spacing: 8
                                    ColumnLayout {
                                        Layout.preferredWidth: 106
                                        spacing: 1
                                        Label { textFormat: Text.PlainText; text: laneRow.modelData.title; color: theme.foreground; font.pixelSize: 10; font.bold: true; elide: Text.ElideRight; Layout.fillWidth: true }
                                        Label { textFormat: Text.PlainText; text: laneRow.modelData.sub; color: page.win.softText; font.pixelSize: 8; elide: Text.ElideRight; Layout.fillWidth: true }
                                    }
                                    Item {
                                        id: laneTrack
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        clip: true
                                        Repeater {
                                            model: laneRow.modelData.items
                                            delegate: Rectangle {
                                                id: timePill
                                                required property var modelData
                                                readonly property real fracX: Math.max(0, Math.min(0.85, (modelData.hour - 8.0) / 12.0))
                                                readonly property real fracW: Math.max(0.16, Math.min(0.45, modelData.duration / 12.0))
                                                x: fracX * laneTrack.width
                                                y: 9
                                                width: Math.max(88, fracW * laneTrack.width)
                                                height: 36
                                                radius: 18
                                                color: modelData.kind === "event" ? page.categoryColor(modelData.evObj?.category) : (modelData.dark ? theme.foreground : page.win.surfaceRaised)
                                                border.color: page.win.line
                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 10
                                                    anchors.rightMargin: 10
                                                    spacing: 4
                                                    Label {
                                                        textFormat: Text.PlainText
                                                        Layout.fillWidth: true
                                                        text: modelData.title
                                                        color: (timePill.modelData.kind === "event" || timePill.modelData.dark) ? "#ffffff" : theme.foreground
                                                        font.pixelSize: 9
                                                        font.bold: true
                                                        elide: Text.ElideRight
                                                    }
                                                }
                                                MouseArea {
                                                    anchors.fill: parent
                                                    cursorShape: timePill.modelData.kind === "event" ? Qt.OpenHandCursor : Qt.PointingHandCursor
                                                    drag.target: timePill.modelData.kind === "event" ? timePill : undefined
                                                    drag.axis: Drag.XAxis
                                                    drag.minimumX: 0
                                                    drag.maximumX: Math.max(0, laneTrack.width - timePill.width)
                                                    onReleased: {
                                                        if (timePill.modelData.kind === "event") {
                                                            const hourFloat = 8.0 + (timePill.x / Math.max(1, laneTrack.width)) * 12.0
                                                            const snappedMin = Math.max(8 * 60, Math.min(20 * 60, Math.round((hourFloat * 60) / 30) * 30))
                                                            const nh = Math.floor(snappedMin / 60)
                                                            const nm = snappedMin % 60
                                                            const hh = (nh < 10 ? "0" : "") + nh + ":" + (nm < 10 ? "0" : "") + nm
                                                            page.lastMoveUndo = { id: timePill.modelData.id, date: page.selectedIso, time: timePill.modelData.timeText }
                                                            backend.moveCalendarEvent(timePill.modelData.id, page.selectedIso, hh)
                                                            page.undoNotice = qsTr("«%1» movido a las %2").arg(timePill.modelData.title).arg(hh)
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Bottom Undo / Status Pill (Talmo style)
                    Rectangle {
                        visible: page.undoNotice !== ""
                        Layout.alignment: Qt.AlignHCenter
                        implicitWidth: undoRow.implicitWidth + 20
                        height: 36
                        radius: 18
                        color: theme.foreground
                        Row {
                            id: undoRow
                            anchors.centerIn: parent
                            spacing: 10
                            Label { textFormat: Text.PlainText; text: "✓ " + page.undoNotice; color: theme.background; font.pixelSize: 10; font.bold: true; anchors.verticalCenter: parent.verticalCenter }
                            MareaButton {
                                visible: Boolean(page.lastMoveUndo)
                                text: qsTr("Deshacer")
                                onClicked: {
                                    if (page.lastMoveUndo) {
                                        backend.moveCalendarEvent(page.lastMoveUndo.id, page.lastMoveUndo.date, page.lastMoveUndo.time)
                                        page.lastMoveUndo = null
                                    }
                                    page.undoNotice = ""
                                }
                            }
                        }
                    }
                }
            }

            // RIGHT SIDE PANEL ("Ventana lateral": métricas del día + eventos + creación + arrastrar al día)
            Rectangle {
                Layout.fillWidth: !page.win.wideLayout
                Layout.preferredWidth: page.win.wideLayout ? Math.round(calMainCol.width * 0.30) : calMainCol.width
                Layout.alignment: Qt.AlignTop
                implicitHeight: sidePanelCol.implicitHeight + 24
                radius: 18
                color: page.win.surface
                border.color: page.win.line
                border.width: 1

                ColumnLayout {
                    id: sidePanelCol
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 10

                    ColumnLayout {
                        spacing: 2
                        Label { textFormat: Text.PlainText; text: qsTr("Día en cifras"); color: theme.foreground; font.pixelSize: 14; font.weight: Font.Bold }
                        Label { textFormat: Text.PlainText; text: page.selectedIso + " · " + backend.activeEcosystem.toUpperCase(); color: page.win.softText; font.pixelSize: 10 }
                    }

                    // 2x2 Summary Stat Mini Cards (Talmo "Tue in numbers" style)
                    GridLayout {
                        Layout.fillWidth: true
                        columns: 2
                        columnSpacing: 8
                        rowSpacing: 8
                        Repeater {
                            model: [
                                { label: qsTr("Eventos"), val: String(page.selectedDayEvents.length) },
                                { label: qsTr("Pendientes"), val: String(page.selectedDayTodos.length) },
                                { label: qsTr("Recordatorios"), val: String(backend.reminders.length) },
                                { label: qsTr("Total sync"), val: String(page.allCalEvents.length) }
                            ]
                            delegate: Rectangle {
                                required property var modelData
                                Layout.fillWidth: true
                                height: 52
                                radius: 12
                                color: theme.background
                                border.color: page.win.line
                                Column {
                                    anchors.fill: parent
                                    anchors.margins: 8
                                    Label { textFormat: Text.PlainText; text: modelData.label; color: page.win.softText; font.pixelSize: 9 }
                                    Label { textFormat: Text.PlainText; text: modelData.val; color: theme.foreground; font.pixelSize: 18; font.bold: true }
                                }
                            }
                        }
                    }

                    // Quick Create Selector (+ Evento | + Pendiente | + Recordatorio)
                    Flow {
                        Layout.fillWidth: true
                        spacing: 6
                        MareaButton { text: "+ " + qsTr("Evento"); highlighted: page.createMode === "event"; onClicked: page.createMode = "event" }
                        MareaButton { text: "+ " + qsTr("Pendiente"); highlighted: page.createMode === "todo"; onClicked: page.createMode = "todo" }
                        MareaButton { text: "+ " + qsTr("Recordatorio"); highlighted: page.createMode === "reminder"; onClicked: page.createMode = "reminder" }
                    }

                    // Create Event Form
                    ColumnLayout {
                        visible: page.createMode === "event"
                        Layout.fillWidth: true
                        spacing: 6
                        MareaField { id: newEvTitle; objectName: "calNewEventTitle"; Layout.fillWidth: true; placeholderText: qsTr("Título del evento…") }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            MareaField { id: newEvTime; Layout.preferredWidth: 82; text: "09:30"; placeholderText: "HH:MM" }
                            MareaField { id: newEvLoc; Layout.fillWidth: true; placeholderText: qsTr("Lugar o enlace…") }
                        }
                        Flow {
                            Layout.fillWidth: true
                            spacing: 6
                            MareaButton { text: qsTr("Personal"); highlighted: page.newEvCat === "personal"; onClicked: page.newEvCat = "personal" }
                            MareaButton { text: qsTr("Trabajo"); highlighted: page.newEvCat === "work"; onClicked: page.newEvCat = "work" }
                            MareaButton { text: qsTr("Hobbies"); highlighted: page.newEvCat === "hobbies"; onClicked: page.newEvCat = "hobbies" }
                        }
                        MareaButton {
                            objectName: "calAddEventBtn"
                            primary: true
                            text: qsTr("Guardar en %1").arg(page.selectedIso)
                            enabled: newEvTitle.text.trim().length > 0
                            onClicked: {
                                backend.addCalendarEventCategorized(newEvTitle.text, page.selectedIso, newEvTime.text || "09:30", 60, newEvLoc.text, page.newEvCat)
                                newEvTitle.text = ""
                                newEvLoc.text = ""
                            }
                        }
                    }

                    // Create Todo Form
                    RowLayout {
                        visible: page.createMode === "todo"
                        Layout.fillWidth: true
                        spacing: 6
                        MareaField { id: newTodoInput; Layout.fillWidth: true; placeholderText: qsTr("Pendiente para %1…").arg(page.selectedIso) }
                        MareaButton {
                            primary: true; text: "+"; enabled: newTodoInput.text.trim().length > 0
                            onClicked: { backend.addTodoForDate(newTodoInput.text, page.selectedIso, "normal"); newTodoInput.text = "" }
                        }
                    }

                    // Create System Reminder Form
                    ColumnLayout {
                        visible: page.createMode === "reminder"
                        Layout.fillWidth: true
                        spacing: 6
                        Flow {
                            Layout.fillWidth: true
                            spacing: 6
                            Repeater {
                                model: [5, 15, 30, 60]
                                delegate: MareaButton {
                                    required property int modelData
                                    text: modelData + "m"
                                    highlighted: page.newRemMinutes === modelData
                                    onClicked: page.newRemMinutes = modelData
                                }
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            MareaField { id: newRemInput; Layout.fillWidth: true; placeholderText: qsTr("Aviso en %1m…").arg(page.newRemMinutes) }
                            MareaButton {
                                primary: true; text: qsTr("Avisar"); enabled: newRemInput.text.trim().length > 0
                                onClicked: { backend.createReminder(page.newRemMinutes, newRemInput.text); newRemInput.text = "" }
                            }
                        }
                    }

                    // Active System Reminders
                    ColumnLayout {
                        visible: backend.reminders.length > 0
                        Layout.fillWidth: true
                        spacing: 4
                        Label { textFormat: Text.PlainText; text: qsTr("Recordatorios activos"); color: page.win.warm; font.bold: true; font.pixelSize: 10 }
                        Repeater {
                            model: backend.reminders.slice(0, 4)
                            delegate: Rectangle {
                                required property var modelData
                                Layout.fillWidth: true; height: 34; radius: 9; color: page.win.surfaceRaised; border.color: page.win.line
                                RowLayout {
                                    anchors.fill: parent; anchors.margins: 8; spacing: 6
                                    Label { textFormat: Text.PlainText; text: "⏰"; font.pixelSize: 10 }
                                    Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: String(modelData.label || qsTr("Recordatorio")); color: theme.foreground; font.pixelSize: 10; elide: Text.ElideRight }
                                    Label { textFormat: Text.PlainText; text: String(modelData.remaining || modelData.atTime || ""); color: page.win.warm; font.pixelSize: 9; font.bold: true }
                                }
                            }
                        }
                    }

                    Label { textFormat: Text.PlainText; text: qsTr("Agenda de %1 (arrastra al mes para mover)").arg(page.selectedIso); color: theme.foreground; font.bold: true; font.pixelSize: 11 }

                    // Events on selected day (draggable onto month cells!)
                    Repeater {
                        model: page.selectedDayEvents
                        delegate: Rectangle {
                            id: evSideCard
                            required property var modelData
                            readonly property string calDragKind: "event"
                            readonly property string calDragId: String(modelData.id || "")
                            readonly property string calDragTime: String(modelData.time || "")
                            Layout.fillWidth: true
                            height: 44
                            radius: 10
                            color: theme.background
                            border.color: evDragHandler.active ? theme.accent : page.win.line
                            Drag.active: evDragHandler.active
                            Drag.dragType: Drag.Automatic
                            DragHandler { id: evDragHandler; target: null; dragThreshold: 4 }
                            RowLayout {
                                anchors.fill: parent
                                anchors.margins: 8
                                spacing: 6
                                Label { textFormat: Text.PlainText; text: String(evSideCard.modelData.time || "Todo"); color: page.win.accentInk; font.pixelSize: 10; font.bold: true }
                                Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: String(evSideCard.modelData.title || ""); color: theme.foreground; font.pixelSize: 11; elide: Text.ElideRight }
                                MareaButton { visible: Boolean(evSideCard.modelData.local); text: "×"; onClicked: backend.deleteCalendarEvent(String(evSideCard.modelData.id || "")) }
                            }
                        }
                    }

                    // Draggable Todos list ("arrastrar para darle mas facilidad al calendario")
                    Repeater {
                        model: backend.todos.slice(0, 6)
                        delegate: Rectangle {
                            id: todoSideCard
                            required property var modelData
                            readonly property string calDragKind: "todo"
                            readonly property string calDragId: String(modelData.id || "")
                            Layout.fillWidth: true
                            height: 38
                            radius: 10
                            color: theme.background
                            border.color: tdDragHandler.active ? theme.accent : page.win.line
                            Drag.active: tdDragHandler.active
                            Drag.dragType: Drag.Automatic
                            DragHandler { id: tdDragHandler; target: null; dragThreshold: 4 }
                            RowLayout {
                                anchors.fill: parent
                                anchors.margins: 8
                                spacing: 6
                                Label { textFormat: Text.PlainText; text: todoSideCard.modelData.done ? "✓" : "󰇝"; color: todoSideCard.modelData.done ? page.win.green : page.win.softText; font.pixelSize: 11 }
                                Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: String(todoSideCard.modelData.text || ""); color: theme.foreground; font.pixelSize: 10; elide: Text.ElideRight }
                                Label { textFormat: Text.PlainText; text: String(todoSideCard.modelData.dueDate || qsTr("Sin fecha")); color: page.win.softText; font.pixelSize: 9 }
                            }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: backend.toggleTodoItem(String(todoSideCard.modelData.id || "")) }
                        }
                    }

                    MareaButton {
                        text: qsTr("Configurar cuentas Apple / Google →")
                        onClicked: page.win.navigate("connectors")
                    }
                }
            }
        }
    }
}
