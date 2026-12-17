import QtQuick
import QtQuick.Controls.Basic as Controls
import QtQuick.Layouts

Rectangle {
  id: card
  required property var canvasData
  required property color ink
  required property color muted
  required property color rim
  required property color fillColor
  required property color tileColor
  required property color accentInk
  required property color selectedFill
  required property int radiusPx

  signal toggleItem(int index)
  signal saveAsNote()

  function asList(v) {
    return (v && typeof v !== "string" && typeof v.length === "number") ? v : []
  }

  readonly property string kind: String(canvasData?.kind ?? "checklist")
  readonly property var itemsList: asList(canvasData?.items)
  readonly property var metricsList: asList(canvasData?.metrics)
  readonly property var columnsList: asList(canvasData?.columns)
  readonly property var rowsList: asList(canvasData?.rows)
  readonly property int doneCount: {
    if (kind !== "checklist") return 0
    let count = 0
    for (let i = 0; i < itemsList.length; i++) if (itemsList[i]?.done) count++
    return count
  }

  implicitHeight: innerCol.implicitHeight + 16
  radius: radiusPx
  color: fillColor
  border.color: rim
  border.width: 1

  ColumnLayout {
    id: innerCol
    anchors.fill: parent
    anchors.margins: 8
    spacing: 6

    RowLayout {
      Layout.fillWidth: true
      spacing: 6
      Rectangle {
        implicitWidth: kindLbl.implicitWidth + 10
        implicitHeight: kindLbl.implicitHeight + 4
        radius: card.radiusPx > 0 ? 5 : 0
        color: card.selectedFill
        Text {
          id: kindLbl
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: card.kind === "checklist" ? "LISTA" : card.kind === "table" ? "TABLA" : "LIENZO"
          color: card.accentInk
          font.pixelSize: 9
          font.bold: true
        }
      }
      Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: String(card.canvasData?.title ?? "Lienzo de trabajo")
        color: card.ink
        font.bold: true
        font.pixelSize: 12
        elide: Text.ElideRight
      }
      Text {
        visible: card.kind === "checklist" && card.itemsList.length > 0
        textFormat: Text.PlainText
        text: card.doneCount + "/" + card.itemsList.length
        color: card.muted
        font.pixelSize: 10
      }
      Controls.Button {
        id: saveNoteBtn
        hoverEnabled: true
        padding: 4
        leftPadding: 8
        rightPadding: 8
        onClicked: card.saveAsNote()
        contentItem: Text {
          textFormat: Text.PlainText
          text: "Guardar nota"
          color: card.accentInk
          font.pixelSize: 10
          font.bold: true
        }
        background: Rectangle {
          radius: card.radiusPx > 0 ? 6 : 0
          color: saveNoteBtn.hovered ? card.selectedFill : card.tileColor
          border.color: card.rim
          border.width: 1
        }
      }
    }

    Text {
      visible: Boolean(card.canvasData?.subtitle)
      Layout.fillWidth: true
      textFormat: Text.PlainText
      text: String(card.canvasData?.subtitle ?? "")
      color: card.muted
      font.pixelSize: 10
      wrapMode: Text.Wrap
    }

    // Metrics grid for "summary" canvases.
    Flow {
      visible: card.metricsList.length > 0
      Layout.fillWidth: true
      spacing: 6
      Repeater {
        model: card.metricsList
        Rectangle {
          required property var modelData
          implicitWidth: Math.max(88, mCol.implicitWidth + 14)
          implicitHeight: mCol.implicitHeight + 10
          radius: card.radiusPx > 0 ? 7 : 0
          color: card.tileColor
          border.color: card.rim
          border.width: 1
          Column {
            id: mCol
            anchors.centerIn: parent
            spacing: 1
            Text {
              textFormat: Text.PlainText
              text: String(modelData.value || "")
              color: card.accentInk
              font.bold: true
              font.pixelSize: 12
            }
            Text {
              textFormat: Text.PlainText
              text: String(modelData.label || "")
              color: card.muted
              font.pixelSize: 9
            }
          }
        }
      }
    }

    // Interactive checklist or summary items.
    Column {
      visible: card.itemsList.length > 0 && card.kind !== "table"
      Layout.fillWidth: true
      spacing: 4
      Repeater {
        model: card.itemsList
        Rectangle {
          required property var modelData
          required property int index
          readonly property bool checked: Boolean(modelData.done)
          width: parent.width
          implicitHeight: rowLay.implicitHeight + 8
          radius: card.radiusPx > 0 ? 7 : 0
          color: checkMouse.containsMouse ? card.selectedFill : card.tileColor
          RowLayout {
            id: rowLay
            width: parent.width - 8
            x: 4
            y: 4
            spacing: 7
            Rectangle {
              Layout.preferredWidth: 16
              Layout.preferredHeight: 16
              radius: card.radiusPx > 0 ? 4 : 0
              color: checked ? card.accentInk : "transparent"
              border.color: checked ? card.accentInk : card.muted
              border.width: 1
              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: card.kind === "checklist" ? (checked ? "✓" : "") : "•"
                color: card.kind === "checklist" ? card.fillColor : card.accentInk
                font.pixelSize: 10
                font.bold: true
              }
            }
            ColumnLayout {
              Layout.fillWidth: true
              spacing: 1
              Text {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: String(modelData.text || "")
                color: checked ? card.muted : card.ink
                font.pixelSize: 11
                font.strikeout: card.kind === "checklist" && checked
                wrapMode: Text.Wrap
              }
              Text {
                visible: Boolean(modelData.note)
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: String(modelData.note || "")
                color: card.muted
                font.pixelSize: 9
                wrapMode: Text.Wrap
              }
            }
          }
          MouseArea {
            id: checkMouse
            anchors.fill: parent
            hoverEnabled: true
            enabled: card.kind === "checklist"
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: card.toggleItem(index)
          }
        }
      }
    }

    // Table view for "table" canvases.
    ColumnLayout {
      visible: card.kind === "table" && card.columnsList.length >= 2
      Layout.fillWidth: true
      spacing: 3
      Rectangle {
        Layout.fillWidth: true
        implicitHeight: hdrRow.implicitHeight + 8
        radius: card.radiusPx > 0 ? 6 : 0
        color: card.selectedFill
        RowLayout {
          id: hdrRow
          anchors.fill: parent
          anchors.margins: 4
          spacing: 6
          Repeater {
            model: card.columnsList
            Text {
              required property string modelData
              Layout.fillWidth: true
              textFormat: Text.PlainText
              text: modelData
              color: card.accentInk
              font.bold: true
              font.pixelSize: 10
              elide: Text.ElideRight
            }
          }
        }
      }
      Repeater {
        model: card.rowsList
        Rectangle {
          required property var modelData
          Layout.fillWidth: true
          implicitHeight: valRow.implicitHeight + 8
          radius: card.radiusPx > 0 ? 6 : 0
          color: card.tileColor
          RowLayout {
            id: valRow
            anchors.fill: parent
            anchors.margins: 4
            spacing: 6
            Repeater {
              model: card.asList(modelData)
              Text {
                required property string modelData
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: modelData
                color: card.ink
                font.pixelSize: 10
                wrapMode: Text.Wrap
              }
            }
          }
        }
      }
    }
  }
}
