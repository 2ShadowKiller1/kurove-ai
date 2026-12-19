import QtQuick
import QtQuick.Layouts
import qs.Commons

NookWidgetFrame {
  id: widget
  objectName: "nookRemindersWidget"
  glyph: "󰢌"
  title: "Recordatorios"
  badgeText: widget.app.reminders.length > 0 ? String(widget.app.reminders.length) : ""

  property int selectedMinutes: 15

  function submitQuickReminder() {
    const txt = quickRemInput.text.trim()
    if (!txt || widget.app.reminderCreateRunning) return
    widget.app.scheduleReminder(String(widget.selectedMinutes), txt)
    quickRemInput.text = ""
  }

  RowLayout {
    Layout.fillWidth: true
    spacing: Style.space(4)
    MareaKit.KitTextField {
      id: quickRemInput
      objectName: "nookReminderInput"
      app: widget.app
      Layout.fillWidth: true
      placeholderText: "Recordar en " + widget.selectedMinutes + "m…"
      maximumLength: 140
      padding: Style.space(5)
      font.pixelSize: Style.space(11)
      onAccepted: widget.submitQuickReminder()
    }
    MareaKit.KitButton {
      objectName: "nookReminderSendBtn"
      app: widget.app
      glyph: "󰐕"
      primary: quickRemInput.text.trim() !== ""
      enabled: !widget.app.reminderCreateRunning && quickRemInput.text.trim() !== ""
      horizontalPadding: Style.space(6)
      verticalPadding: Style.space(4)
      accessibleLabel: "Programar recordatorio"
      onClicked: widget.submitQuickReminder()
    }
  }

  Flow {
    Layout.fillWidth: true
    spacing: Style.space(4)
    Repeater {
      model: [
        { min: 5, label: "5m" },
        { min: 15, label: "15m" },
        { min: 30, label: "30m" },
        { min: 60, label: "1h" }
      ]
      MareaKit.KitButton {
        required property var modelData
        app: widget.app
        text: modelData.label
        selected: widget.selectedMinutes === modelData.min
        quiet: widget.selectedMinutes !== modelData.min
        horizontalPadding: Style.space(7)
        verticalPadding: Style.space(2)
        onClicked: widget.selectedMinutes = modelData.min
      }
    }
    MareaKit.KitButton {
      app: widget.app
      visible: widget.app.reminders.length > 0
      text: "Limpiar"
      quiet: true
      horizontalPadding: Style.space(6)
      verticalPadding: Style.space(2)
      onClicked: widget.app.clearReminders()
    }
    MareaKit.KitButton {
      app: widget.app
      text: "Agenda"
      quiet: true
      horizontalPadding: Style.space(6)
      verticalPadding: Style.space(2)
      onClicked: widget.app.page = "agenda"
    }
  }

  MareaKit.Label {
    app: widget.app
    visible: widget.app.reminders.length === 0
    Layout.fillWidth: true
    text: widget.app.reminderListRunning ? "Consultando temporizadores…" : "Sin recordatorios activos en omarchy."
    color: widget.app.muted
    font.pixelSize: Style.space(11)
    elide: Text.ElideRight
  }

  ColumnLayout {
    visible: widget.app.reminders.length > 0
    Layout.fillWidth: true
    spacing: Style.space(3)
    Repeater {
      model: widget.app.asList(widget.app.reminders).slice(0, 3)
      RowLayout {
        required property var modelData
        Layout.fillWidth: true
        spacing: Style.space(5)
        Rectangle {
          width: Style.space(5); height: Style.space(5); radius: width / 2
          color: widget.app.warnTint
        }
        MareaKit.Label {
          app: widget.app
          Layout.fillWidth: true
          text: String(modelData.label || "Recordatorio")
          font.pixelSize: Style.space(11)
          elide: Text.ElideRight
        }
        MareaKit.Label {
          app: widget.app
          text: String(modelData.atTime || modelData.remaining || "")
          color: widget.app.muted
          font.pixelSize: Style.space(10)
        }
      }
    }
  }
}
