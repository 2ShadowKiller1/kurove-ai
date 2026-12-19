import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import ".."
import "../MareaFormat.js" as MareaFormat

Flickable {
    id: page
    required property var win
    readonly property bool inputFocused: agentComposer.activeFocus

    property string aiExecMode: "orchestrate" // "direct" | "room" | "orchestrate"

    function clearInputFocus() {
        agentComposer.focus = false
    }

    function runtimeLabel(rt) {
        if (rt === "claude") return "Claude Code"
        if (rt === "opencode") return "OpenCode"
        if (rt === "gemini") return "Gemini CLI"
        if (rt === "local") return "Local"
        if (rt === "codex") return "Codex"
        return "Auto"
    }

    contentHeight: agentsCol.implicitHeight + 24
    contentWidth: width
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

    ColumnLayout {
        id: agentsCol
        width: parent.width
        spacing: 14

        // 1. KUROVE AI STUDIO & SUBAGENT ORCHESTRATOR
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: studioCol.implicitHeight + 28
            radius: 22
            color: theme.light ? "#ffffff" : page.win.surface
            border.color: backend.working ? theme.accent : page.win.line
            border.width: backend.working ? 1.5 : 1

            ColumnLayout {
                id: studioCol
                anchors.fill: parent
                anchors.margins: 16
                spacing: 10

                GridLayout {
                    Layout.fillWidth: true
                    columns: page.win.wideLayout ? 2 : 1
                    columnSpacing: 10
                    rowSpacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        Rectangle {
                            width: 32; height: 32; radius: 10
                            color: theme.light ? "#141518" : "#181a20"
                            Label { anchors.centerIn: parent; textFormat: Text.PlainText; text: "✦"; color: theme.accent; font.pixelSize: 15 }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            Label {
                                textFormat: Text.PlainText
                                text: qsTr("Kurove AI · ") + String(backend.activeSession.name || qsTr("Sesión principal"))
                                color: theme.foreground; font.pixelSize: 15; font.bold: true
                                elide: Text.ElideRight; Layout.fillWidth: true
                            }
                            Label {
                                textFormat: Text.PlainText
                                text: qsTr("Motor activo: %1 · Modelo: %2 · Rol: %3")
                                    .arg(page.runtimeLabel(backend.activeRuntime))
                                    .arg(backend.activeModel || qsTr("predeterminado"))
                                    .arg(String(backend.activeRole.name || "Kurove"))
                                color: page.win.softText; font.pixelSize: 10
                                elide: Text.ElideRight; Layout.fillWidth: true
                            }
                        }
                    }

                    Flow {
                        Layout.alignment: page.win.wideLayout ? Qt.AlignRight : Qt.AlignLeft
                        spacing: 6
                        MareaButton {
                            text: qsTr("Directo")
                            highlighted: page.aiExecMode === "direct"
                            onClicked: page.aiExecMode = "direct"
                        }
                        MareaButton {
                            text: qsTr("Sala (%1)").arg(page.win.roomRoleIds.length)
                            highlighted: page.aiExecMode === "room"
                            onClicked: page.aiExecMode = "room"
                        }
                        MareaButton {
                            text: "✦ " + qsTr("Orquesta (%1)").arg(page.win.roomRoleIds.length)
                            highlighted: page.aiExecMode === "orchestrate"
                            onClicked: page.aiExecMode = "orchestrate"
                        }
                        MareaButton {
                            visible: backend.availableModels.length > 0
                            text: backend.activeModel || qsTr("Modelo")
                            onClicked: backend.cycleModel()
                        }
                        MareaButton {
                            text: page.win.effortLabel(backend.activeEffort)
                            onClicked: backend.cycleEffort()
                        }
                        MareaButton {
                            visible: backend.working
                            text: qsTr("Cancelar")
                            onClicked: backend.cancelTurn()
                        }
                    }
                }

                // Subagents selector for Sala / Orquesta
                Rectangle {
                    visible: page.aiExecMode !== "direct"
                    Layout.fillWidth: true
                    implicitHeight: subPickerCol.implicitHeight + 16
                    radius: 14
                    color: theme.light ? "#f3f4f6" : page.win.surfaceRaised
                    border.color: page.win.line
                    ColumnLayout {
                        id: subPickerCol
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 6
                        Label {
                            textFormat: Text.PlainText
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            text: page.aiExecMode === "orchestrate"
                                ? qsTr("Orquesta paralela: Kurove descompone la tarea, lanza los subagentes seleccionados en paralelo (usando su motor asignado) y sintetiza una respuesta maestra:")
                                : qsTr("Sala secuencial: los roles intervienen en orden y el último integra:")
                            color: page.win.softText; font.pixelSize: 10
                        }
                        Flow {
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
                    }
                }

                // Live Subagent Execution Trace
                Flow {
                    visible: backend.roomLiveSteps.length > 0
                    Layout.fillWidth: true
                    spacing: 8
                    Repeater {
                        model: backend.roomLiveSteps
                        delegate: Rectangle {
                            required property var modelData
                            readonly property string st: String(modelData.state || "pending")
                            width: stepRow.implicitWidth + 18; height: 28; radius: 14
                            color: st === "done" ? Qt.rgba(page.win.green.r, page.win.green.g, page.win.green.b, 0.16)
                                 : st === "running" ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.18)
                                 : (theme.light ? "#f3f4f6" : page.win.surfaceRaised)
                            border.color: st === "done" ? page.win.green : st === "running" ? theme.accent : page.win.line
                            Row {
                                id: stepRow
                                anchors.centerIn: parent; spacing: 6
                                Label { textFormat: Text.PlainText; text: String(modelData.glyph || "✦"); color: theme.foreground; font.pixelSize: 11 }
                                Label { textFormat: Text.PlainText; text: String(modelData.roleName || ""); color: theme.foreground; font.pixelSize: 10; font.bold: true }
                                Label {
                                    textFormat: Text.PlainText
                                    text: st === "done" ? "✓" : st === "running" ? "•••" : "…"
                                    color: st === "done" ? page.win.green : st === "running" ? theme.accent : page.win.softText
                                    font.pixelSize: 10; font.bold: true
                                }
                            }
                        }
                    }
                }

                // Conversation & Live Stream Box
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.max(150, Math.min(290, agentChatCol.implicitHeight + 22))
                    radius: 14
                    color: theme.light ? "#f5f6f8" : page.win.surfaceRaised
                    border.color: page.win.line
                    Flickable {
                        id: agentChatFlick
                        anchors.fill: parent; anchors.margins: 10
                        contentHeight: agentChatCol.implicitHeight; contentWidth: width; clip: true
                        Connections {
                            target: backend
                            function onStateChanged() { Qt.callLater(() => { agentChatFlick.contentY = Math.max(0, agentChatFlick.contentHeight - agentChatFlick.height) }) }
                            function onStreamingTextChanged() { Qt.callLater(() => { agentChatFlick.contentY = Math.max(0, agentChatFlick.contentHeight - agentChatFlick.height) }) }
                        }
                        Column {
                            id: agentChatCol; width: parent.width; spacing: 8
                            Label {
                                visible: backend.conversation.length === 0 && !(backend.working && backend.streamingText.length > 0)
                                width: parent.width; wrapMode: Text.Wrap; textFormat: Text.PlainText
                                text: qsTr("Kurove AI lista. Elige Directo, Sala o Orquesta paralela, conecta el motor que prefieras (Codex, Claude, OpenCode, Gemini) y envía un objetivo.")
                                color: page.win.softText; font.pixelSize: 11
                            }
                            Repeater {
                                model: backend.conversation
                                delegate: Rectangle {
                                    required property var modelData
                                    readonly property bool isUser: modelData.role === "user"
                                    width: parent.width; implicitHeight: aMsgCol.implicitHeight + 16; radius: 12
                                    color: isUser ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.14) : (theme.light ? "#ffffff" : page.win.surface)
                                    border.color: page.win.line
                                    ColumnLayout {
                                        id: aMsgCol; anchors.fill: parent; anchors.margins: 10; spacing: 6
                                        RowLayout {
                                            Layout.fillWidth: true; spacing: 8
                                            Label { textFormat: Text.PlainText; text: isUser ? qsTr("Tú") : String(modelData.roleName || "Kurove"); color: theme.foreground; font.pixelSize: 11; font.bold: true }
                                            Label {
                                                visible: !isUser && Boolean(modelData.model)
                                                textFormat: Text.PlainText; text: String(modelData.model || "")
                                                color: page.win.softText; font.pixelSize: 9
                                            }
                                            Item { Layout.fillWidth: true }
                                            MareaButton { visible: !isUser; text: qsTr("Guardar nota"); onClicked: backend.saveNoteDirect("kurove-" + String(modelData.id || "resp") + ".md", String(modelData.text || "")) }
                                        }
                                        // Expandable subagent contributions if orchestrated
                                        Flow {
                                            visible: !isUser && Array.isArray(modelData.roomContributions) && modelData.roomContributions.length > 0
                                            Layout.fillWidth: true; spacing: 5
                                            Repeater {
                                                model: modelData.roomContributions || []
                                                delegate: Rectangle {
                                                    required property var modelData
                                                    width: rcRow.implicitWidth + 12; height: 22; radius: 11
                                                    color: theme.light ? "#f3f4f6" : page.win.surfaceRaised
                                                    border.color: page.win.line
                                                    Row {
                                                        id: rcRow; anchors.centerIn: parent; spacing: 4
                                                        Label { textFormat: Text.PlainText; text: String(modelData.glyph || "✦"); color: theme.accent; font.pixelSize: 9 }
                                                        Label { textFormat: Text.PlainText; text: String(modelData.roleName || "") + (modelData.runtime ? " · " + String(modelData.runtime) : "") + (modelData.durationMs ? " (" + (modelData.durationMs / 1000).toFixed(1) + "s)" : ""); color: page.win.softText; font.pixelSize: 9 }
                                                    }
                                                }
                                            }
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
                                visible: backend.working && backend.streamingText.length > 0
                                width: parent.width; implicitHeight: aStreamCol.implicitHeight + 16; radius: 12
                                color: theme.light ? "#ffffff" : page.win.surface; border.color: theme.accent
                                ColumnLayout {
                                    id: aStreamCol; anchors.fill: parent; anchors.margins: 10; spacing: 4
                                    Label { textFormat: Text.PlainText; text: (backend.streamingRoleName || "Kurove") + " · " + qsTr("Escribiendo…"); color: page.win.accentInk; font.pixelSize: 10; font.bold: true }
                                    TextEdit {
                                        Layout.fillWidth: true; readOnly: true; selectByMouse: true; activeFocusOnTab: false
                                        textFormat: TextEdit.RichText; wrapMode: TextEdit.Wrap; color: theme.foreground; font.pixelSize: 12
                                        text: MareaFormat.toSafeRichText(backend.streamingText, page.win.accentInk.toString(), page.win.softText.toString(), page.win.surface.toString())
                                    }
                                }
                            }
                        }
                    }
                }

                // Composer
                Rectangle {
                    Layout.fillWidth: true; Layout.preferredHeight: 46; radius: 14
                    color: theme.light ? "#f3f4f6" : page.win.surfaceRaised
                    border.color: agentComposer.activeFocus ? theme.accent : page.win.line
                    border.width: agentComposer.activeFocus ? 2 : 1
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 8; spacing: 8
                        Label { textFormat: Text.PlainText; text: "✦"; color: theme.accent; font.pixelSize: 14 }
                        TextField {
                            id: agentComposer
                            Layout.fillWidth: true
                            placeholderText: page.aiExecMode === "orchestrate"
                                ? qsTr("Pide un objetivo complejo para que Kurove lo divida entre subagentes…")
                                : qsTr("Escribe a %1 (%2)…").arg(String(backend.activeRole.name || "Kurove")).arg(page.runtimeLabel(backend.activeRuntime))
                            placeholderTextColor: page.win.softText; color: theme.foreground; font.pixelSize: 12; maximumLength: 4000; background: Item {}
                            onAccepted: {
                                if (!backend.working && text.trim().length > 0) {
                                    const q = text; text = ""
                                    if (page.aiExecMode === "orchestrate") backend.sendOrchestration(q, page.win.roomRoleIds)
                                    else if (page.aiExecMode === "room") backend.sendRoom(q, page.win.roomRoleIds)
                                    else backend.sendMessage(q)
                                }
                            }
                        }
                        Rectangle {
                            Layout.preferredWidth: 32; Layout.preferredHeight: 32; radius: 16
                            readonly property bool canSend: !backend.working && agentComposer.text.trim().length > 0
                            color: canSend ? theme.foreground : page.win.buttonFill
                            Label { anchors.centerIn: parent; textFormat: Text.PlainText; text: backend.working ? "•••" : "↑"; color: parent.canSend ? theme.background : page.win.softText; font.pixelSize: 13; font.bold: true }
                            MouseArea {
                                anchors.fill: parent; cursorShape: parent.canSend ? Qt.PointingHandCursor : Qt.ArrowCursor; enabled: parent.canSend
                                onClicked: {
                                    const q = agentComposer.text; agentComposer.text = ""
                                    if (page.aiExecMode === "orchestrate") backend.sendOrchestration(q, page.win.roomRoleIds)
                                    else if (page.aiExecMode === "room") backend.sendRoom(q, page.win.roomRoleIds)
                                    else backend.sendMessage(q)
                                }
                            }
                        }
                    }
                }
            }
        }

        // 2. MULTI-RUNTIME HUB (Codex, Claude Code, OpenCode, Gemini CLI, Local)
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 4
            Label {
                textFormat: Text.PlainText; Layout.fillWidth: true
                text: qsTr("Motores conectados a Kurove AI")
                color: theme.foreground; font.pixelSize: 15; font.bold: true
            }
            MareaButton {
                text: qsTr("Auto")
                highlighted: String((backend.runtimes || ({})).defaultRuntime || "auto") === "auto"
                onClicked: backend.setDefaultRuntime("auto")
            }
        }

        GridLayout {
            Layout.fillWidth: true
            columns: page.win.wideLayout ? 2 : 1
            columnSpacing: 12
            rowSpacing: 10

            Repeater {
                model: backend.runtimes.runtimes || []
                delegate: Rectangle {
                    required property var modelData
                    readonly property bool isSelectedRt: backend.activeRuntime === modelData.id
                    Layout.fillWidth: true
                    implicitHeight: rtCol.implicitHeight + 20
                    radius: 16
                    color: page.win.surface
                    border.color: isSelectedRt ? theme.accent : page.win.line
                    border.width: isSelectedRt ? 1.5 : 1

                    ColumnLayout {
                        id: rtCol
                        anchors.fill: parent; anchors.margins: 12; spacing: 6
                        RowLayout {
                            Layout.fillWidth: true; spacing: 8
                            Rectangle {
                                width: 9; height: 9; radius: 5
                                color: modelData.authorized ? page.win.green : (modelData.ready ? page.win.warm : page.win.softText)
                            }
                            Label {
                                textFormat: Text.PlainText; Layout.fillWidth: true
                                text: String(modelData.name || "") + (modelData.tier ? (" · " + String(modelData.tier)) : "")
                                color: theme.foreground; font.bold: true; font.pixelSize: 13
                            }
                            MareaButton {
                                visible: Boolean(modelData.ready)
                                text: isSelectedRt ? qsTr("Activo") : qsTr("Usar")
                                highlighted: isSelectedRt
                                onClicked: backend.setSessionRuntime(String(modelData.id || ""))
                            }
                            MareaButton {
                                visible: Boolean(modelData.ready)
                                text: modelData.authorized ? qsTr("Habilitado") : qsTr("Activar")
                                highlighted: Boolean(modelData.authorized)
                                onClicked: backend.setRuntimeAuthorized(String(modelData.id || ""), !Boolean(modelData.authorized))
                            }
                        }
                        Label {
                            textFormat: Text.PlainText; Layout.fillWidth: true; wrapMode: Text.Wrap
                            text: String(modelData.statusText || "")
                            color: modelData.authorized ? page.win.green : (modelData.installed ? page.win.warm : page.win.softText)
                            font.pixelSize: 11
                        }
                    }
                }
            }
        }

        // Available Models for Active Runtime
        Flow {
            visible: backend.availableModels.length > 0
            Layout.fillWidth: true
            spacing: 8
            Repeater {
                model: backend.availableModels
                delegate: MareaButton {
                    required property var modelData
                    objectName: "agentModel-" + String(modelData.id || "")
                    text: String(modelData.id || "")
                    highlighted: backend.activeModel === modelData.id
                    onClicked: backend.setSessionModel(modelData.id)
                }
            }
        }

        // 3. SUBAGENT TEAM (ROLES)
        GridLayout {
            Layout.fillWidth: true
            Layout.topMargin: 6
            columns: page.win.narrowLayout ? 1 : 2
            columnSpacing: 10
            rowSpacing: 8
            Label {
                textFormat: Text.PlainText; Layout.fillWidth: true; wrapMode: Text.Wrap
                text: qsTr("Subagentes y especialistas")
                color: theme.foreground; font.pixelSize: 15; font.bold: true
            }
            MareaButton {
                text: qsTr("Restaurar roles sugeridos")
                onClicked: backend.restoreStarterRoles()
            }
        }

        GridLayout {
            Layout.fillWidth: true
            columns: page.win.wideLayout ? 2 : 1
            columnSpacing: 12
            rowSpacing: 12

            Repeater {
                model: backend.roles
                delegate: Rectangle {
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignTop
                    implicitHeight: roleCardCol.implicitHeight + 22
                    radius: 16
                    color: page.win.surface
                    border.color: backend.activeRole.id === modelData.id ? theme.accent : page.win.line
                    ColumnLayout {
                        id: roleCardCol
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 6
                        GridLayout {
                            Layout.fillWidth: true
                            columns: page.win.narrowLayout ? 1 : 2
                            columnSpacing: 8
                            rowSpacing: 6
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                Label { textFormat: Text.PlainText; text: String(modelData.glyph || "✦"); color: theme.accent; font.pixelSize: 16 }
                                Label {
                                    textFormat: Text.PlainText; Layout.fillWidth: true; wrapMode: Text.Wrap
                                    text: String(modelData.name || "") + " — " + String(modelData.title || "")
                                    color: theme.foreground; font.bold: true; font.pixelSize: 13
                                }
                            }
                            Flow {
                                Layout.fillWidth: page.win.narrowLayout
                                spacing: 6
                                MareaButton {
                                    text: qsTr("Usar")
                                    highlighted: backend.activeRole.id === modelData.id
                                    enabled: backend.activeRole.id !== modelData.id
                                    onClicked: backend.setSessionRole(modelData.id)
                                }
                                MareaButton {
                                    text: qsTr("Editar")
                                    onClicked: page.win.openRoleEditor(modelData)
                                }
                                MareaButton {
                                    visible: !modelData.builtin
                                    text: qsTr("Eliminar")
                                    onClicked: backend.deleteRole(modelData.id)
                                }
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 6
                            Rectangle {
                                width: rtTagLbl.implicitWidth + 12; height: 18; radius: 9
                                color: theme.light ? "#f3f4f6" : page.win.surfaceRaised
                                border.color: page.win.line
                                Label { id: rtTagLbl; anchors.centerIn: parent; textFormat: Text.PlainText; text: page.runtimeLabel(String(modelData.runtime || "auto")); color: page.win.accentInk; font.pixelSize: 9; font.bold: true }
                            }
                            Label { textFormat: Text.PlainText; text: page.win.effortLabel(String(modelData.reasoningEffort || "medium")); color: page.win.softText; font.pixelSize: 9 }
                        }
                        Label {
                            textFormat: Text.PlainText; Layout.fillWidth: true; wrapMode: Text.Wrap
                            text: String(modelData.instructions || "")
                            color: page.win.softText; font.pixelSize: 11
                        }
                    }
                }
            }
        }
    }
}
