import QtQuick
import QtQuick.Layouts
import qs.Commons

Flickable {
  id: page
  required property var app

  implicitHeight: Math.min(decCol.implicitHeight, app.pageMaxHeight)
  contentHeight: decCol.implicitHeight
  contentWidth: width
  clip: true
  boundsBehavior: Flickable.StopAtBounds

  ColumnLayout {
    id: decCol
    width: parent.width
    spacing: Style.space(8)

    RowLayout {
      Layout.fillWidth: true
      MareaKit.SectionTitle { app: page.app; Layout.fillWidth: true; text: "Necesita tu decisión" }
      MareaKit.KitButton {
        app: page.app
        visible: page.app.approvals.some(a => a.status !== "pending")
        text: "Limpiar resueltas"
        quiet: true
        onClicked: page.app.mutateStore({ op: "clear_resolved_approvals" })
      }
    }

    MareaKit.Label {
      app: page.app
      Layout.fillWidth: true
      wrapMode: Text.Wrap
      color: page.app.muted
      font.pixelSize: Style.space(11)
      text: "Ninguna acción se ejecuta sin tu aprobación explícita. Cada decisión queda registrada."
    }
    MareaKit.Label {
      app: page.app
      visible: page.app.coreFeedback !== ""
      Layout.fillWidth: true
      wrapMode: Text.Wrap
      color: page.app.accentInk
      font.pixelSize: Style.space(11)
      text: page.app.coreFeedback
    }

    Rectangle {
      visible: page.app.approvals.length === 0
      Layout.fillWidth: true
      implicitHeight: emptyDecLbl.implicitHeight + Style.space(18)
      radius: page.app.shape === "square" ? 0 : Style.space(11)
      color: page.app.cardFill
      border.color: page.app.rim
      border.width: 1
      MareaKit.Label {
        id: emptyDecLbl
        app: page.app
        anchors.fill: parent
        anchors.margins: Style.space(9)
        wrapMode: Text.Wrap
        color: page.app.muted
        font.pixelSize: Style.space(12)
        text: "No hay acciones propuestas. Pide a Kurove AI guardar una nota, programar un recordatorio, capturar pantalla o preparar un borrador de correo."
      }
    }

    Repeater {
      model: page.app.approvals
      Rectangle {
        required property var modelData
        Layout.fillWidth: true
        implicitHeight: aprCardCol.implicitHeight + Style.space(14)
        radius: page.app.shape === "square" ? 0 : Style.space(11)
        color: page.app.cardFill
        border.color: modelData.status === "pending" ? page.app.warnTint : page.app.rim
        border.width: 1
        ColumnLayout {
          id: aprCardCol
          anchors.fill: parent
          anchors.margins: Style.space(7)
          spacing: Style.space(4)
          RowLayout {
            Layout.fillWidth: true
            MareaKit.Label {
              app: page.app
              Layout.fillWidth: true
              text: String(modelData.roleName || "Kurove AI") + " · " + String(modelData.title || "")
              font.bold: true
              font.pixelSize: Style.space(12)
            }
            MareaKit.Label {
              app: page.app
              text: modelData.status === "pending" ? "Pendiente"
                : modelData.status === "approved" ? "Aprobada"
                : modelData.status === "rejected" ? "Rechazada" : "Error"
              color: modelData.status === "pending" ? page.app.warnTint : page.app.muted
              font.pixelSize: Style.space(11)
            }
          }
          MareaKit.Label {
            app: page.app
            visible: Boolean(modelData.reason)
            Layout.fillWidth: true
            text: String(modelData.reason || "")
            color: page.app.muted
            font.pixelSize: Style.space(11)
            wrapMode: Text.Wrap
          }
          MareaKit.Label {
            app: page.app
            Layout.fillWidth: true
            text: "Acción exacta: " + String(modelData.preview || "")
            font.pixelSize: Style.space(11)
            wrapMode: Text.Wrap
          }
          Rectangle {
            visible: modelData.action?.type === "save_memory"
            Layout.fillWidth: true
            implicitHeight: memAprCol.implicitHeight + Style.space(10)
            radius: page.app.shape === "square" ? 0 : Style.space(8)
            color: page.app.buttonFill
            border.color: page.app.rim
            border.width: 1
            ColumnLayout {
              id: memAprCol
              anchors.fill: parent
              anchors.margins: Style.space(5)
              spacing: 2
              MareaKit.Label {
                app: page.app
                Layout.fillWidth: true
                text: "Memoria curada · Nota: " + String(modelData.action?.params?.noteFile || "memoria.md")
                font.bold: true
                font.pixelSize: Style.space(10)
                color: page.app.accentInk
                wrapMode: Text.Wrap
              }
              MareaKit.Label {
                app: page.app
                Layout.fillWidth: true
                text: "Clave: " + String(modelData.action?.params?.key || "")
                font.pixelSize: Style.space(10)
                wrapMode: Text.Wrap
              }
              MareaKit.Label {
                app: page.app
                Layout.fillWidth: true
                text: "Dato: " + String(modelData.action?.params?.fact || modelData.preview || "")
                color: page.app.muted
                font.pixelSize: Style.space(10)
                wrapMode: Text.Wrap
              }
            }
          }
          RowLayout {
            visible: modelData.status === "pending"
            spacing: Style.space(6)
            MareaKit.KitButton {
              app: page.app
              text: "Aprobar y ejecutar"
              selected: true
              onClicked: page.app.mutateStore({ op: "resolve_approval", approvalId: modelData.id, decision: "approve" })
            }
            MareaKit.KitButton {
              app: page.app
              text: "Rechazar"
              subtle: true
              onClicked: page.app.mutateStore({ op: "resolve_approval", approvalId: modelData.id, decision: "reject" })
            }
          }
          MareaKit.Label {
            app: page.app
            visible: modelData.status !== "pending" && Boolean(modelData.resultMessage)
            Layout.fillWidth: true
            text: String(modelData.resultMessage || "")
            color: page.app.muted
            font.pixelSize: Style.space(10)
            wrapMode: Text.Wrap
          }
        }
      }
    }

    MareaKit.SectionTitle {
      app: page.app
      visible: page.app.auditEntries.length > 0
      text: "Registro de auditoría"
      font.pixelSize: Style.space(15)
    }
    Repeater {
      model: page.app.auditEntries.slice(0, 12)
      RowLayout {
        required property var modelData
        Layout.fillWidth: true
        spacing: Style.space(6)
        MareaKit.Label {
          app: page.app
          text: modelData.decision === "approved" ? "✓" : modelData.decision === "rejected" ? "✕" : "!"
          color: modelData.decision === "approved" ? page.app.accentInk : page.app.muted
          font.bold: true
        }
        MareaKit.Label {
          app: page.app
          Layout.fillWidth: true
          text: String(modelData.title || "") + " — " + String(modelData.result || "")
          color: page.app.muted
          font.pixelSize: Style.space(11)
          elide: Text.ElideRight
        }
      }
    }
  }
}
