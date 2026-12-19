import QtQuick
import QtQuick.Controls.Basic as Controls
import QtQuick.Layouts

Rectangle {
  id: shelf
  required property var trayItems
  required property color ink
  required property color muted
  required property color rim
  required property color cardFill
  required property color buttonFill
  required property color hoverFill
  required property color selectedFill
  required property color accentInk
  required property int radiusPx
  property bool transparentShell: false
  property bool dropActive: dropTarget.containsDrag
  property int _activeDragCount: 0
  property bool draggingOut: _activeDragCount > 0
  property string activeCategory: ""
  property string _bounceCategory: ""
  property int _prevCount: 0
  property var quickLookItem: null
  readonly property bool folderDrawerOpen: shelf.trayItems.length > 0 && shelf.activeCategory !== ""

  signal filesDropped(var urls)
  signal pickFileRequested()
  signal pasteClipboardRequested()
  signal attachItemRequested(var item)
  signal askWithItemRequested(var item)
  signal copyItemRequested(var item)
  signal removeItemRequested(string trayId)
  signal removeBatchRequested(var trayIds)
  signal clearRequested()

  function _srgb(c) {
    return c <= 0.03928 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4)
  }

  function _lum(col) {
    return 0.2126 * _srgb(col.r) + 0.7152 * _srgb(col.g) + 0.0722 * _srgb(col.b)
  }

  function _contrast(a, b) {
    const la = _lum(a)
    const lb = _lum(b)
    return (Math.max(la, lb) + 0.05) / (Math.min(la, lb) + 0.05)
  }

  function _bestBw(bg) {
    const dark = Qt.rgba(0.063, 0.071, 0.078, 1)
    const light = Qt.rgba(0.969, 0.973, 0.980, 1)
    return _contrast(bg, dark) >= _contrast(bg, light) ? dark : light
  }

  function _bestOn(bg, pref1, pref2) {
    if (_contrast(pref1, bg) >= 4.5) return pref1
    if (_contrast(pref2, bg) >= 4.5) return pref2
    return _bestBw(bg)
  }

  readonly property color onSelectedInk: _bestOn(selectedFill, accentInk, ink)

  function toFileUri(rawPath) {
    const p = String(rawPath || "")
    if (!p) return ""
    if (p.indexOf("file://") === 0) return p
    return "file://" + p.split("/").map(seg => encodeURIComponent(seg)).join("/").replace(/^\/+/, "/")
  }

  function categoryForItem(it) {
    if (!it) return "docs"
    if (it.kind === "snippet") return "snippets"
    const name = String(it.name || it.path || "").toLowerCase()
    const dot = name.lastIndexOf(".")
    const ext = dot !== -1 ? name.slice(dot + 1) : ""
    if (["png", "jpg", "jpeg", "webp", "gif", "svg", "heic", "heif", "bmp", "avif", "tiff", "ico"].indexOf(ext) !== -1)
      return "images"
    if (["mp3", "flac", "wav", "ogg", "m4a", "aac", "opus", "wma", "aiff"].indexOf(ext) !== -1)
      return "music"
    if (["mp4", "mkv", "webm", "mov", "avi", "m4v", "flv", "wmv"].indexOf(ext) !== -1)
      return "videos"
    return "docs"
  }

  readonly property var categoryCatalog: [
    { key: "docs", label: "Documentos", shortTag: "DOCS", glyph: "󰈙", tint: Qt.rgba(0.22, 0.45, 0.98, 1), glow: Qt.rgba(0.18, 0.36, 0.92, 1) },
    { key: "images", label: "Imágenes", shortTag: "IMÁGENES", glyph: "󰋩", tint: Qt.rgba(0.16, 0.76, 0.68, 1), glow: Qt.rgba(0.10, 0.56, 0.54, 1) },
    { key: "music", label: "Música", shortTag: "MÚSICA", glyph: "󰎈", tint: Qt.rgba(0.68, 0.36, 0.96, 1), glow: Qt.rgba(0.48, 0.24, 0.85, 1) },
    { key: "videos", label: "Vídeos", shortTag: "VÍDEOS", glyph: "󰕧", tint: Qt.rgba(0.95, 0.48, 0.22, 1), glow: Qt.rgba(0.86, 0.32, 0.14, 1) },
    { key: "snippets", label: "Recortes", shortTag: "RECORTES", glyph: "󰅍", tint: accentInk, glow: accentInk }
  ]

  function categoryMeta(key) {
    for (let i = 0; i < categoryCatalog.length; i++)
      if (categoryCatalog[i].key === key) return categoryCatalog[i]
    return categoryCatalog[0]
  }

  function itemsInCategory(key) {
    const out = []
    const src = shelf.trayItems || []
    for (let i = 0; i < src.length; i++) {
      if (key === "all" || categoryForItem(src[i]) === key) out.push(src[i])
    }
    return out
  }

  readonly property var populatedCategories: {
    const out = []
    for (let i = 0; i < categoryCatalog.length; i++) {
      const cat = categoryCatalog[i]
      const list = itemsInCategory(cat.key)
      if (list.length > 0)
        out.push({ key: cat.key, label: cat.label, shortTag: cat.shortTag, glyph: cat.glyph, tint: cat.tint, glow: cat.glow, items: list })
    }
    return out
  }

  readonly property var drawerItems: {
    if ((shelf.trayItems || []).length === 0) return []
    if (shelf.activeCategory === "" || shelf.activeCategory === "all") return shelf.trayItems
    const sub = itemsInCategory(shelf.activeCategory)
    return sub.length > 0 ? sub : shelf.trayItems
  }

  onTrayItemsChanged: {
    const list = shelf.trayItems || []
    if (shelf.quickLookItem) {
      const qid = String(shelf.quickLookItem.id || "")
      let stillExists = false
      for (let i = 0; i < list.length; i++) if (String(list[i]?.id || "") === qid) stillExists = true
      if (!stillExists) shelf.quickLookItem = null
    }
    if (list.length === 0) {
      activeCategory = ""
      _bounceCategory = ""
      _prevCount = 0
      return
    }
    if (list.length > _prevCount && list[0]) {
      const cat = categoryForItem(list[0])
      activeCategory = cat
      _bounceCategory = cat
      bounceResetTimer.restart()
    } else if (activeCategory !== "" && itemsInCategory(activeCategory).length === 0) {
      activeCategory = categoryForItem(list[0])
    } else if (activeCategory === "") {
      activeCategory = categoryForItem(list[0])
    }
    _prevCount = list.length
  }

  Timer {
    id: bounceResetTimer
    interval: 820
    repeat: false
    onTriggered: shelf._bounceCategory = ""
  }

  implicitHeight: shelfCol.implicitHeight + 16
  radius: radiusPx
  color: dropActive ? selectedFill : (transparentShell ? "transparent" : cardFill)
  border.color: dropActive ? accentInk : (transparentShell ? "transparent" : rim)
  border.width: dropActive ? 2 : (transparentShell ? 0 : 1)
  Behavior on border.color { ColorAnimation { duration: 150 } }

  DropArea {
    id: dropTarget
    anchors.fill: parent
    onEntered: drag => {
      if (drag.source && (drag.source.mareaTraySource === true || drag.source.mareaTrayFolderSource === true)) {
        drag.accepted = false
        return
      }
      drag.accepted = true
    }
    onDropped: drop => {
      if (drop.source && (drop.source.mareaTraySource === true || drop.source.mareaTrayFolderSource === true)) return
      if (drop.hasUrls && drop.urls.length > 0) {
        shelf.filesDropped(drop.urls)
        drop.acceptProposedAction()
      } else if (drop.hasText && drop.text.trim() !== "") {
        shelf.filesDropped(["text:" + drop.text])
        drop.acceptProposedAction()
      }
    }
  }

  ColumnLayout {
    id: shelfCol
    anchors.fill: parent
    anchors.margins: 10
    spacing: 8

    // Header Row: Title + Quick Actions
    GridLayout {
      Layout.fillWidth: true
      columns: shelf.width < 440 ? 1 : 2
      columnSpacing: 8
      rowSpacing: 6

      RowLayout {
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        spacing: 8
        Text {
          textFormat: Text.PlainText
          text: "Carpetas Tray"
          color: shelf.ink
          font.bold: true
          font.pixelSize: 12
        }
        Text {
          Layout.fillWidth: true
          Layout.minimumWidth: 0
          textFormat: Text.PlainText
          text: shelf.dropActive
            ? "Suelta para guardar en su carpeta"
            : (shelf.trayItems.length === 0
              ? "Documentos · Imágenes · Música · Vídeos"
              : shelf.trayItems.length + " guardado(s) · al pegarlo en tu PC se limpia")
          color: shelf.dropActive ? shelf.onSelectedInk : shelf.muted
          font.pixelSize: 10
          wrapMode: shelf.width < 440 ? Text.WordWrap : Text.NoWrap
          elide: shelf.width < 440 ? Text.ElideNone : Text.ElideRight
        }
      }

      Flow {
        id: trayActionsFlow
        Layout.fillWidth: shelf.width < 440
        Layout.alignment: shelf.width < 440 ? Qt.AlignLeft : Qt.AlignRight
        Layout.minimumWidth: shelf.width >= 440
          ? Math.ceil(addFileBtn.implicitWidth + pasteBtn.implicitWidth + (clearBtn.visible ? clearBtn.implicitWidth + spacing : 0) + spacing) + 2
          : 0
        spacing: 5
        Controls.Button {
          id: addFileBtn
          objectName: "trayAddFileBtn"
          activeFocusOnTab: true
          hoverEnabled: true
          padding: 4
          leftPadding: 8
          rightPadding: 8
          Accessible.role: Accessible.Button
          Accessible.name: "Añadir archivo a la bandeja"
          onClicked: shelf.pickFileRequested()
          Keys.onReturnPressed: event => { event.accepted = true; shelf.pickFileRequested() }
          Keys.onSpacePressed: event => { event.accepted = true; shelf.pickFileRequested() }
          contentItem: Text {
            textFormat: Text.PlainText
            text: "+ Archivo"
            color: shelf.ink
            font.pixelSize: 10
          }
          background: Rectangle {
            radius: shelf.radiusPx > 0 ? height / 2 : 0
            color: (addFileBtn.hovered || addFileBtn.visualFocus || addFileBtn.activeFocus) ? shelf.hoverFill : shelf.buttonFill
            border.width: (addFileBtn.visualFocus || addFileBtn.activeFocus) ? 2 : 0
            border.color: (addFileBtn.visualFocus || addFileBtn.activeFocus) ? shelf.accentInk : "transparent"
          }
        }
        Controls.Button {
          id: pasteBtn
          objectName: "trayPasteBtn"
          activeFocusOnTab: true
          hoverEnabled: true
          padding: 4
          leftPadding: 8
          rightPadding: 8
          Accessible.role: Accessible.Button
          Accessible.name: "Pegar del portapapeles"
          onClicked: shelf.pasteClipboardRequested()
          Keys.onReturnPressed: event => { event.accepted = true; shelf.pasteClipboardRequested() }
          Keys.onSpacePressed: event => { event.accepted = true; shelf.pasteClipboardRequested() }
          contentItem: Text {
            textFormat: Text.PlainText
            text: "Pegar"
            color: shelf.ink
            font.pixelSize: 10
          }
          background: Rectangle {
            radius: shelf.radiusPx > 0 ? height / 2 : 0
            color: (pasteBtn.hovered || pasteBtn.visualFocus || pasteBtn.activeFocus) ? shelf.hoverFill : shelf.buttonFill
            border.width: (pasteBtn.visualFocus || pasteBtn.activeFocus) ? 2 : 0
            border.color: (pasteBtn.visualFocus || pasteBtn.activeFocus) ? shelf.accentInk : "transparent"
          }
        }
        Controls.Button {
          id: clearBtn
          objectName: "trayClearBtn"
          visible: shelf.trayItems.length > 0
          activeFocusOnTab: true
          hoverEnabled: true
          padding: 4
          leftPadding: 7
          rightPadding: 7
          Accessible.role: Accessible.Button
          Accessible.name: "Limpiar bandeja"
          onClicked: shelf.clearRequested()
          Keys.onReturnPressed: event => { event.accepted = true; shelf.clearRequested() }
          Keys.onSpacePressed: event => { event.accepted = true; shelf.clearRequested() }
          contentItem: Text {
            textFormat: Text.PlainText
            text: "Limpiar"
            color: (clearBtn.visualFocus || clearBtn.activeFocus) ? shelf.ink : shelf.muted
            font.pixelSize: 10
          }
          background: Rectangle {
            radius: shelf.radiusPx > 0 ? height / 2 : 0
            color: (clearBtn.hovered || clearBtn.visualFocus || clearBtn.activeFocus) ? shelf.hoverFill : "transparent"
            border.width: (clearBtn.visualFocus || clearBtn.activeFocus) ? 2 : 0
            border.color: (clearBtn.visualFocus || clearBtn.activeFocus) ? shelf.accentInk : "transparent"
          }
        }
      }
    }

    // Shared Kiln Frosted Glass Folder Visual (Back tab plate + fanned artwork sheets + translucent glass pocket)
    Component {
      id: kilnFolderVisual
      Item {
        id: kf
        property var catMeta: ({ shortTag: "DOCS", key: "docs", tint: Qt.rgba(0.22, 0.45, 0.98, 1), glow: Qt.rgba(0.18, 0.36, 0.92, 1) })
        property var itemsList: []
        property bool isOpen: false
        property bool bouncing: false
        property bool dropLit: false

        // 1. Continuous curved back folder silhouette with stepped left ear tab
        Canvas {
          anchors.fill: parent
          onWidthChanged: requestPaint()
          onHeightChanged: requestPaint()
          onPaint: {
            const ctx = getContext("2d")
            const w = width
            const h = height
            ctx.clearRect(0, 0, w, h)
            const r = 10
            const tabW = Math.round(w * 0.40)
            const tabH = 10
            ctx.beginPath()
            ctx.moveTo(0, r)
            ctx.quadraticCurveTo(0, 0, r, 0)
            ctx.lineTo(tabW - 6, 0)
            ctx.quadraticCurveTo(tabW + 2, 0, tabW + 8, tabH)
            ctx.lineTo(w - r, tabH)
            ctx.quadraticCurveTo(w, tabH, w, tabH + r)
            ctx.lineTo(w, h - r)
            ctx.quadraticCurveTo(w, h, w - r, h)
            ctx.lineTo(r, h)
            ctx.quadraticCurveTo(0, h, 0, h - r)
            ctx.closePath()
            ctx.fillStyle = "rgba(14, 16, 20, 0.96)"
            ctx.fill()
            ctx.strokeStyle = "rgba(255, 255, 255, 0.12)"
            ctx.lineWidth = 1
            ctx.stroke()
          }
        }

        // Subtle inner color glow bleeding from pocket interior
        Rectangle {
          anchors.horizontalCenter: parent.horizontalCenter
          anchors.bottom: parent.bottom
          anchors.bottomMargin: 10
          width: parent.width * 0.86
          height: parent.height * 0.48
          radius: 10
          color: kf.catMeta.tint
          opacity: (kf.isOpen || kf.bouncing || kf.dropLit) ? 0.34 : (kf.itemsList.length > 0 ? 0.22 : 0.12)
          Behavior on opacity { NumberAnimation { duration: 180 } }
        }

        // 2. Layered fanned artwork/document preview sheets peeking behind frosted glass
        Repeater {
          model: Math.max(2, Math.min(3, kf.itemsList.length > 0 ? kf.itemsList.length : 2))
          delegate: Item {
            id: sheetItem
            required property int index
            readonly property int sheetCount: Math.max(2, Math.min(3, kf.itemsList.length > 0 ? kf.itemsList.length : 2))
            readonly property bool isFrontSheet: index === sheetCount - 1
            readonly property real baseAngle: (index - (sheetCount - 1) / 2) * 5.0
            readonly property real openAngle: (index - (sheetCount - 1) / 2) * 9.5
            readonly property real spreadX: (index - (sheetCount - 1) / 2) * 7
            z: 2 + index
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: (kf.bouncing ? 5 : (kf.isOpen || kf.dropLit ? 7 : 12)) + (sheetCount - 1 - index) * 2
            width: Math.max(66, parent.width - 18 - (sheetCount - 1 - index) * 6)
            height: Math.round(parent.height * 0.54)
            rotation: (kf.isOpen || kf.bouncing || kf.dropLit) ? openAngle * 0.72 : baseAngle * 0.45
            transform: Translate {
              x: (kf.isOpen || kf.bouncing) ? spreadX * 0.72 : (index - 1) * 2
              y: kf.bouncing ? -4 : (kf.isOpen ? -3 : 0)
              Behavior on x { NumberAnimation { duration: 240; easing.type: Easing.OutBack } }
              Behavior on y { NumberAnimation { duration: 240; easing.type: Easing.OutBack } }
            }
            Behavior on rotation { NumberAnimation { duration: 240; easing.type: Easing.OutBack } }
            Behavior on anchors.topMargin { NumberAnimation { duration: 220; easing.type: Easing.OutBack } }

            Rectangle {
              anchors.fill: parent
              radius: 7
              border.color: Qt.rgba(1, 1, 1, sheetItem.isFrontSheet ? 0.34 : 0.16)
              border.width: 1
              gradient: Gradient {
                GradientStop {
                  position: 0.0
                  color: sheetItem.isFrontSheet
                    ? kf.catMeta.tint
                    : Qt.rgba(0.16, 0.18, 0.24, 0.96)
                }
                GradientStop {
                  position: 1.0
                  color: sheetItem.isFrontSheet
                    ? kf.catMeta.glow
                    : Qt.rgba(0.09, 0.10, 0.14, 0.98)
                }
              }
              clip: true

              // Rich category artwork / miniature skeleton inside front sheet
              Canvas {
                anchors.fill: parent
                visible: sheetItem.isFrontSheet
                property string catKey: String(kf.catMeta.key || "docs")
                onCatKeyChanged: requestPaint()
                onWidthChanged: requestPaint()
                onPaint: {
                  const ctx = getContext("2d")
                  const w = width, h = height
                  ctx.clearRect(0, 0, w, h)
                  if (catKey === "docs") {
                    ctx.fillStyle = "rgba(255,255,255,0.24)"
                    ctx.fillRect(8, 8, w * 0.42, 4)
                    ctx.fillStyle = "rgba(255,255,255,0.16)"
                    ctx.fillRect(8, 15, w * 0.68, 3)
                    ctx.fillRect(8, 21, w * 0.54, 3)
                  } else if (catKey === "images") {
                    ctx.fillStyle = "rgba(255,255,255,0.22)"
                    ctx.beginPath()
                    ctx.moveTo(0, h * 0.72)
                    ctx.bezierCurveTo(w * 0.28, h * 0.18, w * 0.65, h * 0.92, w, h * 0.35)
                    ctx.lineTo(w, h)
                    ctx.lineTo(0, h)
                    ctx.closePath()
                    ctx.fill()
                    ctx.beginPath()
                    ctx.arc(w * 0.78, h * 0.32, 5, 0, Math.PI * 2, false)
                    ctx.fill()
                  } else if (catKey === "music") {
                    ctx.strokeStyle = "rgba(255,255,255,0.34)"
                    ctx.lineWidth = 2
                    for (let bx = 10; bx < w - 10; bx += 6) {
                      const bh = 6 + ((bx * 7) % 14)
                      ctx.beginPath()
                      ctx.moveTo(bx, h * 0.65 - bh * 0.5)
                      ctx.lineTo(bx, h * 0.65 + bh * 0.5)
                      ctx.stroke()
                    }
                  } else if (catKey === "videos") {
                    ctx.fillStyle = "rgba(255,255,255,0.28)"
                    ctx.beginPath()
                    ctx.moveTo(w * 0.44, h * 0.25)
                    ctx.lineTo(w * 0.60, h * 0.45)
                    ctx.lineTo(w * 0.44, h * 0.65)
                    ctx.closePath()
                    ctx.fill()
                  } else {
                    ctx.fillStyle = "rgba(255,255,255,0.20)"
                    ctx.fillRect(8, 8, w * 0.55, 3)
                    ctx.fillRect(8, 14, w * 0.40, 3)
                  }
                }
              }

              // Real file name badge peeking at top edge when populated
              Text {
                visible: kf.itemsList.length > 0 && sheetItem.index < kf.itemsList.length
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.margins: 4
                textFormat: Text.PlainText
                text: String(kf.itemsList[Math.min(kf.itemsList.length - 1 - sheetItem.index, kf.itemsList.length - 1)]?.name || "")
                color: "#ffffff"
                font.pixelSize: 7
                font.bold: true
                elide: Text.ElideRight
              }
            }
          }
        }

        // 3. Front Translucent Frosted-Glass Flap (colors shimmer right through the frosted edge)
        Rectangle {
          z: 9
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          height: kf.isOpen ? Math.round(parent.height * 0.57) : Math.round(parent.height * 0.62)
          radius: 10
          border.color: kf.isOpen ? Qt.rgba(1, 1, 1, 0.36) : Qt.rgba(1, 1, 1, 0.20)
          border.width: 1
          Behavior on height { NumberAnimation { duration: 200; easing.type: Easing.OutBack } }
          gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(kf.catMeta.tint.r, kf.catMeta.tint.g, kf.catMeta.tint.b, kf.isOpen ? 0.30 : 0.22) }
            GradientStop { position: 0.45; color: Qt.rgba(0.14, 0.16, 0.20, 0.60) }
            GradientStop { position: 1.0; color: Qt.rgba(0.06, 0.07, 0.09, 0.86) }
          }

          // Top bright glass specular rim
          Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: 4
            anchors.rightMargin: 4
            height: 1
            gradient: Gradient {
              orientation: Gradient.Horizontal
              GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.08) }
              GradientStop { position: 0.5; color: Qt.rgba(1, 1, 1, 0.46) }
              GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.08) }
            }
          }

          Text {
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            anchors.leftMargin: 9
            anchors.bottomMargin: 6
            textFormat: Text.PlainText
            text: String(kf.catMeta.shortTag || "DOCS")
            font.pixelSize: 8
            font.bold: true
            font.letterSpacing: 0.9
            color: Qt.rgba(0.96, 0.97, 0.99, 0.92)
          }

          Rectangle {
            visible: kf.itemsList.length > 0
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.rightMargin: 7
            anchors.bottomMargin: 5
            width: Math.max(16, kfCountLbl.implicitWidth + 8)
            height: 15
            radius: 7
            color: Qt.rgba(1, 1, 1, 0.18)
            Text {
              id: kfCountLbl
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: String(kf.itemsList.length)
              font.pixelSize: 8
              font.bold: true
              color: "#ffffff"
            }
          }
        }
      }
    }

    // Empty State: Kiln-style Frosted Glass Category Pockets (4 types ready for drop)
    GridLayout {
      visible: shelf.trayItems.length === 0
      Layout.fillWidth: true
      columns: shelf.width < 460 ? 2 : 4
      columnSpacing: 10
      rowSpacing: 10

      Repeater {
        model: shelf.categoryCatalog.slice(0, 4)
        delegate: Rectangle {
          id: emptyPocketTile
          required property var modelData
          Layout.fillWidth: true
          implicitHeight: shelf.width > 700 ? 144 : 114
          radius: shelf.radiusPx > 0 ? 16 : 0
          color: shelf.dropActive ? Qt.rgba(modelData.tint.r, modelData.tint.g, modelData.tint.b, 0.14) : shelf.buttonFill
          border.color: shelf.dropActive ? modelData.tint : shelf.rim
          border.width: 1
          scale: shelf.dropActive ? 1.02 : 1.0
          Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutBack } }

          Loader {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: 10
            width: Math.min(parent.width - 14, shelf.width > 700 ? 156 : 116)
            height: shelf.width > 700 ? 88 : 64
            sourceComponent: kilnFolderVisual
            onLoaded: {
              item.catMeta = Qt.binding(() => emptyPocketTile.modelData)
              item.itemsList = []
              item.isOpen = Qt.binding(() => emptyHover.hovered || shelf.dropActive)
              item.dropLit = Qt.binding(() => shelf.dropActive)
            }
          }
          HoverHandler { id: emptyHover }

          Column {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.leftMargin: 12
            anchors.rightMargin: 10
            anchors.bottomMargin: 8
            spacing: 1
            Text {
              textFormat: Text.PlainText
              text: modelData.label
              color: shelf.ink
              font.bold: true
              font.pixelSize: 10
            }
            Text {
              textFormat: Text.PlainText
              text: "0 archivos · soltar aquí"
              color: shelf.muted
              font.pixelSize: 9
            }
          }
        }
      }
    }

    // Populated State: Frosted Glass Animated Folders (Hover/Click unfolds & fans papers; Drag-Out removes on paste)
    GridLayout {
      visible: shelf.trayItems.length > 0
      Layout.fillWidth: true
      columns: shelf.width < 460 ? 2 : Math.max(2, Math.min(4, shelf.populatedCategories.length + (shelf.populatedCategories.length > 1 ? 1 : 0)))
      columnSpacing: 10
      rowSpacing: 10

      Repeater {
        model: shelf.populatedCategories
        delegate: Item {
          id: catFolderCard
          required property var modelData
          required property int index
          objectName: index === 0 ? "trayFolderCard" : ("trayFolderCard_" + modelData.key)
          readonly property bool isOpen: shelf.activeCategory === modelData.key || folderHover.hovered
          readonly property bool bouncing: shelf._bounceCategory === modelData.key
          readonly property var catItems: modelData.items || []
          Layout.fillWidth: true
          Layout.minimumWidth: 118
          implicitHeight: shelf.width > 700 ? 144 : 120

          readonly property bool mareaTrayFolderSource: true
          Drag.active: catDragHandler.active
          Drag.dragType: Drag.Automatic
          Drag.supportedActions: Qt.CopyAction | Qt.MoveAction
          Drag.proposedAction: Qt.CopyAction
          Drag.hotSpot: Qt.point(width / 2, height / 2)
          Drag.mimeData: {
            const m = {}
            const uris = []
            const texts = []
            for (let i = 0; i < catItems.length; i++) {
              const it = catItems[i]
              if (it?.path) uris.push(shelf.toFileUri(it.path))
              const val = it?.kind === "snippet"
                ? String(it.preview || it.path || it.name || "")
                : String(it.path || it.preview || it.name || "")
              if (val) texts.push(val)
            }
            if (uris.length > 0) m["text/uri-list"] = uris.join("\r\n") + "\r\n"
            m["text/plain"] = texts.join("\n")
            return m
          }
          Drag.onDragFinished: dropAction => {
            if (dropAction !== Qt.IgnoreAction) {
              const ids = []
              for (let i = 0; i < catItems.length; i++)
                if (catItems[i]?.id) ids.push(String(catItems[i].id))
              if (ids.length > 0) shelf.removeBatchRequested(ids)
            }
          }

          HoverHandler {
            id: folderHover
            onHoveredChanged: {
              if (hovered) shelf.activeCategory = catFolderCard.modelData.key
            }
          }

          TapHandler {
            onTapped: {
              shelf.activeCategory = (shelf.activeCategory === catFolderCard.modelData.key ? "" : catFolderCard.modelData.key)
            }
          }

          DragHandler {
            id: catDragHandler
            target: null
            dragThreshold: 5
            acceptedButtons: Qt.LeftButton
            grabPermissions: PointerHandler.CanTakeOverFromAnything
            property bool counted: false
            onActiveChanged: {
              if (active && !counted) {
                counted = true
                shelf._activeDragCount++
              } else if (!active && counted) {
                counted = false
                shelf._activeDragCount = Math.max(0, shelf._activeDragCount - 1)
              }
            }
            Component.onDestruction: {
              if (counted) {
                counted = false
                shelf._activeDragCount = Math.max(0, shelf._activeDragCount - 1)
              }
            }
          }

          // Kiln-style dark cradle card
          Rectangle {
            anchors.fill: parent
            radius: shelf.radiusPx > 0 ? 16 : 0
            color: catDragHandler.active ? shelf.selectedFill : (catFolderCard.isOpen ? shelf.hoverFill : shelf.buttonFill)
            border.color: (catDragHandler.active || catFolderCard.isOpen) ? catFolderCard.modelData.tint : shelf.rim
            border.width: (catDragHandler.active || catFolderCard.isOpen) ? 1.5 : 1
            scale: catFolderCard.bouncing ? 1.03 : 1.0
            Behavior on scale { NumberAnimation { duration: 240; easing.type: Easing.OutBack } }
            Behavior on border.color { ColorAnimation { duration: 160 } }

            Loader {
              anchors.horizontalCenter: parent.horizontalCenter
              anchors.top: parent.top
              anchors.topMargin: 10
              width: Math.min(parent.width - 14, shelf.width > 700 ? 156 : 116)
              height: shelf.width > 700 ? 88 : 68
              sourceComponent: kilnFolderVisual
              onLoaded: {
                item.catMeta = Qt.binding(() => catFolderCard.modelData)
                item.itemsList = Qt.binding(() => catFolderCard.catItems)
                item.isOpen = Qt.binding(() => catFolderCard.isOpen)
                item.bouncing = Qt.binding(() => catFolderCard.bouncing)
              }
            }

            // Bottom folder caption inside cradle (Kiln style: clean title + file count)
            Column {
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.bottom: parent.bottom
              anchors.leftMargin: 12
              anchors.rightMargin: 10
              anchors.bottomMargin: 8
              spacing: 1
              Text {
                textFormat: Text.PlainText
                text: catFolderCard.modelData.label
                color: shelf.ink
                font.bold: true
                font.pixelSize: 10
              }
              Text {
                textFormat: Text.PlainText
                text: catFolderCard.catItems.length + (catFolderCard.catItems.length === 1 ? " archivo" : " archivos")
                color: shelf.muted
                font.pixelSize: 9
              }
            }
          }
        }
      }

      // Whole-Tray Batch Carrier (visible when >= 2 categories — layered Kiln stack instead of gear icon)
      Item {
        id: trayFolderDragCarrier
        objectName: "trayFolderDragCarrier"
        visible: shelf.populatedCategories.length > 1
        Layout.fillWidth: true
        Layout.minimumWidth: 108
        implicitHeight: shelf.width > 700 ? 144 : 120

        readonly property bool mareaTrayFolderSource: true
        Drag.active: allDragHandler.active
        Drag.dragType: Drag.Automatic
        Drag.supportedActions: Qt.CopyAction | Qt.MoveAction
        Drag.proposedAction: Qt.CopyAction
        Drag.hotSpot: Qt.point(width / 2, height / 2)
        Drag.mimeData: {
          const m = {}
          const uris = []
          const texts = []
          const list = shelf.trayItems || []
          for (let i = 0; i < list.length; i++) {
            const it = list[i]
            if (it?.path) uris.push(shelf.toFileUri(it.path))
            const val = it?.kind === "snippet"
              ? String(it.preview || it.path || it.name || "")
              : String(it.path || it.preview || it.name || "")
            if (val) texts.push(val)
          }
          if (uris.length > 0) m["text/uri-list"] = uris.join("\r\n") + "\r\n"
          m["text/plain"] = texts.join("\n")
          return m
        }
        Drag.onDragFinished: dropAction => {
          if (dropAction !== Qt.IgnoreAction) {
            const ids = []
            const list = shelf.trayItems || []
            for (let i = 0; i < list.length; i++)
              if (list[i]?.id) ids.push(String(list[i].id))
            if (ids.length > 0) shelf.removeBatchRequested(ids)
          }
        }

        DragHandler {
          id: allDragHandler
          target: null
          dragThreshold: 5
          acceptedButtons: Qt.LeftButton
          grabPermissions: PointerHandler.CanTakeOverFromAnything
          property bool counted: false
          onActiveChanged: {
            if (active && !counted) {
              counted = true
              shelf._activeDragCount++
            } else if (!active && counted) {
              counted = false
              shelf._activeDragCount = Math.max(0, shelf._activeDragCount - 1)
            }
          }
          Component.onDestruction: {
            if (counted) {
              counted = false
              shelf._activeDragCount = Math.max(0, shelf._activeDragCount - 1)
            }
          }
        }

        Rectangle {
          anchors.fill: parent
          radius: shelf.radiusPx > 0 ? 16 : 0
          color: shelf.activeCategory === "all" ? shelf.hoverFill : shelf.buttonFill
          border.color: (allDragHandler.active || shelf.activeCategory === "all") ? shelf.accentInk : shelf.rim
          border.width: 1
          TapHandler { onTapped: shelf.activeCategory = "all" }

          // Layered mini Kiln frosted stack visual
          Item {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: 12
            width: Math.min(parent.width - 24, 118)
            height: 62
            Rectangle {
              anchors.horizontalCenter: parent.horizontalCenter
              anchors.top: parent.top
              width: parent.width - 22; height: 28; radius: 7
              color: Qt.rgba(0.22, 0.45, 0.98, 0.55); border.color: Qt.rgba(1, 1, 1, 0.25)
            }
            Rectangle {
              anchors.horizontalCenter: parent.horizontalCenter
              anchors.top: parent.top; anchors.topMargin: 8
              width: parent.width - 10; height: 32; radius: 8
              color: Qt.rgba(0.16, 0.76, 0.68, 0.65); border.color: Qt.rgba(1, 1, 1, 0.30)
            }
            Rectangle {
              anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
              height: 40; radius: 10
              border.color: Qt.rgba(1, 1, 1, 0.26); border.width: 1
              gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(shelf.accentInk.r, shelf.accentInk.g, shelf.accentInk.b, 0.28) }
                GradientStop { position: 0.5; color: Qt.rgba(0.12, 0.14, 0.18, 0.74) }
                GradientStop { position: 1.0; color: Qt.rgba(0.06, 0.07, 0.09, 0.92) }
              }
              Text {
                anchors.left: parent.left; anchors.bottom: parent.bottom
                anchors.leftMargin: 8; anchors.bottomMargin: 6
                textFormat: Text.PlainText
                text: "LOTE"
                font.pixelSize: 8; font.bold: true; font.letterSpacing: 0.8
                color: "#ffffff"
              }
            }
          }

          Column {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.leftMargin: 12
            anchors.rightMargin: 10
            anchors.bottomMargin: 8
            spacing: 1
            Text {
              textFormat: Text.PlainText
              text: "Todo (" + shelf.trayItems.length + ")"
              font.pixelSize: 10
              font.bold: true
              color: shelf.ink
            }
            Text {
              textFormat: Text.PlainText
              text: "Arrastrar lote entero"
              font.pixelSize: 9
              color: shelf.muted
            }
          }
        }
      }
    }

    // Hidden carrier fallback when only 1 category is populated
    Item {
      objectName: "trayFolderDragCarrier"
      visible: shelf.trayItems.length > 0 && shelf.populatedCategories.length <= 1
      Layout.preferredWidth: 1
      Layout.preferredHeight: 1
      readonly property bool mareaTrayFolderSource: true
      Drag.dragType: Drag.Automatic
      Drag.supportedActions: Qt.CopyAction
      Drag.mimeData: {
        const m = {}
        const uris = []
        const texts = []
        const list = shelf.trayItems || []
        for (let i = 0; i < list.length; i++) {
          const it = list[i]
          if (it?.path) uris.push(shelf.toFileUri(it.path))
          const val = it?.kind === "snippet"
            ? String(it.preview || it.path || it.name || "")
            : String(it.path || it.preview || it.name || "")
          if (val) texts.push(val)
        }
        if (uris.length > 0) m["text/uri-list"] = uris.join("\r\n") + "\r\n"
        m["text/plain"] = texts.join("\n")
        return m
      }
      Drag.onDragFinished: dropAction => {
        if (dropAction !== Qt.IgnoreAction) {
          const ids = []
          const list = shelf.trayItems || []
          for (let i = 0; i < list.length; i++)
            if (list[i]?.id) ids.push(String(list[i].id))
          if (ids.length > 0) shelf.removeBatchRequested(ids)
        }
      }
    }

    // Expanded Folder Drawer: Inspect, Copy & Drag-Out (Auto-removes item once accepted on PC)
    Rectangle {
      id: folderDrawer
      objectName: "trayFolderDrawer"
      visible: shelf.drawerItems.length > 0
      Layout.fillWidth: true
      implicitHeight: drawerCol.implicitHeight + 14
      radius: shelf.radiusPx > 0 ? 11 : 0
      color: shelf.buttonFill
      border.color: shelf.rim
      border.width: 1

      ColumnLayout {
        id: drawerCol
        anchors.fill: parent
        anchors.margins: 7
        spacing: 6

        RowLayout {
          Layout.fillWidth: true
          spacing: 6
          Text {
            textFormat: Text.PlainText
            text: shelf.activeCategory === "all" || shelf.activeCategory === ""
              ? "Todos los archivos (" + shelf.drawerItems.length + ")"
              : (shelf.categoryMeta(shelf.activeCategory).label + " (" + shelf.drawerItems.length + ")")
            color: shelf.ink
            font.bold: true
            font.pixelSize: 10
          }
          Text {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: "· Arrastra hacia tu PC (desaparece aquí al pegarlo) o usa Copiar"
            color: shelf.muted
            font.pixelSize: 9
            elide: Text.ElideRight
          }
        }

        Flow {
          Layout.fillWidth: true
          spacing: 6
          Repeater {
            model: shelf.drawerItems.slice(0, 10)
            delegate: Rectangle {
              id: chipCard
              required property var modelData
              required property int index
              readonly property real chipMaxW: Math.min(340, Math.max(210, drawerCol.width))
              readonly property var catInfo: shelf.categoryMeta(shelf.categoryForItem(modelData))
              width: Math.min(chipMaxW, chipRow.implicitWidth + 14)
              implicitHeight: chipRow.implicitHeight + 10
              radius: shelf.radiusPx > 0 ? 8 : 0
              color: shelf.cardFill
              border.color: chipDragHandler.active ? shelf.accentInk : shelf.rim
              border.width: chipDragHandler.active ? 2 : 1

              readonly property bool mareaTraySource: true
              Drag.active: chipDragHandler.active
              Drag.dragType: Drag.Automatic
              Drag.supportedActions: Qt.CopyAction | Qt.MoveAction
              Drag.proposedAction: Qt.CopyAction
              Drag.hotSpot: Qt.point(width / 2, height / 2)
              Drag.mimeData: {
                const m = {}
                if (chipCard.modelData.path)
                  m["text/uri-list"] = shelf.toFileUri(chipCard.modelData.path) + "\r\n"
                m["text/plain"] = chipCard.modelData.kind === "snippet"
                  ? String(chipCard.modelData.preview || chipCard.modelData.path || chipCard.modelData.name || "")
                  : String(chipCard.modelData.path || chipCard.modelData.preview || chipCard.modelData.name || "")
                return m
              }
              Drag.onDragFinished: dropAction => {
                if (dropAction !== Qt.IgnoreAction && chipCard.modelData?.id) {
                  shelf.removeItemRequested(String(chipCard.modelData.id))
                }
              }

              RowLayout {
                id: chipRow
                anchors.fill: parent
                anchors.margins: 5
                spacing: 5
                Item {
                  Layout.fillWidth: true
                  Layout.minimumWidth: 74
                  implicitHeight: chipTextCol.implicitHeight
                  DragHandler {
                    id: chipDragHandler
                    target: null
                    dragThreshold: 4
                    acceptedButtons: Qt.LeftButton
                    grabPermissions: PointerHandler.CanTakeOverFromAnything
                    property bool counted: false
                    onActiveChanged: {
                      if (active && !counted) {
                        counted = true
                        shelf._activeDragCount++
                      } else if (!active && counted) {
                        counted = false
                        shelf._activeDragCount = Math.max(0, shelf._activeDragCount - 1)
                      }
                    }
                    Component.onDestruction: {
                      if (counted) {
                        counted = false
                        shelf._activeDragCount = Math.max(0, shelf._activeDragCount - 1)
                      }
                    }
                  }
                  RowLayout {
                    id: chipTextCol
                    anchors.fill: parent
                    spacing: 5
                    Text {
                      textFormat: Text.PlainText
                      text: "󰇝 " + chipCard.catInfo.glyph
                      font.family: "JetBrainsMono Nerd Font"
                      font.pixelSize: 10
                      color: chipCard.catInfo.tint
                    }
                    ColumnLayout {
                      Layout.fillWidth: true
                      spacing: 0
                      Text {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: String(chipCard.modelData.name || "")
                        color: shelf.ink
                        font.bold: true
                        font.pixelSize: 10
                        elide: Text.ElideMiddle
                      }
                      Text {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: chipCard.modelData.kind === "snippet"
                          ? "Recorte UTF-8"
                          : (chipCard.catInfo.label + " · arrastra hacia fuera")
                        color: shelf.muted
                        font.pixelSize: 9
                        elide: Text.ElideRight
                      }
                    }
                  }
                }
                Controls.Button {
                  id: quickLookChipBtn
                  objectName: "trayQuickLookBtn_" + chipCard.index
                  activeFocusOnTab: true
                  hoverEnabled: true
                  padding: 3
                  leftPadding: 5
                  rightPadding: 5
                  Accessible.role: Accessible.Button
                  Accessible.name: "Vista rápida de " + String(chipCard.modelData.name || "elemento")
                  onClicked: shelf.quickLookItem = (shelf.quickLookItem && String(shelf.quickLookItem.id || "") === String(chipCard.modelData.id || "")) ? null : chipCard.modelData
                  Keys.onReturnPressed: event => { event.accepted = true; shelf.quickLookItem = chipCard.modelData }
                  Keys.onSpacePressed: event => { event.accepted = true; shelf.quickLookItem = chipCard.modelData }
                  contentItem: Text { textFormat: Text.PlainText; text: "Ver"; color: shelf.ink; font.pixelSize: 10 }
                  background: Rectangle {
                    radius: shelf.radiusPx > 0 ? 5 : 0
                    color: (quickLookChipBtn.hovered || quickLookChipBtn.visualFocus || quickLookChipBtn.activeFocus) ? shelf.hoverFill : shelf.buttonFill
                    border.width: (quickLookChipBtn.visualFocus || quickLookChipBtn.activeFocus) ? 2 : 0
                    border.color: (quickLookChipBtn.visualFocus || quickLookChipBtn.activeFocus) ? shelf.accentInk : "transparent"
                  }
                }
                Controls.Button {
                  id: copyChipBtn
                  objectName: "trayCopyBtn_" + chipCard.index
                  activeFocusOnTab: true
                  hoverEnabled: true
                  padding: 3
                  leftPadding: 5
                  rightPadding: 5
                  Accessible.role: Accessible.Button
                  Accessible.name: "Copiar " + String(chipCard.modelData.name || "elemento")
                  onClicked: shelf.copyItemRequested(chipCard.modelData)
                  Keys.onReturnPressed: event => { event.accepted = true; shelf.copyItemRequested(chipCard.modelData) }
                  Keys.onSpacePressed: event => { event.accepted = true; shelf.copyItemRequested(chipCard.modelData) }
                  contentItem: Text { textFormat: Text.PlainText; text: "Copiar"; color: shelf.ink; font.pixelSize: 10 }
                  background: Rectangle {
                    radius: shelf.radiusPx > 0 ? 5 : 0
                    color: (copyChipBtn.hovered || copyChipBtn.visualFocus || copyChipBtn.activeFocus) ? shelf.hoverFill : shelf.buttonFill
                    border.width: (copyChipBtn.visualFocus || copyChipBtn.activeFocus) ? 2 : 0
                    border.color: (copyChipBtn.visualFocus || copyChipBtn.activeFocus) ? shelf.accentInk : "transparent"
                  }
                }
                Controls.Button {
                  id: askChipBtn
                  objectName: "trayAskBtn_" + chipCard.index
                  visible: Boolean(chipCard.modelData.isText)
                  activeFocusOnTab: true
                  hoverEnabled: true
                  padding: 3
                  leftPadding: 5
                  rightPadding: 5
                  Accessible.role: Accessible.Button
                  Accessible.name: "Consultar AI sobre " + String(chipCard.modelData.name || "elemento")
                  onClicked: shelf.askWithItemRequested(chipCard.modelData)
                  Keys.onReturnPressed: event => { event.accepted = true; shelf.askWithItemRequested(chipCard.modelData) }
                  Keys.onSpacePressed: event => { event.accepted = true; shelf.askWithItemRequested(chipCard.modelData) }
                  contentItem: Text { textFormat: Text.PlainText; text: "AI"; color: shelf.accentInk; font.bold: true; font.pixelSize: 10 }
                  background: Rectangle {
                    radius: shelf.radiusPx > 0 ? 5 : 0
                    color: (askChipBtn.hovered || askChipBtn.visualFocus || askChipBtn.activeFocus) ? shelf.hoverFill : shelf.buttonFill
                    border.width: (askChipBtn.visualFocus || askChipBtn.activeFocus) ? 2 : 0
                    border.color: (askChipBtn.visualFocus || askChipBtn.activeFocus) ? shelf.accentInk : "transparent"
                  }
                }
                Controls.Button {
                  id: attachChipBtn
                  objectName: "trayAttachBtn_" + chipCard.index
                  visible: Boolean(chipCard.modelData.isText)
                  activeFocusOnTab: true
                  hoverEnabled: true
                  padding: 3
                  leftPadding: 5
                  rightPadding: 5
                  Accessible.role: Accessible.Button
                  Accessible.name: "Adjuntar " + String(chipCard.modelData.name || "elemento") + " a sesión"
                  onClicked: shelf.attachItemRequested(chipCard.modelData)
                  Keys.onReturnPressed: event => { event.accepted = true; shelf.attachItemRequested(chipCard.modelData) }
                  Keys.onSpacePressed: event => { event.accepted = true; shelf.attachItemRequested(chipCard.modelData) }
                  contentItem: Text { textFormat: Text.PlainText; text: "+"; color: shelf.ink; font.bold: true; font.pixelSize: 10 }
                  background: Rectangle {
                    radius: shelf.radiusPx > 0 ? 5 : 0
                    color: (attachChipBtn.hovered || attachChipBtn.visualFocus || attachChipBtn.activeFocus) ? shelf.hoverFill : shelf.buttonFill
                    border.width: (attachChipBtn.visualFocus || attachChipBtn.activeFocus) ? 2 : 0
                    border.color: (attachChipBtn.visualFocus || attachChipBtn.activeFocus) ? shelf.accentInk : "transparent"
                  }
                }
                Controls.Button {
                  id: removeChipBtn
                  objectName: "trayRemoveBtn_" + chipCard.index
                  activeFocusOnTab: true
                  hoverEnabled: true
                  padding: 3
                  leftPadding: 5
                  rightPadding: 5
                  Accessible.role: Accessible.Button
                  Accessible.name: "Quitar " + String(chipCard.modelData.name || "elemento")
                  onClicked: shelf.removeItemRequested(String(chipCard.modelData.id || ""))
                  Keys.onReturnPressed: event => { event.accepted = true; shelf.removeItemRequested(String(chipCard.modelData.id || "")) }
                  Keys.onSpacePressed: event => { event.accepted = true; shelf.removeItemRequested(String(chipCard.modelData.id || "")) }
                  contentItem: Text { textFormat: Text.PlainText; text: "×"; color: (removeChipBtn.visualFocus || removeChipBtn.activeFocus) ? shelf.ink : shelf.muted; font.pixelSize: 11 }
                  background: Rectangle {
                    radius: shelf.radiusPx > 0 ? 5 : 0
                    color: (removeChipBtn.hovered || removeChipBtn.visualFocus || removeChipBtn.activeFocus) ? shelf.hoverFill : "transparent"
                    border.width: (removeChipBtn.visualFocus || removeChipBtn.activeFocus) ? 2 : 0
                    border.color: (removeChipBtn.visualFocus || removeChipBtn.activeFocus) ? shelf.accentInk : "transparent"
                  }
                }
              }
            }
          }
        }

        // Inline Frosted Quick Look Card (image thumbnail / text preview / metadata)
        Rectangle {
          id: quickLookCard
          objectName: "trayQuickLookCard"
          visible: shelf.quickLookItem !== null
          Layout.fillWidth: true
          implicitHeight: qlCol.implicitHeight + 16
          radius: shelf.radiusPx > 0 ? 10 : 0
          color: shelf.cardFill
          border.color: shelf.accentInk
          border.width: 1

          readonly property string qlCat: shelf.quickLookItem ? shelf.categoryForItem(shelf.quickLookItem) : "docs"
          readonly property bool qlIsImage: qlCat === "images" && Boolean(shelf.quickLookItem?.path)

          ColumnLayout {
            id: qlCol
            anchors.fill: parent
            anchors.margins: 8
            spacing: 6

            RowLayout {
              Layout.fillWidth: true
              spacing: 8
              Text {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: "Quick Look · " + String(shelf.quickLookItem?.name || "")
                color: shelf.ink
                font.bold: true
                font.pixelSize: 11
                elide: Text.ElideMiddle
              }
              Controls.Button {
                padding: 3; leftPadding: 6; rightPadding: 6
                onClicked: shelf.copyItemRequested(shelf.quickLookItem)
                contentItem: Text { textFormat: Text.PlainText; text: "Copiar"; color: shelf.ink; font.pixelSize: 9 }
                background: Rectangle { radius: 5; color: shelf.buttonFill }
              }
              Controls.Button {
                padding: 3; leftPadding: 6; rightPadding: 6
                onClicked: shelf.quickLookItem = null
                contentItem: Text { textFormat: Text.PlainText; text: "Cerrar"; color: shelf.muted; font.pixelSize: 9 }
                background: Rectangle { radius: 5; color: "transparent" }
              }
            }

            Image {
              visible: quickLookCard.qlIsImage
              Layout.fillWidth: true
              Layout.preferredHeight: 110
              source: quickLookCard.qlIsImage ? shelf.toFileUri(shelf.quickLookItem.path) : ""
              fillMode: Image.PreserveAspectFit
              asynchronous: true
            }

            Rectangle {
              visible: !quickLookCard.qlIsImage
              Layout.fillWidth: true
              implicitHeight: qlPrevText.implicitHeight + 12
              radius: 7
              color: shelf.buttonFill
              Text {
                id: qlPrevText
                anchors.fill: parent
                anchors.margins: 6
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                maximumLineCount: 6
                elide: Text.ElideRight
                color: shelf.muted
                font.pixelSize: 10
                text: String(shelf.quickLookItem?.preview || shelf.quickLookItem?.path || "Archivo listo para arrastrar o abrir.")
              }
            }

            Text {
              visible: Boolean(shelf.quickLookItem?.path)
              Layout.fillWidth: true
              textFormat: Text.PlainText
              text: String(shelf.quickLookItem?.path || "")
              color: shelf.muted
              font.pixelSize: 9
              elide: Text.ElideMiddle
            }
          }
        }
      }
    }
  }
}
