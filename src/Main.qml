import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

ApplicationWindow {
    id: win
    width: 1280
    height: 800
    minimumWidth: 1100
    minimumHeight: 720
    visible: true
    title: "Marea"
    color: theme.background

    Material.theme: theme.light ? Material.Light : Material.Dark
    Material.accent: theme.accent
    Material.background: theme.background
    Material.foreground: theme.foreground

    readonly property bool rightToLeft: Qt.application.layoutDirection === Qt.RightToLeft
    readonly property color surface: theme.colors.dark_background || "#1e1e1e"
    readonly property color surfaceRaised: theme.colors.lighter_background || "#303030"
    readonly property color softText: theme.light
                                               ? (theme.colors.dark_foreground || "#666666")
                                               : (theme.colors.muted || "#999999")
    readonly property color line: theme.colors.selection || "#454545"
    readonly property color warm: theme.colors.yellow || "#e4ad61"
    readonly property color green: theme.colors.green || "#8dbd9a"
    readonly property color red: theme.colors.red || "#df8178"

    Shortcut { sequence: "?"; onActivated: shortcuts.opened ? shortcuts.close() : shortcuts.open() }
    Shortcut { sequence: "Q"; onActivated: Qt.quit() }
    Shortcut { sequence: "Ctrl+Return"; onActivated: backend.startWork() }

    Item {
        anchors.fill: parent
        LayoutMirroring.enabled: win.rightToLeft
        LayoutMirroring.childrenInherit: true

        RowLayout {
            anchors.fill: parent
            spacing: 0

            Rectangle {
                Layout.preferredWidth: 238
                Layout.fillHeight: true
                color: win.surface

                ColumnLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 18
                    anchors.rightMargin: 18
                    anchors.topMargin: 23
                    anchors.bottomMargin: 17
                    spacing: 0

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 11

                        Item {
                            Layout.preferredWidth: 34
                            Layout.preferredHeight: 34

                            Rectangle {
                                anchors.fill: parent
                                radius: 11
                                color: theme.accent
                                opacity: 0.18
                            }
                            Text {
                                anchors.centerIn: parent
                                text: "≈"
                                color: theme.accent
                                font.pixelSize: 27
                                font.bold: true
                            }
                        }
                        ColumnLayout {
                            spacing: 1
                            Label {
                                text: "marea"
                                font.pixelSize: 19
                                font.weight: Font.DemiBold
                                color: theme.foreground
                            }
                            Label {
                                text: qsTr("ESPACIO PERSONAL")
                                font.pixelSize: 9
                                font.letterSpacing: 1.4
                                color: win.softText
                            }
                        }
                        Item { Layout.fillWidth: true }
                        Label {
                            text: "⌘"
                            color: win.softText
                            font.pixelSize: 13
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.topMargin: 25
                        Layout.bottomMargin: 18
                        Layout.preferredHeight: 1
                        color: win.line
                        opacity: 0.55
                    }

                    Label {
                        Layout.bottomMargin: 9
                        text: qsTr("TU ESPACIO")
                        color: win.softText
                        font.pixelSize: 10
                        font.letterSpacing: 1.2
                    }

                    Repeater {
                        model: [
                            { key: "overview", label: qsTr("Inicio"), glyph: "⌂", count: "" },
                            { key: "inbox", label: qsTr("Necesita tu decisión"), glyph: "◉", count: backend.pendingCount > 0 ? String(backend.pendingCount) : "" },
                            { key: "agents", label: qsTr("Agentes"), glyph: "✳", count: "4" },
                            { key: "brain", label: qsTr("Memoria"), glyph: "◈", count: "" },
                            { key: "routines", label: qsTr("Rutinas"), glyph: "↻", count: "2" }
                        ]
                        delegate: Rectangle {
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.preferredHeight: 42
                            Layout.bottomMargin: 3
                            radius: 10
                            color: backend.currentSection === modelData.key ? win.surfaceRaised : "transparent"
                            Behavior on color { ColorAnimation { duration: 180 } }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 11
                                anchors.rightMargin: 10
                                spacing: 11
                                Label {
                                    Layout.preferredWidth: 18
                                    text: modelData.glyph
                                    color: backend.currentSection === modelData.key ? theme.accent : win.softText
                                    font.pixelSize: 16
                                    horizontalAlignment: Text.AlignHCenter
                                }
                                Label {
                                    Layout.fillWidth: true
                                    text: modelData.label
                                    color: backend.currentSection === modelData.key ? theme.foreground : win.softText
                                    font.pixelSize: 12
                                    elide: Text.ElideRight
                                }
                                Rectangle {
                                    visible: modelData.count !== ""
                                    Layout.preferredWidth: 21
                                    Layout.preferredHeight: 20
                                    radius: 7
                                    color: modelData.key === "inbox" ? theme.accent : win.line
                                    Label {
                                        anchors.centerIn: parent
                                        text: modelData.count
                                        color: modelData.key === "inbox" ? theme.accentForeground : win.softText
                                        font.pixelSize: 10
                                        font.bold: true
                                    }
                                }
                            }
                            MouseArea {
                                anchors.fill: parent
                                onClicked: backend.selectSection(modelData.key)
                            }
                        }
                    }

                    Item { Layout.fillHeight: true }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 74
                        radius: 13
                        color: win.surfaceRaised

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 10
                            Rectangle {
                                Layout.preferredWidth: 31
                                Layout.preferredHeight: 31
                                radius: 16
                                color: theme.accent
                                opacity: 0.16
                                Label {
                                    anchors.centerIn: parent
                                    text: "⌂"
                                    color: theme.accent
                                    font.pixelSize: 15
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Label {
                                text: qsTr("Prototipo local")
                                    color: theme.foreground
                                    font.pixelSize: 11
                                    font.weight: Font.Medium
                                }
                                Label {
                                    text: qsTr("Solo datos ficticios")
                                    color: win.softText
                                    font.pixelSize: 9
                                }
                            }
                            Rectangle {
                                Layout.preferredWidth: 7
                                Layout.preferredHeight: 7
                                radius: 4
                                color: win.green
                            }
                        }
                    }

                    RowLayout {
                        Layout.topMargin: 15
                        Layout.leftMargin: 3
                        spacing: 8
                        Rectangle {
                            Layout.preferredWidth: 25
                            Layout.preferredHeight: 25
                            radius: 13
                            color: win.line
                            Label {
                                anchors.centerIn: parent
                                text: "M"
                                color: theme.foreground
                                font.pixelSize: 10
                                font.bold: true
                            }
                        }
                        Label {
                            Layout.fillWidth: true
                            text: qsTr("Mi espacio")
                            color: win.softText
                            font.pixelSize: 11
                        }
                        Label { text: "···"; color: win.softText; font.pixelSize: 17 }
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                color: theme.background

                ColumnLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 36
                    anchors.rightMargin: 36
                    anchors.topMargin: 20
                    anchors.bottomMargin: 15
                    spacing: 0

                    RowLayout {
                        Layout.fillWidth: true
                        Label {
                            Layout.fillWidth: true
                            text: qsTr("VISTA DE DEMOSTRACIÓN")
                            color: win.softText
                            font.pixelSize: 10
                            font.letterSpacing: 1.35
                        }
                        Rectangle {
                            Layout.preferredWidth: 114
                            Layout.preferredHeight: 29
                            radius: 15
                            color: win.surface
                            border.color: win.line
                            border.width: 1
                            RowLayout {
                                anchors.centerIn: parent
                                spacing: 6
                                Rectangle {
                                    Layout.preferredWidth: 6
                                    Layout.preferredHeight: 6
                                    radius: 4
                                    color: win.green
                                }
                                Label {
                                    text: qsTr("DEMO · SIN CONEXIÓN")
                                    color: win.softText
                                    font.pixelSize: 10
                                }
                            }
                        }
                        Rectangle {
                            Layout.leftMargin: 10
                            Layout.preferredWidth: 31
                            Layout.preferredHeight: 31
                            radius: 17
                            color: win.surfaceRaised
                            Label {
                                anchors.centerIn: parent
                                text: "M"
                                color: theme.foreground
                                font.pixelSize: 11
                                font.bold: true
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: 20
                        spacing: 18
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            Label {
                                text: qsTr("Tu trabajo, en movimiento.")
                                color: theme.foreground
                                font.pixelSize: 29
                                font.weight: Font.DemiBold
                                font.letterSpacing: -0.7
                            }
                            Label {
                                text: qsTr("Un equipo pequeño. Muchas manos. Tú decides lo importante.")
                                color: win.softText
                                font.pixelSize: 12
                            }
                        }
                        Rectangle {
                            Layout.preferredWidth: 123
                            Layout.preferredHeight: 38
                            radius: 11
                            color: theme.accent
                            RowLayout {
                                anchors.centerIn: parent
                                spacing: 7
                                Label { text: "+"; color: theme.accentForeground; font.pixelSize: 18 }
                                Label {
                                    text: qsTr("Nuevo agente")
                                    color: theme.accentForeground
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                }
                            }
                            MouseArea {
                                anchors.fill: parent
                                onClicked: backend.notify(qsTr("Pronto podrás crear agentes aquí."))
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 94
                        Layout.topMargin: 18
                        radius: 17
                        color: win.surface
                        border.color: win.line
                        border.width: 1
                        clip: true

                        Rectangle {
                            width: 260
                            height: 260
                            radius: 130
                            x: parent.width - 206
                            y: -138
                            color: theme.accent
                            opacity: 0.045
                        }
                        Rectangle {
                            width: 160
                            height: 160
                            radius: 80
                            x: parent.width - 156
                            y: -87
                            color: theme.accent
                            opacity: 0.05
                        }
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 21
                            anchors.rightMargin: 23
                            spacing: 19

                            Item {
                                Layout.preferredWidth: 58
                                Layout.preferredHeight: 58
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: 58
                                    height: 58
                                    radius: 29
                                    color: theme.accent
                                    opacity: 0.08
                                }
                                Rectangle {
                                    id: waveRing
                                    property real pulseScale: 0.84
                                    property real pulseOpacity: 0.42
                                    anchors.centerIn: parent
                                    width: 37
                                    height: 37
                                    radius: 20
                                    color: "transparent"
                                    border.width: 1
                                    border.color: theme.accent
                                    scale: pulseScale
                                    opacity: pulseOpacity
                                    SequentialAnimation {
                                        loops: Animation.Infinite
                                        ParallelAnimation {
                                            NumberAnimation { target: waveRing; property: "pulseScale"; from: 0.84; to: 1.32; duration: 1900; easing.type: Easing.OutCubic }
                                            NumberAnimation { target: waveRing; property: "pulseOpacity"; from: 0.55; to: 0.08; duration: 1900; easing.type: Easing.OutCubic }
                                        }
                                        ParallelAnimation {
                                            NumberAnimation { target: waveRing; property: "pulseScale"; from: 1.32; to: 0.84; duration: 1900; easing.type: Easing.InOutSine }
                                            NumberAnimation { target: waveRing; property: "pulseOpacity"; from: 0.08; to: 0.55; duration: 1900; easing.type: Easing.InOutSine }
                                        }
                                    }
                                }
                                Text {
                                    anchors.centerIn: parent
                                    text: "≈"
                                    color: theme.accent
                                    font.pixelSize: 28
                                    font.bold: true
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 5
                                Label {
                                    text: backend.working ? qsTr("El equipo está en ello") : qsTr("Todo sigue su curso")
                                    color: theme.foreground
                                    font.pixelSize: 16
                                    font.weight: Font.DemiBold
                                }
                                Label {
                                    Layout.fillWidth: true
                                    text: backend.notice.length > 0 ? backend.notice : qsTr("4 agentes activos · 2 tareas avanzan · 1 decisión espera")
                                    color: win.softText
                                    font.pixelSize: 11
                                    elide: Text.ElideRight
                                }
                            }
                            Rectangle {
                                Layout.preferredWidth: 111
                                Layout.preferredHeight: 36
                                radius: 10
                                color: backend.working ? win.surfaceRaised : theme.accent
                                Behavior on color { ColorAnimation { duration: 220 } }
                                Label {
                                    anchors.centerIn: parent
                                    text: backend.working ? qsTr("Pausar") : qsTr("Ver actividad")
                                    color: backend.working ? theme.foreground : theme.accentForeground
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                }
                                MouseArea {
                                    objectName: "startTaskButton"
                                    anchors.fill: parent
                                    onClicked: backend.startWork()
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.topMargin: 17
                        spacing: 18

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Layout.preferredWidth: 650
                            Layout.minimumWidth: 470
                            Layout.maximumWidth: 900
                            spacing: 12

                            RowLayout {
                                Layout.fillWidth: true
                                Label {
                                    Layout.fillWidth: true
                                    text: qsTr("Necesita tu decisión")
                                    color: theme.foreground
                                    font.pixelSize: 14
                                    font.weight: Font.DemiBold
                                }
                                Label {
                                    text: backend.pendingCount > 0 ? qsTr("1 pendiente") : qsTr("Al día")
                                    color: backend.pendingCount > 0 ? win.warm : win.green
                                    font.pixelSize: 10
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Layout.minimumHeight: 180
                                radius: 15
                                color: win.surface
                                border.color: win.line
                                border.width: 1
                                visible: backend.pendingCount > 0

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 14
                                    spacing: 8

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Rectangle {
                                            Layout.preferredWidth: 31
                                            Layout.preferredHeight: 31
                                            radius: 10
                                            color: win.warm
                                            opacity: 0.14
                                            Label {
                                                anchors.centerIn: parent
                                                text: "↗"
                                                color: win.warm
                                                font.pixelSize: 15
                                            }
                                        }
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Label {
                                                text: qsTr("Luna · Investigación")
                                                color: theme.foreground
                                                font.pixelSize: 11
                                                font.weight: Font.DemiBold
                                            }
                                            Label { text: qsTr("hace 4 min · necesita revisión"); color: win.softText; font.pixelSize: 9 }
                                        }
                                        Label { text: "•••"; color: win.softText; font.pixelSize: 14 }
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 1
                                        color: win.line
                                        opacity: 0.6
                                    }

                                    Label {
                                        Layout.fillWidth: true
                                        text: qsTr("Preparé el resumen del mercado.")
                                        color: theme.foreground
                                        font.pixelSize: 14
                                        font.weight: Font.DemiBold
                                        wrapMode: Text.Wrap
                                    }
                                    Label {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        text: qsTr("Encontré tres fuentes útiles y redacté un borrador. ¿Quieres que lo guarde en tus notas?")
                                        color: win.softText
                                        font.pixelSize: 11
                                        lineHeight: 1.25
                                        wrapMode: Text.Wrap
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Rectangle {
                                            Layout.preferredWidth: 92
                                            Layout.preferredHeight: 34
                                            radius: 9
                                            color: theme.accent
                                            Label {
                                                anchors.centerIn: parent
                                                text: qsTr("Guardar nota")
                                                color: theme.accentForeground
                                                font.pixelSize: 10
                                                font.weight: Font.DemiBold
                                            }
                                            MouseArea {
                                                objectName: "approveButton"
                                                anchors.fill: parent
                                                onClicked: backend.approve()
                                            }
                                        }
                                        Rectangle {
                                            Layout.preferredWidth: 82
                                            Layout.preferredHeight: 34
                                            radius: 9
                                            color: "transparent"
                                            border.color: win.line
                                            border.width: 1
                                            Label {
                                                anchors.centerIn: parent
                                                text: qsTr("Ahora no")
                                                color: win.softText
                                                font.pixelSize: 10
                                            }
                                            MouseArea {
                                                objectName: "dismissButton"
                                                anchors.fill: parent
                                                onClicked: backend.dismissApproval()
                                            }
                                        }
                                        Item { Layout.fillWidth: true }
                                        Label { text: qsTr("Ver fuentes  ↗"); color: theme.accent; font.pixelSize: 10 }
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Layout.minimumHeight: 180
                                radius: 15
                                color: win.surface
                                border.color: win.line
                                border.width: 1
                                visible: backend.pendingCount === 0
                                ColumnLayout {
                                    anchors.centerIn: parent
                                    spacing: 8
                                    Label { Layout.alignment: Qt.AlignHCenter; text: "✓"; color: win.green; font.pixelSize: 25 }
                                    Label {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: qsTr("No hay decisiones pendientes")
                                        color: theme.foreground
                                        font.pixelSize: 13
                                        font.weight: Font.DemiBold
                                    }
                                    Label {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: qsTr("Cuando algo necesite tu visto bueno, aparecerá aquí.")
                                        color: win.softText
                                        font.pixelSize: 10
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.topMargin: 4
                                Label {
                                    Layout.fillWidth: true
                                    text: qsTr("En marcha")
                                    color: theme.foreground
                                    font.pixelSize: 14
                                    font.weight: Font.DemiBold
                                }
                                Label { text: qsTr("Ver todo  →"); color: theme.accent; font.pixelSize: 10 }
                            }

                            Repeater {
                                model: [
                                    { glyph: "✳", name: qsTr("Nico"), job: qsTr("Ordenando tus notas"), pct: 0.68, tint: theme.accent },
                                    { glyph: "◌", name: qsTr("Ada"), job: qsTr("Revisando documentos"), pct: 0.37, tint: win.warm }
                                ]
                                delegate: Rectangle {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 49
                                    radius: 12
                                    color: win.surface
                                    border.color: win.line
                                    border.width: 1
                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 12
                                        anchors.rightMargin: 14
                                        spacing: 10
                                        Rectangle {
                                            Layout.preferredWidth: 30
                                            Layout.preferredHeight: 30
                                            radius: 10
                                            color: modelData.tint
                                            opacity: 0.15
                                            Label {
                                                anchors.centerIn: parent
                                                text: modelData.glyph
                                                color: modelData.tint
                                                font.pixelSize: 14
                                            }
                                        }
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 4
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { text: modelData.name; color: theme.foreground; font.pixelSize: 10; font.weight: Font.DemiBold }
                                                Label { Layout.fillWidth: true; text: modelData.job; color: win.softText; font.pixelSize: 10; elide: Text.ElideRight }
                                                Label { text: Math.round(modelData.pct * 100) + "%"; color: win.softText; font.pixelSize: 9 }
                                            }
                                            Rectangle {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: 3
                                                radius: 2
                                                color: win.line
                                                Rectangle {
                                                    width: parent.width * modelData.pct
                                                    height: parent.height
                                                    radius: 2
                                                    color: modelData.tint
                                                    Behavior on width { NumberAnimation { duration: 700; easing.type: Easing.OutCubic } }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        ColumnLayout {
                            Layout.preferredWidth: 270
                            Layout.minimumWidth: 250
                            Layout.maximumWidth: 300
                            Layout.fillHeight: true
                            spacing: 12

                            RowLayout {
                                Layout.fillWidth: true
                                Label {
                                    Layout.fillWidth: true
                                    text: qsTr("Tu equipo")
                                    color: theme.foreground
                                    font.pixelSize: 14
                                    font.weight: Font.DemiBold
                                }
                                Label { text: qsTr("4 agentes"); color: win.softText; font.pixelSize: 10 }
                            }
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 165
                                radius: 15
                                color: win.surface
                                border.color: win.line
                                border.width: 1

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 14
                                    spacing: 3
                                    Repeater {
                                        model: [
                                            { glyph: "✳", name: qsTr("Luna"), role: qsTr("Investigación"), status: qsTr("espera tu respuesta"), color: win.warm },
                                            { glyph: "◌", name: qsTr("Nico"), role: qsTr("Organización"), status: qsTr("trabajando"), color: win.green },
                                            { glyph: "⌘", name: qsTr("Ada"), role: qsTr("Documentos"), status: qsTr("trabajando"), color: win.green },
                                            { glyph: "✧", name: qsTr("Sol"), role: qsTr("Escritura"), status: qsTr("disponible"), color: win.softText }
                                        ]
                                        delegate: RowLayout {
                                            required property var modelData
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 33
                                            spacing: 9
                                            Rectangle {
                                                Layout.preferredWidth: 27
                                                Layout.preferredHeight: 27
                                                radius: 10
                                                color: modelData.color
                                                opacity: 0.13
                                                Label {
                                                    anchors.centerIn: parent
                                                    text: modelData.glyph
                                                    color: modelData.color
                                                    font.pixelSize: 12
                                                }
                                            }
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 1
                                                RowLayout {
                                                    spacing: 5
                                                    Label { text: modelData.name; color: theme.foreground; font.pixelSize: 10; font.weight: Font.DemiBold }
                                                    Label { text: modelData.role; color: win.softText; font.pixelSize: 9 }
                                                }
                                                Label { text: modelData.status; color: modelData.color; font.pixelSize: 9 }
                                            }
                                            Rectangle {
                                                Layout.preferredWidth: 6
                                                Layout.preferredHeight: 6
                                                radius: 3
                                                color: modelData.color
                                            }
                                        }
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.topMargin: 8
                                Label {
                                    Layout.fillWidth: true
                                    text: qsTr("Pulso del Brain")
                                    color: theme.foreground
                                    font.pixelSize: 14
                                    font.weight: Font.DemiBold
                                }
                                Label { text: qsTr("ACTUALIZADO"); color: win.softText; font.pixelSize: 8; font.letterSpacing: 0.8 }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 100
                                radius: 15
                                color: win.surface
                                border.color: win.line
                                border.width: 1

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 14
                                    spacing: 9
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 9
                                        Rectangle {
                                            Layout.preferredWidth: 28
                                            Layout.preferredHeight: 28
                                            radius: 9
                                            color: theme.accent
                                            opacity: 0.14
                                            Label {
                                                anchors.centerIn: parent
                                                text: "◈"
                                                color: theme.accent
                                                font.pixelSize: 13
                                            }
                                        }
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Label { text: qsTr("Conocimiento compartido"); color: theme.foreground; font.pixelSize: 10; font.weight: Font.DemiBold }
                                            Label { text: qsTr("12 fuentes · 38 recuerdos"); color: win.softText; font.pixelSize: 9 }
                                        }
                                    }
                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 1
                                        color: win.line
                                    }
                                    Label {
                                        Layout.fillWidth: true
                                        text: qsTr("Último: preferencias del proyecto Norte")
                                        color: win.softText
                                        font.pixelSize: 9
                                        elide: Text.ElideRight
                                    }
                                }
                            }

                            Item { Layout.fillHeight: true }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 54
                        Layout.topMargin: 10
                        radius: 15
                        color: win.surface
                        border.color: backend.composerFocused ? theme.accent : win.line
                        border.width: backend.composerFocused ? 2 : 1
                        Behavior on border.color { ColorAnimation { duration: 150 } }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 17
                            anchors.rightMargin: 11
                            spacing: 10
                            Label {
                                text: "✳"
                                color: theme.accent
                                font.pixelSize: 16
                            }
                            TextField {
                                id: composer
                                objectName: "composer"
                                Layout.fillWidth: true
                                placeholderText: qsTr("Pídele algo a Marea o a tu equipo…")
                                color: theme.foreground
                                font.pixelSize: 12
                                background: Item {}
                                onActiveFocusChanged: backend.composerFocused = activeFocus
                                onAccepted: {
                                    backend.sendMessage(text)
                                    text = ""
                                    focus = false
                                }
                            }
                            Label {
                                text: "↵"
                                color: win.softText
                                font.pixelSize: 14
                            }
                            Rectangle {
                                Layout.preferredWidth: 36
                                Layout.preferredHeight: 36
                                radius: 11
                                color: theme.accent
                                Label {
                                    anchors.centerIn: parent
                                    text: "↑"
                                    color: theme.accentForeground
                                    font.pixelSize: 18
                                    font.weight: Font.DemiBold
                                }
                                MouseArea {
                                    objectName: "sendButton"
                                    anchors.fill: parent
                                    onClicked: {
                                        backend.sendMessage(composer.text)
                                        composer.text = ""
                                        composer.focus = false
                                    }
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: 5
                        Label {
                            Layout.fillWidth: true
                            text: qsTr("Los agentes trabajan con permisos limitados. Las acciones importantes esperan tu aprobación.")
                            color: win.softText
                            font.pixelSize: 9
                        }
                        Label { text: qsTr("Ctrl + ↵ para iniciar · ? atajos"); color: win.softText; font.pixelSize: 9 }
                    }
                }
            }
        }
    }

    Popup {
        id: shortcuts
        objectName: "help"
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        padding: 22
        background: Rectangle {
            color: win.surface
            border.color: win.line
            radius: theme.radius
        }
        ColumnLayout {
            spacing: 11
            Label { text: qsTr("Atajos"); color: theme.foreground; font.pixelSize: 17; font.weight: Font.DemiBold }
            Repeater {
                model: [
                    { keys: "Ctrl + ↵", action: qsTr("Iniciar o pausar una tarea") },
                    { keys: "?", action: qsTr("Mostrar estos atajos") },
                    { keys: "Q", action: qsTr("Salir") }
                ]
                delegate: RowLayout {
                    required property var modelData
                    spacing: 22
                    Label { Layout.preferredWidth: 75; text: modelData.keys; color: theme.accent; font.pixelSize: 11; font.bold: true }
                    Label { text: modelData.action; color: theme.foreground; font.pixelSize: 11 }
                }
            }
        }
    }
}
