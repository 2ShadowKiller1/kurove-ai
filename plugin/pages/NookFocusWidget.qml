import QtQuick
import QtQuick.Layouts
import qs.Commons

NookWidgetFrame {
  id: widget
  objectName: "nookFocusWidget"
  glyph: "󰔟"
  title: "Enfoque"
  badgeText: widget.app.focusPhase
  accentRim: widget.app.focusRunning

  readonly property string clockText: {
    const s = Math.max(0, widget.app.focusRemainingSec)
    const m = Math.floor(s / 60)
    const r = s % 60
    return (m < 10 ? "0" : "") + m + ":" + (r < 10 ? "0" : "") + r
  }
  readonly property real progress: widget.app.focusPresetSec > 0
    ? Math.max(0, Math.min(1, 1.0 - (widget.app.focusRemainingSec / widget.app.focusPresetSec)))
    : 0

  RowLayout {
    Layout.fillWidth: true
    spacing: Style.space(8)

    MareaKit.Label {
      objectName: "nookFocusClock"
      app: widget.app
      text: widget.clockText
      font.pixelSize: Style.space(24)
      font.bold: true
      color: widget.app.focusRunning ? widget.app.rawAccent : widget.app.ink
    }

    Item { Layout.fillWidth: true }

    MareaKit.KitButton {
      objectName: "nookFocusToggleBtn"
      app: widget.app
      glyph: widget.app.focusRunning ? "󰏤" : "󰐊"
      text: widget.app.focusRunning ? "Pausar" : "Iniciar"
      primary: !widget.app.focusRunning
      selected: widget.app.focusRunning
      horizontalPadding: Style.space(9)
      verticalPadding: Style.space(4)
      onClicked: widget.app.toggleFocusRunning()
    }
    MareaKit.KitButton {
      objectName: "nookFocusResetBtn"
      app: widget.app
      glyph: "󰜉"
      quiet: true
      horizontalPadding: Style.space(5)
      verticalPadding: Style.space(4)
      accessibleLabel: "Reiniciar temporizador"
      onClicked: widget.app.resetFocusTimer()
    }
  }

  Rectangle {
    Layout.fillWidth: true
    Layout.preferredHeight: Style.space(3)
    radius: widget.app.shape === "square" ? 0 : height / 2
    color: widget.app.buttonFill
    Rectangle {
      width: parent.width * widget.progress
      height: parent.height
      radius: parent.radius
      color: widget.app.rawAccent
      Behavior on width { NumberAnimation { duration: Style.duration(220); easing.type: Easing.OutCubic } }
    }
  }

  Flow {
    Layout.fillWidth: true
    spacing: Style.space(4)
    Repeater {
      model: [
        { min: 25, phase: "Enfoque", label: "25m Enfoque" },
        { min: 5, phase: "Pausa", label: "5m Pausa" },
        { min: 15, phase: "Descanso", label: "15m Descanso" }
      ]
      MareaKit.KitButton {
        required property var modelData
        app: widget.app
        text: modelData.label
        selected: widget.app.focusPresetSec === modelData.min * 60 && widget.app.focusPhase === modelData.phase
        quiet: !(widget.app.focusPresetSec === modelData.min * 60 && widget.app.focusPhase === modelData.phase)
        horizontalPadding: Style.space(6)
        verticalPadding: Style.space(2)
        onClicked: widget.app.setFocusPreset(modelData.min, modelData.phase)
      }
    }
  }
}
