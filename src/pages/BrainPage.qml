import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Flickable {
    id: page
    required property var win
    property string brainTab: backend.initialBrainTab || "files" // "files" | "conversations" | "graph"
    readonly property bool inputFocused: sourcePathInput.activeFocus || noteTitleInput.activeFocus || noteEditorArea.activeFocus
    property bool sketchMode: false
    property var sketchStrokes: []
    property var activeStroke: []

    contentHeight: brainCol.implicitHeight
    contentWidth: width
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    ColumnLayout {
        id: brainCol
        width: parent.width
        spacing: 10

        // Segmented header bar inside Contexto: Fuentes y notas | Conversaciones AI | Red neuronal
        Flow {
            Layout.fillWidth: true
            spacing: 6
            MareaButton {
                objectName: "brainTabFiles"
                text: qsTr("Fuentes y notas")
                highlighted: page.brainTab === "files"
                onClicked: page.brainTab = "files"
            }
            MareaButton {
                objectName: "brainTabConversations"
                text: qsTr("Conversaciones (%1)").arg(backend.agentConversations.length)
                highlighted: page.brainTab === "conversations"
                onClicked: page.brainTab = "conversations"
            }
            MareaButton {
                objectName: "brainTabGraph"
                primary: page.brainTab === "graph"
                text: qsTr("Red neuronal")
                highlighted: page.brainTab === "graph"
                onClicked: page.brainTab = "graph"
            }
            MareaButton {
                objectName: "openConversationsDirBtn"
                visible: Boolean(backend.conversationsDir)
                text: qsTr("Abrir carpeta")
                onClicked: backend.openLocalPath(backend.conversationsDir)
            }
        }

        ColumnLayout {
            visible: page.brainTab === "files"
            Layout.fillWidth: true
            spacing: 10

        GridLayout {
            Layout.fillWidth: true
            columns: page.win.narrowLayout ? 1 : 2
            columnSpacing: 8
            rowSpacing: 8
            MareaField {
                id: sourcePathInput
                Layout.fillWidth: true
                placeholderText: qsTr("Ruta del archivo local para adjuntar…")
                onAccepted: {
                    if (text.trim()) {
                        backend.addSource(text.trim())
                        text = ""
                    }
                }
            }
            Flow {
                Layout.fillWidth: page.win.narrowLayout
                spacing: 6
                MareaButton {
                    text: qsTr("Adjuntar archivo")
                    enabled: sourcePathInput.text.trim().length > 0
                    onClicked: {
                        backend.addSource(sourcePathInput.text.trim())
                        sourcePathInput.text = ""
                    }
                }
                MareaButton {
                    text: qsTr("Explorar")
                    onClicked: backend.listDir("")
                }
            }
        }

        Rectangle {
            visible: (backend.dirListing.entries || []).length > 0
            Layout.fillWidth: true
            implicitHeight: 205
            radius: 12
            color: page.win.surface
            border.color: page.win.line
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 10
                spacing: 6
                Flow {
                    Layout.fillWidth: true
                    spacing: 6
                    MareaButton { text: qsTr("Subir"); onClicked: backend.listDir(String(backend.dirListing.parent || "")) }
                    MareaButton { text: qsTr("Inicio"); onClicked: backend.listDir(String(backend.dirListing.home || "")) }
                    MareaButton { text: qsTr("Notas"); onClicked: backend.listDir(String(backend.dirListing.notesDir || "")) }
                }
                Label {
                    textFormat: Text.PlainText
                    Layout.fillWidth: true
                    text: String(backend.dirListing.path || "")
                    color: page.win.softText
                    font.pixelSize: 10
                    elide: Text.ElideMiddle
                }
                ListView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    model: backend.dirListing.entries || []
                    delegate: ItemDelegate {
                        required property var modelData
                        width: ListView.view.width
                        implicitHeight: 30
                        activeFocusOnTab: true
                        Accessible.role: Accessible.ListItem
                        Accessible.name: String(modelData.name || "")
                        Keys.onReturnPressed: event => {
                            if (modelData.isDir) backend.listDir(String(modelData.path || ""))
                            else backend.addSource(String(modelData.path || ""))
                            event.accepted = true
                        }
                        Keys.onSpacePressed: event => {
                            if (modelData.isDir) backend.listDir(String(modelData.path || ""))
                            else backend.addSource(String(modelData.path || ""))
                            event.accepted = true
                        }
                        contentItem: Text {
                            textFormat: Text.PlainText
                            text: (modelData.isDir ? "▸ " : "· ") + String(modelData.name || "")
                            color: theme.foreground
                            font.pixelSize: 11
                            elide: Text.ElideRight
                            verticalAlignment: Text.AlignVCenter
                        }
                        background: Rectangle {
                            radius: 7
                            color: parent.hovered ? page.win.hoverFill : "transparent"
                            border.color: (parent.activeFocus || parent.visualFocus) ? theme.accent : "transparent"
                            border.width: (parent.activeFocus || parent.visualFocus) ? 2 : 0
                        }
                        onClicked: {
                            if (modelData.isDir) backend.listDir(String(modelData.path || ""))
                            else backend.addSource(String(modelData.path || ""))
                        }
                    }
                }
            }
        }

        Label {
            textFormat: Text.PlainText
            visible: backend.sources.length === 0
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: qsTr("No hay fuentes locales adjuntadas todavía.")
            color: page.win.softText
        }

        Repeater {
            model: backend.sources
            delegate: Rectangle {
                required property var modelData
                readonly property bool attached: backend.hasSourceAttached(modelData.id)
                Layout.fillWidth: true
                implicitHeight: srcCardRow.implicitHeight + 20
                radius: 12
                color: page.win.surface
                border.color: attached ? theme.accent : page.win.line
                GridLayout {
                    id: srcCardRow
                    anchors.fill: parent
                    anchors.margins: 10
                    columns: page.win.narrowLayout ? 1 : 2
                    columnSpacing: 10
                    rowSpacing: 8
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 2
                        Label {
                            textFormat: Text.PlainText
                            Layout.fillWidth: true
                            text: String(modelData.name || "")
                            color: theme.foreground
                            font.bold: true
                            elide: Text.ElideRight
                        }
                        Label {
                            textFormat: Text.PlainText
                            Layout.fillWidth: true
                            wrapMode: page.win.narrowLayout ? Text.WordWrap : Text.NoWrap
                            elide: page.win.narrowLayout ? Text.ElideNone : Text.ElideMiddle
                            text: String(modelData.path || "") + " · " + (attached ? qsTr("Solo lectura · Incluida en sesión") : qsTr("Solo local · No se envía"))
                            color: page.win.softText
                            font.pixelSize: 10
                        }
                    }
                    Flow {
                        Layout.fillWidth: page.win.narrowLayout
                        spacing: 6
                        MareaButton {
                            text: attached ? qsTr("Activa") : qsTr("Incluir")
                            highlighted: attached
                            onClicked: backend.toggleSource(modelData.id)
                        }
                        MareaButton {
                            text: qsTr("Quitar")
                            onClicked: backend.removeSource(modelData.id)
                        }
                    }
                }
            }
        }

        // Notas Pro Editor (Markdown formatting toolbar + Freehand Canvas Sketch + Save direct)
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: noteProCol.implicitHeight + 22
            radius: 16
            color: page.win.surface
            border.color: page.win.line
            ColumnLayout {
                id: noteProCol
                anchors.fill: parent
                anchors.margins: 12
                spacing: 8

                GridLayout {
                    Layout.fillWidth: true
                    columns: page.win.wideLayout ? 2 : 1
                    columnSpacing: 8
                    rowSpacing: 8
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Label { textFormat: Text.PlainText; text: qsTr("Notas Pro"); color: theme.foreground; font.bold: true; font.pixelSize: 13 }
                        MareaField { id: noteTitleInput; objectName: "noteProTitle"; Layout.fillWidth: true; placeholderText: qsTr("apunte-rapido.md") }
                    }
                    Flow {
                        spacing: 6
                        MareaButton { text: qsTr("Texto"); highlighted: !page.sketchMode; onClicked: page.sketchMode = false }
                        MareaButton { text: qsTr("Trazo libre"); highlighted: page.sketchMode; onClicked: page.sketchMode = true }
                        MareaButton {
                            objectName: "saveNoteProBtn"
                            primary: true
                            text: qsTr("Guardar nota")
                            onClicked: {
                                const fname = (noteTitleInput.text.trim() || "nota-pro.md")
                                const body = page.sketchMode
                                    ? ("# " + fname + "\n\n_Apunte gráfico (" + page.sketchStrokes.length + " trazos guardados localmente)_\n\n" + noteEditorArea.text)
                                    : noteEditorArea.text
                                if (body.trim()) backend.saveNoteDirect(fname, body)
                            }
                        }
                    }
                }

                Flow {
                    visible: !page.sketchMode
                    Layout.fillWidth: true
                    spacing: 5
                    MareaButton { text: "# H1"; onClicked: noteEditorArea.insert(noteEditorArea.cursorPosition, "# ") }
                    MareaButton { text: "- [ ] Check"; onClicked: noteEditorArea.insert(noteEditorArea.cursorPosition, "- [ ] ") }
                    MareaButton { text: "**B**"; onClicked: noteEditorArea.insert(noteEditorArea.cursorPosition, "**texto**") }
                    MareaButton { text: "</>"; onClicked: noteEditorArea.insert(noteEditorArea.cursorPosition, "\n```\n\n```\n") }
                }

                Rectangle {
                    visible: !page.sketchMode
                    Layout.fillWidth: true
                    implicitHeight: 112
                    radius: 10
                    color: theme.background
                    border.color: page.win.line
                    ScrollView {
                        anchors.fill: parent
                        anchors.margins: 6
                        TextArea {
                            id: noteEditorArea
                            objectName: "noteProBody"
                            wrapMode: TextArea.Wrap
                            color: theme.foreground
                            placeholderText: qsTr("Escribe en Markdown, usa la barra rápida o cambia a Trazo libre…")
                            placeholderTextColor: page.win.softText
                            font.pixelSize: 12
                            background: Item {}
                        }
                    }
                }

                Rectangle {
                    visible: page.sketchMode
                    Layout.fillWidth: true
                    implicitHeight: 130
                    radius: 10
                    color: theme.light ? "#fafaf9" : "#0b0c0f"
                    border.color: page.win.line
                    clip: true
                    Canvas {
                        id: sketchCanvas
                        anchors.fill: parent
                        onPaint: {
                            const ctx = getContext("2d")
                            ctx.clearRect(0, 0, width, height)
                            ctx.strokeStyle = theme.foreground
                            ctx.lineWidth = 2.2
                            ctx.lineCap = "round"
                            ctx.lineJoin = "round"
                            const all = page.sketchStrokes.concat(page.activeStroke.length > 0 ? [page.activeStroke] : [])
                            for (let s = 0; s < all.length; s++) {
                                const pts = all[s]
                                if (!pts || pts.length < 2) continue
                                ctx.beginPath()
                                ctx.moveTo(pts[0].x, pts[0].y)
                                for (let p = 1; p < pts.length; p++) ctx.lineTo(pts[p].x, pts[p].y)
                                ctx.stroke()
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            onPressed: mouse => {
                                page.activeStroke = [{ x: mouse.x, y: mouse.y }]
                                sketchCanvas.requestPaint()
                            }
                            onPositionChanged: mouse => {
                                page.activeStroke = page.activeStroke.concat([{ x: mouse.x, y: mouse.y }])
                                sketchCanvas.requestPaint()
                            }
                            onReleased: {
                                if (page.activeStroke.length > 1)
                                    page.sketchStrokes = page.sketchStrokes.concat([page.activeStroke])
                                page.activeStroke = []
                                sketchCanvas.requestPaint()
                            }
                        }
                    }
                    MareaButton {
                        anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 8
                        text: qsTr("Limpiar trazo")
                        onClicked: { page.sketchStrokes = []; page.activeStroke = []; sketchCanvas.requestPaint() }
                    }
                }
            }
        }

        Label {
            textFormat: Text.PlainText
            Layout.topMargin: 4
            text: qsTr("Notas guardadas")
            color: theme.foreground
            font.bold: true
            font.pixelSize: 14
        }
        Label {
            textFormat: Text.PlainText
            visible: backend.notes.length === 0
            text: qsTr("Sin notas guardadas todavía.")
            color: page.win.softText
            font.pixelSize: 11
        }
        Repeater {
            model: backend.notes
            delegate: Rectangle {
                required property var modelData
                readonly property bool viewing: page.win.viewingNoteName === modelData.name
                Layout.fillWidth: true
                implicitHeight: nCardCol.implicitHeight + 20
                radius: 12
                color: page.win.surface
                border.color: viewing ? theme.accent : page.win.line
                ColumnLayout {
                    id: nCardCol
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 6
                    GridLayout {
                        Layout.fillWidth: true
                        columns: page.win.wideLayout ? 2 : 1
                        columnSpacing: 8
                        rowSpacing: 6
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            Label {
                                textFormat: Text.PlainText
                                Layout.fillWidth: true
                                text: String(modelData.name || "")
                                color: theme.foreground
                                font.bold: true
                                elide: Text.ElideRight
                            }
                            Label {
                                textFormat: Text.PlainText
                                Layout.fillWidth: true
                                wrapMode: page.win.narrowLayout ? Text.WordWrap : Text.NoWrap
                                elide: page.win.narrowLayout ? Text.ElideNone : Text.ElideRight
                                text: String(modelData.updatedAt || "") + " · " + String(modelData.preview || "")
                                color: page.win.softText
                                font.pixelSize: 10
                            }
                        }
                        Flow {
                            Layout.fillWidth: !page.win.wideLayout
                            spacing: 6
                            MareaButton {
                                text: viewing ? qsTr("Ocultar") : qsTr("Ver")
                                onClicked: page.win.viewingNoteName = (viewing ? "" : modelData.name)
                            }
                            MareaButton {
                                text: qsTr("Usa este archivo en AI")
                                onClicked: {
                                    backend.addSource(modelData.path)
                                    page.win.navigate("overview")
                                }
                            }
                            MareaButton {
                                text: qsTr("Eliminar")
                                onClicked: backend.deleteNote(modelData.name)
                            }
                        }
                    }
                    Label {
                        textFormat: Text.PlainText
                        visible: viewing
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        text: String(modelData.excerpt || "")
                        color: theme.foreground
                        font.pixelSize: 11
                    }
                }
            }
        }

        Label {
            textFormat: Text.PlainText
            visible: backend.tray.length > 0
            Layout.topMargin: 8
            text: qsTr("Bandeja local")
            color: theme.foreground
            font.bold: true
            font.pixelSize: 14
        }
        Repeater {
            model: backend.tray
            delegate: Rectangle {
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: trRow.implicitHeight + 24
                radius: 12
                color: page.win.surface
                border.color: page.win.line
                GridLayout {
                    id: trRow
                    anchors.fill: parent
                    anchors.margins: 12
                    columns: page.win.narrowLayout ? 1 : 2
                    columnSpacing: 8
                    rowSpacing: 8
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 3
                        Label {
                            textFormat: Text.PlainText
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            text: String(modelData.name || "")
                            color: theme.foreground
                            font.bold: true
                        }
                        Label {
                            textFormat: Text.PlainText
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            text: String(modelData.preview || "")
                            color: page.win.softText
                            font.pixelSize: 10
                        }
                    }
                    Flow {
                        Layout.fillWidth: page.win.narrowLayout
                        spacing: 6
                        MareaButton {
                            visible: Boolean(modelData.isText)
                            text: qsTr("Incluir")
                            onClicked: backend.addSource(modelData.path)
                        }
                        MareaButton {
                            text: qsTr("Quitar")
                            onClicked: backend.removeTrayItem(modelData.id)
                        }
                    }
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.topMargin: 12
            implicitHeight: privCol.implicitHeight + 24
            radius: 13
            color: page.win.surface
            border.color: page.win.line
            ColumnLayout {
                id: privCol
                anchors.fill: parent
                anchors.margins: 12
                spacing: 8
                Label {
                    textFormat: Text.PlainText
                    text: qsTr("Privacidad y borrado local")
                    color: theme.foreground
                    font.bold: true
                }
                Label {
                    textFormat: Text.PlainText
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    text: qsTr("Ubicación de datos: %1").arg(backend.dataDir)
                    color: page.win.softText
                    font.pixelSize: 11
                }
                Flow {
                    Layout.fillWidth: true
                    spacing: 8
                    MareaButton {
                        visible: !page.win.confirmWipeOpen
                        text: qsTr("Borrar todo el historial local")
                        onClicked: page.win.confirmWipeOpen = true
                    }
                    MareaButton {
                        visible: page.win.confirmWipeOpen
                        primary: true
                        text: qsTr("Confirmar borrado")
                        onClicked: {
                            page.win.confirmWipeOpen = false
                            backend.wipeAll()
                        }
                    }
                    MareaButton {
                        visible: page.win.confirmWipeOpen
                        text: qsTr("Cancelar")
                        onClicked: page.win.confirmWipeOpen = false
                    }
                }
            }
        }
        }

        // Conversaciones AI unificadas (Kurove AI + Codex por referencia)
        ColumnLayout {
            visible: page.brainTab === "conversations"
            Layout.fillWidth: true
            spacing: 10

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: codexBarRow.implicitHeight + 22
                radius: 13
                color: page.win.surface
                border.color: (backend.connectors.context && backend.connectors.context.indexCodexSessions) ? theme.accent : page.win.line
                GridLayout {
                    id: codexBarRow
                    anchors.fill: parent
                    anchors.margins: 11
                    columns: page.win.wideLayout ? 2 : 1
                    columnSpacing: 10
                    rowSpacing: 8
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Label {
                            textFormat: Text.PlainText
                            text: qsTr("Conversaciones de Codex (~/.codex/sessions)")
                            color: theme.foreground
                            font.bold: true
                            font.pixelSize: 12
                        }
                        Label {
                            textFormat: Text.PlainText
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            text: qsTr("Indexación por referencia (cero duplicados). Conversaciones Kurove AI guardadas en: %1").arg(backend.conversationsDir || "~/.local/share/marea/conversations")
                            color: page.win.softText
                            font.pixelSize: 10
                        }
                    }
                    MareaButton {
                        objectName: "desktopToggleCodexCtxBtn"
                        readonly property bool enabledCtx: Boolean(backend.connectors.context && backend.connectors.context.indexCodexSessions)
                        text: enabledCtx ? qsTr("Activo") : qsTr("Activar índice Codex")
                        highlighted: enabledCtx
                        onClicked: backend.setCodexContextIndexing(!enabledCtx)
                    }
                }
            }

            Repeater {
                model: backend.agentConversations
                delegate: Rectangle {
                    required property var modelData
                    required property int index
                    readonly property bool attached: backend.hasConversationAttached(String(modelData.id || ""))
                    Layout.fillWidth: true
                    implicitHeight: cItemCol.implicitHeight + 20
                    radius: 12
                    color: page.win.surface
                    border.color: attached ? theme.accent : page.win.line
                    ColumnLayout {
                        id: cItemCol
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 5
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Label {
                                textFormat: Text.PlainText
                                text: modelData.origin === "codex" ? "Codex" : "Kurove AI"
                                color: attached ? page.win.accentInk : page.win.softText
                                font.bold: true
                                font.pixelSize: 10
                            }
                            Label {
                                textFormat: Text.PlainText
                                Layout.fillWidth: true
                                text: String(modelData.title || qsTr("Conversación"))
                                color: theme.foreground
                                font.bold: true
                                elide: Text.ElideRight
                            }
                            MareaButton {
                                objectName: "desktopAttachConvBtn_" + index
                                text: attached ? qsTr("En contexto") : qsTr("+ Acumular")
                                highlighted: attached
                                onClicked: {
                                    if (attached) backend.detachConversation(String(modelData.id || ""))
                                    else backend.attachConversation(String(modelData.id || ""), String(modelData.origin || "marea"), String(modelData.title || ""), String(modelData.path || ""))
                                }
                            }
                        }
                        Label {
                            textFormat: Text.PlainText
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            text: String(modelData.excerpt || modelData.path || "")
                            color: page.win.softText
                            font.pixelSize: 11
                        }
                    }
                }
            }
        }

        // Red neuronal interactiva estilo Obsidian
        KnowledgeGraphCanvas {
            visible: page.brainTab === "graph"
            win: page.win
            Layout.fillWidth: true
        }
    }
}
