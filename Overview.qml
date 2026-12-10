import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "WindowDeckModel.js" as Model

Item {
  id: root

  property var shell: null
  property var manifest: null
  property var service: null
  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  property bool opened: false

  property string filterText: ""
  property bool hasQuery: false
  property var filteredWorkspaces: []
  property var flatWindows: []
  property string selectedAddress: ""

  // Drag-and-drop state (coordinates in card space).
  property var dragWindow: null
  property real dragX: 0
  property real dragY: 0
  property string hoverDropKey: ""
  property var dropZones: ({})

  readonly property var activeService: root.service
    || (root.shell && typeof root.shell.serviceFor === "function" ? root.shell.serviceFor("com.codazzel.window-deck") : null)
  readonly property var snapshot: activeService && activeService.snapshot ? activeService.snapshot : ({
    activeWorkspaceId: 1,
    activeWorkspaceName: "1",
    activeAddress: "",
    nextWorkspaceId: 2,
    totalWindows: 0,
    offscreenCount: 0,
    scratchpadCount: 0,
    minimizedCount: 0,
    qconsoleCount: 0,
    hiddenCount: 0,
    monitors: [],
    workspaces: []
  })
  readonly property bool multiMonitor: (snapshot.monitors || []).length > 1

  // High-contrast launcher surface aligned with Omarchy's active theme.
  property color background: Qt.rgba(Commons.Color.background.r, Commons.Color.background.g, Commons.Color.background.b, 0.96)
  property color foreground: Commons.Color.menu.text
  property color border: Commons.Color.menu.border
  property var borderSpec: Border.surfaceSpec("menu", "border", border, Math.max(1, Style.space(2)))
  property color scrim: Qt.rgba(0, 0, 0, 0.56)
  property color selectedBackground: Util.alpha(Commons.Color.accent, 0.18)
  property color selectedText: Commons.Color.menu.selectedText
  property color accentColor: Commons.Color.accent
  property color urgentColor: Commons.Color.urgent
  property color warningColor: Commons.Color.warning
  property color mutedColor: Commons.Color.muted
  readonly property int cornerRadius: Style.cornerRadius
  property string fontFamily: Style.font.menuFamily

  Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  function open(payloadJson) {
    root.opened = true
    root.filterText = ""
    searchInput.text = ""
    root.dragWindow = null
    root.hoverDropKey = ""
    root.selectedAddress = ""
    root.rebuildFiltered()
    if (root.activeService && typeof root.activeService.refreshSnapshot === "function")
      root.activeService.refreshSnapshot(false, "")
    Qt.callLater(function() { searchInput.forceActiveFocus() })
  }

  function close() {
    root.dragWindow = null
    root.hoverDropKey = ""
    root.opened = false
  }

  function toggle() {
    if (root.opened) root.close()
    else root.open("{}")
  }

  function workspaceLabel(ws) {
    if (!ws) return ""
    if (ws.name === "special:minimized") return strings.t("workspace.minimized")
    if (ws.name === "special:scratchpad") return strings.t("workspace.scratchpad")
    if (ws.name === "special:qconsole") return strings.t("workspace.qconsole")
    if (ws.special) return ws.name.replace(/^special:/, "")
    return strings.t("workspace.normal").arg(Commons.I18n.formatNumber(ws.id > 0 ? ws.id : 0))
  }

  function iconForWindow(win) {
    if (!win) return ""
    var safeCls = Model.validIconName(win.appClass) || Model.validIconName(win.initialClass)
    var entry = safeCls ? DesktopEntries.heuristicLookup(safeCls) : null
    var candidates = []
    if (entry && entry.icon) {
      var entryIcon = String(entry.icon)
      if (Model.validIconName(entryIcon) || (entryIcon.charAt(0) === "/" && entryIcon.indexOf("..") < 0))
        candidates.push(entryIcon)
    }
    if (safeCls) {
      candidates.push(safeCls)
      candidates.push(safeCls.toLowerCase())
      if (safeCls.indexOf("chrome-") === 0) candidates.push("google-chrome")
      if (safeCls === "org.omarchy.agent" || safeCls === "org.omarchy.herdr" || safeCls === "org.omarchy.terminal")
        candidates.push("utilities-terminal")
    }
    if (root.shell && root.shell.appLibrary && typeof root.shell.appLibrary.iconSource === "function") {
      var resolved = Model.safeLocalImageUrl(root.shell.appLibrary.iconSource(candidates))
      if (resolved.length > 0) return resolved
    }
    for (var i = 0; i < candidates.length; i++) {
      var p = Model.safeLocalImageUrl(Quickshell.iconPath(candidates[i], true))
      if (p.length > 0) return p
    }
    return Model.safeLocalImageUrl(Quickshell.iconPath("application-x-executable", true))
  }

  function rebuildFiltered() {
    var result = Model.filterWorkspaces(root.snapshot, root.filterText, root.workspaceLabel)
    root.filteredWorkspaces = result.workspaces
    root.flatWindows = result.flatWindows
    root.hasQuery = result.hasQuery

    var found = false
    for (var k = 0; k < result.flatWindows.length; k++) {
      if (result.flatWindows[k].address === root.selectedAddress) {
        found = true
        break
      }
    }
    if (!found) {
      var activeAddr = root.snapshot ? root.snapshot.activeAddress : ""
      var pick = result.flatWindows.length > 0 ? result.flatWindows[0].address : ""
      for (var m = 0; m < result.flatWindows.length; m++) {
        if (result.flatWindows[m].address === activeAddr) {
          pick = activeAddr
          break
        }
      }
      root.selectedAddress = pick
    }
  }

  function stepSelection(delta) {
    var list = root.flatWindows
    if (!list || list.length === 0) return
    var idx = -1
    for (var i = 0; i < list.length; i++) {
      if (list[i].address === root.selectedAddress) {
        idx = i
        break
      }
    }
    var next = idx < 0 ? 0 : (idx + delta + list.length) % list.length
    root.selectedAddress = list[next].address
  }

  function stepColumn(dir) {
    var addr = Model.stepWorkspaceColumn(root.filteredWorkspaces, root.selectedAddress, dir)
    if (addr) root.selectedAddress = addr
  }

  function selectedWindow() {
    for (var i = 0; i < root.flatWindows.length; i++) {
      if (root.flatWindows[i].address === root.selectedAddress) return root.flatWindows[i]
    }
    return root.flatWindows.length > 0 ? root.flatWindows[0] : null
  }

  function activeNormalWorkspaceId() {
    var id = root.snapshot && root.snapshot.activeWorkspaceId > 0 ? root.snapshot.activeWorkspaceId : 1
    return Math.floor(id)
  }

  function focusWorkspace(ws) {
    if (!ws) return
    if (ws.special) {
      var specialName = String(ws.name || "").replace(/^special:/, "")
      var alreadyOpen = String((root.snapshot && root.snapshot.activeSpecialWorkspace) || "") === String(ws.name || "")
      if (!alreadyOpen && /^[a-zA-Z0-9_-]{1,32}$/.test(specialName))
        Hyprland.dispatch("hl.dsp.workspace.toggle_special(\"" + specialName + "\")")
    } else if (ws.id > 0) {
      Hyprland.dispatch("hl.dsp.focus({ workspace = \"" + Math.floor(ws.id) + "\" })")
    }
    root.close()
  }

  function focusWindow(win) {
    if (!win) return
    var addr = Model.validAddress(win.address)
    if (!addr) return
    var target = "window = \"address:" + addr + "\""
    var openSpecial = String((root.snapshot && root.snapshot.activeSpecialWorkspace) || "")

    if (win.minimized) {
      Hyprland.dispatch("hl.dsp.window.move({ workspace = \"" + root.activeNormalWorkspaceId() + "\", " + target + " })")
      if (openSpecial.indexOf("special:") === 0) {
        var hideMinSpec = openSpecial.replace(/^special:/, "")
        if (/^[a-zA-Z0-9_-]{1,32}$/.test(hideMinSpec))
          Hyprland.dispatch("hl.dsp.workspace.toggle_special(\"" + hideMinSpec + "\")")
      }
    } else if (win.special) {
      var sname = String(win.workspace || "").replace(/^special:/, "")
      var alreadyOpen = openSpecial === String(win.workspace || "")
      if (!alreadyOpen && /^[a-zA-Z0-9_-]{1,32}$/.test(sname))
        Hyprland.dispatch("hl.dsp.workspace.toggle_special(\"" + sname + "\")")
    } else if (win.workspaceId > 0) {
      if (openSpecial.indexOf("special:") === 0) {
        var hideSpec = openSpecial.replace(/^special:/, "")
        if (/^[a-zA-Z0-9_-]{1,32}$/.test(hideSpec))
          Hyprland.dispatch("hl.dsp.workspace.toggle_special(\"" + hideSpec + "\")")
      }
      Hyprland.dispatch("hl.dsp.focus({ workspace = \"" + Math.floor(win.workspaceId) + "\" })")
    }

    Hyprland.dispatch("hl.dsp.focus({ " + target + " })")
    Hyprland.dispatch("hl.dsp.window.alter_zorder({ mode = \"top\", " + target + " })")

    if ((win.offscreen || win.floating) && root.activeService && typeof root.activeService.clampNow === "function")
      root.activeService.clampNow(addr)

    root.close()
  }

  function popOutToCurrentWorkspace(win) {
    if (!win) return
    var addr = Model.validAddress(win.address)
    if (!addr) return
    var wsId = root.activeNormalWorkspaceId()
    Hyprland.dispatch("hl.dsp.window.move({ workspace = \"" + wsId + "\", follow = false, window = \"address:" + addr + "\" })")
    if (root.activeService) {
      if (win.floating || win.offscreen) root.activeService.clampNow(addr)
      else root.activeService.requestRefresh()
    }
  }

  function closeWindow(win) {
    if (!win) return
    var addr = Model.validAddress(win.address)
    if (!addr) return
    Hyprland.dispatch("hl.dsp.window.close({ window = \"address:" + addr + "\" })")
    if (root.activeService) root.activeService.requestRefresh()
  }

  function toggleFloat(win) {
    if (!win) return
    var addr = Model.validAddress(win.address)
    if (!addr) return
    Hyprland.dispatch("hl.dsp.window.float({ action = \"toggle\", window = \"address:" + addr + "\" })")
    if (root.activeService) root.activeService.requestRefresh()
  }

  function minimizeOrRestore(win) {
    if (!win) return
    var addr = Model.validAddress(win.address)
    if (!addr) return
    if (win.minimized) {
      root.popOutToCurrentWorkspace(win)
    } else {
      Quickshell.execDetached(["omarchy-hyprland-window-minimize", addr])
      if (root.activeService) root.activeService.requestRefresh()
    }
  }

  function moveWindowToTarget(win, dropKey) {
    if (!win || !dropKey) return
    var addr = Model.validAddress(win.address)
    if (!addr) return

    if (dropKey === "action:close") {
      root.closeWindow(win)
      return
    }
    if (dropKey === "action:minimized" || dropKey === "ws:special:minimized") {
      if (!win.minimized) Quickshell.execDetached(["omarchy-hyprland-window-minimize", addr])
      if (root.activeService) root.activeService.requestRefresh()
      return
    }
    if (dropKey === "action:scratchpad") {
      if (win.workspace !== "special:scratchpad") {
        Hyprland.dispatch("hl.dsp.window.move({ workspace = \"special:scratchpad\", follow = false, window = \"address:" + addr + "\" })")
        if (root.activeService) root.activeService.requestRefresh()
      }
      return
    }
    if (dropKey === "action:qconsole") {
      if (win.workspace !== "special:qconsole") {
        Hyprland.dispatch("hl.dsp.window.move({ workspace = \"special:qconsole\", follow = false, window = \"address:" + addr + "\" })")
        if (root.activeService) root.activeService.requestRefresh()
      }
      return
    }
    if (dropKey === "action:new") {
      var nextId = root.snapshot && root.snapshot.nextWorkspaceId > 0 ? Math.floor(root.snapshot.nextWorkspaceId) : 1
      Hyprland.dispatch("hl.dsp.window.move({ workspace = \"" + nextId + "\", follow = false, window = \"address:" + addr + "\" })")
      if (root.activeService) root.activeService.requestRefresh()
      return
    }
    if (dropKey.indexOf("ws:") === 0) {
      var targetWs = Model.validWorkspaceTarget(dropKey.slice(3))
      if (!targetWs || targetWs === win.workspace) return
      Hyprland.dispatch("hl.dsp.window.move({ workspace = \"" + targetWs + "\", follow = false, window = \"address:" + addr + "\" })")
      if (root.activeService) root.activeService.requestRefresh()
    }
  }

  function recallOffscreen() {
    if (root.activeService && typeof root.activeService.clampNow === "function")
      root.activeService.clampNow("")
  }

  function registerDropZone(key, item) {
    var next = Object.assign({}, root.dropZones)
    if (item) next[key] = item
    else delete next[key]
    root.dropZones = next
  }

  function unregisterDropZone(key, expectedItem) {
    if (root.dropZones[key] !== expectedItem) return
    var next = Object.assign({}, root.dropZones)
    delete next[key]
    root.dropZones = next
  }

  function hitTestDropZone(cardX, cardY) {
    var keys = Object.keys(root.dropZones)
    // Always test fixed bottom action drop zones first so scrolled workspace cards
    // clipped behind the footer cannot intercept drops.
    for (var i = 0; i < keys.length; i++) {
      var k = keys[i]
      if (k.indexOf("action:") !== 0) continue
      var zone = root.dropZones[k]
      if (!zone || !zone.visible) continue
      var pt = card.mapToItem(zone, cardX, cardY)
      if (pt.x >= 0 && pt.y >= 0 && pt.x <= zone.width && pt.y <= zone.height) {
        return k
      }
    }

    // Only hit-test workspace cards when the pointer is inside boardFlick's viewport.
    var flickPt = card.mapToItem(boardFlick, cardX, cardY)
    if (flickPt.x < 0 || flickPt.y < 0 || flickPt.x > boardFlick.width || flickPt.y > boardFlick.height)
      return ""

    for (var j = 0; j < keys.length; j++) {
      var wk = keys[j]
      if (wk.indexOf("ws:") !== 0) continue
      var wzone = root.dropZones[wk]
      if (!wzone || !wzone.visible) continue
      var wpt = card.mapToItem(wzone, cardX, cardY)
      if (wpt.x >= 0 && wpt.y >= 0 && wpt.x <= wzone.width && wpt.y <= wzone.height) {
        return wk
      }
    }
    return ""
  }

  function ensureRowVisible(rowItem) {
    if (!rowItem || !boardFlick || boardFlick.contentHeight <= boardFlick.height) return
    var pt = rowItem.mapToItem(boardFlick.contentItem, 0, 0)
    var topY = pt.y
    var botY = pt.y + rowItem.height
    var pad = Style.space(16)
    var maxY = Math.max(0, boardFlick.contentHeight - boardFlick.height)
    if (topY - pad < boardFlick.contentY) {
      boardFlick.contentY = Math.max(0, topY - pad)
    } else if (botY + pad > boardFlick.contentY + boardFlick.height) {
      boardFlick.contentY = Math.min(maxY, botY + pad - boardFlick.height)
    }
  }

  onFilterTextChanged: {
    if (searchInput.text !== root.filterText) searchInput.text = root.filterText
    rebuildFiltered()
  }
  onSnapshotChanged: if (root.opened) rebuildFiltered()

  OverlayWindow {
    id: panel
    shown: root.opened
    WlrLayershell.namespace: "codazzel-window-deck"

    Rectangle {
      anchors.fill: parent
      color: root.scrim
      opacity: root.opened ? 1 : 0
      Behavior on opacity {
        NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic }
      }
    }

    MouseArea {
      anchors.fill: parent
      onClicked: root.close()
    }

    Item {
      id: keyCatcher
      Keys.onPressed: function(event) {
        var readingKey = Util.readingKey(event)
        if (event.key === Qt.Key_Escape) {
          if (root.dragWindow) {
            root.dragWindow = null
            root.hoverDropKey = ""
          } else if (root.filterText.length > 0) {
            root.filterText = ""
          } else {
            root.close()
          }
          event.accepted = true
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
          var win = root.selectedWindow()
          if (win) root.focusWindow(win)
          event.accepted = true
        } else if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab) {
          root.stepSelection(1)
          event.accepted = true
        } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab) {
          root.stepSelection(-1)
          event.accepted = true
        } else if (readingKey === Qt.Key_Right) {
          root.stepColumn(1)
          event.accepted = true
        } else if (readingKey === Qt.Key_Left) {
          root.stepColumn(-1)
          event.accepted = true
        } else if (event.key === Qt.Key_Delete) {
          var toClose = root.selectedWindow()
          if (toClose) root.closeWindow(toClose)
          event.accepted = true
        }
      }
    }

    BorderSurface {
      id: card
      anchors.centerIn: parent
      width: Math.min(Style.space(1260), Math.max(Style.space(520), panel.width - Style.space(56)))
      height: Math.min(Style.space(760), Math.max(Style.space(380), panel.height - Style.space(56)))
      radius: root.cornerRadius
      color: root.background
      borderSpec: root.borderSpec
      clip: true

      scale: root.opened ? 1 : 0.97
      Behavior on scale {
        NumberAnimation {
          duration: Style.duration(180)
          easing.type: Easing.Bezier
          easing.bezierCurve: Style.easeOut
        }
      }

      MouseArea { anchors.fill: parent }

      ColumnLayout {
        anchors.fill: parent
        anchors.margins: Style.space(18)
        spacing: Style.space(12)

        // ── Launcher Search Header ────────────────────────────────────────
        Rectangle {
          Layout.fillWidth: true
          Layout.preferredHeight: Style.space(44)
          radius: Math.max(4, root.cornerRadius - 2)
          color: Util.alpha(root.foreground, 0.06)
          border.color: searchInput.activeFocus ? Util.alpha(root.accentColor, 0.55) : Util.alpha(root.foreground, 0.14)
          border.width: 1

          RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Style.space(12)
            anchors.rightMargin: Style.space(10)
            spacing: Style.space(10)

            PlainText {
              text: "󰍉"
              color: root.mutedColor
              font.pixelSize: Style.font.title
            }

            Item {
              Layout.fillWidth: true
              Layout.fillHeight: true

              PlainText {
                anchors.verticalCenter: parent.verticalCenter
                text: strings.t("search.placeholder")
                color: Util.alpha(root.foreground, 0.42)
                font.pixelSize: Style.font.body
                visible: searchInput.text.length === 0
              }

              FilterInput {
                id: searchInput
                anchors.fill: parent
                verticalAlignment: TextInput.AlignVCenter
                keyHandler: keyCatcher
                text: root.filterText
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                onTextEdited: root.filterText = text
              }
            }

            Rectangle {
              visible: (root.snapshot.offscreenCount || 0) > 0
              Layout.preferredHeight: Style.space(28)
              Layout.preferredWidth: recallLabel.implicitWidth + Style.space(18)
              radius: Math.max(4, root.cornerRadius - 4)
              color: recallHover.containsMouse ? Util.alpha(root.warningColor, 0.30) : Util.alpha(root.warningColor, 0.18)
              border.color: Util.alpha(root.warningColor, 0.65)
              border.width: 1

              PlainText {
                id: recallLabel
                anchors.centerIn: parent
                text: strings.t("action.recall").arg(Commons.I18n.formatNumber(root.snapshot.offscreenCount || 0))
                color: root.warningColor
                font.pixelSize: Style.font.caption
                font.bold: true
              }

              MouseArea {
                id: recallHover
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.recallOffscreen()
              }
            }

            PlainText {
              text: root.hasQuery
                ? strings.t("summary.filtered").arg(Commons.I18n.formatNumber(root.flatWindows.length))
                : strings.t("summary.counts")
                    .arg(Commons.I18n.formatNumber(root.snapshot.totalWindows || 0))
                    .arg(Commons.I18n.formatNumber((root.snapshot.workspaces || []).length))
              color: root.mutedColor
              font.pixelSize: Style.font.caption
            }
          }
        }

        // ── Workspace & Window Board ──────────────────────────────────────
        Item {
          Layout.fillWidth: true
          Layout.fillHeight: true

          PlainText {
            anchors.centerIn: parent
            visible: root.filteredWorkspaces.length === 0
            text: root.hasQuery ? strings.t("empty.search") : strings.t("empty.all")
            color: root.mutedColor
            font.pixelSize: Style.font.subtitle
          }

          Flickable {
            id: boardFlick
            anchors.fill: parent
            clip: true
            interactive: root.dragWindow === null
            contentWidth: width
            contentHeight: wsGrid.implicitHeight + Style.space(8)
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.VerticalFlick

            readonly property int columns: Math.max(1, Math.min(3, Math.floor((width + Style.space(12)) / Style.space(340))))
            readonly property real tileWidth: (width - Style.space(12) * (columns - 1)) / columns

            Grid {
              id: wsGrid
              width: boardFlick.width
              columns: boardFlick.columns
              columnSpacing: Style.space(12)
              rowSpacing: Style.space(12)

              Repeater {
                model: root.filteredWorkspaces

                delegate: Rectangle {
                  id: wsCard
                  required property var modelData
                  readonly property string dropKey: "ws:" + modelData.key
                  readonly property bool isDropTarget: root.dragWindow !== null && root.hoverDropKey === dropKey && root.dragWindow.workspace !== modelData.key

                  width: boardFlick.tileWidth
                  height: Math.max(Style.space(130), wsCol.implicitHeight + Style.space(20))
                  radius: Math.max(6, root.cornerRadius - 2)
                  color: isDropTarget
                    ? Util.alpha(root.accentColor, 0.14)
                    : Util.alpha(root.foreground, modelData.active ? 0.07 : 0.04)
                  border.color: isDropTarget
                    ? root.accentColor
                    : (modelData.active ? Util.alpha(root.accentColor, 0.50) : Util.alpha(root.foreground, 0.12))
                  border.width: isDropTarget ? 2 : 1

                  Component.onCompleted: root.registerDropZone(dropKey, wsCard)
                  Component.onDestruction: root.unregisterDropZone(dropKey, wsCard)

                  Column {
                    id: wsCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Style.space(10)
                    spacing: Style.space(6)

                    // Workspace Header
                    Rectangle {
                      width: parent.width
                      height: Style.space(28)
                      radius: Math.max(4, root.cornerRadius - 4)
                      color: wsHeaderMouse.containsMouse ? Util.alpha(root.foreground, 0.08) : "transparent"

                      RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Style.space(4)
                        anchors.rightMargin: Style.space(4)
                        spacing: Style.space(6)

                        PlainText {
                          text: wsCard.modelData.special ? "󰘔" : "󰖲"
                          color: wsCard.modelData.active ? root.accentColor : root.mutedColor
                          font.pixelSize: Style.font.body
                        }

                        PlainText {
                          Layout.fillWidth: true
                          text: root.workspaceLabel(wsCard.modelData)
                          elide: Text.ElideRight
                          color: wsCard.modelData.active ? root.selectedText : root.foreground
                          font.pixelSize: Style.font.body
                          font.bold: true
                        }

                        // Monitor pill in multi-monitor setups
                        Rectangle {
                          visible: root.multiMonitor && !wsCard.modelData.special && String(wsCard.modelData.monitor || "").length > 0
                          implicitWidth: monLbl.implicitWidth + Style.space(8)
                          implicitHeight: Style.space(18)
                          radius: 4
                          color: Util.alpha(root.foreground, 0.10)

                          PlainText {
                            id: monLbl
                            anchors.centerIn: parent
                            text: wsCard.modelData.monitor || ""
                            color: root.mutedColor
                            font.pixelSize: Style.font.caption
                          }
                        }

                        Rectangle {
                          visible: wsCard.modelData.active
                          implicitWidth: activeLbl.implicitWidth + Style.space(10)
                          implicitHeight: Style.space(18)
                          radius: 4
                          color: Util.alpha(root.accentColor, 0.22)

                          PlainText {
                            id: activeLbl
                            anchors.centerIn: parent
                            text: strings.t("workspace.active")
                            color: root.accentColor
                            font.pixelSize: Style.font.caption
                            font.bold: true
                          }
                        }

                        PlainText {
                          text: Commons.I18n.formatNumber((wsCard.modelData.windows || []).length)
                          color: root.mutedColor
                          font.pixelSize: Style.font.caption
                        }
                      }

                      MouseArea {
                        id: wsHeaderMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.focusWorkspace(wsCard.modelData)
                      }
                    }

                    // Empty workspace hint
                    Item {
                      visible: (wsCard.modelData.windows || []).length === 0
                      width: parent.width
                      height: Style.space(44)

                      PlainText {
                        anchors.centerIn: parent
                        text: strings.t("workspace.empty")
                        color: Util.alpha(root.foreground, 0.35)
                        font.pixelSize: Style.font.caption
                      }
                    }

                    // Window Rows
                    Repeater {
                      model: wsCard.modelData.windows || []

                      delegate: Rectangle {
                        id: winRow
                        required property var modelData
                        readonly property bool isSelected: root.selectedAddress === modelData.address
                        readonly property bool isBeingDragged: root.dragWindow !== null && root.dragWindow.address === modelData.address
                        onIsSelectedChanged: if (isSelected && root.opened) root.ensureRowVisible(winRow)

                        width: wsCol.width
                        height: Style.space(48)
                        radius: Math.max(4, root.cornerRadius - 4)
                        opacity: isBeingDragged ? 0.38 : 1.0
                        color: isSelected
                          ? root.selectedBackground
                          : (winMouse.containsMouse ? Util.alpha(root.foreground, 0.08) : Util.alpha(root.foreground, 0.03))
                        border.color: modelData.offscreen
                          ? Util.alpha(root.warningColor, 0.75)
                          : (isSelected ? Util.alpha(root.accentColor, 0.60) : Util.alpha(root.foreground, 0.08))
                        border.width: 1

                        MouseArea {
                          id: winMouse
                          anchors.fill: parent
                          hoverEnabled: true
                          preventStealing: dragging
                          acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                          cursorShape: root.dragWindow ? Qt.ClosedHandCursor : Qt.PointingHandCursor

                          property real pressX: 0
                          property real pressY: 0
                          property bool dragging: false

                          onEntered: {
                            if (!root.dragWindow) root.selectedAddress = winRow.modelData.address
                          }

                          onPressed: function(mouse) {
                            if (mouse.button === Qt.MiddleButton) {
                              root.closeWindow(winRow.modelData)
                              return
                            }
                            pressX = mouse.x
                            pressY = mouse.y
                            dragging = false
                            root.selectedAddress = winRow.modelData.address
                          }

                          onPositionChanged: function(mouse) {
                            if (!(mouse.buttons & Qt.LeftButton)) return
                            var dx = mouse.x - pressX
                            var dy = mouse.y - pressY
                            if (!dragging && (dx * dx + dy * dy) > 64) {
                              dragging = true
                              root.dragWindow = winRow.modelData
                            }
                            if (dragging) {
                              var pt = winMouse.mapToItem(card, mouse.x, mouse.y)
                              root.dragX = pt.x
                              root.dragY = pt.y
                              root.hoverDropKey = root.hitTestDropZone(pt.x, pt.y)
                            }
                          }

                          onReleased: function(mouse) {
                            if (mouse.button !== Qt.LeftButton) return
                            if (dragging) {
                              var targetKey = root.hoverDropKey
                              var dragged = root.dragWindow
                              dragging = false
                              root.dragWindow = null
                              root.hoverDropKey = ""
                              if (dragged && targetKey) root.moveWindowToTarget(dragged, targetKey)
                            } else {
                              root.focusWindow(winRow.modelData)
                            }
                          }

                          onCanceled: {
                            if (dragging) {
                              dragging = false
                              root.dragWindow = null
                              root.hoverDropKey = ""
                            }
                          }
                        }

                        RowLayout {
                          anchors.fill: parent
                          anchors.leftMargin: Style.space(8)
                          anchors.rightMargin: Style.space(6)
                          spacing: Style.space(8)

                          Image {
                            Layout.preferredWidth: Style.space(22)
                            Layout.preferredHeight: Style.space(22)
                            sourceSize: Qt.size(44, 44)
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true
                            smooth: true
                            mipmap: true
                            source: root.iconForWindow(winRow.modelData)
                          }

                          ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1

                            PlainText {
                              Layout.fillWidth: true
                              text: winRow.modelData.title
                              elide: Text.ElideRight
                              color: winRow.isSelected ? root.selectedText : root.foreground
                              font.pixelSize: Style.font.body
                              font.bold: winRow.modelData.focused
                            }

                            RowLayout {
                              Layout.fillWidth: true
                              spacing: Style.space(5)

                              PlainText {
                                Layout.fillWidth: true
                                text: winRow.modelData.appClass || ""
                                elide: Text.ElideRight
                                color: root.mutedColor
                                font.pixelSize: Style.font.caption
                              }

                              Rectangle {
                                visible: winRow.modelData.offscreen
                                implicitWidth: offBadge.implicitWidth + 8
                                implicitHeight: Style.space(15)
                                radius: 3
                                color: Util.alpha(root.warningColor, 0.22)

                                PlainText {
                                  id: offBadge
                                  anchors.centerIn: parent
                                  text: strings.t("badge.offscreen")
                                  color: root.warningColor
                                  font.pixelSize: Style.font.caption
                                  font.bold: true
                                }
                              }

                              Rectangle {
                                visible: winRow.modelData.floating && !winRow.modelData.offscreen
                                implicitWidth: fltBadge.implicitWidth + 8
                                implicitHeight: Style.space(15)
                                radius: 3
                                color: Util.alpha(root.foreground, 0.12)

                                PlainText {
                                  id: fltBadge
                                  anchors.centerIn: parent
                                  text: strings.t("badge.floating")
                                  color: root.mutedColor
                                  font.pixelSize: Style.font.caption
                                }
                              }
                            }
                          }

                          Row {
                            spacing: Style.space(2)
                            opacity: (winRow.isSelected || winMouse.containsMouse || popBtnMouse.containsMouse || floatBtnMouse.containsMouse || minBtnMouse.containsMouse || closeBtnMouse.containsMouse) ? 1.0 : 0.45

                            // Pop out to active normal workspace (for Scratchpad / QConsole; Minimized uses Restore)
                            Rectangle {
                              visible: winRow.modelData.special && !winRow.modelData.minimized
                              width: Style.space(24)
                              height: Style.space(24)
                              radius: 4
                              color: popBtnMouse.containsMouse ? Util.alpha(root.accentColor, 0.24) : "transparent"

                              PlainText {
                                anchors.centerIn: parent
                                text: "󰏌"
                                color: popBtnMouse.containsMouse ? root.accentColor : root.mutedColor
                                font.pixelSize: Style.font.caption
                              }

                              MouseArea {
                                id: popBtnMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.popOutToCurrentWorkspace(winRow.modelData)
                              }
                            }

                            // Toggle floating/tiling
                            Rectangle {
                              width: Style.space(24)
                              height: Style.space(24)
                              radius: 4
                              color: floatBtnMouse.containsMouse ? Util.alpha(root.foreground, 0.16) : "transparent"

                              PlainText {
                                anchors.centerIn: parent
                                text: winRow.modelData.floating ? "󰙀" : "󰖯"
                                color: winRow.modelData.floating ? root.accentColor : root.mutedColor
                                font.pixelSize: Style.font.caption
                              }

                              MouseArea {
                                id: floatBtnMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.toggleFloat(winRow.modelData)
                              }
                            }

                            // Minimize or Restore
                            Rectangle {
                              visible: !winRow.modelData.special || winRow.modelData.minimized
                              width: Style.space(24)
                              height: Style.space(24)
                              radius: 4
                              color: minBtnMouse.containsMouse ? Util.alpha(root.foreground, 0.16) : "transparent"

                              PlainText {
                                anchors.centerIn: parent
                                text: winRow.modelData.minimized ? "󰖳" : "󰖰"
                                color: winRow.modelData.minimized ? root.accentColor : root.mutedColor
                                font.pixelSize: Style.font.caption
                              }

                              MouseArea {
                                id: minBtnMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.minimizeOrRestore(winRow.modelData)
                              }
                            }

                            // Close window
                            Rectangle {
                              width: Style.space(24)
                              height: Style.space(24)
                              radius: 4
                              color: closeBtnMouse.containsMouse ? Util.alpha(root.urgentColor, 0.28) : "transparent"

                              PlainText {
                                anchors.centerIn: parent
                                text: "󰅖"
                                color: closeBtnMouse.containsMouse ? root.urgentColor : root.mutedColor
                                font.pixelSize: Style.font.caption
                              }

                              MouseArea {
                                id: closeBtnMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.closeWindow(winRow.modelData)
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
          }
        }

        // ── Bottom Quick-Drop Targets & Keyboard Hints ────────────────────
        RowLayout {
          Layout.fillWidth: true
          spacing: Style.space(8)

          Rectangle {
            id: dropNewWs
            readonly property bool activeHover: root.dragWindow !== null && root.hoverDropKey === "action:new"
            Layout.fillWidth: root.dragWindow !== null
            Layout.preferredWidth: newWsLabel.implicitWidth + Style.space(22)
            Layout.preferredHeight: Style.space(32)
            radius: Math.max(4, root.cornerRadius - 4)
            color: activeHover ? Util.alpha(root.accentColor, 0.26) : Util.alpha(root.foreground, root.dragWindow ? 0.08 : 0.04)
            border.color: activeHover ? root.accentColor : Util.alpha(root.foreground, root.dragWindow ? 0.28 : 0.10)
            border.width: activeHover ? 2 : 1

            Component.onCompleted: root.registerDropZone("action:new", dropNewWs)
            Component.onDestruction: root.unregisterDropZone("action:new", dropNewWs)

            PlainText {
              id: newWsLabel
              anchors.centerIn: parent
              text: "+ " + strings.t("workspace.new").arg(Commons.I18n.formatNumber(root.snapshot.nextWorkspaceId || 1))
              color: dropNewWs.activeHover ? root.accentColor : root.foreground
              font.pixelSize: Style.font.caption
              font.bold: dropNewWs.activeHover
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                var nextId = root.snapshot && root.snapshot.nextWorkspaceId > 0 ? Math.floor(root.snapshot.nextWorkspaceId) : 1
                Hyprland.dispatch("hl.dsp.focus({ workspace = \"" + nextId + "\" })")
                root.close()
              }
            }
          }

          Rectangle {
            id: dropMin
            readonly property bool activeHover: root.dragWindow !== null && root.hoverDropKey === "action:minimized"
            Layout.preferredWidth: minDropLbl.implicitWidth + Style.space(20)
            Layout.preferredHeight: Style.space(32)
            radius: Math.max(4, root.cornerRadius - 4)
            color: activeHover ? Util.alpha(root.accentColor, 0.24) : Util.alpha(root.foreground, root.dragWindow ? 0.08 : 0.04)
            border.color: activeHover ? root.accentColor : Util.alpha(root.foreground, root.dragWindow ? 0.25 : 0.10)
            border.width: activeHover ? 2 : 1

            Component.onCompleted: root.registerDropZone("action:minimized", dropMin)
            Component.onDestruction: root.unregisterDropZone("action:minimized", dropMin)

            PlainText {
              id: minDropLbl
              anchors.centerIn: parent
              text: "󰖰  " + strings.t("drop.minimized")
              color: dropMin.activeHover ? root.accentColor : root.mutedColor
              font.pixelSize: Style.font.caption
            }
          }

          Rectangle {
            id: dropScratch
            readonly property bool activeHover: root.dragWindow !== null && root.hoverDropKey === "action:scratchpad"
            Layout.preferredWidth: scratchDropLbl.implicitWidth + Style.space(20)
            Layout.preferredHeight: Style.space(32)
            radius: Math.max(4, root.cornerRadius - 4)
            color: activeHover ? Util.alpha(root.accentColor, 0.24) : Util.alpha(root.foreground, root.dragWindow ? 0.08 : 0.04)
            border.color: activeHover ? root.accentColor : Util.alpha(root.foreground, root.dragWindow ? 0.25 : 0.10)
            border.width: activeHover ? 2 : 1

            Component.onCompleted: root.registerDropZone("action:scratchpad", dropScratch)
            Component.onDestruction: root.unregisterDropZone("action:scratchpad", dropScratch)

            PlainText {
              id: scratchDropLbl
              anchors.centerIn: parent
              text: "󰘔  " + strings.t("drop.scratchpad")
              color: dropScratch.activeHover ? root.accentColor : root.mutedColor
              font.pixelSize: Style.font.caption
            }
          }

          Rectangle {
            id: dropQConsole
            visible: root.dragWindow !== null
            readonly property bool activeHover: root.dragWindow !== null && root.hoverDropKey === "action:qconsole"
            Layout.preferredWidth: qcDropLbl.implicitWidth + Style.space(20)
            Layout.preferredHeight: Style.space(32)
            radius: Math.max(4, root.cornerRadius - 4)
            color: activeHover ? Util.alpha(root.accentColor, 0.24) : Util.alpha(root.foreground, 0.08)
            border.color: activeHover ? root.accentColor : Util.alpha(root.foreground, 0.25)
            border.width: activeHover ? 2 : 1

            Component.onCompleted: root.registerDropZone("action:qconsole", dropQConsole)
            Component.onDestruction: root.unregisterDropZone("action:qconsole", dropQConsole)

            PlainText {
              id: qcDropLbl
              anchors.centerIn: parent
              text: "󰆍  " + strings.t("drop.qconsole")
              color: dropQConsole.activeHover ? root.accentColor : root.mutedColor
              font.pixelSize: Style.font.caption
            }
          }

          Rectangle {
            id: dropClose
            visible: root.dragWindow !== null
            readonly property bool activeHover: root.dragWindow !== null && root.hoverDropKey === "action:close"
            Layout.preferredWidth: closeDropLbl.implicitWidth + Style.space(22)
            Layout.preferredHeight: Style.space(32)
            radius: Math.max(4, root.cornerRadius - 4)
            color: activeHover ? Util.alpha(root.urgentColor, 0.32) : Util.alpha(root.urgentColor, 0.14)
            border.color: activeHover ? root.urgentColor : Util.alpha(root.urgentColor, 0.45)
            border.width: activeHover ? 2 : 1

            Component.onCompleted: root.registerDropZone("action:close", dropClose)
            Component.onDestruction: root.unregisterDropZone("action:close", dropClose)

            PlainText {
              id: closeDropLbl
              anchors.centerIn: parent
              text: "󰅖  " + strings.t("drop.close")
              color: root.urgentColor
              font.pixelSize: Style.font.caption
              font.bold: true
            }
          }

          Item { Layout.fillWidth: root.dragWindow === null }

          PlainText {
            visible: root.dragWindow === null
            text: strings.t("hint.bar")
            color: root.mutedColor
            font.pixelSize: Style.font.caption
          }
        }
      }

      // ── Floating Drag Ghost ─────────────────────────────────────────────
      Rectangle {
        id: dragGhost
        visible: root.dragWindow !== null
        z: 500
        width: Style.space(260)
        height: Style.space(42)
        x: Math.max(8, Math.min(card.width - width - 8, root.dragX - width * 0.5))
        y: Math.max(8, Math.min(card.height - height - 8, root.dragY - height * 0.5))
        radius: Math.max(4, root.cornerRadius - 4)
        color: root.background
        opacity: 0.94
        border.color: root.hoverDropKey === "action:close" ? root.urgentColor : root.accentColor
        border.width: 2

        RowLayout {
          anchors.fill: parent
          anchors.margins: Style.space(8)
          spacing: Style.space(8)

          Image {
            Layout.preferredWidth: Style.space(20)
            Layout.preferredHeight: Style.space(20)
            sourceSize: Qt.size(40, 40)
            fillMode: Image.PreserveAspectFit
            source: root.dragWindow ? root.iconForWindow(root.dragWindow) : ""
          }

          PlainText {
            Layout.fillWidth: true
            text: root.dragWindow ? root.dragWindow.title : ""
            elide: Text.ElideRight
            color: root.foreground
            font.pixelSize: Style.font.body
            font.bold: true
          }
        }
      }
    }
  }
}
