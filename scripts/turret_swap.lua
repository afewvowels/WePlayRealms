-- The interstice cuts a turret's range. While a phase vessel crosses (or
-- anyone builds out there), each turret named in SWAPS is swapped for its
-- short-range copy, and swapped back when it reaches a realm again. Health,
-- direction, quality and stored energy carry over. (Circuit wires don't.)
--
-- Swaps ride on the clone events phase vessels raise when they move, and on
-- building in the interstice. They're queued and done on the next tick, so
-- the ship's own bookkeeping never holds an entity that's been swapped away
-- mid-event.

local events = require("scripts.events")
local realms = require("scripts.realms")

local turret_swap = {}

local SWAPS = { ["laser-turret"] = "wpr-phase-laser-turret" }
local BACK = {}
for normal, short in pairs(SWAPS) do BACK[short] = normal end

local function queue(entity)
  storage.turret_swaps = storage.turret_swaps or {}
  storage.turret_swaps[#storage.turret_swaps + 1] = entity
end

local function swap(old, name)
  if not (old and old.valid) or not prototypes.entity[name] then return end
  local surface, pos, dir, force = old.surface, old.position, old.direction, old.force
  local quality = old.quality and old.quality.name
  local ratio = (old.max_health and old.max_health > 0) and old.health / old.max_health or 1
  local energy = old.energy
  old.destroy({ raise_destroy = false })
  local new = surface.create_entity({
    name = name, position = pos, direction = dir, force = force, quality = quality,
    create_build_effect_smoke = false, raise_built = false,
  })
  if new then
    pcall(function() new.health = new.max_health * ratio end)
    pcall(function() new.energy = energy end)
  end
end

-- What this turret should be where it stands now, or nil if it's right already.
local function wanted(entity)
  if realms.is_interstice(entity.surface) then return SWAPS[entity.name] end
  return BACK[entity.name]
end

local function check(entity)
  if entity and entity.valid and wanted(entity) then queue(entity) end
end

events.on(defines.events.on_entity_cloned, function(e) check(e.destination) end)
events.on(defines.events.on_built_entity, function(e) check(e.entity) end)
events.on(defines.events.on_robot_built_entity, function(e) check(e.entity) end)
events.on(defines.events.script_raised_built, function(e) check(e.entity) end)
events.on(defines.events.script_raised_revive, function(e) check(e.entity) end)

events.on(defines.events.on_tick, function()
  local list = storage.turret_swaps
  if not (list and #list > 0) then return end
  storage.turret_swaps = nil
  for _, entity in pairs(list) do
    if entity.valid then
      local name = wanted(entity)
      if name then swap(entity, name) end
    end
  end
end)

return turret_swap
