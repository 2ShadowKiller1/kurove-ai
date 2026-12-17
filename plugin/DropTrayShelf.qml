import QtQuick
import QtQuick.Controls.Basic as Controls
import QtQuick.Layouts

Rectangle {
  id: shelf
  required property var trayItems
  required property color ink
  required property color muted
  required property color rim
  required property color cardFill
  required property color buttonFill
  required property color hoverFill
  required property color selectedFill
  required property color accentInk
  required property int radiusPx
  property bool dropActive: dropTarget.containsDrag

  signal filesDropped(var urls)
  signal pickFileRequested()
  signal pasteClipboardRequested()
  signal attachItemRequested(var item)
  signal askWithItemRequested(var item)
  signal removeItemRequested(string trayId)
  signal clearRequested()

  implicitHeight: shelfCol.implicitHeight + 16
  radius: radiusPx
  color: dropActive ? selectedFill : cardFill
  border.color: dropActive ? accentInk : rim
  border.width: dropActive ? 2 : 1

  DropArea {
    id: dropTarget
    anchors.fill: parent
    onDropped: drop => {
      if (drop.hasUrls && drop.urls.length > 0) {
        shelf.filesDropped(drop.urls)
        drop.acceptProposedAction()
      } else if (drop.hasText && drop.text.trim() !== "") {
        shelf.filesDropped(["text:" + drop.text])
        drop.acceptProposedAction()
      }
    }
  }

  ColumnLayout {
    id: shelfCol
    anchors.fill: parent
    anchors.margins: 8
    spacing: 6

    RowLayout {
      Layout.fillWidth: true
      spacing: 6
      Text {
        textFormat: Text.PlainText
        text: "Bandeja local"
        color: shelf.ink
        font.bold: true
        font.pixelSize: 12
      }
      Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: shelf.dropActive
          ? "Suelta para guardar en tu bandeja"
          : (shelf.trayItems.length === 0 ? "Arrastra archivos aquí o pega solo al hacer clic" : shelf.trayItems.length + " elemento(s)")
        color: shelf.dropActive ? shelf.accentInk : shelf.muted
        font.pixelSize: 10
        elide: Text.ElideRight
      }
      Controls.Button {
        id: addFileBtn
        hoverEnabled: true
        padding: 4
        leftPadding: 8
        rightPadding: 8
        onClicked: shelf.pickFileRequested()
        contentItem: Text {
          textFormat: Text.PlainText
          text: "+ Archivo"
          color: shelf.ink
          font.pixelSize: 10
        }
        background: Rectangle {
          radius: shelf.radiusPx > 0 ? height / 2 : 0
          color: addFileBtn.hovered ? shelf.hoverFill : shelf.buttonFill
        }
      }
      Controls.Button {
        id: pasteBtn
        hoverEnabled: true
        padding: 4
        leftPadding: 8
        rightPadding: 8
        onClicked: shelf.pasteClipboardRequested()
        contentItem: Text {
          textFormat: Text.PlainText
          text: "+ Portapapeles"
          color: shelf.ink
          font.pixelSize: 10
        }
        background: Rectangle {
          radius: shelf.radiusPx > 0 ? height / 2 : 0
          color: pasteBtn.hovered ? shelf.hoverFill : shelf.buttonFill
        }
      }
      Controls.Button {
        id: clearBtn
        visible: shelf.trayItems.length > 0
        hoverEnabled: true
        padding: 4
        leftPadding: 7
        rightPadding: 7
        onClicked: shelf.clearRequested()
        contentItem: Text {
          textFormat: Text.PlainText
          text: "Vaciar"
          color: shelf.muted
          font.pixelSize: 10
        }
        background: Rectangle {
          radius: shelf.radiusPx > 0 ? height / 2 : 0
          color: clearBtn.hovered ? shelf.hoverFill : "transparent"
        }
      }
    }

    Flow {
      visible: shelf.trayItems.length > 0
      Layout.fillWidth: true
      spacing: 6
      Repeater {
        model: shelf.trayItems.slice(0, 6)
        Rectangle {
          required property var modelData
          readonly property real chipMaxW: Math.min(250, Math.max(165, shelfCol.width))
          width: Math.min(chipMaxW, chipRow.implicitWidth + 14)
          implicitHeight: chipRow.implicitHeight + 10
          radius: shelf.radiusPx > 0 ? 8 : 0
          color: shelf.buttonFill
          border.color: shelf.rim
          border.width: 1

          RowLayout {
            id: chipRow
            anchors.fill: parent
            anchors.margins: 5
            spacing: 5
            ColumnLayout {
              Layout.fillWidth: true
              spacing: 1
              Text {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: String(modelData.name || "")
                color: shelf.ink
                font.bold: true
                font.pixelSize: 10
                elide: Text.ElideMiddle
              }
              Text {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: modelData.kind === "snippet" ? "Recorte UTF-8" : (modelData.isText ? "Texto · listo para AI" : "Archivo local")
                color: shelf.muted
                font.pixelSize: 9
                elide: Text.ElideRight
              }
            }
            Controls.Button {
              visible: Boolean(modelData.isText)
              hoverEnabled: true
              padding: 3
              leftPadding: 6
              rightPadding: 6
              onClicked: shelf.askWithItemRequested(modelData)
              contentItem: Text {
                textFormat: Text.PlainText
                text: "AI"
                color: shelf.accentInk
                font.bold: true
                font.pixelSize: 9
              }
              background: Rectangle {
                radius: shelf.radiusPx > 0 ? 5 : 0
                color: shelf.selectedFill
              }
            }
            Controls.Button {
              visible: Boolean(modelData.isText)
              hoverEnabled: true
              padding: 3
              leftPadding: 6
              rightPadding: 6
              onClicked: shelf.attachItemRequested(modelData)
              contentItem: Text {
                textFormat: Text.PlainText
                text: "+"
                color: shelf.ink
                font.bold: true
                font.pixelSize: 10
              }
              background: Rectangle {
                radius: shelf.radiusPx > 0 ? 5 : 0
                color: shelf.cardFill
              }
            }
            Controls.Button {
              hoverEnabled: true
              padding: 3
              leftPadding: 5
              rightPadding: 5
              onClicked: shelf.removeItemRequested(String(modelData.id || ""))
              contentItem: Text {
                textFormat: Text.PlainText
                text: "×"
                color: shelf.muted
                font.pixelSize: 11
              }
              background: Rectangle { color: "transparent" }
            }
          }
        }
      }
    }
  }
}
