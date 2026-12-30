-- Snap a window dragged to a screen edge, as Windows does: the top edge
-- maximizes it, a side gives it that half, a corner a quarter. Dragging it away
-- again gives it back the size it had.
--
-- Half of an upright monitor is a narrow column, so there the upper third of a
-- side and the top corners give the top half at full width, the lower third and
-- the bottom edge the bottom half, and only the middle of a side a column.
--
-- Hyprland (seen on 0.57.2) has no such setting, and no event for a drag. A
-- drag by the titlebar does not reach mouse binds either, but Hyprland focuses
-- the window again as it is grabbed and as it is let go. So each focus or press
-- starts watching the window: one that follows the pointer is being dragged,
-- and the next focus or release is its end.
--
-- While it is held at an edge, the shell plugin zik-pc.edge-snap outlines the
-- spot it would take.

local CLAIMED_TAG = "omarchy-mode-floated" -- ordinary windows of a floating workspace
-- Apps with a float rule of their own, which Omarchy does not tag, that are
-- ordinary windows all the same. Omaview opens as large as its video.
local ORDINARY = { omaview = true }
local SIZE_TAG = "edge-snap-from-" -- the size before snapping; a tag outlives a config reload
local EDGE_PX = 12 -- how close to an edge the pointer has to be
local CORNER_PX = 100 -- how far along an edge its corner reaches
local STILL_PX = 80 -- pointer travel that shows the window is not following
local TICK_MS = 30

local function run(dispatcher) hl.dispatch(dispatcher) end

local function ordinary(window) return ORDINARY[window.class] or o.has_tag(window, CLAIMED_TAG) end

local function find(address) return hl.get_window("address:" .. address) end

-- The monitor, and its part free of the bar, in layout coordinates.
local function areas(monitor)
  local width = math.floor(monitor.width / monitor.scale + 0.5)
  local height = math.floor(monitor.height / monitor.scale + 0.5)
  if (monitor.transform or 0) % 2 == 1 then width, height = height, width end

  local reserved = monitor.reserved or {}
  local left, top = reserved.left or 0, reserved.top or 0
  return { x = monitor.x, y = monitor.y, w = width, h = height }, {
    x = monitor.x + left,
    y = monitor.y + top,
    w = width - left - (reserved.right or 0),
    h = height - top - (reserved.bottom or 0),
  }
end

-- What the pointer's spot asks for: a column and a row, each nil for the whole
-- length, so neither is the whole monitor. Over the bar counts as the top edge.
local function zone_at(pointer, monitor)
  local screen, free = areas(monitor)
  local from_left, from_top = pointer.x - screen.x, pointer.y - screen.y
  local from_right, from_bottom = screen.w - 1 - from_left, screen.h - 1 - from_top

  local side = from_left < EDGE_PX and "left" or from_right < EDGE_PX and "right" or nil
  local top = from_top < math.max(EDGE_PX, free.y - screen.y)

  if screen.h > screen.w then
    local corner = math.min(from_left, from_right) < CORNER_PX
    if side and from_top >= screen.h / 3 and from_bottom >= screen.h / 3 then
      return { column = side }
    elseif side or from_bottom < EDGE_PX or (top and corner) then
      return { row = from_top < screen.h / 2 and "top" or "bottom" }
    elseif top then
      return {}
    end
  elseif side then
    return { column = side, row = from_top < CORNER_PX and "top" or from_bottom < CORNER_PX and "bottom" or nil }
  elseif top then
    local corner = from_left < CORNER_PX and "left" or from_right < CORNER_PX and "right" or nil
    return { column = corner, row = corner and "top" or nil }
  end
end

-- The part of the monitor a zone stands for.
local function spot_of(zone, monitor)
  local screen, free = areas(monitor)
  local w = zone.column and math.floor(free.w / 2) or free.w
  local h = zone.row and math.floor(free.h / 2) or free.h
  return {
    x = zone.column == "right" and free.x + free.w - w or free.x,
    y = zone.row == "bottom" and free.y + free.h - h or free.y,
    w = w,
    h = h,
  }, screen
end

-- What surrounds a window's own area: the border, and the titlebar above it.
local function frame()
  return hl.get_config("general.border_size") or 0,
    hl.plugin.hyprbars and hl.get_config("plugin.hyprbars.bar_height") or 0
end

