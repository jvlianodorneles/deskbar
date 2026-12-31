# Haiku Deskbar (`dorneles.deskbar`)

A compact Haiku / BeOS-style Deskbar bar plugin for [Omarchy Shell](https://omarchy.org).

![Haiku Deskbar preview](preview.png)

> **Companion Theme:** Designed to pair with **[Omaiku](https://github.com/jvlianodorneles/omaiku)** (the BeOS / Haiku *Vintage Machines* theme for Omarchy) for the full BeOS/Haiku desktop experience:
> ```bash
> omarchy theme install https://github.com/jvlianodorneles/omaiku
> omarchy theme set "Omaiku"
> ```

## Features

- **Compact Top-Right Deskbar with Haiku Layering & Auto-Raise**:
  - Anchored strictly at `top` and `right` (`164px` wide), auto-growing and shrinking vertically based on open windows, with `exclusiveZone: 0` so windows are never squeezed and smooth `Flickable` + `WheelScroll` overflow handling on busy desktops.
  - Sits behind normal/floating windows (`WlrLayer.Bottom`) by default like Haiku OS, and automatically raises to `WlrLayer.Top` when bumping the `4×120px` top-right hot-edge (lowering cleanly after a `350ms` grace period once unhovered and no popup/panel is open).
- **Haiku Leaf Header & Preferences Menu**:
  - Official blue Haiku leaf (`assets/deskbar_leaf.png`) centered in a crisp beveled button.
  - **Left-click** toggles the Omarchy menu (`omarchy.menu`).
  - **Right-click** opens a beveled preferences menu to toggle **Always on top** and **Auto-raise** (persisted in `~/.config/omarchy/shell.json` under `bar.deskbarAlwaysOnTop` and `bar.deskbarAutoRaise` via `shell.mutateShellConfig`).
- **Status Replicants & Live Clock Strip**:
  - Official Haiku HVIF SVG icons (`assets/icons/`) driven by native Quickshell services (zero polling):
    - **Audio / Volume** (`Pipewire`): left-click mute/unmute, mouse wheel ±5% volume, right-click opens native `omarchy.audio` panel.
    - **Wi-Fi / Ethernet** (`Networking`): left-click toggles Wi-Fi (`/usr/bin/omarchy-network-wifi`), right-click opens native `omarchy.network` panel.
    - **Bluetooth** (`Bluetooth`): shown when an adapter is present; left-click toggles adapter power, right-click opens native `omarchy.bluetooth` panel.
    - **Battery / Power** (`UPower`): shown when a battery is present; left-click cycles power profiles (`/usr/bin/omarchy-powerprofiles-cycle`), right-click opens native `omarchy.power` panel.
  - Active Omarchy status badges (Night Light, Stay Awake, Do Not Disturb), `SystemTray` app icons with `QsMenuOpener` context menus (including nested submenus), and Haiku-styled hover tooltips.
  - Live `WallClock` on the right (left-click toggles 12h/24h format, right-click toggles date).
- **Grouped Open Windows & Live Herdr Agents**:
  - Lists open apps and windows across all workspaces with subtle workspace badges (`1`, `2`, …), minimized indicators, and `Commons.Color.urgent` attention highlights.
  - Deduplicates redundant single-window rows (`App → App`), strips noisy trailing app suffixes (`- Visual Studio Code`, `— Mozilla Firefox`, etc.), shows `(N)` count badges on collapsed multi-row groups, and displays full titles in hover tooltips.
  - When `herdr-app` is open, streams live Herdr agents/tabs as child rows under the `Herdr` group via `hc events` + `herdr-app ls` (degrading silently if absent); clicking an agent row focuses Herdr and jumps straight to that agent/pane.
  - **Left-click** focuses/raises (or restores/jumps workspaces), **middle-click** closes, and **right-click** opens a beveled Haiku context menu (`Focus`, `Minimize`/`Restore`, `Expand`/`Collapse`, `Close`, `Close All`).
- **Horizontal Haiku Desktop Icons, Disk Gauge & Dynamic Trash**:
  - Renders `Omarchy`, `home`, `Trash`, `Terminal`, the system's default web browser (resolved once on startup via `/usr/bin/omarchy-cmd-default-browser`), and `Preferences` in a horizontal top-left row (`WlrLayer.Bottom`), with single-click selection, 2-line wrapped labels, and double-click launching.
  - **Haiku Disk-Usage Gauge**: Vertical translucent glass gauge bar on the right edge of the `Omarchy` drive icon displaying live `/` usage (green `<75%`, amber `75–89%`, red `>=90%`, via bounded `/usr/bin/df -P /` every 60s, paused when locked).
  - **Dynamic Empty/Full Trash**: Switches automatically between `user-trash.svg` and `user-trash-full.svg` (checked via bounded `/usr/bin/find ... -quit` every 15s, paused when locked).
- **Live Theme Support**: Uses `Commons.Color` and luminance-aware 1px/2px Haiku bevels that pair with the `Omaiku` theme (including its native `backgrounds/intros/1-omarchy-haiku.mp4` wallpaper intro) and stay readable on dark themes.

## Installation

1. Install the plugin and switch to it:

```bash
omarchy plugin install https://github.com/jvlianodorneles/deskbar
omarchy bar use dorneles.deskbar
```

2. **(Optional) Disable built-in vertical desktop icons** so they do not overlap the horizontal Haiku desktop icons row — add `"omarchy.desktop-icons"` to `disabledPlugins` in `~/.config/omarchy/shell.json`:

```json
"disabledPlugins": [
  "omarchy.desktop-icons"
]
```

3. **(Optional) Keep bottom-layer Deskbar & icons above wallpaper intro covers** in `~/.config/hypr/looknfeel.lua` (prevents flicker when switching to wallpapers with native intro videos):

```lua
hl.layer_rule({
  name = "dorneles-deskbar-desktop-icons-order",
  match = { namespace = "^(dorneles-deskbar-desktop-icons|dorneles-deskbar)$" },
  order = -10,
  no_anim = true,
  animation = "none",
})
hl.layer_rule({
  name = "omarchy-background-bottom-order",
  match = { namespace = "^omarchy-background$" },
  order = 10,
})
```

Then run `hyprctl reload` and `omarchy-restart-shell`.

## Switching Bars

Switch to Haiku Deskbar:

```bash
omarchy bar use dorneles.deskbar
```

Switch back to the default Omarchy bar (`omarchy.bar`):

```bash
omarchy bar reset
```

## Uninstallation

1. Restore the default Omarchy bar:

```bash
omarchy bar reset
```

2. Remove the plugin:

```bash
omarchy plugin remove dorneles.deskbar
# or:
rm -rf ~/.config/omarchy/plugins/dorneles.deskbar
```

3. If you added `"omarchy.desktop-icons"` to `disabledPlugins` in `~/.config/omarchy/shell.json`, remove it to restore Omarchy's built-in vertical desktop icons.
4. If you added the optional `hl.layer_rule` snippet to `~/.config/hypr/looknfeel.lua`, remove it and run `hyprctl reload`.

## Security & Privacy

- Makes no network requests at runtime (all Haiku icons are bundled locally in `assets/`).
- Renders all dynamic text (`window titles`, `app names`, `Herdr agent labels`, `tray menu labels`, `desktop icon labels`, `tooltips`) with `textFormat: Text.PlainText` and `renderType: Text.NativeRendering`.
- Uses native Quickshell / Hyprland APIs, bounded `SplitParser` reads with strict byte caps and deadlines (no `StdioCollector`, no `sh -c`/`bash -c`, no `FileView`), and fixed-argv `Util.execArgv` calls with strictly validated window addresses (`^0x[0-9a-f]+$`) and Herdr IDs (`^[A-Za-z0-9_-]{1,64}$`).
- Persists only Deskbar's `Always on top` / `Auto-raise` flags via `shell.mutateShellConfig`; never edits other user config files automatically.

## License

Licensed under the [MIT License](LICENSE).
