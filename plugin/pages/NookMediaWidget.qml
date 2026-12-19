import QtQuick
import QtQuick.Controls.Basic as Controls
import QtQuick.Effects
import QtQuick.Layouts
import qs.Commons
import "../MareaFormat.js" as MareaFormat

NookWidgetFrame {
  id: widget
  showHeader: false
  accentRim: app.hasMedia && Boolean(app.activePlayer?.isPlaying)

  Flow {
    visible: widget.app.mprisPlayers.length > 1
    Layout.fillWidth: true
    spacing: Style.space(4)
    Repeater {
      model: widget.app.mprisPlayers
      MareaKit.KitButton {
        required property var modelData
        required property int index
        app: widget.app
        readonly property string pKey: widget.app.playerIdentityKey(modelData)
        readonly property bool isCurrent: widget.app.activePlayer === modelData
        text: (pKey || ("Reproductor " + (index + 1))) + (modelData.isPlaying ? " · ▶" : "")
        selected: isCurrent
        quiet: !isCurrent
        horizontalPadding: Style.space(6)
        verticalPadding: Style.space(3)
        onClicked: {
          widget.app.selectedMprisIdentity = pKey
          widget.app.mprisIdentitySelected(pKey)
        }
      }
    }
  }

  RowLayout {
    Layout.fillWidth: true
    spacing: Style.space(10)

    // Rounded album art / Marea hero tile.
    Item {
      Layout.preferredWidth: Style.space(58)
      Layout.preferredHeight: Style.space(58)
      Layout.alignment: Qt.AlignVCenter

      Rectangle {
        anchors.fill: parent
        radius: widget.app.shape === "square" ? 0 : Style.space(14)
        color: widget.app.buttonFill
        border.color: widget.app.shade(widget.app.ink, 0.12)
        border.width: 1
        visible: !widget.app.hasMedia || !widget.app.activePlayer?.trackArtUrl || artSource.status !== Image.Ready
        MareaKit.Label {
          app: widget.app
          anchors.centerIn: parent
          visible: widget.app.hasMedia
          text: "󰎈"
          font.family: Style.font.family
          font.pixelSize: Style.space(22)
          font.bold: true
          color: widget.app.ink
        }
        Canvas {
          anchors.centerIn: parent
          visible: !widget.app.hasMedia
          width: Style.space(26)
          height: Style.space(26)
          property color kColor: widget.app.ink
          property color kDot: widget.app.accentInk
          onPaint: {
            const ctx = getContext("2d")
            const w = width, h = height
            ctx.clearRect(0, 0, w, h)
            ctx.strokeStyle = kColor
            ctx.lineWidth = 2.4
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

      Image {
        id: artSource
        anchors.fill: parent
        visible: false
        source: (widget.app.hasMedia && widget.app.activePlayer?.trackArtUrl) ? widget.app.activePlayer.trackArtUrl : ""
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        smooth: true
      }

      Item {
        id: artMaskWrap
        anchors.fill: parent
        visible: false
        layer.enabled: true
        Rectangle {
          anchors.fill: parent
          radius: widget.app.shape === "square" ? 0 : Style.space(14)
          color: "black"
        }
      }

      MultiEffect {
        anchors.fill: parent
        visible: widget.app.hasMedia && Boolean(widget.app.activePlayer?.trackArtUrl) && artSource.status === Image.Ready
        source: artSource
        maskEnabled: true
        maskSource: artMaskWrap
        maskThresholdMin: 0.5
        maskSpreadAtMin: 1.0
      }

      Rectangle {
        visible: widget.app.hasMedia
        width: Style.space(20)
        height: Style.space(20)
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.rightMargin: -Style.space(2)
        anchors.bottomMargin: -Style.space(2)
        radius: widget.app.shape === "square" ? 0 : Style.space(6)
        color: widget.app.rawAccent
        MareaKit.Label {
          app: widget.app
          anchors.centerIn: parent
          text: "󰎈"
          font.family: Style.font.family
          font.pixelSize: Style.space(11)
          color: widget.app._bestBw(widget.app.rawAccent)
        }
      }

      MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: widget.app.page = "assistant"
      }
    }

    ColumnLayout {
      Layout.fillWidth: true
      Layout.minimumWidth: 0
      Layout.alignment: Qt.AlignVCenter
      spacing: Style.space(2)

      RowLayout {
        Layout.fillWidth: true
        spacing: Style.space(6)
        MareaKit.Label {
          app: widget.app
          Layout.fillWidth: true
          text: widget.app.hasMedia
            ? (widget.app.activePlayer.trackTitle || "Reproduciendo")
            : widget.app.systemUserName
          font.weight: Font.DemiBold
          font.pixelSize: Style.space(13)
          elide: Text.ElideRight
        }
        // Subtle 3-bar active indicator when playing.
        Row {
          visible: widget.app.hasMedia && Boolean(widget.app.activePlayer?.isPlaying)
          spacing: 2
          height: Style.space(11)
          Repeater {
            model: [
              { a: 0.35, b: 0.95, d: 440 },
              { a: 0.45, b: 1.00, d: 330 },
              { a: 0.30, b: 0.85, d: 500 }
            ]
            Item {
              required property var modelData
              width: 2
              height: Style.space(11)
              Rectangle {
                width: parent.width
                height: parent.height * modelData.b
                anchors.bottom: parent.bottom
                radius: 1
                color: widget.app.accentInk
                SequentialAnimation on height {
                  running: widget.app.expanded && widget.app.hasMedia && Boolean(widget.app.activePlayer?.isPlaying) && !Style.reduceMotion
                  loops: Animation.Infinite
                  NumberAnimation { to: Style.space(11) * modelData.a; duration: Style.duration(modelData.d); easing.type: Easing.InOutSine }
                  NumberAnimation { to: Style.space(11) * modelData.b; duration: Style.duration(modelData.d); easing.type: Easing.InOutSine }
                }
              }
            }
          }
        }
      }

      MareaKit.Label {
        app: widget.app
        Layout.fillWidth: true
        text: widget.app.hasMedia
          ? (widget.app.activePlayer.trackArtist || widget.app.activePlayer.trackAlbum || widget.app.activePlayer.identity || "Multimedia local")
          : ("Kurove AI · " + (widget.app.activeRole?.name ?? "Kurove"))
        color: widget.app.muted
        font.pixelSize: Style.space(11)
        elide: Text.ElideRight
      }

      MareaKit.Label {
        app: widget.app
        Layout.fillWidth: true
        visible: text !== ""
        text: widget.app.hasMedia
          ? String(widget.app.activePlayer.trackAlbum || widget.app.activePlayer.identity || "")
          : (widget.app.lastWeatherStatus || (widget.app.clockDate.toLocaleDateString(widget.app.locale, "ddd d MMM") + " · " + widget.app.clockDate.toLocaleTimeString(widget.app.locale, "HH:mm")))
        color: widget.app.shade(widget.app.ink, 0.45)
        font.pixelSize: Style.space(10)
        elide: Text.ElideRight
      }

      RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: Style.space(2)
        spacing: Style.space(4)
        visible: widget.app.hasMedia

        MareaKit.KitButton {
          app: widget.app
          glyph: "󰒮"
          quiet: true
          horizontalPadding: Style.space(5)
          verticalPadding: Style.space(3)
          enabled: Boolean(widget.app.activePlayer?.canGoPrevious)
          accessibleLabel: "Anterior"
          onClicked: widget.app.activePlayer?.previous()
        }
        MareaKit.KitButton {
          app: widget.app
          glyph: widget.app.activePlayer?.isPlaying ? "󰏤" : "󰐊"
          horizontalPadding: Style.space(7)
          verticalPadding: Style.space(3)
          enabled: Boolean(widget.app.activePlayer?.canTogglePlaying || widget.app.activePlayer?.canPlay || widget.app.activePlayer?.canPause)
          accessibleLabel: widget.app.activePlayer?.isPlaying ? "Pausar" : "Reproducir"
          onClicked: widget.app.activePlayer?.togglePlaying()
        }
        MareaKit.KitButton {
          app: widget.app
          glyph: "󰒭"
          quiet: true
          horizontalPadding: Style.space(5)
          verticalPadding: Style.space(3)
          enabled: Boolean(widget.app.activePlayer?.canGoNext)
          accessibleLabel: "Siguiente"
          onClicked: widget.app.activePlayer?.next()
        }
        Item { Layout.fillWidth: true }
        MareaKit.Label {
          app: widget.app
          visible: widget.app.hasTrackProgress
          text: MareaFormat.formatSeconds(widget.app.trackPosSec) + " / " + MareaFormat.formatSeconds(widget.app.trackLengthSec)
          color: widget.app.muted
          font.pixelSize: Style.space(10)
        }
      }

      RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: Style.space(2)
        visible: !widget.app.hasMedia
        spacing: Style.space(5)
        MareaKit.KitButton {
          app: widget.app
          text: "Kurove AI"
          glyph: "󰚩"
          primary: true
          horizontalPadding: Style.space(8)
          verticalPadding: Style.space(3)
          onClicked: widget.app.page = "assistant"
        }
        MareaKit.KitButton {
          app: widget.app
          text: "Sala"
          glyph: "󰡉"
          subtle: true
          horizontalPadding: Style.space(7)
          verticalPadding: Style.space(3)
          onClicked: {
            widget.app.roomMode = true
            widget.app.page = "assistant"
          }
        }
        Item { Layout.fillWidth: true }
      }
    }
  }

  // Seek bar when player reports track duration.
  Rectangle {
    id: seekTrack
    visible: widget.app.hasTrackProgress
    Layout.fillWidth: true
    Layout.preferredHeight: Style.space(3)
    radius: widget.app.shape === "square" ? 0 : height / 2
    color: widget.app.buttonFill
    activeFocusOnTab: Boolean(widget.app.activePlayer?.canSeek)
    border.width: seekTrack.activeFocus ? 2 : 0
    border.color: seekTrack.activeFocus ? widget.app.accentInk : "transparent"
    Accessible.role: Accessible.Slider
    Accessible.name: "Progreso de reproducción"
    Keys.onLeftPressed: event => {
      if (!widget.app.activePlayer || !widget.app.activePlayer.canSeek) return
      event.accepted = true
      widget.app.activePlayer.position = Math.max(0, widget.app.trackPosSec - 5)
      widget.app.mediaTick++
    }
    Keys.onRightPressed: event => {
      if (!widget.app.activePlayer || !widget.app.activePlayer.canSeek) return
      event.accepted = true
      widget.app.activePlayer.position = Math.min(widget.app.trackLengthSec, widget.app.trackPosSec + 5)
      widget.app.mediaTick++
    }
    Rectangle {
      width: seekTrack.width * Math.max(0, Math.min(1, widget.app.trackPosSec / Math.max(1, widget.app.trackLengthSec)))
      height: parent.height
      radius: parent.radius
      color: widget.app.accentInk
      Behavior on width { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
    }
    MouseArea {
      anchors.fill: parent
      anchors.topMargin: -4
      anchors.bottomMargin: -4
      enabled: Boolean(widget.app.activePlayer?.canSeek)
      cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
      onClicked: mouse => {
        if (!widget.app.activePlayer || !widget.app.activePlayer.canSeek) return
        const ratio = Math.max(0, Math.min(1, mouse.x / Math.max(1, width)))
        widget.app.activePlayer.position = ratio * widget.app.trackLengthSec
        widget.app.mediaTick++
      }
    }
  }

  // PipeWire volume row.
  RowLayout {
    id: sinkVolumeRow
    visible: widget.app.sinkAvailable
    Layout.fillWidth: true
    spacing: Style.space(5)

    MareaKit.KitButton {
      id: sinkMuteBtn
      app: widget.app
      glyph: (widget.app.sinkMuted || widget.app.sinkVolume <= 0.005) ? "󰖁" : (widget.app.sinkVolume < 0.35 ? "󰕿" : (widget.app.sinkVolume < 0.7 ? "󰖀" : "󰕾"))
      quiet: !widget.app.sinkMuted
      selected: widget.app.sinkMuted
      horizontalPadding: Style.space(4)
      verticalPadding: Style.space(2)
      implicitHeight: Style.space(20)
      accessibleLabel: widget.app.sinkMuted ? "Activar sonido" : "Silenciar salida de audio"
      onClicked: widget.app.toggleSinkMute()
    }
    Controls.Slider {
      id: volumeSlider
      objectName: "sinkVolumeSlider"
      activeFocusOnTab: true
      Layout.fillWidth: true
      Layout.minimumWidth: Style.space(56)
      implicitHeight: Style.space(18)
      from: 0.0
      to: 1.0
      stepSize: 0.01
      Accessible.role: Accessible.Slider
      Accessible.name: "Volumen de salida"
      Component.onCompleted: value = widget.app.sinkVolume
      onPressedChanged: widget.app.sinkSliderPressed = pressed
      onMoved: widget.app.queueSinkVolumeWrite(value)
      Keys.onLeftPressed: event => {
        event.accepted = true
        const nextV = Math.max(0.0, Math.min(1.0, widget.app.sinkVolume - 0.05))
        value = nextV
        widget.app.queueSinkVolumeWrite(nextV)
      }
      Keys.onRightPressed: event => {
        event.accepted = true
        const nextV = Math.max(0.0, Math.min(1.0, widget.app.sinkVolume + 0.05))
        value = nextV
        widget.app.queueSinkVolumeWrite(nextV)
      }
      Connections {
        target: widget.app
        function onSinkVolumeChanged() {
          if (!volumeSlider.pressed) volumeSlider.value = widget.app.sinkVolume
        }
      }
      background: Rectangle {
        x: volumeSlider.leftPadding
        y: volumeSlider.topPadding + volumeSlider.availableHeight / 2 - height / 2
        width: volumeSlider.availableWidth
        height: Style.space(3)
        radius: widget.app.shape === "square" ? 0 : height / 2
        color: widget.app.buttonFill
        Rectangle {
          width: volumeSlider.visualPosition * parent.width
          height: parent.height
          radius: parent.radius
          color: widget.app.sinkMuted ? widget.app.muted : widget.app.ink
        }
      }
      handle: Rectangle {
        x: volumeSlider.leftPadding + volumeSlider.visualPosition * (volumeSlider.availableWidth - width)
        y: volumeSlider.topPadding + volumeSlider.availableHeight / 2 - height / 2
        width: Style.space(10)
        height: Style.space(10)
        radius: widget.app.shape === "square" ? 0 : width / 2
        color: volumeSlider.pressed ? widget.app.accentInk : widget.app.ink
        border.color: (volumeSlider.activeFocus || volumeSlider.visualFocus) ? widget.app.accentInk : "transparent"
        border.width: (volumeSlider.activeFocus || volumeSlider.visualFocus) ? 2 : 0
      }
    }
    MareaKit.Label {
      app: widget.app
      text: widget.app.sinkMuted ? "Silencio" : (Math.round(widget.app.sinkVolume * 100) + "%")
      color: widget.app.sinkMuted ? widget.app.warnTint : widget.app.muted
      font.pixelSize: Style.space(10)
      Layout.minimumWidth: Style.space(28)
      horizontalAlignment: Text.AlignRight
    }
  }
}
