import QtQuick
import QtQuick.Layouts
import qs.Commons

Flickable {
  id: page
  required property var app

  implicitHeight: Math.min(setCol.implicitHeight, app.pageMaxHeight)
  contentHeight: setCol.implicitHeight
  contentWidth: width
  clip: true
  boundsBehavior: Flickable.StopAtBounds

  ColumnLayout {
    id: setCol
    width: parent.width
    spacing: Style.space(9)

    MareaKit.SectionTitle { app: page.app; text: "Aspecto del notch" }
    MareaKit.Label { app: page.app; text: "Esquinas"; color: page.app.muted; font.pixelSize: Style.space(11) }
    Flow {
      Layout.fillWidth: true
      spacing: Style.space(6)
      Repeater {
        model: [
          { value: "system", name: "Sistema" },
          { value: "square", name: "Rectas" },
          { value: "soft", name: "Suaves" },
          { value: "round", name: "Redondeadas" }
        ]
        MareaKit.KitButton {
          required property var modelData
          app: page.app
          text: modelData.name
          selected: page.app.shape === modelData.value
          onClicked: page.app.shapeSelected(modelData.value)
        }
      }
    }

    MareaKit.SectionTitle { app: page.app; text: "Privacidad y datos locales"; font.pixelSize: Style.space(15) }
    MareaKit.Label {
      app: page.app
      Layout.fillWidth: true
      wrapMode: Text.Wrap
      color: page.app.muted
      font.pixelSize: Style.space(11)
      text: "Las sesiones, roles, bandeja, notas, rutinas y auditoría se guardan localmente en: " + (page.app.snapshot?.dataDir ?? "~/.local/share/marea") + "\n" +
            "Las consultas AI se envían a Codex (OpenAI) en modo efímero (--ephemeral) y solo lectura aislada sin acceso a tu carpeta personal salvo las fuentes que adjuntes."
    }

    Flow {
      Layout.fillWidth: true
      spacing: Style.space(6)
      MareaKit.KitButton {
        app: page.app
        visible: !page.app.confirmWipeOpen
        text: "Borrar todo el historial local"
        onClicked: page.app.confirmWipeOpen = true
      }
      MareaKit.KitButton {
        app: page.app
        visible: page.app.confirmWipeOpen
        text: "Confirmar borrado completo"
        highlightWarn: true
        onClicked: {
          page.app.confirmWipeOpen = false
          page.app.mutateStore({ op: "wipe_all" })
        }
      }
      MareaKit.KitButton {
        app: page.app
        visible: page.app.confirmWipeOpen
        text: "Cancelar"
        quiet: true
        onClicked: page.app.confirmWipeOpen = false
      }
    }
  }
}
