.pragma library

var MAX_WINDOWS = 64
var MAX_TRAY_ITEMS = 24
var MAX_HERDR_ITEMS = 32
var MAX_TITLE_LEN = 120

var COMMON_SUFFIXES = [
  " - Visual Studio Code",
  " — Mozilla Firefox",
  " - Mozilla Firefox",
  " — Zen Browser",
  " - Zen Browser",
  " - Google Chrome",
  " - Chromium",
  " - Brave",
  " - Vivaldi",
  " - Microsoft Edge",
  " - Ghostty",
  " - Alacritty",
  " - Kitty",
  " - Foot",
  " - WezTerm",
  " - Obsidian",
  " - Discord",
  " - Slack",
  " - Telegram Desktop"
]

function isLightColor(c) {
  if (!c) return true
  return (0.299 * c.r + 0.587 * c.g + 0.114 * c.b) > 0.5
}

function mixColor(a, b, t) {
  var clamped = Math.max(0, Math.min(1, t))
  return Qt.rgba(
    a.r + (b.r - a.r) * clamped,
    a.g + (b.g - a.g) * clamped,
    a.b + (b.b - a.b) * clamped,
    a.a + (b.a - a.a) * clamped
  )
}

function fade(fg, bg, amount) {
  var c = mixColor(fg, bg, amount)
  return Qt.rgba(c.r, c.g, c.b, 1.0)
}

function sanitizeText(value, maxLen) {
  var limit = maxLen && maxLen > 0 ? maxLen : MAX_TITLE_LEN
  var str = String(value === undefined || value === null ? "" : value)
  str = str.replace(/[\u0000-\u001F\u007F-\u009F\u202A-\u202E\u2066-\u2069]/g, " ")
  str = str.replace(/\s+/g, " ").trim()
  if (str.length > limit) str = str.slice(0, limit)
  return str
}

function stripMarkup(value, maxLen) {
  return sanitizeText(value, maxLen).replace(/[<>&]/g, "")
}

function validAddress(raw) {
  var normalized = "0x" + String(raw || "").replace(/^0x/i, "")
  return /^0x[0-9a-f]+$/i.test(normalized) ? normalized : ""
}

function validHerdrId(raw) {
  var s = String(raw || "").trim()
  return /^[A-Za-z0-9_-]{1,64}$/.test(s) ? s : ""
}

function isHerdrAppId(appId) {
  var lower = String(appId || "").toLowerCase()
  return lower === "herdr" || lower === "herdr-app" || lower.indexOf("herdr") !== -1
}

function cleanWindowTitle(rawTitle, appName) {
  var title = sanitizeText(rawTitle || "", MAX_TITLE_LEN)
  if (!title) return sanitizeText(appName || "Window", 60)

  var stripped = title
  for (var i = 0; i < COMMON_SUFFIXES.length; i++) {
    var suffix = COMMON_SUFFIXES[i]
    if (stripped.length > suffix.length &&
        stripped.slice(-suffix.length).toLowerCase() === suffix.toLowerCase()) {
      stripped = stripped.slice(0, stripped.length - suffix.length).trim()
      break
    }
  }

  var app = sanitizeText(appName || "", 60)
  if (app && stripped.length > app.length + 3) {
    var separators = [" - ", " — ", " – ", " | "]
    for (var j = 0; j < separators.length; j++) {
      var tail = separators[j] + app
      if (stripped.length > tail.length &&
          stripped.slice(-tail.length).toLowerCase() === tail.toLowerCase()) {
        stripped = stripped.slice(0, stripped.length - tail.length).trim()
        break
      }
    }
  }

  return stripped || title
}

