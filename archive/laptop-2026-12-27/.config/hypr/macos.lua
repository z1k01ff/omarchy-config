-- macOS-style window behaviour.

-- Mission Control: 3-finger swipe up shows thumbnails of all windows
-- (qs-hyprview in ~/.config/quickshell/qs-hyprview), swipe down closes it.
local expose = "quickshell ipc -c qs-hyprview call expose"
hl.on("hyprland.start", function()
  hl.exec_cmd("quickshell -c qs-hyprview -d")
end)
hl.gesture({ fingers = 3, direction = "up", action = function() hl.exec_cmd(expose .. " toggle workspaces") end })
hl.gesture({ fingers = 3, direction = "down", action = function() hl.exec_cmd(expose .. " close") end })
hl.layer_rule({ match = { namespace = "quickshell:expose" }, blur = true, dim_around = true })
