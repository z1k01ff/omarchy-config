-- Windows 11-style window management on top of floating windows
-- (hypr/floating.lua):
--   * new app windows open at a comfortable size, centred
--   * Snap Layouts: drag a window to the left/right edge for a half, to a
--     corner for a quarter, to the top edge to maximize
--   * Win+arrows snap like Windows, plus the usual Windows shortcuts

local GAP = 8          -- space around snapped windows
local EDGE_PX = 3      -- how close to the screen edge counts as "at the edge"
local CORNER_PX = 80   -- size of the corner zones along the edges
local DWELL_MS = 500   -- snap after holding a dragged window at an edge this long
local TICK_MS = 40

-- Usable area of a monitor (minus the bar), in layout coordinates.
local function area(m)
  local r = m.reserved or {}
  local x, y = m.x + (r.left or 0), m.y + (r.top or 0)
  local w = m.width / m.scale - (r.left or 0) - (r.right or 0)
  local h = m.height / m.scale - (r.top or 0) - (r.bottom or 0)
  return x, y, w, h
end

-- Remembered size/position of snapped windows, so they can be restored.
local snapped = {}

local function place(w, x, y, ww, wh)
  local sel = "address:" .. w.address
  if w.monitor then
    local ax, ay, aw, ah = area(w.monitor)
    ww, wh = math.min(ww, aw), math.min(wh, ah)
    x = math.max(ax, math.min(x, ax + aw - ww))
    y = math.max(ay, math.min(y, ay + ah - wh))
  end
  if not w.floating then
    hl.dispatch(hl.dsp.window.float({ action = "enable", window = sel }))
  end
  hl.dispatch(hl.dsp.window.resize({ window = sel, x = math.floor(ww), y = math.floor(wh) }))
  hl.dispatch(hl.dsp.window.move({ window = sel, x = math.floor(x), y = math.floor(y) }))
end

local function snap(w, zone)
  if not w or not w.monitor or w.fullscreen ~= 0 then return end
  local ax, ay, aw, ah = area(w.monitor)
  local hw, hh = (aw - 3 * GAP) / 2, (ah - 3 * GAP) / 2
  local left, right = ax + GAP, ax + 2 * GAP + hw
  local top, bottom = ay + GAP, ay + 2 * GAP + hh
  local geo = ({
    max          = { left, top, aw - 2 * GAP, ah - 2 * GAP },
    left         = { left, top, hw, ah - 2 * GAP },
    right        = { right, top, hw, ah - 2 * GAP },
    top_left     = { left, top, hw, hh },
    top_right    = { right, top, hw, hh },
    bottom_left  = { left, bottom, hw, hh },
    bottom_right = { right, bottom, hw, hh },
  })[zone]
  if not geo then return end

  local s = snapped[w.address]
  if not s then
    s = { prev = { w.at.x, w.at.y, w.size.x, w.size.y } }
    snapped[w.address] = s
  end
  s.zone = zone
  place(w, geo[1], geo[2], geo[3], geo[4])
end

-- Give a snapped window its old size and position back.
local function restore(w)
  local s = w and snapped[w.address]
  if not s then return false end
  snapped[w.address] = nil
  place(w, s.prev[1], s.prev[2], s.prev[3], s.prev[4])
  return true
end

hl.on("window.close", function(w) if w then snapped[w.address] = nil end end)

-- New app windows: anything that opens smaller than ~70% of the screen gets
-- that size (small dialogs of an already open app are left alone), centred. Windows
-- bigger than the screen are shrunk to fit.
hl.on("window.open", function(w)
  if not w or not w.floating or not w.monitor or not w.size then return end
  if not w.workspace or w.workspace.id < 1 then return end
  local _, _, aw, ah = area(w.monitor)
  local ww, wh = w.size.x, w.size.y
  -- The first window of an app on this workspace is a main window, however
  -- small the app asks for; a later small one is likely a dialog of it.
  local first = true
  for _, other in ipairs(hl.get_workspace_windows(tostring(w.workspace.id))) do
    if other.address ~= w.address and other.class == w.class then first = false end
  end
  local tw, th = ww, wh
  if first or (ww >= 500 and wh >= 350) then
    tw, th = math.max(ww, math.floor(aw * 0.70)), math.max(wh, math.floor(ah * 0.78))
  end
  tw, th = math.min(tw, aw - 2 * GAP), math.min(th, ah - 2 * GAP)
  if tw ~= ww or th ~= wh then
    local sel = "address:" .. w.address
    hl.dispatch(hl.dsp.window.resize({ window = sel, x = math.floor(tw), y = math.floor(th) }))
    hl.dispatch(hl.dsp.window.center({ window = sel }))
  end
end)

