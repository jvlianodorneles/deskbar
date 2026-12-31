import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import "../DeskbarModel.js" as Model

// Haiku-style horizontal top-left desktop icons row with the iconic vertical
// disk-usage gauge bar on the Omaiku hard-drive icon and dynamic empty/full Trash.
Item {
  id: root

  property var shell: null
  property var strings: null
  property bool sessionLocked: false

  readonly property string homeDir: Quickshell.env("HOME") || ""
  readonly property string xdgDataHome: Quickshell.env("XDG_DATA_HOME") || (homeDir ? (homeDir + "/.local/share") : "")
  readonly property string trashDir: xdgDataHome ? (xdgDataHome + "/Trash/files") : ""
  readonly property string themeIconsDir: homeDir ? ("file://" + homeDir + "/.local/state/omarchy/current/theme/icons/") : ""
  readonly property int maxDfBytes: 4096
  readonly property int maxTrashBytes: 1024
  readonly property int maxBrowserBytes: 512

  property int diskUsedPercent: -1
  property string dfBuffer: ""
  property int dfBytes: 0
  property bool dfOverflow: false

  property bool trashFull: false
  property bool trashFound: false
  property int trashBytes: 0
  property bool trashOverflow: false

  property string browserLabel: "Browser"
  property string browserBuffer: ""
  property int browserBytes: 0
  property bool browserOverflow: false

  property string selectedId: ""
  property string hoveredTileTip: ""
  property int hoveredTileX: 8
  property var hoveredTileWindow: null

  readonly property var desktopItems: [
    { id: "disk", label: "Omarchy", icon: "drive-harddisk", hasGauge: true },
    { id: "home", label: "home", icon: "user-home", hasGauge: false },
    { id: "trash", label: "Trash", icon: root.trashFull ? "user-trash-full" : "user-trash", hasGauge: false },
    { id: "terminal", label: "Terminal", icon: "omarchy-terminal", hasGauge: false },
    { id: "browser", label: root.browserLabel, icon: "omarchy-browser", hasGauge: false },
    { id: "settings", label: "Preferences", icon: "preferences-system", hasGauge: false }
  ]

  function resolveDesktopIcon(iconName, useFallback) {
    if (!useFallback && root.themeIconsDir && /^[a-z0-9-]+$/.test(iconName)) {
      return root.themeIconsDir + iconName + ".svg"
    }
    if (iconName === "user-trash-full") return Qt.resolvedUrl("../assets/icons/Trash_Full.svg")
    if (iconName === "user-trash") return Qt.resolvedUrl("../assets/icons/Trash_Empty.svg")
    return Quickshell.iconPath(iconName, "application-x-executable")
  }

  function gaugeFillColor(pct) {
    if (pct >= 90) return "#d92b2b"
    if (pct >= 75) return "#e5a93c"
    return "#00b800"
  }

  function launchItem(itemId) {
    if (itemId === "disk") {
      Util.execArgv(["/usr/bin/xdg-open", "/"])
    } else if (itemId === "home" && root.homeDir) {
      Util.execArgv(["/usr/bin/xdg-open", root.homeDir])
    } else if (itemId === "trash" && root.trashDir) {
      Util.execArgv(["/usr/bin/xdg-open", root.trashDir])
      trashRefreshSoon.restart()
    } else if (itemId === "terminal") {
      Util.execArgv(["/usr/bin/omarchy-launch-terminal"])
    } else if (itemId === "browser") {
      Util.execArgv(["/usr/bin/omarchy-launch-browser"])
    } else if (itemId === "settings") {
      var payload = JSON.stringify({ menu: "setup" })
      if (root.shell && typeof root.shell.toggle === "function") {
        if (root.shell.toggle("omarchy.menu", payload)) return
      }
      Util.execArgv(["/usr/bin/omarchy-shell", "shell", "toggle", "omarchy.menu", payload])
    }
  }

  function parseDfOutput(text) {
    if (!text) return -1
    var lines = String(text).split(/\r?\n/)
    for (var i = 1; i < lines.length; i++) {
      var line = lines[i].trim()
      if (!line) continue
      var m = line.match(/\s(\d{1,3})%\s/)
      if (m) {
        var val = parseInt(m[1], 10)
        if (isFinite(val)) return Math.max(0, Math.min(100, val))
      }
    }
    return -1
  }

  function refreshDiskUsage() {
    if (root.sessionLocked || dfProc.running) return
    dfBuffer = ""
    dfBytes = 0
    dfOverflow = false
    dfProc.running = true
    dfDeadline.restart()
  }

  function refreshTrashState() {
    if (root.sessionLocked || !root.trashDir || trashProc.running) return
    trashFound = false
    trashBytes = 0
    trashOverflow = false
    trashProc.running = true
    trashDeadline.restart()
  }

  function refreshDefaultBrowser() {
    if (browserProc.running) return
    browserBuffer = ""
    browserBytes = 0
    browserOverflow = false
    browserProc.running = true
    browserDeadline.restart()
  }

  function resolveBrowserLabel(desktopFile) {
    var raw = String(desktopFile || "").trim().replace(/\.desktop$/i, "")
    if (!raw || !/^[A-Za-z0-9._-]{1,128}$/.test(raw)) return "Browser"
    var entry = DesktopEntries.heuristicLookup(raw)
    if (entry && entry.name) return Model.sanitizeText(entry.name, 48)
    return Model.sanitizeText(raw, 48) || "Browser"
  }

  function stopAllProcs() {
    dfDeadline.stop()
    dfKillTimer.stop()
    trashDeadline.stop()
    trashKillTimer.stop()
    trashRefreshSoon.stop()
    browserDeadline.stop()
    browserKillTimer.stop()
    if (dfProc.running) dfProc.signal(15)
    if (trashProc.running) trashProc.signal(15)
    if (browserProc.running) browserProc.signal(15)
  }

  Component.onCompleted: {
    refreshDiskUsage()
    refreshTrashState()
    refreshDefaultBrowser()
  }
  Component.onDestruction: stopAllProcs()

  Timer {
    id: dfRefreshTimer
    interval: 60000
    repeat: true
    running: !root.sessionLocked
    onTriggered: root.refreshDiskUsage()
  }

  Timer {
    id: trashRefreshTimer
    interval: 15000
    repeat: true
    running: !root.sessionLocked
    onTriggered: root.refreshTrashState()
  }

  Timer {
    id: trashRefreshSoon
    interval: 2000
    repeat: false
    onTriggered: root.refreshTrashState()
  }

  Timer {
    id: dfDeadline
    interval: 4000
    repeat: false
    onTriggered: {
      if (dfProc.running) {
        root.dfOverflow = true
        dfProc.signal(15)
        dfKillTimer.restart()
      }
    }
  }

  Timer {
    id: dfKillTimer
    interval: 500
    repeat: false
    onTriggered: {
      if (dfProc.running) dfProc.signal(9)
    }
  }

  Timer {
    id: trashDeadline
    interval: 4000
    repeat: false
    onTriggered: {
      if (trashProc.running) {
        root.trashOverflow = true
        trashProc.signal(15)
        trashKillTimer.restart()
      }
    }
  }

  Timer {
    id: trashKillTimer
    interval: 500
    repeat: false
    onTriggered: {
      if (trashProc.running) trashProc.signal(9)
    }
  }

  Timer {
    id: browserDeadline
    interval: 4000
    repeat: false
    onTriggered: {
      if (browserProc.running) {
        root.browserOverflow = true
        browserProc.signal(15)
        browserKillTimer.restart()
      }
    }
  }

  Timer {
    id: browserKillTimer
    interval: 500
    repeat: false
    onTriggered: {
      if (browserProc.running) browserProc.signal(9)
    }
  }

  // One-shot bounded default web browser lookup
  Process {
    id: browserProc
    command: ["/usr/bin/omarchy-cmd-default-browser"]
    running: false

    stdout: SplitParser {
      splitMarker: ""
      onRead: function(chunk) {
        if (root.browserOverflow) return
        var s = String(chunk || "")
        root.browserBytes += s.length
        if (root.browserBytes > root.maxBrowserBytes) {
          root.browserOverflow = true
          root.browserBuffer = ""
          browserProc.signal(15)
          browserKillTimer.restart()
          return
        }
        root.browserBuffer += s
      }
    }

    onExited: function(code, status) {
      browserDeadline.stop()
      browserKillTimer.stop()
      if (!root.browserOverflow && code === 0) {
        var resolved = root.resolveBrowserLabel(root.browserBuffer)
        if (resolved) root.browserLabel = resolved
      }
      root.browserBuffer = ""
    }
  }

  // Bounded `/` disk usage reader
  Process {
    id: dfProc
    command: ["/usr/bin/df", "-P", "/"]
    running: false

    stdout: SplitParser {
      splitMarker: ""
      onRead: function(chunk) {
        if (root.dfOverflow) return
        var s = String(chunk || "")
        root.dfBytes += s.length
        if (root.dfBytes > root.maxDfBytes) {
          root.dfOverflow = true
          root.dfBuffer = ""
          dfProc.signal(15)
          dfKillTimer.restart()
          return
        }
        root.dfBuffer += s
      }
    }

    onExited: function(code, status) {
      dfDeadline.stop()
      dfKillTimer.stop()
      if (!root.dfOverflow && code === 0) {
        var parsed = root.parseDfOutput(root.dfBuffer)
        if (parsed >= 0) root.diskUsedPercent = parsed
      }
      root.dfBuffer = ""
    }
  }

  // Bounded Trash emptiness check (stops at first entry via -quit)
  Process {
    id: trashProc
    command: root.trashDir ? ["/usr/bin/find", root.trashDir, "-mindepth", "1", "-maxdepth", "1", "-print", "-quit"] : []
    running: false

    stdout: SplitParser {
      splitMarker: ""
      onRead: function(chunk) {
        if (root.trashOverflow) return
        var s = String(chunk || "")
        root.trashBytes += s.length
        if (root.trashBytes > root.maxTrashBytes) {
          root.trashOverflow = true
          trashProc.signal(15)
          trashKillTimer.restart()
          return
        }
        if (s.trim().length > 0) root.trashFound = true
      }
    }

    onExited: function(code, status) {
      trashDeadline.stop()
      trashKillTimer.stop()
      if (root.trashOverflow) return
      root.trashFull = (code === 0 && root.trashFound)
    }
  }

  // Plain-text Haiku yellow tooltip for disk usage and Trash state on hover
  PopupWindow {
    id: tileTipPopup
    visible: root.hoveredTileTip !== "" && !root.sessionLocked && !!root.hoveredTileWindow
    anchor.window: root.hoveredTileWindow
    anchor.rect.x: root.hoveredTileX
    anchor.rect.y: 92
    anchor.edges: Edges.Bottom
    anchor.gravity: Edges.Bottom
    color: "transparent"
    implicitWidth: Math.min(220, tileTipLabel.implicitWidth + 14)
    implicitHeight: tileTipLabel.implicitHeight + 10

    Rectangle {
      anchors.fill: parent
      color: Commons.Color.tooltip.background
      border.width: 1
      border.color: Commons.Color.tooltip.border

      Text {
        id: tileTipLabel
        anchors.centerIn: parent
        textFormat: Text.PlainText
        renderType: Text.NativeRendering
        text: root.hoveredTileTip
        color: Commons.Color.tooltip.text
        font.family: Style.font.family
        font.pixelSize: Math.max(10, Style.font.body - 1)
      }
    }
  }

  Variants {
    model: Quickshell.screens

    PanelWindow {
      id: desktopIconsWindow
      required property var modelData
      screen: modelData

      visible: !root.sessionLocked

      anchors {
        top: true
        left: true
        right: false
        bottom: false
      }

      margins {
        top: 14
        left: 16
      }

      exclusionMode: ExclusionMode.Normal
      exclusiveZone: 0

      WlrLayershell.layer: WlrLayer.Bottom
      WlrLayershell.namespace: "dorneles-deskbar-desktop-icons"
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

      color: "transparent"
      implicitWidth: iconsRow.implicitWidth + 8
      implicitHeight: iconsRow.implicitHeight + 8

      mask: Region {
        item: iconsRow
      }

      Row {
        id: iconsRow
        x: 4
        y: 4
        spacing: 6

        Repeater {
          model: root.desktopItems

          Item {
            id: tile
            required property var modelData
            readonly property bool selected: root.selectedId === modelData.id

            width: 92
            height: 82

            // Subtle hover highlight
            Rectangle {
              anchors.fill: parent
              radius: 2
              color: tileMouse.containsMouse && !tile.selected ? Qt.rgba(1, 1, 1, 0.12) : "transparent"
            }

            // Icon box (50x44)
            Item {
              id: iconBox
              anchors.top: parent.top
              anchors.topMargin: 2
              anchors.horizontalCenter: parent.horizontalCenter
              width: 50
              height: 44

              Image {
                id: iconImg
                property string iconKey: tile.modelData.icon
                property bool fallback: false
                onIconKeyChanged: fallback = false
                anchors.centerIn: parent
                anchors.horizontalCenterOffset: tile.modelData.hasGauge ? -4 : 0
                width: 40
                height: 40
                sourceSize: Qt.size(64, 64)
                fillMode: Image.PreserveAspectFit
                smooth: true
                mipmap: true
                source: root.resolveDesktopIcon(iconKey, fallback)
                onStatusChanged: if (status === Image.Error && !fallback) fallback = true
              }

              // Iconic Haiku vertical disk-usage gauge on the right edge of Omaiku drive icon
              Item {
                id: diskGauge
                visible: tile.modelData.hasGauge && root.diskUsedPercent >= 0
                anchors.right: parent.right
                anchors.rightMargin: 2
                anchors.verticalCenter: parent.verticalCenter
                width: 10
                height: 36

                // Crisp drop shadow (right & bottom)
                Rectangle {
                  x: 1
                  y: 1
                  width: 9
                  height: 35
                  color: Qt.rgba(0, 0, 0, 0.45)
                }

                // Translucent vertical glass tube with dark 1px border
                Rectangle {
                  id: gaugeTube
                  x: 0
                  y: 0
                  width: 9
                  height: 35
                  border.width: 1
                  border.color: "#333333"
                  gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: Qt.rgba(0.92, 0.95, 0.97, 0.78) }
                    GradientStop { position: 0.55; color: Qt.rgba(0.83, 0.86, 0.89, 0.74) }
                    GradientStop { position: 1.0; color: Qt.rgba(0.71, 0.75, 0.79, 0.72) }
                  }

                  // Usage fill rising from bottom
                  Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: 1
                    height: Math.max(2, Math.round((gaugeTube.height - 2) * (Math.max(0, Math.min(100, root.diskUsedPercent)) / 100.0)))
                    color: root.gaugeFillColor(root.diskUsedPercent)

                    // Subtle glossy highlight along left inner edge
                    Rectangle {
                      anchors.left: parent.left
                      anchors.top: parent.top
                      anchors.bottom: parent.bottom
                      width: 2
                      color: Qt.rgba(1, 1, 1, 0.28)
                    }
                  }
                }
              }
            }

            // Label pill with crisp Haiku selection highlight, 2-line wrap & drop shadow
            Item {
              id: labelWrap
              anchors.top: iconBox.bottom
              anchors.topMargin: 2
              anchors.horizontalCenter: parent.horizontalCenter
              width: Math.min(tile.width, Math.ceil(labelText.paintedWidth) + 10)
              height: Math.ceil(labelText.paintedHeight) + 4

              Rectangle {
                anchors.fill: parent
                color: tile.selected ? Commons.Color.bar.active : "transparent"
                border.width: tile.selected ? 1 : 0
                border.color: Qt.rgba(0, 0, 0, 0.5)
              }

              // Text shadow for legibility on wallpaper
              Text {
                visible: !tile.selected
                anchors.centerIn: parent
                anchors.horizontalCenterOffset: 1
                anchors.verticalCenterOffset: 1
                width: tile.width - 6
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                textFormat: Text.PlainText
                renderType: Text.NativeRendering
                text: tile.modelData.label
                color: Qt.rgba(0, 0, 0, 0.85)
                font.family: Style.font.family
                font.pixelSize: Math.max(11, Style.font.body - 1)
              }

              Text {
                id: labelText
                anchors.centerIn: parent
                width: tile.width - 6
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                textFormat: Text.PlainText
                renderType: Text.NativeRendering
                text: tile.modelData.label
                color: "#ffffff"
                font.family: Style.font.family
                font.pixelSize: Math.max(11, Style.font.body - 1)
              }
            }

            MouseArea {
              id: tileMouse
              anchors.fill: parent
              hoverEnabled: true
              acceptedButtons: Qt.LeftButton
              onEntered: {
                if (tile.modelData.hasGauge && root.diskUsedPercent >= 0) {
                  root.hoveredTileWindow = desktopIconsWindow
                  root.hoveredTileX = Math.max(4, Math.round(tile.x))
                  root.hoveredTileTip = root.strings
                    ? root.strings.t("desktop.diskUsage").arg(Commons.I18n.formatNumber(root.diskUsedPercent))
                    : ("Omarchy — " + root.diskUsedPercent + "% used")
                } else if (tile.modelData.id === "trash") {
                  root.hoveredTileWindow = desktopIconsWindow
                  root.hoveredTileX = Math.max(4, Math.round(tile.x))
                  root.hoveredTileTip = root.strings
                    ? root.strings.t(root.trashFull ? "desktop.trashFull" : "desktop.trashEmpty")
                    : (root.trashFull ? "Trash — Full" : "Trash — Empty")
                } else if (labelText.truncated) {
                  root.hoveredTileWindow = desktopIconsWindow
                  root.hoveredTileX = Math.max(4, Math.round(tile.x))
                  root.hoveredTileTip = tile.modelData.label
                }
              }
              onExited: {
                root.hoveredTileTip = ""
              }
              onClicked: root.selectedId = tile.modelData.id
              onDoubleClicked: {
                root.selectedId = tile.modelData.id
                root.hoveredTileTip = ""
                root.launchItem(tile.modelData.id)
              }
            }
          }
        }
      }
    }
  }
}
