import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// Talmo Reports dual panel (Smooth Area Spline Chart + Rounded Pill Bar Chart)
GridLayout {
    id: chartCard
    required property var win
    property string rangeMode: "7d" // "7d" | "modules"
    property int hoveredBar: -1

    readonly property var seriesData: {
        const now = new Date()
        const calEvents = (backend.connectors.calendar && backend.connectors.calendar.events) ? backend.connectors.calendar.events : []
        if (rangeMode === "modules") {
            return [
                { label: qsTr("Sesiones"), primary: backend.agentConversations.length, secondary: backend.sessions.length },
                { label: qsTr("Fuentes"), primary: backend.sources.length, secondary: Math.min(backend.sources.length, 3) },
                { label: qsTr("Notas"), primary: backend.notes.length, secondary: Math.floor(backend.notes.length / 2) },
                { label: qsTr("Tray"), primary: backend.tray.length, secondary: 0 },
                { label: qsTr("Eventos"), primary: calEvents.length, secondary: (backend.todos || []).length },
                { label: qsTr("Contactos"), primary: ((backend.connectors.contacts || ({})).items || []).length, secondary: 0 },
                { label: qsTr("Fotos"), primary: ((backend.connectors.photos || ({})).items || []).length, secondary: 0 }
            ]
        }
        const days = []
        const pCounts = ({})
        const sCounts = ({})
        for (let d = 6; d >= 0; d--) {
            const dt = new Date(now.getFullYear(), now.getMonth(), now.getDate() - d)
            const iso = dt.getFullYear() + "-" + ((dt.getMonth() + 1) < 10 ? "0" : "") + (dt.getMonth() + 1) + "-" + (dt.getDate() < 10 ? "0" : "") + dt.getDate()
            const shortLbl = dt.toLocaleDateString(Qt.locale(), "ddd").replace(".", "").slice(0, 3)
            days.push({ iso: iso, label: shortLbl })
            pCounts[iso] = 0
            sCounts[iso] = 0
        }
        function bump(map, raw) {
            const k = String(raw || "").slice(0, 10)
            if (map.hasOwnProperty(k)) map[k] += 1
        }
        for (let i = 0; i < backend.sessions.length; i++) bump(pCounts, backend.sessions[i].updatedAt)
        for (let i = 0; i < backend.notes.length; i++) bump(pCounts, backend.notes[i].updatedAt)
        for (let i = 0; i < backend.auditEntries.length; i++) bump(sCounts, backend.auditEntries[i].timestamp)
        for (let i = 0; i < calEvents.length; i++) bump(pCounts, calEvents[i].date)
        return days.map(item => ({
            label: item.label,
            primary: pCounts[item.iso] || 0,
            secondary: sCounts[item.iso] || 0
        }))
    }

    readonly property int maxVal: {
        let m = 1
        for (let i = 0; i < seriesData.length; i++) {
            m = Math.max(m, seriesData[i].primary, seriesData[i].secondary)
        }
        return m
    }

    columns: win.wideLayout ? 2 : 1
    columnSpacing: 12
    rowSpacing: 12

    onSeriesDataChanged: { areaCanvas.requestPaint(); barCanvas.requestPaint() }
    onHoveredBarChanged: barCanvas.requestPaint()

    // LEFT CARD: Smooth Dual Area Graph (solid primary + dashed secondary)
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: 204
        radius: 16
        color: chartCard.win.surface
        border.color: chartCard.win.line
        border.width: 1

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 14
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1
                    Label { textFormat: Text.PlainText; text: qsTr("Actividad registrada"); color: theme.foreground; font.pixelSize: 13; font.bold: true }
                    Label { textFormat: Text.PlainText; text: qsTr("Línea sólida: actividad · discontinua: auditoría"); color: chartCard.win.softText; font.pixelSize: 9 }
                }
                MareaButton { text: qsTr("7 días"); highlighted: chartCard.rangeMode === "7d"; onClicked: chartCard.rangeMode = "7d" }
                MareaButton { text: qsTr("Módulos"); highlighted: chartCard.rangeMode === "modules"; onClicked: chartCard.rangeMode = "modules" }
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                onWidthChanged: areaCanvas.requestPaint()
                Canvas {
                    id: areaCanvas
                    anchors.fill: parent
                    onPaint: {
                        const ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        const data = chartCard.seriesData || []
                        const n = data.length
                        if (n < 2 || width < 40) return
                        const padL = 12; const padR = 12; const padT = 12; const padB = 22
                        const pw = width - padL - padR
                        const ph = height - padT - padB
                        const maxV = Math.max(1, chartCard.maxVal)

                        ctx.strokeStyle = Qt.rgba(chartCard.win.line.r, chartCard.win.line.g, chartCard.win.line.b, 0.5)
                        ctx.lineWidth = 1
                        for (let g = 0; g <= 2; g++) {
                            const gy = padT + (ph * g) / 2
                            ctx.beginPath(); ctx.moveTo(padL, gy); ctx.lineTo(width - padR, gy); ctx.stroke()
                        }

                        const ptsP = []
                        const ptsS = []
                        for (let i = 0; i < n; i++) {
                            const px = padL + (pw * i) / (n - 1)
                            ptsP.push({ x: px, y: padT + ph - (data[i].primary / maxV) * (ph - 4) })
                            ptsS.push({ x: px, y: padT + ph - (data[i].secondary / maxV) * (ph - 4) })
                        }

                        // Area fill under primary spline
                        ctx.fillStyle = Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.08)
                        ctx.beginPath()
                        ctx.moveTo(ptsP[0].x, padT + ph)
                        ctx.lineTo(ptsP[0].x, ptsP[0].y)
                        for (let i = 1; i < ptsP.length; i++) {
                            const mx = (ptsP[i - 1].x + ptsP[i].x) * 0.5
                            ctx.bezierCurveTo(mx, ptsP[i - 1].y, mx, ptsP[i].y, ptsP[i].x, ptsP[i].y)
                        }
                        ctx.lineTo(ptsP[ptsP.length - 1].x, padT + ph)
                        ctx.closePath()
                        ctx.fill()

                        // Solid primary spline
                        ctx.strokeStyle = theme.foreground
                        ctx.lineWidth = 2
                        ctx.beginPath()
                        ctx.moveTo(ptsP[0].x, ptsP[0].y)
                        for (let i = 1; i < ptsP.length; i++) {
                            const mx = (ptsP[i - 1].x + ptsP[i].x) * 0.5
                            ctx.bezierCurveTo(mx, ptsP[i - 1].y, mx, ptsP[i].y, ptsP[i].x, ptsP[i].y)
                        }
                        ctx.stroke()

                        // Dashed secondary line
                        ctx.save()
                        ctx.setLineDash([4, 4])
                        ctx.strokeStyle = chartCard.win.softText
                        ctx.lineWidth = 1.4
                        ctx.beginPath()
                        ctx.moveTo(ptsS[0].x, ptsS[0].y)
                        for (let i = 1; i < ptsS.length; i++) {
                            const mx = (ptsS[i - 1].x + ptsS[i].x) * 0.5
                            ctx.bezierCurveTo(mx, ptsS[i - 1].y, mx, ptsS[i].y, ptsS[i].x, ptsS[i].y)
                        }
                        ctx.stroke()
                        ctx.restore()

                        // Bottom axis labels
                        ctx.fillStyle = chartCard.win.softText
                        ctx.font = "9px sans-serif"
                        ctx.textAlign = "center"
                        for (let i = 0; i < n; i++)
                            ctx.fillText(String(data[i].label || ""), ptsP[i].x, height - 5)
                    }
                }
            }
        }
    }

    // RIGHT CARD: Rounded Pill Bar Chart (Talmo "By week" style)
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: 204
        radius: 16
        color: chartCard.win.surface
        border.color: chartCard.win.line
        border.width: 1

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 14
            spacing: 8

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1
                Label { textFormat: Text.PlainText; text: chartCard.rangeMode === "7d" ? qsTr("Por día") : qsTr("Por módulo"); color: theme.foreground; font.pixelSize: 13; font.bold: true }
                Label { textFormat: Text.PlainText; text: qsTr("Pasa el cursor por una barra para ver el detalle"); color: chartCard.win.softText; font.pixelSize: 9 }
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                onWidthChanged: barCanvas.requestPaint()
                Canvas {
                    id: barCanvas
                    anchors.fill: parent
                    onPaint: {
                        const ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        const data = chartCard.seriesData || []
                        const n = data.length
                        if (n === 0 || width < 40) return
                        const padL = 8; const padR = 8; const padT = 16; const padB = 22
                        const pw = width - padL - padR
                        const ph = height - padT - padB
                        const maxV = Math.max(1, chartCard.maxVal)
                        const slotW = pw / n
                        const barW = Math.min(26, Math.max(12, slotW * 0.48))

                        for (let i = 0; i < n; i++) {
                            const val = data[i].primary
                            const bh = val > 0 ? Math.max(12, (val / maxV) * (ph - 4)) : 6
                            const bx = padL + slotW * i + (slotW - barW) * 0.5
                            const by = padT + ph - bh
                            const isLast = i === n - 1
                            const isHov = chartCard.hoveredBar === i
                            ctx.fillStyle = (isHov || isLast) ? theme.foreground : Qt.rgba(chartCard.win.softText.r, chartCard.win.softText.g, chartCard.win.softText.b, 0.55)
                            const r = Math.min(barW / 2, bh / 2)
                            ctx.beginPath()
                            ctx.roundedRect(bx, by, barW, bh, r, r)
                            ctx.fill()

                            if (val > 0 || isHov) {
                                ctx.fillStyle = isHov ? theme.foreground : chartCard.win.softText
                                ctx.font = (isHov ? "bold " : "") + "9px sans-serif"
                                ctx.textAlign = "center"
                                ctx.fillText(String(val), bx + barW * 0.5, Math.max(10, by - 4))
                            }
                            ctx.fillStyle = isHov ? theme.foreground : chartCard.win.softText
                            ctx.font = "9px sans-serif"
                            ctx.textAlign = "center"
                            ctx.fillText(String(data[i].label || ""), bx + barW * 0.5, height - 5)
                        }
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    onPositionChanged: mouse => {
                        const n = (chartCard.seriesData || []).length
                        if (n <= 0 || width <= 16) return
                        const idx = Math.floor((mouse.x - 8) / Math.max(1, (width - 16) / n))
                        chartCard.hoveredBar = (idx >= 0 && idx < n) ? idx : -1
                    }
                    onExited: chartCard.hoveredBar = -1
                }
            }
        }
    }
}