function groupWindowsByApp(windows, desktopLookupFn, herdrAgents) {
  var order = []
  var byKey = Object.create(null)
  var count = Math.min(windows.length, MAX_WINDOWS)
  var agents = Array.isArray(herdrAgents) ? herdrAgents : []

  for (var i = 0; i < count; i++) {
    var win = windows[i]
    if (!win) continue
    var rawAppId = sanitizeText(win.appId || "", 80)
    var key = rawAppId ? rawAppId.toLowerCase() : ("window:" + win.address)
    if (!byKey[key]) {
      var entry = rawAppId && desktopLookupFn ? desktopLookupFn(rawAppId) : null
      var appName = entry && entry.name
        ? sanitizeText(entry.name, 60)
        : (rawAppId || "Window")
      var iconName = entry && entry.icon ? String(entry.icon) : rawAppId
      byKey[key] = {
        key: key,
        appId: rawAppId,
        appName: appName,
        iconName: iconName,
        isHerdr: isHerdrAppId(rawAppId),
        hasFocused: false,
        hasUrgent: false,
        allMinimized: true,
        windows: [],
        herdrAgents: []
      }
      order.push(byKey[key])
    }
    var group = byKey[key]
    group.windows.push(win)
    if (win.focused) group.hasFocused = true
    if (win.urgent) group.hasUrgent = true
    if (!win.minimized) group.allMinimized = false
  }

  for (var g = 0; g < order.length; g++) {
    var grp = order[g]
    if (grp.isHerdr && agents.length > 0) {
      grp.herdrAgents = agents.slice(0, MAX_HERDR_ITEMS)
    }

    // Deduplicate redundant single-window rows (e.g. "Herdr" -> "Herdr")
    // when there are no Herdr agent sub-rows and the window title matches appName.
    var hasAgents = grp.herdrAgents.length > 0
    if (hasAgents) {
      grp.showWindowChildren = grp.windows.length > 1
      grp.childCount = grp.herdrAgents.length + (grp.showWindowChildren ? grp.windows.length : 0)
      grp.collapsible = grp.childCount > 0
    } else if (grp.windows.length === 1) {
      var single = grp.windows[0]
      var rawTitle = single.toplevel ? String(single.toplevel.title || "") : ""
      var cleaned = cleanWindowTitle(rawTitle, grp.appName)
      var sameAsApp = !cleaned || cleaned.toLowerCase() === grp.appName.toLowerCase()
      grp.showWindowChildren = !sameAsApp
      grp.childCount = grp.showWindowChildren ? 1 : 0
      grp.collapsible = grp.showWindowChildren
    } else {
      grp.showWindowChildren = true
      grp.childCount = grp.windows.length
      grp.collapsible = grp.windows.length > 0
    }
  }

  return order
}

function parseHerdrLs(jsonText) {
  var out = []
  if (!jsonText || typeof jsonText !== "string") return out
  var data = null
  try {
    data = JSON.parse(jsonText)
  } catch (e) {
    return out
  }
  if (!data || !Array.isArray(data.spaces)) return out

  for (var s = 0; s < data.spaces.length && out.length < MAX_HERDR_ITEMS; s++) {
    var space = data.spaces[s]
    if (!space || !Array.isArray(space.tabs)) continue
    var spaceName = sanitizeText(space.name || "", 32)
    var spaceActive = space.active === true

    for (var t = 0; t < space.tabs.length && out.length < MAX_HERDR_ITEMS; t++) {
      var tab = space.tabs[t]
      if (!tab || !Array.isArray(tab.terminals)) continue
      var tabName = sanitizeText(tab.name || "", 24)
      var tabActive = spaceActive && tab.active === true

      for (var k = 0; k < tab.terminals.length && out.length < MAX_HERDR_ITEMS; k++) {
        var term = tab.terminals[k]
        if (!term) continue
        var termId = validHerdrId(term.terminal)
        var paneId = validHerdrId(term.pane)
        if (!termId && !paneId) continue

        var appName = sanitizeText(term.app || "", 32)
        var customName = sanitizeText(term.name || "", 48)
        var status = sanitizeText(term.status || "", 24).toLowerCase()
        var label = customName || appName || (spaceName ? (spaceName + " / " + tabName) : tabName) || termId
        var loc = spaceName ? (tabName && tabName !== "1" ? (spaceName + " / " + tabName) : spaceName) : tabName
        var displayTitle = customName
          ? customName
          : (appName && loc ? (appName + " · " + loc) : label)
        var tooltip = displayTitle + (status ? (" [" + status + "]") : "")

        out.push({
          id: termId || paneId,
          terminal: termId,
          pane: paneId,
          title: sanitizeText(displayTitle, 64),
          tooltip: sanitizeText(tooltip, 96),
          status: status,
          active: tabActive,
          isSubAgent: false
        })

        if (Array.isArray(term.sub_agents)) {
          for (var sub = 0; sub < term.sub_agents.length && out.length < MAX_HERDR_ITEMS; sub++) {
            var sa = term.sub_agents[sub]
            if (!sa) continue
            var saTerm = validHerdrId(sa.terminal || sa.id)
            if (!saTerm) continue
            var saName = sanitizeText(sa.name || sa.app || saTerm, 48)
            var saStatus = sanitizeText(sa.status || "", 24).toLowerCase()
            out.push({
              id: saTerm,
              terminal: saTerm,
              pane: paneId,
              title: sanitizeText(saName, 64),
              tooltip: sanitizeText(saName + (saStatus ? (" [" + saStatus + "]") : ""), 96),
              status: saStatus,
              active: false,
              isSubAgent: true
            })
          }
        }
      }
    }
  }

  return out
}
