-- Extra autostart processes.
-- o.launch_on_start("my-service")

-- Reopen the windows from before the last shutdown, then keep track of them.
-- Remove this line to turn it off.
o.launch_on_start(os.getenv("HOME") .. "/.local/bin/window-session run")

-- Record window events, notifications and errors, to find bugs afterwards.
-- Read it with: desktop-log
o.launch_on_start("systemctl --user start desktop-log.service")

-- Keep one layout on every keyboard, so that windows do not type English while
-- the bar says Ukrainian.
o.launch_on_start("systemctl --user start layout-sync.service")

-- Proton VPN's icon on the bar, to turn the VPN on and off by hand. It does not
-- connect by itself. Without a tray to sit in it would open its window instead,
-- so wait for the bar first.
if o.cmd_present("protonvpn-app") then
  o.exec_on_start("gdbus wait --session --timeout 60 org.kde.StatusNotifierWatcher && " .. o.launch("protonvpn-app --start-minimized"))
end
