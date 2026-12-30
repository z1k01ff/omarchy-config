-- Keep Telegram's window inside its monitor, so its right-click menu stays visible.
--
-- Hyprland (seen on 0.57.2) opens an app's popup menus on the monitor that holds
-- the window's top-left corner. When a floating window hangs even 1px over the
-- left edge onto the neighbouring monitor, the menu opens over there, usually
-- hidden behind another window, and right-click seems dead.
--
-- There is no event for the end of a drag, so this looks twice a second and
-- only touches a window that has stopped moving.

local CLASS = "org.telegram.desktop"
local last_seen = {}

local function keep_inside(window)
  local monitor, workspace = window.monitor, window.workspace
  if not (monitor and workspace) or (workspace.id or 0) < 1 then return end -- minimized or special
  if not window.floating or (window.fullscreen or 0) ~= 0 then return end

  local width = math.floor(monitor.width / monitor.scale + 0.5)
  if (monitor.transform or 0) % 2 == 1 then
    width = math.floor(monitor.height / monitor.scale + 0.5)
  end

  local x, y = math.max(window.at.x, monitor.x), math.max(window.at.y, monitor.y)
  if x == window.at.x and y == window.at.y then return end

  if window.size.x > width then
    hl.dispatch(hl.dsp.window.resize({ x = width, y = window.size.y, relative = false, window = window }))
  end
  hl.dispatch(hl.dsp.window.move({ x = x, y = y, relative = false, window = window }))
end

hl.timer(function()
  local seen = {}
  for _, window in ipairs(hl.get_windows({ class = CLASS })) do
    local spot = window.at.x .. "," .. window.at.y
    seen[window.address] = spot
    if last_seen[window.address] == spot then
      keep_inside(window)
    end
  end
  last_seen = seen
end, { timeout = 500, type = "repeat" })
