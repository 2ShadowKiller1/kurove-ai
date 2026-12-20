import QtQuick
import QtQuick.Layouts
import qs.Commons

Flickable {
  id: page
  required property var app

  implicitHeight: Math.min(toolsCol.implicitHeight, app.pageMaxHeight)
  contentHeight: toolsCol.implicitHeight
  contentWidth: width
  clip: true
  boundsBehavior: Flickable.StopAtBounds

  ColumnLayout {
    id: toolsCol
    width: parent.width
    spacing: Style.space(9)

    MareaKit.SectionTitle { app: page.app; text: "Captura rápida" }
    Flow {
      Layout.fillWidth: true
      spacing: Style.space(6)
      Repeater {
        model: [
          { icon: "󰄀", name: "Captura de pantalla", command: "omarchy-capture-screenshot" },
          { icon: "󰑊", name: "Grabar pantalla", command: "omarchy-capture-screenrecording" },
          { icon: "󰕧", name: "Grabar con cámara", command: "omarchy-capture-screenrecording --with-webcam" }
        ]
        MareaKit.KitButton {
          required property var modelData
          app: page.app
          text: modelData.name
          glyph: modelData.icon
          onClicked: page.app.launch(modelData.command)
        }
      }
    }

    MareaKit.SectionTitle { app: page.app; text: "Correo"; font.pixelSize: Style.space(15) }
    MareaKit.Label {
      app: page.app
      Layout.fillWidth: true
      wrapMode: Text.Wrap
      color: page.app.muted
      font.pixelSize: Style.space(11)
      text: "Kurove AI no lee tu correo. Redactar abre tu aplicación predeterminada sin acceso al buzón."
    }
    MareaKit.KitButton { app: page.app; text: "Redactar correo"; glyph: "󰇮"; onClicked: page.app.launch("xdg-email mailto:") }

    MareaKit.SectionTitle { app: page.app; text: "Runtimes detectados"; font.pixelSize: Style.space(15) }
    Repeater {
      model: page.app.runtimesInfo?.runtimes ?? []
      RowLayout {
        required property var modelData
        Layout.fillWidth: true
        MareaKit.Label { app: page.app; text: String(modelData.name || ""); font.bold: true; font.pixelSize: Style.space(12) }
        MareaKit.Label {
          app: page.app
          Layout.fillWidth: true
          text: String(modelData.statusText || "")
          color: modelData.ready ? page.app.accentInk : page.app.muted
          font.pixelSize: Style.space(11)
          elide: Text.ElideRight
        }
      }
    }

    MareaKit.SectionTitle { app: page.app; text: "Atajos de teclado"; font.pixelSize: Style.space(15) }
    MareaKit.Label {
      app: page.app
      Layout.fillWidth: true
      wrapMode: Text.Wrap
      color: page.app.muted
      font.pixelSize: Style.space(11)
      text: "Ctrl+K paleta rápida · Alt+1..6 vistas · Tab navegar controles · Enter/Espacio activar · Shift+Enter nueva línea · Esc cerrar cajones o notch."
    }
  }
}
