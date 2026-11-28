-- Ship power: a phase vessel's Harmonic Stabilizers channel latent energy while
-- it crosses the interstice, so a ship can run laser (or Tesla) turrets off the
-- free energy of the realms instead of carrying ammo or draining accumulators.
--
-- When the tunnel opens round a crossing ship, a hidden grid is laid over its
-- hull (the same invisible nodes as the realms' latent grid, one per 16 x 16
-- square holding hull plating), with one hidden source giving
-- SHIP_LATENT_MW per stabilizer aboard. Player poles aboard are wired into it,
-- and so is any pole built aboard on the way. It all goes when the tunnel
-- closes (the ship lands). Shows up as "Latent Energy" in power statistics.

local events = require("scripts.events")
local realms = require("scripts.realms")
local shared = require("prototypes.shared")

local ship_power = {}

local NODE = "wpr-latent-node"
local SOURCE = "wpr-latent-source"
local STABILIZER = "wpr-harmonic-stabilizer"
local STEP = 16
local HALF = STEP / 2
local POLE_REACH = STEP * 1.5
local MW = shared.SHIP_LATENT_MW or 15

local function copper(e)
  return e.get_wire_connector(defines.wire_connector_id.pole_copper, true)
end

local function wire(a, b)
  pcall(function() copper(a).connect_to(copper(b), false, defines.wire_origin.script) end)
end

local function hide(e)
  e.destructible = false
  pcall(function() e.minable_flag = false end)
  pcall(function() e.operable = false end)
end

function ship_power.down(v)
  local p = v.power
  if not p then return end
  for _, n in pairs(p.nodes or {}) do if n.valid then n.destroy() end end
  if p.source and p.source.valid then p.source.destroy() end
  v.power = nil
end

-- Wire a player pole into the ship's grid (the nearest node in reach).
local function join(v, pole)
  local p = v.power
  if not (p and pole.valid) then return end
  local best, bd
  for _, n in pairs(p.nodes) do
    if n.valid and n.surface == pole.surface then
      local dx, dy = n.position.x - pole.position.x, n.position.y - pole.position.y
      local d = dx * dx + dy * dy
      if d <= POLE_REACH * POLE_REACH and (not bd or d < bd) then best, bd = n, d end
    end
  end
  if best then wire(pole, best) end
end

-- scan = vessels.scan's result for the ship on the interstice.
function ship_power.up(v, scan)
  ship_power.down(v)
  if not (scan and scan.tiles and v.stab and v.stab.valid) then return end
  local surface = v.stab.surface
  if not realms.is_interstice(surface) then return end
  -- one node per 16 x 16 square holding hull plating
  local squares, list = {}, {}
  for _, t in pairs(scan.tiles) do
    local gx, gy = math.floor(t.x / STEP), math.floor(t.y / STEP)
    local k = gx .. "," .. gy
    if not squares[k] then squares[k] = true; list[#list + 1] = { gx = gx, gy = gy } end
  end
  local nodes = {}
  for _, sq in pairs(list) do
    local n = surface.create_entity({ name = NODE, position = { sq.gx * STEP + HALF, sq.gy * STEP + HALF },
                                      force = v.stab.force })
    if n then hide(n); nodes[#nodes + 1] = n end
  end
  if #nodes == 0 then return end
  for i = 1, #nodes do
    for j = i + 1, #nodes do
      local a, b = nodes[i].position, nodes[j].position
      if math.abs(a.x - b.x) <= STEP and math.abs(a.y - b.y) <= STEP then wire(nodes[i], nodes[j]) end
    end
  end
  local stabs = 0
  for _, s in pairs(scan.stabs or {}) do if s.valid and s.name == STABILIZER then stabs = stabs + 1 end end
  stabs = math.max(1, stabs)
  local source = surface.create_entity({ name = SOURCE, position = nodes[1].position, force = v.stab.force })
  if source then
    hide(source)
    local per_tick = stabs * MW * 1000000 / 60
    source.power_production = per_tick
    source.electric_buffer_size = math.max(per_tick * 2, 1)
  end
  v.power = { nodes = nodes, source = source }
  for _, e in pairs(scan.entities or {}) do
    if e.valid and e.type == "electric-pole" and not realms.HIDDEN[e.name] then join(v, e) end
  end
end

-- A pole built aboard on the way joins the ship's grid.
local function built(e)
  local ent = e.entity
  if not (ent and ent.valid and ent.type == "electric-pole" and not realms.HIDDEN[ent.name]
          and realms.is_interstice(ent.surface)) then return end
  for _, v in pairs(storage.vessels or {}) do
    if v.power then join(v, ent) end
  end
end
events.on(defines.events.on_built_entity, built)
events.on(defines.events.on_robot_built_entity, built)

return ship_power
