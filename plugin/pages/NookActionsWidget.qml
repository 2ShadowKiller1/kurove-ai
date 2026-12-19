import QtQuick
import QtQuick.Layouts
import qs.Commons

NookWidgetFrame {
  id: widget
  objectName: "nookActionsWidget"
  glyph: "󰄀"
  title: "Acciones y sistema"
  badgeText: widget.app.pendingApprovalsCount > 0 ? (widget.app.pendingApprovalsCount + " pend.") : ""

  Flow {
    Layout.fillWidth: true
    spacing: Style.space(5)

    MareaKit.KitButton {
      app: widget.app
      visible: widget.app.pendingApprovalsCount > 0
      highlightWarn: true
      glyph: "󰄬"
      text: "Decisiones (" + widget.app.pendingApprovalsCount + ")"
      onClicked: widget.app.page = "decisions"
    }
    MareaKit.KitButton {
      app: widget.app
      glyph: "󰄀"
      text: "Captura"
      onClicked: widget.app.launch("omarchy-capture-screenshot")
    }
    MareaKit.KitButton {
      app: widget.app
      glyph: "󰊄"
      text: "Texto OCR"
      subtle: true
      onClicked: widget.app.launch("omarchy-capture-text")
    }
    MareaKit.KitButton {
      app: widget.app
      glyph: "󰑊"
      text: "Grabar"
      subtle: true
      onClicked: widget.app.launch("omarchy-capture-screenrecording")
    }
    MareaKit.KitButton {
      app: widget.app
      glyph: "󰈙"
      text: "Notas"
      subtle: true
      onClicked: widget.app.page = "context"
    }
  }

  RowLayout {
    Layout.fillWidth: true
    spacing: Style.space(6)
    MareaKit.KitButton {
      app: widget.app
      glyph: "󰖐"
      text: widget.app.weatherRunning ? "Actualizando clima…"
        : (widget.app.lastWeatherStatus !== "" ? widget.app.lastWeatherStatus : "Cargar clima")
      quiet: true
      horizontalPadding: Style.space(5)
      verticalPadding: Style.space(2)
      onClicked: widget.app.fetchWeather()
    }
    Item { Layout.fillWidth: true }
    MareaKit.Label {
      app: widget.app
      visible: widget.app.batteryStatus !== ""
      text: "󰁹 " + widget.app.batteryStatus
      color: widget.app.muted
      font.pixelSize: Style.space(10)
    }
  }
}
