import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Flickable {
    id: page
    required property var win
    readonly property bool inputFocused: routineNameInput.activeFocus || routinePromptInput.activeFocus
                                       || routineScheduleValueInput.activeFocus || deskRemMsg.activeFocus

    property string editingRoutineId: ""
    property string pickedRoleId: ""
    property string pickedModel: ""
    property var pickedSourceIds: []
    property string pickedScheduleKind: "manual"
    property var expandedHistoryIds: ({})

    function resetRoutineEditor() {
        editingRoutineId = ""
        routineNameInput.text = ""
        routinePromptInput.text = ""
        pickedRoleId = String(backend.activeRole.id || "marea-lead")
        pickedModel = ""
        pickedSourceIds = []
        pickedScheduleKind = "manual"
        routineScheduleValueInput.text = "09:00"
    }

    function editRoutine(rtn) {
        if (!rtn) return
        editingRoutineId = String(rtn.id || "")
        routineNameInput.text = String(rtn.name || "")
        routinePromptInput.text = String(rtn.prompt || "")
        pickedRoleId = String(rtn.roleId || backend.activeRole.id || "marea-lead")
        pickedModel = String(rtn.model || "")
        pickedSourceIds = (rtn.sourceIds && typeof rtn.sourceIds.length === "number") ? rtn.sourceIds.slice() : []
        pickedScheduleKind = String(rtn.scheduleKind || "manual")
        routineScheduleValueInput.text = String(rtn.scheduleValue || (pickedScheduleKind === "interval_hours" ? "6" : "09:00"))
        routineNameInput.forceActiveFocus()
    }

    function toggleSourceId(sid) {
        const next = (pickedSourceIds || []).slice()
        const idx = next.indexOf(sid)
        if (idx >= 0) next.splice(idx, 1)
        else next.push(sid)
        pickedSourceIds = next
    }

    function toggleHistoryExpanded(rid) {
        const next = Object.assign({}, expandedHistoryIds)
        next[rid] = !next[rid]
        expandedHistoryIds = next
    }

    function scheduleLabel(rtn) {
        const kind = String(rtn.scheduleKind || "manual")
        const val = String(rtn.scheduleValue || "")
        if (kind === "daily_hhmm") return qsTr("Diaria %1").arg(val || "09:00")
        if (kind === "interval_hours") return qsTr("Cada %1 h").arg(val || "6")
        return qsTr("Manual")
    }

    Component.onCompleted: resetRoutineEditor()

    contentHeight: routCol.implicitHeight
    contentWidth: width
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    ColumnLayout {
        id: routCol
        width: parent.width
        spacing: 12

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: honestCol.implicitHeight + 24
            radius: 14
            color: page.win.surface
            border.color: page.editingRoutineId !== "" ? theme.accent : page.win.line
            border.width: page.editingRoutineId !== "" ? 2 : 1
            ColumnLayout {
                id: honestCol
                anchors.fill: parent
                anchors.margins: 12
                spacing: 8
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    Label {
                        textFormat: Text.PlainText
                        Layout.fillWidth: true
                        text: page.editingRoutineId !== "" ? qsTr("Editar rutina") : qsTr("Rutinas visibles")
                        color: theme.foreground
                        font.bold: true
                        font.pixelSize: 14
                    }
                    MareaButton {
                        objectName: "cancelRoutineEditButton"
                        visible: page.editingRoutineId !== ""
                        text: qsTr("Cancelar edición")
                        onClicked: page.resetRoutineEditor()
                    }
                }
                Label {
                    textFormat: Text.PlainText
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    text: qsTr("Las rutinas están en pausa por defecto y solo usan temporizadores de systemd --user si tú los activas.")
                    color: page.win.softText
                    font.pixelSize: 11
                }
                GridLayout {
                    Layout.fillWidth: true
                    columns: page.win.wideLayout ? 2 : 1
                    columnSpacing: 8
                    rowSpacing: 8
                    MareaField {
                        id: routineNameInput
                        objectName: "routineNameInput"
                        Layout.fillWidth: !page.win.wideLayout
                        Layout.preferredWidth: page.win.wideLayout ? 220 : -1
                        placeholderText: qsTr("Nombre de la rutina")
                    }
                    MareaField {
                        id: routinePromptInput
                        objectName: "routinePromptInput"
                        Layout.fillWidth: true
                        placeholderText: qsTr("Instrucción para la rutina…")
                    }
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: 6
                    Label {
                        textFormat: Text.PlainText
                        text: qsTr("Frecuencia:")
                        color: page.win.softText
                        font.pixelSize: 10
                        height: 30
                        verticalAlignment: Text.AlignVCenter
                    }
                    MareaButton {
                        objectName: "routineSchedManual"
                        text: qsTr("Manual")
                        highlighted: page.pickedScheduleKind === "manual"
                        onClicked: page.pickedScheduleKind = "manual"
                    }
                    MareaButton {
                        objectName: "routineSchedDaily"
                        text: qsTr("Diaria HH:MM")
                        highlighted: page.pickedScheduleKind === "daily_hhmm"
                        onClicked: {
                            page.pickedScheduleKind = "daily_hhmm"
                            if (routineScheduleValueInput.text.indexOf(":") === -1)
                                routineScheduleValueInput.text = "09:00"
                        }
                    }
                    MareaButton {
                        objectName: "routineSchedInterval"
                        text: qsTr("Cada N horas")
                        highlighted: page.pickedScheduleKind === "interval_hours"
                        onClicked: {
                            page.pickedScheduleKind = "interval_hours"
                            if (routineScheduleValueInput.text.indexOf(":") !== -1 || routineScheduleValueInput.text.trim() === "")
                                routineScheduleValueInput.text = "6"
                        }
                    }
                    MareaField {
                        id: routineScheduleValueInput
                        objectName: "routineScheduleValueInput"
                        visible: page.pickedScheduleKind !== "manual"
                        width: 84
                        implicitHeight: 30
                        text: "09:00"
                        placeholderText: page.pickedScheduleKind === "interval_hours" ? "6" : "09:00"
                    }
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: 6
                    Label {
                        textFormat: Text.PlainText
                        text: qsTr("Rol:")
                        color: page.win.softText
                        font.pixelSize: 10
                        height: 30
                        verticalAlignment: Text.AlignVCenter
                    }
                    Repeater {
                        model: backend.roles
                        delegate: MareaButton {
                            required property var modelData
                            text: String(modelData.glyph || "✦") + " " + String(modelData.name || "")
                            highlighted: (page.pickedRoleId || String(backend.activeRole.id || "marea-lead")) === modelData.id
                            onClicked: page.pickedRoleId = String(modelData.id || "marea-lead")
                        }
                    }
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: 6
                    Label {
                        textFormat: Text.PlainText
                        text: qsTr("Modelo:")
                        color: page.win.softText
                        font.pixelSize: 10
                        height: 30
                        verticalAlignment: Text.AlignVCenter
                    }
                    MareaButton {
                        objectName: "routineModelDefault"
                        text: qsTr("Según rol / predeterminado")
                        highlighted: page.pickedModel === ""
                        onClicked: page.pickedModel = ""
                    }
                    Repeater {
                        model: backend.availableModels
                        delegate: MareaButton {
                            required property var modelData
                            objectName: "routineModel-" + String(modelData.id || "")
                            text: String(modelData.id || "")
                            highlighted: page.pickedModel === String(modelData.id || "")
                            onClicked: page.pickedModel = String(modelData.id || "")
                        }
                    }
                }

                Flow {
                    visible: backend.sources.length > 0
                    Layout.fillWidth: true
                    spacing: 6
                    Label {
                        textFormat: Text.PlainText
                        text: qsTr("Fuentes:")
                        color: page.win.softText
                        font.pixelSize: 10
                        height: 30
                        verticalAlignment: Text.AlignVCenter
                    }
                    Repeater {
                        model: backend.sources
                        delegate: MareaButton {
                            required property var modelData
                            readonly property bool picked: (page.pickedSourceIds || []).indexOf(modelData.id) !== -1
                            text: (picked ? "✓ " : "+ ") + String(modelData.name || "")
                            highlighted: picked
                            onClicked: page.toggleSourceId(String(modelData.id || ""))
                        }
                    }
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: 8
                    MareaButton {
                        objectName: "saveRoutineButton"
                        primary: true
                        text: page.editingRoutineId !== "" ? qsTr("Guardar cambios") : qsTr("Crear rutina")
                        enabled: routineNameInput.text.trim().length > 0 && routinePromptInput.text.trim().length > 0
                        onClicked: {
                            const roleChoice = page.pickedRoleId || String(backend.activeRole.id || "marea-lead")
                            const schedVal = page.pickedScheduleKind === "manual" ? "" : routineScheduleValueInput.text.trim()
                            backend.saveRoutine(
                                page.editingRoutineId,
                                routineNameInput.text.trim(),
                                routinePromptInput.text.trim(),
                                roleChoice,
                                page.pickedScheduleKind,
                                schedVal,
                                page.pickedModel,
                                page.pickedSourceIds
                            )
                            page.resetRoutineEditor()
                        }
                    }
                }

                Label {
                    textFormat: Text.PlainText
                    visible: backend.routines.length === 0
                    text: qsTr("Sin rutinas creadas todavía.")
                    color: page.win.softText
                    font.pixelSize: 11
                }

                Repeater {
                    model: backend.routines
                    delegate: Rectangle {
                        required property var modelData
                        readonly property var historyList: (modelData.history && typeof modelData.history.length === "number") ? modelData.history : []
                        readonly property bool historyOpen: Boolean(page.expandedHistoryIds[modelData.id])
                        Layout.fillWidth: true
                        implicitHeight: drCardCol.implicitHeight + 18
                        radius: 10
                        color: page.win.surfaceRaised
                        border.color: page.editingRoutineId === modelData.id ? theme.accent : (modelData.enabled ? theme.accent : page.win.line)
                        border.width: page.editingRoutineId === modelData.id ? 2 : 1

                        ColumnLayout {
                            id: drCardCol
                            anchors.fill: parent
                            anchors.margins: 9
                            spacing: 8

                            GridLayout {
                                Layout.fillWidth: true
                                columns: page.win.wideLayout ? 2 : 1
                                columnSpacing: 8
                                rowSpacing: 6
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    spacing: 3
                                    Label {
                                        textFormat: Text.PlainText
                                        Layout.fillWidth: true
                                        wrapMode: page.win.narrowLayout ? Text.WordWrap : Text.NoWrap
                                        elide: page.win.narrowLayout ? Text.ElideNone : Text.ElideRight
                                        text: String(modelData.name || "") + " · " + page.scheduleLabel(modelData)
                                              + (modelData.model ? (" · " + String(modelData.model)) : "")
                                        color: theme.foreground
                                        font.bold: true
                                    }
                                    Label {
                                        textFormat: Text.PlainText
                                        Layout.fillWidth: true
                                        wrapMode: Text.Wrap
                                        text: modelData.lastRunAt ? (String(modelData.lastStatus) + " · " + String(modelData.lastSummary)) : String(modelData.prompt || "")
                                        color: page.win.softText
                                        font.pixelSize: 10
                                    }
                                }
                                Flow {
                                    Layout.fillWidth: !page.win.wideLayout
                                    spacing: 6
                                    MareaButton {
                                        text: qsTr("Ejecutar")
                                        enabled: !backend.working
                                        onClicked: {
                                            backend.runRoutine(modelData.id)
                                            page.win.navigate("overview")
                                        }
                                    }
                                    MareaButton {
                                        objectName: "editRoutine-" + String(modelData.id || "")
                                        text: qsTr("Editar")
                                        onClicked: page.editRoutine(modelData)
                                    }
                                    MareaButton {
                                        visible: modelData.scheduleKind !== "manual"
                                        text: modelData.enabled ? qsTr("Pausar") : qsTr("Programar (systemd)")
                                        onClicked: backend.toggleRoutineSchedule(modelData.id, !modelData.enabled)
                                    }
                                    MareaButton {
                                        objectName: "historyToggle-" + String(modelData.id || "")
                                        visible: historyList.length > 0
                                        text: historyOpen ? qsTr("Ocultar historial") : qsTr("Historial (%1)").arg(historyList.length)
                                        highlighted: historyOpen
                                        onClicked: page.toggleHistoryExpanded(String(modelData.id || ""))
                                    }
                                    MareaButton {
                                        text: qsTr("Eliminar")
                                        onClicked: backend.deleteRoutine(modelData.id)
                                    }
                                }
                            }

                            ColumnLayout {
                                visible: historyOpen && historyList.length > 0
                                Layout.fillWidth: true
                                spacing: 6
                                Repeater {
                                    model: historyList
                                    delegate: Rectangle {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        implicitHeight: histRowCol.implicitHeight + 14
                                        radius: 8
                                        color: page.win.surface
                                        border.color: page.win.line
                                        border.width: 1
                                        ColumnLayout {
                                            id: histRowCol
                                            anchors.fill: parent
                                            anchors.margins: 7
                                            spacing: 4
                                            Flow {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                Label {
                                                    textFormat: Text.PlainText
                                                    text: String(modelData.ranAt || "").slice(0, 19)
                                                    color: theme.foreground
                                                    font.pixelSize: 10
                                                    font.bold: true
                                                }
                                                Label {
                                                    textFormat: Text.PlainText
                                                    text: String(modelData.status || "")
                                                    color: modelData.status === "ok" ? page.win.green : page.win.warm
                                                    font.pixelSize: 10
                                                    font.bold: true
                                                }
                                                Label {
                                                    textFormat: Text.PlainText
                                                    visible: Boolean(modelData.model)
                                                    text: String(modelData.model || "")
                                                    color: page.win.softText
                                                    font.pixelSize: 10
                                                }
                                            }
                                            Label {
                                                textFormat: Text.PlainText
                                                Layout.fillWidth: true
                                                wrapMode: Text.Wrap
                                                text: String(modelData.summary || "")
                                                color: page.win.softText
                                                font.pixelSize: 10
                                            }
                                            MareaButton {
                                                objectName: "openHistorySession-" + String(modelData.id || "")
                                                visible: Boolean(modelData.sessionId)
                                                text: qsTr("Abrir sesión")
                                                onClicked: {
                                                    backend.selectSession(String(modelData.sessionId || ""))
                                                    page.win.navigate("overview")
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
        }

        Label {
            textFormat: Text.PlainText
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: qsTr("Recordatorios reales del sistema (omarchy-reminder)")
            color: theme.foreground
            font.bold: true
            font.pixelSize: 14
        }
        GridLayout {
            Layout.fillWidth: true
            columns: page.win.narrowLayout ? 1 : 2
            columnSpacing: 8
            rowSpacing: 8
            MareaField {
                id: deskRemMsg
                Layout.fillWidth: true
                placeholderText: qsTr("Mensaje del recordatorio…")
            }
            MareaButton {
                text: qsTr("Programar en 15 min")
                enabled: deskRemMsg.text.trim().length > 0
                onClicked: {
                    backend.createReminder(page.win.reminderMinutesValue, deskRemMsg.text)
                    deskRemMsg.text = ""
                }
            }
        }
        Label {
            textFormat: Text.PlainText
            visible: backend.reminders.length === 0
            text: qsTr("Sin recordatorios pendientes.")
            color: page.win.softText
            font.pixelSize: 11
        }
        Repeater {
            model: backend.reminders
            delegate: RowLayout {
                required property var modelData
                Layout.fillWidth: true
                Label {
                    textFormat: Text.PlainText
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    text: String(modelData.label || "")
                    color: theme.foreground
                }
                Label {
                    textFormat: Text.PlainText
                    text: String(modelData.atTime || "")
                    color: page.win.softText
                }
            }
        }
    }
}
