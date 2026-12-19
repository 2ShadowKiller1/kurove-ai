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
  property string selectedMprisIdentity: ""
  property alias page: content.page
  readonly property string currentPage: content.page
  readonly property bool pointerInside: hover.hovered || notchDrop.containsDrag || content.trayShelfDragActive || content.trayDraggingOut
  readonly property bool holdOpen: content.holdOpen
  property bool _hadFocus: false

  Timer {
    id: outsideDismissTimer
    interval: 90
    repeat: false
    onTriggered: {
      if (root._hadFocus && root.expanded && !root.holdOpen && !root.pointerInside && content.page !== "tray" && !content.activeFocus) {
        root._hadFocus = false
        root.dismissed()
      }
    }
  }
  readonly property bool aiRunning: content.aiRunning
  readonly property int pendingApprovalsCount: content.pendingApprovalsCount
  readonly property bool focusRunning: content.focusRunning
  readonly property int focusRemainingSec: content.focusRemainingSec

  signal shapeSelected(string value)
  signal weatherReceived(string value)
  signal mprisIdentitySelected(string value)
  signal dismissed()

  function handleDropUrls(urls) {
    content.handleDropUrls(urls)
  }

  readonly property int barHeight: bar?.barSize ?? Style.bar.sizeHorizontal
  readonly property int compactWidth: Math.min(Style.space(184), safeTargetWidth)
  readonly property int maxPanelHeight: Math.min(Style.space(620), Math.round((screen?.height ?? 860) * 0.75))
  readonly property bool compactNookPage: (content.page === "home" || content.page === "tray") && !content.paletteOpen
  readonly property int homeTargetWidth: {
    const count = content.nookWidgets ? content.nookWidgets.length : 3
    if (content.nookCustomizeOpen) return Style.space(760)
    if (count <= 1) return Style.space(430)
    if (count === 2) return Style.space(620)
    if (count === 3) return Style.space(740)
    return Style.space(790)
  }
  readonly property int targetPanelWidth: compactNookPage
    ? (content.page === "home" ? homeTargetWidth : Style.space(760))
    : Style.space(820)
  readonly property real targetCurve: root.shape === "square" ? 0
    : root.shape === "soft" ? Style.space(14)
    : root.shape === "round" ? Style.space(28)
    : (Style.cornerRadius > 0 ? Style.space(26) : 0)
  readonly property int sidePad: Math.max(Style.space(26), Math.ceil(targetCurve * 0.78) + Style.space(10))

  readonly property int safeTargetWidth: Math.min(targetPanelWidth, screen?.width ?? targetPanelWidth)
  readonly property int targetPanelHeight: Math.min(content.desiredHeight + Style.space(16), maxPanelHeight)

  onExpandedChanged: if (expanded) Qt.callLater(() => content.forceActiveFocus())

  anchors.top: true
  implicitWidth: Math.min(screen?.width ?? 1600, Math.ceil(Math.max(safeTargetWidth, silhouette.width)) + 4)
  implicitHeight: Math.min(maxPanelHeight + 4, Math.ceil(Math.max(targetPanelHeight, silhouette.height)) + 4)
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
    width: root.expanded ? root.safeTargetWidth : root.compactWidth
    height: root.expanded ? root.targetPanelHeight : root.barHeight
    clip: false
    opacity: reveal

    property real reveal: root.expanded ? 1 : 0
    readonly property real widthFullness: Math.max(0, Math.min(1,
      (width - root.compactWidth) / Math.max(1, Style.space(380) - root.compactWidth)))
    readonly property real heightFullness: Math.max(0, Math.min(1,
      (height - root.barHeight) / Math.max(1, Style.space(96) - root.barHeight)))
    readonly property real fullness: Math.min(widthFullness, heightFullness)
    readonly property real rawCurve: root.shape === "square" ? 0
      : (root.shape === "soft" ? Style.space(7) * (1 + fullness)
       : root.shape === "round" ? Style.space(10) + fullness * Style.space(18)
       : Style.cornerRadius > 0 ? Style.space(9) + fullness * Style.space(17) : 0)
    readonly property real curve: root.shape === "square" ? 0
      : Math.max(0, Math.min(rawCurve, (height - 4) / 1.85, (width - 8) / 3.7))
    readonly property real shoulder: Math.min(width / 5, curve * 0.72)

    Behavior on width {
      NumberAnimation {
        duration: Style.duration(root.expanded ? 280 : 195)
        easing.type: Easing.Bezier
        easing.bezierCurve: root.expanded ? [0.22, 1.0, 0.36, 1.0] : [0.4, 0.0, 0.2, 1.0]
      }
    }
    Behavior on height {
      NumberAnimation {
        duration: Style.duration(root.expanded ? 295 : 195)
        easing.type: Easing.Bezier
        easing.bezierCurve: root.expanded ? [0.22, 1.0, 0.36, 1.0] : [0.4, 0.0, 0.2, 1.0]
      }
    }
    Behavior on reveal {
      NumberAnimation {
        duration: Style.duration(root.expanded ? 200 : 175)
        easing.type: Easing.OutCubic
      }
    }

    HoverHandler {
      id: hover
      enabled: root.expanded
      blocking: false
    }

    DropArea {
      id: notchDrop
      anchors.fill: parent
      enabled: root.expanded
      onEntered: drag => {
        if (drag.source && (drag.source.mareaTraySource === true || drag.source.mareaTrayFolderSource === true)) {
          drag.accepted = false
          return
        }
        drag.accepted = true
        if (content.page !== "tray") content.page = "tray"
      }
      onDropped: drop => {
        if (drop.source && (drop.source.mareaTraySource === true || drop.source.mareaTrayFolderSource === true)) return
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
        strokeColor: notchDrop.containsDrag ? content.accentInk : Qt.rgba(1, 1, 1, root.expanded ? 0.10 : 0.0)
        strokeWidth: notchDrop.containsDrag ? 2 : 1
        Behavior on strokeColor { ColorAnimation { duration: Style.duration(160) } }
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

    Item {
      id: topHandle
      anchors.top: parent.top
      anchors.horizontalCenter: parent.horizontalCenter
      width: Math.max(Style.space(120), Math.min(parent.width - root.sidePad * 2, root.compactWidth))
      height: Style.space(14)
      visible: root.expanded
      z: 2

      Rectangle {
        anchors.centerIn: parent
        width: Style.space(42)
        height: Style.space(3)
        radius: root.shape === "square" ? 0 : height / 2
        color: content.muted
        opacity: topHandleMouse.containsMouse ? 0.65 : 0.0
        Behavior on opacity { NumberAnimation { duration: Style.duration(120) } }
      }

      MouseArea {
        id: topHandleMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.dismissed()
      }
    }

    Item {
      id: contentClip
      anchors.horizontalCenter: parent.horizontalCenter
      y: Style.space(8)
      width: Math.max(0, silhouette.width - root.sidePad * 2)
      height: Math.max(0, silhouette.height - y - Style.space(8))
      clip: true

      Marea.NotchContent {
        id: content
        anchors.horizontalCenter: parent.horizontalCenter
        y: 0
        width: Math.max(0, root.safeTargetWidth - root.sidePad * 2)
        height: contentClip.height
        maxPanelHeight: Math.max(Style.space(220), root.maxPanelHeight - Style.space(16))
        bar: root.bar
        shape: root.shape
        expanded: root.expanded
        lastWeatherStatus: root.lastWeatherStatus
        selectedMprisIdentity: root.selectedMprisIdentity
        fullness: silhouette.fullness
        enabled: root.expanded
        focus: root.expanded
        onActiveFocusChanged: {
          if (activeFocus) {
            root._hadFocus = true
            outsideDismissTimer.stop()
          } else if (root._hadFocus && root.expanded && !root.holdOpen && !root.pointerInside && content.page !== "tray") {
            outsideDismissTimer.restart()
          }
        }
        opacity: root.expanded ? 1.0 : 0.0
        scale: root.expanded ? 1.0 : 0.94
        transformOrigin: Item.Top
        Behavior on opacity {
          NumberAnimation {
            duration: Style.duration(root.expanded ? 200 : 85)
            easing.type: Easing.OutCubic
          }
        }
        transform: Translate {
          y: root.expanded ? 0 : -Style.space(8)
          Behavior on y {
            NumberAnimation {
              duration: Style.duration(root.expanded ? 260 : 140)
              easing.type: Easing.Bezier
              easing.bezierCurve: root.expanded ? [0.22, 1.0, 0.36, 1.0] : [0.4, 0.0, 1.0, 1.0]
            }
          }
        }
        Behavior on scale {
          NumberAnimation {
            duration: Style.duration(root.expanded ? 260 : 140)
            easing.type: Easing.Bezier
            easing.bezierCurve: root.expanded ? [0.22, 1.0, 0.36, 1.0] : [0.4, 0.0, 1.0, 1.0]
          }
        }
        onShapeSelected: value => root.shapeSelected(value)
        onWeatherReceived: value => root.weatherReceived(value)
        onMprisIdentitySelected: value => root.mprisIdentitySelected(value)
        onDismissed: root.dismissed()
      }
    }
  }

  component NotchMotion: NumberAnimation {
    duration: Style.duration(root.expanded ? 240 : 145)
    easing.type: Easing.Bezier
    easing.bezierCurve: Style.easeOut
  }
}
