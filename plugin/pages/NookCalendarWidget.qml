import QtQuick
import QtQuick.Layouts
import qs.Commons

NookWidgetFrame {
  id: widget
  objectName: "nookCalendarWidget"
  showHeader: false

  property int dayOffset: 0
  readonly property date selectedDate: {
    const base = widget.app.clockDate
    return new Date(base.getFullYear(), base.getMonth(), base.getDate() + dayOffset)
  }
  readonly property string selectedIso: {
    const d = selectedDate
    const m = d.getMonth() + 1
    const day = d.getDate()
    return d.getFullYear() + "-" + (m < 10 ? "0" : "") + m + "-" + (day < 10 ? "0" : "") + day
  }
  readonly property string monthLabel: {
    const raw = selectedDate.toLocaleDateString(widget.app.locale, "MMM").replace(".", "")
    return raw.length > 0 ? raw.charAt(0).toUpperCase() + raw.slice(1) : raw
  }
  readonly property bool isTodaySelected: dayOffset === 0
  readonly property var dayStrip: {
    const base = selectedDate
    return [-2, -1, 0, 1, 2].map(delta => {
      const d = new Date(base.getFullYear(), base.getMonth(), base.getDate() + delta)
      const dayNum = d.getDate()
      const wd = d.toLocaleDateString(widget.app.locale, "ddd").replace(".", "").toUpperCase().slice(0, 3)
      const isNow = d.getFullYear() === widget.app.clockDate.getFullYear()
        && d.getMonth() === widget.app.clockDate.getMonth()
        && d.getDate() === widget.app.clockDate.getDate()
      return {
        offset: widget.dayOffset + delta,
        rel: delta,
        dayText: (dayNum < 10 ? "0" : "") + dayNum,
        weekday: wd,
        isSelected: delta === 0,
        isToday: isNow
      }
    })
  }
  readonly property var dayEvents: {
    const items = []
    const calEvents = widget.app.asList(widget.app.connectorsInfo?.calendar?.events)
    for (let i = 0; i < calEvents.length && items.length < 3; i++) {
      const ev = calEvents[i]
      if (String(ev.date || "") === widget.selectedIso) {
        items.push({
          kind: "calendar",
          glyph: "󰃭",
          title: String(ev.title || "Evento"),
          meta: ev.allDay ? "Todo el día" : String(ev.time || "")
        })
      }
    }
    if (widget.isTodaySelected) {
      const rems = widget.app.asList(widget.app.reminders)
      for (let i = 0; i < rems.length && items.length < 2; i++) {
        const r = rems[i]
        items.push({
          kind: "reminder",
          glyph: "󰢌",
          title: String(r.label || "Recordatorio"),
          meta: String(r.atTime || r.remaining || "")
        })
      }
    }
    const todos = widget.app.asList(widget.app.todos)
    for (let i = 0; i < todos.length && items.length < 3; i++) {
      const t = todos[i]
      if (t.done) continue
      if ((t.dueDate && t.dueDate === widget.selectedIso) || (!t.dueDate && widget.isTodaySelected && items.length < 2)) {
        items.push({
          kind: "todo",
          glyph: "󰄬",
          title: String(t.text || ""),
          meta: t.priority === "high" ? "Prioridad" : "Pendiente"
        })
      }
    }
    const rtns = widget.app.asList(widget.app.routines)
    for (let i = 0; i < rtns.length && items.length < 3; i++) {
      const rt = rtns[i]
      if (rt.enabled && rt.scheduleKind !== "manual" && widget.isTodaySelected) {
        items.push({
          kind: "routine",
          glyph: "󰑐",
          title: String(rt.name || "Rutina"),
          meta: String(rt.scheduleValue || "")
        })
      }
    }
    return items
  }

  // Top NotchNook-style Month + Fading Horizontal Day Strip.
  RowLayout {
    Layout.fillWidth: true
    spacing: Style.space(8)

    // Bold Month indicator (click resets to Today).
    Item {
      Layout.alignment: Qt.AlignVCenter
      implicitWidth: monthLbl.implicitWidth + Style.space(2)
      implicitHeight: Style.space(30)

      MareaKit.Label {
        id: monthLbl
        app: widget.app
        anchors.verticalCenter: parent.verticalCenter
        text: widget.monthLabel
        font.pixelSize: Style.space(20)
        font.bold: true
        color: widget.app.ink
      }
      Rectangle {
        visible: !widget.isTodaySelected
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        width: Style.space(18)
        height: 2
        radius: 1
        color: widget.app.accentInk
      }
      MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: widget.dayOffset = 0
      }
    }

    // Horizontal day strip with smooth edge opacity fade.
    RowLayout {
      Layout.fillWidth: true
      Layout.alignment: Qt.AlignVCenter
      spacing: Style.space(2)

      MareaKit.KitButton {
        app: widget.app
        glyph: "‹"
        quiet: true
        horizontalPadding: Style.space(3)
        verticalPadding: Style.space(2)
        accessibleLabel: "Día anterior"
        onClicked: widget.dayOffset--
      }

      Row {
        Layout.fillWidth: true
        spacing: Style.space(4)
        Repeater {
          model: widget.dayStrip
          Item {
            required property var modelData
            readonly property real distOpacity: modelData.isSelected ? 1.0 : (Math.abs(modelData.rel) === 1 ? 0.56 : 0.28)
            width: Math.max(Style.space(22), Math.floor((parent.width - Style.space(12)) / 5))
            height: Style.space(34)
            opacity: distOpacity
            scale: modelData.isSelected ? 1.04 : 0.96

            Behavior on opacity { NumberAnimation { duration: Style.duration(170); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }
            Behavior on scale { NumberAnimation { duration: Style.duration(170); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }

            Column {
              anchors.centerIn: parent
              spacing: 1
              MareaKit.Label {
                app: widget.app
                anchors.horizontalCenter: parent.horizontalCenter
                text: modelData.weekday
                font.pixelSize: Style.space(8)
                font.weight: Font.DemiBold
                color: modelData.isSelected ? (modelData.isToday ? widget.app.accentInk : widget.app.ink) : widget.app.muted
              }
              MareaKit.Label {
                app: widget.app
                anchors.horizontalCenter: parent.horizontalCenter
                text: modelData.dayText
                font.pixelSize: Style.space(15)
                font.bold: true
                color: modelData.isSelected ? widget.app.rawAccent : widget.app.ink
                Behavior on color { ColorAnimation { duration: Style.duration(150) } }
              }
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: widget.dayOffset = modelData.offset
            }
          }
        }
      }

      MareaKit.KitButton {
        app: widget.app
        glyph: "›"
        quiet: true
        horizontalPadding: Style.space(3)
        verticalPadding: Style.space(2)
        accessibleLabel: "Día siguiente"
        onClicked: widget.dayOffset++
      }
    }
  }

  // Contextual daily items or sleek "Nada para hoy" state.
  Item {
    Layout.fillWidth: true
    implicitHeight: widget.dayEvents.length > 0 ? eventsCol.implicitHeight : emptyAgendaRow.implicitHeight + Style.space(10)

    ColumnLayout {
      id: eventsCol
      visible: widget.dayEvents.length > 0
      anchors.left: parent.left
      anchors.right: parent.right
      spacing: Style.space(3)

      Repeater {
        model: widget.dayEvents
        RowLayout {
          required property var modelData
          Layout.fillWidth: true
          spacing: Style.space(5)
          MareaKit.Label {
            app: widget.app
            text: modelData.glyph
            font.family: Style.font.family
            font.pixelSize: Style.space(11)
            color: modelData.kind === "reminder" ? widget.app.warnTint : widget.app.accentInk
          }
          MareaKit.Label {
            app: widget.app
            Layout.fillWidth: true
            text: modelData.title
            font.pixelSize: Style.space(11)
            elide: Text.ElideRight
          }
          MareaKit.Label {
            app: widget.app
            text: modelData.meta
            color: widget.app.muted
            font.pixelSize: Style.space(10)
          }
        }
      }
    }

    RowLayout {
      id: emptyAgendaRow
      visible: widget.dayEvents.length === 0
      anchors.centerIn: parent
      spacing: Style.space(6)
      MareaKit.Label {
        app: widget.app
        text: "󰃭"
        font.family: Style.font.family
        font.pixelSize: Style.space(13)
        color: widget.app.muted
      }
      MareaKit.Label {
        app: widget.app
        text: widget.isTodaySelected
          ? "Nada para hoy"
          : ("Sin eventos · " + widget.selectedDate.toLocaleDateString(widget.app.locale, "d MMM"))
        color: widget.app.muted
        font.pixelSize: Style.space(11)
      }
    }

    MouseArea {
      visible: widget.dayEvents.length === 0
      anchors.fill: parent
      cursorShape: Qt.PointingHandCursor
      onClicked: widget.app.page = "agenda"
    }
  }
}
