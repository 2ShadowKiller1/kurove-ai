import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: notchSurface
    objectName: "notchSurface"
    required property var win

    Rectangle {
        anchors.fill: parent
        anchors.margins: 4
        radius: notchSurface.win.surfaceMode === 0 ? 40 : 27
        color: notchSurface.win.surface
        border.color: notchExpandBtn.activeFocus ? theme.accent : notchSurface.win.line
        border.width: notchExpandBtn.activeFocus ? 2 : 1
        Behavior on radius { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }
    }

    Item {
        id: notchExpandBtn
        objectName: "notchExpandButton"
        anchors.fill: parent
        enabled: notchSurface.win.surfaceMode === 0
        activeFocusOnTab: notchSurface.win.surfaceMode === 0
        Accessible.role: Accessible.Button
        Accessible.name: qsTr("Expandir notch")
        Keys.onReturnPressed: event => {
            if (notchSurface.win.surfaceMode === 0) {
                notchSurface.win.setSurfaceMode(1)
                event.accepted = true
            }
        }
        Keys.onSpacePressed: event => {
            if (notchSurface.win.surfaceMode === 0) {
                notchSurface.win.setSurfaceMode(1)
                event.accepted = true
            }
        }
        MouseArea {
            anchors.fill: parent
            enabled: notchSurface.win.surfaceMode === 0
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: notchSurface.win.setSurfaceMode(1)
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: notchSurface.win.surfaceMode === 0 ? 22 : 18
        anchors.rightMargin: notchSurface.win.surfaceMode === 0 ? 20 : 18
        anchors.topMargin: notchSurface.win.surfaceMode === 0 ? 8 : 14
        anchors.bottomMargin: notchSurface.win.surfaceMode === 0 ? 8 : 14
        spacing: notchSurface.win.surfaceMode === 0 ? 0 : 11

        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: notchSurface.win.surfaceMode === 0 ? 64 : 34
            spacing: 10

            Rectangle {
                Layout.preferredWidth: 33
                Layout.preferredHeight: 33
                radius: 12
                color: theme.accent
                opacity: 0.16
                Label {
                    textFormat: Text.PlainText
                    anchors.centerIn: parent
                    text: "≈"
                    color: theme.accent
                    font.pixelSize: 23
                    font.bold: true
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1
                Label {
                    textFormat: Text.PlainText
                    text: notchSurface.win.surfaceMode === 0 ? "Kurove" : String(backend.activeSession.name || "Kurove")
                    color: theme.foreground
                    font.pixelSize: notchSurface.win.surfaceMode === 0 ? 12 : 13
                    font.weight: Font.DemiBold
                }
                Label {
                    textFormat: Text.PlainText
                    text: backend.pendingCount > 0 ? qsTr("%1 pendiente").arg(backend.pendingCount)
                         : backend.working ? qsTr("Consultando Codex…")
                         : String(backend.activeRole.name || "Kurove AI")
                    color: backend.pendingCount > 0 ? notchSurface.win.warm : notchSurface.win.softText
                    font.pixelSize: 10
                    visible: notchSurface.win.surfaceMode === 1
                }
            }
            Rectangle {
                objectName: "notchCollapseButton"
                visible: notchSurface.win.surfaceMode === 1
                Layout.preferredWidth: 29
                Layout.preferredHeight: 29
                radius: 10
                color: notchSurface.win.surfaceRaised
                border.color: activeFocus ? theme.accent : notchSurface.win.line
                border.width: activeFocus ? 2 : 1
                activeFocusOnTab: notchSurface.win.surfaceMode === 1
                Accessible.role: Accessible.Button
                Accessible.name: qsTr("Contraer notch")
                Keys.onReturnPressed: event => {
                    notchSurface.win.setSurfaceMode(0)
                    event.accepted = true
                }
                Keys.onSpacePressed: event => {
                    notchSurface.win.setSurfaceMode(0)
                    event.accepted = true
                }
                Label {
                    textFormat: Text.PlainText
                    anchors.centerIn: parent
                    text: "⌃"
                    color: notchSurface.win.softText
                    font.pixelSize: 13
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: notchSurface.win.setSurfaceMode(0)
                }
            }
        }

        RowLayout {
            visible: notchSurface.win.surfaceMode === 1
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 10

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: 16
                color: notchSurface.win.surfaceRaised
                border.color: notchSurface.win.line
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
                        color: notchSurface.win.softText
                        font.pixelSize: 10
                    }
                    RowLayout {
                        spacing: 8
                        MareaButton {
                            visible: backend.pendingCount > 0
                            primary: true
                            text: qsTr("Aprobar")
                            onClicked: backend.approve()
                        }
                        MareaButton {
                            text: qsTr("Abrir espacio")
                            onClicked: notchSurface.win.setSurfaceMode(2)
                        }
                    }
                }
            }
        }
    }
}
