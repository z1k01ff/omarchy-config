-- Copy and paste that work the same in every terminal and keyboard layout.
--   * right click in a terminal pastes, as in Windows Terminal, also inside
--     programs that take over the mouse (other apps keep their right-click menu)
--   * Super + C / V / X send the physical keys, so they work in the Ukrainian
--     layout too, where a key named "C" doesn't exist
-- The terminal's own right-click action is turned off in foot.ini and kitty.conf.

local C, V, X = "code:54", "code:55", "code:53"

local function send(mods, key)
  hl.dispatch(hl.dsp.send_key_state({ mods = mods, key = key, state = "down" }))
  hl.timer(function()
    hl.dispatch(hl.dsp.send_key_state({ mods = mods, key = key, state = "up" }))
  end, { timeout = 50, type = "oneshot" })
end

local function is_terminal(window)
  for _, tag in ipairs(window and window.tags or {}) do
    if tag:gsub("%*$", "") == "terminal" then return true end
  end
  return false
end

local function clip(key)
  return function()
    send(is_terminal(hl.get_active_window()) and "CTRL SHIFT" or "CTRL", key)
  end
end

o.universal_paste = clip(V)
hl.unbind("SUPER + C")
hl.unbind("SUPER + V")
hl.unbind("SUPER + X")
o.bind("SUPER + C", "Universal copy", clip(C))
o.bind("SUPER + V", "Universal paste", o.universal_paste)
o.bind("SUPER + X", "Universal cut", function() send("CTRL", X) end)

-- Only when the pointer is on the terminal itself, not on the bar or the dock.
local function pointer_on(window)
  local p, m = hl.get_cursor_pos(), window.monitor
  if not (p and m and window.at and window.size) then return false end
  local r = m.reserved or {}
  local left = math.max(window.at.x, m.x + (r.left or 0))
  local top = math.max(window.at.y, m.y + (r.top or 0))
  local width, height = m.width / m.scale, m.height / m.scale
  if (m.transform or 0) % 2 == 1 then width, height = height, width end
  local right = math.min(window.at.x + window.size.x, m.x + width - (r.right or 0))
  local bottom = math.min(window.at.y + window.size.y, m.y + height - (r.bottom or 0))
  return p.x >= left and p.x < right and p.y >= top and p.y < bottom
end

o.bind("mouse:273", "Paste in a terminal", function()
  local window = hl.get_active_window()
  if is_terminal(window) and pointer_on(window) then send("CTRL SHIFT", V) end
end, { non_consuming = true })
