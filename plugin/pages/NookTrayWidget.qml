import QtQuick
import QtQuick.Layouts
import qs.Commons

NookWidgetFrame {
  id: widget
  objectName: "nookTrayWidget"
  glyph: "󰆓"
  title: "Bandeja rápida"
  badgeText: widget.app.trayItems.length > 0 ? String(widget.app.trayItems.length) : ""

  RowLayout {
    Layout.fillWidth: true
    spacing: Style.space(4)
    MareaKit.KitButton {
      app: widget.app
      glyph: "󰅌"
      text: "Pegar"
      subtle: true
      horizontalPadding: Style.space(7)
      verticalPadding: Style.space(3)
      onClicked: widget.app.pasteFromClipboard()
    }
    MareaKit.KitButton {
      app: widget.app
      glyph: "󰆓"
      text: "Abrir Tray"
      quiet: true
      horizontalPadding: Style.space(7)
      verticalPadding: Style.space(3)
      onClicked: widget.app.page = "tray"
    }
    Item { Layout.fillWidth: true }
  }

  MareaKit.Label {
    app: widget.app
    visible: widget.app.trayItems.length === 0
    Layout.fillWidth: true
    text: "Suelta archivos aquí o pega un recorte del portapapeles."
    color: widget.app.muted
    font.pixelSize: Style.space(11)
    wrapMode: Text.Wrap
  }

  ColumnLayout {
    visible: widget.app.trayItems.length > 0
    Layout.fillWidth: true
    spacing: Style.space(3)
    Repeater {
      model: widget.app.asList(widget.app.trayItems).slice(0, 3)
      RowLayout {
        required property var modelData
        Layout.fillWidth: true
        spacing: Style.space(5)
        MareaKit.Label {
          app: widget.app
          text: modelData.kind === "snippet" ? "󰅍" : "󰈙"
          font.family: Style.font.family
          font.pixelSize: Style.space(11)
          color: widget.app.accentInk
        }
        MareaKit.Label {
          app: widget.app
          Layout.fillWidth: true
          text: String(modelData.name || modelData.preview || "Elemento")
          font.pixelSize: Style.space(11)
          elide: Text.ElideRight
        }
        MareaKit.KitButton {
          app: widget.app
          text: "Copiar"
          quiet: true
          horizontalPadding: Style.space(6)
          verticalPadding: Style.space(2)
          onClicked: widget.app.copyTrayItem(modelData)
        }
      }
    }
  }
}
