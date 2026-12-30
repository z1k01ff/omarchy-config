-- Settings of the laptop only. Loaded after the shared ones.

-- These directions are Omarchy's own gestures; Hyprland rejects a second one.
for _, direction in ipairs({ "left", "right", "up", "down" }) do
  hl.gesture({ fingers = 3, direction = direction, action = "unset" })
end
for _, direction in ipairs({ "left", "right" }) do
  hl.gesture({ fingers = 4, direction = direction, action = "unset" })
end

-- MacBook-style touchpad: natural scrolling, tap to click (1 finger = left,
-- 2 = right, 3 = middle), tap-and-drag, and 3-finger swipe between workspaces.
hl.config({
  input = {
    touchpad = {
      natural_scroll = true,
      tap_to_click = true,
      tap_and_drag = true,
      drag_lock = false,
      clickfinger_behavior = true,
      disable_while_typing = true,
    },
  },
})
hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })

-- More MacBook-style gestures:
--   4 fingers left/right  – take the current window to the next/previous workspace
hl.gesture({ fingers = 4, direction = "left", action = function() hl.dispatch(hl.dsp.window.move({ workspace = "r+1", follow = true })) end })
hl.gesture({ fingers = 4, direction = "right", action = function() hl.dispatch(hl.dsp.window.move({ workspace = "r-1", follow = true })) end })

-- Shorter swipe is enough to switch, and swiping past the last workspace
-- creates a new empty one, like macOS Spaces.
hl.config({
  gestures = {
    workspace_swipe_distance = 200,
    workspace_swipe_cancel_ratio = 0.3,
    workspace_swipe_create_new = true,
  },
})

-- Mission Control: 3-finger swipe up shows thumbnails of all windows
-- (qs-hyprview in ~/.config/quickshell/qs-hyprview), swipe down closes it.
local expose = "quickshell ipc -c qs-hyprview call expose"
hl.on("hyprland.start", function()
  hl.exec_cmd("quickshell -c qs-hyprview -d")
end)
hl.gesture({ fingers = 3, direction = "up", action = function() hl.exec_cmd(expose .. " toggle workspaces") end })
hl.gesture({ fingers = 3, direction = "down", action = function() hl.exec_cmd(expose .. " close") end })
hl.layer_rule({ match = { namespace = "quickshell:expose" }, blur = true, dim_around = true })

-- Dictation keys from before Alt + Space and Right Alt became the defaults.
-- Remove these lines to give the keys back to applications.
if o.dictation_installed and o.dictation_installed() then
  o.rebind("SUPER + CTRL + X", "Toggle dictation", "omarchy-dictation toggle")
  o.bind_hold("F9", "Start dictation (push-to-talk)", "omarchy-dictation start", "Stop dictation (push-to-talk)", "omarchy-dictation stop")
end
