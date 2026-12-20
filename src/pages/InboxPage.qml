import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Flickable {
    id: page
    required property var win

    contentHeight: inboxCol.implicitHeight
    contentWidth: width
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    ColumnLayout {
        id: inboxCol
        width: parent.width
        spacing: 10

        GridLayout {
            Layout.fillWidth: true
            columns: page.win.narrowLayout ? 1 : 2
            columnSpacing: 8
            rowSpacing: 6
            Label {
                textFormat: Text.PlainText
                Layout.fillWidth: true
                text: qsTr("Solicitudes de acción")
                color: theme.foreground
                font.pixelSize: 14
                font.bold: true
            }
            MareaButton {
                objectName: "clearResolvedButton"
                visible: backend.approvals.length > 0
                text: qsTr("Limpiar resueltas")
                onClicked: backend.clearResolvedApprovals()
            }
        }

        Label {
            textFormat: Text.PlainText
            visible: backend.approvals.length === 0
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: qsTr("No hay solicitudes pendientes ni recientes.")
            color: page.win.softText
            font.pixelSize: 12
        }

        Repeater {
            model: backend.approvals
            delegate: Rectangle {
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: dAprCol.implicitHeight + 24
                radius: 13
                color: page.win.surface
                border.color: modelData.status === "pending" ? page.win.warm : page.win.line
                ColumnLayout {
                    id: dAprCol
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 6
                    RowLayout {
                        Layout.fillWidth: true
                        Label {
                            textFormat: Text.PlainText
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            text: String(modelData.roleName || "Kurove AI") + " · " + String(modelData.title || "")
                            color: theme.foreground
                            font.bold: true
                        }
                        Label {
                            textFormat: Text.PlainText
                            text: page.win.approvalStatusLabel(modelData.status)
                            color: modelData.status === "pending" ? page.win.warm : page.win.softText
                            font.pixelSize: 10
                        }
                    }
                    Label {
                        textFormat: Text.PlainText
                        visible: Boolean(modelData.reason) && String(modelData.reason || "") !== String(modelData.preview || "")
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        text: String(modelData.reason || "")
                        color: page.win.softText
                        font.pixelSize: 10
                    }
                    Label {
                        textFormat: Text.PlainText
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        text: String(modelData.preview || "")
                        color: theme.foreground
                        font.pixelSize: 11
                    }
                    Label {
                        textFormat: Text.PlainText
                        visible: Boolean(modelData.resultMessage)
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        text: String(modelData.resultMessage || "")
                        color: page.win.softText
                        font.pixelSize: 10
                    }
                    Flow {
                        visible: modelData.status === "pending"
                        Layout.fillWidth: true
                        spacing: 8
                        MareaButton {
                            primary: true
                            text: qsTr("Aprobar y ejecutar")
                            onClicked: backend.approve(modelData.id)
                        }
                        MareaButton {
                            text: qsTr("Rechazar")
                            onClicked: backend.dismissApproval(modelData.id)
                        }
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
            delegate: ColumnLayout {
                required property var modelData
                Layout.fillWidth: true
                spacing: 2
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    Label {
                        textFormat: Text.PlainText
                        Layout.fillWidth: true
                        text: String(modelData.title || "")
                        color: theme.foreground
                        font.pixelSize: 11
                        font.bold: true
                        elide: Text.ElideRight
                    }
                    Label {
                        textFormat: Text.PlainText
                        text: String(modelData.timestamp || "").slice(0, 19)
                        color: page.win.softText
                        font.pixelSize: 10
                    }
                }
                Label {
                    textFormat: Text.PlainText
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    text: String(modelData.result || "")
                    color: page.win.softText
                    font.pixelSize: 10
                }
            }
        }
    }
}
