import QtQuick
import QtQuick.Layouts
import qs.Commons

Rectangle {
  id: frame
  required property var app
  property string title: ""
  property string glyph: ""
  property string badgeText: ""
  property bool showHeader: true
  property bool accentRim: false
  property bool flatInStrip: false
  default property alias content: innerCol.data

  readonly property color cardSurface: flatInStrip ? "transparent" : (app ? app.shade(app.ink, 0.045) : "#0D0D10")
  readonly property color cardRim: flatInStrip ? "transparent" : (accentRim
    ? (app ? app.shade(app.accentInk, 0.45) : "#4C6EF5")
    : (app ? app.shade(app.ink, 0.11) : "#222228"))

  implicitHeight: outerCol.implicitHeight + (flatInStrip ? Style.space(4) : Style.space(14))
  radius: flatInStrip ? 0 : ((app?.shape ?? "round") === "square" ? 0
    : ((app?.shape ?? "round") === "soft" ? Style.space(12) : Style.space(16)))
  color: cardSurface
  border.color: cardRim
  border.width: flatInStrip ? 0 : 1

  Behavior on border.color { ColorAnimation { duration: Style.duration(160) } }

  ColumnLayout {
    id: outerCol
    anchors.fill: parent
    anchors.margins: frame.flatInStrip ? Style.space(2) : Style.space(7)
    spacing: frame.flatInStrip ? Style.space(4) : Style.space(5)

    RowLayout {
      visible: frame.showHeader && (frame.title !== "" || frame.badgeText !== "")
      Layout.fillWidth: true
      spacing: Style.space(5)

      MareaKit.Label {
        app: frame.app
        visible: frame.glyph !== ""
        text: frame.glyph
        font.family: Style.font.family
        font.pixelSize: Style.space(12)
        color: frame.app.accentInk
      }
      MareaKit.Label {
        app: frame.app
        Layout.fillWidth: true
        text: frame.title
        font.pixelSize: Style.space(11)
        font.weight: Font.DemiBold
        color: frame.app.muted
        elide: Text.ElideRight
      }
      Rectangle {
        visible: frame.badgeText !== ""
        implicitWidth: badgeLbl.implicitWidth + Style.space(10)
        implicitHeight: badgeLbl.implicitHeight + Style.space(4)
        radius: (frame.app?.shape ?? "round") === "square" ? 0 : height / 2
        color: frame.app.buttonFill
        MareaKit.Label {
          id: badgeLbl
          app: frame.app
          anchors.centerIn: parent
          text: frame.badgeText
          font.pixelSize: Style.space(9)
          font.weight: Font.DemiBold
          color: frame.app.accentInk
        }
      }
    }

    ColumnLayout {
      id: innerCol
      Layout.fillWidth: true
      Layout.fillHeight: true
      spacing: Style.space(6)
    }
  }
}
