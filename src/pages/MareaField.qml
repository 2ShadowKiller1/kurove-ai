import QtQuick
import QtQuick.Controls.Basic as Basic
import "MareaUtils.js" as Utils

Basic.TextField {
    id: field

    readonly property color _surface: Utils.mixColor(theme.background, theme.foreground, theme.light ? 0.045 : 0.055)
    readonly property color _surfaceAlt: Utils.mixColor(theme.background, theme.foreground, theme.light ? 0.025 : 0.035)
    readonly property color _softText: Utils.mixColor(theme.background, theme.foreground, theme.light ? 0.66 : 0.68)
    readonly property color _line: Utils.mixColor(theme.background, theme.foreground, theme.light ? 0.18 : 0.19)
    readonly property color _selectedFill: Utils.mixColor(_surface, theme.accent, theme.light ? 0.14 : 0.18)

    activeFocusOnTab: true
    color: theme.foreground
    placeholderTextColor: _softText
    selectionColor: _selectedFill
    selectedTextColor: theme.foreground
    font.pixelSize: 11
    leftPadding: 11
    rightPadding: 11
    topPadding: 6
    bottomPadding: 6
    implicitHeight: Math.max(34, contentHeight + topPadding + bottomPadding)
    Accessible.role: Accessible.EditableText
    Accessible.name: field.placeholderText

    background: Rectangle {
        radius: 9
        color: field._surfaceAlt
        border.color: field.activeFocus ? theme.accent : field._line
        border.width: field.activeFocus ? 2 : 1
    }
}
