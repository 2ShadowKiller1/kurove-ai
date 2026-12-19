import QtQuick
import QtQuick.Layouts
import qs.Commons

Flickable {
  id: page
  required property var app

  readonly property bool narrowNook: width < Style.space(460)
  readonly property var activeWidgets: page.app.asList(page.app.nookWidgets)
  readonly property bool singleRowStrip: !page.narrowNook && page.activeWidgets.length <= 3
  readonly property var inactiveWidgets: {
    const activeSet = new Set(activeWidgets)
    return page.app.nookWidgetCatalog.filter(w => !activeSet.has(w.id))
  }

  implicitHeight: Math.min(nookCol.implicitHeight, app.pageMaxHeight)
  contentHeight: nookCol.implicitHeight
  contentWidth: width
  clip: true
  boundsBehavior: Flickable.StopAtBounds

  ColumnLayout {
    id: nookCol
    width: parent.width
    spacing: Style.space(8)

    // Inline Widget Studio / Customizer Drawer (Add, remove, reorder functional Nook widgets).
    Rectangle {
      id: customizerBox
      objectName: "nookCustomizerDrawer"
      visible: page.app.nookCustomizeOpen
      Layout.fillWidth: true
      implicitHeight: customizerCol.implicitHeight + Style.space(16)
      radius: page.app.shape === "square" ? 0 : Style.space(16)
      color: page.app.cardFill
      border.color: page.app.shade(page.app.accentInk, 0.45)
      border.width: 1
      opacity: page.app.nookCustomizeOpen ? 1.0 : 0.0
      Behavior on opacity { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }

      ColumnLayout {
        id: customizerCol
        anchors.fill: parent
        anchors.margins: Style.space(8)
        spacing: Style.space(7)

        RowLayout {
          Layout.fillWidth: true
          spacing: Style.space(6)
          MareaKit.Label {
            app: page.app
            Layout.fillWidth: true
            text: "Personalizar widgets del Nook"
            font.weight: Font.DemiBold
            font.pixelSize: Style.space(12)
          }
          MareaKit.KitButton {
            objectName: "nookResetWidgetsBtn"
            app: page.app
            text: "Restaurar"
            quiet: true
            horizontalPadding: Style.space(7)
            verticalPadding: Style.space(3)
            onClicked: page.app.resetNookWidgets()
          }
          MareaKit.KitButton {
            objectName: "nookCustomizerDoneBtn"
            app: page.app
            text: "Listo"
            primary: true
            horizontalPadding: Style.space(9)
            verticalPadding: Style.space(3)
            onClicked: page.app.nookCustomizeOpen = false
          }
        }

        MareaKit.Label {
          app: page.app
          text: "Activos en el Nook (puedes reordenar o quitar):"
          color: page.app.muted
          font.pixelSize: Style.space(10)
        }

        Flow {
          Layout.fillWidth: true
          spacing: Style.space(5)
          Repeater {
            model: page.activeWidgets
            Rectangle {
              required property string modelData
              required property int index
              readonly property var meta: page.app.nookWidgetMeta(modelData)
              implicitWidth: activeChipRow.implicitWidth + Style.space(12)
              implicitHeight: activeChipRow.implicitHeight + Style.space(8)
              radius: page.app.shape === "square" ? 0 : Style.space(10)
              color: page.app.buttonFill
              border.color: page.app.rim
              border.width: 1

              RowLayout {
                id: activeChipRow
                anchors.centerIn: parent
                spacing: Style.space(4)
                MareaKit.Label {
                  app: page.app
                  text: meta.icon + " " + meta.name
                  font.pixelSize: Style.space(11)
                  font.weight: Font.DemiBold
                }
                MareaKit.KitButton {
                  objectName: "nookMoveUp_" + modelData
                  app: page.app
                  glyph: "‹"
                  quiet: true
                  enabled: index > 0
                  horizontalPadding: Style.space(4)
                  verticalPadding: Style.space(1)
                  implicitHeight: Style.space(20)
                  accessibleLabel: "Mover arriba " + meta.name
                  onClicked: page.app.moveNookWidget(modelData, -1)
                }
                MareaKit.KitButton {
                  objectName: "nookMoveDown_" + modelData
                  app: page.app
                  glyph: "›"
                  quiet: true
                  enabled: index < page.activeWidgets.length - 1
                  horizontalPadding: Style.space(4)
                  verticalPadding: Style.space(1)
                  implicitHeight: Style.space(20)
                  accessibleLabel: "Mover abajo " + meta.name
                  onClicked: page.app.moveNookWidget(modelData, 1)
                }
                MareaKit.KitButton {
                  objectName: "nookRemoveWidget_" + modelData
                  app: page.app
                  glyph: "✕"
                  quiet: true
                  enabled: page.activeWidgets.length > 1
                  horizontalPadding: Style.space(4)
                  verticalPadding: Style.space(1)
                  implicitHeight: Style.space(20)
                  accessibleLabel: "Quitar " + meta.name
                  onClicked: page.app.removeNookWidget(modelData)
                }
              }
            }
          }
        }

        MareaKit.Label {
          app: page.app
          visible: page.inactiveWidgets.length > 0
          text: "Disponibles para agregar:"
          color: page.app.muted
          font.pixelSize: Style.space(10)
        }

        Flow {
          visible: page.inactiveWidgets.length > 0
          Layout.fillWidth: true
          spacing: Style.space(5)
          Repeater {
            model: page.inactiveWidgets
            MareaKit.KitButton {
              required property var modelData
              objectName: "nookAddWidget_" + modelData.id
              app: page.app
              glyph: modelData.icon
              text: "+ " + modelData.name
              subtle: true
              horizontalPadding: Style.space(8)
              verticalPadding: Style.space(4)
              accessibleLabel: "Agregar " + modelData.name + ": " + modelData.desc
              onClicked: page.app.addNookWidget(modelData.id)
            }
          }
        }
      }
    }

    // Compact Single-Row NotchNook Strip when <= 3 widgets on desktop (no boxed bloat!).
    RowLayout {
      visible: page.singleRowStrip
      Layout.fillWidth: true
      spacing: Style.space(10)

      Repeater {
        model: page.singleRowStrip ? page.activeWidgets : []
        RowLayout {
          id: stripSlot
          required property string modelData
          required property int index
          readonly property bool isMirror: modelData === "mirror"

          Layout.fillWidth: !isMirror
          Layout.minimumWidth: isMirror ? Style.space(82) : Style.space(120)
          Layout.preferredWidth: isMirror ? Style.space(82) : (modelData === "calendar" ? Style.space(245) : Style.space(255))
          Layout.alignment: Qt.AlignVCenter
          spacing: Style.space(10)

          Rectangle {
            visible: stripSlot.index > 0
            Layout.preferredWidth: 1
            Layout.preferredHeight: Style.space(66)
            Layout.alignment: Qt.AlignVCenter
            color: page.app.rim
          }

          Loader {
            id: stripLoader
            Layout.fillWidth: !stripSlot.isMirror
            Layout.preferredWidth: stripSlot.isMirror ? Style.space(80) : -1
            Layout.minimumWidth: 0
            Layout.alignment: Qt.AlignVCenter
            sourceComponent: ({
              media: mediaWidgetComp,
              calendar: calendarWidgetComp,
              todos: todosWidgetComp,
              reminders: remindersWidgetComp,
              focus: focusWidgetComp,
              actions: actionsWidgetComp,
              mirror: mirrorWidgetComp,
              tray: trayWidgetComp
            })[stripSlot.modelData] ?? mediaWidgetComp
            onLoaded: {
              if (!item) return
              if ("flatInStrip" in item) item.flatInStrip = true
              if (Style.duration(170) > 0 && !Style.reduceMotion) {
                item.opacity = 0
                item.scale = 0.97
                stripEnterAnim.restart()
              }
            }
            ParallelAnimation {
              id: stripEnterAnim
              NumberAnimation {
                target: stripLoader.item
                property: "opacity"
                from: 0; to: 1
                duration: Style.duration(170)
                easing.type: Easing.Bezier
                easing.bezierCurve: Style.easeOut
              }
              NumberAnimation {
                target: stripLoader.item
                property: "scale"
                from: 0.97; to: 1.0
                duration: Style.duration(170)
                easing.type: Easing.Bezier
                easing.bezierCurve: Style.easeOut
              }
            }
          }
        }
      }
    }

    // Multi-row Grid when 4+ widgets are active or on narrow viewports.
    GridLayout {
      id: widgetsGrid
      visible: !page.singleRowStrip
      Layout.fillWidth: true
      columns: (page.narrowNook || page.activeWidgets.length <= 1) ? 1 : 2
      columnSpacing: Style.space(8)
      rowSpacing: Style.space(8)

      Repeater {
        model: page.singleRowStrip ? [] : page.activeWidgets
        Loader {
          required property string modelData
          required property int index
          readonly property int totalCount: page.activeWidgets.length
          readonly property bool spanFull: !page.narrowNook && totalCount > 1 && (totalCount % 2 === 1) && (index === totalCount - 1)

          Layout.fillWidth: true
          Layout.fillHeight: true
          Layout.minimumWidth: 0
          Layout.columnSpan: spanFull ? 2 : 1
          Layout.alignment: Qt.AlignTop

          sourceComponent: ({
            media: mediaWidgetComp,
            calendar: calendarWidgetComp,
            todos: todosWidgetComp,
            reminders: remindersWidgetComp,
            focus: focusWidgetComp,
            actions: actionsWidgetComp,
            mirror: mirrorWidgetComp,
            tray: trayWidgetComp
          })[modelData] ?? mediaWidgetComp

          onLoaded: {
            if (item && Style.duration(170) > 0 && !Style.reduceMotion) {
              item.opacity = 0
              item.scale = 0.97
              widgetEnterAnim.restart()
            }
          }

          ParallelAnimation {
            id: widgetEnterAnim
            NumberAnimation {
              target: item
              property: "opacity"
              from: 0; to: 1
              duration: Style.duration(170)
              easing.type: Easing.Bezier
              easing.bezierCurve: Style.easeOut
            }
            NumberAnimation {
              target: item
              property: "scale"
              from: 0.97; to: 1.0
              duration: Style.duration(170)
              easing.type: Easing.Bezier
              easing.bezierCurve: Style.easeOut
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

  Component { id: mediaWidgetComp; NookMediaWidget { app: page.app } }
  Component { id: calendarWidgetComp; NookCalendarWidget { app: page.app } }
  Component { id: todosWidgetComp; NookTodosWidget { app: page.app } }
  Component { id: remindersWidgetComp; NookRemindersWidget { app: page.app } }
  Component { id: focusWidgetComp; NookFocusWidget { app: page.app } }
  Component { id: actionsWidgetComp; NookActionsWidget { app: page.app } }
  Component { id: mirrorWidgetComp; NookMirrorWidget { app: page.app } }
  Component { id: trayWidgetComp; NookTrayWidget { app: page.app } }
}
