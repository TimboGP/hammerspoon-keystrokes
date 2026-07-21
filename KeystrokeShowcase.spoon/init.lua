--- === KeystrokeShowcase ===
---
--- On-screen keystroke display for screencasts and live streams.
---
--- Shows every keystroke you press as a styled "pill" overlay (à la KeyCastr),
--- with modifier symbols, sensible names for special keys, and a repeat
--- counter for held/repeated combos. Pills stack, fade out, and auto-clear.
---
--- Download: (add your release URL here)
---
--- Example:
--- ```lua
--- hs.loadSpoon("KeystrokeShowcase")
--- spoon.KeystrokeShowcase:bindHotkeys({ toggle = { { "cmd", "alt", "ctrl" }, "k" } })
--- spoon.KeystrokeShowcase:start()   -- start showing immediately (optional)
--- ```

local obj = {}
obj.__index = obj

-- Metadata
obj.name = "KeystrokeShowcase"
obj.version = "1.0"
obj.author = "osleff <osleff92@gmail.com>"
obj.homepage = "https://github.com/TimboGP/hammerspoon-keystrokes"
obj.license = "MIT - https://opensource.org/licenses/MIT"

local KeybindRegistry = require("keybind_registry")

--------------------------------------------------------------------------------
-- Public configuration (override after hs.loadSpoon, before :start())
--------------------------------------------------------------------------------

--- KeystrokeShowcase.corner
--- Variable
--- Screen corner to anchor the display to. One of `"bottomLeft"`,
--- `"bottomRight"`, `"topLeft"`, `"topRight"`. Default `"bottomLeft"`.
obj.corner = "bottomLeft"

--- KeystrokeShowcase.margin
--- Variable
--- Distance in points from the screen edges. Default `40`.
obj.margin = 40

--- KeystrokeShowcase.fadeDelay
--- Variable
--- Seconds a keystroke pill stays fully visible before it starts fading out.
--- Default `1.6`.
obj.fadeDelay = 1.6

--- KeystrokeShowcase.fadeDuration
--- Variable
--- Seconds a pill takes to fade from visible to gone. Default `0.5`.
obj.fadeDuration = 0.5

--- KeystrokeShowcase.maxItems
--- Variable
--- Maximum number of stacked pills shown at once. Default `6`.
obj.maxItems = 6

--- KeystrokeShowcase.fontSize
--- Variable
--- Point size of the keystroke text. Default `36`.
obj.fontSize = 36

--- KeystrokeShowcase.fontName
--- Variable
--- Font used for keystroke text. Default a bold system font.
obj.fontName = ".AppleSystemUIFontBold"

--- KeystrokeShowcase.textColor
--- Variable
--- `hs.drawing.color` table for the key text. Default near-white.
obj.textColor = { white = 1.0, alpha = 1.0 }

--- KeystrokeShowcase.backgroundColor
--- Variable
--- `hs.drawing.color` table for the pill background. Default translucent black.
obj.backgroundColor = { red = 0.08, green = 0.08, blue = 0.1, alpha = 0.9 }

--- KeystrokeShowcase.showModifiersOnly
--- Variable
--- When `true`, pressing modifier keys alone (⌘, ⌥, ⌃, ⇧) also shows a pill.
--- When `false` (default), modifiers only appear as part of a full keystroke.
obj.showModifiersOnly = false

--------------------------------------------------------------------------------
-- Internal state
--------------------------------------------------------------------------------

obj._tap = nil          -- hs.eventtap for keyDown
obj._flagsTap = nil     -- hs.eventtap for flagsChanged (modifier-only mode)
obj._canvas = nil       -- hs.canvas overlay
obj._entries = {}       -- active keystroke entries, oldest first
obj._ticker = nil       -- render/prune timer
obj._running = false

-- Ordered modifier symbols (Apple convention: ⌃ ⌥ ⇧ ⌘)
local MOD_ORDER = { "ctrl", "alt", "shift", "cmd" }
local MOD_SYMBOL = {
  ctrl = "⌃",
  alt = "⌥",
  shift = "⇧",
  cmd = "⌘",
  fn = "fn",
}

-- Friendly symbols/names for non-printing keys (keys from hs.keycodes.map).
local KEY_SYMBOL = {
  ["return"] = "↩",
  ["pad_enter"] = "⌤",
  space = "space",
  delete = "⌫",
  forwarddelete = "⌦",
  escape = "⎋",
  tab = "⇥",
  left = "←",
  right = "→",
  up = "↑",
  down = "↓",
  home = "↖",
  ["end"] = "↘",
  pageup = "⇞",
  pagedown = "⇟",
  help = "?⃝",
}

--------------------------------------------------------------------------------
-- Helpers
--------------------------------------------------------------------------------