-- Snap zone under the cursor while dragging, or nil.
local function zone_at(p)
  local m = hl.get_monitor_at_cursor()
  if not m then return nil end
  local mx, my = m.x, m.y
  local mw, mh = m.width / m.scale, m.height / m.scale
  local at_left, at_right = p.x <= mx + EDGE_PX, p.x >= mx + mw - 1 - EDGE_PX
  local at_top, at_bottom = p.y <= my + EDGE_PX, p.y >= my + mh - 1 - EDGE_PX
  local near_top, near_bottom = p.y <= my + CORNER_PX, p.y >= my + mh - CORNER_PX
  local near_left, near_right = p.x <= mx + CORNER_PX, p.x >= mx + mw - CORNER_PX

  if (at_left and near_top) or (at_top and near_left) then return "top_left" end
  if (at_right and near_top) or (at_top and near_right) then return "top_right" end
  if (at_left and near_bottom) or (at_bottom and near_left) then return "bottom_left" end
  if (at_right and near_bottom) or (at_bottom and near_right) then return "bottom_right" end
  if at_left then return "left" end
  if at_right then return "right" end
  if at_top then return "max" end
  return nil
end

-- Drag tracking: a drag is in progress when the active window moves by the
-- same amount as the cursor. Snap when the button is released at an edge, or
-- after the window is held at the edge for a moment.
local last = {}
local drag = { on = false, addr = nil, ticks = 0, zone = nil, done = false }

local function drag_reset()
  drag.on, drag.addr, drag.ticks, drag.zone, drag.done, drag.follow = false, nil, 0, nil, false, 0
end

local function finish_drag()
  if drag.on and drag.zone and not drag.done then
    local w = hl.get_window("address:" .. drag.addr)
    if w then snap(w, drag.zone) end
  end
  drag_reset()
end

hl.bind("mouse:272", finish_drag, { release = true, non_consuming = true, ignore_mods = true })

hl.timer(function()
  local p = hl.get_cursor_pos()
  local w = hl.get_active_window()
  if not p or not w or not w.at or not w.floating or w.fullscreen ~= 0 then
    drag_reset()
    last = {}
    return
  end

  -- Only count it as a drag while the cursor is on the window itself (not on
  -- the bar or another window), and after two ticks in a row of the window
  -- moving together with the cursor, so a window moving on its own while the
  -- mouse happens to move isn't mistaken for a drag.
  local on_window = p.x >= w.at.x and p.x <= w.at.x + w.size.x and p.y >= w.at.y and p.y <= w.at.y + w.size.y
  if last.addr == w.address and last.cx then
    local dcx, dcy = p.x - last.cx, p.y - last.cy
    local dwx, dwy = w.at.x - last.wx, w.at.y - last.wy
    local resized = w.size.x ~= last.ww or w.size.y ~= last.wh
    local moved_with_cursor = (dcx ~= 0 or dcy ~= 0) and math.abs(dcx - dwx) <= 2 and math.abs(dcy - dwy) <= 2
    if on_window and not resized and moved_with_cursor then
      drag.follow = (drag.follow or 0) + 1
      if not drag.on and drag.follow >= 2 then
        drag.on, drag.addr = true, w.address
        -- A snapped window that is dragged away is no longer snapped.
        snapped[w.address] = nil
      end
    else
      drag.follow = 0
      if drag.on and (dcx ~= 0 or dcy ~= 0) and dwx == 0 and dwy == 0 then
        -- Cursor moves but the window doesn't: the button was released.
        finish_drag()
      end
    end
  end

  if drag.on and drag.addr == w.address then
    local zone = zone_at(p)
    if zone ~= drag.zone then
      drag.zone, drag.ticks, drag.done = zone, 0, false
    elseif zone and not drag.done then
      drag.ticks = drag.ticks + 1
      if drag.ticks * TICK_MS >= DWELL_MS then
        snap(w, zone)
        drag.done = true
      end
    end
  end

  last = { addr = w.address, cx = p.x, cy = p.y, wx = w.at.x, wy = w.at.y, ww = w.size.x, wh = w.size.y }
end, { timeout = TICK_MS, type = "repeat" })

