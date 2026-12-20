import QtQuick
import Quickshell
import Quickshell.Services.Mpris
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "." as Marea

BarWidget {
  id: root
  moduleName: "th3rig.kurove-ai"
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

  // Passive live MPRIS lookup so idle browser instances (Chromium/Chrome) never hijack the pill when no audio plays.
  property string selectedMprisIdentity: ""
  function _isAudiblePlayer(p) {
    if (!p) return false
    if (p.isPlaying) return true
    const id = String(p.identity || p.dbusName || "").toLowerCase()
    const isBrowser = id.indexOf("chrom") !== -1 || id.indexOf("firefox") !== -1 || id.indexOf("brave") !== -1 || id.indexOf("edge") !== -1
    if (isBrowser) return false
    return Boolean(String(p.trackTitle || "").trim() || String(p.trackArtist || "").trim())
  }
  readonly property var mprisPlayers: Mpris.players ? Mpris.players.values : []
  function _playerKey(p) {
    return p ? String(p.identity || p.dbusName || "") : ""
  }
  readonly property var activePlayer: {
    if (selectedMprisIdentity !== "") {
      for (let i = 0; i < mprisPlayers.length; i++) {
        const p = mprisPlayers[i]
        if (_isAudiblePlayer(p) && _playerKey(p) === selectedMprisIdentity) return p
      }
    }
    for (let i = 0; i < mprisPlayers.length; i++) {
      const p = mprisPlayers[i]
      if (p && p.isPlaying) return p
    }
    for (let i = 0; i < mprisPlayers.length; i++) {
      const p = mprisPlayers[i]
      if (_isAudiblePlayer(p)) return p
    }
    return null
  }
  readonly property bool mediaPlaying: !!activePlayer && Boolean(activePlayer.isPlaying) && Boolean(activePlayer.trackTitle || activePlayer.trackArtist)
  readonly property bool aiBusy: Boolean(panelLoader.item?.aiRunning)
  readonly property int pendingDecisions: Number(panelLoader.item?.pendingApprovalsCount ?? 0)
  readonly property bool focusBusy: Boolean(panelLoader.item?.focusRunning)
  readonly property int focusRemainingSec: Number(panelLoader.item?.focusRemainingSec ?? 0)
  readonly property string focusClockText: {
    const s = Math.max(0, focusRemainingSec)
    const m = Math.floor(s / 60)
    const r = s % 60
    return (m < 10 ? "0" : "") + m + ":" + (r < 10 ? "0" : "") + r
  }
  readonly property bool isIdle: !mediaPlaying && !aiBusy && !focusBusy && pendingDecisions === 0
  readonly property bool animateBars: mediaPlaying && root.watchEdge && !root.bar?.barHidden && !root.bar?.sessionLocked && !Style.reduceMotion
  readonly property color pendingBadgeBg: Commons.Color.warning ?? "#c4a35a"
  readonly property color pendingBadgeInk: {
    const darkInk = Qt.rgba(0.063, 0.071, 0.078, 1)
    const lightInk = Qt.rgba(0.969, 0.973, 0.980, 1)
    return _contrastRatio(pendingBadgeBg, darkInk) >= _contrastRatio(pendingBadgeBg, lightInk) ? darkInk : lightInk
  }
  readonly property bool dragActiveInside: externalDrop.containsDrag || Boolean(panelLoader.item?.pointerInside)

  function _srgbChannel(c) {
    return c <= 0.03928 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4)
  }

  function _luminance(col) {
    return 0.2126 * _srgbChannel(col.r) + 0.7152 * _srgbChannel(col.g) + 0.0722 * _srgbChannel(col.b)
  }

  function _contrastRatio(a, b) {
    const la = _luminance(a)
    const lb = _luminance(b)
    return (Math.max(la, lb) + 0.05) / (Math.min(la, lb) + 0.05)
  }

  implicitWidth: Math.max(Style.space(42), Math.min(Style.space(220), label.implicitWidth + Style.space(20)))
  implicitHeight: barSize

  property bool openingGrace: false

  onOpenedChanged: {
    if (opened) {
      openingGrace = true
      handoffGraceTimer.restart()
    } else {
      openingGrace = false
      handoffGraceTimer.stop()
    }
  }

  Behavior on implicitWidth {
    NumberAnimation { duration: Style.duration(210); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
  }

  function setShape(value) {
    if (!["system", "square", "soft", "round"].includes(value)) return
    const entry = Object.assign({}, settings, { id: moduleName, shape: value })
    settings = entry
    bar?.shell?.updateEntryInline(moduleName, entry)
  }

  function open() {
    if (!watchEdge) return
    stickyOpen = false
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
    const allowed = ["home", "tray", "assistant", "decisions", "context", "agenda", "tools", "settings"]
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
    scale: pillTap.pressed ? 0.96 : 1.0
    Behavior on scale { NumberAnimation { duration: Style.duration(110); easing.type: Easing.OutCubic } }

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

      Canvas {
        id: symbolLbl
        anchors.centerIn: parent
        visible: !root.mediaPlaying || !root.activePlayer?.trackArtUrl
        width: Style.space(14)
        height: Style.space(14)
        property color kColor: root.bar?.barForeground ?? Commons.Color.foreground
        property color kDot: Commons.Color.accent
        onKColorChanged: requestPaint()
        onKDotChanged: requestPaint()
        onPaint: {
          const ctx = getContext("2d")
          const w = width, h = height
          ctx.clearRect(0, 0, w, h)
          ctx.strokeStyle = kColor
          ctx.lineWidth = 2.0
          ctx.lineCap = "round"
          ctx.lineJoin = "round"
          ctx.beginPath()
          ctx.moveTo(w * 0.24, h * 0.20)
          ctx.lineTo(w * 0.24, h * 0.80)
          ctx.moveTo(w * 0.78, h * 0.22)
          ctx.quadraticCurveTo(w * 0.44, h * 0.44, w * 0.26, h * 0.50)
          ctx.quadraticCurveTo(w * 0.44, h * 0.56, w * 0.78, h * 0.78)
          ctx.stroke()
          ctx.fillStyle = kDot
          ctx.beginPath()
          ctx.arc(w * 0.78, h * 0.50, w * 0.12, 0, Math.PI * 2, false)
          ctx.fill()
        }
      }
    }

    Text {
      id: pillText
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: root.aiBusy ? "Kurove AI…"
        : root.mediaPlaying ? String(root.activePlayer?.trackTitle || "Reproduciendo")
        : root.focusBusy ? ("Enfoque · " + root.focusClockText)
        : "Kurove AI"
      width: Math.min(implicitWidth, Style.space(116))
      elide: Text.ElideRight
      color: root.bar?.barForeground ?? Commons.Color.foreground
      opacity: root.isIdle ? 0.85 : 1.0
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

    // Pending approval count or live AI pulse when active (quiet when completely idle).
    Rectangle {
      anchors.verticalCenter: parent.verticalCenter
      visible: !root.mediaPlaying && root.pendingDecisions > 0
      width: Math.max(Style.space(16), pendLbl.implicitWidth + Style.space(6))
      height: Style.space(15)
      radius: Style.cornerRadius > 0 ? height / 2 : 0
      color: root.pendingBadgeBg
      Text {
        id: pendLbl
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: String(root.pendingDecisions)
        color: root.pendingBadgeInk
        font.pixelSize: Style.space(9)
        font.bold: true
      }
    }

    Rectangle {
      anchors.verticalCenter: parent.verticalCenter
      visible: !root.mediaPlaying && root.pendingDecisions === 0 && (root.aiBusy || root.focusBusy)
      width: Style.space(7)
      height: width
      radius: Style.cornerRadius > 0 ? width / 2 : 0
      color: Commons.Color.accent
      SequentialAnimation on opacity {
        running: (root.aiBusy || root.focusBusy) && !Style.reduceMotion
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
    id: externalDrop
    anchors.fill: parent
    anchors.leftMargin: -Style.space(48)
    anchors.rightMargin: -Style.space(48)
    onEntered: drag => {
      if (drag.source && (drag.source.mareaTraySource === true || drag.source.mareaTrayFolderSource === true)) {
        drag.accepted = false
        return
      }
      drag.accepted = true
      root.open()
      if (panelLoader.item && panelLoader.item.page !== "tray") panelLoader.item.page = "tray"
    }
    onDropped: drop => {
      if (drop.source && (drop.source.mareaTraySource === true || drop.source.mareaTrayFolderSource === true)) return
      root.open()
      if (panelLoader.item) {
        if (drop.hasUrls && drop.urls.length > 0) {
          panelLoader.item.handleDropUrls(drop.urls)
          drop.acceptProposedAction()
        } else if (drop.hasText && drop.text.trim() !== "") {
          panelLoader.item.handleDropUrls(["text:" + drop.text])
          drop.acceptProposedAction()
        }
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
    id: handoffGraceTimer
    interval: panelLoader.item?.currentPage === "tray" ? 3000 : 2000
    repeat: false
    onTriggered: root.openingGrace = false
  }

  Timer {
    running: root.opened && !root.stickyOpen && !root.openingGrace && !approach.nearCenter && !root.dragActiveInside && !panelLoader.item?.holdOpen
    interval: panelLoader.item?.currentPage === "tray" ? 3000 : 2000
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
      selectedMprisIdentity: root.selectedMprisIdentity
      onMprisIdentitySelected: value => root.selectedMprisIdentity = value
      onWeatherReceived: value => root.lastWeatherStatus = value
      onShapeSelected: value => root.setShape(value)
      onDismissed: root.close()
    }
  }
}