local function resize(window, w, h)
  run(hl.dsp.window.resize({ x = math.floor(w), y = math.floor(h), relative = false, window = window }))
end

local function move(window, x, y)
  run(hl.dsp.window.move({ x = math.floor(x), y = math.floor(y), relative = false, window = window }))
end

-- A window larger than its monitor, such as one carried over to an upright one,
-- is made to fit. A titlebar under the bar comes out from there: its buttons
-- can't be reached otherwise.
local function fit(window)
  local monitor, workspace = window.monitor, window.workspace
  if not (monitor and workspace and window.floating) or (workspace.id or 0) < 1 then return end -- a special one has no id
  if (window.fullscreen or 0) ~= 0 or window.pinned or not ordinary(window) then return end

  local _, free = areas(monitor)
  local border, titlebar = frame()
  local most_w, most_h = free.w - border * 2, free.h - border * 2 - titlebar
  local top = free.y + border + titlebar
  local x, y, w, h = window.at.x, window.at.y, window.size.x, window.size.y
  if w <= most_w and h <= most_h and y >= top then return end

  if w > most_w or h > most_h then resize(window, math.min(w, most_w), math.min(h, most_h)) end
  move(window, w > most_w and free.x + border or x, h > most_h and top or math.max(y, top))
end

local shown -- unknown at first: a config reload can come in mid-drag

-- Called with nothing, takes the outline away.
local function preview(zone, monitor)
  local message = ""
  if zone then
    local spot, screen = spot_of(zone, monitor)
    message = string.format(",%s,%d,%d,%d,%d", monitor.name, spot.x - screen.x, spot.y - screen.y, spot.w, spot.h)
  end
  if message == shown then return end
  shown = message
  run(hl.dsp.event("edge-snap-preview" .. message))
end

local function original_size(window)
  for _, tag in ipairs(window.tags or {}) do
    local w, h = tag:match("^" .. SIZE_TAG:gsub("%-", "%%-") .. "(%d+)x(%d+)")
    if w then return tonumber(w), tonumber(h) end
  end
end

local function forget_size(window)
  local w, h = original_size(window)
  if w then run(hl.dsp.window.tag({ tag = "-" .. SIZE_TAG .. w .. "x" .. h, window = window })) end
end

local function snap(window, zone, monitor, drag)
  if not (window.monitor and window.monitor.name == monitor.name) then
    run(hl.dsp.window.move({ monitor = monitor.name, follow = false, window = window }))
  end

  if not zone.column and not zone.row then
    -- Where the window goes when it is no longer maximized.
    if drag.monitor == monitor.name and not drag.was_maximized and not drag.was_snapped then
      move(window, drag.x, drag.y)
    else
      run(hl.dsp.window.center({ window = window }))
    end
    run(hl.dsp.window.fullscreen({ mode = "maximized", action = "set", window = window }))
    return
  end

  local spot = spot_of(zone, monitor)
  local border, titlebar = frame()

  run(hl.dsp.window.tag({
    tag = string.format("+%s%dx%d", SIZE_TAG, window.size.x, window.size.y),
    window = window,
  }))
  local w, h = spot.w - border * 2, spot.h - border * 2 - titlebar

  -- Resizing around the middle can round a pixel up; from its new place a
  -- second time comes out exact.
  for _ = 1, 2 do
    resize(window, w, h)
    -- An app can refuse to be that small; it still stays against its own edge.
    local got = find(window.address).size
    move(window,
      zone.column == "right" and spot.x + spot.w - border - got.x or spot.x + border,
      zone.row == "bottom" and spot.y + spot.h - border - got.y or spot.y + border + titlebar)
    if got.x == w and got.y == h then break end
  end
end

-- Hyprland's own magnet: a window that comes this close to a screen edge or to
-- another window lines up with it exactly.
hl.config({ general = { snap = { enabled = true, monitor_gap = 12, window_gap = 12, border_overlap = false } } })

-- The outline fades itself in.
hl.layer_rule({ match = { namespace = "^omarchy-edge-snap$" }, no_anim = true, animation = "none" })

local drag, watcher

local function stop()
  drag = nil
  watcher:set_enabled(false)
  preview()
end

