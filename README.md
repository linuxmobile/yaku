# 訳 (Yaku)

> The meaning crosses. The noise stays behind.

**訳 (yaku)** is the Japanese word for _translation_ — not the exchange of one
word for another, but the small act of carrying sense across a gap. Two panes
hold the two shores. Nothing crosses between them except a pause of 350 ms, and
then the meaning arrives, already at rest.

<img width="961" height="615" alt="image" src="https://github.com/user-attachments/assets/03614f51-be6e-4979-8edf-fb6361f8c1a0" />

Yaku is a native translator built with [Zig 0.17](https://ziglang.org/) and
[nanoui](https://github.com/justrach/nanoui/). Type on the left. The translation
settles on the right. Press **Return**, and it returns to the window you came
from.

## What it does

- **Translates while you type.** A 350 ms debounce keeps the requests quiet;
  replies are matched by request sequence number, so a late answer from an old
  keystroke is dropped instead of overwriting a newer one.
- **Return copies and pastes.** On Linux it refocuses the previous window
  (`umbriel`) and types with `wtype` on Wayland or `xdotool` on X11. On macOS it
  sends Cmd+V through `osascript` (Accessibility permission required). If no
  tool is available, the text is still on the clipboard — press Ctrl+V.
- **Shift+Enter** inserts a line break. **Ctrl+S** swaps the languages.
  **Ctrl+,** opens Settings. **Esc** closes the window.
- **Providers:** Google Translate's free endpoint, DeepL free API, DeepL Pro.
  Click the chip at the top right to cycle them; the DeepL key lives in
  Settings.
- **Themes:** system, light, dark, Catppuccin, Tokyo Night (`toky-night`), Nord
  and Gruvbox, plus your own files in `~/.config/yaku/themes/`.
- **No analytics, no provider SDKs, no background services.** HTTP goes through
  nanoui's client, so the UI thread never waits on the network.

## Build and run

```sh
zig build          # zig-out/bin/yaku
zig build run      # build and run
zig build test     # parser/config unit tests
zig fmt --check src build.zig
```

The framework is pinned to nanoui v0.14.12 in `build.zig.zon`. On Linux,
building also needs libsecret's development package (`libsecret-1-dev` or the
equivalent for your distribution) for keyring storage.

## Settings

Settings are kept in `~/.config/yaku/settings.toml`:

```toml
provider = "Google (free)"
source = "ES"
target = "EN"
theme = "catppuccin"
debounce_ms = 350
```

The same languages can be changed in the window without opening Settings. On
Linux, the DeepL key is stored in the system keyring through libsecret, not in
this file; an old plaintext key is moved there on first launch. Elsewhere, or
when the keyring is unavailable, Yaku keeps the key only for the current
session. The key is sent only to the DeepL host selected by `provider` —
Google's free endpoint needs none.

## Custom themes

Drop a file in `~/.config/yaku/themes/`, for example `themes/forest.toml`:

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

Select `forest` under Settings → Theme. Missing keys inherit the default dark
palette.
