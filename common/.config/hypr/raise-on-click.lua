-- Bring a window to the front when its notification is clicked.
--
-- The app answers the click by asking for attention ("urgent"), and the Omarchy
-- shell then gives it the focus. Focus alone does not change the stacking order,
-- so a floating window stays hidden behind the others. A window that takes the
-- focus right after asking for attention is therefore raised here, and one
-- minimized to the dock first comes back to the workspace in front of the user.

local WINDOW_MS = 3000
local asked = {}

local function bring_up(address)
  local window = hl.get_window("address:" .. address)
  if not (window and window.workspace) then return end

  if window.workspace.name == "special:minimized" then
    local monitor = hl.get_active_monitor()
    local workspace = monitor and monitor.active_workspace
    if not workspace or (workspace.id or 0) < 1 then return end
    hl.dispatch(hl.dsp.window.move({ workspace = tostring(workspace.id), window = window }))
    hl.dispatch(hl.dsp.focus({ window = window }))
  end

  if window.floating then
    hl.dispatch(hl.dsp.window.alter_zorder({ mode = "top", window = window }))
  end
end

hl.on("window.urgent", function(window)
  if not window then return end
  local address = window.address
  local mark = {}
  asked[address] = mark
  hl.timer(function()
    if asked[address] == mark then asked[address] = nil end
  end, { timeout = WINDOW_MS, type = "oneshot" })
end)

hl.on("window.active", function(window)
  if not window or not asked[window.address] then return end
  local address = window.address
  asked[address] = nil
  -- After the focus change itself has finished.
  hl.timer(function() bring_up(address) end, { timeout = 1, type = "oneshot" })
end)
