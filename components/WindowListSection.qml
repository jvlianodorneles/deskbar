import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.Commons
import qs.Commons as Commons
import "../DeskbarModel.js" as Model

// Vertical Haiku-style grouped application, window, and Herdr agent list.
// Shows windows across workspaces with subtle workspace badges, deduplicates
// redundant single-window rows, strips noisy suffixes, highlights urgent windows,
// and emits signals for hover tooltips and Haiku-style right-click context menus.
Item {
  id: root

  property var panelWindow: null
  property var strings: null
  property var herdrAgents: []
  property var collapsedApps: ({})

  signal tooltipShown(string text)
  signal tooltipHidden()
  signal herdrAgentClicked(var group, var agent)
  signal contextMenuRequested(var menuSpec)

  readonly property var monitor: panelWindow && panelWindow.screen
    ? Hyprland.monitorFor(panelWindow.screen)
    : Hyprland.focusedMonitor
  readonly property int workspaceId: monitor && monitor.activeWorkspace ? monitor.activeWorkspace.id : -1

  readonly property color bgColor: Commons.Color.bar.background
  readonly property color fgColor: Commons.Color.bar.text
  readonly property color activeColor: Commons.Color.bar.active
  readonly property color urgentColor: Commons.Color.urgent
  readonly property bool lightTheme: Model.isLightColor(bgColor)
  readonly property color mutedFg: Model.fade(fgColor, bgColor, 0.45)
  readonly property color hoverFill: lightTheme
    ? Model.mixColor(bgColor, Qt.rgba(0, 0, 0, 1), 0.10)
    : Model.mixColor(bgColor, Qt.rgba(1, 1, 1, 1), 0.10)
  readonly property color activeFill: lightTheme
    ? Model.mixColor(bgColor, activeColor, 0.18)
    : Model.mixColor(bgColor, activeColor, 0.28)
  readonly property color urgentFill: lightTheme
    ? Model.mixColor(bgColor, urgentColor, 0.18)
    : Model.mixColor(bgColor, urgentColor, 0.28)
  readonly property color dividerColor: lightTheme
    ? Model.mixColor(bgColor, Qt.rgba(0, 0, 0, 1), 0.22)
    : Model.mixColor(bgColor, Qt.rgba(0, 0, 0, 1), 0.45)
  readonly property color childSurface: lightTheme
    ? Model.mixColor(bgColor, Qt.rgba(1, 1, 1, 1), 0.35)
    : Model.mixColor(bgColor, Qt.rgba(0, 0, 0, 1), 0.15)
  readonly property color badgeBg: lightTheme
    ? Model.mixColor(bgColor, Qt.rgba(0, 0, 0, 1), 0.14)
    : Model.mixColor(bgColor, Qt.rgba(1, 1, 1, 1), 0.14)
  readonly property color miniTabColor: lightTheme ? "#ffd026" : activeColor

  // Register with Omarchy's MinimizedWindows tracker so minimized windows can
  // always be restored when clicked in the Deskbar.
  QtObject {
    id: minimizedTracker
    property bool bringsBack: true
    Component.onCompleted: MinimizedWindows.add(minimizedTracker)
    Component.onDestruction: MinimizedWindows.remove(minimizedTracker)
  }

  readonly property var openWindows: {
    var out = []
    var toplevels = Hyprland.toplevels.values
    for (var i = 0; i < toplevels.length && out.length < Model.MAX_WINDOWS; i++) {
      var ht = toplevels[i]
      var toplevel = ht ? ht.wayland : null
      var workspace = ht ? ht.workspace : null
      if (!toplevel || !workspace) continue
      var minimized = String(workspace.name) === "special:minimized"
      if (toplevel.parent && !minimized) continue
      var regularWs = workspace.id > 0
      var overlaid = toplevel.activated && workspace.id < 0 && workspace.monitor === root.monitor
      if (!minimized && !regularWs && !overlaid) continue
      var addr = Model.validAddress(ht.address)
      if (!addr) continue
      var isUrgent = Boolean(ht.urgent || (ht.lastIpcObject && ht.lastIpcObject.urgent))
      out.push({
        address: addr,
        appId: String(toplevel.appId || ""),
        workspaceId: workspace.id,
        workspaceName: Model.sanitizeText(workspace.name || String(workspace.id), 12),
        minimized: minimized,
        focused: !minimized && toplevel.activated,
        urgent: isUrgent,
        toplevel: toplevel
      })
    }
    return out
  }

  readonly property var appGroups: Model.groupWindowsByApp(openWindows, function(appId) {
    return DesktopEntries.heuristicLookup(appId)
  }, root.herdrAgents)

  function isCollapsed(key) {
    return root.collapsedApps && root.collapsedApps[key] === true
  }

  function toggleCollapsed(key) {
    var next = {}
    for (var k in root.collapsedApps) {
      if (root.collapsedApps[k] === true) next[k] = true
    }
    next[key] = !next[key]
    root.collapsedApps = next
  }

  function rawWindowTitle(win) {
    if (!win || !win.toplevel) return ""
    return Model.sanitizeText(win.toplevel.title || win.appId || "Window", Model.MAX_TITLE_LEN)
  }

  function displayWindowTitle(win, appName) {
    return Model.cleanWindowTitle(rawWindowTitle(win), appName)
  }

  function agentStatusColor(status) {
    if (status === "working" || status === "running") return root.activeColor
    if (status === "waiting" || status === "needs_input" || status === "error" || status === "failed") return root.urgentColor
    return root.mutedFg
  }

  function bringForward(win) {
    if (!win) return
    var addr = Model.validAddress(win.address)
    if (!addr) return
    var at = "window = \"address:" + addr + "\""
    if (win.minimized) {
      if (root.workspaceId < 1) return
      Hyprland.dispatch("hl.dsp.window.move({ workspace = \"" + root.workspaceId + "\", " + at + " })")
    }
    Hyprland.dispatch("hl.dsp.focus({ " + at + " })")
    Hyprland.dispatch("function()\n  local window = hl.get_window(\"address:" + addr + "\")\n  if window and window.floating then\n    hl.dispatch(hl.dsp.window.alter_zorder({ mode = \"top\", window = window }))\n  end\nend")
  }

  function minimizeWindow(win) {
    if (!win) return
    var addr = Model.validAddress(win.address)
    if (!addr) return
    Util.execArgv(["/usr/bin/omarchy-hyprland-window-minimize", addr])
  }

  function closeWindow(win) {
    if (win && win.toplevel) win.toplevel.close()
  }

  function closeAllInGroup(group) {
    if (!group || !Array.isArray(group.windows)) return
    for (var i = 0; i < group.windows.length; i++) {
      if (group.windows[i] && group.windows[i].toplevel) group.windows[i].toplevel.close()
    }
  }

  implicitHeight: listColumn.implicitHeight

  Column {
    id: listColumn
    width: parent.width
    spacing: 0

    Repeater {
      model: root.appGroups

      Column {
        id: groupColumn
        required property var modelData
        width: listColumn.width
        spacing: 0

        readonly property bool expanded: !root.isCollapsed(modelData.key)
        readonly property var primaryWin: modelData.windows.length > 0 ? modelData.windows[0] : null
        readonly property bool showSingleWsBadge: !modelData.showWindowChildren && primaryWin
          && !primaryWin.minimized && primaryWin.workspaceId > 0
          && primaryWin.workspaceId !== root.workspaceId

        // App group header row
        Item {
          id: appRow
          width: groupColumn.width
          height: 23

          Rectangle {
            anchors.fill: parent
            color: appMouse.containsMouse
              ? root.hoverFill
              : (groupColumn.modelData.hasUrgent
                ? root.urgentFill
                : (groupColumn.modelData.hasFocused ? root.activeFill : root.bgColor))
          }

          // Urgent left accent bar
          Rectangle {
            visible: groupColumn.modelData.hasUrgent
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: 2
            color: root.urgentColor
          }

          // Top hairline highlight & bottom divider matching Haiku Deskbar rows
          Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: 1
            color: root.lightTheme ? Qt.rgba(1, 1, 1, 0.55) : Qt.rgba(1, 1, 1, 0.06)
          }
          Rectangle {
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            height: 1
            color: root.dividerColor
          }

          Image {
            id: appIcon
            anchors.left: parent.left
            anchors.leftMargin: 5
            anchors.verticalCenter: parent.verticalCenter
            width: 15
            height: 15
            sourceSize: Qt.size(32, 32)
            smooth: true
            mipmap: true
            opacity: groupColumn.modelData.allMinimized ? 0.55 : 1.0
            source: Quickshell.iconPath(groupColumn.modelData.iconName || groupColumn.modelData.appId, "application-x-executable")
          }

          Text {
            id: appLabel
            anchors.left: appIcon.right
            anchors.leftMargin: 5
            anchors.right: rightMeta.left
            anchors.rightMargin: 3
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            renderType: Text.NativeRendering
            text: groupColumn.modelData.appName
            color: groupColumn.modelData.allMinimized ? root.mutedFg : root.fgColor
            font.family: Style.font.family
            font.pixelSize: Math.max(11, Style.font.body - 1)
            font.bold: groupColumn.modelData.hasFocused || groupColumn.modelData.hasUrgent
            elide: Text.ElideRight
          }

          Row {
            id: rightMeta
            anchors.right: parent.right
            anchors.rightMargin: 3
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2

            // Workspace pill for deduplicated single-window groups on another workspace
            Rectangle {
              visible: groupColumn.showSingleWsBadge
              anchors.verticalCenter: parent.verticalCenter
              width: Math.max(14, singleWsText.implicitWidth + 6)
              height: 13
              radius: 2
              color: root.badgeBg

              Text {
                id: singleWsText
                anchors.centerIn: parent
                textFormat: Text.PlainText
                renderType: Text.NativeRendering
                text: groupColumn.primaryWin ? groupColumn.primaryWin.workspaceName : ""
                color: root.mutedFg
                font.family: Style.font.family
                font.pixelSize: 9
              }
            }

            // Collapsed count badge (N) when multi-row group is collapsed
            Text {
              visible: groupColumn.modelData.collapsible && !groupColumn.expanded && groupColumn.modelData.childCount > 1
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              renderType: Text.NativeRendering
              text: "(" + Commons.I18n.formatNumber(groupColumn.modelData.childCount) + ")"
              color: root.mutedFg
              font.family: Style.font.family
              font.pixelSize: 9
            }

            // Expand/collapse chevron (only when group has child rows)
            Item {
              id: chevronBox
              visible: groupColumn.modelData.collapsible
              width: 14
              height: 18

              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                renderType: Text.NativeRendering
                text: groupColumn.expanded ? "\uf0d7" : "\uf0da"
                color: root.mutedFg
                font.family: Style.font.family
                font.pixelSize: 10
              }
            }
          }

          MouseArea {
            id: appMouse
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
            onEntered: {
              if (!groupColumn.modelData.showWindowChildren && groupColumn.primaryWin) {
                var tip = root.rawWindowTitle(groupColumn.primaryWin)
                if (tip && tip !== groupColumn.modelData.appName) root.tooltipShown(tip)
              } else if (appLabel.truncated) {
                root.tooltipShown(groupColumn.modelData.appName)
              }
            }
            onExited: root.tooltipHidden()
            onClicked: function(mouse) {
              root.tooltipHidden()
              if (mouse.button === Qt.RightButton) {
                root.contextMenuRequested({
                  kind: "group",
                  group: groupColumn.modelData,
                  expanded: groupColumn.expanded,
                  section: root
                })
              } else if (mouse.button === Qt.MiddleButton) {
                if (groupColumn.primaryWin) root.closeWindow(groupColumn.primaryWin)
              } else if (groupColumn.modelData.collapsible && mouse.x >= rightMeta.x - 2) {
                root.toggleCollapsed(groupColumn.modelData.key)
              } else if (groupColumn.primaryWin) {
                root.bringForward(groupColumn.primaryWin)
              }
            }
          }
        }

        // Indented Herdr live agent/tab rows under Herdr group
        Repeater {
          model: groupColumn.expanded ? groupColumn.modelData.herdrAgents : []

          Item {
            id: agentRow
            required property var modelData
            width: groupColumn.width
            height: 21

            Rectangle {
              anchors.fill: parent
              color: agentMouse.containsMouse
                ? root.hoverFill
                : (agentRow.modelData.active ? root.activeFill : root.childSurface)
            }

            Rectangle {
              anchors.bottom: parent.bottom
              anchors.left: parent.left
              anchors.right: parent.right
              height: 1
              color: root.dividerColor
              opacity: 0.65
            }

            // Status dot matching Herdr agent state
            Rectangle {
              id: statusDot
              anchors.left: parent.left
              anchors.leftMargin: agentRow.modelData.isSubAgent ? 18 : 11
              anchors.verticalCenter: parent.verticalCenter
              width: 7
              height: 7
              radius: 4
              color: root.agentStatusColor(agentRow.modelData.status)
              border.width: 1
              border.color: root.lightTheme ? Qt.rgba(0, 0, 0, 0.35) : Qt.rgba(0, 0, 0, 0.65)
            }

            Text {
              id: agentTitle
              anchors.left: statusDot.right
              anchors.leftMargin: 6
              anchors.right: parent.right
              anchors.rightMargin: 5
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              renderType: Text.NativeRendering
              text: agentRow.modelData.title
              color: root.fgColor
              font.family: Style.font.family
              font.pixelSize: Math.max(10, Style.font.body - 1)
              font.bold: agentRow.modelData.active
              elide: Text.ElideRight
            }

            MouseArea {
              id: agentMouse
              anchors.fill: parent
              hoverEnabled: true
              acceptedButtons: Qt.LeftButton | Qt.RightButton
              onEntered: if (agentRow.modelData.tooltip) root.tooltipShown(agentRow.modelData.tooltip)
              onExited: root.tooltipHidden()
              onClicked: function(mouse) {
                root.tooltipHidden()
                if (mouse.button === Qt.RightButton) {
                  if (groupColumn.primaryWin) {
                    root.contextMenuRequested({
                      kind: "window",
                      window: groupColumn.primaryWin,
                      group: groupColumn.modelData,
                      section: root
                    })
                  }
                } else {
                  if (groupColumn.primaryWin) root.bringForward(groupColumn.primaryWin)
                  root.herdrAgentClicked(groupColumn.modelData, agentRow.modelData)
                }
              }
            }
          }
        }

        // Indented child window rows under expanded app group
        Repeater {
          model: groupColumn.expanded && groupColumn.modelData.showWindowChildren ? groupColumn.modelData.windows : []

          Item {
            id: winRow
            required property var modelData
            width: groupColumn.width
            height: 21

            readonly property bool focused: !modelData.minimized && modelData.toplevel.activated
            readonly property bool otherWorkspace: !modelData.minimized && modelData.workspaceId > 0 && modelData.workspaceId !== root.workspaceId

            Rectangle {
              anchors.fill: parent
              color: winMouse.containsMouse
                ? root.hoverFill
                : (winRow.modelData.urgent
                  ? root.urgentFill
                  : (winRow.focused ? root.activeFill : root.childSurface))
            }

            // Urgent left accent bar
            Rectangle {
              visible: winRow.modelData.urgent
              anchors.left: parent.left
              anchors.top: parent.top
              anchors.bottom: parent.bottom
              width: 2
              color: root.urgentColor
            }

            Rectangle {
              anchors.bottom: parent.bottom
              anchors.left: parent.left
              anchors.right: parent.right
              height: 1
              color: root.dividerColor
              opacity: 0.65
            }

            // Tiny Haiku-style window glyph (white/surface frame with yellow/accent/urgent tab)
            Item {
              id: miniWinIcon
              anchors.left: parent.left
              anchors.leftMargin: 11
              anchors.verticalCenter: parent.verticalCenter
              width: 12
              height: 11
              opacity: winRow.modelData.minimized ? 0.45 : 1.0

              Rectangle {
                x: 0
                y: 0
                width: 6
                height: 3
                color: winRow.modelData.urgent
                  ? root.urgentColor
                  : (winRow.focused ? root.miniTabColor : root.mutedFg)
                border.width: 1
                border.color: root.lightTheme ? "#666666" : "#222222"
              }
              Rectangle {
                x: 0
                y: 2
                width: 12
                height: 9
                color: root.lightTheme ? "#f4f4f4" : Model.mixColor(root.bgColor, Qt.rgba(1, 1, 1, 1), 0.14)
                border.width: 1
                border.color: root.lightTheme ? "#666666" : "#222222"
              }
            }

            Text {
              id: winTitle
              anchors.left: miniWinIcon.right
              anchors.leftMargin: 5
              anchors.right: wsPill.visible ? wsPill.left : parent.right
              anchors.rightMargin: wsPill.visible ? 4 : 5
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              renderType: Text.NativeRendering
              text: root.displayWindowTitle(winRow.modelData, groupColumn.modelData.appName)
              color: winRow.modelData.minimized ? root.mutedFg : root.fgColor
              font.family: Style.font.family
              font.pixelSize: Math.max(10, Style.font.body - 1)
              font.bold: winRow.focused || winRow.modelData.urgent
              elide: Text.ElideRight
            }

            // Subtle workspace pill when window belongs to another workspace
            Rectangle {
              id: wsPill
              visible: winRow.otherWorkspace
              anchors.right: parent.right
              anchors.rightMargin: 4
              anchors.verticalCenter: parent.verticalCenter
              width: Math.max(14, wsPillText.implicitWidth + 6)
              height: 13
              radius: 2
              color: root.badgeBg

              Text {
                id: wsPillText
                anchors.centerIn: parent
                textFormat: Text.PlainText
                renderType: Text.NativeRendering
                text: winRow.modelData.workspaceName
                color: root.mutedFg
                font.family: Style.font.family
                font.pixelSize: 9
              }
            }

            MouseArea {
              id: winMouse
              anchors.fill: parent
              hoverEnabled: true
              acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
              onEntered: {
                var full = root.rawWindowTitle(winRow.modelData)
                if (full) root.tooltipShown(full)
              }
              onExited: root.tooltipHidden()
              onClicked: function(mouse) {
                root.tooltipHidden()
                if (mouse.button === Qt.MiddleButton) {
                  root.closeWindow(winRow.modelData)
                } else if (mouse.button === Qt.RightButton) {
                  root.contextMenuRequested({
                    kind: "window",
                    window: winRow.modelData,
                    group: groupColumn.modelData,
                    section: root
                  })
                } else {
                  root.bringForward(winRow.modelData)
                }
              }
            }
          }
        }
      }
    }
  }
}
