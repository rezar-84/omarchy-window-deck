# Window Deck (`com.codazzel.window-deck`)

A launcher-style window and workspace manager for the [Omarchy](https://omarchy.org) shell with drag-and-drop organization, scratchpad administration, an auto-hiding top-bar badge, and **automatic off-screen floating window recovery** across single- and multi-monitor layouts.

Built by **Reza Rezaei** — **[Codazzel](https://codazzel.com)**.

<p align="center">
  <img src="preview.png" alt="Window Deck launcher-style window and workspace manager overlay on Omarchy" width="760">
</p>

## Why Window Deck?

When you unplug an external display, rotate a screen, or change HiDPI scaling on Hyprland, floating windows often retain coordinates from the vanished output and sit invisibly off-screen. Meanwhile, windows parked in `special:scratchpad` or `special:minimized` can quietly disappear from view.

**Window Deck** solves both in one self-contained, pure-QML plugin:

- **Automatic Off-Screen Window Recovery (Zero Polling):** Watches Hyprland monitor hotplug/disconnect, config reload, window moves, and special-workspace reveal events (with multi-pass settle timers for wake-from-sleep). Computes exact logical monitor bounding boxes—respecting HiDPI scaling, 90°/270° rotation transforms, and reserved bar/dock insets—so windows legitimately on an external display are untouched, while any floating window stranded outside the active single- or multi-monitor canvas is resized if oversized and recalled cleanly onto a visible screen. Tiled windows (including scrolling layouts) are never disturbed.
- **Launcher-Style Window & Workspace Overview:** Search across all open windows, workspaces, and monitors immediately on open. View normal workspaces alongside `Scratchpad`, `Minimized`, and `Quake Console` in one responsive board with multi-monitor pills when 2+ displays are connected.
- **Drag-and-Drop & One-Click Management:** Drag any window card to another workspace, `+ New Workspace`, `Minimize`, `Scratchpad`, `QConsole`, or `Close`. Pop special-workspace windows straight out to your active workspace, toggle float/tile, minimize/restore, or close with one click or keyboard shortcut.
- **Auto-Hiding Top-Bar Badge:** Takes zero bar width while nothing is parked. Appears automatically only when windows are sitting in `Scratchpad`, `Minimized`, or `Off-screen` (highlighting in urgent color if any window is out of bounds). Left-click opens Window Deck; right-click toggles Scratchpad.
- **Native Omarchy Design & Safety:** Follows your active Omarchy theme and animations (`Style.duration(...)`), mirrors automatically for RTL languages, ships `en`, `tr`, and `fa` translations, renders every dynamic string through `PlainText` with control-character stripping and length bounds, validates all Hyprland addresses and workspace targets, and makes zero network requests.

## Installation

```bash
omarchy plugin add https://github.com/rezar-84/omarchy-window-deck.git --enable
```

Optional — place the auto-hiding bar badge beside your workspaces widget:

```bash
omarchy bar put com.codazzel.window-deck --after omarchy.workspaces
```

Or install manually by cloning into your Omarchy plugins directory:

```bash
git clone https://github.com/rezar-84/omarchy-window-deck.git ~/.config/omarchy/plugins/com.codazzel.window-deck
omarchy-shell shell reloadPlugins
omarchy plugin enable com.codazzel.window-deck
```

## Removal

```bash
omarchy bar remove com.codazzel.window-deck
omarchy plugin disable com.codazzel.window-deck
omarchy plugin remove com.codazzel.window-deck
```

## Recommended Hyprland Bindings

Window Deck does not modify your Hyprland configuration automatically. Add whichever triggers fit your workflow:

### 4-Finger Touchpad Swipe Up (`~/.config/hypr/input.lua`)

```lua
hl.gesture({
  fingers = 4,
  direction = "up",
  action = function()
    hl.dispatch(hl.dsp.exec_cmd("omarchy-shell shell toggle com.codazzel.window-deck"))
  end,
})
```

### Keyboard Shortcut (`~/.config/hypr/bindings.lua`)

```lua
o.bind("SUPER + ALT + W", "Window Deck", { panel = "com.codazzel.window-deck" })
```

### Smart Scratchpad Stash / Pop-Out Toggle (`~/.config/hypr/bindings.lua`)

```lua
o.rebind("SUPER + ALT + S", "Stash / pop out of scratchpad", function()
  local win = hl.get_active_window()
  if not win then return end
  if win.workspace and win.workspace.name == "special:scratchpad" then
    local mon = hl.get_active_monitor()
    local target = (mon and mon.active_workspace and mon.active_workspace.id and mon.active_workspace.id > 0)
      and tostring(mon.active_workspace.id) or "1"
    hl.dispatch(hl.dsp.window.move({ workspace = target, follow = false, window = "address:" .. win.address }))
    hl.dispatch(hl.dsp.workspace.toggle_special("scratchpad"))
    hl.dispatch(hl.dsp.focus({ window = "address:" .. win.address }))
  else
    hl.dispatch(hl.dsp.window.move({ workspace = "special:scratchpad", follow = false }))
  end
end)
```

Validate after editing Hyprland Lua files:

```bash
hyprctl reload
hyprctl configerrors
```

## Controls

| Input | Action |
| --- | --- |
| Type anywhere | Filter windows by title, app class, workspace, or monitor |
| `Up` / `Down` / `Tab` | Move selection across windows |
| `Left` / `Right` | Jump selection across workspace columns (RTL-aware) |
| `Enter` / Click window | Focus window (auto-restores minimized & recalls off-screen) |
| `Delete` / Middle-click / `×` | Close window |
| Drag window card | Drop onto any workspace, `+ New Workspace`, `Minimize`, `Scratchpad`, `QConsole`, or `Close` |
| Click workspace header | Switch to that workspace and close Window Deck |
| `Esc` | Cancel drag → clear search → close Window Deck |

## IPC Commands

```bash
# Toggle the Window Deck overlay
omarchy-shell shell toggle com.codazzel.window-deck

# Recall any off-screen floating windows immediately
omarchy-shell com.codazzel.window-deck clamp

# Inspect current counts and state as JSON
omarchy-shell com.codazzel.window-deck state
```

## Dependencies

Relies exclusively on standard Omarchy desktop components:

- `omarchy-shell` (Quickshell + `qs.Commons` / `qs.Ui`)
- `hyprctl` (Hyprland with Lua `hl.dsp` dispatchers)
- `omarchy-hyprland-window-minimize` (built-in Omarchy script for dock minimization)

No Python, Node.js runtime, external packages, network access, or elevated privileges are required.

## Testing

```bash
omarchy plugin validate ~/.config/omarchy/plugins/com.codazzel.window-deck
node ~/.config/omarchy/plugins/com.codazzel.window-deck/test/model-test.cjs
```

## License

[MIT](LICENSE) — © 2026 Reza Rezaei — [Codazzel](https://codazzel.com)
