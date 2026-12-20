import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: sidebar
    required property var win
    readonly property bool searchFocused: false

    radius: sidebar.win.wideLayout ? 24 : 0
    color: sidebar.win.wideLayout
        ? (theme.light ? "#ffffff" : pageSurfaceDark())
        : theme.background
    border.color: sidebar.win.wideLayout ? sidebar.win.line : "transparent"
    border.width: sidebar.win.wideLayout ? 1 : 0

    function pageSurfaceDark() {
        return Qt.rgba(
            Math.min(1, theme.background.r + 0.045),
            Math.min(1, theme.background.g + 0.048),
            Math.min(1, theme.background.b + 0.055),
            1
        )
    }

    // Desktop Vertical Floating Sidebar (Growth style: Brand -> Main Nav -> Integraciones -> Roles -> Footer)
    ColumnLayout {
        id: desktopSideCol
        visible: sidebar.win.wideLayout
        anchors.fill: parent
        anchors.margins: 16
        spacing: 14

        // Brand mark (Kurove split-orbit curve logo)
        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            Rectangle {
                Layout.preferredWidth: 34
                Layout.preferredHeight: 34
                radius: 11
                color: theme.light ? "#141518" : "#181a20"
                border.color: theme.light ? "#2c303a" : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.22)
                Canvas {
                    anchors.centerIn: parent
                    width: 22; height: 22
                    property color strokeCol: "#ffffff"
                    property color dotCol: theme.accent
                    onDotColChanged: requestPaint()
                    onPaint: {
                        const ctx = getContext("2d")
                        const w = width, h = height
                        ctx.clearRect(0, 0, w, h)
                        ctx.strokeStyle = strokeCol
                        ctx.lineWidth = 2.2
                        ctx.lineCap = "round"
                        ctx.lineJoin = "round"
                        ctx.beginPath()
                        ctx.moveTo(w * 0.24, h * 0.20)
                        ctx.lineTo(w * 0.24, h * 0.80)
                        ctx.moveTo(w * 0.78, h * 0.22)
                        ctx.quadraticCurveTo(w * 0.44, h * 0.44, w * 0.26, h * 0.50)
                        ctx.quadraticCurveTo(w * 0.44, h * 0.56, w * 0.78, h * 0.78)
                        ctx.stroke()
                        ctx.fillStyle = dotCol
                        ctx.beginPath()
                        ctx.arc(w * 0.78, h * 0.50, w * 0.12, 0, Math.PI * 2, false)
                        ctx.fill()
                    }
                }
            }
            ColumnLayout {
                spacing: 0
                Label {
                    textFormat: Text.PlainText
                    text: "Kurove AI"
                    font.pixelSize: 16
                    font.weight: Font.Bold
                    color: theme.foreground
                }
                Label {
                    textFormat: Text.PlainText
                    text: qsTr("Espacio personal")
                    font.pixelSize: 9
                    color: sidebar.win.softText
                }
            }
        }

        // Primary Sidebar Nav (Dashboard / Calendario / Carpetas / Agentes / Contexto / Rutinas)
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4
            Repeater {
                model: [
                    { key: "overview", label: qsTr("Inicio"), glyph: "⊞", count: "" },
                    { key: "calendar", label: qsTr("Agenda"), glyph: "◷", count: (((backend.connectors.calendar || ({})).events || []).length + backend.reminders.length) > 0 ? String(((backend.connectors.calendar || ({})).events || []).length + backend.reminders.length) : "" },
                    { key: "life", label: qsTr("Finanzas y Vida"), glyph: "◈", count: backend.todos.filter(x => !x.done).length > 0 ? String(backend.todos.filter(x => !x.done).length) : "" },
                    { key: "tray", label: qsTr("Carpetas"), glyph: "▣", count: backend.tray.length > 0 ? String(backend.tray.length) : "" },
                    { key: "brain", label: qsTr("Notas Pro"), glyph: "✎", count: backend.notes.length > 0 ? String(backend.notes.length) : "" },
                    { key: "agents", label: qsTr("Kurove AI"), glyph: "✦", count: String(backend.roles.length) },
                    { key: "routines", label: qsTr("Rutinas"), glyph: "↻", count: "" }
                ]
                delegate: Rectangle {
                    required property var modelData
                    readonly property bool active: backend.currentSection === modelData.key
                    objectName: sidebar.win.wideLayout ? ("nav-" + modelData.key) : ""
                    Layout.fillWidth: true
                    height: 36
                    radius: 12
                    color: active ? theme.foreground : (navHover.hovered ? sidebar.win.hoverFill : "transparent")
                    border.width: activeFocus ? 2 : 0
                    border.color: activeFocus ? theme.accent : "transparent"
                    activeFocusOnTab: sidebar.win.wideLayout
                    Accessible.role: Accessible.Button
                    Accessible.name: modelData.label
                    Keys.onReturnPressed: event => { sidebar.win.navigate(modelData.key); event.accepted = true }
                    Keys.onSpacePressed: event => { sidebar.win.navigate(modelData.key); event.accepted = true }
                    HoverHandler { id: navHover }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 10
                        spacing: 10
                        Label {
                            textFormat: Text.PlainText
                            text: modelData.glyph
                            color: active ? theme.background : sidebar.win.softText
                            font.pixelSize: 13
                        }
                        Label {
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: modelData.label
                            color: active ? theme.background : theme.foreground
                            font.pixelSize: 12
                            font.weight: active ? Font.DemiBold : Font.Medium
                            elide: Text.ElideRight
                        }
                        Rectangle {
                            visible: modelData.count !== ""
                            width: Math.max(18, cntLbl.implicitWidth + 8)
                            height: 18
                            radius: 9
                            color: active ? Qt.rgba(theme.background.r, theme.background.g, theme.background.b, 0.2) : sidebar.win.surfaceRaised
                            Label {
                                id: cntLbl
                                anchors.centerIn: parent
                                textFormat: Text.PlainText
                                text: modelData.count
                                color: active ? theme.background : sidebar.win.softText
                                font.pixelSize: 9
                                font.bold: true
                            }
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: sidebar.win.navigate(modelData.key)
                    }
                }
            }
        }

        // INTEGRACIONES section (Growth style: Apple / Google / Sincronizar)
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4
            Label {
                textFormat: Text.PlainText
                text: qsTr("SERVICIOS")
                color: sidebar.win.softText
                font.pixelSize: 9
                font.bold: true
                font.letterSpacing: 0.9
                Layout.leftMargin: 10
                Layout.topMargin: 4
            }
            Rectangle {
                objectName: sidebar.win.wideLayout ? "nav-connectors" : ""
                readonly property bool active: backend.currentSection === "connectors"
                Layout.fillWidth: true
                height: 34
                radius: 12
                color: active ? theme.foreground : (connHover.hovered ? sidebar.win.hoverFill : "transparent")
                border.width: activeFocus ? 2 : 0
                border.color: activeFocus ? theme.accent : "transparent"
                activeFocusOnTab: sidebar.win.wideLayout
                Keys.onReturnPressed: event => { sidebar.win.navigate("connectors"); event.accepted = true }
                HoverHandler { id: connHover }
                RowLayout {
                    anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 10; spacing: 10
                    Label { textFormat: Text.PlainText; text: "◎"; color: parent.parent.active ? theme.background : sidebar.win.softText; font.pixelSize: 12 }
                    Label {
                        Layout.fillWidth: true; textFormat: Text.PlainText; text: qsTr("Servicios"); color: parent.parent.active ? theme.background : theme.foreground; font.pixelSize: 11; font.weight: parent.parent.active ? Font.DemiBold : Font.Medium; elide: Text.ElideRight
                    }
                    Label { textFormat: Text.PlainText; text: backend.activeEcosystem.toUpperCase(); color: parent.parent.active ? theme.background : sidebar.win.accentInk; font.pixelSize: 8; font.bold: true }
                }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: sidebar.win.navigate("connectors") }
            }
            Rectangle {
                Layout.fillWidth: true
                height: 32
                radius: 12
                color: syncSideHover.hovered ? sidebar.win.hoverFill : "transparent"
                HoverHandler { id: syncSideHover }
                RowLayout {
                    anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 10; spacing: 10
                    Label { textFormat: Text.PlainText; text: "⊕"; color: sidebar.win.softText; font.pixelSize: 12 }
                    Label { Layout.fillWidth: true; textFormat: Text.PlainText; text: qsTr("Sincronizar todo"); color: sidebar.win.softText; font.pixelSize: 11 }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        backend.syncCalendar()
                        backend.syncContacts()
                        backend.refreshReminders()
                    }
                }
            }
        }

        // EQUIPO / ROLES section (Growth "TEAMS" style bound to real backend.roles)
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4
            Label {
                textFormat: Text.PlainText
                text: qsTr("ROLES")
                color: sidebar.win.softText
                font.pixelSize: 9
                font.bold: true
                font.letterSpacing: 0.9
                Layout.leftMargin: 10
                Layout.topMargin: 4
            }
            Repeater {
                model: backend.roles.slice(0, 3)
                delegate: Rectangle {
                    required property var modelData
                    readonly property bool isCurrentRole: backend.activeRole.id === modelData.id
                    Layout.fillWidth: true
                    height: 30
                    radius: 10
                    color: roleHover.hovered ? sidebar.win.hoverFill : "transparent"
                    HoverHandler { id: roleHover }
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 10; spacing: 8
                        Label { textFormat: Text.PlainText; text: String(modelData.glyph || "✦"); color: isCurrentRole ? theme.accent : sidebar.win.softText; font.pixelSize: 11 }
                        Label { Layout.fillWidth: true; textFormat: Text.PlainText; text: String(modelData.name || ""); color: isCurrentRole ? theme.foreground : sidebar.win.softText; font.pixelSize: 11; font.bold: isCurrentRole; elide: Text.ElideRight }
                        Rectangle { visible: isCurrentRole; width: 6; height: 6; radius: 3; color: sidebar.win.green }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            backend.setSessionRole(modelData.id)
                            sidebar.win.navigate("agents")
                        }
                    }
                }
            }
        }

        Item { Layout.fillHeight: true }

        // Bottom Desktop Codex Status Pill
        Rectangle {
            id: statusPill
            objectName: "statusPill"
            visible: sidebar.win.wideLayout
            Layout.fillWidth: true
            height: 36
            radius: 14
            color: sidebar.win.surface
            border.color: sidebar.win.line
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                spacing: 8
                Rectangle { width: 7; height: 7; radius: 4; color: backend.working ? sidebar.win.warm : backend.anyRuntimeReady ? sidebar.win.green : sidebar.win.red }
                Label {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: backend.working ? qsTr("Orquestando…")
                        : backend.anyRuntimeReady ? (backend.activeRuntime + " · " + (backend.activeModel || qsTr("listo")))
                        : qsTr("Sin motor activo")
                    color: theme.foreground
                    font.pixelSize: 10
                    elide: Text.ElideRight
                }
            }
        }
    }

    // Narrow Responsive Header (< 900px)
    ColumnLayout {
        id: narrowTopCol
        visible: !sidebar.win.wideLayout
        anchors.fill: parent
        anchors.margins: 10
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Rectangle {
                Layout.preferredWidth: 30; Layout.preferredHeight: 30; radius: 10; color: "#141518"
                Label { anchors.centerIn: parent; textFormat: Text.PlainText; text: "K"; color: "#ffffff"; font.pixelSize: 15; font.bold: true }
            }
            Label { textFormat: Text.PlainText; text: "Kurove"; font.pixelSize: 15; font.bold: true; color: theme.foreground }
            Item { Layout.fillWidth: true }
            Rectangle {
                objectName: "compactCodexPill"
                visible: !sidebar.win.wideLayout
                Layout.preferredHeight: 28
                Layout.preferredWidth: Math.min(compactCodexRow.implicitWidth + 18, 190)
                radius: 14
                color: sidebar.win.surface
                border.color: sidebar.win.line
                RowLayout {
                    id: compactCodexRow
                    anchors.centerIn: parent
                    spacing: 6
                    Rectangle { width: 7; height: 7; radius: 4; color: backend.working ? sidebar.win.warm : backend.codexReady ? sidebar.win.green : sidebar.win.red }
                    Label {
                        textFormat: Text.PlainText; color: theme.foreground; font.pixelSize: 10; elide: Text.ElideRight
                        text: backend.working ? qsTr("Codex en curso") : backend.codexReady ? ("Codex · " + (backend.activeModel || qsTr("activo"))) : qsTr("Codex sin sesión")
                    }
                }
            }
        }

        Flow {
            Layout.fillWidth: true
            spacing: 4
            Repeater {
                model: [
                    { key: "overview", label: qsTr("Inicio") },
                    { key: "calendar", label: qsTr("Calendario") },
                    { key: "life", label: qsTr("Vida") },
                    { key: "tray", label: qsTr("Carpetas") },
                    { key: "agents", label: qsTr("Agentes") },
                    { key: "brain", label: qsTr("Notas Pro") },
                    { key: "routines", label: qsTr("Rutinas") },
                    { key: "connectors", label: qsTr("Conectores") }
                ]
                delegate: Rectangle {
                    required property var modelData
                    readonly property bool active: backend.currentSection === modelData.key
                    objectName: !sidebar.win.wideLayout ? ("nav-" + modelData.key) : ""
                    width: nLbl.implicitWidth + 18
                    height: 28
                    radius: 14
                    color: active ? theme.foreground : sidebar.win.surface
                    border.color: active ? "transparent" : sidebar.win.line
                    activeFocusOnTab: !sidebar.win.wideLayout
                    Label { id: nLbl; anchors.centerIn: parent; textFormat: Text.PlainText; text: modelData.label; color: active ? theme.background : theme.foreground; font.pixelSize: 10; font.bold: active }
                    MouseArea { anchors.fill: parent; onClicked: sidebar.win.navigate(modelData.key) }
                }
            }
        }
    }

    implicitHeight: sidebar.win.wideLayout ? 540 : (narrowTopCol.implicitHeight + 20)
}
