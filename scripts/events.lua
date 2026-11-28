-- Tiny event dispatcher: several modules can listen to the same event.
-- Modules call events.on(...) while loading; control.lua calls events.register()
-- once at the end, which hooks every collected handler into the game.

local events = {}

local handlers = {}     -- event id -> list of functions
local nth = {}          -- tick interval -> list of functions
local init_fns, config_fns, load_fns = {}, {}, {}

function events.on(id, fn)
  handlers[id] = handlers[id] or {}
  table.insert(handlers[id], fn)
end

function events.on_nth_tick(n, fn)
  nth[n] = nth[n] or {}
  table.insert(nth[n], fn)
end

function events.on_init(fn) table.insert(init_fns, fn) end
function events.on_configuration_changed(fn) table.insert(config_fns, fn) end
function events.on_load(fn) table.insert(load_fns, fn) end

function events.register()
  for id, list in pairs(handlers) do
    script.on_event(id, function(e)
      for _, fn in ipairs(list) do fn(e) end
    end)
  end
  for n, list in pairs(nth) do
    script.on_nth_tick(n, function(e)
      for _, fn in ipairs(list) do fn(e) end
    end)
  end
  script.on_init(function()
    for _, fn in ipairs(init_fns) do fn() end
  end)
  script.on_configuration_changed(function(data)
    for _, fn in ipairs(config_fns) do fn(data) end
  end)
  if #load_fns > 0 then
    script.on_load(function()
      for _, fn in ipairs(load_fns) do fn() end
    end)
  end
end

return events
