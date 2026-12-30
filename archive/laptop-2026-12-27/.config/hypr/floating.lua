-- Windows-style: every window floats instead of tiling. Loaded before
-- Omarchy's defaults so app-specific size rules still win.
hl.window_rule({ match = { class = ".*" }, float = true, center = true })
