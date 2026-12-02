# yaku

A small translator built with Zig 0.17 and
[nanoui](https://github.com/justrach/nanoui/). Two panes, no translate button:
type on the left, the translation appears on the right, Return pastes it.

## What it does

- Translates while you type (350 ms debounce by default; stale replies are
  dropped by request sequence number).
- **Return** copies the result and attempts a paste. On Linux it refocuses
  the previously focused window (`umbriel`) and types with `wtype` on Wayland or
  `xdotool` on X11; on macOS it sends Cmd+V via `osascript` (needs
  Accessibility permission). If no tool is available, the result is still on
  the clipboard — press Ctrl+V.
- **Shift+Enter** inserts a line break. **Ctrl+,** opens Settings.
- Providers: Google Translate's free endpoint, DeepL free API, DeepL Pro.
  Click the chip at the top right to cycle them; Settings holds the DeepL key.
- Themes: system, light, dark, Catppuccin, Tokyo Night, Nord, Gruvbox, plus
  your own files in `~/.config/yaku/themes/`.
- No analytics, no provider SDKs, no background services. HTTP goes through
  nanoui's client so the UI thread never blocks.

## Build and run

```sh
zig build          # zig-out/bin/yaku
zig build run      # build and run
zig build test     # parser/config unit tests
zig fmt --check src build.zig
```

The framework is pinned to nanoui v0.14.12 in `build.zig.zon`. On Linux,
building also needs libsecret's development package (`libsecret-1-dev` or
equivalent) for keyring storage.

## Settings

Settings are kept in `~/.config/yaku/settings.toml`:

```toml
provider = "Google (free)"
source = "ES"
target = "EN"
theme = "catppuccin"
debounce_ms = 350
```

The same languages can be changed in the window without opening Settings.
On Linux the DeepL key is stored in the system keyring via libsecret, not in
this file; an old plaintext key is moved there on first launch. Elsewhere, or
if the keyring is unavailable, Yaku keeps the key only for the current
session. The key is only sent to the DeepL host selected by `provider`;
Google's free endpoint needs none.

## Custom themes

Drop a file in `~/.config/yaku/themes/`, e.g. `themes/forest.toml`:

```toml
dark = true
background = "#16221c"
surface = "#1d2e26"
surface_hover = "#253a30"
text = "#dcefe2"
muted = "#8ba896"
border = "#31493c"
accent = "#7bd7a2"
accent_hover = "#a2e8bc"
accent_text = "#16221c"
track = "#31493c"
knob = "#7bd7a2"
danger = "#e06c75"
success = "#7bd7a2"
shadow = "#000000"
```

Select `forest` under Settings → Theme.
Missing keys inherit the default dark palette.

## Layout

| File                | Responsibility                                     |
| ------------------- | -------------------------------------------------- |
| `src/main.zig`      | entry point and window                             |
| `src/app.zig`       | state, debounce timers, stale-reply filtering      |
| `src/view.zig`      | two-pane translator view                           |
| `src/settings.zig`  | settings sheet                                     |
| `src/config.zig`    | settings file and provider names                   |
| `src/keyring.zig`   | libsecret-backed DeepL key storage                 |
| `src/theme.zig`     | built-in palettes and custom theme catalog         |
| `src/providers.zig` | Google/DeepL HTTP requests and JSON decoding       |
| `src/languages.zig` | language names and per-provider codes              |
| `src/util.zig`      | flat `key = value` parsing                         |
| `src/paste.zig`     | clipboard and best-effort keystroke injection      |
| `src/art.zig`       | SVG marks used by the window chrome and background |
