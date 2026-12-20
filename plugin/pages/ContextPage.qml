import QtQuick
import QtQuick.Layouts
import qs.Commons

Flickable {
  id: page
  required property var app
  property string tab: "sources" // "sources" | "conversations" | "notes"
  property string previewConvId: ""

  implicitHeight: Math.min(ctxCol.implicitHeight, app.pageMaxHeight)
  contentHeight: ctxCol.implicitHeight
  contentWidth: width
  clip: true
  boundsBehavior: Flickable.StopAtBounds

  ColumnLayout {
    id: ctxCol
    width: parent.width
    spacing: Style.space(8)

    RowLayout {
      Layout.fillWidth: true
      spacing: Style.space(6)
      MareaKit.SectionTitle { app: page.app; Layout.fillWidth: true; text: "Contexto unificado" }
      MareaKit.KitButton {
        objectName: "contextGraphBtn"
        app: page.app
        glyph: "󰌘"
        text: "Red neuronal"
        horizontalPadding: Style.space(9)
        verticalPadding: Style.space(4)
        onClicked: page.app.openDashboardSection("graph")
      }
    }

    MareaKit.Label {
      app: page.app
      Layout.fillWidth: true
      wrapMode: Text.Wrap
      color: page.app.muted
      font.pixelSize: Style.space(11)
      text: "Acumula archivos, conversaciones guardadas en ~/.local/share/marea/conversations/ o sesiones de agentes por referencia sin duplicar datos."
    }

    // Segmented inner tabs: Fuentes | Conversaciones | Notas
    Row {
      Layout.fillWidth: true
      spacing: Style.space(4)
      MareaKit.KitButton {
        objectName: "ctxTabSourcesBtn"
        app: page.app
        text: "Fuentes (" + page.app.sources.length + ")"
        selected: page.tab === "sources"
        subtle: page.tab !== "sources"
        horizontalPadding: Style.space(9)
        verticalPadding: Style.space(4)
        onClicked: page.tab = "sources"
      }
      MareaKit.KitButton {
        objectName: "ctxTabConversationsBtn"
        app: page.app
        text: "Conversaciones (" + page.app.agentConversations.length + ")"
        selected: page.tab === "conversations"
        subtle: page.tab !== "conversations"
        horizontalPadding: Style.space(9)
        verticalPadding: Style.space(4)
        onClicked: page.tab = "conversations"
      }
      MareaKit.KitButton {
        objectName: "ctxTabNotesBtn"
        app: page.app
        text: "Notas (" + page.app.savedNotes.length + ")"
        selected: page.tab === "notes"
        subtle: page.tab !== "notes"
        horizontalPadding: Style.space(9)
        verticalPadding: Style.space(4)
        onClicked: page.tab = "notes"
      }
    }

    ColumnLayout {
      visible: page.tab === "sources"
      Layout.fillWidth: true
      spacing: Style.space(8)

    GridLayout {
      Layout.fillWidth: true
      columns: page.app.compactHeader ? 2 : 3
      columnSpacing: Style.space(6)
      rowSpacing: Style.space(5)
      MareaKit.KitTextField {
        id: sourcePathField
        app: page.app
        Layout.columnSpan: page.app.compactHeader ? 2 : 1
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        cornerRadius: page.app.shape === "square" ? 0 : Style.space(8)
        padding: Style.space(7)
        placeholderText: "Ruta de archivo local (ej. ~/Documentos/nota.md)"
        onAccepted: {
          if (text.trim()) {
            page.app.mutateStore({ op: "add_source", path: text.trim(), sessionId: page.app.activeSessionId })
            text = ""
          }
        }
      }
      MareaKit.KitButton {
        app: page.app
        text: "Adjuntar"
        enabled: sourcePathField.text.trim() !== ""
        onClicked: {
          page.app.mutateStore({ op: "add_source", path: sourcePathField.text.trim(), sessionId: page.app.activeSessionId })
          sourcePathField.text = ""
        }
      }
      MareaKit.KitButton {
        app: page.app
        text: page.app.fileBrowserOpen ? "Cerrar explorador" : "Explorar"
        quiet: true
        onClicked: {
          if (page.app.fileBrowserOpen) page.app.fileBrowserOpen = false
          else page.app.openBrowserAt("")
        }
      }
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

    // Inline sandboxed local file browser (never spawns external window).
    Rectangle {
      visible: page.app.fileBrowserOpen
      Layout.fillWidth: true
      implicitHeight: browserCol.implicitHeight + Style.space(12)
      radius: page.app.shape === "square" ? 0 : Style.space(10)
      color: page.app.cardFill
      border.color: page.app.rim
      border.width: 1
      ColumnLayout {
        id: browserCol
        anchors.fill: parent
        anchors.margins: Style.space(6)
        spacing: Style.space(5)
        Flow {
          Layout.fillWidth: true
          spacing: Style.space(4)
          MareaKit.KitButton { app: page.app; text: "Subir"; quiet: true; onClicked: page.app.openBrowserAt(page.app.dirListing.parent) }
          MareaKit.KitButton { app: page.app; text: "Inicio"; quiet: true; onClicked: page.app.openBrowserAt(page.app.dirListing.home) }
          MareaKit.KitButton { app: page.app; text: "Notas Kurove"; quiet: true; onClicked: page.app.openBrowserAt(page.app.dirListing.notesDir) }
          MareaKit.Label {
            app: page.app
            width: Math.min(implicitWidth, browserCol.width)
            text: String(page.app.dirListing.path || "")
            color: page.app.muted
            font.pixelSize: Style.space(10)
            elide: Text.ElideMiddle
          }
        }
        Flickable {
          Layout.fillWidth: true
          Layout.preferredHeight: Style.space(145)
          contentHeight: dirEntriesCol.implicitHeight
          contentWidth: width
          clip: true
          Column {
            id: dirEntriesCol
            width: parent.width
            spacing: 2
            Repeater {
              model: page.app.dirListing.entries ?? []
              RowLayout {
                required property var modelData
                width: parent.width
                MareaKit.KitButton {
                  app: page.app
                  Layout.fillWidth: true
                  quiet: true
                  glyph: modelData.isDir ? "󰉋" : "󰈙"
                  text: modelData.name + (modelData.isDir ? "/" : (" (" + modelData.sizeBytes + " B)"))
                  onClicked: {
                    if (modelData.isDir) page.app.openBrowserAt(modelData.path)
                    else {
                      page.app.mutateStore({ op: "add_source", path: modelData.path, sessionId: page.app.activeSessionId })
                      page.app.fileBrowserOpen = false
                    }
                  }
                }
              }
            }
          }
        }
      }
    }

    MareaKit.Label {
      app: page.app
      visible: page.app.sources.length === 0
      Layout.fillWidth: true
      wrapMode: Text.Wrap
      color: page.app.muted
      font.pixelSize: Style.space(12)
      text: "No hay archivos locales adjuntados todavía."
    }

    Repeater {
      model: page.app.sources
      Rectangle {
        required property var modelData
        readonly property bool attached: page.app.hasSourceAttached(modelData.id)
        Layout.fillWidth: true
        implicitHeight: srcRow.implicitHeight + Style.space(12)
        radius: page.app.shape === "square" ? 0 : Style.space(10)
        color: page.app.cardFill
        border.color: attached ? page.app.accentInk : page.app.rim
        border.width: 1
        RowLayout {
          id: srcRow
          anchors.fill: parent
          anchors.margins: Style.space(6)
          spacing: Style.space(6)
          ColumnLayout {
            Layout.fillWidth: true
            spacing: 2
            MareaKit.Label {
              app: page.app
              Layout.fillWidth: true
              text: String(modelData.name || "")
              font.bold: true
              font.pixelSize: Style.space(12)
              elide: Text.ElideRight
            }
            MareaKit.Label {
              app: page.app
              Layout.fillWidth: true
              text: String(modelData.path || "") + " · " + (attached ? "Solo lectura · Activa en esta sesión" : "Solo local · No se envía")
              color: page.app.muted
              font.pixelSize: Style.space(10)
              elide: Text.ElideMiddle
            }
          }
          MareaKit.KitButton {
            app: page.app
            text: attached ? "Activa" : "Incluir"
            selected: attached
            onClicked: page.app.mutateStore({ op: "toggle_source", sourceId: modelData.id, sessionId: page.app.activeSessionId })
          }
          MareaKit.KitButton {
            app: page.app
            glyph: "󰆴"
            quiet: true
            accessibleLabel: "Quitar fuente " + String(modelData.name || "")
            onClicked: page.app.mutateStore({ op: "remove_source", sourceId: modelData.id })
          }
        }
      }
    }
    }

    // Conversaciones unificadas (Kurove AI + sesiones de agentes por referencia)
    ColumnLayout {
      visible: page.tab === "conversations"
      Layout.fillWidth: true
      spacing: Style.space(7)

      Rectangle {
        Layout.fillWidth: true
        implicitHeight: codexOptRow.implicitHeight + Style.space(10)
        radius: page.app.shape === "square" ? 0 : Style.space(10)
        color: page.app.cardFill
        border.color: (page.app.connectorsInfo?.context?.indexCodexSessions ?? false) ? page.app.accentInk : page.app.rim
        border.width: 1
        RowLayout {
          id: codexOptRow
          anchors.fill: parent
          anchors.margins: Style.space(6)
          spacing: Style.space(8)
          ColumnLayout {
            Layout.fillWidth: true
            spacing: 1
            MareaKit.Label {
              app: page.app
              Layout.fillWidth: true
              text: "Indexar sesiones locales de Codex (~/.codex/sessions)"
              font.bold: true
              font.pixelSize: Style.space(11)
            }
            MareaKit.Label {
              app: page.app
              Layout.fillWidth: true
              text: "Solo lectura por referencia, cero duplicación. Guardado Kurove AI: " + (page.app.conversationsDir || "~/.local/share/marea/conversations")
              color: page.app.muted
              font.pixelSize: Style.space(10)
              elide: Text.ElideMiddle
            }
          }
          MareaKit.KitButton {
            objectName: "ctxToggleCodexBtn"
            app: page.app
            readonly property bool codexOn: Boolean(page.app.connectorsInfo?.context?.indexCodexSessions ?? false)
            text: codexOn ? "Activo" : "Activar"
            selected: codexOn
            onClicked: page.app.mutateStore({ op: "set_codex_context_indexing", enabled: !codexOn })
          }
        }
      }

      MareaKit.Label {
        app: page.app
        visible: page.app.agentConversations.length === 0
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        color: page.app.muted
        font.pixelSize: Style.space(11)
        text: "Aún no hay conversaciones indexadas. Inicia una charla o activa el índice de sesiones Codex."
      }

      Repeater {
        model: page.app.agentConversations
        Rectangle {
          required property var modelData
          required property int index
          readonly property bool accumulated: page.app.hasConversationAttached(String(modelData.id || ""))
          readonly property bool viewing: page.previewConvId === String(modelData.id || "")
          Layout.fillWidth: true
          implicitHeight: convCol.implicitHeight + Style.space(12)
          radius: page.app.shape === "square" ? 0 : Style.space(10)
          color: page.app.cardFill
          border.color: accumulated ? page.app.accentInk : page.app.rim
          border.width: 1
          ColumnLayout {
            id: convCol
            anchors.fill: parent
            anchors.margins: Style.space(6)
            spacing: Style.space(4)
            RowLayout {
              Layout.fillWidth: true
              spacing: Style.space(6)
              ColumnLayout {
                Layout.fillWidth: true
                spacing: 1
                RowLayout {
                  Layout.fillWidth: true
                  spacing: Style.space(5)
                  Rectangle {
                    radius: page.app.shape === "square" ? 0 : Style.space(6)
                    color: accumulated ? page.app.selectedFill : page.app.buttonFill
                    border.color: accumulated ? page.app.accentInk : page.app.rim
                    border.width: 1
                    implicitWidth: badgeTxt.implicitWidth + Style.space(10)
                    implicitHeight: badgeTxt.implicitHeight + Style.space(4)
                    MareaKit.Label {
                      id: badgeTxt
                      anchors.centerIn: parent
                      app: page.app
                      text: modelData.origin === "codex" ? "Codex" : "Kurove AI"
                      color: accumulated ? page.app.accentInk : page.app.muted
                      font.bold: true
                      font.pixelSize: Style.space(9)
                    }
                  }
                  MareaKit.Label {
                    app: page.app
                    Layout.fillWidth: true
                    text: String(modelData.title || "Conversación")
                    font.bold: true
                    font.pixelSize: Style.space(12)
                    elide: Text.ElideRight
                  }
                }
                MareaKit.Label {
                  app: page.app
                  Layout.fillWidth: true
                  text: (modelData.turnCount ? (modelData.turnCount + " turnos · ") : "") + String(modelData.updatedAt || "") + " · " + String(modelData.excerpt || "")
                  color: page.app.muted
                  font.pixelSize: Style.space(10)
                  elide: Text.ElideRight
                }
              }
              MareaKit.KitButton {
                app: page.app
                text: viewing ? "Ocultar" : "Ver"
                quiet: true
                onClicked: page.previewConvId = viewing ? "" : String(modelData.id || "")
              }
              MareaKit.KitButton {
                objectName: "ctxAttachConvBtn_" + index
                app: page.app
                text: accumulated ? "Acumulada" : "+ Acumular"
                selected: accumulated
                onClicked: page.app.mutateStore({
                  op: accumulated ? "detach_conversation" : "attach_conversation",
                  sessionId: page.app.activeSessionId,
                  conversationId: String(modelData.id || ""),
                  origin: String(modelData.origin || "marea"),
                  title: String(modelData.title || ""),
                  path: String(modelData.path || "")
                })
              }
            }
            MareaKit.Label {
              app: page.app
              visible: viewing
              Layout.fillWidth: true
              text: String(modelData.excerpt || modelData.path || "")
              color: page.app.ink
              font.pixelSize: Style.space(11)
              wrapMode: Text.Wrap
            }
          }
        }
      }
    }

    ColumnLayout {
      visible: page.tab === "notes"
      Layout.fillWidth: true
      spacing: Style.space(8)

    MareaKit.SectionTitle {
      app: page.app
      text: "Notas guardadas en Kurove AI (" + page.app.savedNotes.length + ")"
      font.pixelSize: Style.space(15)
    }
    MareaKit.Label {
      app: page.app
      visible: page.app.savedNotes.length === 0
      Layout.fillWidth: true
      wrapMode: Text.Wrap
      color: page.app.muted
      font.pixelSize: Style.space(11)
      text: "Aún no hay notas en ~/.local/share/marea/notes/. Guarda respuestas desde el chat o usa el botón Nota en Inicio."
    }
    Repeater {
      model: page.app.savedNotes
      Rectangle {
        required property var modelData
        readonly property bool viewing: page.app.previewNoteName === modelData.name
        Layout.fillWidth: true
        implicitHeight: noteCol.implicitHeight + Style.space(12)
        radius: page.app.shape === "square" ? 0 : Style.space(10)
        color: page.app.cardFill
        border.color: viewing ? page.app.accentInk : page.app.rim
        border.width: 1
        ColumnLayout {
          id: noteCol
          anchors.fill: parent
          anchors.margins: Style.space(6)
          spacing: Style.space(4)
          RowLayout {
            Layout.fillWidth: true
            spacing: Style.space(6)
            ColumnLayout {
              Layout.fillWidth: true
              spacing: 1
              MareaKit.Label {
                app: page.app
                Layout.fillWidth: true
                text: String(modelData.name || "")
                font.bold: true
                font.pixelSize: Style.space(12)
                elide: Text.ElideRight
              }
              MareaKit.Label {
                app: page.app
                Layout.fillWidth: true
                text: String(modelData.updatedAt || "") + " · " + String(modelData.preview || "")
                color: page.app.muted
                font.pixelSize: Style.space(10)
                elide: Text.ElideRight
              }
            }
            MareaKit.KitButton {
              app: page.app
              text: viewing ? "Ocultar" : "Leer"
              quiet: true
              onClicked: page.app.previewNoteName = (viewing ? "" : modelData.name)
            }
            MareaKit.KitButton {
              app: page.app
              text: "Usar en AI"
              onClicked: {
                page.app.mutateStore({ op: "add_source", path: modelData.path, sessionId: page.app.activeSessionId })
                page.app.page = "assistant"
              }
            }
            MareaKit.KitButton {
              app: page.app
              glyph: "󰆴"
              quiet: true
              accessibleLabel: "Eliminar nota " + String(modelData.name || "")
              onClicked: page.app.mutateStore({ op: "delete_note", filename: modelData.name })
            }
          }
          MareaKit.Label {
            app: page.app
            visible: viewing
            Layout.fillWidth: true
            text: String(modelData.excerpt || "")
            font.pixelSize: Style.space(11)
            wrapMode: Text.Wrap
          }
        }
      }
    }
    }
  }
}
