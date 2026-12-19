import QtQuick
import QtQuick.Layouts
import qs.Commons
import ".." as Marea

Flickable {
  id: page
  required property var app

  implicitHeight: Math.min(trayCol.implicitHeight, app.pageMaxHeight)
  contentHeight: trayCol.implicitHeight
  contentWidth: width
  clip: true
  boundsBehavior: Flickable.StopAtBounds

  ColumnLayout {
    id: trayCol
    width: parent.width
    spacing: Style.space(6)

    Marea.DropTrayShelf {
      id: trayShelf
      Layout.fillWidth: true
      trayItems: page.app.trayItems
      ink: page.app.ink
      muted: page.app.muted
      rim: page.app.rim
      cardFill: page.app.cardFill
      buttonFill: page.app.buttonFill
      hoverFill: page.app.hoverFill
      selectedFill: page.app.selectedFill
      accentInk: page.app.accentInk
      radiusPx: page.app.shape === "square" ? 0 : Style.space(16)
      onDraggingOutChanged: page.app.trayDraggingOut = draggingOut
      onDropActiveChanged: page.app.trayShelfDragActive = dropActive
      onFolderDrawerOpenChanged: page.app.trayFolderOpen = folderDrawerOpen
      Component.onDestruction: {
        page.app.trayDraggingOut = false
        page.app.trayShelfDragActive = false
        page.app.trayFolderOpen = false
      }
      onFilesDropped: urls => page.app.handleDropUrls(urls)
      onPickFileRequested: {
        if (page.app.fileBrowserOpen) page.app.fileBrowserOpen = false
        else page.app.openBrowserAt("")
      }
      onPasteClipboardRequested: page.app.pasteFromClipboard()
      onAttachItemRequested: item => page.app.mutateStore({ op: "add_source", path: item.path, sessionId: page.app.activeSessionId })
      onAskWithItemRequested: item => {
        page.app.mutateStore({ op: "add_source", path: item.path, sessionId: page.app.activeSessionId })
        page.app.page = "assistant"
        page.app.restoreDraft("Analiza «" + item.name + "» citando [Fuente: " + item.name + "]: ")
      }
      onCopyItemRequested: item => page.app.copyTrayItem(item)
      onRemoveItemRequested: tid => page.app.mutateStore({ op: "remove_tray_item", trayId: tid })
      onRemoveBatchRequested: ids => page.app.mutateStore({ op: "remove_tray_batch", trayIds: ids })
      onClearRequested: page.app.mutateStore({ op: "clear_tray" })
    }

    // Inline file picker kept strictly inside Tray (never jumps to Contexto)
    Rectangle {
      id: trayFileBrowser
      objectName: "trayInlineFileBrowser"
      visible: page.app.fileBrowserOpen
      Layout.fillWidth: true
      implicitHeight: trayBrowserCol.implicitHeight + Style.space(12)
      radius: page.app.shape === "square" ? 0 : Style.space(12)
      color: page.app.cardFill
      border.color: page.app.accentInk
      border.width: 1

      ColumnLayout {
        id: trayBrowserCol
        anchors.fill: parent
        anchors.margins: Style.space(7)
        spacing: Style.space(5)

        Flow {
          Layout.fillWidth: true
          spacing: Style.space(4)
          MareaKit.KitButton { app: page.app; text: "Subir"; quiet: true; onClicked: page.app.openBrowserAt(page.app.dirListing.parent) }
          MareaKit.KitButton { app: page.app; text: "Inicio"; quiet: true; onClicked: page.app.openBrowserAt(page.app.dirListing.home) }
          MareaKit.KitButton { app: page.app; text: "Notas"; quiet: true; onClicked: page.app.openBrowserAt(page.app.dirListing.notesDir) }
          MareaKit.KitButton { app: page.app; text: "Cerrar"; quiet: true; onClicked: page.app.fileBrowserOpen = false }
        }

        MareaKit.Label {
          app: page.app
          Layout.fillWidth: true
          text: String(page.app.dirListing.path || "")
          color: page.app.muted
          font.pixelSize: Style.space(10)
          elide: Text.ElideMiddle
        }

        ListView {
          Layout.fillWidth: true
          Layout.preferredHeight: Math.min(Style.space(160), Math.max(Style.space(42), contentHeight))
          clip: true
          model: page.app.dirListing.entries || []
          MareaKit.Label {
            anchors.centerIn: parent
            visible: parent.count === 0
            text: "Carpeta vacía o cargando entradas…"
            color: page.app.muted
            font.pixelSize: Style.space(10)
          }
          delegate: MareaKit.KitButton {
            required property var modelData
            width: ListView.view.width
            quiet: true
            glyph: modelData.isDir ? "󰉋" : "󰈙"
            text: modelData.name + (modelData.isDir ? "/" : (" (" + modelData.sizeBytes + " B)"))
            onClicked: {
              if (modelData.isDir) page.app.openBrowserAt(modelData.path)
              else {
                page.app.mutateStore({ op: "add_tray_file", path: modelData.path })
                page.app.fileBrowserOpen = false
              }
            }
          }
        }
      }
    }

    MareaKit.Label {
      app: page.app
      visible: page.app.coreFeedback !== ""
      Layout.fillWidth: true
      text: page.app.coreFeedback
      color: page.app.accentInk
      font.pixelSize: Style.space(10)
      wrapMode: Text.Wrap
    }
  }
}
