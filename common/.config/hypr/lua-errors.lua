-- Hyprland shows an error in one of our callbacks on screen for a few seconds
-- and writes it nowhere. This puts it in desktop-log as well. Loaded before our
-- other files, so everything they register goes through it.

local last, last_time

local function recorded(callback)
  if type(callback) ~= "function" then return callback end
  return function(...)
    local result = table.pack(pcall(callback, ...))
    if result[1] then return table.unpack(result, 2, result.n) end

    local message = tostring(result[2])
    -- A repeating timer would write the same line many times a second.
    if message ~= last or os.time() - last_time >= 5 then
      last, last_time = message, os.time()
      hl.dispatch(hl.dsp.event("lua-error," .. message))
    end
    error(message, 0) -- still shown on screen
  end
end

for name, position in pairs({ on = 2, timer = 1, bind = 2 }) do
  local original = hl[name]
  hl[name] = function(...)
    local args = table.pack(...)
    args[position] = recorded(args[position])
    return original(table.unpack(args, 1, args.n))
  end
end
