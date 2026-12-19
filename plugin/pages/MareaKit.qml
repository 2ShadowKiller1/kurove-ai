import QtQuick
import QtQuick.Controls.Basic as Controls
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons

QtObject {
  id: kit

  component Label: Text {
    property var app: null
    textFormat: Text.PlainText
    color: app ? app.ink : Commons.Color.popups.text
    font.family: app?.bar?.fontFamily ?? Style.font.family
    font.pixelSize: Style.space(13)
  }

  component SectionTitle: Label {
    font.pixelSize: Style.space(18)
    font.weight: Font.DemiBold
  }

  component KitButton: Controls.Button {
    id: control
    property var app: null
    property bool selected: false
    property bool primary: false
    property bool quiet: false
    property bool subtle: false
    property bool highlightWarn: false
    property string glyph: ""
    property string accessibleLabel: ""

    readonly property bool focused: control.visualFocus || control.activeFocus
    readonly property color inkCol: app ? app.ink : Commons.Color.popups.text
    readonly property color mutedCol: app ? app.muted : Commons.Color.popups.text
    readonly property color rimCol: app ? app.rim : Commons.Color.popups.text
    readonly property color warnCol: app ? app.warnTint : (Commons.Color.warning ?? "#c4a35a")
    readonly property color accentCol: app ? app.accentInk : Commons.Color.accent
    readonly property color rawAccentCol: app ? app.rawAccent : Commons.Color.accent
    readonly property color selectedBg: app ? app.selectedFill : Commons.Color.accent
    readonly property color selectedFg: app ? app.selectedInk : Commons.Color.popups.text
    readonly property color hoverBg: app ? app.hoverFill : Commons.Color.popups.background
    readonly property color cardBg: app ? app.cardFill : Commons.Color.popups.background
    readonly property color buttonBg: app ? app.buttonFill : Commons.Color.popups.background
    readonly property color primaryFg: app ? app._bestBw(rawAccentCol) : Commons.Color.popups.text
    readonly property int cornerRadius: (app?.shape ?? "round") === "square" ? 0 : height / 2

    activeFocusOnTab: true
    hoverEnabled: true
    horizontalPadding: Style.space(8)
    verticalPadding: Style.space(5)
    implicitHeight: Math.max(Style.space(26), contentItem.implicitHeight + verticalPadding * 2)
    scale: control.down ? 0.96 : 1.0
    Behavior on scale { NumberAnimation { duration: Style.duration(110); easing.type: Easing.OutCubic } }
    Accessible.role: Accessible.Button
    Accessible.name: control.accessibleLabel !== "" ? control.accessibleLabel : (control.text !== "" ? control.text : control.glyph)

    onClicked: {
      if (app && typeof app.coreFeedback === "string") {
        // Keep focus responsive on keyboard activation.
      }
    }

    Keys.onReturnPressed: event => {
      event.accepted = true
      if (control.enabled) control.clicked()
    }
    Keys.onSpacePressed: event => {
      event.accepted = true
      if (control.enabled) control.clicked()
    }

    contentItem: RowLayout {
      spacing: Style.space(5)
      Label {
        app: control.app
        Layout.alignment: Qt.AlignVCenter
        visible: control.glyph !== ""
        text: control.glyph
        font.family: Style.font.family
        font.pixelSize: Style.space(14)
        color: control.highlightWarn ? control.warnCol
          : control.primary && control.enabled ? control.primaryFg
          : (control.down || control.selected) ? control.selectedFg
          : (control.quiet && !control.focused ? control.mutedCol : control.inkCol)
      }
      Label {
        app: control.app
        Layout.alignment: Qt.AlignVCenter
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        elide: Text.ElideRight
        visible: control.text !== ""
        text: control.text
        font.pixelSize: Style.space(12)
        font.weight: (control.primary || control.selected) ? Font.DemiBold : Font.Normal
        color: !control.enabled ? control.mutedCol
          : control.highlightWarn ? control.warnCol
          : control.primary ? control.primaryFg
          : (control.down || control.selected) ? control.selectedFg
          : (control.quiet && !control.focused ? control.mutedCol : control.inkCol)
      }
    }

    background: Rectangle {
      radius: control.cornerRadius
      border.width: control.focused ? 2 : (control.highlightWarn || control.subtle ? 1 : 0)
      border.color: control.focused ? control.accentCol : (control.highlightWarn ? control.warnCol : control.rimCol)
      color: control.primary && control.enabled ? (control.down ? control.accentCol : control.rawAccentCol)
        : control.down || control.selected ? control.selectedBg
        : control.hovered || control.focused ? control.hoverBg
        : control.quiet ? "transparent" : (control.subtle ? control.cardBg : control.buttonBg)
      Behavior on color { ColorAnimation { duration: Style.duration(130) } }
      Behavior on border.color { ColorAnimation { duration: Style.duration(130) } }
    }
  }

  component KitTextField: Controls.TextField {
    id: field
    property var app: null
    property int cornerRadius: (app?.shape ?? "round") === "square" ? 0 : Style.space(7)
    activeFocusOnTab: true
    color: app ? app.ink : Commons.Color.popups.text
    placeholderTextColor: app ? app.muted : Commons.Color.popups.text
    padding: Style.space(6)
    onActiveFocusChanged: if (app) app.editingInput = activeFocus
    background: Rectangle {
      radius: field.cornerRadius
      color: field.activeFocus ? (app ? app.hoverFill : Commons.Color.popups.background) : (app ? app.buttonFill : Commons.Color.popups.background)
      border.color: field.activeFocus ? (app ? app.accentInk : Commons.Color.accent) : (app ? app.rim : Commons.Color.popups.text)
      border.width: field.activeFocus ? 2 : 1
      Behavior on color { ColorAnimation { duration: Style.duration(130) } }
      Behavior on border.color { ColorAnimation { duration: Style.duration(130) } }
    }
  }
}
