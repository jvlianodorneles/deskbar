import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import "../DeskbarModel.js" as Model

// Event-driven, security-hardened bridge to `herdr-app` and `hc`.
// Only activates when a Herdr window is open; uses SplitParser with strict
// byte ceilings and deadlines (no StdioCollector, no sh -c/bash -c).
Item {
  id: root
  visible: false

  property bool active: false
  property var items: []

  readonly property string homeDir: Quickshell.env("HOME") || ""
  readonly property string herdrAppBin: homeDir ? (homeDir + "/.local/bin/herdr-app") : ""
  readonly property string hcBin: homeDir ? (homeDir + "/.local/bin/hc") : ""
  readonly property int maxLsBytes: 131072
  readonly property int maxEventFailures: 5

  property string lsBuffer: ""
  property int lsBytes: 0
  property bool lsOverflow: false
  property int eventFailures: 0

  onActiveChanged: {
    if (active) {
      eventFailures = 0
      requestRefresh()
      startEvents()
    } else {
      stopAll()
      items = []
    }
  }

  Component.onDestruction: stopAll()

  function stopAll() {
    refreshDebounce.stop()
    eventsBackoff.stop()
    lsDeadline.stop()
    if (eventsProc.running) eventsProc.signal(15)
    if (lsProc.running) lsProc.signal(15)
  }

  function startEvents() {
    if (!root.active || !root.hcBin || root.eventFailures >= root.maxEventFailures) return
    if (!eventsProc.running) eventsProc.running = true
  }

  function requestRefresh() {
    if (!root.active || !root.herdrAppBin) return
    refreshDebounce.restart()
  }

  function runLs() {
    if (!root.active || !root.herdrAppBin || lsProc.running) return
    lsBuffer = ""
    lsBytes = 0
    lsOverflow = false
    lsProc.running = true
    lsDeadline.restart()
  }

  function focusItem(agentItem) {
    if (!agentItem || !root.herdrAppBin) return
    var termId = Model.validHerdrId(agentItem.terminal)
    var paneId = Model.validHerdrId(agentItem.pane)
    if (termId) {
      Util.execArgv([root.herdrAppBin, "do", "agent.focus", "--terminal", termId])
    } else if (paneId) {
      Util.execArgv([root.herdrAppBin, "do", "pane.focus", "--pane", paneId])
    }
  }

  Timer {
    id: refreshDebounce
    interval: 250
    repeat: false
    onTriggered: root.runLs()
  }

  Timer {
    id: lsDeadline
    interval: 4000
    repeat: false
    onTriggered: {
      if (lsProc.running) {
        root.lsOverflow = true
        lsProc.signal(15)
        lsKillTimer.restart()
      }
    }
  }

  Timer {
    id: lsKillTimer
    interval: 500
    repeat: false
    onTriggered: {
      if (lsProc.running) lsProc.signal(9)
    }
  }

  Timer {
    id: eventsBackoff
    interval: 3000
    repeat: false
    onTriggered: root.startEvents()
  }

  // Push-based event stream: discards chunk text immediately and schedules a
  // debounced `herdr-app ls` refresh (zero line buffering, zero fast polling).
  Process {
    id: eventsProc
    command: root.hcBin ? [root.hcBin, "events"] : []
    running: false

    stdout: SplitParser {
      splitMarker: ""
      onRead: function(chunk) {
        root.eventFailures = 0
        root.requestRefresh()
      }
    }

    onExited: function(code, status) {
      if (!root.active) return
      root.eventFailures = root.eventFailures + 1
      if (root.eventFailures < root.maxEventFailures) {
        eventsBackoff.interval = Math.min(30000, 2000 * root.eventFailures)
        eventsBackoff.restart()
      }
    }
  }

  // Bounded snapshot reader for `herdr-app ls`.
  Process {
    id: lsProc
    command: root.herdrAppBin ? [root.herdrAppBin, "ls"] : []
    running: false

    stdout: SplitParser {
      splitMarker: ""
      onRead: function(chunk) {
        if (root.lsOverflow) return
        var s = String(chunk || "")
        root.lsBytes += s.length
        if (root.lsBytes > root.maxLsBytes) {
          root.lsOverflow = true
          root.lsBuffer = ""
          lsProc.signal(15)
          lsKillTimer.restart()
          return
        }
        root.lsBuffer += s
      }
    }

    onExited: function(code, status) {
      lsDeadline.stop()
      lsKillTimer.stop()
      if (!root.active || root.lsOverflow || code !== 0) {
        root.lsBuffer = ""
        if (!root.active) root.items = []
        return
      }
      root.items = Model.parseHerdrLs(root.lsBuffer)
      root.lsBuffer = ""
    }
  }
}
