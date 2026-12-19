import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Flickable {
    id: page
    required property var win
    readonly property bool inputFocused: calIcsInput.activeFocus || calUrlInput.activeFocus || calUserInput.activeFocus || calPassInput.activeFocus
                                        || conVcfInput.activeFocus || conUrlInput.activeFocus || conUserInput.activeFocus || conPassInput.activeFocus
                                        || photoFoldersInput.activeFocus

    readonly property var conn: backend.connectors || ({})
    readonly property var calCfg: conn.calendar || ({ enabled: false, icsPaths: [], caldavUrl: "", username: "", hasPassword: false, lastSyncAt: "", status: "idle", error: "", events: [] })
    readonly property var conCfg: conn.contacts || ({ enabled: false, vcfPaths: [], carddavUrl: "", username: "", hasPassword: false, lastSyncAt: "", status: "idle", error: "", items: [] })
    readonly property var phoCfg: conn.photos || ({ enabled: false, folders: [], lastSyncAt: "", count: 0, items: [] })
    readonly property var ctxCfg: conn.context || ({ indexCodexSessions: false, codexDir: "" })

    property bool calEnabled: Boolean(calCfg.enabled)
    property bool conEnabled: Boolean(conCfg.enabled)
    property bool phoEnabled: Boolean(phoCfg.enabled)

    Connections {
        target: backend
        function onStateChanged() {
            calEnabled = Boolean((backend.connectors.calendar || ({})).enabled)
            conEnabled = Boolean((backend.connectors.contacts || ({})).enabled)
            phoEnabled = Boolean((backend.connectors.photos || ({})).enabled)
        }
    }

    contentHeight: connCol.implicitHeight
    contentWidth: width
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    ColumnLayout {
        id: connCol
        width: parent.width
        spacing: 12

        // Resumen Unificado de Servicios (Motores AI + Ecosistema + Sincronización)
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: unifiedSrvCol.implicitHeight + 24
            radius: 16
            color: page.win.surface
            border.color: page.win.line
            ColumnLayout {
                id: unifiedSrvCol
                anchors.fill: parent
                anchors.margins: 14
                spacing: 8
                RowLayout {
                    Layout.fillWidth: true
                    Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: qsTr("Motores AI y servicios activos"); color: theme.foreground; font.bold: true; font.pixelSize: 13 }
                    MareaButton { text: qsTr("Gestionar en Kurove AI →"); onClicked: page.win.navigate("agents") }
                }
                Flow {
                    Layout.fillWidth: true
                    spacing: 8
                    Repeater {
                        model: backend.runtimes.runtimes || []
                        delegate: Rectangle {
                            required property var modelData
                            width: rtPillRow.implicitWidth + 18; height: 28; radius: 14
                            color: modelData.authorized ? Qt.rgba(page.win.green.r, page.win.green.g, page.win.green.b, 0.14) : page.win.surfaceRaised
                            border.color: modelData.authorized ? page.win.green : page.win.line
                            Row {
                                id: rtPillRow; anchors.centerIn: parent; spacing: 6
                                Rectangle { width: 7; height: 7; radius: 4; anchors.verticalCenter: parent.verticalCenter; color: modelData.authorized ? page.win.green : (modelData.installed ? page.win.warm : page.win.softText) }
                                Label { textFormat: Text.PlainText; text: String(modelData.name || ""); color: theme.foreground; font.pixelSize: 10; font.bold: true }
                            }
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (modelData.ready) backend.setRuntimeAuthorized(String(modelData.id || ""), !Boolean(modelData.authorized))
                                    else page.win.navigate("agents")
                                }
                            }
                        }
                    }
                }
            }
        }

        // Ecosistema y arquitectura adaptativa (Omarchy | Apple | Google)
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: ecoCol.implicitHeight + 24
            radius: 14
            color: page.win.surface
            border.color: page.win.line
            ColumnLayout {
                id: ecoCol
                anchors.fill: parent
                anchors.margins: 12
                spacing: 8
                GridLayout {
                    Layout.fillWidth: true
                    columns: page.win.wideLayout ? 2 : 1
                    columnSpacing: 10
                    rowSpacing: 8
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Label {
                            textFormat: Text.PlainText
                            text: qsTr("Ecosistema activo")
                            color: theme.foreground
                            font.bold: true
                            font.pixelSize: 13
                        }
                        Label {
                            textFormat: Text.PlainText
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            text: qsTr("Adapta el perfil de sincronización abierta para Omarchy Linux, Apple (iCloud CalDAV/CardDAV, fotos JPEG) o Google (exports ICS/vCard y datos locales). Sin cuentas ni nubes ocultas.")
                            color: page.win.softText
                            font.pixelSize: 11
                        }
                    }
                    Flow {
                        spacing: 6
                        Repeater {
                            model: [
                                { id: "omarchy", label: qsTr("Omarchy") },
                                { id: "apple", label: qsTr("Apple") },
                                { id: "google", label: qsTr("Google") }
                            ]
                            delegate: MareaButton {
                                required property var modelData
                                objectName: "ecoBtn-" + modelData.id
                                text: modelData.label
                                highlighted: backend.activeEcosystem === modelData.id
                                onClicked: backend.setEcosystem(modelData.id)
                            }
                        }
                    }
                }
            }
        }

        // Calendario (.ics + CalDAV opt-in)
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: calCol.implicitHeight + 24
            radius: 14
            color: page.win.surface
            border.color: calCfg.enabled ? theme.accent : page.win.line
            ColumnLayout {
                id: calCol
                anchors.fill: parent
                anchors.margins: 12
                spacing: 8
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Label { textFormat: Text.PlainText; text: qsTr("Calendario (.ics local y CalDAV)"); color: theme.foreground; font.bold: true; font.pixelSize: 13 }
                        Label {
                            textFormat: Text.PlainText
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            text: qsTr("%1 eventos indexados · Estado: %2").arg((calCfg.events || []).length).arg(calCfg.lastSyncAt ? String(calCfg.lastSyncAt).slice(0, 16) : qsTr("sin sincronizar"))
                            color: calCfg.error ? page.win.red : page.win.softText
                            font.pixelSize: 10
                        }
                    }
                    MareaButton {
                        text: page.calEnabled ? qsTr("Activo") : qsTr("Activar")
                        highlighted: page.calEnabled
                        onClicked: page.calEnabled = !page.calEnabled
                    }
                }
                Label {
                    visible: Boolean(calCfg.error)
                    textFormat: Text.PlainText
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    text: String(calCfg.error || "")
                    color: page.win.red
                    font.pixelSize: 10
                }
                MareaField {
                    id: calIcsInput
                    Layout.fillWidth: true
                    text: (calCfg.icsPaths || []).join("\n")
                    placeholderText: qsTr("Rutas .ics locales (una por línea, ej. ~/Descargas/calendario.ics)")
                }
                GridLayout {
                    Layout.fillWidth: true
                    columns: page.win.wideLayout ? 3 : 1
                    columnSpacing: 8
                    rowSpacing: 8
                    MareaField { id: calUrlInput; Layout.fillWidth: true; text: String(calCfg.caldavUrl || ""); placeholderText: qsTr("URL CalDAV HTTPS (ej. https://caldav.icloud.com/...)") }
                    MareaField { id: calUserInput; Layout.fillWidth: true; text: String(calCfg.username || ""); placeholderText: qsTr("Usuario CalDAV (opcional)") }
                    MareaField { id: calPassInput; Layout.fillWidth: true; echoMode: TextInput.Password; placeholderText: calCfg.hasPassword ? qsTr("Contraseña guardada (dejar vacío para conservar)") : qsTr("Contraseña o app password") }
                }
                Flow {
                    spacing: 8
                    MareaButton {
                        objectName: "saveCalendarBtn"
                        text: qsTr("Guardar calendario")
                        onClicked: backend.configureCalendar(page.calEnabled, calIcsInput.text, calUrlInput.text, calUserInput.text, calPassInput.text)
                    }
                    MareaButton {
                        objectName: "syncCalendarBtn"
                        primary: true
                        text: qsTr("Sincronizar ahora")
                        onClicked: {
                            backend.configureCalendar(page.calEnabled, calIcsInput.text, calUrlInput.text, calUserInput.text, calPassInput.text)
                            backend.syncCalendar()
                        }
                    }
                }
            }
        }

        // Contactos (.vcf + CardDAV opt-in)
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: conCol.implicitHeight + 24
            radius: 14
            color: page.win.surface
            border.color: conCfg.enabled ? theme.accent : page.win.line
            ColumnLayout {
                id: conCol
                anchors.fill: parent
                anchors.margins: 12
                spacing: 8
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Label { textFormat: Text.PlainText; text: qsTr("Contactos (.vcf vCard y CardDAV)"); color: theme.foreground; font.bold: true; font.pixelSize: 13 }
                        Label {
                            textFormat: Text.PlainText
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            text: qsTr("%1 contactos en índice FTS5 para preguntas directas.").arg((conCfg.items || []).length)
                            color: conCfg.error ? page.win.red : page.win.softText
                            font.pixelSize: 10
                        }
                    }
                    MareaButton {
                        text: page.conEnabled ? qsTr("Activo") : qsTr("Activar")
                        highlighted: page.conEnabled
                        onClicked: page.conEnabled = !page.conEnabled
                    }
                }
                MareaField {
                    id: conVcfInput
                    Layout.fillWidth: true
                    text: (conCfg.vcfPaths || []).join("\n")
                    placeholderText: qsTr("Rutas .vcf locales (ej. ~/Descargas/contactos.vcf)")
                }
                GridLayout {
                    Layout.fillWidth: true
                    columns: page.win.wideLayout ? 3 : 1
                    columnSpacing: 8
                    rowSpacing: 8
                    MareaField { id: conUrlInput; Layout.fillWidth: true; text: String(conCfg.carddavUrl || ""); placeholderText: qsTr("URL CardDAV HTTPS (opcional)") }
                    MareaField { id: conUserInput; Layout.fillWidth: true; text: String(conCfg.username || ""); placeholderText: qsTr("Usuario CardDAV") }
                    MareaField { id: conPassInput; Layout.fillWidth: true; echoMode: TextInput.Password; placeholderText: conCfg.hasPassword ? qsTr("Contraseña guardada") : qsTr("App password") }
                }
                Flow {
                    spacing: 8
                    MareaButton {
                        objectName: "saveContactsBtn"
                        text: qsTr("Guardar contactos")
                        onClicked: backend.configureContacts(page.conEnabled, conVcfInput.text, conUrlInput.text, conUserInput.text, conPassInput.text)
                    }
                    MareaButton {
                        objectName: "syncContactsBtn"
                        primary: true
                        text: qsTr("Sincronizar ahora")
                        onClicked: {
                            backend.configureContacts(page.conEnabled, conVcfInput.text, conUrlInput.text, conUserInput.text, conPassInput.text)
                            backend.syncContacts()
                        }
                    }
                }
            }
        }

        // Fotos locales (EXIF por referencia)
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: phoCol.implicitHeight + 24
            radius: 14
            color: page.win.surface
            border.color: phoCfg.enabled ? theme.accent : page.win.line
            ColumnLayout {
                id: phoCol
                anchors.fill: parent
                anchors.margins: 12
                spacing: 8
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Label { textFormat: Text.PlainText; text: qsTr("Fotos (metadatos EXIF por referencia)"); color: theme.foreground; font.bold: true; font.pixelSize: 13 }
                        Label {
                            textFormat: Text.PlainText
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            text: qsTr("%1 fotos indexadas por fecha, cámara y GPS sin copiar imágenes.").arg(phoCfg.count || (phoCfg.items || []).length || 0)
                            color: page.win.softText
                            font.pixelSize: 10
                        }
                    }
                    MareaButton {
                        text: page.phoEnabled ? qsTr("Activo") : qsTr("Activar")
                        highlighted: page.phoEnabled
                        onClicked: page.phoEnabled = !page.phoEnabled
                    }
                }
                MareaField {
                    id: photoFoldersInput
                    Layout.fillWidth: true
                    text: (phoCfg.folders || []).join("\n")
                    placeholderText: qsTr("Carpetas de fotos autorizadas (ej. ~/Imágenes)")
                }
                MareaButton {
                    objectName: "scanPhotosBtn"
                    primary: true
                    text: qsTr("Guardar y escanear EXIF")
                    onClicked: backend.configurePhotos(page.phoEnabled, photoFoldersInput.text)
                }
                Repeater {
                    model: (phoCfg.items || []).slice(0, 6)
                    delegate: Rectangle {
                        required property var modelData
                        Layout.fillWidth: true
                        height: 36
                        radius: 8
                        color: page.win.surfaceRaised
                        border.color: page.win.line
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 8
                            spacing: 8
                            Label {
                                textFormat: Text.PlainText
                                Layout.fillWidth: true
                                text: String(modelData.name || "") + " · " + String(modelData.takenAt || "") + (modelData.camera ? (" · " + String(modelData.camera)) : "")
                                color: theme.foreground
                                font.pixelSize: 11
                                elide: Text.ElideRight
                            }
                            MareaButton {
                                text: qsTr("+ Bandeja")
                                onClicked: backend.addTrayFile(String(modelData.path || ""))
                            }
                        }
                    }
                }
            }
        }

        // Respaldos Incrementales (Delta Backups locales verificados SHA-256)
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: bkCol.implicitHeight + 24
            radius: 14
            color: page.win.surface
            border.color: page.win.line
            ColumnLayout {
                id: bkCol
                anchors.fill: parent
                anchors.margins: 12
                spacing: 8
                GridLayout {
                    Layout.fillWidth: true
                    columns: page.win.wideLayout ? 2 : 1
                    columnSpacing: 10
                    rowSpacing: 8
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Label { textFormat: Text.PlainText; text: qsTr("Respaldos incrementales (Delta Backup)"); color: theme.foreground; font.bold: true; font.pixelSize: 13 }
                        Label {
                            textFormat: Text.PlainText; Layout.fillWidth: true; wrapMode: Text.Wrap
                            text: (backend.backups && backend.backups.lastBackupAt)
                                ? qsTr("Último respaldo incremental: %1").arg(String(backend.backups.lastBackupAt))
                                : qsTr("Exporta únicamente archivos modificados desde el último snapshot (SHA-256) para sincronizar entre dispositivos.")
                            color: page.win.softText; font.pixelSize: 10
                        }
                    }
                    MareaButton {
                        objectName: "exportDeltaBackupBtn"
                        primary: true
                        text: qsTr("Crear respaldo delta ahora")
                        onClicked: backend.exportDeltaBackup("")
                    }
                }
                Repeater {
                    model: ((backend.backups && backend.backups.history) ? backend.backups.history : []).slice(0, 3)
                    delegate: RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: String(modelData.path || ""); color: theme.foreground; font.pixelSize: 10; elide: Text.ElideMiddle }
                        Label { textFormat: Text.PlainText; text: qsTr("%1 copiado(s) · %2 sin cambios").arg(Number(modelData.copied || 0)).arg(Number(modelData.unchanged || 0)); color: page.win.softText; font.pixelSize: 10 }
                    }
                }
            }
        }

        // Privacidad y publicación limpia en GitHub
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: privGeoCol.implicitHeight + 22
            radius: 14
            color: page.win.surfaceRaised
            border.color: page.win.line
            ColumnLayout {
                id: privGeoCol
                anchors.fill: parent
                anchors.margins: 12
                spacing: 6
                Label { textFormat: Text.PlainText; text: qsTr("Privacidad y repositorio limpio"); color: theme.foreground; font.bold: true; font.pixelSize: 12 }
                Label {
                    textFormat: Text.PlainText
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    text: qsTr("Tus conversaciones se guardan en %1 y las credenciales de conectores viven aisladas en ~/.local/share/marea/ con permisos 0600, fuera del repositorio de código.").arg(backend.conversationsDir || "~/.local/share/marea/conversations")
                    color: page.win.softText
                    font.pixelSize: 11
                }
            }
        }
    }
}
