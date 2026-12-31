import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "components"
import "DeskbarModel.js" as Model

// Haiku-style compact top-right Deskbar for Omarchy Shell.
// Anchors strictly at top-right with fixed compact width, auto-growing height,
// and exclusiveZone: 0 so windows are never squeezed.
Item {
  id: root

  // Host-injected properties (Omarchy bar plugin contract)
  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  property var shell: null
  property var manifest: null
  property var barWidgetRegistry: null
  property var pluginRegistry: null
  property var barConfig: ({})

  // Properties read back by shell.qml for notification/overlay placement
  property bool barHidden: false
  property int deskbarWidth: 164
  property int barSize: barHidden ? 0 : deskbarWidth
  property var screenBarSizes: ({})
  property string position: "right"
  property string fontFamily: Style.font.family

  // Haiku Deskbar layering preferences (default: behind windows + auto-raise on edge hover)
  property bool alwaysOnTop: false
  property bool autoRaise: true
  property bool raised: false
  property bool deskbarHovered: false
  property bool headerMenuOpen: false
  property var activeHeaderMenuWindow: null

  readonly property bool anyPopupOpen: trayMenuOpen || rowMenuOpen || headerMenuOpen || !!barFacade.activePopout

  function syncPrefsFromConfig() {
    var cfg = root.barConfig
    if (!cfg || typeof cfg !== "object") return
    if (typeof cfg.deskbarAlwaysOnTop === "boolean") root.alwaysOnTop = cfg.deskbarAlwaysOnTop
    if (typeof cfg.deskbarAutoRaise === "boolean") root.autoRaise = cfg.deskbarAutoRaise
  }

  function persistPrefs() {
    if (!root.shell || typeof root.shell.mutateShellConfig !== "function") return
    var onTop = !!root.alwaysOnTop
    var raise = !!root.autoRaise
    root.shell.mutateShellConfig(function(cfg) {
      if (!cfg || typeof cfg !== "object") cfg = {}
      if (!cfg.bar || typeof cfg.bar !== "object") cfg.bar = {}
      cfg.bar.deskbarAlwaysOnTop = onTop
      cfg.bar.deskbarAutoRaise = raise
      return cfg
    })
  }

  function toggleAlwaysOnTop() {
    alwaysOnTop = !alwaysOnTop
    if (!alwaysOnTop && !deskbarHovered && !anyPopupOpen) raised = false
    persistPrefs()
  }

  function toggleAutoRaise() {
    autoRaise = !autoRaise
    if (!autoRaise && !alwaysOnTop && !deskbarHovered && !anyPopupOpen) raised = false
    persistPrefs()
  }

  function raiseDeskbar() {
    lowerTimer.stop()
    raised = true
  }

  function scheduleLower() {
    if (!alwaysOnTop && raised && !deskbarHovered && !anyPopupOpen) {
      lowerTimer.restart()
    }
  }

  function openHeaderMenu(panelWin) {
    if (!panelWin) return
    closeTrayMenu()
    closeRowMenu()
    hideDeskbarTooltip()
    if (headerMenuOpen && activeHeaderMenuWindow === panelWin) {
      closeHeaderMenu()
      return
    }
    activeHeaderMenuWindow = panelWin
    headerMenuOpen = true
  }

  function closeHeaderMenu() {
    headerMenuOpen = false
  }

  onBarConfigChanged: syncPrefsFromConfig()
  Component.onCompleted: syncPrefsFromConfig()

  onDeskbarHoveredChanged: {
    if (deskbarHovered) lowerTimer.stop()
    else scheduleLower()
  }

  onAnyPopupOpenChanged: {
    if (anyPopupOpen) lowerTimer.stop()
    else scheduleLower()
  }

  onSessionLockedChanged: {
    if (sessionLocked) {
      lowerTimer.stop()
      raised = false
      closeHeaderMenu()
      closeRowMenu()
      closeTrayMenu()
      hideDeskbarTooltip()
    }
  }

  Timer {
    id: lowerTimer
    interval: 350
    repeat: false
    onTriggered: {
      if (!root.alwaysOnTop && !root.deskbarHovered && !root.anyPopupOpen) {
        root.raised = false
      }
    }
  }

  function barSizeFor(screenName) {
    if (screenName && screenBarSizes && screenBarSizes[screenName] !== undefined)
      return screenBarSizes[screenName]
    return root.barSize
  }

  readonly property bool sessionLocked: !!(root.shell && root.shell.sessionLocked)
  readonly property color bgColor: Commons.Color.bar.background
  readonly property color fgColor: Commons.Color.bar.text
  readonly property bool lightTheme: Model.isLightColor(bgColor)
  readonly property color outerBorderColor: lightTheme
    ? Model.mixColor(bgColor, Qt.rgba(0, 0, 0, 1), 0.45)
    : Model.mixColor(bgColor, Qt.rgba(0, 0, 0, 1), 0.70)
  readonly property color headerHoverFill: lightTheme
    ? Model.mixColor(bgColor, Qt.rgba(1, 1, 1, 1), 0.25)
    : Model.mixColor(bgColor, Qt.rgba(1, 1, 1, 1), 0.08)

  Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  // ---- Shared Herdr live agent bridge (active only when a Herdr window exists) ----
  readonly property bool hasHerdrWindow: {
    var toplevels = Hyprland.toplevels.values
    for (var i = 0; i < toplevels.length; i++) {
      var tl = toplevels[i] ? toplevels[i].wayland : null
      if (tl && Model.isHerdrAppId(tl.appId)) return true
    }
    return false
  }

  HerdrBridge {
    id: herdrBridge
    active: root.hasHerdrWindow && !root.sessionLocked
  }

  // ---- Horizontal Haiku-style top-left desktop icons with Omaiku disk gauge ----
  DesktopIconsRow {
    id: desktopIconsRow
    shell: root.shell
    strings: strings
    sessionLocked: root.sessionLocked
  }

  // ---- Shared Haiku-style window/group right-click context menu ----
  property bool rowMenuOpen: false
  property var activeRowMenuSpec: null
  property var activeRowMenuWindow: null

  function openRowMenu(spec, panelWin) {
    if (!spec || !panelWin) return
    closeTrayMenu()
    closeHeaderMenu()
    hideDeskbarTooltip()
    activeRowMenuSpec = spec
    activeRowMenuWindow = panelWin
    rowMenuOpen = true
  }

  function closeRowMenu() {
    rowMenuOpen = false
    activeRowMenuSpec = null
  }

  readonly property var rowMenuActions: {
    var spec = root.activeRowMenuSpec
    if (!spec || !spec.section) return []
    var sec = spec.section
    var actions = []
    if (spec.kind === "window" && spec.window) {
      var win = spec.window
      actions.push({
        label: strings.t("windows.focus"),
        run: function() { sec.bringForward(win) }
      })
      actions.push({
        label: win.minimized ? strings.t("windows.restore") : strings.t("windows.minimize"),
        run: function() {
          if (win.minimized) sec.bringForward(win)
          else sec.minimizeWindow(win)
        }
      })
      actions.push({
        label: strings.t("windows.close"),
        run: function() { sec.closeWindow(win) }
      })
    } else if (spec.kind === "group" && spec.group) {
      var grp = spec.group
      if (grp.windows && grp.windows.length > 0) {
        actions.push({
          label: strings.t("windows.focus"),
          run: function() { sec.bringForward(grp.windows[0]) }
        })
      }
      if (grp.collapsible) {
        actions.push({
          label: spec.expanded ? strings.t("windows.collapse") : strings.t("windows.expand"),
          run: function() { sec.toggleCollapsed(grp.key) }
        })
      }
      if (grp.windows && grp.windows.length > 1) {
        actions.push({
          label: strings.t("windows.closeAll"),
          run: function() { sec.closeAllInGroup(grp) }
        })
      } else if (grp.windows && grp.windows.length === 1) {
        actions.push({
          label: strings.t("windows.close"),
          run: function() { sec.closeWindow(grp.windows[0]) }
        })
      }
    }
    return actions
  }

  PopupWindow {
    id: rowMenuPopup
    visible: root.rowMenuOpen && !root.sessionLocked && !!root.activeRowMenuWindow && root.rowMenuActions.length > 0
    anchor.window: root.activeRowMenuWindow
    anchor.rect.x: 0
    anchor.rect.y: 56
    anchor.edges: Edges.Left
    anchor.gravity: Edges.Left
    color: "transparent"
    implicitWidth: 140
    implicitHeight: rowMenuCol.implicitHeight + 8

    BevelBox {
      anchors.fill: parent
      fillColor: Commons.Color.popups.background
      bevelWidth: 2

      Column {
        id: rowMenuCol
        anchors.fill: parent
        anchors.margins: 4
        spacing: 1

        Repeater {
          model: root.rowMenuActions

          Item {
            id: rowActionItem
            required property var modelData
            width: rowMenuCol.width
            height: 22

            Rectangle {
              anchors.fill: parent
              color: rowActionMouse.containsMouse
                ? Model.mixColor(Commons.Color.popups.background, Commons.Color.bar.active, 0.25)
                : "transparent"
            }

            Text {
              anchors.left: parent.left
              anchors.leftMargin: 8
              anchors.right: parent.right
              anchors.rightMargin: 8
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              renderType: Text.NativeRendering
              text: rowActionItem.modelData.label
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Math.max(11, Style.font.body - 1)
              elide: Text.ElideRight
            }

            MouseArea {
              id: rowActionMouse
              anchors.fill: parent
              hoverEnabled: true
              onClicked: {
                var fn = rowActionItem.modelData.run
                root.closeRowMenu()
                if (typeof fn === "function") fn()
              }
            }
          }
        }
      }
    }
  }

  function openOmarchyMenu(menuName) {
    var safeMenu = menuName === "apps" || menuName === "setup" ? menuName : "root"
    var payload = JSON.stringify({ menu: safeMenu })
    if (root.shell && typeof root.shell.toggle === "function") {
      if (root.shell.toggle("omarchy.menu", payload)) return
    }
    Util.execArgv(["/usr/bin/omarchy-shell", "shell", "toggle", "omarchy.menu", payload])
  }

  // ---- Hosted first-party Omarchy panels (opened via right-click / IPC) ----
  readonly property var hostedPanelIds: [
    "omarchy.audio",
    "omarchy.network",
    "omarchy.bluetooth",
    "omarchy.power"
  ]
  property var hostedPanelItems: []

  function widgetComponentFor(pluginId) {
    if (!root.barWidgetRegistry || !root.barWidgetRegistry.widgets) return null
    var entry = root.barWidgetRegistry.widgets[pluginId]
    return entry && entry.component ? entry.component : null
  }

  function registerHostedPanel(pluginId, panelWin, item) {
    if (!item) return
    var next = hostedPanelItems.filter(function(h) {
      return !(h.pluginId === pluginId && h.panelWin === panelWin)
    })
    next.push({ pluginId: pluginId, panelWin: panelWin, item: item })
    hostedPanelItems = next
  }

  function unregisterHostedPanel(pluginId, panelWin) {
    hostedPanelItems = hostedPanelItems.filter(function(h) {
      return !(h.pluginId === pluginId && h.panelWin === panelWin)
    })
  }

  function findHostedPanel(pluginId, preferredWin) {
    var id = String(pluginId || "")
    var fallback = null
    for (var i = 0; i < hostedPanelItems.length; i++) {
      var h = hostedPanelItems[i]
      if (!h || h.pluginId !== id || !h.item) continue
      if (preferredWin && h.panelWin === preferredWin) return h.item
      if (!fallback) fallback = h.item
    }
    return fallback
  }

  function toggleHostedPanel(pluginId, preferredWin) {
    var item = findHostedPanel(pluginId, preferredWin)
    if (!item) {
      root.openOmarchyMenu("setup")
      return false
    }
    root.closeTrayMenu()
    root.closeRowMenu()
    root.closeHeaderMenu()
    root.hideDeskbarTooltip()
    if (typeof item.togglePanel === "function") {
      item.togglePanel()
      return true
    }
    if (item.opened && typeof item.close === "function") {
      item.close()
      return true
    }
    if (typeof item.open === "function") {
      item.open()
      return true
    }
    return false
  }

  function summonBarWidget(pluginId) {
    var item = findHostedPanel(pluginId, null)
    if (!item || typeof item.open !== "function") return false
    root.closeTrayMenu()
    root.closeRowMenu()
    root.closeHeaderMenu()
    root.hideDeskbarTooltip()
    item.open()
    return true
  }

  function canSummonBarWidget(pluginId) {
    var item = findHostedPanel(pluginId, null)
    return !!item && item.panelAvailable !== false
  }

  function hideBarWidget(pluginId) {
    var item = findHostedPanel(pluginId, null)
    if (!item || typeof item.close !== "function") return false
    item.close()
    return true
  }

  // Facade matching the Omarchy BarWidget / KeyboardPanel host contract so
  // first-party panels anchor to the left of the top-right Deskbar cleanly.
  QtObject {
    id: barFacade
    readonly property var shell: root.shell
    readonly property color foreground: Commons.Color.popups.text
    readonly property color barForeground: Commons.Color.bar.text
    readonly property color background: Commons.Color.bar.background
    readonly property color urgent: Commons.Color.bar.active
    readonly property string fontFamily: root.fontFamily
    readonly property string position: "right"
    readonly property bool vertical: true
    readonly property bool barHidden: root.barHidden
    readonly property bool sessionLocked: root.sessionLocked
    readonly property int barSize: root.deskbarWidth
    readonly property bool transparent: false
    readonly property bool foregroundAnimationEnabled: true
    readonly property var layoutConfig: ({})
    property var activePopout: null
    property var popoutCard: null

    function showTooltip(target, text) {}
    function hideTooltip(target) {}
    function registerClickTarget(target) {}
    function unregisterClickTarget(target) {}
    function run(command) {}

    function requestPopout(owner) {
      if (activePopout === owner) return
      if (activePopout) {
        if ("closeForPopoutSwitch" in activePopout) activePopout.closeForPopoutSwitch()
        else if ("close" in activePopout) activePopout.close()
      }
      activePopout = owner
    }

    function releasePopout(owner) {
      if (activePopout === owner) activePopout = null
    }

    function notePopoutCard(card) {
      popoutCard = card ? {
        screen: String(card.screen || ""),
        x: Number(card.x) || 0,
        y: Number(card.y) || 0,
        width: Number(card.width) || 0,
        height: Number(card.height) || 0
      } : null
    }

    function popoutCardFor(owner) { return null }
    function popoutAlignOf(owner) { return "start" }
    function switchPanelFrom(owner, direction) { return false }

    function targetBelongsToWindow(target, window) {
      var targetWin = target && target.QsWindow ? target.QsWindow.window : null
      return !!target && !!window && targetWin === window
    }

    function moduleWidgets(pluginId) {
      var id = String(pluginId || "")
      var out = []
      for (var i = 0; i < root.hostedPanelItems.length; i++) {
        var h = root.hostedPanelItems[i]
        if (h && h.pluginId === id && h.item) out.push(h.item)
      }
      return out
    }
  }

  // ---- Shared Haiku-styled header preferences menu (right-click leaf) ----
  PopupWindow {
    id: headerMenuPopup
    visible: root.headerMenuOpen && !root.sessionLocked && !!root.activeHeaderMenuWindow
    anchor.window: root.activeHeaderMenuWindow
    anchor.rect.x: 0
    anchor.rect.y: 2
    anchor.edges: Edges.Left
    anchor.gravity: Edges.Left
    color: "transparent"
    implicitWidth: 156
    implicitHeight: headerMenuCol.implicitHeight + 8

    BevelBox {
      anchors.fill: parent
      fillColor: Commons.Color.popups.background
      bevelWidth: 2

      Column {
        id: headerMenuCol
        anchors.fill: parent
        anchors.margins: 4
        spacing: 1

        // Toggle Always on top
        Item {
          width: headerMenuCol.width
          height: 22

          Rectangle {
            anchors.fill: parent
            color: onTopMouse.containsMouse
              ? Model.mixColor(Commons.Color.popups.background, Commons.Color.bar.active, 0.25)
              : "transparent"
          }

          Text {
            anchors.left: parent.left
            anchors.leftMargin: 8
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            renderType: Text.NativeRendering
            text: (root.alwaysOnTop ? "\u2713 " : "   ") + strings.t("menu.alwaysOnTop")
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Math.max(11, Style.font.body - 1)
            elide: Text.ElideRight
          }

          MouseArea {
            id: onTopMouse
            anchors.fill: parent
            hoverEnabled: true
            onClicked: {
              root.closeHeaderMenu()
              root.toggleAlwaysOnTop()
            }
          }
        }

        // Toggle Auto-raise
        Item {
          width: headerMenuCol.width
          height: 22

          Rectangle {
            anchors.fill: parent
            color: autoRaiseMouse.containsMouse
              ? Model.mixColor(Commons.Color.popups.background, Commons.Color.bar.active, 0.25)
              : "transparent"
          }

          Text {
            anchors.left: parent.left
            anchors.leftMargin: 8
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            renderType: Text.NativeRendering
            text: (root.autoRaise ? "\u2713 " : "   ") + strings.t("menu.autoRaise")
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Math.max(11, Style.font.body - 1)
            elide: Text.ElideRight
          }

          MouseArea {
            id: autoRaiseMouse
            anchors.fill: parent
            hoverEnabled: true
            onClicked: {
              root.closeHeaderMenu()
              root.toggleAutoRaise()
            }
          }
        }
      }
    }
  }

  // ---- Shared Haiku-styled plain-text tooltip popup ----
  property string activeTooltipText: ""
  property var activeTooltipWindow: null

  function showDeskbarTooltip(text, panelWin) {
    var clean = Model.sanitizeText(text, 96)
    if (!clean || !panelWin) {
      activeTooltipText = ""
      return
    }
    activeTooltipWindow = panelWin
    activeTooltipText = clean
  }

  function hideDeskbarTooltip() {
    activeTooltipText = ""
  }

  PopupWindow {
    id: tooltipPopup
    visible: root.activeTooltipText !== "" && !root.trayMenuOpen && !root.rowMenuOpen && !root.headerMenuOpen && !root.sessionLocked && !!root.activeTooltipWindow
    anchor.window: root.activeTooltipWindow
    anchor.rect.x: 0
    anchor.rect.y: 30
    anchor.edges: Edges.Left
    anchor.gravity: Edges.Left
    color: "transparent"
    implicitWidth: Math.min(240, tooltipLabel.implicitWidth + 14)
    implicitHeight: tooltipLabel.implicitHeight + 10

    Rectangle {
      anchors.fill: parent
      color: Commons.Color.tooltip.background
      border.width: 1
      border.color: Commons.Color.tooltip.border

      Text {
        id: tooltipLabel
        anchors.centerIn: parent
        width: Math.min(implicitWidth, 226)
        textFormat: Text.PlainText
        renderType: Text.NativeRendering
        text: root.activeTooltipText
        color: Commons.Color.tooltip.text
        font.family: Style.font.family
        font.pixelSize: Math.max(10, Style.font.body - 1)
        elide: Text.ElideRight
      }
    }
  }

  // ---- Shared tray context menu popup (QsMenuOpener with submenu stack) ----
  property bool trayMenuOpen: false
  property var activeTrayItem: null
  property var activeTrayWindow: null
  property var submenuStack: []
  readonly property int submenuDepth: submenuStack.length
  readonly property string currentSubmenuTitle: submenuDepth > 0 ? submenuStack[submenuDepth - 1].title : ""
  readonly property var currentMenuChildren: submenuDepth > 0
    ? submenuStack[submenuDepth - 1].opener.children
    : trayMenuOpener.children

  Component {
    id: submenuOpenerComponent
    QsMenuOpener {}
  }

  QsMenuOpener {
    id: trayMenuOpener
    menu: root.activeTrayItem ? root.activeTrayItem.menu : null
  }

  function resetTrayMenu() {
    var openers = submenuStack
    submenuStack = []
    for (var i = openers.length - 1; i >= 0; i--) openers[i].opener.destroy()
  }

  function closeTrayMenu() {
    trayMenuOpen = false
    resetTrayMenu()
    activeTrayItem = null
  }

  function openTrayMenu(item, panelWin) {
    if (!item || !item.menu) return
    closeRowMenu()
    closeHeaderMenu()
    resetTrayMenu()
    activeTrayItem = item
    activeTrayWindow = panelWin
    trayMenuOpen = true
  }

  function enterSubmenu(entry, title) {
    var opener = submenuOpenerComponent.createObject(root, { menu: entry })
    if (!opener) return
    var stack = submenuStack.slice()
    stack.push({ opener: opener, title: Model.sanitizeText(title, 60) })
    submenuStack = stack
  }

  function leaveSubmenu() {
    if (submenuStack.length === 0) return
    var stack = submenuStack.slice()
    var top = stack.pop()
    submenuStack = stack
    top.opener.destroy()
  }

  PopupWindow {
    id: trayMenuPopup
    visible: root.trayMenuOpen && !root.sessionLocked && !!root.activeTrayWindow
    anchor.window: root.activeTrayWindow
    anchor.rect.x: 0
    anchor.rect.y: 54
    anchor.edges: Edges.Left
    anchor.gravity: Edges.Left
    color: "transparent"
    implicitWidth: Math.min(240, Math.max(150, menuCol.implicitWidth + 10))
    implicitHeight: Math.min(360, menuCol.implicitHeight + 10)

    BevelBox {
      anchors.fill: parent
      fillColor: Commons.Color.popups.background
      bevelWidth: 2

      Flickable {
        anchors.fill: parent
        anchors.margins: 4
        contentWidth: width
        contentHeight: menuCol.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
          id: menuCol
          width: parent.width
          spacing: 1

          // Submenu back row
          Item {
            visible: root.submenuDepth > 0
            width: menuCol.width
            height: 22

            Rectangle {
              anchors.fill: parent
              color: backMouse.containsMouse ? root.headerHoverFill : "transparent"
            }

            Text {
              anchors.left: parent.left
              anchors.leftMargin: 6
              anchors.right: parent.right
              anchors.rightMargin: 6
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              renderType: Text.NativeRendering
              text: "\uf0d9 " + (root.currentSubmenuTitle || strings.t("tray.back"))
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Math.max(11, Style.font.body - 1)
              font.bold: true
              elide: Text.ElideRight
            }

            MouseArea {
              id: backMouse
              anchors.fill: parent
              hoverEnabled: true
              onClicked: root.leaveSubmenu()
            }
          }

          Repeater {
            model: root.currentMenuChildren

            Item {
              id: menuEntryItem
              required property var modelData
              width: menuCol.width
              height: modelData.isSeparator ? 6 : 22

              Rectangle {
                visible: menuEntryItem.modelData.isSeparator
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.margins: 4
                height: 1
                color: root.outerBorderColor
                opacity: 0.45
              }

              Rectangle {
                visible: !menuEntryItem.modelData.isSeparator
                anchors.fill: parent
                color: entryMouse.containsMouse && menuEntryItem.modelData.enabled
                  ? Model.mixColor(Commons.Color.popups.background, Commons.Color.bar.active, 0.25)
                  : "transparent"
              }

              Text {
                visible: !menuEntryItem.modelData.isSeparator
                anchors.left: parent.left
                anchors.leftMargin: 6
                anchors.right: subArrow.visible ? subArrow.left : parent.right
                anchors.rightMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                renderType: Text.NativeRendering
                text: Model.sanitizeText(menuEntryItem.modelData.text || "", 80)
                color: Commons.Color.popups.text
                opacity: menuEntryItem.modelData.enabled ? 1.0 : 0.45
                font.family: Style.font.family
                font.pixelSize: Math.max(11, Style.font.body - 1)
                elide: Text.ElideRight
              }

              Text {
                id: subArrow
                visible: !menuEntryItem.modelData.isSeparator && menuEntryItem.modelData.hasChildren
                anchors.right: parent.right
                anchors.rightMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                renderType: Text.NativeRendering
                text: "\uf0da"
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: 10
              }

              MouseArea {
                id: entryMouse
                visible: !menuEntryItem.modelData.isSeparator
                anchors.fill: parent
                hoverEnabled: true
                enabled: menuEntryItem.modelData.enabled
                onClicked: {
                  if (menuEntryItem.modelData.hasChildren) {
                    root.enterSubmenu(menuEntryItem.modelData, menuEntryItem.modelData.text || "")
                  } else {
                    menuEntryItem.modelData.triggered()
                    root.closeTrayMenu()
                  }
                }
              }
            }
          }
        }
      }
    }
  }

  // ---- One compact top-right Deskbar per connected screen ----
  Variants {
    model: Quickshell.screens

    PanelWindow {
      id: deskbarWindow
      required property var modelData
      screen: modelData

      visible: !root.barHidden && !root.sessionLocked

      anchors {
        top: true
        right: true
        left: false
        bottom: false
      }

      exclusionMode: ExclusionMode.Ignore
      exclusiveZone: 0

      WlrLayershell.layer: (root.alwaysOnTop || root.raised || root.anyPopupOpen) ? WlrLayer.Top : WlrLayer.Bottom
      WlrLayershell.namespace: "dorneles-deskbar"
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

      color: "transparent"

      readonly property int maxHeight: Math.max(120, Math.floor((screen ? screen.height : 900) - 24))
      readonly property int naturalHeight: headerButton.height + trayStrip.implicitHeight + windowList.implicitHeight + 1

      implicitWidth: root.deskbarWidth
      implicitHeight: Math.min(maxHeight, naturalHeight)

      // Outer 1px border on left & bottom (flush with top & right screen edges)
      Rectangle {
        anchors.fill: parent
        color: root.outerBorderColor

        HoverHandler {
          onHoveredChanged: root.deskbarHovered = hovered
        }

        Column {
          id: deskbarColumn
          anchors.top: parent.top
          anchors.right: parent.right
          anchors.left: parent.left
          anchors.bottom: parent.bottom
          anchors.leftMargin: 1
          anchors.bottomMargin: 1
          spacing: 0

          // 1. Top Haiku Leaf Header Button
          Item {
            id: headerButton
            width: deskbarColumn.width
            height: 28

            BevelBox {
              anchors.fill: parent
              sunken: leafMouse.pressed
              bevelWidth: 1
              fillColor: leafMouse.containsMouse && !leafMouse.pressed
                ? root.headerHoverFill
                : root.bgColor
              drawTop: true
              drawLeft: true
              drawRight: false
              drawBottom: true
            }

            Image {
              id: leafIcon
              anchors.centerIn: parent
              anchors.verticalCenterOffset: leafMouse.pressed ? 1 : 0
              anchors.horizontalCenterOffset: leafMouse.pressed ? 1 : 0
              height: 20
              width: 56
              sourceSize: Qt.size(63, 23)
              fillMode: Image.PreserveAspectFit
              smooth: true
              mipmap: true
              source: Qt.resolvedUrl("assets/deskbar_leaf.png")
            }

            MouseArea {
              id: leafMouse
              anchors.fill: parent
              hoverEnabled: true
              acceptedButtons: Qt.LeftButton | Qt.RightButton
              onClicked: function(mouse) {
                root.closeTrayMenu()
                root.closeRowMenu()
                if (mouse.button === Qt.RightButton) {
                  root.openHeaderMenu(deskbarWindow)
                } else {
                  root.closeHeaderMenu()
                  root.openOmarchyMenu("root")
                }
              }
            }
          }

          // 2. Compact Status / System Tray + Clock Strip
          TrayStrip {
            id: trayStrip
            width: deskbarColumn.width
            shell: root.shell
            strings: strings
            onTrayMenuRequested: function(trayItem, anchorItem) {
              root.hideDeskbarTooltip()
              if (root.trayMenuOpen && root.activeTrayItem === trayItem) {
                root.closeTrayMenu()
              } else {
                root.openTrayMenu(trayItem, deskbarWindow)
              }
            }
            onPanelRequested: function(pluginId) {
              root.toggleHostedPanel(pluginId, deskbarWindow)
            }
            onTooltipShown: function(text) {
              root.showDeskbarTooltip(text, deskbarWindow)
            }
            onTooltipHidden: root.hideDeskbarTooltip()
          }

          // Hidden anchor host for native Omarchy configuration panels
          // (Audio, Network, Bluetooth, Power) opened via right-click.
          Item {
            id: hostedPanelsAnchor
            width: 1
            height: 0
            clip: true
            opacity: 0

            Repeater {
              model: root.hostedPanelIds

              Loader {
                required property string modelData
                width: 1
                height: 1
                active: !!root.widgetComponentFor(modelData)
                sourceComponent: root.widgetComponentFor(modelData)
                onLoaded: {
                  if (!item) return
                  if ("bar" in item) item.bar = barFacade
                  if ("moduleName" in item) item.moduleName = modelData
                  if ("vertical" in item) item.vertical = true
                  if ("settings" in item) item.settings = ({})
                  root.registerHostedPanel(modelData, deskbarWindow, item)
                }
                Component.onDestruction: root.unregisterHostedPanel(modelData, deskbarWindow)
              }
            }
          }

          // 3. Vertical Open Apps, Windows & Herdr Agents List (scrollable on busy desktops)
          Flickable {
            id: windowFlick
            width: deskbarColumn.width
            height: Math.max(0, deskbarColumn.height - headerButton.height - trayStrip.height)
            contentWidth: width
            contentHeight: windowList.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            interactive: contentHeight > height

            WheelScroll {
              flickable: windowFlick
            }

            WindowListSection {
              id: windowList
              width: windowFlick.width
              panelWindow: deskbarWindow
              strings: strings
              herdrAgents: herdrBridge.items
              onTooltipShown: function(text) {
                root.showDeskbarTooltip(text, deskbarWindow)
              }
              onTooltipHidden: root.hideDeskbarTooltip()
              onHerdrAgentClicked: function(group, agent) {
                root.closeRowMenu()
                herdrBridge.focusItem(agent)
              }
              onContextMenuRequested: function(menuSpec) {
                root.openRowMenu(menuSpec, deskbarWindow)
              }
            }
          }
        }
      }
    }
  }

  // ---- Top-right hot-edge trigger for Auto-raise when Deskbar sits behind windows ----
  Variants {
    model: (!root.alwaysOnTop && root.autoRaise && !root.raised && !root.anyPopupOpen && !root.sessionLocked) ? Quickshell.screens : []

    PanelWindow {
      id: hotEdgeWindow
      required property var modelData
      screen: modelData

      anchors {
        top: true
        right: true
        left: false
        bottom: false
      }

      exclusionMode: ExclusionMode.Ignore
      exclusiveZone: 0

      WlrLayershell.layer: WlrLayer.Top
      WlrLayershell.namespace: "dorneles-deskbar-hot-edge"
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

      color: "transparent"
      implicitWidth: 4
      implicitHeight: 120

      Item {
        anchors.fill: parent

        HoverHandler {
          onHoveredChanged: if (hovered) root.raiseDeskbar()
        }
      }
    }
  }
}
