# KeystrokeShowcase.spoon

An on-screen keystroke display for [Hammerspoon](https://www.hammerspoon.org/) —
show the keys you press as clean, styled overlays, perfect for **screencasts and
live streams** (think [KeyCastr](https://github.com/keycastr/keycastr), but as a
Spoon you can theme and script).

<!-- Add a demo GIF/screenshot here, e.g. docs/demo.png -->


## Features

- Shows each keystroke as a rounded "pill" with proper modifier symbols
  (`⌘ ⌥ ⌃ ⇧ fn`) and friendly names for special keys (`↩ ⌫ ⎋ ⇥ ← → space` …).
- Stacks recent keystrokes and fades them out automatically.
- Collapses repeats into a counter, e.g. `⌘V  ×4`.
- Fully configurable: corner, margins, fonts, colors, timing, stack size.
- Never swallows your keystrokes — it only observes.

## Installation

Copy `KeystrokeShowcase.spoon` into `~/.hammerspoon/Spoons/`:

```sh
cp -r KeystrokeShowcase.spoon ~/.hammerspoon/Spoons/
```

Or from a shell one-liner if this repo is cloned:

```sh
mkdir -p ~/.hammerspoon/Spoons
cp -r KeystrokeShowcase.spoon ~/.hammerspoon/Spoons/
```

## Usage

Add to your `~/.hammerspoon/init.lua`:

```lua
hs.loadSpoon("KeystrokeShowcase")

-- Toggle the overlay on/off with ⌃⌥⌘K
spoon.KeystrokeShowcase:bindHotkeys({
  toggle = { { "ctrl", "alt", "cmd" }, "k" },
})

-- Or start it immediately:
-- spoon.KeystrokeShowcase:start()
```

Reload your Hammerspoon config, then press the hotkey to start showing keystrokes.

### Wired via `keybind_registry` (this fork's own setup)

In the `TimboGP/dotfiles` setup this Spoon actually runs in, it isn't bound
via `:bindHotkeys()` at all — `obj:init()` (called automatically by
`hs.loadSpoon`, see `KeystrokeShowcase.spoon/init.lua`) registers a
`{"d", "k"}` leaf directly into the shared `keybind_registry` that
`hammerspoon-leader` provides, reached via `⌘⌃⌥Space → d → k` (the "d"
domain is Demo — screencast/showoff tooling; "k" for keystrokes). `init.lua`
only calls `hs.loadSpoon("KeystrokeShowcase")`, deliberately never
`:start()` — that method means "begin capturing now", so leaving it
uncalled keeps the overlay off until toggled via the leader tree. See
`dotfiles/shortcut-system.md`'s "`d` domain detail (macOS)" section for the
full writeup.

> **Accessibility permission:** Hammerspoon needs Accessibility access to observe
> keystrokes (System Settings → Privacy & Security → Accessibility). Hammerspoon
> normally prompts for this on first use of an event tap.

## Configuration

Set any of these after `hs.loadSpoon`, before `:start()`:

```lua
local ks = spoon.KeystrokeShowcase
ks.corner            = "bottomLeft"  -- bottomLeft | bottomRight | topLeft | topRight
ks.margin            = 40            -- distance from screen edges (points)
ks.fadeDelay         = 1.6           -- seconds fully visible before fading
ks.fadeDuration      = 0.5           -- seconds to fade out
ks.maxItems          = 6             -- max stacked pills
ks.fontSize          = 36
ks.fontName          = ".AppleSystemUIFontBold"
ks.textColor         = { white = 1.0, alpha = 1.0 }
ks.backgroundColor   = { red = 0.08, green = 0.08, blue = 0.1, alpha = 0.9 }
ks.showModifiersOnly = false         -- also show bare modifier presses
ks:start()
```

## API

| Method | Description |
| --- | --- |
| `:start()` | Start capturing and displaying keystrokes. |
| `:stop()` | Stop capturing and hide the display. |
| `:toggle()` | Toggle on/off. |
| `:isRunning()` | Returns `true` if currently active. |
| `:bindHotkeys(map)` | Bind `start` / `stop` / `toggle` hotkeys. |

## License

MIT
