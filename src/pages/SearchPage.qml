import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Flickable {
    id: page
    required property var win

    contentHeight: searchCol.implicitHeight
    contentWidth: width
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    ColumnLayout {
        id: searchCol
        width: parent.width
        spacing: 10
        readonly property var hits: page.win.searchDisplayHits()

        Label {
            textFormat: Text.PlainText
            visible: backend.searchWorking
            Layout.fillWidth: true
            text: qsTr("Buscando en historial y notas…")
            color: page.win.accentInk
            font.pixelSize: 11
        }

        Repeater {
            model: searchCol.hits
            delegate: Rectangle {
                required property var modelData
                required property int index
                Layout.fillWidth: true
                implicitHeight: searchCardGrid.implicitHeight + 24
                radius: 12
                color: page.win.surface
                border.color: page.win.line
                GridLayout {
                    id: searchCardGrid
                    anchors.fill: parent
                    anchors.margins: 12
                    columns: page.win.narrowLayout ? 1 : 2
                    columnSpacing: 10
                    rowSpacing: 8
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        Label {
                            textFormat: Text.PlainText
                            text: modelData.icon
                            color: theme.accent
                            font.pixelSize: 16
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 3
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                Rectangle {
                                    visible: Boolean(modelData.kindLabel)
                                    implicitWidth: kindBadgeLbl.implicitWidth + 10
                                    implicitHeight: kindBadgeLbl.implicitHeight + 4
                                    radius: 6
                                    color: page.win.selectedFill
                                    Label {
                                        id: kindBadgeLbl
                                        textFormat: Text.PlainText
                                        anchors.centerIn: parent
                                        text: String(modelData.kindLabel || "")
                                        color: page.win.accentInk
                                        font.pixelSize: 9
                                        font.bold: true
                                    }
                                }
                                Label {
                                    textFormat: Text.PlainText
                                    Layout.fillWidth: true
                                    text: modelData.title
                                    color: theme.foreground
                                    font.bold: true
                                    elide: Text.ElideRight
                                }
                            }
                            Label {
                                textFormat: Text.PlainText
                                Layout.fillWidth: true
                                wrapMode: Text.Wrap
                                maximumLineCount: 3
                                elide: Text.ElideRight
                                text: modelData.detail
                                color: page.win.softText
                                font.pixelSize: 10
                            }
                        }
                    }
                    MareaButton {
                        objectName: "searchHitAction-" + index
                        text: modelData.actionLabel
                        onClicked: page.win.openSearchHit(modelData)
                    }
                }
            }
        }

        Label {
            textFormat: Text.PlainText
            objectName: "searchEmptyState"
            visible: searchCol.hits.length === 0 && !backend.searchWorking
            Layout.alignment: Qt.AlignHCenter | Qt.AlignTop
            Layout.topMargin: 28
            text: qsTr("No hay resultados para esta búsqueda.")
            color: page.win.softText
            font.pixelSize: 12
        }
    }
}
