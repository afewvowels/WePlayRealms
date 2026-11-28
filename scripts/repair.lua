-- Repair Towers: mend the ship they stand on.
--
-- Every second a tower heals up to REPAIR_TARGETS damaged buildings (the most
-- damaged first), each by the health miasma eats from a building in a second
-- at the current evolution (threats.miasma_building_rate). So one tower
-- keeps up with miasma on five buildings.
--
-- Reach: the whole ship. A tower on a hull works out its ship (the hull plating
-- within its stabilizers' combined reach, as vessels.scan does) every
-- RESCAN ticks and remembers what's aboard; between scans it only walks that
-- list. Off a ship (or if the scan fails) it falls back to one stabilizer's
-- reach (SHIP_RADIUS) around itself. Needs no power.
--
-- Rebuilding: every BUILD_EVERY ticks a tower rebuilds one destroyed building
-- aboard (a ghost), taking the part from its own storage (stock it like a
-- chest: walls, turrets, a spare stabilizer...). Stabilizers come first (the
-- ship falls without them), then walls and gates, then the rest. Each tower
-- keeps its own clock, so a few towers aboard rebuild that much faster.
--
-- A faint lavender line flashes from the tower to each building it mends.

local events = require("scripts.events")
local realms = require("scripts.realms")
local shared = require("prototypes.shared")
local vessels = require("scripts.vessels")
local threats = require("scripts.threats")

local repair = {}

local NAME = "wpr-repair-tower"
local STABILIZER = "wpr-harmonic-stabilizer"
local REPAIR_TARGETS = 5          -- buildings mended at once (research could raise it later)
local EVERY = 60                  -- ticks between repairs
local RESCAN = 600                -- ticks between working out the ship again
local BUILD_EVERY = 5 * 60        -- ticks between rebuilds, per tower (to tune: 5-10 s)
local BUILD_FIRST = { ["wpr-harmonic-stabilizer"] = 1, ["wpr-polychromatic-wall"] = 2, ["wpr-polychromatic-gate"] = 2 }
local R = shared.SHIP_RADIUS
local SKIP = { character = true, unit = true, ["entity-ghost"] = true, ["tile-ghost"] = true, corpse = true }

local function towers()
  storage.repair_towers = storage.repair_towers or {}
  return storage.repair_towers
end

local function register(entity)
  towers()[entity.unit_number] = { entity = entity, next_scan = 0 }
end

-- The evolution that sets miasma's strength (the same for every crossing).
local function evolution()
  return threats.evolution()
end

local function rescan(rec)
  local t = rec.entity
  rec.ship = nil
  rec.stabs = nil
  local stab = t.surface.find_entities_filtered({ position = t.position, radius = R + 2, name = STABILIZER, limit = 1 })[1]
  if stab then
    local ok, scan = pcall(vessels.scan, stab, { breaches = true })
    if ok and scan and scan.ok then
      rec.ship = scan.entities
      rec.stabs = {}
      for _, st in pairs(scan.stabs or {}) do
        if st.valid then rec.stabs[#rec.stabs + 1] = { x = st.position.x, y = st.position.y } end
      end
    end
  end
end

local function candidates(rec)
  local t = rec.entity
  if rec.ship then return rec.ship end
  return t.surface.find_entities_filtered({ position = t.position, radius = R, force = t.force })
end

local function mend(rec, tick)
  local t = rec.entity
  if tick >= (rec.next_scan or 0) then
    rescan(rec)
    rec.next_scan = tick + RESCAN
  end
  local damaged = {}
  for _, e in pairs(candidates(rec)) do
    if e.valid and not SKIP[e.type] and e.health and e.max_health and e.max_health > 0
       and e.health < e.max_health then
      damaged[#damaged + 1] = e
    end
  end
  if #damaged == 0 then return end
  table.sort(damaged, function(a, b) return a.health / a.max_health < b.health / b.max_health end)
  local amount = threats.miasma_building_rate(evolution()) * (EVERY / 60)
  for i = 1, math.min(REPAIR_TARGETS, #damaged) do
    local e = damaged[i]
    e.health = math.min(e.max_health, e.health + amount)
    rendering.draw_line({
      color = { 0.75, 0.6, 1.0, 0.55 }, width = 2, from = t, to = e,
      surface = t.surface, time_to_live = 20,
    })
  end
end

-- Ghosts aboard: within reach of the ship's stabilizers (or of the tower itself, off a ship).
local function ghosts(rec)
  local t = rec.entity
  local centres = (rec.stabs and #rec.stabs > 0) and rec.stabs or { { x = t.position.x, y = t.position.y } }
  local out, seen = {}, {}
  for _, c in pairs(centres) do
    for _, g in pairs(t.surface.find_entities_filtered({ type = "entity-ghost", position = c, radius = R, force = t.force })) do
      if g.valid and not seen[g.unit_number] then seen[g.unit_number] = true; out[#out + 1] = g end
    end
  end
  return out
end

-- Rebuild one ghost from the tower's storage. Returns true if it built one.
local function rebuild(rec)
  local t = rec.entity
  local inv = t.get_inventory(defines.inventory.chest)
  if not (inv and not inv.is_empty()) then return false end
  local list = ghosts(rec)
  table.sort(list, function(a, b)
    return (BUILD_FIRST[a.ghost_name] or 3) < (BUILD_FIRST[b.ghost_name] or 3)
  end)
  for _, g in pairs(list) do
    local proto = g.ghost_prototype
    local quality = g.quality and g.quality.name or "normal"
    for _, it in pairs(proto.items_to_place_this or {}) do
      local name = type(it) == "string" and it or it.name
      local count = (type(it) == "table" and it.count) or 1
      if inv.get_item_count({ name = name, quality = quality }) >= count then
        local _, built = g.revive({ raise_revive = true })
        if built and built.valid then
          inv.remove({ name = name, count = count, quality = quality })
          rendering.draw_line({
            color = { 0.6, 1.0, 0.7, 0.8 }, width = 3, from = t, to = built,
            surface = t.surface, time_to_live = 30,
          })
          rec.next_scan = 0                            -- it's aboard now: mend it too
          return true
        end
      end
    end
  end
  return false
end

events.on_nth_tick(EVERY, function(e)
  local list = storage.repair_towers
  if not list then return end
  for unit, rec in pairs(list) do
    if rec.entity.valid then
      mend(rec, e.tick)
      if e.tick >= (rec.next_build or 0) and rebuild(rec) then rec.next_build = e.tick + BUILD_EVERY end
    else
      list[unit] = nil
    end
  end
end)

local function on_built(e)
  local ent = e.entity or e.destination
  if ent and ent.valid and ent.name == NAME then register(ent) end
end
events.on(defines.events.on_built_entity, on_built)
events.on(defines.events.on_robot_built_entity, on_built)
events.on(defines.events.script_raised_built, on_built)
events.on(defines.events.script_raised_revive, on_built)
events.on(defines.events.on_entity_cloned, on_built)            -- phase vessels carry them

-- Anything built or lost aboard: rescan soon, so new buildings get mended.
local function ship_changed(e)
  local ent = e.entity or e.destination
  if not (ent and ent.valid) or not storage.repair_towers then return end
  for _, rec in pairs(storage.repair_towers) do
    if rec.entity.valid and rec.entity.surface == ent.surface then
      local dx, dy = rec.entity.position.x - ent.position.x, rec.entity.position.y - ent.position.y
      if dx * dx + dy * dy < (4 * R) * (4 * R) then rec.next_scan = math.min(rec.next_scan or 0, game.tick + EVERY) end
    end
  end
end
events.on(defines.events.on_built_entity, ship_changed)
events.on(defines.events.on_robot_built_entity, ship_changed)

return repair
