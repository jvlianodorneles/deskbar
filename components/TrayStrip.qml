import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Networking
import Quickshell.Services.Pipewire
import Quickshell.Services.SystemTray
import Quickshell.Services.UPower
import qs.Commons
import qs.Commons as Commons
import "../DeskbarModel.js" as Model

// Compact Haiku Deskbar status strip: official Haiku SVG status indicators and
// SystemTray icons on the left, live clock on the right.
Item {
  id: root

  property var shell: null
  property var strings: null
  property bool use24Hour: false
  property bool showDate: false

  signal trayMenuRequested(var trayItem, var anchorItem)
  signal panelRequested(string pluginId)
  signal tooltipShown(string text)
  signal tooltipHidden()

  readonly property color bgColor: Commons.Color.bar.background
  readonly property color fgColor: Commons.Color.bar.text
  readonly property color activeColor: Commons.Color.bar.active
  readonly property color urgentColor: Commons.Color.urgent
  readonly property bool lightTheme: Model.isLightColor(bgColor)
  readonly property color stripFill: lightTheme
    ? Model.mixColor(bgColor, Qt.rgba(0, 0, 0, 1), 0.04)
    : Model.mixColor(bgColor, Qt.rgba(1, 1, 1, 1), 0.03)
  readonly property color hoverFill: lightTheme
    ? Model.mixColor(bgColor, Qt.rgba(0, 0, 0, 1), 0.10)
    : Model.mixColor(bgColor, Qt.rgba(1, 1, 1, 1), 0.10)

  // ---- 1. Audio / Volume (PipeWire native service) ----
  PwObjectTracker {
    objects: Pipewire.defaultAudioSink ? [Pipewire.defaultAudioSink] : []
  }

  readonly property var audioSink: Pipewire.defaultAudioSink
  readonly property bool hasAudio: !!(audioSink && audioSink.audio)
  readonly property bool audioMuted: !!(hasAudio && audioSink.audio.muted)
  readonly property real audioVolume: hasAudio && isFinite(audioSink.audio.volume) ? audioSink.audio.volume : 0
  readonly property int audioPercent: Math.max(0, Math.min(150, Math.round(audioVolume * 100)))
  readonly property url audioIconUrl: audioMuted || audioPercent === 0
    ? Qt.resolvedUrl("../assets/icons/Misc_Speaker_Box_Muted.svg")
    : Qt.resolvedUrl("../assets/icons/Misc_Speaker_Box.svg")
  readonly property string audioTooltip: strings
    ? (audioMuted ? strings.t("status.volumeMuted") : strings.t("status.volume")).arg(Commons.I18n.formatNumber(audioPercent))
    : ("Volume: " + audioPercent + "%")

  function toggleAudioMute() {
    if (root.hasAudio) root.audioSink.audio.muted = !root.audioSink.audio.muted
  }

  function stepAudioVolume(delta) {
    if (!root.hasAudio) return
    var next = Math.max(0, Math.min(1, root.audioVolume + delta))
    root.audioSink.audio.volume = next
    if (next > 0 && root.audioSink.audio.muted) root.audioSink.audio.muted = false
  }

  // ---- 2. Battery / Power (UPower native service) ----
  readonly property var batteryDevice: UPower.displayDevice
  readonly property bool hasBattery: !!(batteryDevice && batteryDevice.isPresent)
  readonly property int batteryPercent: hasBattery && isFinite(batteryDevice.percentage)
    ? Math.max(0, Math.min(100, Math.round(batteryDevice.percentage * 100))) : 0
  readonly property bool batteryCharging: hasBattery && batteryDevice.state === UPowerDeviceState.Charging
  readonly property url batteryIconUrl: {
    if (!batteryCharging && batteryPercent <= 10) return Qt.resolvedUrl("../assets/icons/Battery_Critical.svg")
    if (!batteryCharging && batteryPercent <= 25) return Qt.resolvedUrl("../assets/icons/Battery_Low.svg")
    return Qt.resolvedUrl("../assets/icons/App_PowerStatus.svg")
  }
  readonly property string batteryTooltip: strings
    ? (batteryCharging ? strings.t("status.batteryCharging") : strings.t("status.battery")).arg(Commons.I18n.formatNumber(batteryPercent))
    : ("Battery: " + batteryPercent + "%")

  // ---- 3. Wi-Fi / Network (Quickshell.Networking native service) ----
  readonly property bool wifiEnabled: !!Networking.wifiEnabled
  readonly property var netDevices: Networking.devices && Networking.devices.values ? Networking.devices.values : []
  readonly property var wiredDevice: {
    for (var i = 0; i < netDevices.length; i++) {
      if (netDevices[i] && netDevices[i].type === DeviceType.Wired) return netDevices[i]
    }
    return null
  }
  readonly property var wifiDevice: {
    for (var i = 0; i < netDevices.length; i++) {
      if (netDevices[i] && netDevices[i].type === DeviceType.Wifi) return netDevices[i]
    }
    return null
  }
  readonly property bool wiredConnected: !!(wiredDevice && wiredDevice.connected)
  readonly property string connectedWifiSsid: {
    if (!wifiDevice || !wifiDevice.networks || !wifiDevice.networks.values) return ""
    var nets = wifiDevice.networks.values
    for (var i = 0; i < nets.length; i++) {
      if (nets[i] && nets[i].connected) return Model.sanitizeText(nets[i].ssid || "", 48)
    }
    return ""
  }
  readonly property bool wifiConnected: !!(connectedWifiSsid || (wifiDevice && wifiDevice.connected))
  readonly property bool networkOnline: wiredConnected || wifiConnected
  readonly property url networkIconUrl: networkOnline
    ? Qt.resolvedUrl("../assets/icons/Tray_Network.svg")
    : (wifiEnabled ? Qt.resolvedUrl("../assets/icons/Tray_Network_ready.svg") : Qt.resolvedUrl("../assets/icons/Tray_Network_no_connection.svg"))
  readonly property string networkTooltip: {
    if (wiredConnected) return strings ? strings.t("status.ethernet") : "Ethernet: Connected"
    if (connectedWifiSsid) return strings ? strings.t("status.wifiConnected").arg(connectedWifiSsid) : ("Wi-Fi: " + connectedWifiSsid)
    if (wifiEnabled) return strings ? strings.t("status.wifiOn") : "Wi-Fi: On"
    return strings ? strings.t("status.wifiOff") : "Wi-Fi: Off"
  }

  // ---- 4. Bluetooth (Quickshell.Bluetooth native service) ----
  readonly property var btAdapter: Bluetooth.defaultAdapter
  readonly property bool hasBluetooth: !!btAdapter
  readonly property bool btEnabled: !!(btAdapter && btAdapter.enabled)
  readonly property int btConnectedCount: {
    var devs = Bluetooth.devices && Bluetooth.devices.values ? Bluetooth.devices.values : []
    var count = 0
    for (var i = 0; i < devs.length; i++) {
      if (devs[i] && devs[i].connected) count++
    }
    return count
  }
  readonly property string btTooltip: {
    if (btConnectedCount > 0) return strings ? strings.t("status.btConnected").arg(Commons.I18n.formatNumber(btConnectedCount)) : ("Bluetooth: " + btConnectedCount + " connected")
    if (btEnabled) return strings ? strings.t("status.btOn") : "Bluetooth: On"
    return strings ? strings.t("status.btOff") : "Bluetooth: Off"
  }

  // ---- 5. Omarchy first-party status services ----
  readonly property var nightLightService: root.shell && typeof root.shell.firstPartyServiceFor === "function"
    ? root.shell.firstPartyServiceFor("omarchy.nightlight") : null
  readonly property var idleService: root.shell && typeof root.shell.firstPartyServiceFor === "function"
    ? root.shell.firstPartyServiceFor("omarchy.idle") : null
  readonly property var notifService: root.shell && typeof root.shell.firstPartyServiceFor === "function"
    ? root.shell.firstPartyServiceFor("omarchy.notifications") : null

  readonly property bool nightLightActive: !!(nightLightService && nightLightService.active)
  readonly property bool stayAwakeActive: !!(idleService && idleService.inhibited)
  readonly property bool dndActive: !!(notifService && notifService.dnd)

  // ---- 6. SystemTray items ----
  readonly property var visibleTrayItems: {
    var raw = SystemTray.items.values
    var out = []
    for (var i = 0; i < raw.length && out.length < Model.MAX_TRAY_ITEMS; i++) {
      var item = raw[i]
      if (!item || item.status === Status.Passive) continue
      out.push(item)
    }
    return out
  }

  // ---- 7. Live Clock ----
  readonly property var formatLocale: Qt.locale(Commons.I18n.formatLocale)
  readonly property string clockText: {
    var fmt = root.showDate ? "d MMM" : (root.use24Hour ? "HH:mm" : "h:mm AP")
    return wallClock.date.toLocaleString(root.formatLocale, fmt)
  }

  function safeTrayIconSource(icon) {
    var s = String(icon || "")
    if (!s) return ""
    if (s.indexOf("image://") === 0) return s
    // Reject arbitrary file:// or http:// URLs; resolve bare icon names via theme
    if (s.indexOf("://") !== -1) return ""
    return Quickshell.iconPath(s, "application-x-executable")
  }

  function iconIsSymbolic(icon) {
    var name = String(icon || "").split("?")[0]
    return name.slice(-9) === "-symbolic"
  }

  function trayTooltipText(item) {
    if (!item) return ""
    return Model.sanitizeText(item.tooltipTitle || item.title || item.id || "", 80)
  }

  implicitHeight: Math.max(24, Math.max(leftFlow.implicitHeight, clockLabel.implicitHeight) + 8)

  WallClock {
    id: wallClock
    step: 60000
  }

  BevelBox {
    anchors.fill: parent
    fillColor: root.stripFill
    sunken: false
    bevelWidth: 1
    drawTop: true
    drawLeft: true
    drawRight: false
    drawBottom: true
  }

  // Left side: official Haiku SVG status indicators + SystemTray icons (Haiku Replicants)
  Flow {
    id: leftFlow
    anchors.left: parent.left
    anchors.leftMargin: 4
    anchors.right: clockBox.left
    anchors.rightMargin: 3
    anchors.verticalCenter: parent.verticalCenter
    spacing: 2

    // Volume indicator (left-click mute, wheel volume, right-click omarchy.audio panel)
    Item {
      id: audioCell
      visible: root.hasAudio
      width: 18
      height: 18

      Rectangle {
        anchors.fill: parent
        color: audioMouse.containsMouse ? root.hoverFill : "transparent"
      }

      Image {
        anchors.centerIn: parent
        width: 15
        height: 15
        sourceSize: Qt.size(32, 32)
        fillMode: Image.PreserveAspectFit
        smooth: true
        mipmap: true
        source: root.audioIconUrl
        opacity: root.audioMuted ? 0.65 : 1.0
      }

      MouseArea {
        id: audioMouse
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onEntered: root.tooltipShown(root.audioTooltip)
        onExited: root.tooltipHidden()
        onClicked: function(mouse) {
          if (mouse.button === Qt.RightButton) {
            root.tooltipHidden()
            root.panelRequested("omarchy.audio")
          } else {
            root.toggleAudioMute()
            if (containsMouse) root.tooltipShown(root.audioTooltip)
          }
        }
        onWheel: function(wheel) {
          root.stepAudioVolume(wheel.angleDelta.y > 0 ? 0.05 : -0.05)
          if (containsMouse) root.tooltipShown(root.audioTooltip)
        }
      }
    }

    // Network / Wi-Fi indicator (left-click toggle Wi-Fi, right-click omarchy.network panel)
    Item {
      id: netCell
      width: 18
      height: 18

      Rectangle {
        anchors.fill: parent
        color: netMouse.containsMouse ? root.hoverFill : "transparent"
      }

      Image {
        anchors.centerIn: parent
        width: 15
        height: 15
        sourceSize: Qt.size(32, 32)
        fillMode: Image.PreserveAspectFit
        smooth: true
        mipmap: true
        source: root.networkIconUrl
        opacity: root.networkOnline ? 1.0 : 0.72
      }

      MouseArea {
        id: netMouse
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onEntered: root.tooltipShown(root.networkTooltip)
        onExited: root.tooltipHidden()
        onClicked: function(mouse) {
          if (mouse.button === Qt.RightButton) {
            root.tooltipHidden()
            root.panelRequested("omarchy.network")
          } else {
            Util.execArgv(["/usr/bin/omarchy-network-wifi", root.wifiEnabled ? "off" : "on"])
          }
        }
      }
    }

    // Bluetooth indicator (left-click toggle power, right-click omarchy.bluetooth panel)
    Item {
      id: btCell
      visible: root.hasBluetooth
      width: 18
      height: 18

      Rectangle {
        anchors.fill: parent
        color: btMouse.containsMouse ? root.hoverFill : "transparent"
      }

      Image {
        anchors.centerIn: parent
        width: 15
        height: 15
        sourceSize: Qt.size(32, 32)
        fillMode: Image.PreserveAspectFit
        smooth: true
        mipmap: true
        source: Qt.resolvedUrl("../assets/icons/Prefs_Bluetooth.svg")
        opacity: root.btEnabled ? 1.0 : 0.42
      }

      // Subtle connected badge dot
      Rectangle {
        visible: root.btConnectedCount > 0
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 1
        width: 5
        height: 5
        radius: 3
        color: root.activeColor
        border.width: 1
        border.color: root.bgColor
      }

      MouseArea {
        id: btMouse
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onEntered: root.tooltipShown(root.btTooltip)
        onExited: root.tooltipHidden()
        onClicked: function(mouse) {
          if (mouse.button === Qt.RightButton) {
            root.tooltipHidden()
            root.panelRequested("omarchy.bluetooth")
          } else if (root.btAdapter) {
            root.btAdapter.enabled = !root.btAdapter.enabled
          }
        }
      }
    }

    // Battery indicator (left-click cycles power profile, right-click omarchy.power panel)
    Item {
      id: batCell
      visible: root.hasBattery
      width: 18
      height: 18

      Rectangle {
        anchors.fill: parent
        color: batMouse.containsMouse ? root.hoverFill : "transparent"
      }

      Image {
        anchors.centerIn: parent
        width: 15
        height: 15
        sourceSize: Qt.size(32, 32)
        fillMode: Image.PreserveAspectFit
        smooth: true
        mipmap: true
        source: root.batteryIconUrl
      }

      // Subtle charging indicator dot
      Rectangle {
        visible: root.batteryCharging
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 1
        width: 5
        height: 5
        radius: 3
        color: root.activeColor
        border.width: 1
        border.color: root.bgColor
      }

      MouseArea {
        id: batMouse
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onEntered: root.tooltipShown(root.batteryTooltip)
        onExited: root.tooltipHidden()
        onClicked: function(mouse) {
          if (mouse.button === Qt.RightButton) {
            root.tooltipHidden()
            root.panelRequested("omarchy.power")
          } else {
            Util.execArgv(["/usr/bin/omarchy-powerprofiles-cycle"])
          }
        }
      }
    }

    // Subtle built-in status badges when active (Night Light, Stay Awake, DND)
    Item {
      visible: root.nightLightActive
      width: 16
      height: 18

      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        renderType: Text.NativeRendering
        text: "\uf186"
        color: root.activeColor
        font.family: Style.font.family
        font.pixelSize: 11
      }

      MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        onEntered: root.tooltipShown(strings ? strings.t("status.nightLight") : "Night Light: On")
        onExited: root.tooltipHidden()
      }
    }

    Item {
      visible: root.stayAwakeActive
      width: 16
      height: 18

      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        renderType: Text.NativeRendering
        text: "\uf0f4"
        color: root.activeColor
        font.family: Style.font.family
        font.pixelSize: 11
      }

      MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        onEntered: root.tooltipShown(strings ? strings.t("status.stayAwake") : "Stay Awake: On")
        onExited: root.tooltipHidden()
      }
    }

    Item {
      visible: root.dndActive
      width: 16
      height: 18

      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        renderType: Text.NativeRendering
        text: "\uf1f6"
        color: root.activeColor
        font.family: Style.font.family
        font.pixelSize: 11
      }

      MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        onEntered: root.tooltipShown(strings ? strings.t("status.dnd") : "Do Not Disturb: On")
        onExited: root.tooltipHidden()
      }
    }

    // SystemTray app icons
    Repeater {
      model: root.visibleTrayItems

      Item {
        id: trayCell
        required property var modelData
        width: 18
        height: 18

        Rectangle {
          anchors.fill: parent
          color: trayMouse.containsMouse ? root.hoverFill : "transparent"
        }

        Image {
          id: trayImg
          anchors.centerIn: parent
          width: 15
          height: 15
          sourceSize: Qt.size(32, 32)
          smooth: true
          mipmap: true
          source: root.safeTrayIconSource(trayCell.modelData.icon)
          visible: !root.iconIsSymbolic(trayCell.modelData.icon)
        }

        MultiEffect {
          anchors.fill: trayImg
          source: trayImg
          visible: root.iconIsSymbolic(trayCell.modelData.icon) && trayImg.status === Image.Ready
          colorization: 1.0
          colorizationColor: root.fgColor
        }

        MouseArea {
          id: trayMouse
          anchors.fill: parent
          hoverEnabled: true
          acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
          onEntered: {
            var tip = root.trayTooltipText(trayCell.modelData)
            if (tip) root.tooltipShown(tip)
          }
          onExited: root.tooltipHidden()
          onClicked: function(mouse) {
            root.tooltipHidden()
            if (mouse.button === Qt.RightButton) {
              if (!trayCell.modelData.hasMenu) {
                var itemId = Model.sanitizeText(trayCell.modelData.id || "", 128)
                if (itemId) Util.execArgv(["/usr/bin/omarchy-tray-context-menu", itemId])
              } else {
                root.trayMenuRequested(trayCell.modelData, trayCell)
              }
            } else if (mouse.button === Qt.MiddleButton) {
              if (typeof trayCell.modelData.secondaryActivate === "function")
                trayCell.modelData.secondaryActivate()
            } else {
              if (trayCell.modelData.onlyMenu && trayCell.modelData.hasMenu)
                root.trayMenuRequested(trayCell.modelData, trayCell)
              else if (typeof trayCell.modelData.activate === "function")
                trayCell.modelData.activate()
            }
          }
        }
      }
    }
  }

  // Right side: live clock
  Item {
    id: clockBox
    anchors.right: parent.right
    anchors.rightMargin: 4
    anchors.top: parent.top
    anchors.topMargin: 3
    width: clockLabel.implicitWidth + 6
    height: Math.max(18, clockLabel.implicitHeight + 2)

    Rectangle {
      anchors.fill: parent
      color: clockMouse.containsMouse ? root.hoverFill : "transparent"
    }

    Text {
      id: clockLabel
      anchors.centerIn: parent
      textFormat: Text.PlainText
      renderType: Text.NativeRendering
      text: root.clockText
      color: root.fgColor
      font.family: Style.font.family
      font.pixelSize: Math.max(10, Style.font.body - 1)
    }

    MouseArea {
      id: clockMouse
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      onEntered: if (strings) root.tooltipShown(strings.t("clock.tooltip"))
      onExited: root.tooltipHidden()
      onClicked: function(mouse) {
        if (mouse.button === Qt.RightButton) root.showDate = !root.showDate
        else {
          root.showDate = false
          root.use24Hour = !root.use24Hour
        }
      }
    }
  }
}
