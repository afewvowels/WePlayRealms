-- Energy storm fronts in the shadow realm.
--
-- A storm is a front: a diagonal band (always at 45 degrees, so it cuts across
-- a factory's rows and columns) that sweeps across a world's opened shadow
-- cells, advancing a step about once a minute. Cells the band touches are
-- storming. A storm is the latent energy in the air spiking, not sky lightning:
--   * Every Realm Anchor in a storming cell draws STORM_SURGE times its usual
--     power until the front moves on, unless the cell is anchored in all three
--     realms. A braced pair (an anchor below the one above) also holds its cell
--     calm.
--   * Anywhere else the storm rages: arcs jump between production buildings in
--     the cell (they burn as the machines draw on the ether), damaging both
--     ends. Belts, inserters, poles, chests and walls are left alone. Stability Pylons ground them: an arc that would hit a
--     building in a pylon's coverage snaps harmlessly to the pylon instead.
--     A phase vessel is sheltered the same way: anything standing on its hull
--     plating is grounded by its Harmonic Stabilizers, and the Harmonic Anchor
--     it docks on never takes an arc.
--
-- The cell planner shows it: storming cells are filled with storm colours and
-- labelled, and the front's leading edge is drawn across the map with arrows
-- showing which way it's heading.
--
-- Between storms the realm is calm for a while. For testing:
--   /realms-storm start | stop | advance [steps]

local events = require("scripts.events")
local realms = require("scripts.realms")
local cells = require("scripts.cells")
local arcs = require("scripts.arcs")
local stability = require("scripts.stability")

local storms = {}

---------------------------------------------------------------------------
-- Tuning
---------------------------------------------------------------------------

local MIN = 60 * 60
local FIRST_CALM = { 5 * MIN, 10 * MIN }   -- before a world's first storm
local CALM = { 12 * MIN, 20 * MIN }        -- between storms
local STEP_EVERY = 1 * MIN                 -- the front advances this often...
local STEP = 64                            -- ...by this many tiles
local WIDTH = 192                          -- depth of the storming band, in tiles
local SURGE = 3                            -- anchor power multiplier in a storming cell
local CHECK = 600                          -- ticks between schedule checks
local CHEVRON_EVERY = 96                   -- tiles between arrows along the front
local ARC_EVERY = 45                       -- ticks between arcs, per raging cell
local ARC_DAMAGE = 20                      -- to each end of an arc
local ARC_REACH = 6                        -- tiles an arc can jump
local PYLON = "wpr-stability-pylon"
local STABILIZER = "wpr-harmonic-stabilizer"
local DOCK = "wpr-harmonic-anchor"
local HULL = "wpr-hull-plating"

-- Arcs only strike production buildings: they burn as those draw on the ether
-- for power. Belts, inserters, poles, chests, walls and the like are left alone.
local PRODUCTION = {
  ["assembling-machine"] = true, ["furnace"] = true, ["mining-drill"] = true, ["lab"] = true,
  ["rocket-silo"] = true, ["beacon"] = true,
}

-- Things arcs don't jump to (not buildings).
local NOT_BUILDINGS = {
  ["character"] = true, ["car"] = true, ["spider-vehicle"] = true, ["entity-ghost"] = true, ["tile-ghost"] = true,
  ["item-entity"] = true, ["item-request-proxy"] = true, ["corpse"] = true, ["character-corpse"] = true,
  ["resource"] = true, ["simple-entity"] = true, ["tree"] = true, ["fish"] = true, ["cliff"] = true,
  ["unit"] = true, ["unit-spawner"] = true, ["projectile"] = true, ["sticker"] = true, ["fire"] = true,
  ["construction-robot"] = true, ["logistic-robot"] = true, ["combat-robot"] = true,
}

storms.SURGE = SURGE

local DIRS = { { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }   -- diagonal headings

local EDGE_COLOUR = { 1.0, 0.85, 0.3, 0.9 }
local TRAIL_COLOUR = { 0.75, 0.55, 1.0, 0.5 }

---------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------

local function all()
  storage.storms = storage.storms or {}
  return storage.storms
end

local function of(world)
  local s = all()
  if not s[world.index] then
    s[world.index] = { state = "calm", next = game.tick + math.random(FIRST_CALM[1], FIRST_CALM[2]), set = {} }
  end
  return s[world.index]
end

-- Used by cells.lua (planner) and anchors.lua (power).
cells.is_storming = function(world, id)
  local s = storage.storms and storage.storms[world.index]
  return (s and s.set and s.set[id]) or false
end
cells.storm_surge = SURGE

local function shadow_of(world)
  return game.get_surface(realms.PREFIX .. world.name)
end

-- Every cell with ground in this world's shadow realm, with its outline's
-- extent along the storm's heading (u) and across it (t).
local function extents(world, nx, ny)
  local out = {}
  for id, seed in pairs(cells.ground_cells(world)) do
    local poly = cells.outline(world, seed)
    if #poly >= 3 then
      local u0, u1, t0, t1 = math.huge, -math.huge, math.huge, -math.huge
      for _, p in pairs(poly) do
        local u = p.x * nx + p.y * ny
        local t = -p.x * ny + p.y * nx
        u0, u1, t0, t1 = math.min(u0, u), math.max(u1, u), math.min(t0, t), math.max(t1, t)
      end
      out[id] = { u0 = u0, u1 = u1, t0 = t0, t1 = t1 }
    end
  end
  return out
end

---------------------------------------------------------------------------
-- Drawing the front on the planner
---------------------------------------------------------------------------

local function draw_front(world, st)
  local f = st.front
  for _, surface in pairs({ world, shadow_of(world) }) do
    if surface then
      local ids = {}
      if f then
        local nx, ny = f.nx, f.ny
        local tx, ty = -ny, nx
        local t0, t1 = f.t0 - 64, f.t1 + 64
        local function at(u, t) return { x = nx * u + tx * t, y = ny * u + ty * t } end
        -- leading edge, and the back of the band, faint
        local lead = rendering.draw_line({ color = EDGE_COLOUR, width = 3, from = at(f.pos, t0), to = at(f.pos, t1),
          surface = surface, render_mode = "chart", dash_length = 12, gap_length = 6 })
        ids[#ids + 1] = lead.id
        local back = rendering.draw_line({ color = TRAIL_COLOUR, width = 2, from = at(f.pos - WIDTH, t0),
          to = at(f.pos - WIDTH, t1), surface = surface, render_mode = "chart", dash_length = 6, gap_length = 10 })
        ids[#ids + 1] = back.id
        -- arrows ahead of the front, pointing where it's going
        local t = t0 + CHEVRON_EVERY / 2
        while t < t1 do
          local tip = at(f.pos + 28, t)
          for _, side in pairs({ -1, 1 }) do
            local tail = at(f.pos + 8, t + side * 16)
            local o = rendering.draw_line({ color = EDGE_COLOUR, width = 3, from = tail, to = tip,
              surface = surface, render_mode = "chart" })
            ids[#ids + 1] = o.id
          end
          t = t + CHEVRON_EVERY
        end
      end
      cells.planner_objects(surface, "storm-front", ids)
    end
  end
end

---------------------------------------------------------------------------
-- Moving the front
---------------------------------------------------------------------------

-- Is a point inside a convex polygon?
local function inside(poly, x, y)
  local sign = 0
  for i = 1, #poly do
    local a, b = poly[i], poly[i % #poly + 1]
    local c = (b.x - a.x) * (y - a.y) - (b.y - a.y) * (x - a.x)
    if c ~= 0 then
      local s = c > 0 and 1 or -1
      if sign == 0 then sign = s elseif s ~= sign then return false end
    end
  end
  return true
end

-- The buildings in each raging cell (refreshed every step of the front).
local function gather(world, st)
  st.raging = {}
  local shadow = shadow_of(world)
  if not shadow then return end
  for id in pairs(st.set) do
    if not cells.cell_braced(world, id) then
      local seed = cells.seed(world, id)
      local poly = seed and cells.outline(world, seed)
      if poly and #poly >= 3 then
        local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
        for _, p in pairs(poly) do
          x0, y0, x1, y1 = math.min(x0, p.x), math.min(y0, p.y), math.max(x1, p.x), math.max(y1, p.y)
        end
        local list = {}
        for _, e in pairs(shadow.find_entities_filtered({ area = { { x0, y0 }, { x1, y1 } } })) do
          if e.valid and e.health and PRODUCTION[e.type] and e.force.name ~= "enemy" and e.force.name ~= "neutral"
             and inside(poly, e.position.x, e.position.y) then
            list[#list + 1] = e
          end
        end
        if #list > 0 then st.raging[id] = list end
      end
    end
  end
end

local function apply(world, st, set)
  local changed = {}
  for id in pairs(st.set) do if not set[id] then changed[#changed + 1] = id end end
  for id in pairs(set) do if not st.set[id] then changed[#changed + 1] = id end end
  st.set = set
  for _, id in pairs(changed) do cells.refresh(world, id) end
  gather(world, st)
end

local function tell(world, key)
  for _, p in pairs(game.players) do
    if p.connected and realms.world_of(p.surface) == world then p.print({ key, world.name }) end
  end
end

local function finish(world, st, tick)
  apply(world, st, {})
  st.front = nil
  st.state = "calm"
  st.next = tick + math.random(CALM[1], CALM[2])
  draw_front(world, st)
  tell(world, "wpr-message.storm-passed")
end

local function step(world, st, tick)
  local f = st.front
  f.pos = f.pos + STEP
  f.next_step = tick + STEP_EVERY
  local ext = extents(world, f.nx, f.ny)
  local set, umax, t0, t1 = {}, -math.huge, f.t0, f.t1
  for id, e in pairs(ext) do
    if e.u1 >= f.pos - WIDTH and e.u0 <= f.pos then set[id] = true end
    umax = math.max(umax, e.u1)
    t0, t1 = math.min(t0, e.t0), math.max(t1, e.t1)
  end
  f.t0, f.t1 = t0, t1                       -- cells opened mid-storm widen the front
  if f.pos - WIDTH > umax then return finish(world, st, tick) end
  apply(world, st, set)
  draw_front(world, st)
end

function storms.start(world, tick)
  local st = of(world)
  local d = DIRS[math.random(#DIRS)]
  local len = math.sqrt(2)
  local nx, ny = d[1] / len, d[2] / len
  local ext = extents(world, nx, ny)
  local u0, t0, t1 = math.huge, math.huge, -math.huge
  for _, e in pairs(ext) do
    u0, t0, t1 = math.min(u0, e.u0), math.min(t0, e.t0), math.max(t1, e.t1)
  end
  if u0 == math.huge then
    st.next = tick + CALM[1]
    return false
  end
  st.state = "storm"
  st.front = { nx = nx, ny = ny, pos = u0 - STEP, t0 = t0, t1 = t1, next_step = tick }
  tell(world, "wpr-message.storm-coming")
  step(world, st, tick)
  return true
end

events.on_nth_tick(CHECK, function(e)
  for _, world in pairs(game.surfaces) do
    if realms.is_world(world) and shadow_of(world) then
      local st = of(world)
      if st.state == "calm" and e.tick >= st.next then storms.start(world, e.tick) end
    end
  end
end)

events.on_nth_tick(60, function(e)
  for windex, st in pairs(storage.storms or {}) do
    local world = game.get_surface(windex)
    if not world then
      storage.storms[windex] = nil
    elseif st.state == "storm" and st.front and e.tick >= st.front.next_step then
      step(world, st, e.tick)
    end
  end
end)

-- One arc in a raging cell: from a random building to another one nearby.
-- If either end is inside a Stability Pylon's coverage, the arc is grounded:
-- it snaps to the pylon and does no harm.
local function arc(list)
  local a
  for _ = 1, 4 do
    local i = math.random(#list)
    local e = list[i]
    if e.valid then a = e; break end
    table.remove(list, i)
    if #list == 0 then return end
  end
  if not a then return end
  local surface = a.surface
  local near = {}
  for _, e in pairs(surface.find_entities_filtered({ position = a.position, radius = ARC_REACH })) do
    if e ~= a and e.valid and e.health and PRODUCTION[e.type] and e.force.name ~= "enemy"
       and e.force.name ~= "neutral" then
      near[#near + 1] = e
    end
  end
  if #near == 0 then return end
  local b = near[math.random(#near)]
  local function nearest(name, e, radius)
    local best, bd
    for _, p in pairs(surface.find_entities_filtered({ name = name, position = e.position, radius = radius })) do
      local dx, dy = p.position.x - e.position.x, p.position.y - e.position.y
      local d = dx * dx + dy * dy
      if not bd or d < bd then best, bd = p, d end
    end
    return best
  end
  for _, e in pairs({ a, b }) do
    -- aboard a phase vessel (or its dock): the ship's stabilizers ground it
    if e.name == DOCK or e.name == STABILIZER
       or surface.get_tile(math.floor(e.position.x), math.floor(e.position.y)).name == HULL then
      local s = e.name == STABILIZER and e or nearest(STABILIZER, e, 30)
      if s and s ~= e then arcs.draw(surface, e.position, s.position) end
      return
    end
    if stability.pylon_covered(e) then
      local best, bd
      for _, p in pairs(surface.find_entities_filtered({ name = PYLON, position = e.position, radius = 40, force = e.force })) do
        local dx, dy = p.position.x - e.position.x, p.position.y - e.position.y
        local d = dx * dx + dy * dy
        if not bd or d < bd then best, bd = p, d end
      end
      if best then arcs.draw(surface, e.position, best.position) end   -- grounded
      return
    end
  end
  arcs.draw(surface, a.position, b.position)
  for _, e in pairs({ a, b }) do
    if e.valid and e.destructible then e.damage(ARC_DAMAGE, "enemy", "wpr-phase") end
  end
end

events.on_nth_tick(ARC_EVERY, function()
  for _, st in pairs(storage.storms or {}) do
    if st.state == "storm" and st.raging then
      for id, list in pairs(st.raging) do
        if #list == 0 then st.raging[id] = nil else arc(list) end
      end
    end
  end
end)

-- Planner drawings were wiped and redrawn (mod updated): put the front back.
events.on_configuration_changed(function()
  for windex, st in pairs(storage.storms or {}) do
    local world = game.get_surface(windex)
    if world then
      draw_front(world, st)
      if st.state == "storm" then gather(world, st) end
    end
  end
end)

commands.add_command("realms-storm", "Energy storms in this world's shadow realm: /realms-storm start | stop | advance [steps] (moves the front on now, 1 step = 64 tiles; starts a storm first if there isn't one)", function(cmd)
  local player = game.get_player(cmd.player_index)
  if not player then return end
  if not player.admin then player.print("Admins only."); return end
  local world = realms.world_of(player.surface)
  if not (world and shadow_of(world)) then player.print("This world has no shadow realm yet."); return end
  local st = of(world)
  local word, count = (cmd.parameter or ""):match("^%s*(%a*)%s*(%d*)")
  if word == "advance" then
    local n = math.max(1, math.min(100, tonumber(count) or 1))
    if st.state ~= "storm" and not storms.start(world, game.tick) then
      player.print("No open shadow cells for a storm to cross.")
      return
    end
    for _ = 1, n do
      if st.state ~= "storm" then break end
      step(world, st, game.tick)
    end
    if st.state == "storm" then
      local count_cells = table_size(st.set)
      player.print("Storm front moved on " .. n .. " step(s): " .. count_cells .. " cell(s) storming now.")
    end
    return
  end
  if word == "stop" then
    if st.state == "storm" then finish(world, st, game.tick) else player.print("No storm right now.") end
  else
    if st.state == "storm" then player.print("A storm is already sweeping through."); return end
    if not storms.start(world, game.tick) then player.print("No open shadow cells for a storm to cross.") end
  end
end)

return storms
