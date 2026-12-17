import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Wayland
import qs.Commons
import "." as Marea

PanelWindow {
  id: root

  required property QtObject bar
  required property string shape
  required property bool expanded
  required property string lastWeatherStatus
  property alias page: content.page
  readonly property bool pointerInside: hover.hovered || notchDrop.containsDrag
  readonly property bool holdOpen: content.holdOpen
  readonly property bool aiRunning: content.aiRunning
  readonly property int pendingApprovalsCount: content.pendingApprovalsCount

  signal shapeSelected(string value)
  signal weatherReceived(string value)
  signal dismissed()

  function handleDropUrls(urls) {
    content.handleDropUrls(urls)
  }

  readonly property int barHeight: bar?.barSize ?? Style.bar.sizeHorizontal
  readonly property int compactWidth: Math.min(Style.space(184), implicitWidth)
  readonly property int maxPanelHeight: Math.min(Style.space(620), Math.round((screen?.height ?? 860) * 0.75))

  anchors.top: true
  implicitWidth: Math.min(Style.space(820), screen?.width ?? Style.space(820))
  implicitHeight: Math.min(content.desiredHeight + Style.space(26), maxPanelHeight)
  color: "transparent"
  visible: expanded || silhouette.reveal > 0
  exclusionMode: ExclusionMode.Ignore
  mask: Region { item: inputArea }
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.namespace: "marea-notch"
  WlrLayershell.keyboardFocus: expanded ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

  Item {
    id: silhouette
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.top: parent.top
    width: root.expanded ? root.implicitWidth : root.compactWidth
    height: root.expanded ? root.implicitHeight : root.barHeight
    clip: true
    opacity: reveal

    property real reveal: root.expanded ? 1 : 0
    readonly property real fullness: Math.max(0, Math.min(1,
      (width - root.compactWidth) / Math.max(1, root.implicitWidth - root.compactWidth)))
    readonly property real curve: root.shape === "square" ? 0 : Math.min(height / 2,
      (root.shape === "soft" ? Style.space(6) * (1 + fullness)
       : root.shape === "round" ? Style.space(11) + fullness * Style.space(20)
       : Style.cornerRadius > 0 ? Style.space(9) + fullness * Style.space(16) : 0))
    readonly property real shoulder: Math.min(width / 4, curve * 0.72)

    Behavior on width { NotchMotion {} }
    Behavior on height { NotchMotion {} }
    Behavior on reveal { NotchMotion {} }

    HoverHandler {
      id: hover
      enabled: root.expanded
      blocking: false
    }

    DropArea {
      id: notchDrop
      anchors.fill: parent
      enabled: root.expanded
      onDropped: drop => {
        if (drop.hasUrls && drop.urls.length > 0) {
          content.handleDropUrls(drop.urls)
          drop.acceptProposedAction()
        } else if (drop.hasText && drop.text.trim() !== "") {
          content.handleDropUrls(["text:" + drop.text])
          drop.acceptProposedAction()
        }
      }
    }

    Shape {
      anchors.fill: parent
      preferredRendererType: Shape.CurveRenderer
      ShapePath {
        id: outline
        readonly property real w: silhouette.width
        readonly property real h: silhouette.height
        readonly property real r: silhouette.curve
        readonly property real s: silhouette.shoulder

        fillColor: content.surface
        strokeColor: notchDrop.containsDrag ? content.accentInk : content.rim
        strokeWidth: notchDrop.containsDrag ? 2 : 1
        startX: 0
        startY: 0
        PathLine { x: outline.w; y: 0 }
        PathQuad { x: outline.w - outline.s; y: outline.s; controlX: x; controlY: 0 }
        PathLine { x: outline.w - outline.s; y: outline.h - outline.r }
        PathQuad { x: outline.w - outline.s - outline.r; y: outline.h; controlX: outline.w - outline.s; controlY: y }
        PathLine { x: outline.s + outline.r; y: outline.h }
        PathQuad { x: outline.s; y: outline.h - outline.r; controlX: x; controlY: outline.h }
        PathLine { x: outline.s; y: outline.s }
        PathQuad { x: 0; y: 0; controlX: outline.s; controlY: 0 }
      }
    }

    Item {
      id: inputArea
      x: silhouette.shoulder
      width: Math.max(0, parent.width - x * 2)
      height: root.expanded ? parent.height : 0
    }

    Marea.NotchContent {
      id: content
      x: Style.space(28)
      y: Style.space(8)
      width: Math.max(0, root.implicitWidth - x * 2)
      height: Math.max(0, silhouette.height - y - Style.space(12))
      bar: root.bar
      shape: root.shape
      expanded: root.expanded
      lastWeatherStatus: root.lastWeatherStatus
      fullness: silhouette.fullness
      enabled: root.expanded
      focus: root.expanded
      onShapeSelected: value => root.shapeSelected(value)
      onWeatherReceived: value => root.weatherReceived(value)
      onDismissed: root.dismissed()
    }
  }

  component NotchMotion: NumberAnimation {
    duration: Style.duration(root.expanded ? 220 : 150)
    easing.type: Easing.OutCubic
  }
}
