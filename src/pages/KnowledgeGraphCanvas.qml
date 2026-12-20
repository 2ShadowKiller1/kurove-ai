import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: graphRoot
    required property var win
    objectName: "knowledgeGraphCanvas"

    property string kindFilter: "all" // all | session | source | note | role | codex | connector
    property string selectedNodeId: ""
    property string hoveredNodeId: ""
    property real zoomScale: 1.0
    property real panX: 0
    property real panY: 0

    readonly property var rawGraph: backend.knowledgeGraph || ({ nodes: [], edges: [] })
    readonly property var allNodes: rawGraph.nodes || []
    readonly property var allEdges: rawGraph.edges || []

    readonly property var filteredNodes: {
        const list = allNodes || []
        if (kindFilter === "all") return list
        return list.filter(n => String(n.kind || "") === kindFilter)
    }

    readonly property var nodeCoords: {
        const nodes = filteredNodes || []
        const byKind = ({ session: [], role: [], source: [], note: [], codex: [], connector: [] })
        for (let i = 0; i < nodes.length; i++) {
            const k = String(nodes[i].kind || "source")
            if (!byKind[k]) byKind[k] = []
            byKind[k].push(nodes[i])
        }
        const map = ({})
        const w = Math.max(420, canvasHost.width)
        const h = Math.max(300, canvasHost.height)
        const cx = w * 0.5
        const cy = h * 0.5

        function placeCluster(arr, baseAngleDeg, radiusFrac, spreadDeg) {
            const n = arr.length
            if (n === 0) return
            const rBase = Math.min(w, h) * radiusFrac
            for (let i = 0; i < n; i++) {
                const frac = n === 1 ? 0 : (i / (n - 1) - 0.5)
                const ang = (baseAngleDeg + frac * spreadDeg) * Math.PI / 180.0
                const ringOffset = (i % 2 === 1 && n > 4) ? 1.18 : 1.0
                map[arr[i].id] = {
                    x: cx + Math.cos(ang) * rBase * ringOffset,
                    y: cy + Math.sin(ang) * rBase * ringOffset,
                    node: arr[i]
                }
            }
        }

        // Hub sessions near center, related clusters distributed cleanly around it
        if (byKind.session.length === 1) {
            map[byKind.session[0].id] = { x: cx, y: cy, node: byKind.session[0] }
        } else {
            placeCluster(byKind.session, -90, 0.14, 240)
        }
        placeCluster(byKind.role, -145, 0.34, 80)
        placeCluster(byKind.codex, -35, 0.37, 90)
        placeCluster(byKind.source, 145, 0.37, 95)
        placeCluster(byKind.note, 45, 0.36, 90)
        placeCluster(byKind.connector, 0, 0.42, 65)
        return map
    }

    readonly property var selectedNode: {
        if (!selectedNodeId) return filteredNodes.length > 0 ? filteredNodes[0] : null
        for (let i = 0; i < allNodes.length; i++)
            if (allNodes[i].id === selectedNodeId) return allNodes[i]
        return filteredNodes.length > 0 ? filteredNodes[0] : null
    }

    readonly property var selectedNeighbors: {
        const cur = selectedNode
        if (!cur) return []
        const ids = ({})
        for (let i = 0; i < allEdges.length; i++) {
            const e = allEdges[i]
            if (e.from === cur.id) ids[e.to] = String(e.label || "vinculado")
            else if (e.to === cur.id) ids[e.from] = String(e.label || "vinculado")
        }
        const out = []
        for (let i = 0; i < allNodes.length; i++) {
            const n = allNodes[i]
            if (ids[n.id]) out.push({ node: n, rel: ids[n.id] })
        }
        return out
    }

    function kindColor(kind) {
        if (kind === "session") return theme.accent
        if (kind === "codex") return win.warm
        if (kind === "source") return win.green
        if (kind === "note") return win.accentInk
        if (kind === "role") return theme.foreground
        return win.softText
    }

    function kindLabel(kind) {
        if (kind === "session") return qsTr("Sesión")
        if (kind === "codex") return qsTr("Codex")
        if (kind === "source") return qsTr("Fuente")
        if (kind === "note") return qsTr("Nota")
        if (kind === "role") return qsTr("Rol")
        return qsTr("Conector")
    }

    function worldPoint(screenX, screenY) {
        const cx = canvasHost.width * 0.5
        const cy = canvasHost.height * 0.5
        return {
            x: (screenX - cx - panX) / zoomScale + cx,
            y: (screenY - cy - panY) / zoomScale + cy
        }
    }

    function hitNodeAt(sx, sy) {
        const pt = worldPoint(sx, sy)
        let best = null
        let bestDist = 26
        for (let i = 0; i < filteredNodes.length; i++) {
            const n = filteredNodes[i]
            const pos = nodeCoords[n.id]
            if (!pos) continue
            const dx = pt.x - pos.x
            const dy = pt.y - pos.y
            const d = Math.sqrt(dx * dx + dy * dy)
            if (d < bestDist) {
                bestDist = d
                best = n
            }
        }
        return best
    }

    radius: 14
    color: win.surface
    border.color: win.line
    border.width: 1
    implicitHeight: Math.max(460, graphMainCol.implicitHeight + 20)

    onAllNodesChanged: edgeCanvas.requestPaint()
    onKindFilterChanged: edgeCanvas.requestPaint()
    onSelectedNodeIdChanged: edgeCanvas.requestPaint()
    onHoveredNodeIdChanged: edgeCanvas.requestPaint()
    onZoomScaleChanged: edgeCanvas.requestPaint()
    onPanXChanged: edgeCanvas.requestPaint()
    onPanYChanged: edgeCanvas.requestPaint()

    ColumnLayout {
        id: graphMainCol
        anchors.fill: parent
        anchors.margins: 12
        spacing: 10

        // Top Toolbar: Category filters + Zoom controls
        GridLayout {
            Layout.fillWidth: true
            columns: graphRoot.win.wideLayout ? 2 : 1
            columnSpacing: 8
            rowSpacing: 8

            Flow {
                Layout.fillWidth: true
                spacing: 6
                Repeater {
                    model: [
                        { key: "all", label: qsTr("Todos") },
                        { key: "session", label: qsTr("Sesiones") },
                        { key: "source", label: qsTr("Fuentes") },
                        { key: "note", label: qsTr("Notas") },
                        { key: "role", label: qsTr("Roles") },
                        { key: "codex", label: qsTr("Codex") },
                        { key: "connector", label: qsTr("Conectores") }
                    ]
                    delegate: MareaButton {
                        required property var modelData
                        text: modelData.label
                        highlighted: graphRoot.kindFilter === modelData.key
                        onClicked: graphRoot.kindFilter = modelData.key
                    }
                }
            }

            Flow {
                Layout.alignment: graphRoot.win.wideLayout ? Qt.AlignRight : Qt.AlignLeft
                spacing: 6
                Label {
                    textFormat: Text.PlainText
                    verticalAlignment: Text.AlignVCenter
                    height: 30
                    text: qsTr("%1 nodos · %2 enlaces").arg(graphRoot.filteredNodes.length).arg(graphRoot.allEdges.length)
                    color: graphRoot.win.softText
                    font.pixelSize: 10
                }
                MareaButton { text: "−"; onClicked: graphRoot.zoomScale = Math.max(0.55, graphRoot.zoomScale - 0.15) }
                MareaButton { text: "1:1"; onClicked: { graphRoot.zoomScale = 1.0; graphRoot.panX = 0; graphRoot.panY = 0 } }
                MareaButton { text: "+"; onClicked: graphRoot.zoomScale = Math.min(2.2, graphRoot.zoomScale + 0.15) }
            }
        }

        // Graph Canvas + Node Inspector
        GridLayout {
            Layout.fillWidth: true
            columns: graphRoot.win.wideLayout ? 2 : 1
            columnSpacing: 12
            rowSpacing: 10

            Rectangle {
                id: canvasHost
                Layout.fillWidth: true
                Layout.preferredHeight: graphRoot.win.wideLayout ? 410 : 310
                radius: 12
                color: theme.background
                border.color: graphRoot.win.line
                clip: true
                onWidthChanged: edgeCanvas.requestPaint()
                onHeightChanged: edgeCanvas.requestPaint()

                Canvas {
                    id: edgeCanvas
                    anchors.fill: parent
                    onPaint: {
                        const ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        const cx = width * 0.5
                        const cy = height * 0.5
                        ctx.save()
                        ctx.translate(cx + graphRoot.panX, cy + graphRoot.panY)
                        ctx.scale(graphRoot.zoomScale, graphRoot.zoomScale)
                        ctx.translate(-cx, -cy)

                        const coords = graphRoot.nodeCoords
                        const curId = graphRoot.selectedNode ? graphRoot.selectedNode.id : ""
                        const edges = graphRoot.allEdges || []

                        // Subtle background grid dots
                        ctx.fillStyle = Qt.rgba(graphRoot.win.line.r, graphRoot.win.line.g, graphRoot.win.line.b, 0.35)
                        for (let gx = 24; gx < width; gx += 32) {
                            for (let gy = 24; gy < height; gy += 32) {
                                ctx.beginPath()
                                ctx.arc(gx, gy, 0.9, 0, Math.PI * 2)
                                ctx.fill()
                            }
                        }

                        // Curved dashed S-links (Kiln Flow style)
                        for (let i = 0; i < edges.length; i++) {
                            const e = edges[i]
                            const a = coords[e.from]
                            const b = coords[e.to]
                            if (!a || !b) continue
                            const activeEdge = curId !== "" && (e.from === curId || e.to === curId)
                            ctx.save()
                            if (!activeEdge) ctx.setLineDash([4, 4])
                            ctx.strokeStyle = activeEdge
                                ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.90)
                                : Qt.rgba(graphRoot.win.softText.r, graphRoot.win.softText.g, graphRoot.win.softText.b, curId !== "" ? 0.16 : 0.34)
                            ctx.lineWidth = activeEdge ? 2.0 : 1.1
                            const mx = (a.x + b.x) * 0.5
                            ctx.beginPath()
                            ctx.moveTo(a.x, a.y)
                            ctx.bezierCurveTo(mx, a.y, mx, b.y, b.x, b.y)
                            ctx.stroke()
                            ctx.restore()
                        }

                        // Frosted glass node cards + luminous port dots
                        const nodes = graphRoot.filteredNodes || []
                        for (let i = 0; i < nodes.length; i++) {
                            const n = nodes[i]
                            const p = coords[n.id]
                            if (!p) continue
                            const col = graphRoot.kindColor(String(n.kind || ""))
                            const isSel = curId === n.id
                            const isHover = graphRoot.hoveredNodeId === n.id
                            const cardW = n.kind === "session" ? 94 : 78
                            const cardH = n.kind === "session" ? 34 : 28

                            if (isSel || isHover) {
                                ctx.fillStyle = Qt.rgba(col.r, col.g, col.b, isSel ? 0.22 : 0.12)
                                ctx.beginPath()
                                ctx.roundedRect(p.x - cardW / 2 - 4, p.y - cardH / 2 - 4, cardW + 8, cardH + 8, 12, 12)
                                ctx.fill()
                            }

                            ctx.fillStyle = Qt.rgba(graphRoot.win.surfaceRaised.r, graphRoot.win.surfaceRaised.g, graphRoot.win.surfaceRaised.b, 0.92)
                            ctx.strokeStyle = isSel ? col : Qt.rgba(graphRoot.win.line.r, graphRoot.win.line.g, graphRoot.win.line.b, 0.85)
                            ctx.lineWidth = isSel ? 2 : 1
                            ctx.beginPath()
                            ctx.roundedRect(p.x - cardW / 2, p.y - cardH / 2, cardW, cardH, 9, 9)
                            ctx.fill()
                            ctx.stroke()

                            // Left colored indicator dot + label inside glass node
                            ctx.fillStyle = col
                            ctx.beginPath()
                            ctx.arc(p.x - cardW / 2 + 10, p.y, 4, 0, Math.PI * 2)
                            ctx.fill()

                            ctx.fillStyle = theme.foreground
                            ctx.font = (isSel ? "bold " : "") + "9.5px sans-serif"
                            ctx.textAlign = "left"
                            const label = String(n.label || "").slice(0, 12)
                            ctx.fillText(label, p.x - cardW / 2 + 18, p.y + 3)
                        }
                        ctx.restore()
                    }
                }

                MouseArea {
                    id: graphMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    property real lastX: 0
                    property real lastY: 0
                    property bool moved: false
                    onPressed: mouse => {
                        lastX = mouse.x
                        lastY = mouse.y
                        moved = false
                    }
                    onPositionChanged: mouse => {
                        if (pressed) {
                            const dx = mouse.x - lastX
                            const dy = mouse.y - lastY
                            if (Math.abs(dx) > 3 || Math.abs(dy) > 3) moved = true
                            graphRoot.panX += dx
                            graphRoot.panY += dy
                            lastX = mouse.x
                            lastY = mouse.y
                        } else {
                            const hit = graphRoot.hitNodeAt(mouse.x, mouse.y)
                            const nextId = hit ? String(hit.id || "") : ""
                            if (graphRoot.hoveredNodeId !== nextId)
                                graphRoot.hoveredNodeId = nextId
                        }
                    }
                    onReleased: mouse => {
                        if (!moved) {
                            const hit = graphRoot.hitNodeAt(mouse.x, mouse.y)
                            if (hit) graphRoot.selectedNodeId = String(hit.id || "")
                        }
                    }
                    onWheel: wheel => {
                        const delta = wheel.angleDelta.y > 0 ? 0.1 : -0.1
                        graphRoot.zoomScale = Math.max(0.55, Math.min(2.2, graphRoot.zoomScale + delta))
                    }
                }
            }

            // Right/Bottom Inspector Drawer
            Rectangle {
                Layout.fillWidth: !graphRoot.win.wideLayout
                Layout.preferredWidth: graphRoot.win.wideLayout ? 270 : -1
                Layout.preferredHeight: graphRoot.win.wideLayout ? 410 : inspCol.implicitHeight + 24
                radius: 12
                color: graphRoot.win.surfaceRaised
                border.color: graphRoot.win.line

                ColumnLayout {
                    id: inspCol
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 8

                    Label {
                        textFormat: Text.PlainText
                        text: graphRoot.selectedNode
                            ? graphRoot.kindLabel(String(graphRoot.selectedNode.kind || "")).toUpperCase()
                            : qsTr("RED NEURONAL")
                        color: graphRoot.selectedNode ? graphRoot.kindColor(String(graphRoot.selectedNode.kind || "")) : graphRoot.win.softText
                        font.pixelSize: 10
                        font.letterSpacing: 1.0
                        font.bold: true
                    }
                    Label {
                        textFormat: Text.PlainText
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        text: graphRoot.selectedNode ? String(graphRoot.selectedNode.label || "") : qsTr("Sin nodos activos todavía")
                        color: theme.foreground
                        font.pixelSize: 14
                        font.weight: Font.DemiBold
                    }
                    Label {
                        textFormat: Text.PlainText
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        maximumLineCount: 5
                        elide: Text.ElideRight
                        text: graphRoot.selectedNode
                            ? String(graphRoot.selectedNode.detail || qsTr("Elemento conectado en el grafo local de Kurove AI."))
                            : qsTr("Crea sesiones, adjunta fuentes o activa conectores para construir tu red neuronal local.")
                        color: graphRoot.win.softText
                        font.pixelSize: 11
                    }

                    Flow {
                        visible: Boolean(graphRoot.selectedNode)
                        Layout.fillWidth: true
                        spacing: 6
                        MareaButton {
                            visible: graphRoot.selectedNode && (graphRoot.selectedNode.kind === "codex" || (graphRoot.selectedNode.kind === "session" && String(graphRoot.selectedNode.rawId || "") !== String(backend.activeSession.id || "")))
                            readonly property string cid: graphRoot.selectedNode ? String(graphRoot.selectedNode.rawId || "") : ""
                            readonly property bool attached: cid !== "" && backend.hasConversationAttached(cid)
                            text: attached ? qsTr("En contexto") : qsTr("+ Acumular")
                            highlighted: attached
                            onClicked: {
                                if (!graphRoot.selectedNode) return
                                if (attached) backend.detachConversation(cid)
                                else backend.attachConversation(cid, String(graphRoot.selectedNode.kind === "codex" ? "codex" : "marea"), String(graphRoot.selectedNode.label || ""), String(graphRoot.selectedNode.path || ""))
                            }
                        }
                        MareaButton {
                            visible: graphRoot.selectedNode && graphRoot.selectedNode.kind === "session"
                            text: qsTr("Abrir sesión")
                            onClicked: {
                                backend.selectSession(String(graphRoot.selectedNode.rawId || ""))
                                graphRoot.win.navigate("overview")
                            }
                        }
                        MareaButton {
                            visible: graphRoot.selectedNode && graphRoot.selectedNode.kind === "connector"
                            text: qsTr("Configurar")
                            onClicked: graphRoot.win.navigate("connectors")
                        }
                    }

                    Label {
                        textFormat: Text.PlainText
                        visible: graphRoot.selectedNeighbors.length > 0
                        Layout.topMargin: 4
                        text: qsTr("Conexiones (%1)").arg(graphRoot.selectedNeighbors.length)
                        color: theme.foreground
                        font.bold: true
                        font.pixelSize: 11
                    }

                    ListView {
                        Layout.fillWidth: true
                        Layout.fillHeight: graphRoot.win.wideLayout
                        implicitHeight: graphRoot.win.wideLayout ? -1 : Math.min(130, contentHeight)
                        clip: true
                        spacing: 4
                        model: graphRoot.selectedNeighbors
                        delegate: Rectangle {
                            required property var modelData
                            width: ListView.view.width
                            height: 28
                            radius: 7
                            color: graphRoot.win.surface
                            border.color: graphRoot.win.line
                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                spacing: 6
                                Rectangle {
                                    width: 7; height: 7; radius: 4
                                    color: graphRoot.kindColor(String(modelData.node.kind || ""))
                                }
                                Label {
                                    textFormat: Text.PlainText
                                    Layout.fillWidth: true
                                    text: String(modelData.node.label || "")
                                    color: theme.foreground
                                    font.pixelSize: 10
                                    elide: Text.ElideRight
                                }
                                Label {
                                    textFormat: Text.PlainText
                                    text: String(modelData.rel || "")
                                    color: graphRoot.win.softText
                                    font.pixelSize: 9
                                }
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: graphRoot.selectedNodeId = String(modelData.node.id || "")
                            }
                        }
                    }
                }
            }
        }
    }
}
