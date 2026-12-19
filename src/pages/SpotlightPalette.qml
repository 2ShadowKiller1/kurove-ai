import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Popup {
    id: spot
    required property var win
    objectName: "spotlightPalette"
    modal: true
    focus: true
    anchors.centerIn: Overlay.overlay
    width: Math.min(540, win.width - 32)
    padding: 16

    background: Rectangle {
        radius: 20
        color: theme.light ? "#ffffff" : win.surface
        border.color: theme.accent
        border.width: 1.5
    }

    onOpened: {
        spotField.text = ""
        spotField.forceActiveFocus()
    }

    readonly property var quickCommands: [
        { title: qsTr("Ir a Inicio"), sub: qsTr("Panel bento y widgets"), section: "overview" },
        { title: qsTr("Ir a Calendario"), sub: qsTr("Time-blocking, eventos y Apple/Google"), section: "calendar" },
        { title: qsTr("Ir a Carpetas"), sub: qsTr("Carpetas Kiln y Quick Look"), section: "tray" },
        { title: qsTr("Ir a Vida & Finanzas"), sub: qsTr("Tareas por pilar, Hábitos, Pomodoro, Finanzas y Salud"), section: "life" },
        { title: qsTr("Ir a Notas Pro & Contexto"), sub: qsTr("Markdown, trazo libre, fuentes y red neuronal"), section: "brain" },
        { title: qsTr("Ir a Cuentas & Respaldo"), sub: qsTr("Omarchy / Apple / Google y Delta Backups"), section: "connectors" }
    ]

    ColumnLayout {
        width: parent.width
        spacing: 10

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Label { textFormat: Text.PlainText; text: "⌕"; color: theme.accent; font.pixelSize: 16; font.bold: true }
            MareaField {
                id: spotField
                objectName: "spotlightInput"
                Layout.fillWidth: true
                placeholderText: qsTr("Spotlight Kurove: busca notas, tareas, archivos o secciones…")
                onTextEdited: {
                    if (text.trim().length > 0) backend.runSearch(text.trim())
                    else backend.clearSearch()
                }
                onAccepted: {
                    if (text.trim().length > 0) {
                        win.updateSearchQuery(text.trim(), true)
                        win.navigate("search")
                        spot.close()
                    }
                }
            }
            MareaButton { text: "Esc"; onClicked: spot.close() }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4
            Repeater {
                model: {
                    const q = spotField.text.trim().toLowerCase()
                    if (q.length > 0 && backend.searchResults.length > 0)
                        return backend.searchResults.slice(0, 6).map(h => ({
                            title: String(h.title || ""),
                            sub: String(h.snippet || h.kind || ""),
                            section: (h.kind === "note" || h.kind === "source") ? "brain" : (h.kind === "routine" ? "routines" : "overview")
                        }))
                    return spot.quickCommands.filter(c => !q || c.title.toLowerCase().indexOf(q) !== -1 || c.sub.toLowerCase().indexOf(q) !== -1)
                }
                delegate: Rectangle {
                    required property var modelData
                    Layout.fillWidth: true
                    height: 40
                    radius: 10
                    color: sHover.hovered ? win.hoverFill : win.surfaceRaised
                    HoverHandler { id: sHover }
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12; anchors.rightMargin: 12
                        Label { textFormat: Text.PlainText; text: modelData.title; color: theme.foreground; font.pixelSize: 12; font.bold: true }
                        Label { Layout.fillWidth: true; textFormat: Text.PlainText; text: modelData.sub; color: win.softText; font.pixelSize: 10; elide: Text.ElideRight; horizontalAlignment: Text.AlignRight }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            win.navigate(modelData.section)
                            spot.close()
                        }
                    }
                }
            }
        }
    }
}
