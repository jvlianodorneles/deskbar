# Haiku Deskbar (`dorneles.deskbar`)

A compact Haiku-style Deskbar bar plugin for Omarchy Shell.

> **Companion Theme:** Designed to pair with **[Omaiku](https://github.com/jvlianodorneles/omaiku)** (the BeOS / Haiku *Vintage Machines* theme for Omarchy) for the full BeOS/Haiku desktop experience:
> ```bash
> omarchy theme install https://github.com/jvlianodorneles/omaiku
> omarchy theme set "Omaiku"
> ```

## Features

- **Compact Top-Right Panel with Haiku Layering & Auto-Raise**: Anchored strictly to `top` and `right` (`164px` wide), auto-growing and shrinking vertically based on open windows, with `exclusiveZone: 0` so windows are never squeezed and smooth `Flickable` + `WheelScroll` overflow handling on busy desktops. By default sits behind normal windows (`WlrLayer.Bottom`, like Haiku OS) and auto-raises to `WlrLayer.Top` when bumping the top-right screen edge (`4×120px` hot-edge trigger), lowering smoothly after leaving.
- **Haiku Leaf Header**: Official blue Haiku leaf (`assets/deskbar_leaf.png`) centered in a crisp beveled button. Left-click toggles the Omarchy menu (`omarchy.menu`); right-click opens a beveled Deskbar preferences menu (`Always on top`, `Auto-raise`, persisted via `shell.mutateShellConfig`).
- **Status & Clock Strip**: Compact official Haiku SVG status icons (`assets/icons/`) for Audio/Volume (left-click mute, wheel ±5%), Wi-Fi/Ethernet (left-click toggle Wi-Fi), Bluetooth (left-click toggle power), and Battery/Power (left-click cycle power profile), plus active Night Light/Stay Awake/DND badges and `SystemTray` icons on the left with Haiku-styled hover tooltips. Right-clicking Audio, Wi-Fi, Bluetooth, or Battery opens its native Omarchy configuration panel (`omarchy.audio`, `omarchy.network`, `omarchy.bluetooth`, `omarchy.power`) directly beside the Deskbar. Clock sits on the right (left-click toggles 12h/24h format, right-click toggles date).
- **Grouped Open Windows & Herdr Agents**:
  - Lists open apps and windows across workspaces with subtle workspace badges (`1`, `2`, …) and minimized/urgent visual states.
  - Deduplicates redundant single-window rows (`App → App`), strips noisy trailing app suffixes (`- Visual Studio Code`, `— Mozilla Firefox`, etc.), shows `(N)` count badges on collapsed multi-row groups, and displays full titles in hover tooltips.
  - When `herdr-app` is open, streams live Herdr agents/tabs as child rows under the `Herdr` group via `hc events` + `herdr-app ls` (degrading silently if absent); clicking an agent row focuses Herdr and jumps straight to that agent/pane.
  - Left-click focuses/raises (or restores/jumps workspaces); middle-click closes; right-click opens a Haiku-style context menu (`Focus`, `Minimize`/`Restore`, `Close`, `Close All`).
- **Horizontal Haiku Desktop Icons, Disk Gauge & Dynamic Trash**: Displays `Omarchy`, `home`, `Trash`, `Terminal`, the system's default web browser (resolved via `/usr/bin/omarchy-cmd-default-browser`), and `Preferences` in a horizontal row at the top-left of the screen (`WlrLayer.Bottom`), with the iconic Haiku vertical disk-usage gauge bar on the right edge of the `Omarchy` hard-drive icon (live `/` usage via bounded `/usr/bin/df -P /`, refreshed every 60s and paused when locked) and a dynamic empty/full Haiku Trash icon (`user-trash.svg` / `user-trash-full.svg`, checked via bounded `/usr/bin/find ... -quit` every 15s). Single-click selects, double-click launches.
- **Animated Wallpaper Intro (Theme Native)**: The animated `OMARCHY` Haiku leaves wallpaper intro is handled natively by the `Omaiku` theme (`~/.config/omarchy/themes/omaiku/backgrounds/intros/1-omarchy-haiku.mp4`).
- **Live Theme Support**: Uses `Commons.Color` and luminance-aware 1px/2px Haiku bevels that pair with the `Omaiku` theme and stay readable on dark themes.

## Switching Between the Default Bar and Deskbar

Switch to Haiku Deskbar:

```bash
omarchy bar use dorneles.deskbar
```

Switch back to the default Omarchy bar (`omarchy.bar`):

```bash
omarchy bar reset
```

Note: To avoid duplicate vertical desktop icons while `dorneles.deskbar` renders its horizontal Haiku desktop icons row, `"omarchy.desktop-icons"` is listed in `disabledPlugins` in `~/.config/omarchy/shell.json`. If you switch back to `omarchy.bar` and want the built-in vertical desktop icons again, remove `"omarchy.desktop-icons"` from `disabledPlugins` in `~/.config/omarchy/shell.json`.

## Security & Privacy

- Makes no network requests at runtime (all Haiku icons are bundled locally in `assets/`).
- Renders all dynamic text (`window titles`, `app names`, `Herdr agent labels`, `tray menu labels`, `tooltips`) with `textFormat: Text.PlainText` and `renderType: Text.NativeRendering`.
- Uses `Quickshell` / `Hyprland` APIs, bounded `SplitParser` reads (no `StdioCollector`, no `sh -c`/`bash -c`), and fixed-argv `Util.execArgv` calls with strictly validated window addresses (`^0x[0-9a-f]+$`) and Herdr IDs (`^[A-Za-z0-9_-]{1,64}$`).
- Does not read or modify user configuration files.
