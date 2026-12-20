import QtQuick
import QtQuick.Controls.Basic as Controls
import QtQuick.Layouts
import qs.Commons
import ".." as Marea
import "../MareaFormat.js" as MareaFormat

ColumnLayout {
  id: page
  required property var app

  spacing: Style.space(8)

  // Compact Single-Strip AI Studio Header (borderless floating capsule, zero boxed clutter).
  Flow {
    Layout.fillWidth: true
    spacing: Style.space(5)

    // Session switcher + create + rename cluster.
    Row {
      spacing: Style.space(3)
      MareaKit.KitButton {
        app: page.app
        text: page.app.activeSession?.name ?? "Sesión"
        glyph: "󰭹"
        subtle: true
        horizontalPadding: Style.space(8)
        verticalPadding: Style.space(3)
        accessibleLabel: "Cambiar sesión (" + page.app.sessions.length + ")"
        onClicked: page.app.cycleSession(1)
      }
      MareaKit.KitButton {
        app: page.app
        glyph: "󰐕"
        quiet: true
        horizontalPadding: Style.space(5)
        verticalPadding: Style.space(3)
        accessibleLabel: "Nueva sesión"
        onClicked: page.app.mutateStore({ op: "create_session", name: "Sesión " + (page.app.sessions.length + 1), roleId: page.app.activeRole?.id ?? "marea-lead" })
      }
      MareaKit.KitButton {
        app: page.app
        glyph: "󰏫"
        quiet: true
        horizontalPadding: Style.space(5)
        verticalPadding: Style.space(3)
        selected: page.app.sessionRenameOpen
        accessibleLabel: "Renombrar sesión"
        onClicked: page.app.sessionRenameOpen = !page.app.sessionRenameOpen
      }
    }

    // Segmented Directo / Sala pill.
    Rectangle {
      implicitWidth: modeSegRow.implicitWidth + Style.space(4)
      implicitHeight: modeSegRow.implicitHeight + Style.space(4)
      radius: page.app.shape === "square" ? 0 : height / 2
      color: page.app.cardFill
      border.color: page.app.rim
      border.width: 1
      Row {
        id: modeSegRow
        anchors.centerIn: parent
        spacing: Style.space(2)
        MareaKit.KitButton {
          objectName: "directModeBtn"
          app: page.app
          text: "Directo"
          verticalPadding: Style.space(2)
          horizontalPadding: Style.space(8)
          selected: !page.app.roomMode && !page.app.orchestrateMode
          quiet: page.app.roomMode || page.app.orchestrateMode
          onClicked: { page.app.roomMode = false; page.app.orchestrateMode = false }
        }
        MareaKit.KitButton {
          objectName: "roomModeBtn"
          app: page.app
          text: "Sala (" + page.app.selectedRoomRoleObjects().length + ")"
          glyph: "󰡉"
          verticalPadding: Style.space(2)
          horizontalPadding: Style.space(8)
          selected: page.app.roomMode && !page.app.orchestrateMode
          quiet: !page.app.roomMode || page.app.orchestrateMode
          onClicked: { page.app.orchestrateMode = false; page.app.roomMode = true }
        }
        MareaKit.KitButton {
          objectName: "orchestrateModeBtn"
          app: page.app
          text: "Orquesta"
          glyph: "✦"
          verticalPadding: Style.space(2)
          horizontalPadding: Style.space(8)
          selected: page.app.orchestrateMode
          quiet: !page.app.orchestrateMode
          onClicked: { page.app.roomMode = false; page.app.orchestrateMode = true }
        }
      }
    }

    // Role + Roles editor cluster.
    Row {
      spacing: Style.space(3)
      MareaKit.KitButton {
        app: page.app
        visible: !page.app.roomMode && !page.app.orchestrateMode
        text: page.app.activeRole?.name ?? "Kurove"
        glyph: page.app.activeRole?.glyph ?? "✦"
        subtle: true
        horizontalPadding: Style.space(8)
        verticalPadding: Style.space(3)
        accessibleLabel: "Cambiar rol activo"
        onClicked: page.app.cycleRole(1)
      }
      MareaKit.KitButton {
        app: page.app
        text: "Roles"
        quiet: true
        horizontalPadding: Style.space(6)
        verticalPadding: Style.space(3)
        selected: page.app.roleEditorOpen
        onClicked: page.app.roleEditorOpen = !page.app.roleEditorOpen
      }
    }

    // Context + Runtime/Model quick pills.
    Row {
      spacing: Style.space(4)
      MareaKit.KitButton {
        app: page.app
        readonly property int srcCount: (page.app.activeSession?.attachedSourceIds?.length ?? 0) + (page.app.activeSession?.attachedConversationRefs?.length ?? 0)
        text: srcCount === 1 ? "1 contexto" : (srcCount + " contextos")
        glyph: "󰈙"
        subtle: srcCount === 0
        selected: srcCount > 0
        horizontalPadding: Style.space(7)
        verticalPadding: Style.space(3)
        onClicked: page.app.page = "context"
      }
      MareaKit.KitButton {
        app: page.app
        visible: Boolean(page.app.runtimesInfo?.anyReady || page.app.runtimesInfo?.codexReady)
        text: page.app.activeRuntimeId.toUpperCase()
        quiet: true
        horizontalPadding: Style.space(6)
        verticalPadding: Style.space(3)
        accessibleLabel: "Cambiar motor AI (Codex, Claude, OpenCode, Gemini)"
        onClicked: page.app.cycleRuntime()
      }
      MareaKit.KitButton {
        id: modelBtn
        app: page.app
        visible: page.app.availableModels.length > 0
        glyph: (page.app.runtimesInfo?.anyReady || page.app.runtimesInfo?.codexReady) ? "●" : "○"
        text: page.app.activeModelId || "modelo"
        quiet: true
        horizontalPadding: Style.space(6)
        verticalPadding: Style.space(3)
        accessibleLabel: "Cambiar modelo"
        onClicked: page.app.cycleModel(1)
      }
      MareaKit.KitButton {
        id: effortBtn
        app: page.app
        visible: page.app.availableModels.length > 0
        text: page.app.effortLabel(page.app.activeEffort)
        quiet: true
        horizontalPadding: Style.space(6)
        verticalPadding: Style.space(3)
        accessibleLabel: "Cambiar esfuerzo de razonamiento"
        onClicked: page.app.cycleEffort()
      }
      Rectangle {
        visible: page.app.availableModels.length === 0
        implicitWidth: offlineLbl.implicitWidth + Style.space(12)
        implicitHeight: Style.space(24)
        anchors.verticalCenter: parent.verticalCenter
        radius: height / 2
        color: page.app.cardFill
        Row {
          anchors.centerIn: parent
          spacing: Style.space(4)
          Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: 6; height: 6; radius: 3
            color: page.app.runtimesInfo?.codexReady ? page.app.accentInk : page.app.errTint
          }
          MareaKit.Label {
            id: offlineLbl
            app: page.app
            text: page.app.runtimesInfo?.codexReady ? "Codex listo" : "Codex sin sesión"
            color: page.app.runtimesInfo?.codexReady ? page.app.muted : page.app.errTint
            font.pixelSize: Style.space(10)
          }
        }
      }
    }
  }

  // Multi-role selector strip when Sala or Orquesta is active.
  Rectangle {
    visible: page.app.roomMode || page.app.orchestrateMode
    Layout.fillWidth: true
    implicitHeight: roomStripCol.implicitHeight + Style.space(10)
    radius: page.app.shape === "square" ? 0 : Style.space(12)
    color: page.app.cardFill
    border.color: page.app.shade(page.app.accentInk, 0.35)
    border.width: 1
    ColumnLayout {
      id: roomStripCol
      anchors.fill: parent
      anchors.margins: Style.space(5)
      spacing: Style.space(4)
      MareaKit.Label {
        app: page.app
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        text: page.app.orchestrateMode
          ? "Orquesta paralela (Kurove descompone, subagentes trabajan en paralelo y sintetiza):"
          : "Orden en Sala (2–4 roles; el último sintetiza):"
        color: page.app.muted
        font.pixelSize: Style.space(10)
      }
      Flow {
        Layout.fillWidth: true
        spacing: Style.space(4)
        Repeater {
          model: page.app.roles
          MareaKit.KitButton {
            required property var modelData
            objectName: "roomRoleChip_" + modelData.id
            app: page.app
            readonly property int orderNum: (page.app.roomRoleIds || []).indexOf(modelData.id) + 1
            text: (orderNum > 0 ? orderNum + ". " : "") + modelData.glyph + " " + modelData.name
            selected: orderNum > 0
            quiet: orderNum === 0
            onClicked: page.app.toggleRoomRole(modelData.id)
          }
        }
      }
    }
  }

  // Inline session rename / delete bar.
  Rectangle {
    visible: page.app.sessionRenameOpen
    Layout.fillWidth: true
    implicitHeight: renameRow.implicitHeight + Style.space(12)
    radius: page.app.shape === "square" ? 0 : Style.space(12)
    color: page.app.cardFill
    border.color: page.app.rim
    border.width: 1
    RowLayout {
      id: renameRow
      anchors.fill: parent
      anchors.margins: Style.space(6)
      spacing: Style.space(6)
      MareaKit.KitTextField {
        id: sessionNameField
        app: page.app
        Layout.fillWidth: true
        text: page.app.activeSession?.name ?? ""
        placeholderText: "Nombre de la sesión"
        maximumLength: 80
        onAccepted: {
          if (text.trim()) page.app.mutateStore({ op: "update_session", sessionId: page.app.activeSessionId, name: text.trim() })
          page.app.sessionRenameOpen = false
        }
      }
      MareaKit.KitButton {
        app: page.app
        text: "Guardar"
        primary: true
        onClicked: {
          if (sessionNameField.text.trim())
            page.app.mutateStore({ op: "update_session", sessionId: page.app.activeSessionId, name: sessionNameField.text.trim() })
          page.app.sessionRenameOpen = false
        }
      }
      MareaKit.KitButton {
        app: page.app
        text: "Borrar sesión"
        quiet: true
        onClicked: {
          page.app.sessionRenameOpen = false
          page.app.mutateStore({ op: "delete_session", sessionId: page.app.activeSessionId })
        }
      }
    }
  }

  // Inline editable role drawer.
  Rectangle {
    visible: page.app.roleEditorOpen
    Layout.fillWidth: true
    implicitHeight: roleEditorCol.implicitHeight + Style.space(14)
    radius: page.app.shape === "square" ? 0 : Style.space(12)
    color: page.app.cardFill
    border.color: page.app.rim
    border.width: 1
    ColumnLayout {
      id: roleEditorCol
      anchors.fill: parent
      anchors.margins: Style.space(7)
      spacing: Style.space(6)
      RowLayout {
        Layout.fillWidth: true
        MareaKit.Label { app: page.app; Layout.fillWidth: true; text: page.app.editingRoleId ? "Editar rol" : "Roles del espacio"; font.bold: true; font.pixelSize: Style.space(12) }
        MareaKit.KitButton {
          app: page.app
          text: "Sugeridos"
          quiet: true
          onClicked: page.app.mutateStore({ op: "restore_starter_roles" })
        }
        MareaKit.KitButton {
          app: page.app
          text: "Nuevo rol"
          quiet: true
          onClicked: {
            page.app.editingRoleId = ""
            roleNameField.text = ""
            roleTitleField.text = ""
            roleInstrField.text = ""
          }
        }
        MareaKit.KitButton { app: page.app; text: "Listo"; quiet: true; onClicked: page.app.roleEditorOpen = false }
      }
      Flow {
        Layout.fillWidth: true
        spacing: Style.space(4)
        Repeater {
          model: page.app.roles
          MareaKit.KitButton {
            required property var modelData
            app: page.app
            text: modelData.glyph + " " + modelData.name + " · " + modelData.title
            selected: page.app.editingRoleId === modelData.id
            quiet: page.app.editingRoleId !== modelData.id
            onClicked: {
              page.app.editingRoleId = modelData.id
              roleNameField.text = modelData.name
              roleTitleField.text = modelData.title
              roleInstrField.text = modelData.instructions
            }
          }
        }
      }
      GridLayout {
        Layout.fillWidth: true
        columns: page.app.compactHeader ? 1 : 2
        columnSpacing: Style.space(6)
        rowSpacing: Style.space(5)
        MareaKit.KitTextField {
          id: roleNameField
          app: page.app
          Layout.fillWidth: page.app.compactHeader
          Layout.preferredWidth: page.app.compactHeader ? -1 : Style.space(150)
          placeholderText: "Nombre (ej. Notas)"
          maximumLength: 48
        }
        MareaKit.KitTextField {
          id: roleTitleField
          app: page.app
          Layout.fillWidth: true
          placeholderText: "Especialidad (ej. Síntesis y orden)"
          maximumLength: 64
        }
      }
      MareaKit.KitTextField {
        id: roleInstrField
        app: page.app
        Layout.fillWidth: true
        placeholderText: "Instrucciones del rol en español…"
        maximumLength: 2000
      }
      RowLayout {
        Layout.fillWidth: true
        MareaKit.KitButton {
          app: page.app
          text: page.app.editingRoleId ? "Guardar cambios" : "Crear rol"
          primary: true
          enabled: roleNameField.text.trim() !== "" && roleInstrField.text.trim() !== ""
          onClicked: {
            page.app.mutateStore({
              op: "save_role",
              id: page.app.editingRoleId,
              name: roleNameField.text.trim(),
              title: roleTitleField.text.trim(),
              instructions: roleInstrField.text.trim()
            })
            page.app.roleEditorOpen = false
          }
        }
        MareaKit.KitButton {
          app: page.app
          visible: page.app.editingRoleId !== "" && page.app.editingRoleId !== "marea-lead"
          text: "Eliminar rol"
          quiet: true
          onClicked: {
            page.app.mutateStore({ op: "delete_role", roleId: page.app.editingRoleId })
            page.app.editingRoleId = ""
          }
        }
      }
    }
  }

  // Editorial Conversation Stream (borderless AI turns + right-aligned user pills).
  Flickable {
    id: chatFlickable
    Layout.fillWidth: true
    Layout.fillHeight: true
    Layout.minimumHeight: Style.space(195)
    Layout.preferredHeight: Math.min(Style.space(320), Math.max(Style.space(195), chatCol.implicitHeight + Style.space(10)))
    contentHeight: chatCol.implicitHeight
    contentWidth: width
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    Component.onCompleted: page.app.chatScroller = chatFlickable
    Component.onDestruction: if (page.app.chatScroller === chatFlickable) page.app.chatScroller = null

    Column {
      id: chatCol
      width: parent.width
      spacing: Style.space(10)

      // Sleek Centered Editorial Hero Empty State (no giant box).
      Item {
        visible: page.app.conversation.length === 0 && page.app.pendingPromptText === "" && page.app.streamingText === ""
        width: parent.width
        implicitHeight: emptyHeroCol.implicitHeight + Style.space(16)

        ColumnLayout {
          id: emptyHeroCol
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(9)

          RowLayout {
            Layout.fillWidth: true
            spacing: Style.space(10)

            Rectangle {
              Layout.preferredWidth: Style.space(42)
              Layout.preferredHeight: Style.space(42)
              radius: page.app.shape === "square" ? 0 : Style.space(13)
              color: page.app.shade(page.app.rawAccent, 0.14)
              border.color: page.app.shade(page.app.accentInk, 0.48)
              border.width: 1.5
              MareaKit.Label {
                app: page.app
                anchors.centerIn: parent
                text: page.app.roomMode ? "󰡉" : (page.app.activeRole?.glyph ?? "≈")
                font.family: Style.font.family
                font.pixelSize: Style.space(20)
                font.bold: true
                color: page.app.accentInk
              }
            }

            ColumnLayout {
              Layout.fillWidth: true
              spacing: 2
              MareaKit.Label {
                app: page.app
                Layout.fillWidth: true
                text: page.app.roomMode
                  ? ("Sala · " + page.app.selectedRoomRoleObjects().map(r => r.glyph + " " + r.name).join(" → "))
                  : ((page.app.activeRole?.name ?? "Kurove AI") + " · " + (page.app.activeRole?.title ?? "Orquestadora principal"))
                font.weight: Font.DemiBold
                font.pixelSize: Style.space(15)
                elide: Text.ElideRight
              }
              MareaKit.Label {
                app: page.app
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: page.app.muted
                font.pixelSize: Style.space(11)
                text: "Modo privado y efímero · Solo lectura sobre tus fuentes seleccionadas"
              }
            }
          }

          Flow {
            id: starterPromptFlow
            Layout.fillWidth: true
            spacing: Style.space(6)
            Repeater {
              model: [
                { icon: "󰄬", label: "Planificar 4 prioridades de hoy", prompt: "Crea una lista interactiva (<marea_canvas>) con 4 prioridades de hoy" },
                { icon: "󰢌", label: "Recordatorio en 20 min", prompt: "Propón un recordatorio en 20 min para revisar Kurove AI" },
                { icon: "󰈙", label: "Resumir fuentes adjuntas", prompt: "Resume el contexto adjunto citando fuentes [Fuente: ...]" }
              ]
              MareaKit.KitButton {
                required property var modelData
                app: page.app
                glyph: modelData.icon
                text: modelData.label
                width: Math.min(implicitWidth, starterPromptFlow.width)
                subtle: true
                horizontalPadding: Style.space(10)
                verticalPadding: Style.space(5)
                enabled: !page.app.aiRunning
                onClicked: page.app.askMarea(modelData.prompt)
              }
            }
          }
        }
      }

      Repeater {
        model: page.app.conversation
        Item {
          id: msgWrap
          required property var modelData
          readonly property bool isUser: modelData.role === "user"
          readonly property var linkedApproval: modelData.approvalId ? page.app.approvalForId(modelData.approvalId) : null
          readonly property var roomContribs: page.app.asList(modelData.roomContributions)
          readonly property bool showContribs: Boolean(page.app.expandedRoomMessageIds[modelData.id])
          width: parent.width
          implicitHeight: isUser ? userPill.implicitHeight : assistantCol.implicitHeight

          // User message: sleek right-aligned accent capsule (never a giant full-width box).
          Rectangle {
            id: userPill
            visible: msgWrap.isUser
            anchors.right: parent.right
            width: Math.min(parent.width * 0.84, Math.max(Style.space(140), userTextLbl.implicitWidth + Style.space(28)))
            implicitHeight: userInnerCol.implicitHeight + Style.space(14)
            radius: page.app.shape === "square" ? 0 : Style.space(16)
            color: page.app.shade(page.app.rawAccent, 0.22)
            border.color: page.app.shade(page.app.accentInk, 0.35)
            border.width: 1

            ColumnLayout {
              id: userInnerCol
              anchors.fill: parent
              anchors.margins: Style.space(7)
              anchors.leftMargin: Style.space(10)
              anchors.rightMargin: Style.space(10)
              spacing: Style.space(2)

              TextEdit {
                id: userTextLbl
                Layout.fillWidth: true
                readOnly: true
                selectByMouse: true
                activeFocusOnTab: false
                textFormat: TextEdit.PlainText
                wrapMode: TextEdit.Wrap
                color: page.app.ink
                selectedTextColor: page.app.surface
                selectionColor: page.app.accentInk
                font.family: page.app.bar?.fontFamily ?? Style.font.family
                font.pixelSize: Style.space(12)
                text: String(msgWrap.modelData.text ?? "").slice(0, 12000)
              }

              MareaKit.Label {
                app: page.app
                visible: (msgWrap.modelData.sentSources?.length ?? 0) > 0
                Layout.alignment: Qt.AlignRight
                text: msgWrap.modelData.sentSources.length === 1 ? "1 fuente" : (msgWrap.modelData.sentSources.length + " fuentes")
                color: page.app.muted
                font.pixelSize: Style.space(9)
              }
            }
          }

          // Assistant / Room message: borderless editorial turn directly on #000000.
          ColumnLayout {
            id: assistantCol
            visible: !msgWrap.isUser
            anchors.left: parent.left
            anchors.right: parent.right
            spacing: Style.space(6)

            RowLayout {
              Layout.fillWidth: true
              spacing: Style.space(6)
              Rectangle {
                width: Style.space(22); height: Style.space(22)
                radius: page.app.shape === "square" ? 0 : width / 2
                color: page.app.shade(page.app.rawAccent, 0.18)
                border.color: page.app.shade(page.app.accentInk, 0.45)
                border.width: 1
                MareaKit.Label {
                  app: page.app
                  anchors.centerIn: parent
                  text: "≈"
                  font.pixelSize: Style.space(11)
                  font.bold: true
                  color: page.app.accentInk
                }
              }
              MareaKit.Label {
                app: page.app
                text: msgWrap.modelData.roleName || "Kurove AI"
                font.weight: Font.DemiBold
                font.pixelSize: Style.space(12)
                color: page.app.ink
              }
              Rectangle {
                visible: Boolean(msgWrap.modelData.model)
                implicitWidth: msgModelLbl.implicitWidth + Style.space(10)
                implicitHeight: msgModelLbl.implicitHeight + Style.space(4)
                radius: page.app.shape === "square" ? 0 : height / 2
                color: page.app.buttonFill
                MareaKit.Label {
                  id: msgModelLbl
                  app: page.app
                  anchors.centerIn: parent
                  text: String(msgWrap.modelData.model || "")
                  color: page.app.muted
                  font.pixelSize: Style.space(9)
                }
              }
              Item { Layout.fillWidth: true }
              MareaKit.Label {
                app: page.app
                visible: (msgWrap.modelData.sentSources?.length ?? 0) > 0
                text: msgWrap.modelData.sentSources.length === 1 ? "1 fuente" : (msgWrap.modelData.sentSources.length + " fuentes")
                color: page.app.muted
                font.pixelSize: Style.space(10)
              }
              MareaKit.KitButton {
                app: page.app
                text: "Copiar"
                quiet: true
                horizontalPadding: Style.space(6)
                verticalPadding: Style.space(2)
                onClicked: page.app.copyPlainText(msgWrap.modelData.text)
              }
              MareaKit.KitButton {
                app: page.app
                text: "Nota"
                quiet: true
                horizontalPadding: Style.space(6)
                verticalPadding: Style.space(2)
                onClicked: page.app.mutateStore({
                  op: "save_note_direct",
                  filename: "respuesta-" + String(msgWrap.modelData.id || "marea") + ".md",
                  content: String(msgWrap.modelData.text || "")
                })
              }
            }

            // Expandable collaborative Room breakdown.
            ColumnLayout {
              visible: msgWrap.roomContribs.length > 0
              Layout.fillWidth: true
              Layout.leftMargin: Style.space(28)
              spacing: Style.space(4)
              MareaKit.KitButton {
                app: page.app
                text: msgWrap.showContribs ? ("Ocultar aportes de sala (" + msgWrap.roomContribs.length + ")") : ("Ver aportes de sala (" + msgWrap.roomContribs.length + ")")
                subtle: true
                onClicked: page.app.toggleRoomExpanded(msgWrap.modelData.id)
              }
              Repeater {
                model: msgWrap.showContribs ? msgWrap.roomContribs : []
                Rectangle {
                  required property var modelData
                  Layout.fillWidth: true
                  implicitHeight: rcCol.implicitHeight + Style.space(10)
                  radius: page.app.shape === "square" ? 0 : Style.space(10)
                  color: page.app.cardFill
                  border.color: page.app.rim
                  border.width: 1
                  ColumnLayout {
                    id: rcCol
                    anchors.fill: parent
                    anchors.margins: Style.space(6)
                    spacing: 2
                    MareaKit.Label {
                      app: page.app
                      text: String(modelData.glyph || "✦") + " " + String(modelData.roleName || "")
                      font.bold: true
                      color: page.app.accentInk
                      font.pixelSize: Style.space(10)
                    }
                    MareaKit.Label {
                      app: page.app
                      Layout.fillWidth: true
                      text: String(modelData.text || "")
                      font.pixelSize: Style.space(11)
                      wrapMode: Text.Wrap
                    }
                  }
                }
              }
            }

            TextEdit {
              Layout.fillWidth: true
              Layout.leftMargin: Style.space(28)
              readOnly: true
              selectByMouse: true
              activeFocusOnTab: false
              textFormat: TextEdit.RichText
              wrapMode: TextEdit.Wrap
              color: page.app.ink
              selectedTextColor: page.app.surface
              selectionColor: page.app.accentInk
              font.family: page.app.bar?.fontFamily ?? Style.font.family
              font.pixelSize: Style.space(12)
              text: MareaFormat.toSafeRichText(msgWrap.modelData.text ?? "", page.app.accentInk.toString(), page.app.muted.toString(), page.app.buttonFill.toString())
            }

            // Declarative interactive Canvas / Lienzo block.
            Marea.CanvasCard {
              visible: Boolean(msgWrap.modelData.canvas)
              Layout.fillWidth: true
              Layout.leftMargin: Style.space(28)
              canvasData: msgWrap.modelData.canvas ?? ({})
              ink: page.app.ink
              muted: page.app.muted
              rim: page.app.rim
              fillColor: page.app.cardFill
              tileColor: page.app.buttonFill
              accentInk: page.app.accentInk
              selectedFill: page.app.selectedFill
              radiusPx: page.app.shape === "square" ? 0 : Style.space(12)
              onToggleItem: idx => page.app.mutateStore({
                op: "toggle_canvas_item",
                sessionId: page.app.activeSessionId,
                messageId: msgWrap.modelData.id,
                index: idx
              })
              onSaveAsNote: page.app.mutateStore({
                op: "save_note_direct",
                filename: String(msgWrap.modelData.canvas?.title || "lienzo") + ".md",
                content: page.app.canvasMarkdown(msgWrap.modelData.canvas)
              })
            }

            // Clickable cited local source attribution pills + inline snippet inspection.
            Flow {
              visible: (msgWrap.modelData.citedSources?.length ?? 0) > 0
              Layout.fillWidth: true
              Layout.leftMargin: Style.space(28)
              spacing: Style.space(4)
              Repeater {
                model: msgWrap.modelData.citedSources ?? []
                MareaKit.KitButton {
                  required property var modelData
                  app: page.app
                  readonly property string key: String(modelData.name || "")
                  text: "Fuente: " + key
                  selected: page.app.inspectedSourceKey === key
                  subtle: page.app.inspectedSourceKey !== key
                  onClicked: page.app.inspectedSourceKey = (page.app.inspectedSourceKey === key ? "" : key)
                }
              }
            }
            Rectangle {
              readonly property var activeCite: {
                const cites = page.app.asList(msgWrap.modelData.citedSources)
                if (!page.app.inspectedSourceKey || !cites.length) return null
                for (let i = 0; i < cites.length; i++)
                  if (cites[i]?.name === page.app.inspectedSourceKey) return cites[i]
                return null
              }
              visible: Boolean(activeCite)
              Layout.fillWidth: true
              Layout.leftMargin: Style.space(28)
              implicitHeight: citePreviewLbl.implicitHeight + Style.space(10)
              radius: page.app.shape === "square" ? 0 : Style.space(10)
              color: page.app.cardFill
              border.color: page.app.accentInk
              border.width: 1
              MareaKit.Label {
                id: citePreviewLbl
                app: page.app
                anchors.fill: parent
                anchors.margins: Style.space(5)
                wrapMode: Text.Wrap
                font.pixelSize: Style.space(10)
                color: page.app.muted
                text: {
                  const info = page.app.sourceSnippetForName(page.app.inspectedSourceKey)
                  return info.path + "\n" + info.preview
                }
              }
            }

            // Inline proposed action awaiting explicit human approval.
            Rectangle {
              visible: !!msgWrap.linkedApproval
              Layout.fillWidth: true
              Layout.leftMargin: Style.space(28)
              implicitHeight: inlineAprCol.implicitHeight + Style.space(12)
              radius: page.app.shape === "square" ? 0 : Style.space(12)
              color: page.app.cardFill
              border.color: msgWrap.linkedApproval?.status === "pending" ? page.app.warnTint : page.app.rim
              border.width: 1

              ColumnLayout {
                id: inlineAprCol
                anchors.fill: parent
                anchors.margins: Style.space(7)
                spacing: Style.space(4)
                RowLayout {
                  Layout.fillWidth: true
                  MareaKit.Label {
                    app: page.app
                    Layout.fillWidth: true
                    text: String(msgWrap.linkedApproval?.title ?? "")
                    font.bold: true
                    font.pixelSize: Style.space(11)
                  }
                  MareaKit.Label {
                    app: page.app
                    text: msgWrap.linkedApproval?.status === "pending" ? "Pendiente"
                      : msgWrap.linkedApproval?.status === "approved" ? "Aprobada"
                      : msgWrap.linkedApproval?.status === "rejected" ? "Rechazada" : "Error"
                    color: msgWrap.linkedApproval?.status === "pending" ? page.app.warnTint : page.app.muted
                    font.pixelSize: Style.space(10)
                  }
                }
                MareaKit.Label {
                  app: page.app
                  Layout.fillWidth: true
                  text: String(msgWrap.linkedApproval?.preview ?? "")
                  color: page.app.muted
                  font.pixelSize: Style.space(10)
                  wrapMode: Text.Wrap
                }
                ColumnLayout {
                  visible: msgWrap.linkedApproval?.action?.type === "save_memory"
                  Layout.fillWidth: true
                  spacing: 2
                  MareaKit.Label {
                    app: page.app
                    Layout.fillWidth: true
                    text: "Nota: " + String(msgWrap.linkedApproval?.action?.params?.noteFile || "memoria.md") + " · Clave: " + String(msgWrap.linkedApproval?.action?.params?.key || "")
                    color: page.app.ink
                    font.pixelSize: Style.space(10)
                    wrapMode: Text.Wrap
                  }
                  MareaKit.Label {
                    app: page.app
                    Layout.fillWidth: true
                    text: "Dato: " + String(msgWrap.linkedApproval?.action?.params?.fact || "")
                    color: page.app.muted
                    font.pixelSize: Style.space(10)
                    wrapMode: Text.Wrap
                  }
                }
                RowLayout {
                  visible: msgWrap.linkedApproval?.status === "pending"
                  spacing: Style.space(5)
                  MareaKit.KitButton {
                    app: page.app
                    text: "Aprobar y ejecutar"
                    primary: true
                    onClicked: page.app.mutateStore({ op: "resolve_approval", approvalId: msgWrap.linkedApproval.id, decision: "approve" })
                  }
                  MareaKit.KitButton {
                    app: page.app
                    text: "Rechazar"
                    subtle: true
                    onClicked: page.app.mutateStore({ op: "resolve_approval", approvalId: msgWrap.linkedApproval.id, decision: "reject" })
                  }
                }
                MareaKit.Label {
                  app: page.app
                  visible: msgWrap.linkedApproval?.status !== "pending" && Boolean(msgWrap.linkedApproval?.resultMessage)
                  Layout.fillWidth: true
                  text: String(msgWrap.linkedApproval?.resultMessage ?? "")
                  color: page.app.muted
                  font.pixelSize: Style.space(10)
                  wrapMode: Text.Wrap
                }
              }
            }
          }
        }
      }

      // Pending user prompt pill + live wave indicator & Sala step chips.
      Item {
        visible: page.app.pendingPromptText !== ""
        width: parent.width
        implicitHeight: pendingStack.implicitHeight

        ColumnLayout {
          id: pendingStack
          anchors.left: parent.left
          anchors.right: parent.right
          spacing: Style.space(6)

          Rectangle {
            Layout.alignment: Qt.AlignRight
            Layout.maximumWidth: parent.width * 0.84
            implicitWidth: Math.max(Style.space(140), pendPromptLbl.implicitWidth + Style.space(28))
            implicitHeight: pendPromptLbl.implicitHeight + Style.space(14)
            radius: page.app.shape === "square" ? 0 : Style.space(16)
            color: page.app.shade(page.app.rawAccent, 0.22)
            border.color: page.app.shade(page.app.accentInk, 0.35)
            border.width: 1
            MareaKit.Label {
              id: pendPromptLbl
              app: page.app
              anchors.fill: parent
              anchors.margins: Style.space(7)
              anchors.leftMargin: Style.space(10)
              anchors.rightMargin: Style.space(10)
              text: page.app.pendingPromptText
              wrapMode: Text.Wrap
              font.pixelSize: Style.space(12)
            }
          }

          RowLayout {
            visible: page.app.aiRunning && page.app.streamingText === ""
            Layout.fillWidth: true
            spacing: Style.space(6)
            Row {
              spacing: Style.space(3)
              Repeater {
                model: [0, 1, 2]
                Rectangle {
                  required property int index
                  width: Style.space(6); height: Style.space(6); radius: width / 2
                  color: page.app.accentInk
                  SequentialAnimation on opacity {
                    running: page.app.aiRunning && page.app.streamingText === "" && !Style.reduceMotion
                    loops: Animation.Infinite
                    PauseAnimation { duration: Style.duration(index * 160) }
                    NumberAnimation { from: 0.25; to: 1.0; duration: Style.duration(420); easing.type: Easing.InOutSine }
                    NumberAnimation { from: 1.0; to: 0.25; duration: Style.duration(420); easing.type: Easing.InOutSine }
                  }
                }
              }
            }
            MareaKit.Label {
              app: page.app
              text: page.app.aiStreamStatus || "Pensando…"
              color: page.app.muted
              font.pixelSize: Style.space(11)
            }
          }

          Flow {
            visible: page.app.roomLiveSteps.length > 0
            Layout.fillWidth: true
            spacing: Style.space(4)
            Repeater {
              model: page.app.roomLiveSteps
              Rectangle {
                required property var modelData
                implicitWidth: stepLbl.implicitWidth + Style.space(10)
                implicitHeight: stepLbl.implicitHeight + Style.space(4)
                radius: page.app.shape === "square" ? 0 : Style.space(8)
                color: modelData.state === "done" ? page.app.buttonFill : modelData.state === "running" ? page.app.cardFill : "transparent"
                border.color: modelData.state === "running" ? page.app.accentInk : page.app.rim
                border.width: 1
                MareaKit.Label {
                  id: stepLbl
                  app: page.app
                  anchors.centerIn: parent
                  text: (modelData.state === "done" ? "✓ " : modelData.state === "running" ? "◌ " : "· ") +
                        modelData.glyph + " " + modelData.roleName
                  font.pixelSize: Style.space(10)
                  color: modelData.state === "pending" ? page.app.muted : page.app.ink
                }
              }
            }
          }
        }
      }

      // Live borderless streaming assistant turn with subtle accent bar.
      Item {
        id: streamingBubble
        objectName: "streamingBubble"
        visible: page.app.aiRunning && page.app.streamingText !== ""
        width: parent.width
        implicitHeight: streamCol.implicitHeight + Style.space(6)

        Rectangle {
          width: 2
          height: parent.height
          radius: 1
          color: page.app.accentInk
        }

        ColumnLayout {
          id: streamCol
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.leftMargin: Style.space(10)
          spacing: Style.space(4)

          RowLayout {
            Layout.fillWidth: true
            spacing: Style.space(5)
            MareaKit.Label {
              app: page.app
              text: page.app.streamingRoleName || page.app.activeRole?.name || "Kurove AI"
              font.weight: Font.DemiBold
              font.pixelSize: Style.space(11)
            }
            MareaKit.Label {
              app: page.app
              text: "· Escribiendo…"
              color: page.app.accentInk
              font.pixelSize: Style.space(10)
            }
            Item { Layout.fillWidth: true }
          }

          TextEdit {
            Layout.fillWidth: true
            readOnly: true
            selectByMouse: true
            activeFocusOnTab: false
            textFormat: TextEdit.RichText
            wrapMode: TextEdit.Wrap
            color: page.app.ink
            selectedTextColor: page.app.surface
            selectionColor: page.app.accentInk
            font.family: page.app.bar?.fontFamily ?? Style.font.family
            font.pixelSize: Style.space(12)
            text: MareaFormat.toSafeRichText(page.app.streamingText, page.app.accentInk.toString(), page.app.muted.toString(), page.app.buttonFill.toString())
          }
        }
      }
    }
  }

  // Status / error / cancel / storage warning banner.
  Rectangle {
    visible: page.app.aiFeedback !== "" || page.app.coreFeedback !== "" || page.app.storageWarning !== ""
    Layout.fillWidth: true
    implicitHeight: fbRow.implicitHeight + Style.space(10)
    radius: page.app.shape === "square" ? 0 : Style.space(10)
    color: page.app.aiFeedbackTone === "error" ? page.app.shade(page.app.errTint, 0.16) : page.app.cardFill
    border.color: page.app.aiFeedbackTone === "error" ? page.app.shade(page.app.errTint, 0.45) : page.app.rim
    border.width: 1

    RowLayout {
      id: fbRow
      anchors.fill: parent
      anchors.margins: Style.space(5)
      spacing: Style.space(6)
      MareaKit.Label {
        app: page.app
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        font.pixelSize: Style.space(11)
        color: page.app.aiFeedbackTone === "error" ? page.app.errTint : page.app.muted
        text: page.app.aiFeedback || page.app.coreFeedback || page.app.storageWarning
      }
      MareaKit.KitButton {
        app: page.app
        visible: !page.app.aiRunning && page.app.lastSubmittedDraft !== "" && (page.app.lastTurnOutcome === "error" || page.app.lastTurnOutcome === "timeout")
        text: "Reintentar"
        onClicked: page.app.askMarea(page.app.lastSubmittedDraft)
      }
      MareaKit.KitButton {
        app: page.app
        visible: !page.app.aiRunning && (page.app.aiFeedback !== "" || page.app.coreFeedback !== "")
        text: "Ocultar"
        quiet: true
        onClicked: {
          page.app.aiFeedback = ""
          page.app.coreFeedback = ""
          page.app.lastTurnOutcome = ""
        }
      }
    }
  }

  // Floating Glass-Dark Capsule Composer (Enter sends, Shift+Enter newline).
  Rectangle {
    Layout.fillWidth: true
    implicitHeight: composerRow.implicitHeight + Style.space(8)
    radius: page.app.shape === "square" ? 0 : Style.space(22)
    color: promptField.activeFocus ? page.app.buttonFill : page.app.cardFill
    border.color: promptField.activeFocus ? page.app.accentInk : page.app.rim
    border.width: promptField.activeFocus ? 1.5 : 1
    Behavior on color { ColorAnimation { duration: Style.duration(140) } }
    Behavior on border.color { ColorAnimation { duration: Style.duration(140) } }

    RowLayout {
      id: composerRow
      anchors.fill: parent
      anchors.margins: Style.space(4)
      anchors.leftMargin: Style.space(6)
      anchors.rightMargin: Style.space(6)
      spacing: Style.space(5)

      MareaKit.KitButton {
        app: page.app
        glyph: "󰐕"
        quiet: true
        horizontalPadding: Style.space(6)
        verticalPadding: Style.space(4)
        accessibleLabel: "Adjuntar fuente de contexto"
        onClicked: page.app.page = "context"
      }

      Flickable {
        Layout.fillWidth: true
        implicitHeight: Math.min(Style.space(86), Math.max(Style.space(30), promptField.implicitHeight + Style.space(2)))
        contentHeight: promptField.implicitHeight
        contentWidth: width
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Controls.TextArea {
          id: promptField
          objectName: "aiPromptField"
          activeFocusOnTab: true
          width: parent.width
          wrapMode: TextEdit.Wrap
          placeholderText: page.app.roomMode
            ? "Objetivo para la Sala (Enter envía)…"
            : "Escribe a " + (page.app.activeRole?.name ?? "Kurove AI") + "…"
          color: page.app.ink
          placeholderTextColor: page.app.muted
          padding: Style.space(5)
          onActiveFocusChanged: page.app.editingInput = activeFocus
          onTextChanged: {
            if (text.length > 4000) text = text.slice(0, 4000)
            if (!page.app.aiRunning) page.app.lastSubmittedDraft = text
          }
          Keys.onReturnPressed: event => {
            if (event.modifiers & Qt.ShiftModifier) {
              event.accepted = false
              return
            }
            event.accepted = true
            if (!page.app.aiRunning && promptField.text.trim() !== "") {
              const q = promptField.text
              promptField.text = ""
              page.app.askMarea(q)
            }
          }
          background: Item {}
          Connections {
            target: page.app
            function onRestoreDraft(draft) {
              if (promptField.text.trim() === "" && draft) promptField.text = draft
            }
            function onClearDraft() {
              promptField.text = ""
            }
          }
        }
      }

      MareaKit.KitButton {
        app: page.app
        visible: page.app.conversation.length > 0 && !page.app.aiRunning
        glyph: "󰃢"
        quiet: true
        horizontalPadding: Style.space(5)
        verticalPadding: Style.space(4)
        accessibleLabel: "Limpiar mensajes de esta sesión"
        onClicked: page.app.mutateStore({ op: "clear_session", sessionId: page.app.activeSessionId })
      }
      MareaKit.KitButton {
        objectName: "aiSendButton"
        app: page.app
        glyph: page.app.aiRunning ? "" : "󰁝"
        text: page.app.aiRunning ? "…" : (page.app.roomMode ? "Sala" : "")
        primary: !page.app.aiRunning && promptField.text.trim() !== ""
        enabled: !page.app.aiRunning && promptField.text.trim() !== ""
        horizontalPadding: page.app.roomMode ? Style.space(10) : Style.space(8)
        verticalPadding: Style.space(5)
        accessibleLabel: page.app.roomMode ? "Enviar a Sala" : "Enviar mensaje"
        onClicked: {
          const q = promptField.text
          promptField.text = ""
          page.app.askMarea(q)
        }
      }
      MareaKit.KitButton {
        objectName: "aiCancelButton"
        app: page.app
        visible: page.app.aiRunning
        glyph: "󰓛"
        text: "Parar"
        onClicked: page.app.cancelAiRequest()
      }
    }
  }
}
