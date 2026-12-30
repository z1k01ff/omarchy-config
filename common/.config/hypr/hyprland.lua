-- Learn how to configure Hyprland: https://wiki.hypr.land/Configuring/Start/

-- Omarchy's bootstrap keeps path setup out of this user config.
dofile((os.getenv("OMARCHY_PATH") or "/usr/share/omarchy") .. "/default/hypr/bootstrap.lua")

-- Disable all Omarchy default bindings. Add your own in hypr/bindings.lua.
-- omarchy_default_bindings = false
--
-- Or disable only bindings for Omarchy's preinstalled apps/web apps while
-- keeping core window-manager bindings:
-- omarchy_preinstalled_bindings = false
--
-- Disable Omarchy's default touchpad gestures. Add your own in hypr/input.lua.
-- omarchy_default_gestures = false

-- Load Omarchy defaults.
require("default.hypr.omarchy")

-- Errors in the callbacks below are kept in desktop-log.
require("hypr.lua-errors")

-- Put your personal overrides in these files. They're loaded after Omarchy's
-- defaults so package updates can improve the defaults without rewriting your
-- ~/.config/hypr files.
require("hypr.monitors")
require("hypr.input")
require("hypr.bindings")
require("hypr.looknfeel")
require("hypr.autostart")

-- Toggle config flags dynamically.
require("default.hypr.toggles")

-- Add any other personal Hyprland configuration below.
-- o.window("qemu", { workspace = "5" })

-- Keep Telegram on one monitor so its right-click menu stays visible.
require("hypr.telegram-menu")

-- A click on a notification brings the app's window in front of the others.
require("hypr.raise-on-click")

-- A window seen over a maximized one can be clicked; clicking the maximized one
-- covers it.
require("hypr.maximized-stacking")

-- A window dragged to the top edge is maximized, to a side takes that half.
require("hypr.edge-snap")

-- Keep file choosers above every other window. An app ignores all input while
-- its chooser is open, so one hidden behind another window looks like a freeze.
o.window("folio-chooser", { pin = true })

-- Every browser window gets a titlebar with its buttons. Omarchy leaves it off
-- the ones that draw their own tab strip, which is a setting of each Chrome
-- profile, and those have no close button at all.
if hl.plugin.hyprbars then
  hl.window_rule({ match = { class = o.chromium_browsers }, ["hyprbars:no_bar"] = false })
end

-- Right click pastes in terminals; copy and paste in any keyboard layout.
require("hypr.paste")

-- Settings of this computer only: touchpad, extra keys. Loaded last.
require("hypr.device")
