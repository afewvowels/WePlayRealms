-- Latent energy: the shadow and astral realms power themselves.
--
-- Every open shadow cell holds a hidden "Latent Energy" source (an
-- electric-energy-interface) whose output is the cell's budget from the
-- planner (cells.cell_budget_mw: scaled by area, +25% per open neighbour).
-- A grid of hidden poles covers every open cell, one per 16 x 16 square,
-- wired to its neighbours, so:
--   * every powered building in an open cell is on the latent grid, no poles needed;
--   * open cells that touch share one network, so their budgets pool;
--   * separate groups of open cells stay separate grids;
--   * going over budget slows machines down like low power in vanilla.
-- Player poles in the shadow realm are wired into the latent grid, and any
-- generators players build there simply add to it.
--
-- The astral realm gets the same treatment: every cell open in the astral
-- realm (Realm Anchors open both; rifts only open the shadow side) has its own
-- hidden grid over its island and islets, and its own source at the same
-- budget as the shadow cell below. First pass: each side draws its full
-- budget. Keeping the two in step as one shared pool (script measuring each
-- side's draw) comes later.
--
-- Work happens only when cells change, chunks generate or poles are built,
-- plus a cheap check every 10 seconds (rifts can open cells too).

local events = require("scripts.events")
local realms = require("scripts.realms")
local cells = require("scripts.cells")

local latent = {}

local NODE = "wpr-latent-node"
local SOURCE = "wpr-latent-source"
local STEP = 16                 -- grid spacing in tiles (the node's supply area is STEP x STEP)
local HALF = STEP / 2
local POLE_REACH = STEP * 1.5   -- how far a player pole looks for a node to join

local function store(surface)
  storage.latent = storage.latent or {}
  local st = storage.latent[surface.index]
  if not st then
    st = { nodes = {}, sources = {} }
    storage.latent[surface.index] = st
  end
  return st
end

local function key(gx, gy) return gx .. "," .. gy end

-- Point inside a convex polygon (either winding).
local function inside(poly, x, y)
  local sign = 0
  local n = #poly
  for i = 1, n do
    local a, b = poly[i], poly[i % n + 1]
    local c = (b.x - a.x) * (y - a.y) - (b.y - a.y) * (x - a.x)
    if c ~= 0 then
      local s = c > 0 and 1 or -1
      if sign == 0 then sign = s elseif s ~= sign then return false end
    end
  end
  return true
end

-- Grid squares an open cell needs: any square whose centre or a corner is inside it.
local function squares_of(world, seed, want)
  local poly = cells.outline(world, seed)
  if #poly < 3 then return end
  local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
  for _, p in pairs(poly) do
    x0, y0 = math.min(x0, p.x), math.min(y0, p.y)
    x1, y1 = math.max(x1, p.x), math.max(y1, p.y)
  end
  local e = HALF - 0.5
  for gx = math.floor(x0 / STEP), math.floor(x1 / STEP) do
    for gy = math.floor(y0 / STEP), math.floor(y1 / STEP) do
      local cx, cy = gx * STEP + HALF, gy * STEP + HALF
      if inside(poly, cx, cy) or inside(poly, cx - e, cy - e) or inside(poly, cx + e, cy - e)
         or inside(poly, cx - e, cy + e) or inside(poly, cx + e, cy + e) then
        want[key(gx, gy)] = { gx = gx, gy = gy }
      end
    end
  end
  -- the seed's own square always (the source stands there)
  local gx, gy = math.floor(seed.x / STEP), math.floor(seed.y / STEP)
  want[key(gx, gy)] = { gx = gx, gy = gy }
end

local function generated(surface, x, y)
  return surface.is_chunk_generated({ math.floor(x / 32), math.floor(y / 32) })
end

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

local function set_output(source, mw)
  local per_tick = mw * 1000000 / 60
  source.power_production = per_tick
  source.electric_buffer_size = math.max(per_tick * 2, 1)
end

-- Wire player poles that aren't on the latent grid into it.
local function join_poles(surface, st, near)
  local nets = {}
  for _, n in pairs(st.nodes) do
    if n.valid then nets[n.electric_network_id or 0] = true end
  end
  local filter = { type = "electric-pole" }
  if near then filter.position, filter.radius = near.position, 0.5 end
  for _, pole in pairs(surface.find_entities_filtered(filter)) do
    if pole.valid and not realms.HIDDEN[pole.name] and not nets[pole.electric_network_id or 0] then
      local node = surface.find_entities_filtered({ name = NODE, position = pole.position,
                                                     radius = POLE_REACH, limit = 1 })[1]
      if node then
        wire(pole, node)
        nets[pole.electric_network_id or 0] = true
      end
    end
  end
end

-- Make one realm's hidden grid match its open cells (shadow or astral).
local function rebuild_side(world, shadow, open)
  local st = store(shadow)
  local force = game.forces.player

  -- nodes
  local want = {}
  local seeds = {}
  for id in pairs(open) do
    local seed = cells.seed(world, id)
    if seed then
      seeds[id] = seed
      squares_of(world, seed, want)
    end
  end
  for k, n in pairs(st.nodes) do
    if not want[k] or not n.valid then
      if n.valid then n.destroy() end
      st.nodes[k] = nil
    end
  end
  local added = false
  for k, sq in pairs(want) do
    if not st.nodes[k] then
      local x, y = sq.gx * STEP + HALF, sq.gy * STEP + HALF
      if generated(shadow, x, y) then
        local n = shadow.create_entity({ name = NODE, position = { x, y }, force = force,
                                         create_build_effect_smoke = false, raise_built = false })
        if n then
          hide(n)
          st.nodes[k] = n
          added = true
          for _, d in pairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
            local o = st.nodes[key(sq.gx + d[1], sq.gy + d[2])]
            if o and o.valid then wire(n, o) end
          end
        end
      else
        shadow.request_to_generate_chunks({ x, y }, 0)
      end
    end
  end

  -- sources, one per open cell
  for id, s in pairs(st.sources) do
    if not seeds[id] or not s.valid then
      if s.valid then s.destroy() end
      st.sources[id] = nil
    end
  end
  for id, seed in pairs(seeds) do
    local s = st.sources[id]
    if not s and generated(shadow, seed.x, seed.y) then
      s = shadow.create_entity({ name = SOURCE, position = { math.floor(seed.x) + 0.5, math.floor(seed.y) + 0.5 },
                                 force = force, create_build_effect_smoke = false, raise_built = false })
      if s then hide(s); st.sources[id] = s end
    end
    if s and s.valid then set_output(s, cells.cell_budget_mw(world, seed)) end
  end

  if added then join_poles(shadow, st) end
end

-- Cells open in the astral realm (Realm Anchors; rifts don't open astral cells).
local function astral_open_ids(world)
  local out = {}
  for id in pairs(cells.open_ids(world)) do
    if cells.state(world, id, "astral") == "open" then out[id] = true end
  end
  return out
end

-- Make both realms of a world match their open cells.
function latent.rebuild(world)
  local shadow = game.get_surface(realms.PREFIX .. world.name)
  if shadow then rebuild_side(world, shadow, cells.open_ids(world)) end
  local sky = game.get_surface(realms.ASTRAL_PREFIX .. world.name)
  if sky then rebuild_side(world, sky, astral_open_ids(world)) end
end

---------------------------------------------------------------------------
-- When to rebuild
---------------------------------------------------------------------------

local function mark(world)
  storage.latent_dirty = storage.latent_dirty or {}
  storage.latent_dirty[world.index] = true
end

local function worlds()
  local out = {}
  for windex in pairs(storage.cell_state or {}) do out[windex] = true end
  for windex in pairs(storage.rifts or {}) do out[windex] = true end
  return out
end

table.insert(cells.listeners, function(world) mark(world) end)

events.on_nth_tick(60, function()
  local dirty = storage.latent_dirty
  if not dirty or not next(dirty) then return end
  storage.latent_dirty = {}
  for windex in pairs(dirty) do
    local world = game.get_surface(windex)
    if world and world.valid then latent.rebuild(world) end
  end
end)

-- rifts can open cells without a state change; budgets follow neighbours
events.on_nth_tick(600, function()
  for windex in pairs(worlds()) do
    local world = game.get_surface(windex)
    if world and world.valid then mark(world) end
  end
end)

events.on(defines.events.on_chunk_generated, function(e)
  if not (realms.is_shadow(e.surface) or realms.is_astral(e.surface)) then return end
  local world = realms.world_of(e.surface)
  if world then mark(world) end
end)

local function built(e)
  local ent = e.entity or e.destination
  if not (ent and ent.valid and ent.type == "electric-pole") or realms.HIDDEN[ent.name] then return end
  if not (realms.is_shadow(ent.surface) or realms.is_astral(ent.surface)) then return end
  local st = storage.latent and storage.latent[ent.surface.index]
  if st then join_poles(ent.surface, st, ent) end
end
events.on(defines.events.on_built_entity, built)
events.on(defines.events.on_robot_built_entity, built)
events.on(defines.events.script_raised_built, built)
events.on(defines.events.script_raised_revive, built)

events.on_configuration_changed(function()
  for windex in pairs(worlds()) do
    local world = game.get_surface(windex)
    if world and world.valid then latent.rebuild(world) end
  end
end)

return latent
