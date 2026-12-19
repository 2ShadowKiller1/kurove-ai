import QtQuick
import QtQuick.Controls
import "MareaUtils.js" as Utils

Button {
    id: control
    property bool primary: false

    readonly property color _surface: Utils.mixColor(theme.background, theme.foreground, theme.light ? 0.045 : 0.055)
    readonly property color _surfaceAlt: Utils.mixColor(theme.background, theme.foreground, theme.light ? 0.025 : 0.035)
    readonly property color _buttonFill: Utils.mixColor(theme.background, theme.foreground, theme.light ? 0.10 : 0.12)
    readonly property color _hoverFill: Utils.mixColor(theme.background, theme.foreground, theme.light ? 0.16 : 0.19)
    readonly property color _softText: Utils.mixColor(theme.background, theme.foreground, theme.light ? 0.66 : 0.68)
    readonly property color _line: Utils.mixColor(theme.background, theme.foreground, theme.light ? 0.18 : 0.19)
    readonly property color _selectedFill: Utils.mixColor(_surface, theme.accent, theme.light ? 0.14 : 0.18)
    readonly property color _accentInk: Utils.readableInk(theme.accent, _selectedFill, theme.foreground)
    readonly property bool _focused: control.visualFocus || control.activeFocus

    hoverEnabled: true
    activeFocusOnTab: true
    focusPolicy: Qt.StrongFocus
    padding: 5
    leftPadding: 11
    rightPadding: 11
    implicitHeight: Math.max(30, btnLabel.implicitHeight + 10)
    Accessible.role: Accessible.Button
    Accessible.name: control.text

    Keys.onReturnPressed: event => {
        if (control.enabled) {
            control.clicked()
            event.accepted = true
        }
    }
    Keys.onEnterPressed: event => {
        if (control.enabled) {
            control.clicked()
            event.accepted = true
        }
    }

    contentItem: Text {
        id: btnLabel
        textFormat: Text.PlainText
        text: control.text
        color: !control.enabled ? control._softText
             : control.primary ? theme.accentForeground
             : control.highlighted ? control._accentInk
             : theme.foreground
        font.pixelSize: 11
        font.weight: (control.primary || control.highlighted) ? Font.DemiBold : Font.Medium
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }

    background: Rectangle {
        radius: 9
        color: !control.enabled ? control._surfaceAlt
             : control.primary ? theme.accent
             : control.highlighted ? control._selectedFill
             : (control.hovered ? control._hoverFill : control._buttonFill)
        border.color: control._focused ? theme.accent
                    : !control.enabled ? control._line
                    : control.highlighted ? control._accentInk
                    : (control.primary ? "transparent" : control._line)
        border.width: control._focused ? 2 : 1
        opacity: control.enabled ? 1.0 : 0.72
    }
}
