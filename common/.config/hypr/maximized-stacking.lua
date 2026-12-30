-- Keep what is seen and what is clicked the same around a maximized window.
--
-- Hyprland (seen on 0.57.2) draws a floating window over a maximized or
-- fullscreen one even after a click has raised the maximized one above it. The
-- window then shows on top while every click goes to the one beneath, so it can
-- be neither used nor dragged away.
--
-- Such a window is settled one way or the other: the one in use really comes to
-- the front, and the rest go behind the maximized window, as they would behind
-- any other window that was clicked. The dock brings them back. A dialog stays
-- in front, since the dock does not list it.
--
-- Now and then Hyprland also keeps drawing a window it has itself put behind the
-- maximized one (allowed_over_fullscreen is off, yet it is still on the screen
-- and takes no clicks). What is drawn can't be read from here, so while the
-- maximized window is in use every window behind is put there again, which hides
-- it for real. Only with the pointer on that monitor, though: restacking hands
-- the focus to the window under the pointer.

local CLAIMED_TAG = "omarchy-mode-floated" -- ordinary windows of a floating workspace

local function settle(workspace)
  local below, cover = {}, nil
  -- Listed from the bottom of the stack to the top. One higher up than the
  -- maximized window belongs behind it too if Hyprland has hidden it.
  for _, window in ipairs(hl.get_workspace_windows(workspace)) do
    if not cover and window.floating and (window.fullscreen or 0) ~= 0 then
      cover = window
    elseif window.floating and not window.pinned and not window.hidden
      and not (cover and (window.allowed_over_fullscreen or (window.fullscreen or 0) ~= 0)) then
      table.insert(below, window)
    end
  end
  if not cover then return end

  local active = hl.get_active_window()
  local pointed = hl.get_monitor_at_cursor()
  local cover_in_use = active and active.address == cover.address
    and pointed and cover.monitor and pointed.name == cover.monitor.name
  local front, back = {}, {}
  for _, window in ipairs(below) do
    local in_use = active and active.address == window.address
    local over = window.allowed_over_fullscreen
    if in_use or (over and not o.has_tag(window, CLAIMED_TAG)) then
      table.insert(front, window)
    elseif over or cover_in_use then
      table.insert(back, window)
    end
  end

  for _, window in ipairs(front) do
    hl.dispatch(hl.dsp.window.alter_zorder({ mode = "top", window = window }))
  end
  -- From the top one down, so they keep their order among themselves.
  for i = #back, 1, -1 do
    hl.dispatch(hl.dsp.window.alter_zorder({ mode = "bottom", window = back[i] }))
  end
end

local waiting = false
local function settle_soon()
  if waiting then return end
  waiting = true
  -- After the click or the focus change itself has finished.
  hl.timer(function()
    waiting = false
    for _, monitor in ipairs(hl.get_monitors()) do
      local workspace = monitor.active_workspace
      if workspace and (workspace.id or 0) > 0 then settle(workspace) end
    end
  end, { timeout = 1, type = "oneshot" })
end

for _, event in ipairs({ "window.active", "window.fullscreen", "window.move_to_workspace", "window.close" }) do
  hl.on(event, settle_soon)
end
settle_soon() -- a config reload can come in between

-- Raising a window with a click has no event of its own. The click still
-- reaches the window.
for _, button in ipairs({ "mouse:272", "mouse:273", "mouse:274" }) do
  hl.bind(button, settle_soon, { non_consuming = true })
end
