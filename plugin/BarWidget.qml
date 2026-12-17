import QtQuick
import Quickshell
import Quickshell.Services.Mpris
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "." as Marea

BarWidget {
  id: root
  moduleName: "nightmare.marea"
  fixedEdge: "center"

  readonly property string shape: setting("shape", "round")
  property bool opened: false
  property bool stickyOpen: false
  readonly property var barWindow: root.QsWindow.window
  readonly property Item barSurface: barWindow?.contentItem ?? null
  readonly property bool watchEdge: !!barSurface && bar?.position === "top" &&
    !underFullscreen && !inTraySection && visible
  readonly property bool acceptsUnderFullscreen: true
  property string lastWeatherStatus: ""

  // Passive live MPRIS lookup so the collapsed pill stays aware without polling.
  readonly property var mprisPlayers: Mpris.players ? Mpris.players.values : []
  readonly property var activePlayer: {
    for (let i = 0; i < mprisPlayers.length; i++) {
      const p = mprisPlayers[i]
      if (p && p.isPlaying) return p
    }
    return null
  }
  readonly property bool mediaPlaying: !!activePlayer && Boolean(activePlayer.trackTitle || activePlayer.trackArtist)
  readonly property bool aiBusy: Boolean(panelLoader.item?.aiRunning)
  readonly property int pendingDecisions: Number(panelLoader.item?.pendingApprovalsCount ?? 0)
  readonly property bool animateBars: mediaPlaying && root.watchEdge && !root.bar?.barHidden && !root.bar?.sessionLocked && !Style.reduceMotion

  implicitWidth: Math.max(Style.space(42), Math.min(Style.space(220), label.implicitWidth + Style.space(20)))
  implicitHeight: barSize

  Behavior on implicitWidth {
    NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic }
  }

  function setShape(value) {
    if (!["system", "square", "soft", "round"].includes(value)) return
    const entry = Object.assign({}, settings, { id: moduleName, shape: value })
    settings = entry
    bar?.shell?.updateEntryInline(moduleName, entry)
  }

  function open() {
    if (!watchEdge) return
    stickyOpen = true
    opened = true
  }

  function close() {
    stickyOpen = false
    opened = false
  }

  function toggle() {
    if (opened) close()
    else open()
  }

  function setPage(name) {
    const allowed = ["home", "assistant", "decisions", "context", "agenda", "tools", "settings"]
    const target = String(name || "")
    if (allowed.indexOf(target) === -1) return
    open()
    if (panelLoader.item) panelLoader.item.page = target
  }

  onWatchEdgeChanged: if (!watchEdge) close()

  // Ambient live Dynamic Island pill on the top bar.
  Row {
    id: label
    anchors.centerIn: parent
    spacing: Style.space(6)

    Item {
      anchors.verticalCenter: parent.verticalCenter
      width: root.mediaPlaying && root.activePlayer?.trackArtUrl ? Style.space(16) : symbolLbl.implicitWidth
      height: Style.space(16)

      Rectangle {
        anchors.fill: parent
        visible: root.mediaPlaying && Boolean(root.activePlayer?.trackArtUrl)
        radius: Style.cornerRadius > 0 ? Style.space(4) : 0
        clip: true
        color: "transparent"
        Image {
          anchors.fill: parent
          source: root.activePlayer?.trackArtUrl ?? ""
          fillMode: Image.PreserveAspectCrop
          asynchronous: true
        }
      }

      Text {
        id: symbolLbl
        anchors.centerIn: parent
        visible: !root.mediaPlaying || !root.activePlayer?.trackArtUrl
        textFormat: Text.PlainText
        text: root.mediaPlaying ? "󰎈" : "≈"
        color: root.bar?.barForeground ?? Commons.Color.foreground
        font.family: root.bar?.fontFamily ?? Style.font.family
        font.pixelSize: Style.font.subtitle
        font.bold: true
      }
    }

    Text {
      id: pillText
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: root.aiBusy ? "Marea…"
        : root.mediaPlaying ? String(root.activePlayer?.trackTitle || "Reproduciendo")
        : "Marea"
      width: Math.min(implicitWidth, Style.space(116))
      elide: Text.ElideRight
      color: root.bar?.barForeground ?? Commons.Color.foreground
      font.family: root.bar?.fontFamily ?? Style.font.family
      font.pixelSize: Style.font.body
    }

    // Equalizer bars when playing live media.
    Row {
      anchors.verticalCenter: parent.verticalCenter
      spacing: 2
      visible: root.mediaPlaying
      height: Style.space(12)
      Repeater {
        model: [
          { minH: 0.35, maxH: 0.95, dur: 460 },
          { minH: 0.45, maxH: 1.00, dur: 340 },
          { minH: 0.30, maxH: 0.85, dur: 520 }
        ]
        Item {
          required property var modelData
          width: 2
          height: Style.space(12)
          Rectangle {
            id: eqBar
            width: parent.width
            height: parent.height * (root.animateBars ? modelData.maxH : 0.6)
            anchors.bottom: parent.bottom
            radius: 1
            color: Commons.Color.accent
            SequentialAnimation on height {
              running: root.animateBars
              loops: Animation.Infinite
              NumberAnimation { to: Style.space(12) * modelData.minH; duration: Style.duration(modelData.dur); easing.type: Easing.InOutSine }
              NumberAnimation { to: Style.space(12) * modelData.maxH; duration: Style.duration(modelData.dur); easing.type: Easing.InOutSine }
            }
          }
        }
      }
    }

    // Pending approval count or AI/idle dot when not displaying media equalizer.
    Rectangle {
      anchors.verticalCenter: parent.verticalCenter
      visible: !root.mediaPlaying && root.pendingDecisions > 0
      width: Math.max(Style.space(16), pendLbl.implicitWidth + Style.space(6))
      height: Style.space(15)
      radius: Style.cornerRadius > 0 ? height / 2 : 0
      color: Commons.Color.warning ?? "#c4a35a"
      Text {
        id: pendLbl
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: String(root.pendingDecisions)
        color: "#111214"
        font.pixelSize: Style.space(9)
        font.bold: true
      }
    }

    Rectangle {
      anchors.verticalCenter: parent.verticalCenter
      visible: !root.mediaPlaying && root.pendingDecisions === 0
      width: Style.space(7)
      height: width
      radius: Style.cornerRadius > 0 ? width / 2 : 0
      color: Commons.Color.accent
      SequentialAnimation on opacity {
        running: root.aiBusy && !Style.reduceMotion
        loops: Animation.Infinite
        NumberAnimation { from: 1.0; to: 0.25; duration: Style.duration(650) }
        NumberAnimation { from: 0.25; to: 1.0; duration: Style.duration(650) }
      }
    }
  }

  TapHandler {
    id: pillTap
    acceptedButtons: Qt.LeftButton
    onTapped: root.toggle()
  }

  DropArea {
    anchors.fill: parent
    onEntered: drag => {
      if (drag.hasUrls || drag.hasText) root.open()
    }
    onDropped: drop => {
      root.open()
      if (panelLoader.item && drop.hasUrls && drop.urls.length > 0) {
        panelLoader.item.handleDropUrls(drop.urls)
        drop.acceptProposedAction()
      }
    }
  }

  // Observe the top centre of the bar itself: indicators can shift Marea's label sideways.
  PointHandler {
    id: press
    parent: root.barSurface ?? root
    enabled: root.watchEdge
    acceptedButtons: Qt.AllButtons
  }

  HoverHandler {
    id: approach
    parent: root.barSurface ?? root
    enabled: root.watchEdge
    blocking: false
    readonly property bool nearCenter: hovered &&
      Math.abs(point.position.x - parent.width / 2) <= Math.max(root.width / 2, Style.space(48))
    property real deepestY: -1

    function track() {
      if (!nearCenter || press.active) {
        deepestY = -1
        return
      }
      const y = point.position.y
      const height = root.barSize
      if (deepestY < 0) {
        deepestY = y
        // A fast approach can land at the edge without a frame in the lower band.
        if (y <= height / 8) root.opened = true
        return
      }
      deepestY = Math.max(deepestY, y)
      if (y <= height / 3 && deepestY - y >= height / 4)
        root.opened = true
    }

    onPointChanged: track()
    onNearCenterChanged: track()
  }

  Timer {
    running: root.opened && !root.stickyOpen && !approach.nearCenter && !panelLoader.item?.pointerInside && !panelLoader.item?.holdOpen
    interval: 340
    onTriggered: root.close()
  }

  Loader {
    id: panelLoader
    active: root.watchEdge
    sourceComponent: Marea.Panel {
      screen: root.barWindow?.screen ?? null
      bar: root.bar
      shape: root.shape
      expanded: root.opened
      lastWeatherStatus: root.lastWeatherStatus
      onWeatherReceived: value => root.lastWeatherStatus = value
      onShapeSelected: value => root.setShape(value)
      onDismissed: root.close()
    }
  }
}
