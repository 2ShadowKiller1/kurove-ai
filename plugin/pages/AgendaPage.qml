import QtQuick
import QtQuick.Layouts
import qs.Commons

Flickable {
  id: page
  required property var app

  property var expandedHistoryIds: ({})

  function toggleHistory(routineId) {
    const next = Object.assign({}, expandedHistoryIds)
    next[routineId] = !next[routineId]
    expandedHistoryIds = next
  }

  function startNewRoutine() {
    app.editingRoutineId = ""
    rtnNameField.text = ""
    rtnPromptField.text = ""
    editorBox.pickedRoleId = app.activeRole?.id ?? "marea-lead"
    editorBox.pickedModel = ""
    editorBox.pickedSourceIds = (app.activeSession?.attachedSourceIds ?? []).slice()
    editorBox.pickedKind = "manual"
    rtnSchedValField.text = "09:00"
    app.routineEditorOpen = true
  }

  function startEditRoutine(rtn) {
    if (!rtn) return
    app.editingRoutineId = String(rtn.id || "")
    rtnNameField.text = String(rtn.name || "")
    rtnPromptField.text = String(rtn.prompt || "")
    editorBox.pickedRoleId = String(rtn.roleId || "marea-lead")
    editorBox.pickedModel = String(rtn.model || "")
    editorBox.pickedSourceIds = app.asList(rtn.sourceIds).slice()
    const sk = String(rtn.scheduleKind || "manual")
    editorBox.pickedKind = sk
    rtnSchedValField.text = String(rtn.scheduleValue || (sk === "interval_hours" ? "6" : "09:00"))
    app.routineEditorOpen = true
  }

  implicitHeight: Math.min(agendaCol.implicitHeight, app.pageMaxHeight)
  contentHeight: agendaCol.implicitHeight
  contentWidth: width
  clip: true
  boundsBehavior: Flickable.StopAtBounds

  ColumnLayout {
    id: agendaCol
    width: parent.width
    spacing: Style.space(9)

    Column {
      id: calendar
      Layout.fillWidth: true
      property date month: new Date(page.app.clockDate.getFullYear(), page.app.clockDate.getMonth(), 1)
      readonly property int first: (month.getDay() + 6) % 7
      readonly property int days: new Date(month.getFullYear(), month.getMonth() + 1, 0).getDate()
      spacing: Style.space(6)
      function shift(offset) { month = new Date(month.getFullYear(), month.getMonth() + offset, 1) }

      RowLayout {
        width: parent.width
        MareaKit.SectionTitle {
          app: page.app
          Layout.fillWidth: true
          text: calendar.month.toLocaleDateString(page.app.locale, "MMMM yyyy")
          font.capitalization: Font.Capitalize
        }
        MareaKit.KitButton { app: page.app; text: "‹"; accessibleLabel: "Mes anterior"; onClicked: calendar.shift(-1) }
        MareaKit.KitButton { app: page.app; text: "Hoy"; onClicked: calendar.month = new Date(page.app.clockDate.getFullYear(), page.app.clockDate.getMonth(), 1) }
        MareaKit.KitButton { app: page.app; text: "›"; accessibleLabel: "Mes siguiente"; onClicked: calendar.shift(1) }
      }
      Grid {
        width: parent.width
        columns: 7
        spacing: 2
        Repeater {
          model: ["Lun", "Mar", "Mié", "Jue", "Vie", "Sáb", "Dom"]
          MareaKit.Label {
            required property string modelData
            app: page.app
            width: Math.floor((parent.width - 12) / 7)
            text: modelData
            color: page.app.muted
            font.pixelSize: Style.space(11)
            horizontalAlignment: Text.AlignHCenter
          }
        }
        Repeater {
          model: 7 * Math.ceil((calendar.first + calendar.days) / 7)
          Rectangle {
            required property int index
            readonly property int day: index - calendar.first + 1
            readonly property bool today: page.app.clockDate.getDate() === day &&
              page.app.clockDate.getMonth() === calendar.month.getMonth() &&
              page.app.clockDate.getFullYear() === calendar.month.getFullYear()
            width: Math.floor((parent.width - 12) / 7)
            height: Style.space(23)
            radius: page.app.shape === "square" ? 0 : Style.space(6)
            color: today ? page.app.selectedFill : "transparent"
            MareaKit.Label {
              app: page.app
              anchors.centerIn: parent
              text: day >= 1 && day <= calendar.days ? String(day) : ""
              color: today ? page.app.selectedInk : page.app.ink
              font.pixelSize: Style.space(11)
              font.bold: today
            }
          }
        }
      }
    }

    MareaKit.SectionTitle { app: page.app; text: "Recordatorios (omarchy-reminder)"; font.pixelSize: Style.space(15) }
    GridLayout {
      Layout.fillWidth: true
      columns: page.app.compactHeader ? 1 : 2
      columnSpacing: Style.space(6)
      rowSpacing: Style.space(5)
      MareaKit.KitTextField {
        id: remMsg
        app: page.app
        Layout.fillWidth: true
        placeholderText: "¿Qué quieres recordar?"
        maximumLength: 180
        padding: Style.space(7)
      }
      RowLayout {
        Layout.fillWidth: page.app.compactHeader
        spacing: Style.space(6)
        MareaKit.KitTextField {
          id: remMin
          app: page.app
          Layout.preferredWidth: Style.space(48)
          text: "15"
          Accessible.name: "Minutos"
          padding: Style.space(7)
          inputMethodHints: Qt.ImhDigitsOnly
          validator: IntValidator { bottom: 1; top: 10080 }
        }
        MareaKit.Label { app: page.app; text: "min"; color: page.app.muted; font.pixelSize: Style.space(11) }
        Item { Layout.fillWidth: true; visible: page.app.compactHeader }
        MareaKit.KitButton {
          app: page.app
          text: "Programar"
          enabled: !page.app.reminderCreateRunning && remMin.acceptableInput && remMsg.text.trim() !== ""
          onClicked: {
            page.app.scheduleReminder(String(Number(remMin.text)), remMsg.text.trim())
            remMsg.text = ""
          }
        }
      }
    }

    MareaKit.Label {
      app: page.app
      visible: page.app.reminderFeedback !== "" || page.app.reminderCreateRunning
      Layout.fillWidth: true
      wrapMode: Text.Wrap
      text: page.app.reminderCreateRunning ? "Programando…" : page.app.reminderFeedback
      color: page.app.muted
      font.pixelSize: Style.space(11)
    }
    MareaKit.Label {
      app: page.app
      visible: page.app.reminderListRunning || page.app.reminders.length === 0
      Layout.fillWidth: true
      wrapMode: Text.Wrap
      text: page.app.reminderListRunning ? "Cargando recordatorios…" : "Sin recordatorios pendientes."
      color: page.app.muted
      font.pixelSize: Style.space(11)
    }
    Repeater {
      model: page.app.reminders
      RowLayout {
        required property var modelData
        Layout.fillWidth: true
        MareaKit.Label { app: page.app; Layout.fillWidth: true; text: String(modelData.label ?? "").slice(0, 180); elide: Text.ElideRight; font.pixelSize: Style.space(12) }
        MareaKit.Label { app: page.app; text: String(modelData.atTime ?? "").slice(0, 8); color: page.app.muted; font.pixelSize: Style.space(11) }
      }
    }

    RowLayout {
      Layout.fillWidth: true
      MareaKit.SectionTitle { app: page.app; Layout.fillWidth: true; text: "Rutinas visibles (opt-in)"; font.pixelSize: Style.space(15) }
      MareaKit.KitButton {
        objectName: "routineNewBtn"
        app: page.app
        text: page.app.routineEditorOpen ? "Cerrar" : "+ Nueva rutina"
        onClicked: {
          if (page.app.routineEditorOpen) {
            page.app.editingRoutineId = ""
            page.app.routineEditorOpen = false
          } else {
            page.startNewRoutine()
          }
        }
      }
    }
    MareaKit.Label {
      app: page.app
      Layout.fillWidth: true
      wrapMode: Text.Wrap
      color: page.app.muted
      font.pixelSize: Style.space(10)
      text: "Las rutinas están en pausa por defecto y solo usan temporizadores de systemd --user visibles si tú los activas."
    }

    // Routine Create / Edit Drawer.
    Rectangle {
      id: editorBox
      visible: page.app.routineEditorOpen
      Layout.fillWidth: true
      implicitHeight: rtnEditCol.implicitHeight + Style.space(14)
      radius: page.app.shape === "square" ? 0 : Style.space(10)
      color: page.app.cardFill
      border.color: page.app.accentInk
      border.width: 1

      property string pickedKind: "manual"
      property string pickedRoleId: page.app.activeRole?.id ?? "marea-lead"
      property string pickedModel: ""
      property var pickedSourceIds: []

      function togglePickedSource(srcId) {
        const next = (pickedSourceIds || []).slice()
        const idx = next.indexOf(srcId)
        if (idx !== -1) next.splice(idx, 1)
        else next.push(srcId)
        pickedSourceIds = next
      }

      ColumnLayout {
        id: rtnEditCol
        anchors.fill: parent
        anchors.margins: Style.space(7)
        spacing: Style.space(6)

        MareaKit.Label {
          app: page.app
          Layout.fillWidth: true
          text: page.app.editingRoutineId !== "" ? "Editar rutina" : "Nueva rutina"
          font.bold: true
          font.pixelSize: Style.space(12)
        }

        GridLayout {
          Layout.fillWidth: true
          columns: page.app.compactHeader ? 1 : 2
          columnSpacing: Style.space(5)
          rowSpacing: Style.space(5)
          MareaKit.KitTextField {
            id: rtnNameField
            objectName: "routineNameField"
            app: page.app
            Layout.fillWidth: page.app.compactHeader
            Layout.preferredWidth: page.app.compactHeader ? -1 : Style.space(170)
            placeholderText: "Nombre (ej. Revisión)"
          }
          Flow {
            Layout.fillWidth: true
            spacing: Style.space(5)
            MareaKit.KitButton {
              objectName: "routineSchedManualBtn"
              app: page.app
              text: "Manual"
              selected: editorBox.pickedKind === "manual"
              quiet: editorBox.pickedKind !== "manual"
              onClicked: editorBox.pickedKind = "manual"
            }
            MareaKit.KitButton {
              objectName: "routineSchedDailyBtn"
              app: page.app
              text: "Diaria"
              selected: editorBox.pickedKind === "daily_hhmm"
              quiet: editorBox.pickedKind !== "daily_hhmm"
              onClicked: editorBox.pickedKind = "daily_hhmm"
            }
            MareaKit.KitButton {
              objectName: "routineSchedIntervalBtn"
              app: page.app
              text: "Cada N h"
              selected: editorBox.pickedKind === "interval_hours"
              quiet: editorBox.pickedKind !== "interval_hours"
              onClicked: {
                editorBox.pickedKind = "interval_hours"
                if (rtnSchedValField.text.indexOf(":") !== -1) rtnSchedValField.text = "6"
              }
            }
            MareaKit.KitTextField {
              id: rtnSchedValField
              objectName: "routineSchedValField"
              app: page.app
              visible: editorBox.pickedKind !== "manual"
              width: Style.space(68)
              text: "09:00"
              Accessible.name: "Valor de programación"
            }
          }
        }

        MareaKit.KitTextField {
          id: rtnPromptField
          objectName: "routinePromptField"
          app: page.app
          Layout.fillWidth: true
          placeholderText: "Instrucción para la rutina…"
        }

        // Role selector for routine.
        ColumnLayout {
          Layout.fillWidth: true
          spacing: Style.space(3)
          MareaKit.Label { app: page.app; text: "Rol asignado"; color: page.app.muted; font.pixelSize: Style.space(10) }
          Flow {
            Layout.fillWidth: true
            spacing: Style.space(4)
            Repeater {
              model: page.app.roles
              MareaKit.KitButton {
                required property var modelData
                objectName: "routineRoleChip_" + modelData.id
                app: page.app
                text: String(modelData.glyph || "") + " " + String(modelData.name || "")
                selected: editorBox.pickedRoleId === modelData.id
                quiet: editorBox.pickedRoleId !== modelData.id
                onClicked: editorBox.pickedRoleId = modelData.id
              }
            }
          }
        }

        // Configured model picker strictly from runtimesInfo.models.
        ColumnLayout {
          Layout.fillWidth: true
          spacing: Style.space(3)
          MareaKit.Label { app: page.app; text: "Modelo configurado"; color: page.app.muted; font.pixelSize: Style.space(10) }
          Flow {
            Layout.fillWidth: true
            spacing: Style.space(4)
            MareaKit.KitButton {
              objectName: "routineModelDefaultChip"
              app: page.app
              text: "Según rol / predeterminado"
              selected: editorBox.pickedModel === ""
              quiet: editorBox.pickedModel !== ""
              onClicked: editorBox.pickedModel = ""
            }
            Repeater {
              model: page.app.runtimesInfo?.models ?? []
              MareaKit.KitButton {
                required property var modelData
                readonly property string mid: String(modelData.id || "")
                objectName: "routineModelChip_" + mid
                app: page.app
                text: mid
                selected: editorBox.pickedModel === mid
                quiet: editorBox.pickedModel !== mid
                onClicked: editorBox.pickedModel = mid
              }
            }
          }
        }

        // Attachable sourceIds chips from root.sources.
        ColumnLayout {
          visible: page.app.sources.length > 0
          Layout.fillWidth: true
          spacing: Style.space(3)
          MareaKit.Label { app: page.app; text: "Fuentes locales adjuntas"; color: page.app.muted; font.pixelSize: Style.space(10) }
          Flow {
            Layout.fillWidth: true
            spacing: Style.space(4)
            Repeater {
              model: page.app.sources
              MareaKit.KitButton {
                required property var modelData
                readonly property bool isPicked: (editorBox.pickedSourceIds || []).indexOf(modelData.id) !== -1
                objectName: "routineSourceChip_" + modelData.id
                app: page.app
                text: (isPicked ? "✓ " : "") + String(modelData.name || "")
                selected: isPicked
                quiet: !isPicked
                onClicked: editorBox.togglePickedSource(modelData.id)
              }
            }
          }
        }

        Flow {
          Layout.fillWidth: true
          spacing: Style.space(5)
          MareaKit.KitButton {
            objectName: "routineSaveBtn"
            app: page.app
            text: page.app.editingRoutineId !== "" ? "Guardar cambios" : "Crear rutina"
            enabled: rtnNameField.text.trim() !== "" && rtnPromptField.text.trim() !== ""
            onClicked: {
              page.app.mutateStore({
                op: "save_routine",
                id: page.app.editingRoutineId,
                name: rtnNameField.text.trim(),
                prompt: rtnPromptField.text.trim(),
                roleId: editorBox.pickedRoleId,
                model: editorBox.pickedModel,
                sourceIds: (editorBox.pickedSourceIds || []).slice(),
                scheduleKind: editorBox.pickedKind,
                scheduleValue: rtnSchedValField.text.trim()
              })
              page.app.editingRoutineId = ""
              page.app.routineEditorOpen = false
            }
          }
          MareaKit.KitButton {
            objectName: "routineCancelEditBtn"
            app: page.app
            visible: page.app.routineEditorOpen
            text: "Cancelar edición"
            quiet: true
            onClicked: {
              page.app.editingRoutineId = ""
              page.app.routineEditorOpen = false
            }
          }
        }
      }
    }

    MareaKit.Label {
      app: page.app
      visible: page.app.routines.length === 0
      Layout.fillWidth: true
      wrapMode: Text.Wrap
      color: page.app.muted
      font.pixelSize: Style.space(11)
      text: "No has creado rutinas todavía."
    }

    Repeater {
      model: page.app.routines
      Rectangle {
        id: rtnCard
        required property var modelData
        required property int index
        readonly property var historyList: page.app.asList(modelData.history)
        readonly property bool showHistory: Boolean(page.expandedHistoryIds[modelData.id])
        readonly property string schedSummary: modelData.scheduleKind === "manual"
          ? "Manual"
          : (modelData.scheduleKind === "daily_hhmm" ? ("Diaria " + modelData.scheduleValue) : ("Cada " + modelData.scheduleValue + " h"))

        Layout.fillWidth: true
        implicitHeight: rtnCol.implicitHeight + Style.space(12)
        radius: page.app.shape === "square" ? 0 : Style.space(10)
        color: page.app.cardFill
        border.color: modelData.enabled ? page.app.accentInk : page.app.rim
        border.width: 1

        ColumnLayout {
          id: rtnCol
          anchors.fill: parent
          anchors.margins: Style.space(6)
          spacing: Style.space(5)

          ColumnLayout {
            Layout.fillWidth: true
            spacing: Style.space(4)

            RowLayout {
              Layout.fillWidth: true
              spacing: Style.space(5)
              ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 1
                MareaKit.Label {
                  app: page.app
                  Layout.fillWidth: true
                  text: String(rtnCard.modelData.name || "") + " · " + rtnCard.schedSummary + (rtnCard.modelData.model ? (" · " + String(rtnCard.modelData.model)) : "")
                  font.bold: true
                  font.pixelSize: Style.space(12)
                  elide: Text.ElideRight
                }
                MareaKit.Label {
                  app: page.app
                  Layout.fillWidth: true
                  text: rtnCard.modelData.lastRunAt
                    ? ("Última: " + rtnCard.modelData.lastStatus + " · " + rtnCard.modelData.lastSummary)
                    : String(rtnCard.modelData.prompt || "")
                  color: page.app.muted
                  font.pixelSize: Style.space(10)
                  elide: Text.ElideRight
                }
              }
              MareaKit.KitButton {
                app: page.app
                glyph: "󰆴"
                quiet: true
                accessibleLabel: "Eliminar rutina " + String(rtnCard.modelData.name || "")
                onClicked: page.app.mutateStore({ op: "delete_routine", routineId: rtnCard.modelData.id })
              }
            }

            Flow {
              Layout.fillWidth: true
              spacing: Style.space(4)
              MareaKit.KitButton {
                objectName: "routineRunBtn_" + rtnCard.index
                app: page.app
                text: page.app.aiRunning ? "…" : "Ejecutar"
                enabled: !page.app.aiRunning
                onClicked: {
                  page.app.runRoutineNow(rtnCard.modelData.id)
                  page.app.page = "assistant"
                }
              }
              MareaKit.KitButton {
                objectName: "routineEditBtn_" + rtnCard.index
                app: page.app
                text: "Editar"
                subtle: true
                onClicked: page.startEditRoutine(rtnCard.modelData)
              }
              MareaKit.KitButton {
                app: page.app
                visible: rtnCard.modelData.scheduleKind !== "manual"
                text: rtnCard.modelData.enabled ? "Pausar" : "Programar"
                selected: Boolean(rtnCard.modelData.enabled)
                onClicked: page.app.mutateStore({ op: "toggle_routine_schedule", routineId: rtnCard.modelData.id, enabled: !rtnCard.modelData.enabled })
              }
              MareaKit.KitButton {
                objectName: "routineHistoryBtn_" + rtnCard.index
                app: page.app
                visible: rtnCard.historyList.length > 0
                text: (rtnCard.showHistory ? "Ocultar historial (" : "Historial (") + rtnCard.historyList.length + ")"
                quiet: true
                selected: rtnCard.showHistory
                onClicked: page.toggleHistory(rtnCard.modelData.id)
              }
            }
          }

          // Expandable Run History (rtn.history).
          ColumnLayout {
            objectName: "routineHistoryList_" + rtnCard.index
            visible: rtnCard.showHistory && rtnCard.historyList.length > 0
            Layout.fillWidth: true
            spacing: Style.space(4)

            Repeater {
              model: rtnCard.historyList
              Rectangle {
                id: histRow
                required property var modelData
                required property int index
                Layout.fillWidth: true
                implicitHeight: histCol.implicitHeight + Style.space(8)
                radius: page.app.shape === "square" ? 0 : Style.space(7)
                color: page.app.buttonFill
                border.color: page.app.rim
                border.width: 1
                ColumnLayout {
                  id: histCol
                  anchors.fill: parent
                  anchors.margins: Style.space(4)
                  spacing: 2
                  RowLayout {
                    Layout.fillWidth: true
                    spacing: Style.space(5)
                    MareaKit.Label {
                      app: page.app
                      text: String(histRow.modelData.status || "")
                      font.bold: true
                      font.pixelSize: Style.space(10)
                      color: histRow.modelData.status === "ok" ? page.app.accentInk : (histRow.modelData.status === "error" ? page.app.errTint : page.app.warnTint)
                    }
                    MareaKit.Label {
                      app: page.app
                      visible: Boolean(histRow.modelData.model)
                      text: String(histRow.modelData.model || "")
                      color: page.app.muted
                      font.pixelSize: Style.space(10)
                    }
                    MareaKit.Label {
                      app: page.app
                      Layout.fillWidth: true
                      text: String(histRow.modelData.ranAt || "")
                      color: page.app.muted
                      font.pixelSize: Style.space(9)
                      elide: Text.ElideRight
                    }
                    MareaKit.KitButton {
                      objectName: "routineHistoryOpenSessionBtn_" + rtnCard.index + "_" + histRow.index
                      app: page.app
                      visible: Boolean(histRow.modelData.sessionId)
                      text: "Abrir sesión"
                      quiet: true
                      onClicked: page.app.openSessionById(String(histRow.modelData.sessionId))
                    }
                  }
                  MareaKit.Label {
                    app: page.app
                    visible: Boolean(histRow.modelData.summary)
                    Layout.fillWidth: true
                    text: String(histRow.modelData.summary || "")
                    color: page.app.ink
                    font.pixelSize: Style.space(10)
                    wrapMode: Text.Wrap
                  }
                }
              }
            }
          }
        }
      }
    }
  }
}
