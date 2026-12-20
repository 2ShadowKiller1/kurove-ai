import QtQuick
import QtQuick.Controls.Basic as Controls
import QtQuick.Layouts
import qs.Commons

Rectangle {
  id: palRect
  required property var app

  function searchKindLabel(kind) {
    const k = String(kind || "").toLowerCase()
    if (k === "session") return "Sesión"
    if (k === "message") return "Mensaje"
    if (k === "note") return "Nota"
    if (k === "source") return "Fuente"
    if (k === "routine") return "Rutina"
    if (k === "audit") return "Auditoría"
    return "Resultado"
  }

  function paletteItems() {
    const q = (app.paletteQuery || "").trim().toLowerCase()
    const items = []
    function pushItem(kind, title, sub, act) {
      if (!q || title.toLowerCase().includes(q) || sub.toLowerCase().includes(q) || kind.toLowerCase().includes(q))
        items.push({ kind: kind, title: title, sub: sub, act: act })
    }
    pushItem("Vista", "Nook · Multimedia, atajos y espejo", "Reproductor, volumen, captura, agenda y cámara", { type: "page", value: "home" })
    pushItem("Vista", "Tray · Bandeja local", "Arrastrar y soltar archivos o recortes", { type: "page", value: "tray" })
    pushItem("Vista", "Kurove AI · Chat y Sala", "Conversación, roles editables y Lienzo", { type: "page", value: "assistant" })
    pushItem("Vista", "Decisiones · Aprobaciones", "Solicitudes pendientes y auditoría", { type: "page", value: "decisions" })
    pushItem("Vista", "Contexto · Fuentes y Notas", "Archivos locales y notas guardadas", { type: "page", value: "context" })
    pushItem("Vista", "Agenda · Recordatorios y Rutinas", "Calendario mensual, avisos y rutinas", { type: "page", value: "agenda" })
    pushItem("Acción", "Nueva sesión de chat", "Crear conversación independiente", { type: "new_session" })
    pushItem("Acción", "Activar modo Sala colaborativa", "Combinar varios roles sobre un objetivo", { type: "room_mode" })
    pushItem("Acción", "Pegar del portapapeles a Bandeja", "Solo lectura explícita mediante wl-paste", { type: "paste_tray" })
    const sessions = app.sessions || []
    for (let i = 0; i < sessions.length; i++) {
      const s = sessions[i]
      pushItem("Sesión", String(s.name || ""), (s.messages?.length ?? 0) + " mensajes", { type: "session", id: s.id })
    }
    const roles = app.roles || []
    for (let i = 0; i < roles.length; i++) {
      const r = roles[i]
      pushItem("Rol", r.glyph + " " + r.name, r.title, { type: "role", id: r.id })
    }
    const savedNotes = app.savedNotes || []
    for (let i = 0; i < savedNotes.length; i++) {
      const n = savedNotes[i]
      pushItem("Nota", n.name, n.preview || "Nota local en Kurove AI", { type: "note", name: n.name })
    }
    const routines = app.routines || []
    for (let i = 0; i < routines.length; i++) {
      const rtn = routines[i]
      pushItem("Rutina", rtn.name, rtn.prompt, { type: "routine", id: rtn.id })
    }
    return items.slice(0, 14)
  }

  function runPaletteAction(act) {
    app.paletteOpen = false
    if (!act) return
    if (act.type === "page") app.page = act.value
    else if (act.type === "new_session") {
      app.page = "assistant"
      app.mutateStore({ op: "create_session", name: "Sesión " + (app.sessions.length + 1), roleId: app.activeRole?.id ?? "marea-lead" })
    } else if (act.type === "room_mode") {
      app.roomMode = true
      app.page = "assistant"
    } else if (act.type === "paste_tray") {
      app.pasteFromClipboard()
    } else if (act.type === "session") {
      app.mutateStore({ op: "select_session", sessionId: act.id })
      app.page = "assistant"
    } else if (act.type === "role") {
      app.roomMode = false
      app.mutateStore({ op: "update_session", sessionId: app.activeSessionId, roleId: act.id })
      app.page = "assistant"
    } else if (act.type === "note") {
      app.previewNoteName = act.name
      app.page = "context"
    } else if (act.type === "routine") {
      app.page = "agenda"
      app.runRoutineNow(act.id)
    }
  }

  visible: app.paletteOpen
  Layout.fillWidth: true
  implicitHeight: palCol.implicitHeight + Style.space(12)
  radius: app.shape === "square" ? 0 : Style.space(11)
  color: app.cardFill
  border.color: app.accentInk
  border.width: 1

  ColumnLayout {
    id: palCol
    anchors.fill: parent
    anchors.margins: Style.space(7)
    spacing: Style.space(5)

    MareaKit.KitTextField {
      id: palInput
      objectName: "paletteInput"
      app: palRect.app
      Layout.fillWidth: true
      text: palRect.app.paletteQuery
      placeholderText: "Ir a vista, sesión, rol, nota o rutina…"
      onTextChanged: palRect.app.paletteQuery = text
      onAccepted: {
        const matches = palRect.paletteItems()
        if (matches.length > 0) palRect.runPaletteAction(matches[0].act)
        else if (palRect.app.searchHits.length > 0) palRect.app.openSearchHit(palRect.app.searchHits[0])
      }
      Connections {
        target: palRect.app
        function onPaletteOpenChanged() {
          if (palRect.app.paletteOpen) Qt.callLater(() => palInput.forceActiveFocus())
        }
      }
    }

    Flow {
      id: palFlow
      Layout.fillWidth: true
      spacing: Style.space(4)
      Repeater {
        model: palRect.paletteItems()
        MareaKit.KitButton {
          required property var modelData
          app: palRect.app
          text: modelData.kind + ": " + modelData.title
          width: Math.min(implicitWidth, palFlow.width)
          subtle: true
          onClicked: palRect.runPaletteAction(modelData.act)
        }
      }
    }

    Rectangle {
      visible: palRect.app.paletteQuery.trim() !== ""
      Layout.fillWidth: true
      Layout.preferredHeight: 1
      color: palRect.app.rim
      opacity: 0.6
    }

    RowLayout {
      visible: palRect.app.paletteQuery.trim() !== ""
      Layout.fillWidth: true
      spacing: Style.space(6)
      MareaKit.Label {
        app: palRect.app
        visible: palRect.app.searchBusy || palRect.app.searchHits.length > 0 || palRect.app.searchError === ""
        Layout.fillWidth: true
        text: palRect.app.searchBusy
          ? "Buscando en el historial y notas locales…"
          : (palRect.app.searchHits.length > 0 ? ("Resultados locales (" + palRect.app.searchHits.length + ")") : "Sin coincidencias locales")
        color: palRect.app.muted
        font.pixelSize: Style.space(10)
      }
      MareaKit.Label {
        app: palRect.app
        visible: !palRect.app.searchBusy && palRect.app.searchError !== ""
        Layout.fillWidth: palRect.app.searchHits.length === 0
        Layout.minimumWidth: 0
        wrapMode: Text.Wrap
        text: palRect.app.searchError
        color: palRect.app.errTint
        font.pixelSize: Style.space(10)
      }
    }

    Flickable {
      visible: palRect.app.paletteQuery.trim() !== "" && palRect.app.searchHits.length > 0
      Layout.fillWidth: true
      Layout.preferredHeight: Math.min(Style.space(180), searchHitsCol.implicitHeight)
      contentHeight: searchHitsCol.implicitHeight
      contentWidth: width
      clip: true
      boundsBehavior: Flickable.StopAtBounds
      Column {
        id: searchHitsCol
        width: parent.width
        spacing: Style.space(4)
        Repeater {
          model: palRect.app.searchHits
          Controls.Button {
            id: hitBtn
            required property var modelData
            width: parent.width
            activeFocusOnTab: true
            hoverEnabled: true
            padding: Style.space(5)
            Accessible.role: Accessible.Button
            Accessible.name: palRect.searchKindLabel(modelData.kind) + ": " + String(modelData.title || "")
            onClicked: palRect.app.openSearchHit(modelData)
            Keys.onReturnPressed: event => { event.accepted = true; palRect.app.openSearchHit(modelData) }
            Keys.onSpacePressed: event => { event.accepted = true; palRect.app.openSearchHit(modelData) }
            contentItem: RowLayout {
              spacing: Style.space(6)
              Rectangle {
                implicitWidth: kindTag.implicitWidth + Style.space(8)
                implicitHeight: kindTag.implicitHeight + Style.space(3)
                radius: palRect.app.shape === "square" ? 0 : Style.space(5)
                color: palRect.app.selectedFill
                MareaKit.Label {
                  id: kindTag
                  app: palRect.app
                  anchors.centerIn: parent
                  text: palRect.searchKindLabel(hitBtn.modelData.kind)
                  color: palRect.app.selectedInk
                  font.pixelSize: Style.space(9)
                  font.bold: true
                }
              }
              ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 1
                MareaKit.Label {
                  app: palRect.app
                  Layout.fillWidth: true
                  text: String(hitBtn.modelData.title || "")
                  font.bold: true
                  font.pixelSize: Style.space(11)
                  elide: Text.ElideRight
                }
                MareaKit.Label {
                  app: palRect.app
                  visible: String(hitBtn.modelData.snippet || "").trim() !== ""
                  Layout.fillWidth: true
                  text: String(hitBtn.modelData.snippet || "")
                  color: palRect.app.muted
                  font.pixelSize: Style.space(10)
                  elide: Text.ElideRight
                }
              }
            }
            background: Rectangle {
              radius: palRect.app.shape === "square" ? 0 : Style.space(7)
              color: (hitBtn.hovered || hitBtn.visualFocus || hitBtn.activeFocus) ? palRect.app.hoverFill : palRect.app.buttonFill
              border.color: (hitBtn.visualFocus || hitBtn.activeFocus) ? palRect.app.accentInk : palRect.app.rim
              border.width: (hitBtn.visualFocus || hitBtn.activeFocus) ? 2 : 1
            }
          }
        }
      }
    }
  }
}
