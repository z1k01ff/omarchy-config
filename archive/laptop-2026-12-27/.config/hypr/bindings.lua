-- Keep only your personal keybinding overrides here. Add new bindings or
-- unbind defaults before replacing them.

-- See current bindings and descriptions:
--   omarchy menu keybindings --print

-- To disable every Omarchy default binding, set this in
-- ~/.config/hypr/hyprland.lua before require("default.hypr.omarchy"), then add
-- only the bindings you want below:
--   omarchy_default_bindings = false

-- To disable all preinstalled app/webapp bindings, set:
--   omarchy_preinstalled_bindings = false

-- Add a new binding.
-- o.bind("SUPER + SHIFT + R", "SSH", "alacritty -e ssh your-server")

-- Change an existing binding by unbinding it first, then binding the key again.
-- This example changes SUPER+SPACE from the launcher to the Omarchy root menu.
-- hl.unbind("SUPER + SPACE")
-- o.bind("SUPER + SPACE", "Omarchy menu", "omarchy-menu toggle root")

-- Disable a default binding without replacing it.
-- hl.unbind("SUPER + SHIFT + B")

-- Logitech MX Keys examples:
-- o.bind("SUPER + SHIFT + S", nil, "omarchy-capture-screenshot")
-- o.bind("SUPER + H", nil, "voxtype record toggle")
-- o.bind("SUPER + PERIOD", nil, "omarchy-shell shell toggle omarchy.emojis")

-- Switch keyboard layout with Super + Shift, pressed in either order. Release
-- binds on modifier keys don't fire in Hyprland, so watch raw key events and
-- switch when Super + Shift are released without any other key in between
-- (so Super + Shift + <key> shortcuts don't switch the layout).
local SUPER = { [133] = true, [134] = true } -- XKB keycodes: Super_L, Super_R
local SHIFT = { [50] = true, [62] = true }   -- Shift_L, Shift_R
local held = {}
local armed, spoiled = false, false
hl.on("input.keyboard.key", function(key, _, state)
  if state == 1 then
    held[key] = true
    local super_held = held[133] or held[134]
    local shift_held = held[50] or held[62]
    if not SUPER[key] and not SHIFT[key] then
      spoiled = true
    elseif super_held and shift_held and not armed then
      armed, spoiled = true, false
    end
  elseif state == 0 then
    held[key] = nil
    if armed and (SUPER[key] or SHIFT[key]) then
      if not spoiled then hl.exec_cmd("hyprctl switchxkblayout all next") end
      armed = false
    end
  end
end)

-- Universal copy/paste/cut that also work on the Ukrainian layout. Omarchy's
-- defaults send keys by name ("C"), which doesn't exist in the UA layout, so
-- nothing happened. These bind and send the physical keys (XKB keycodes:
-- C=54, V=55, X=53, Insert=118) so the layout doesn't matter.
local function send_once(mods, key)
  hl.dispatch(hl.dsp.send_key_state({ mods = mods, key = key, state = "down" }))
  hl.timer(function()
    hl.dispatch(hl.dsp.send_key_state({ mods = mods, key = key, state = "up" }))
  end, { timeout = 50, type = "oneshot" })
end

local function is_terminal()
  local w = hl.get_active_window()
  for _, tag in ipairs(w and w.tags or {}) do
    if tag:gsub("%*$", "") == "terminal" then return true end
  end
  return false
end

local function clip(key, term_mods, term_key)
  return function()
    if term_mods and is_terminal() then
      send_once(term_mods, term_key)
    else
      send_once("CTRL", key)
    end
  end
end

hl.unbind("SUPER + C")
hl.unbind("SUPER + V")
hl.unbind("SUPER + X")
o.bind("SUPER + code:54", "Universal copy", clip("code:54", "CTRL", "code:118"))
o.bind("SUPER + code:55", "Universal paste", clip("code:55", "SHIFT", "code:118"))
o.bind("SUPER + code:53", "Universal cut", clip("code:53"))

-- Dictation keys from before Alt + Space and Right Alt became the defaults.
-- Remove these lines to give the keys back to applications.
if o.dictation_installed and o.dictation_installed() then
  o.rebind("SUPER + CTRL + X", "Toggle dictation", "omarchy-dictation toggle")
  o.bind_hold("F9", "Start dictation (push-to-talk)", "omarchy-dictation start", "Stop dictation (push-to-talk)", "omarchy-dictation stop")
end
