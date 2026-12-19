import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts
import ".."

Flickable {
    id: page
    required property var win

    contentHeight: trayDashCol.implicitHeight + 16
    contentWidth: width
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

    FileDialog {
        id: trayDashFileDialog
        title: qsTr("Añadir archivo a Carpetas Tray")
        onAccepted: {
            if (selectedFile)
                backend.addTrayFile(String(selectedFile))
        }
    }

    ColumnLayout {
        id: trayDashCol
        width: page.width
        spacing: 14

        // Kiln Studio Dotted Canvas Stage framing the Frosted Glass Folders cleanly (single outer stage, zero triple boxes)
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: Math.max(page.height - 16, kilnStageCol.implicitHeight + 32)
            radius: 22
            color: theme.light ? "#14161b" : "#111216"
            border.color: theme.light ? "#2a2d35" : page.win.line
            border.width: 1
            clip: true

            Canvas {
                anchors.fill: parent
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()
                onPaint: {
                    const ctx = getContext("2d")
                    ctx.clearRect(0, 0, width, height)
                    ctx.fillStyle = "rgba(255,255,255,0.065)"
                    const step = 18
                    for (let x = 14; x < width; x += step) {
                        for (let y = 14; y < height; y += step) {
                            ctx.beginPath()
                            ctx.arc(x, y, 1.0, 0, Math.PI * 2, false)
                            ctx.fill()
                        }
                    }
                }
            }

            ColumnLayout {
                id: kilnStageCol
                anchors.fill: parent
                anchors.margins: 18
                spacing: 16

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Label {
                            textFormat: Text.PlainText
                            text: qsTr("Espacio de carpetas Kiln")
                            color: "#f4f5f7"
                            font.pixelSize: 15
                            font.weight: Font.Bold
                        }
                        Label {
                            textFormat: Text.PlainText
                            text: qsTr("Clasifica Docs, Imágenes, Música y Vídeos. Arrastra cualquier carpeta o archivo al escritorio para extraerlo y limpiar Tray.")
                            color: "#a1a6b0"
                            font.pixelSize: 11
                            wrapMode: Text.Wrap
                            Layout.fillWidth: true
                        }
                    }
                    Rectangle {
                        radius: 14
                        color: Qt.rgba(1, 1, 1, 0.06)
                        border.color: Qt.rgba(1, 1, 1, 0.14)
                        implicitWidth: storageCol.implicitWidth + 28
                        implicitHeight: storageCol.implicitHeight + 16
                        Column {
                            id: storageCol
                            anchors.centerIn: parent
                            spacing: 2
                            Label { textFormat: Text.PlainText; text: qsTr("CAPACIDAD TRAY"); color: "#8e94a0"; font.pixelSize: 8; font.bold: true }
                            Label { textFormat: Text.PlainText; text: qsTr("%1 elementos").arg(backend.tray.length); color: "#ffffff"; font.pixelSize: 14; font.bold: true }
                        }
                    }
                }

                DropTrayShelf {
                    Layout.fillWidth: true
                    transparentShell: true
                    trayItems: backend.tray
                    ink: "#f4f5f7"
                    muted: "#9ca3af"
                    rim: "#2d313c"
                    cardFill: "#161920"
                    buttonFill: "#191c24"
                    hoverFill: "#232834"
                    selectedFill: "#262d3c"
                    accentInk: theme.accent
                    radiusPx: 16
                    onFilesDropped: urls => page.win.handleTrayDropUrls(urls)
                    onPickFileRequested: trayDashFileDialog.open()
                    onPasteClipboardRequested: backend.pasteTrayFromClipboard()
                    onAttachItemRequested: item => { if (item && item.path) backend.addSource(item.path) }
                    onAskWithItemRequested: item => {
                        if (item && item.path) backend.addSource(item.path)
                        page.win.navigate("overview")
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

                Item { Layout.fillHeight: true }

                // Kiln Flow Status Footer
                GridLayout {
                    Layout.fillWidth: true
                    columns: page.win.wideLayout ? 2 : 1
                    columnSpacing: 14
                    rowSpacing: 10
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: tipRow.implicitHeight + 20
                        radius: 14
                        color: Qt.rgba(1, 1, 1, 0.04)
                        border.color: Qt.rgba(1, 1, 1, 0.10)
                        RowLayout {
                            id: tipRow
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 10
                            Label { textFormat: Text.PlainText; text: "◈"; color: theme.accent; font.pixelSize: 16 }
                            Label {
                                Layout.fillWidth: true
                                wrapMode: Text.Wrap
                                textFormat: Text.PlainText
                                color: "#c4c8d0"
                                font.pixelSize: 10
                                text: qsTr("Arrastra archivos desde tu PC hacia cualquier bolsillo o usa + Archivo / Pegar. Al arrastrar fuera hacia tu gestor de archivos, los elementos soltados se limpian automáticamente.")
                            }
                        }
                    }
                    Rectangle {
                        Layout.preferredWidth: page.win.wideLayout ? 260 : -1
                        Layout.fillWidth: !page.win.wideLayout
                        implicitHeight: tipRow.implicitHeight + 20
                        radius: 14
                        color: Qt.rgba(1, 1, 1, 0.06)
                        border.color: Qt.rgba(1, 1, 1, 0.14)
                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 10
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Label { textFormat: Text.PlainText; text: qsTr("Usar en Kurove AI"); color: "#ffffff"; font.pixelSize: 11; font.bold: true }
                                Label { textFormat: Text.PlainText; text: qsTr("Adjunta archivos a la sesión"); color: "#8e94a0"; font.pixelSize: 9 }
                            }
                            MareaButton { text: qsTr("Ir a Contexto →"); onClicked: page.win.navigate("brain") }
                        }
                    }
                }
            }
        }
    }
}
