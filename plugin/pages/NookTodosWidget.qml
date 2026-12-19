import QtQuick
import QtQuick.Controls.Basic as Controls
import QtQuick.Layouts
import qs.Commons

NookWidgetFrame {
  id: widget
  objectName: "nookTodosWidget"
  glyph: "󰄬"
  title: "Tareas pendientes"
  badgeText: pendingCount > 0 ? String(pendingCount) : ""

  property bool highPriority: false
  readonly property var todoItems: widget.app.asList(widget.app.todos)
  readonly property int pendingCount: {
    let n = 0
    for (let i = 0; i < todoItems.length; i++) if (!todoItems[i].done) n++
    return n
  }
  readonly property int doneCount: todoItems.length - pendingCount

  function submitTodo() {
    const txt = todoInput.text.trim()
    if (!txt) return
    widget.app.mutateStore({
      op: "add_todo",
      text: txt,
      priority: widget.highPriority ? "high" : "normal"
    })
    todoInput.text = ""
    widget.highPriority = false
  }

  RowLayout {
    Layout.fillWidth: true
    spacing: Style.space(4)
    MareaKit.KitTextField {
      id: todoInput
      objectName: "nookTodoInput"
      app: widget.app
      Layout.fillWidth: true
      placeholderText: "+ Nueva tarea pendiente…"
      maximumLength: 160
      padding: Style.space(5)
      font.pixelSize: Style.space(11)
      onAccepted: widget.submitTodo()
    }
    MareaKit.KitButton {
      app: widget.app
      text: "!"
      selected: widget.highPriority
      quiet: !widget.highPriority
      horizontalPadding: Style.space(6)
      verticalPadding: Style.space(4)
      accessibleLabel: "Marcar prioridad alta"
      onClicked: widget.highPriority = !widget.highPriority
    }
    MareaKit.KitButton {
      objectName: "nookTodoAddBtn"
      app: widget.app
      glyph: "󰐕"
      primary: todoInput.text.trim() !== ""
      enabled: todoInput.text.trim() !== ""
      horizontalPadding: Style.space(6)
      verticalPadding: Style.space(4)
      accessibleLabel: "Añadir tarea"
      onClicked: widget.submitTodo()
    }
  }

  MareaKit.Label {
    app: widget.app
    visible: widget.todoItems.length === 0
    Layout.fillWidth: true
    text: "Sin tareas pendientes. Escribe arriba y pulsa Enter."
    color: widget.app.muted
    font.pixelSize: Style.space(11)
    wrapMode: Text.Wrap
  }

  Flickable {
    visible: widget.todoItems.length > 0
    Layout.fillWidth: true
    Layout.preferredHeight: Math.min(Style.space(112), todoListCol.implicitHeight)
    contentHeight: todoListCol.implicitHeight
    contentWidth: width
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    ColumnLayout {
      id: todoListCol
      width: parent.width
      spacing: Style.space(3)

      Repeater {
        model: widget.todoItems
        RowLayout {
          id: todoRow
          required property var modelData
          required property int index
          Layout.fillWidth: true
          spacing: Style.space(6)
          opacity: modelData.done ? 0.55 : 1.0
          Behavior on opacity { NumberAnimation { duration: Style.duration(160) } }

          Controls.Button {
            objectName: "nookTodoToggle_" + index
            activeFocusOnTab: true
            implicitWidth: Style.space(18)
            implicitHeight: Style.space(18)
            padding: 0
            Accessible.role: Accessible.CheckBox
            Accessible.checked: Boolean(modelData.done)
            Accessible.name: String(modelData.text || "Tarea")
            onClicked: widget.app.mutateStore({ op: "toggle_todo", todoId: modelData.id })
            background: Rectangle {
              radius: widget.app.shape === "square" ? 0 : width / 2
              color: modelData.done ? widget.app.rawAccent : "transparent"
              border.color: modelData.done ? widget.app.rawAccent : (modelData.priority === "high" ? widget.app.warnTint : widget.app.muted)
              border.width: 1.5
              Behavior on color { ColorAnimation { duration: Style.duration(140) } }
            }
            contentItem: MareaKit.Label {
              app: widget.app
              anchors.centerIn: parent
              visible: Boolean(modelData.done)
              text: "✓"
              font.pixelSize: Style.space(10)
              font.bold: true
              color: widget.app._bestBw(widget.app.rawAccent)
            }
          }

          MareaKit.Label {
            app: widget.app
            Layout.fillWidth: true
            text: String(modelData.text || "")
            font.pixelSize: Style.space(11)
            font.strikeout: Boolean(modelData.done)
            color: modelData.priority === "high" && !modelData.done ? widget.app.warnTint : widget.app.ink
            elide: Text.ElideRight
          }

          MareaKit.KitButton {
            objectName: "nookTodoDelete_" + index
            app: widget.app
            glyph: "✕"
            quiet: true
            horizontalPadding: Style.space(4)
            verticalPadding: Style.space(1)
            implicitHeight: Style.space(20)
            accessibleLabel: "Eliminar tarea"
            onClicked: widget.app.mutateStore({ op: "delete_todo", todoId: modelData.id })
          }
        }
      }
    }
  }

  RowLayout {
    visible: widget.doneCount > 0
    Layout.fillWidth: true
    Item { Layout.fillWidth: true }
    MareaKit.KitButton {
      objectName: "nookTodoClearDoneBtn"
      app: widget.app
      text: "Limpiar hechas (" + widget.doneCount + ")"
      quiet: true
      horizontalPadding: Style.space(6)
      verticalPadding: Style.space(2)
      onClicked: widget.app.mutateStore({ op: "clear_done_todos" })
    }
  }
}