-- Turn a keyDown event into a display string like "⌘⇧A" or "⌥space".
local function describeEvent(event)
  local flags = event:getFlags()

  local mods = {}
  for _, m in ipairs(MOD_ORDER) do
    if flags[m] then mods[#mods + 1] = MOD_SYMBOL[m] end
  end
  if flags.fn then table.insert(mods, 1, MOD_SYMBOL.fn) end

  local keyName = hs.keycodes.map[event:getKeyCode()]
  local keyLabel

  if not keyName then
    keyLabel = "?"
  elseif KEY_SYMBOL[keyName] then
    keyLabel = KEY_SYMBOL[keyName]
  elseif keyName:match("^f%d+$") then
    keyLabel = keyName:upper()          -- F1, F2, ...
  elseif keyName:match("^pad") then
    keyLabel = keyName:gsub("^pad_?", ""):upper()   -- numpad keys
    if keyLabel == "" then keyLabel = "pad" end
  elseif #keyName == 1 then
    keyLabel = keyName:upper()          -- printable single char
  else
    keyLabel = keyName                  -- misc named key, as-is
  end

  return table.concat(mods) .. keyLabel
end

-- Modifier-only combo string (for flagsChanged), or nil if no modifiers held.
local function describeModifiers(flags)
  local mods = {}
  if flags.fn then mods[#mods + 1] = MOD_SYMBOL.fn end
  for _, m in ipairs(MOD_ORDER) do
    if flags[m] then mods[#mods + 1] = MOD_SYMBOL[m] end
  end
  if #mods == 0 then return nil end
  return table.concat(mods)
end

--------------------------------------------------------------------------------
-- Rendering
--------------------------------------------------------------------------------

function obj:_screenFrame()
  return hs.screen.mainScreen():fullFrame()
end

-- Rebuild the canvas from the current entries, applying per-entry fade.
function obj:_render()
  if not self._canvas then return end

  local now = hs.timer.secondsSinceEpoch()
  local screen = self:_screenFrame()

  -- Prune fully-faded entries.
  local live = {}
  for _, e in ipairs(self._entries) do
    local age = now - e.lastSeen
    if age < (self.fadeDelay + self.fadeDuration) then
      live[#live + 1] = e
    end
  end
  self._entries = live

  if #self._entries == 0 then
    self._canvas:hide()
    if self._ticker then self._ticker:stop() end
    return
  end

  -- Layout constants.
  local padX, padY = 22, 12
  local gap = 10
  local rows = {}
  local maxWidth = 0

  -- Measure each pill.
  for _, e in ipairs(self._entries) do
    local text = e.text
    if e.count > 1 then text = text .. "  ×" .. e.count end
    local styled = hs.styledtext.new(text, {
      font = { name = self.fontName, size = self.fontSize },
      color = self.textColor,
    })
    local size = hs.drawing.getTextDrawingSize(styled)
    local w = math.ceil(size.w) + padX * 2
    local h = math.ceil(size.h) + padY * 2
    rows[#rows + 1] = { text = text, w = w, h = h }
    if w > maxWidth then maxWidth = w end
  end

  -- Total canvas size.
  local totalH = 0
  for _, r in ipairs(rows) do totalH = totalH + r.h end
  totalH = totalH + gap * (#rows - 1)

  -- Position canvas in the chosen corner.
  local x, y
  local corner = self.corner
  if corner == "bottomLeft" or corner == "topLeft" then
    x = screen.x + self.margin
  else
    x = screen.x + screen.w - self.margin - maxWidth
  end
  if corner == "topLeft" or corner == "topRight" then
    y = screen.y + self.margin
  else
    y = screen.y + screen.h - self.margin - totalH
  end

  self._canvas:frame({ x = x, y = y, w = maxWidth, h = totalH })
  self._canvas:replaceElements()   -- clear

  -- Draw pills, newest at the bottom.
  local cursorY = 0
  local leftAlign = (corner == "bottomLeft" or corner == "topLeft")
  for i, r in ipairs(rows) do
    local e = self._entries[i]
    local age = now - e.lastSeen
    local alpha = 1.0
    if age > self.fadeDelay then
      alpha = 1.0 - (age - self.fadeDelay) / self.fadeDuration
      if alpha < 0 then alpha = 0 end
    end

    local pillX = leftAlign and 0 or (maxWidth - r.w)

    local bg = {}
    for k, v in pairs(self.backgroundColor) do bg[k] = v end
    bg.alpha = (self.backgroundColor.alpha or 1.0) * alpha

    self._canvas:appendElements({
      type = "rectangle",
      action = "fill",
      roundedRectRadii = { xRadius = 14, yRadius = 14 },
      fillColor = bg,
      frame = { x = pillX, y = cursorY, w = r.w, h = r.h },
    })

    -- Build faded text fresh so the font + size are always preserved.
    local tcolor = {}
    for k, v in pairs(self.textColor) do tcolor[k] = v end
    tcolor.alpha = (self.textColor.alpha or 1.0) * alpha
    local styled = hs.styledtext.new(r.text, {
      font = { name = self.fontName, size = self.fontSize },
      color = tcolor,
      paragraphStyle = { alignment = "center" },
    })

    self._canvas:appendElements({
      type = "text",
      text = styled,
      frame = { x = pillX, y = cursorY + padY, w = r.w, h = r.h - padY * 2 },
    })

    cursorY = cursorY + r.h + gap
  end

  self._canvas:show()
end

-- Record a keystroke string, merging with the last entry if identical.
function obj:_push(text)
  if not text or text == "" then return end
  local now = hs.timer.secondsSinceEpoch()

  local last = self._entries[#self._entries]
  if last and last.text == text and (now - last.lastSeen) < self.fadeDelay then
    last.count = last.count + 1
    last.lastSeen = now
  else
    self._entries[#self._entries + 1] = { text = text, count = 1, lastSeen = now }
    -- Enforce max stack size.
    while #self._entries > self.maxItems do
      table.remove(self._entries, 1)
    end
  end

  -- Ensure the ticker is running to animate/prune.
  if self._ticker and not self._ticker:running() then
    self._ticker:start()
  end
  self:_render()
end

--------------------------------------------------------------------------------
-- Public API
--------------------------------------------------------------------------------

-- Called automatically by hs.loadSpoon - wires the "d" -> "k" leaf (Demo
-- domain, "k" for keystrokes) into the shared keybind_registry (see
-- dotfiles' shortcut-system.md), independent of whether the overlay itself
-- is running. Nested one level deeper than a bare "d" leaf on purpose, so
-- "d" stays a real domain-select step future Demo members can nest under
-- too, rather than this being the domain's only-ever inhabitant claiming
-- the bare key. Not `:start()`/`:stop()`: those already mean "capture
-- keystrokes now", so registration lives in `:init()` instead of implicitly
-- turning the overlay on at Hammerspoon launch.
function obj:init()
  KeybindRegistry.bind({
    scope = "leader",
    path = { "d", "k" },
    desc = "toggle keystroke overlay",
    fn = function() self:toggle() end,
    spoonName = self.name,
  })
end

--- KeystrokeShowcase:bindings()
--- Method
--- Structured `{key, description}` rows for external cheat-sheet tools
--- (e.g. CheatSheet.spoon) to query - see its README for the contract.
--- `key` is the verb reached after entering the "d" (Demo) domain, same
--- convention as WindowMgmt/Portal's own `bindings()` omitting their
--- domain-select prefix.
---
--- Returns:
---  * A table of `{key, description}` entries
function obj:bindings()
  return { { key = "k", description = "toggle keystroke overlay" } }
end

--- KeystrokeShowcase:start()
--- Method
--- Start capturing and displaying keystrokes.
---
--- Returns:
---  * The KeystrokeShowcase object
function obj:start()
  if self._running then return self end
  self._running = true

  if not self._canvas then
    self._canvas = hs.canvas.new({ x = 0, y = 0, w = 100, h = 100 })
    self._canvas:level(hs.canvas.windowLevels.overlay)
    self._canvas:behavior({ "canJoinAllSpaces", "stationary" })
    self._canvas:clickActivating(false)
    self._canvas:canvasMouseEvents(false, false, false, false)
  end

  if not self._ticker then
    self._ticker = hs.timer.new(0.04, function() self:_render() end)
  end

  self._tap = hs.eventtap.new({ hs.eventtap.event.types.keyDown }, function(event)
    self:_push(describeEvent(event))
    return false   -- never swallow the keystroke
  end)
  self._tap:start()

  if self.showModifiersOnly then
    self._flagsTap = hs.eventtap.new({ hs.eventtap.event.types.flagsChanged }, function(event)
      self:_push(describeModifiers(event:getFlags()))
      return false
    end)
    self._flagsTap:start()
  end

  return self
end

--- KeystrokeShowcase:stop()
--- Method
--- Stop capturing keystrokes and hide the display.
---
--- Returns:
---  * The KeystrokeShowcase object
function obj:stop()
  if not self._running then return self end
  self._running = false

  if self._tap then self._tap:stop(); self._tap = nil end
  if self._flagsTap then self._flagsTap:stop(); self._flagsTap = nil end
  if self._ticker then self._ticker:stop() end
  self._entries = {}
  if self._canvas then self._canvas:hide() end

  return self
end

--- KeystrokeShowcase:toggle()
--- Method
--- Toggle capturing on/off.
---
--- Returns:
---  * The KeystrokeShowcase object
function obj:toggle()
  if self._running then return self:stop() else return self:start() end
end

--- KeystrokeShowcase:isRunning()
--- Method
--- Returns:
---  * `true` if currently capturing, otherwise `false`.
function obj:isRunning()
  return self._running
end

--- KeystrokeShowcase:bindHotkeys(mapping)
--- Method
--- Binds hotkeys for KeystrokeShowcase.
---
--- Parameters:
---  * mapping - A table with any of the keys `start`, `stop`, `toggle`, each a
---    `{ {mods}, key }` spec. Example:
---    `{ toggle = { { "cmd", "alt", "ctrl" }, "k" } }`
---
--- Returns:
---  * The KeystrokeShowcase object
function obj:bindHotkeys(mapping)
  local spec = {
    start = hs.fnutils.partial(self.start, self),
    stop = hs.fnutils.partial(self.stop, self),
    toggle = hs.fnutils.partial(self.toggle, self),
  }
  hs.spoons.bindHotkeysToSpec(spec, mapping)
  return self
end

return obj