local function start(window)
  stop()
  local pointer = hl.get_cursor_pos()
  if not (window and pointer and window.floating) or window.pinned then return end
  if (window.fullscreen or 0) > 1 or not ordinary(window) then return end

  drag = {
    address = window.address,
    monitor = window.monitor and window.monitor.name,
    was_maximized = window.fullscreen == 1,
    was_snapped = original_size(window) ~= nil,
    x = window.at.x, y = window.at.y,
    last = { px = pointer.x, py = pointer.y, x = window.at.x, y = window.at.y },
  }
  watcher:set_enabled(true)
end

-- The old size comes back at once if the pointer stays over the window with it,
-- and on letting go otherwise: a window can't be shifted under the pointer in
-- mid-drag.
local function restore_in_drag(window, pointer)
  local w, h = original_size(window)
  if not w or pointer.x >= window.at.x + w then return end
  local x, y = window.at.x, window.at.y
  resize(window, w, h)
  move(window, x, y) -- resizing keeps the middle in place, not the corner
  forget_size(window)
end

watcher = hl.timer(function()
  if not drag then return stop() end
  local window, pointer = find(drag.address), hl.get_cursor_pos()
  if not (window and pointer) then return stop() end

  if drag.moving then
    local monitor = hl.get_monitor_at_cursor()
    local zone = monitor and zone_at(pointer, monitor)
    preview(zone, monitor)
  end

  local last = drag.last
  local px, py = pointer.x - last.px, pointer.y - last.py
  local x, y = window.at.x - last.x, window.at.y - last.y

  if x == 0 and y == 0 then
    -- The pointer has left without the window.
    if math.max(math.abs(px), math.abs(py)) > STILL_PX then stop() end
    return
  end

  if not drag.moving then
    -- The window trails the pointer by the first motion of the drag, so the two
    -- are compared from one look to the next. A maximized window comes back to
    -- its own size as it is dragged.
    local loose = drag.was_maximized and (window.fullscreen or 0) == 0
    if loose or (math.abs(px - x) <= 2 and math.abs(py - y) <= 2) then
      drag.moving = true
      restore_in_drag(window, pointer)
      window = find(drag.address)
    end
  end
  drag.last = { px = pointer.x, py = pointer.y, x = window.at.x, y = window.at.y }
end, { timeout = TICK_MS, type = "repeat" })

local function finish()
  local done = drag
  stop()
  local pointer, monitor = hl.get_cursor_pos(), hl.get_monitor_at_cursor()

  -- After Hyprland has let go of the window itself.
  hl.timer(function()
    local window = find(done.address)
    if not (window and pointer and monitor and window.floating) or (window.fullscreen or 0) ~= 0 then return end

    local w, h = original_size(window)
    if w then
      local share, y = (pointer.x - window.at.x) / window.size.x, window.at.y
      resize(window, w, h)
      move(window, pointer.x - w * share, y)
      forget_size(window)
      window = find(done.address)
    end

    local zone = zone_at(pointer, monitor)
    if zone then
      snap(window, zone, monitor, done)
      run(hl.dsp.event(string.format("edge-snap,%s,%s,%s", window.address, zone.column or "full", zone.row or "full")))
    else
      fit(window)
    end
  end, { timeout = 1, type = "oneshot" })
end

hl.on("window.active", function(window)
  if drag and drag.moving then
    -- Another window taking the focus in mid-drag is not the end of it.
    if window and window.address == drag.address then finish() end
  else
    start(window)
  end
end)

-- A window that has just opened, or was carried over by the dock or a shortcut.
-- A dragged one is fitted when it is let go.
local function fit_soon(window)
  if not window then return end
  local address = window.address
  -- After Omarchy has arranged it on its workspace.
  hl.timer(function()
    local arrived = find(address)
    if arrived and not (drag and drag.moving and drag.address == address) then fit(arrived) end
  end, { timeout = 20, type = "oneshot" })
end

hl.on("window.open", fit_soon)
hl.on("window.move_to_workspace", fit_soon)

-- An app that draws its own titlebar, and Super + drag, do reach the binds.
hl.bind("mouse:272", function()
  -- After the click has settled which window is active.
  hl.timer(function()
    if not (drag and drag.moving) then start(hl.get_active_window()) end
  end, { timeout = 1, type = "oneshot" })
end, { non_consuming = true })
hl.bind("mouse:272", function()
  if drag and drag.moving then finish() end
end, { non_consuming = true, release = true, ignore_mods = true })

stop()
