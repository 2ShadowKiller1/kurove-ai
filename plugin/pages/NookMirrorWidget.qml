import QtQuick
import QtQuick.Controls.Basic as Controls
import QtQuick.Effects
import QtQuick.Layouts
import QtMultimedia
import qs.Commons

NookWidgetFrame {
  id: widget
  objectName: "nookMirrorWidget"
  glyph: "󰖠"
  title: "Espejo local"
  showHeader: !flatInStrip
  badgeText: widget.app.mirrorActive ? "Activo" : "Opt-in"
  accentRim: widget.app.mirrorActive

  Item {
    Layout.alignment: Qt.AlignHCenter | Qt.AlignVCenter
    Layout.fillWidth: true
    implicitWidth: widget.flatInStrip ? Style.space(76) : Style.space(82)
    implicitHeight: widget.flatInStrip ? Style.space(76) : Style.space(82)

    Controls.Button {
      id: mirrorBtn
      objectName: "nookMirrorBtn"
      anchors.centerIn: parent
      width: widget.flatInStrip ? Style.space(74) : Style.space(80)
      height: widget.flatInStrip ? Style.space(74) : Style.space(80)
      activeFocusOnTab: true
      hoverEnabled: true
      padding: 0
      Accessible.role: Accessible.Button
      Accessible.name: widget.app.mirrorActive ? "Apagar espejo de cámara" : "Abrir espejo de cámara local"
      onClicked: widget.app.mirrorActive = !widget.app.mirrorActive
      Keys.onReturnPressed: event => { event.accepted = true; widget.app.mirrorActive = !widget.app.mirrorActive }
      Keys.onSpacePressed: event => { event.accepted = true; widget.app.mirrorActive = !widget.app.mirrorActive }

      background: Rectangle {
        radius: widget.app.shape === "square" ? 0 : width / 2
        color: (mirrorBtn.hovered || mirrorBtn.activeFocus) ? widget.app.hoverFill : widget.app.buttonFill
        border.width: (mirrorBtn.activeFocus || mirrorBtn.visualFocus) ? 2 : (widget.app.mirrorActive ? 1.5 : 1)
        border.color: (mirrorBtn.activeFocus || mirrorBtn.visualFocus || widget.app.mirrorActive) ? widget.app.accentInk : widget.app.rim
        Behavior on color { ColorAnimation { duration: Style.duration(140) } }
        Behavior on border.color { ColorAnimation { duration: Style.duration(140) } }
      }

      contentItem: Item {
        anchors.fill: parent

        Column {
          anchors.centerIn: parent
          spacing: Style.space(3)
          visible: !widget.app.mirrorActive
          MareaKit.Label {
            app: widget.app
            anchors.horizontalCenter: parent.horizontalCenter
            text: "󰖠"
            font.family: Style.font.family
            font.pixelSize: Style.space(22)
            color: mirrorBtn.hovered ? widget.app.ink : widget.app.muted
          }
          MareaKit.Label {
            app: widget.app
            anchors.horizontalCenter: parent.horizontalCenter
            text: "Espejo"
            font.pixelSize: Style.space(11)
            color: mirrorBtn.hovered ? widget.app.ink : widget.app.muted
          }
        }

        Loader {
          id: mirrorLoader
          anchors.fill: parent
          active: widget.app.mirrorActive && widget.app.expanded && widget.app.page === "home" && widget.app.hasNookWidget("mirror")
          sourceComponent: Component {
            Item {
              id: camBox
              anchors.fill: parent

              MediaDevices { id: camDevices }
              readonly property bool hasCamera: camDevices.videoInputs.length > 0

              CaptureSession {
                camera: Camera {
                  id: localCam
                  active: camBox.hasCamera
                  cameraDevice: camBox.hasCamera ? camDevices.defaultVideoInput : null
                }
                videoOutput: camOutput
              }

              VideoOutput {
                id: camOutput
                anchors.fill: parent
                visible: false
                fillMode: VideoOutput.PreserveAspectCrop
                transform: Scale {
                  origin.x: camOutput.width / 2
                  xScale: -1
                }
              }

              Item {
                id: camMask
                anchors.fill: parent
                visible: false
                layer.enabled: true
                Rectangle {
                  anchors.fill: parent
                  radius: widget.app.shape === "square" ? 0 : width / 2
                  color: "black"
                }
              }

              MultiEffect {
                anchors.fill: parent
                visible: camBox.hasCamera && localCam.error === Camera.NoError
                source: camOutput
                maskEnabled: true
                maskSource: camMask
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1.0
              }

              Column {
                anchors.centerIn: parent
                spacing: 2
                visible: !camBox.hasCamera || localCam.error !== Camera.NoError
                MareaKit.Label {
                  app: widget.app
                  anchors.horizontalCenter: parent.horizontalCenter
                  text: "󰖠"
                  font.family: Style.font.family
                  font.pixelSize: Style.space(18)
                  color: widget.app.warnTint
                }
                MareaKit.Label {
                  app: widget.app
                  anchors.horizontalCenter: parent.horizontalCenter
                  text: !camBox.hasCamera ? "Sin cámara" : "No disp."
                  font.pixelSize: Style.space(9)
                  color: widget.app.muted
                }
              }

              Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Style.space(5)
                visible: mirrorBtn.hovered && camBox.hasCamera && localCam.error === Camera.NoError
                width: stopLbl.implicitWidth + Style.space(10)
                height: stopLbl.implicitHeight + Style.space(4)
                radius: height / 2
                color: Qt.rgba(0, 0, 0, 0.72)
                MareaKit.Label {
                  id: stopLbl
                  app: widget.app
                  anchors.centerIn: parent
                  text: "Apagar"
                  font.pixelSize: Style.space(9)
                }
              }
            }
          }
        }
      }
    }
  }
}