-- Pull floating windows that stick out of the screen back in (apps sometimes
-- open or resize themselves too big). Skipped while a window is dragged.
hl.timer(function()
  for _, w in ipairs(hl.get_windows()) do
    if w.floating and w.fullscreen == 0 and w.monitor and w.at and w.size
      and w.workspace and w.workspace.id > 0 and not (drag.on and drag.addr == w.address) then
      local ax, ay, aw, ah = area(w.monitor)
      if w.at.x < ax or w.at.y < ay or w.at.x + w.size.x > ax + aw or w.at.y + w.size.y > ay + ah then
        place(w, w.at.x, w.at.y, w.size.x, w.size.y)
      end
    end
  end
end, { timeout = 1000, type = "repeat" })

-- Win + arrows, like Windows 11.
local function key_snap(dir)
  return function()
    local w = hl.get_active_window()
    if not w then return end
    local zone = snapped[w.address] and snapped[w.address].zone
    local next_zone = ({
      left = { [""] = "left", right = "RESTORE", top_left = "left", bottom_left = "left",
               top_right = "top_left", bottom_right = "bottom_left", max = "left" },
      right = { [""] = "right", left = "RESTORE", top_right = "right", bottom_right = "right",
                top_left = "top_right", bottom_left = "bottom_right", max = "right" },
      up = { [""] = "max", left = "top_left", right = "top_right", bottom_left = "left",
             bottom_right = "right", top_left = "max", top_right = "max" },
      down = { left = "bottom_left", right = "bottom_right", top_left = "left",
               top_right = "right", max = "RESTORE", bottom_left = "RESTORE", bottom_right = "RESTORE" },
    })[dir][zone or ""]
    if next_zone == "RESTORE" then
      restore(w)
    elseif next_zone then
      snap(w, next_zone)
    end
  end
end

hl.unbind("SUPER + LEFT")
hl.unbind("SUPER + RIGHT")
hl.unbind("SUPER + UP")
hl.unbind("SUPER + DOWN")
o.bind("SUPER + LEFT", "Snap window left", key_snap("left"))
o.bind("SUPER + RIGHT", "Snap window right", key_snap("right"))
o.bind("SUPER + UP", "Maximize / snap up", key_snap("up"))
o.bind("SUPER + DOWN", "Restore / snap down", key_snap("down"))

-- MacBook-style trackpad: 3-finger pinch out maximizes, pinch in restores.
hl.gesture({ fingers = 3, direction = "pinchout", action = function() snap(hl.get_active_window(), "max") end })
hl.gesture({ fingers = 3, direction = "pinchin", action = function() restore(hl.get_active_window()) end })

-- Other Windows habits.
o.bind("ALT + F4", "Close window", hl.dsp.window.close())
o.bind("SUPER + E", "File manager", { omarchy = "nautilus" })
o.bind("CTRL + SHIFT + ESCAPE", "Task manager", { tui = "btop" })
hl.unbind("SUPER + L")
o.bind("SUPER + L", "Lock system", "omarchy-system-lock")
hl.unbind("SUPER + SHIFT + S")
o.bind("SUPER + SHIFT + S", "Screenshot", "omarchy-capture-screenshot")

-- For scripts: hyprctl eval 'win11.snap(hl.get_active_window(), "left")'
win11 = { snap = snap, restore = restore }

-- Like Windows: switching windows (taskbar, Alt+Tab, Win+arrows) never moves
-- the mouse pointer.
hl.config({ cursor = { no_warps = true } })
