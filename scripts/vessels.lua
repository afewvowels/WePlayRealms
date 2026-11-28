-- Phase vessels: ships that cross between realms through the interstice.
--
-- A vessel is the hull plating connected to its Harmonic Stabilizers, within
-- their combined reach: each reaches shared.SHIP_RADIUS, and neighbouring
-- stabilizers flow into one bigger shape, exactly like Stability Pylon coverage
-- (scripts/coverage.lua). One stabilizer is the docking core: the one that
-- sets down on the destination anchor (picked in the console). The hull must be sealed by polychromatic walls
-- against the outside; holes inside the hull are fine (a ring ship shelters its
-- middle, where Luminous Crystals will be collected later). The console
-- launches it to a named Harmonic Anchor in another realm of the same world:
-- the ship is lifted into the interstice for the crossing, then set down with
-- its stabilizer centred on that anchor.
--
-- Moving the ship: its hull tiles are laid at the other end, its buildings are
-- cloned there (keeping contents and settings), anyone aboard is carried
-- along, and the originals are removed and the ground they stood on restored.

local events = require("scripts.events")
local realms = require("scripts.realms")
local shared = require("prototypes.shared")
local geom = require("scripts.coverage")
local cells = require("scripts.cells")
local arcs = require("scripts.arcs")       -- the bolts
local tunnel = require("scripts.tunnel")   -- the crossing's visuals, shared with travellers on foot
local threats = require("scripts.threats") -- phase biters, meteors and miasma, shared too
local ship_power = require("scripts.ship_power") -- stabilizers channel latent energy while crossing

local vessels = {}

local STABILIZER = "wpr-harmonic-stabilizer"
local CONSOLE = "wpr-ship-console"
local ANCHOR = "wpr-harmonic-anchor"
local WALL = "wpr-polychromatic-wall"
local GATE = "wpr-polychromatic-gate"
local SEALS = { [WALL] = true, [GATE] = true }      -- what seals the hull
local HULL = "wpr-hull-plating"
local R = shared.SHIP_RADIUS
local S = shared.SHIP_STRIKE
local MAX_TILES = 20000           -- hull flood limit, so a runaway floor can't stall the game
local TRAVEL_SECONDS = 30
local EDGE = 3                    -- tiles around a blind landing that take its shock
local EDGE_DAMAGE = 150
local JOLT = { 0.1, 0.3 }         -- share of each wall's health a blind landing knocks off
local SLOT_SPACING = 256          -- tiles between vessels in the interstice
local SLOT_Y = 8192               -- well away from personal crossings (y = 0)
local WINDOW = "wpr_vessel_window"
local HUD = "wpr_vessel_hud"

-- Things a ship doesn't take along.
local LEAVE = {
  ["character"] = true, ["resource"] = true, ["cliff"] = true, ["unit"] = true,
  ["tree"] = true, ["simple-entity"] = true, ["fish"] = true, ["corpse"] = true,
}
-- (character corpses do travel: someone who falls during a crossing is carried home)

local function init_storage()
  storage.vessels = storage.vessels or {}             -- id -> vessel
  storage.vessel_of = storage.vessel_of or {}         -- stabilizer unit_number -> vessel id
  storage.harmonic_anchors = storage.harmonic_anchors or {}   -- unit_number -> { entity, name }
  storage.vessel_count = storage.vessel_count or 0
  storage.anchor_count = storage.anchor_count or 0
end
events.on_init(init_storage)
events.on_configuration_changed(init_storage)

local function key(x, y) return x .. "," .. y end

-- (a course is a flat table; table.deepcopy only exists in the data stage)
local function copy_course(c)
  local out = {}
  for k, v in pairs(c) do out[k] = v end
  return out
end

local function realm_label(surface)
  if realms.is_shadow(surface) then return { "wpr-gui.realm-shadow" } end
  if realms.is_astral(surface) then return { "wpr-gui.realm-astral" } end
  if realms.is_interstice(surface) then return { "wpr-gui.realm-interstice" } end
  return { "wpr-gui.realm-normal" }
end

---------------------------------------------------------------------------
-- Finding the ship
---------------------------------------------------------------------------

local DIRS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }

-- Work out the ship a stabilizer belongs to. Returns
-- { ok, error, error_pos, tiles = list of {x, y}, set = tiles by key,
--   stabs = the ship's stabilizers, entities = buildings aboard }.
-- opts.breaches: list the hull tiles open to the outside (scan.breaches)
-- instead of refusing an unsealed hull. (In the interstice the seal isn't
-- checked at all without it.)
function vessels.scan(stab, opts)
  local surface = stab.surface
  local sx, sy = math.floor(stab.position.x), math.floor(stab.position.y)
  if surface.get_tile(sx, sy).name ~= HULL then
    return { ok = false, error = "vessel-no-hull", error_pos = { x = sx, y = sy } }
  end

  -- the hull connected to this stabilizer
  local set, list = { [key(sx, sy)] = true }, {}
  local queue, head = { { sx, sy } }, 1
  local x0, y0, x1, y1 = sx, sy, sx, sy
  while queue[head] do
    local x, y = queue[head][1], queue[head][2]
    head = head + 1
    list[#list + 1] = { x = x, y = y }
    if x < x0 then x0 = x end
    if x > x1 then x1 = x end
    if y < y0 then y0 = y end
    if y > y1 then y1 = y end
    if #list > MAX_TILES then
      return { ok = false, error = "vessel-too-big", error_pos = { x = x, y = y } }
    end
    for _, d in pairs(DIRS) do
      local nx, ny = x + d[1], y + d[2]
      local k = key(nx, ny)
      if not set[k] and surface.get_tile(nx, ny).name == HULL then
        set[k] = true
        queue[#queue + 1] = { nx, ny }
      end
    end
  end
  local area = { { x0 - 1, y0 - 1 }, { x1 + 2, y1 + 2 } }

  -- every stabilizer standing on that hull is part of the ship
  local stabs, centres = {}, {}
  for _, s in pairs(surface.find_entities_filtered({ area = area, name = STABILIZER })) do
    if set[key(math.floor(s.position.x), math.floor(s.position.y))] then
      stabs[#stabs + 1] = s
      centres[#centres + 1] = { x = s.position.x, y = s.position.y }
    end
  end
  table.sort(stabs, function(a, b)
    if a.position.y ~= b.position.y then return a.position.y < b.position.y end
    return a.position.x < b.position.x
  end)

  -- all of the hull must be inside their combined reach (not checked in the
  -- interstice: a stabilizer lost on the way mustn't strand the ship)
  local crossing_now = realms.is_interstice(surface)
  local prep = (not crossing_now) and geom.prepare(centres, R, S) or nil
  for _, t in pairs(crossing_now and {} or list) do
    if not geom.covered(centres, t.x + 0.5, t.y + 0.5, R, S, prep) then
      return { ok = false, error = "vessel-too-big", error_pos = { x = t.x, y = t.y }, stabs = stabs }
    end
  end

  -- walls on the hull
  local walled = {}
  for _, w in pairs(surface.find_entities_filtered({ area = area, name = { WALL, GATE } })) do
    walled[key(math.floor(w.position.x), math.floor(w.position.y))] = true
  end

  -- the outside: everything off the hull that connects to the edge of the search box
  local bx0, by0, bx1, by1 = x0 - 1, y0 - 1, x1 + 1, y1 + 1
  local outside = {}
  local oq, oh = {}, 1
  local function seed(x, y)
    local k = key(x, y)
    if not set[k] and not outside[k] then outside[k] = true; oq[#oq + 1] = { x, y } end
  end
  for x = bx0, bx1 do seed(x, by0); seed(x, by1) end
  for y = by0, by1 do seed(bx0, y); seed(bx1, y) end
  while oq[oh] do
    local x, y = oq[oh][1], oq[oh][2]
    oh = oh + 1
    for _, d in pairs(DIRS) do
      local nx, ny = x + d[1], y + d[2]
      if nx >= bx0 and nx <= bx1 and ny >= by0 and ny <= by1 then seed(nx, ny) end
    end
  end

  -- sealed: every unwalled hull tile is away from the outside (holes inside are fine).
  -- Not checked in the interstice: the ship was sealed when it set out, and a
  -- wall lost to the crossing's threats mustn't strand it there.
  local crossing = realms.is_interstice(surface)
  local breaches = (opts and opts.breaches) and {} or nil
  for _, t in pairs((crossing and not breaches) and {} or list) do
    if not walled[key(t.x, t.y)] then
      for _, d in pairs(DIRS) do
        if outside[key(t.x + d[1], t.y + d[2])] then
          if not breaches then
            return { ok = false, error = "vessel-open", error_pos = { x = t.x, y = t.y }, stabs = stabs }
          end
          breaches[#breaches + 1] = { x = t.x, y = t.y }
          break
        end
      end
    end
  end

  -- what's aboard
  local entities = {}
  for _, e in pairs(surface.find_entities_filtered({ area = area })) do
    if e.valid and not LEAVE[e.type] and e.name ~= ANCHOR and not realms.HIDDEN[e.name]
       and set[key(math.floor(e.position.x), math.floor(e.position.y))] then
      entities[#entities + 1] = e
    end
  end
  return { ok = true, tiles = list, set = set, stabs = stabs, entities = entities, breaches = breaches }
end

-- A stabilizer of the ship a console stands on (and that ship's scan).
function vessels.stabilizer_for(console)
  local cx, cy = math.floor(console.position.x), math.floor(console.position.y)
  local nearest
  for _, s in pairs(console.surface.find_entities_filtered({
    name = STABILIZER, position = console.position, radius = 4 * R, force = console.force,
  })) do
    local scan = vessels.scan(s)
    if scan.set and scan.set[key(cx, cy)] then return s, scan end
    nearest = nearest or { s, scan }
  end
  if nearest then return nearest[1], nearest[2] end
  return nil
end

-- The anchor a stabilizer is sitting on, if any.
local function anchor_under(stab)
  local a = stab.surface.find_entities_filtered({ name = ANCHOR, position = stab.position, radius = 0.6 })[1]
  return a
end

---------------------------------------------------------------------------
-- Vessels and anchors
---------------------------------------------------------------------------

-- The vessel a ship belongs to: shared by all its stabilizers.
local function vessel_for(stab, scan)
  init_storage()
  local stabs = (scan and scan.stabs and #scan.stabs > 0) and scan.stabs or { stab }
  local id
  for _, s in pairs(stabs) do
    local sid = storage.vessel_of[s.unit_number]
    if sid and storage.vessels[sid] then id = id or sid end
  end
  if not id then
    storage.vessel_count = storage.vessel_count + 1
    id = storage.vessel_count
    storage.vessels[id] = { id = id, name = "Vessel " .. id, state = "idle" }
  end
  for _, s in pairs(stabs) do storage.vessel_of[s.unit_number] = id end
  local v = storage.vessels[id]
  -- the docking core: the chosen one if it's still aboard, else the first
  local core
  for _, s in pairs(stabs) do if s.unit_number == v.core then core = s end end
  core = core or stabs[1]
  v.core = core.unit_number
  v.stab = core
  return v
end

local function register_anchor(a)
  init_storage()
  if storage.harmonic_anchors[a.unit_number] then return end
  storage.anchor_count = storage.anchor_count + 1
  storage.harmonic_anchors[a.unit_number] = { entity = a, name = "Anchor " .. storage.anchor_count }
end

-- The realms of a world: astral (made on first use; open to all while testing),
-- normal, and shadow if it exists.
local function realms_of(world)
  local out = {}
  if realms.get_astral then out[#out + 1] = realms.get_astral(world) end
  out[#out + 1] = world
  local shadow = game.get_surface(realms.PREFIX .. world.name)
  if shadow then out[#out + 1] = shadow end
  return out
end

-- A blind landing spot: somewhere in the same Voronoi cell the ship left from
-- (cells line up across every realm of a world), with room for the ship.
local function blind_spot(origin, pos)
  local world = realms.world_of(origin)
  local seed = world and cells.at(world, pos)
  if not seed then return { x = math.floor(pos.x), y = math.floor(pos.y) } end
  local poly = cells.outline(world, seed)
  local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
  for _, p in pairs(poly) do
    x0, y0, x1, y1 = math.min(x0, p.x), math.min(y0, p.y), math.max(x1, p.x), math.max(y1, p.y)
  end
  local best, best_room
  for _ = 1, 40 do
    local x, y = x0 + math.random() * (x1 - x0), y0 + math.random() * (y1 - y0)
    local room = cells.inside_distance(poly, x, y)
    if room >= R + 2 then return { x = math.floor(x), y = math.floor(y) } end
    if room > 0 and (not best_room or room > best_room) then best, best_room = { x = x, y = y }, room end
  end
  best = best or { x = seed.x, y = seed.y }
  return { x = math.floor(best.x), y = math.floor(best.y) }
end

-- Where a ship can go from `surface` (in world `world`): every Harmonic Anchor
-- in any realm of that world, its own realm included (except `here`, the one
-- it's docked on), and a blind ("uncharted") crossing to each other realm.
-- A course is { anchor = unit } or { blind = surface index }.
local function destinations(surface, world, here)
  world = world or realms.world_of(surface)
  local out = {}
  for unit, rec in pairs(storage.harmonic_anchors or {}) do
    local a = rec.entity
    if not (a and a.valid) then
      storage.harmonic_anchors[unit] = nil
    elseif unit ~= here and world and realms.world_of(a.surface) == world then
      out[#out + 1] = { course = { anchor = unit }, caption = { "", "[", realm_label(a.surface), "] ", rec.name },
                        sort = "a" .. rec.name }
    end
  end
  if world and realms.is_world(world) then
    for _, r in pairs(realms_of(world)) do
      if r ~= surface then
        out[#out + 1] = { course = { blind = r.index }, caption = { "wpr-gui.vessel-uncharted", realm_label(r) },
                          sort = "b" .. r.index }
      end
    end
  end
  table.sort(out, function(p, q) return p.sort < q.sort end)
  return out
end

---------------------------------------------------------------------------
-- Moving a ship from one place to another
---------------------------------------------------------------------------

-- Moves the ship found by `scan` so its stabilizer tile lands on `to_tile`.
-- `under` (optional) records the ground replaced at the destination, so it can
-- be put back when the ship leaves again. Returns the stabilizer's new entity.
local function move_ship(stab, scan, dest, to_tile, ground_back, under)
  local from = stab.surface
  local spos = { x = stab.position.x, y = stab.position.y }   -- stab is destroyed below
  local old_stabs = {}
  for _, s in pairs(scan.stabs or { stab }) do
    old_stabs[#old_stabs + 1] = { unit = s.unit_number, x = s.position.x, y = s.position.y }
  end
  local fx, fy = math.floor(spos.x), math.floor(spos.y)
  local dx, dy = to_tile.x - fx, to_tile.y - fy
  realms.ensure_chunks(dest, { x = to_tile.x, y = to_tile.y }, math.ceil((R + 2) / 32))

  -- the interstice keeps nothing: clear out anything left in the ship's slot
  -- (wreckage, remnants, dropped items from an earlier crossing)
  local function sweep(surface, ox, oy)
    if not realms.is_interstice(surface) then return end
    for _, t in pairs(scan.tiles) do
      local area = { { t.x + ox, t.y + oy }, { t.x + ox + 1, t.y + oy + 1 } }
      for _, e in pairs(surface.find_entities_filtered({ area = area })) do
        if e.valid and e.type ~= "character" and not realms.HIDDEN[e.name] then e.destroy() end
      end
    end
  end
  sweep(dest, dx, dy)

  -- lay the hull, remembering what it covers
  local tiles = {}
  for _, t in pairs(scan.tiles) do
    local nx, ny = t.x + dx, t.y + dy
    if under then under[key(nx, ny)] = dest.get_tile(nx, ny).name end
    tiles[#tiles + 1] = { name = HULL, position = { nx, ny } }
  end
  dest.set_tiles(tiles, false, false, true, false)

  -- buildings, then people
  local stab_unit = stab.unit_number
  from.clone_entities({ entities = scan.entities, destination_offset = { dx, dy }, destination_surface = dest })
  for _, player in pairs(game.players) do
    local c = player.character
    if c and c.valid and c.surface == from
       and scan.set[key(math.floor(c.position.x), math.floor(c.position.y))] then
      realms.move_player(player, { c.position.x + dx, c.position.y + dy }, dest)
    end
  end

  -- remove the originals and give the ground back
  for _, e in pairs(scan.entities) do
    if e.valid then e.destroy({ raise_destroy = false }) end
  end
  local restore = {}
  for _, t in pairs(scan.tiles) do
    local name = ground_back(t.x, t.y)
    restore[#restore + 1] = { name = name, position = { t.x, t.y } }
  end
  from.set_tiles(restore, false, false, true, false)
  sweep(from, 0, 0)               -- and leave nothing behind out there

  -- every stabilizer keeps its vessel; return the core's new entity
  local new
  for _, o in pairs(old_stabs) do
    local n = dest.find_entities_filtered({ name = STABILIZER, position = { o.x + dx, o.y + dy }, radius = 0.6 })[1]
    local id = storage.vessel_of[o.unit]
    storage.vessel_of[o.unit] = nil
    if n then
      if id then
        storage.vessel_of[n.unit_number] = id
        local v = storage.vessels[id]
        if v and v.core == o.unit then v.core = n.unit_number end
      end
      if o.unit == stab_unit then new = n end
    end
  end
  return new
end

local function interstice()
  return game.get_surface(realms.INTERSTICE) or realms.interstice_surface()
end

local function hud(player, v)
  local old = player.gui.top[HUD]
  if old then old.destroy() end
  if not v then return end
  local f = player.gui.top.add({ type = "frame", name = HUD, direction = "vertical", caption = v.name })
  f.add({ type = "label", name = "left" })
  f.add({ type = "progressbar", name = "bar" }).style.horizontally_stretchable = true
end

local function passengers(surface, set)
  local out = {}
  for _, player in pairs(game.players) do
    local c = player.character
    if c and c.valid and c.surface == surface and set[key(math.floor(c.position.x), math.floor(c.position.y))] then
      out[#out + 1] = player
    end
  end
  return out
end

-- The tunnel around a ship in the interstice (scripts/tunnel.lua): its hull is
-- the floor, everyone aboard sees it. Viewers are refreshed every 30 ticks.
local function open_tunnel(v, scan)
  if v.fx then tunnel.close(v.fx) end
  v.fx = nil
  if not (scan and scan.tiles and v.stab and v.stab.valid) then return end
  v.fx = tunnel.open({ surface = v.stab.surface, tiles = scan.tiles, floor = "hull" })
  v.viewers = passengers(v.stab.surface, scan.set or {})
  ship_power.up(v, scan)
end

-- The ship's stabilizers, from what's aboard (refreshed at every seal check).
local function stabilizers_of(v)
  local out = {}
  for _, e in pairs(v.aboard or {}) do
    if e.valid and e.name == STABILIZER then out[#out + 1] = e end
  end
  if #out == 0 and v.stab and v.stab.valid then out[1] = v.stab end
  return out
end

local function characters(players)
  local out = {}
  for _, p in pairs(players or {}) do
    if p.valid and p.character and p.character.valid then out[#out + 1] = p.character end
  end
  return out
end

local function close_tunnel(v)
  ship_power.down(v)
  if v.fx then tunnel.close(v.fx) end
  threats.clear(v.threats)
  v.fx = nil
  v.threats = nil
  v.viewers = nil
  v.breach, v.breach_check, v.next_bolt, v.aboard = nil, nil, nil, nil
end

---------------------------------------------------------------------------
-- Hull breaches: a ship opened to the void mid-crossing doesn't stop, but
-- the interstice gets in. Lightning arcs between the buildings aboard,
-- damaging both ends, faster the bigger the breach, until the walls are
-- rebuilt or the ship lands.
---------------------------------------------------------------------------

local BREACH_CHECK = 120          -- ticks between seal checks while crossing
local BOLT_DAMAGE = 30            -- to each end of a bolt
local BOLT_REACH = 12             -- tiles a bolt can jump
local BOLT_LIFE = 8               -- ticks a bolt stays on screen
local function bolt_interval(n) return math.max(8, 50 - 4 * n) end   -- n = open hull tiles

local function check_breach(v, tick)
  local scan = vessels.scan(v.stab, { breaches = true })
  v.breach_check = tick + BREACH_CHECK
  if not scan.ok then return end
  v.aboard = scan.entities
  local n = scan.breaches and #scan.breaches or 0
  local was = (v.breach or 0) > 0
  v.breach = n
  if n > 0 and not was then
    v.next_bolt = tick + 10
    for _, p in pairs(v.viewers or {}) do if p.valid then p.print({ "wpr-message.vessel-breach", v.name }) end end
  elseif n == 0 and was then
    for _, p in pairs(v.viewers or {}) do if p.valid then p.print({ "wpr-message.vessel-sealed", v.name }) end end
  end
end

-- One bolt: a jagged violet line between two buildings near each other
-- (around `at`, within `radius`, if given).
local function strike(v, at, radius)
  local list = {}
  for _, e in pairs(v.aboard or {}) do
    if e.valid and e.health then
      local ok = true
      if at then
        local dx, dy = e.position.x - at.x, e.position.y - at.y
        ok = dx * dx + dy * dy <= radius * radius
      end
      if ok then list[#list + 1] = e end
    end
  end
  if #list < 2 then return end
  local a = list[math.random(#list)]
  local near = {}
  for _, e in pairs(list) do
    if e ~= a then
      local dx, dy = e.position.x - a.position.x, e.position.y - a.position.y
      if dx * dx + dy * dy <= BOLT_REACH * BOLT_REACH then near[#near + 1] = e end
    end
  end
  if #near == 0 then return end
  local b = near[math.random(#near)]
  arcs.draw(a.surface, a.position, b.position, BOLT_LIFE)
  for _, e in pairs({ a, b }) do
    if e.valid and e.destructible then e.damage(BOLT_DAMAGE, "enemy", "wpr-phase") end
  end
end

-- A wall lost or rebuilt out there: check the seal straight away.
local function walls_changed(e)
  local ent = e.entity or e.destination
  if not (ent and ent.valid and (ent.type == "wall" or ent.type == "gate") and realms.is_interstice(ent.surface)) then return end
  for _, v in pairs(storage.vessels or {}) do
    if v.fx then v.breach_check = game.tick + 1 end
  end
end
for _, ev in pairs({ "on_entity_died", "on_player_mined_entity", "on_robot_mined_entity", "on_built_entity",
                     "on_robot_built_entity", "script_raised_built", "script_raised_destroy" }) do
  events.on(defines.events[ev], walls_changed)
end

---------------------------------------------------------------------------
-- Losing parts mid-crossing. Everything aboard can be destroyed out there.
--   * A damaged Harmonic Stabilizer leaks: lightning arcs between the
--     buildings in its reach, more often the more damaged it is.
--   * Losing the core stabilizer hands the job to another one.
--   * Losing the last console, or the last stabilizer, starts a 15 second
--     countdown to an uncontrolled landing: the ship drops out of the
--     interstice and crashes down in the cell it set out from, in the realm
--     above or below the one it left. Putting a console (or stabilizer) back
--     aboard in time, by hand or by robot, calls it off.
---------------------------------------------------------------------------

local LEAK_EVERY = 20             -- ticks between leak checks
local LEAK_CHANCE = 0.6           -- chance of a bolt per check, for a stabilizer at zero health

local CRASH_DELAY = 15 * 60       -- ticks to put the lost part back before the ship falls
local crash_land                  -- (defined with the landings, below)

local function in_ship(v, pos)
  local fx = v.fx
  if not fx then return false end
  if not fx.set then                                    -- (tunnels from before 0.4.14)
    fx.set = {}
    for _, t in pairs(fx.tiles) do fx.set[key(t.x, t.y)] = true end
  end
  return fx.set[key(math.floor(pos.x), math.floor(pos.y))] or false
end

local function ship_box(v)
  local b = v.fx and v.fx.box
  if b then return { { b.x0 - 1, b.y0 - 1 }, { b.x1 + 2, b.y1 + 2 } } end
  local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
  for _, t in pairs(v.fx and v.fx.tiles or {}) do
    x0, y0, x1, y1 = math.min(x0, t.x), math.min(y0, t.y), math.max(x1, t.x), math.max(y1, t.y)
  end
  return { { x0 - 1, y0 - 1 }, { x1 + 2, y1 + 2 } }
end

-- Another of the ship's stabilizers, when the core is gone.
local function repick(v)
  local surface = game.get_surface(realms.INTERSTICE)
  if not (surface and v.fx) then return nil end
  for _, s in pairs(surface.find_entities_filtered({ area = ship_box(v), name = STABILIZER })) do
    if in_ship(v, s.position) then
      storage.vessel_of[s.unit_number] = v.id
      v.stab, v.core = s, s.unit_number
      return s
    end
  end
  return nil
end

-- The countdown: a warning panel near the top of the screen of everyone
-- aboard (above the middle, so it doesn't cover the crew).
local BANNER = "wpr_crash_banner"
local BANNER_W = 460              -- GUI units
local BANNER_Y = 0.2              -- share of the screen height from the top...
local BANNER_DROP = -100          -- ...raised by about the panel's own height (GUI units)

local function clear_countdown(v)
  local c = v.crash
  if not c then return end
  if c.marker then
    local obj = rendering.get_object_by_id(c.marker)
    if obj and obj.valid then obj.destroy() end
  end
  for _, p in pairs(game.players) do
    for _, root in pairs({ p.gui.screen, p.gui.center }) do      -- (center: 0.4.15/0.4.16)
      local b = root[BANNER]
      if b and b.tags and b.tags.vessel == v.id then b.destroy() end
    end
  end
end

local function show_countdown(v, tick)
  local c = v.crash
  local left = math.max(0, math.ceil((c.at - tick) / 60))
  for _, p in pairs(v.viewers or {}) do
    if p.valid then
      local b = p.gui.screen[BANNER]
      if not b then
        b = p.gui.screen.add({ type = "frame", name = BANNER, direction = "vertical", tags = { vessel = v.id } })
        b.style.width = BANNER_W
        b.ignored_by_interaction = true
        local l = b.add({ type = "label", name = "title" })
        l.style.font = "default-large-bold"
        l.style.font_color = { 1, 0.35, 0.4 }
        local h = b.add({ type = "label", name = "hint" })
        h.style.single_line = false
        h.style.maximal_width = 420
      end
      local res, sc = p.display_resolution, p.display_scale
      b.location = { x = math.floor((res.width - BANNER_W * sc) / 2), y = math.max(0, math.floor(res.height * BANNER_Y + BANNER_DROP * sc)) }
      b.title.caption = { "wpr-gui.crash-title", left }
      b.hint.caption = { "wpr-gui.crash-hint-" .. c.why }
    end
  end
end

-- Has the lost part been put back? Then the landing is called off.
local function part_back(v)
  local surface = game.get_surface(realms.INTERSTICE)
  if not surface then return false end
  local name = v.crash.why == "console" and CONSOLE or STABILIZER
  for _, e in pairs(surface.find_entities_filtered({ area = ship_box(v), name = name })) do
    if in_ship(v, e.position) then return true end
  end
  return false
end

local function on_part_died(e)
  local ent = e.entity
  if not (ent and ent.valid and (ent.name == CONSOLE or ent.name == STABILIZER)) then return end
  if not realms.is_interstice(ent.surface) then return end
  for _, v in pairs(storage.vessels or {}) do
    if v.fx and not v.crash and in_ship(v, ent.position) then
      local left = 0
      for _, other in pairs(ent.surface.find_entities_filtered({ area = ship_box(v), name = ent.name })) do
        if other ~= ent and in_ship(v, other.position) then left = left + 1 end
      end
      if left == 0 then
        v.crash = { x = ent.position.x, y = ent.position.y, why = ent.name == CONSOLE and "console" or "stabilizer",
                    at = game.tick + CRASH_DELAY }
        for _, p in pairs(v.viewers or {}) do
          if p.valid then p.print({ "wpr-message.vessel-falling-" .. v.crash.why, v.name, CRASH_DELAY / 60 }) end
        end
      end
      return
    end
  end
end
for _, ev in pairs({ "on_entity_died", "on_player_mined_entity", "on_robot_mined_entity" }) do
  events.on(defines.events[ev], on_part_died)
end

events.on(defines.events.on_tick, function(e)
  for _, v in pairs(storage.vessels or {}) do
    local crossing = v.state == "transit" or v.state == "holding" or v.state == "adrift"
    if v.crash and not v.fx then v.crash = nil end
    if v.crash then
      if e.tick >= v.crash.at then
        clear_countdown(v)
        crash_land(v)
        goto continue
      end
      if e.tick % 30 == 0 and part_back(v) then
        clear_countdown(v)
        local why = v.crash.why
        v.crash = nil
        for _, p in pairs(v.viewers or {}) do if p.valid then p.print({ "wpr-message.vessel-saved-" .. why, v.name }) end end
      elseif e.tick % 6 == 0 then
        show_countdown(v, e.tick)
      end
    end
    if crossing and not (v.stab and v.stab.valid) and v.fx then repick(v) end
    -- (while a lost last stabilizer is being replaced, the ship still crosses without one)
    if crossing and v.fx and ((v.stab and v.stab.valid and realms.is_interstice(v.stab.surface)) or v.crash) then
      if v.fx and e.tick % LEAK_EVERY == 0 then
        for _, s in pairs(v.aboard or {}) do
          if s.valid and s.name == STABILIZER and s.health and s.health < s.max_health
             and math.random() < LEAK_CHANCE * (1 - s.health / s.max_health) then
            strike(v, s.position, R)
          end
        end
      end
      if not v.fx and e.tick >= (v.fx_retry or 0) then         -- (crossings from before 0.4.8)
        open_tunnel(v, vessels.scan(v.stab))
        if not v.fx then v.fx_retry = e.tick + 300 end
      end
      if v.fx then
        tunnel.tick(v.fx, v.viewers or {}, e.tick)
        if e.tick >= (v.breach_check or 0) and v.stab and v.stab.valid then check_breach(v, e.tick) end
        if (v.breach or 0) > 0 and e.tick >= (v.next_bolt or 0) then
          strike(v)
          v.next_bolt = e.tick + bolt_interval(v.breach)
        end
        local stabs = stabilizers_of(v)
        if not v.threats then
          local from = v.from_surface and game.get_surface(v.from_surface)
          v.threats = threats.new(threats.evolution(), v.start_tick, #stabs)
        end
        -- threats only while crossing; holding outside the destination is calm
        threats.tick(v.threats, { surface = v.fx.surface, fx = v.fx, mode = "hull",
                                  targets = characters(v.viewers), active = v.state == "transit",
                                  stabilizers = stabs, stabilizer_count = math.max(1, v.stab_count or #stabs),
                                  breached = (v.breach or 0) > 0 }, e.tick)
      end
    elseif v.fx then
      close_tunnel(v)
    end
    ::continue::
  end
end)

-- Launch on a course: returns nil or an error key.
function vessels.launch(stab, course)
  local scan = vessels.scan(stab, { breaches = true })   -- an unsealed ship may launch (and takes the damage)
  if not scan.ok then return scan.error end
  if not course then return "vessel-no-destination" end
  if course.anchor then
    local rec = storage.harmonic_anchors[course.anchor]
    if not (rec and rec.entity and rec.entity.valid) then return "vessel-no-destination" end
  elseif not (course.blind and game.get_surface(course.blind)) then
    return "vessel-no-destination"
  end
  local v = vessel_for(stab, scan)
  if v.state == "transit" or v.state == "holding" then return "vessel-busy" end
  stab = v.stab                   -- the docking core lines the ship up

  local origin = stab.surface
  local origin_pos = { x = stab.position.x, y = stab.position.y }
  local under = v.under or {}
  local origin_world = realms.is_astral(origin) and realms.world_of(origin)
  local function ground_back(x, y)
    -- the astral realm: whatever is there now (the cell may have opened since the ship landed)
    if origin_world and realms.astral_tile_at then return realms.astral_tile_at(origin_world, x, y) end
    local k = key(x, y)
    if under[k] then return under[k] end
    local hidden = origin.get_hidden_tile({ x, y })
    if hidden then return hidden end
    return realms.is_shadow(origin) and realms.DIRT or "landfill"
  end

  -- a blind landing comes down somewhere in the same cell, in the other realm
  if course.blind then
    local spot = blind_spot(origin, stab.position)
    course.x, course.y = spot.x, spot.y
    course.cell_from = { x = stab.position.x, y = stab.position.y }
  end

  local inter = interstice()
  local slot = { x = v.id * SLOT_SPACING, y = SLOT_Y }
  local world = realms.world_of(origin)
  local new = move_ship(stab, scan, inter, slot, ground_back, nil)
  if not new then return "vessel-lost" end
  v.under = nil
  v.state = "transit"
  v.stab = new
  v.course = course
  v.dest = course.anchor          -- (the realm map reads this)
  v.world = world and world.index
  v.force_landing = nil
  v.start_tick = game.tick
  v.arrive_tick = game.tick + TRAVEL_SECONDS * 60
  v.from_surface = origin.index
  v.launch_pos = { x = origin_pos.x, y = origin_pos.y }
  local aboard = vessels.scan(new)
  v.aboard = aboard and aboard.entities
  -- how many come at it follows the ship's size as it set out (losing a
  -- stabilizer on the way doesn't make the crossing quieter)
  v.stab_count = (aboard and aboard.stabs and #aboard.stabs) or 1
  v.threats = threats.new(threats.evolution(), game.tick, v.stab_count)
  open_tunnel(v, aboard)
  for _, player in pairs(v.viewers) do hud(player, v) end
  return nil
end

-- A new course from the interstice (while holding).
function vessels.set_course(v, course)
  if course.blind then
    -- a fresh spot in the same cell the ship set out from
    local from = v.from_surface and game.get_surface(v.from_surface)
    local base = v.course and (v.course.cell_from or (v.course.x and { x = v.course.x, y = v.course.y })) or { x = 0, y = 0 }
    local spot = blind_spot(from or v.stab.surface, base)
    course.x, course.y = spot.x, spot.y
    course.cell_from = base
  end
  v.course = course
  v.dest = course.anchor
  v.force_landing = nil
  v.blocked_told = nil
  v.state = "transit"
  v.arrive_tick = game.tick
end

-- Is the landing area at the anchor free of anything in the way?
local function blocked(dest, scan, dx, dy)
  for _, t in pairs(scan.tiles) do
    local area = { { t.x + dx + 0.05, t.y + dy + 0.05 }, { t.x + dx + 0.95, t.y + dy + 0.95 } }
    for _, e in pairs(dest.find_entities_filtered({ area = area })) do
      if e.valid and e.name ~= ANCHOR and not LEAVE[e.type] and e.type ~= "item-entity" and not realms.HIDDEN[e.name] then
        return e.position
      end
    end
  end
  return nil
end

-- Things a blind landing flattens without asking (not anyone's buildings).
local FLATTEN = {
  ["tree"] = true, ["simple-entity"] = true, ["cliff"] = true, ["fish"] = true, ["corpse"] = true,
  ["item-entity"] = true, ["unit"] = true, ["unit-spawner"] = true, ["turret"] = true,
  ["spider-unit"] = true, ["segmented-unit"] = true, ["segment"] = true,
}

local function crush(e)
  if not e.valid then return end
  if e.type == "cliff" then e.destroy({ do_cliff_correction = true }); return end
  if e.type == "character" then return end
  if e.health and e.destructible then
    pcall(function() e.die(nil) end)
  end
  if e.valid then e.destroy() end
end

local function holding(v, aboard, msg, arg)
  if v.state ~= "holding" or v.hold_msg ~= msg then
    v.state = "holding"
    v.hold_msg = msg
    for _, p in pairs(aboard) do p.print({ "wpr-message." .. msg, v.name, arg }) end
  end
end

-- The shock of a blind or uncontrolled landing: the ship's walls take a jolt,
-- everything just outside the hull takes a hit, and anyone standing where it
-- came down (who wasn't aboard) is pushed clear.
local function landing_shock(dest, landed, aboard)
  -- the shock of a blind landing: walls take a jolt, the ground around takes a hit
  if landed.set then
    for _, e in pairs(landed.entities or {}) do
      if e.valid and SEALS[e.name] and e.health then
        e.health = math.max(1, e.health * (1 - (JOLT[1] + math.random() * (JOLT[2] - JOLT[1]))))
      end
    end
    local seen = {}
    for _, t in pairs(landed.tiles) do
      for _, e in pairs(dest.find_entities_filtered({ position = { t.x + 0.5, t.y + 0.5 }, radius = EDGE + 0.5 })) do
        local id = e.valid and (e.unit_number or e)
        if e.valid and not seen[id] and e.health and e.destructible and e.type ~= "character"
           and not landed.set[key(math.floor(e.position.x), math.floor(e.position.y))] then
          seen[id] = true
          e.damage(EDGE_DAMAGE, "neutral", "impact")
        end
      end
    end
  end
  -- anyone standing where the ship came down is pushed clear
  for _, p in pairs(game.players) do
    local c = p.character
    if c and c.valid and c.surface == dest and landed.set
       and landed.set[key(math.floor(c.position.x), math.floor(c.position.y))] then
      local aboard_now = false
      for _, a in pairs(aboard) do if a == p then aboard_now = true end end
      if not aboard_now then
        local spot = dest.find_non_colliding_position("character", c.position, 2 * R + 8, 0.5)
        if spot then c.teleport(spot) end
      end
    end
  end
end

local function try_arrive(v)
  if v.crash then return end      -- falling: no docking until the lost part is back
  local stab = v.stab
  if not (stab and stab.valid) then stab = repick(v) end
  if not (stab and stab.valid) then close_tunnel(v); storage.vessels[v.id] = nil; return end
  local scan = vessels.scan(stab)
  stab = vessel_for(stab, scan).stab
  local aboard = passengers(stab.surface, scan.set or {})
  if not scan.ok then return end
  local course = v.course or (v.dest and { anchor = v.dest }) or {}
  local dest, to, label
  if course.anchor then
    local rec = storage.harmonic_anchors[course.anchor]
    local anchor = rec and rec.entity
    if not (anchor and anchor.valid) then holding(v, aboard, "vessel-adrift"); return end
    dest = anchor.surface
    to = { x = math.floor(anchor.position.x), y = math.floor(anchor.position.y) }
    label = rec.name
  else
    dest = course.blind and game.get_surface(course.blind)
    if not dest then holding(v, aboard, "vessel-adrift"); return end
    to = { x = course.x or 0, y = course.y or 0 }
    label = realm_label(dest)
  end
  local sx, sy = math.floor(stab.position.x), math.floor(stab.position.y)
  local dx, dy = to.x - sx, to.y - sy
  realms.ensure_chunks(dest, to, math.ceil((R * 2 + EDGE) / 32))

  -- what's underneath
  local own, crushable = false, {}
  for _, t in pairs(scan.tiles) do
    local area = { { t.x + dx + 0.05, t.y + dy + 0.05 }, { t.x + dx + 0.95, t.y + dy + 0.95 } }
    for _, e in pairs(dest.find_entities_filtered({ area = area })) do
      if e.valid and e.name ~= ANCHOR and e.type ~= "character" and e.type ~= "resource" and not realms.HIDDEN[e.name] then
        if FLATTEN[e.type] or e.force.name == "neutral" or e.force.name == "enemy" then
          crushable[#crushable + 1] = e
        elseif course.anchor then
          -- docking: anything else in the way means wait
          holding(v, aboard, "vessel-blocked", label)
          return
        else
          own = true
          crushable[#crushable + 1] = e
        end
      end
    end
  end
  if own and not v.force_landing then
    holding(v, aboard, "vessel-landing-blocked", label)
    return
  end

  for _, e in pairs(crushable) do crush(e) end
  threats.clear(v.threats)          -- nothing from the void comes along
  v.threats = nil
  local under = {}
  local new = move_ship(stab, scan, dest, to, function() return realms.VOID end, under)
  if not new then return end
  close_tunnel(v)
  v.under = under
  v.stab = new
  for _, e in pairs(vessels.scan(new, { breaches = true }).entities or {}) do   -- (made indestructible before 0.4.14)
    if e.valid and (e.name == STABILIZER or e.name == CONSOLE) then e.destructible = true end
  end
  v.state = "docked"
  v.dest = nil
  v.course = nil
  v.hold_msg = nil
  v.force_landing = nil

  if not course.anchor then landing_shock(dest, vessels.scan(new, { breaches = true }), aboard) end
  for _, p in pairs(aboard) do
    hud(p, nil)
    if course.anchor then p.print({ "wpr-message.vessel-arrived", v.name, label })
    else p.print({ "wpr-message.vessel-landed", v.name, label }) end
  end
end

-- An uncontrolled landing (see "Losing parts mid-crossing" above).
crash_land = function(v)
  local inter = game.get_surface(realms.INTERSTICE)
  local ref = { x = v.crash.x, y = v.crash.y }
  local why = v.crash.why
  v.crash = nil
  if not inter then return end
  local scan = vessels.scan({ surface = inter, position = ref }, { breaches = true })
  if not scan.ok then close_tunnel(v); return end
  local aboard = passengers(inter, scan.set)

  -- where: the realm above or below the one it left, in the cell it left from
  local from = v.from_surface and game.get_surface(v.from_surface)
  local world = (v.world and game.get_surface(v.world)) or (from and realms.world_of(from))
  local dest
  if world then
    local order = realms_of(world)
    local here
    for i, r_ in pairs(order) do if from and r_ == from then here = i end end
    local options = {}
    if here then
      if order[here - 1] then options[#options + 1] = order[here - 1] end
      if order[here + 1] then options[#options + 1] = order[here + 1] end
    end
    if #options == 0 then options = { world } end
    dest = options[math.random(#options)]
  end
  if not dest then close_tunnel(v); return end
  local launch = v.launch_pos or (v.course and v.course.cell_from) or { x = 0, y = 0 }
  local spot = blind_spot(from or dest, launch)

  -- it comes down whatever is there, your own buildings included
  local dx, dy = spot.x - math.floor(ref.x), spot.y - math.floor(ref.y)
  realms.ensure_chunks(dest, spot, math.ceil((R * 2 + EDGE) / 32) + 1)
  for _, t in pairs(scan.tiles) do
    local area = { { t.x + dx + 0.05, t.y + dy + 0.05 }, { t.x + dx + 0.95, t.y + dy + 0.95 } }
    for _, e in pairs(dest.find_entities_filtered({ area = area })) do
      if e.valid and e.type ~= "character" and e.type ~= "resource" and not realms.HIDDEN[e.name] then crush(e) end
    end
  end
  close_tunnel(v)
  local under = {}
  move_ship({ surface = inter, position = ref }, scan, dest, spot, function() return realms.VOID end, under)

  -- carry on with whichever stabilizer survived, if any
  local landed = {}
  for _, t in pairs(scan.tiles) do landed[#landed + 1] = { x = t.x + dx, y = t.y + dy } end
  local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
  for _, t in pairs(landed) do
    x0, y0, x1, y1 = math.min(x0, t.x), math.min(y0, t.y), math.max(x1, t.x), math.max(y1, t.y)
  end
  local stab = dest.find_entities_filtered({ area = { { x0, y0 }, { x1 + 1, y1 + 1 } }, name = STABILIZER })[1]
  if stab then
    storage.vessel_of[stab.unit_number] = v.id
    v.stab, v.core = stab, stab.unit_number
    v.under = under
    v.state = "docked"
    v.dest, v.course, v.hold_msg, v.force_landing, v.launch_pos = nil, nil, nil, nil, nil
    landing_shock(dest, vessels.scan(stab, { breaches = true }), aboard)
  else
    storage.vessels[v.id] = nil        -- a hull without a stabilizer: build one to fly again
  end
  for _, p in pairs(aboard) do
    hud(p, nil)
    p.print({ "wpr-message.vessel-crashed-" .. why, v.name, realm_label(dest) })
  end
end

events.on_nth_tick(30, function(e)
  for _, v in pairs(storage.vessels or {}) do
    if v.state == "transit" or v.state == "adrift" or v.state == "holding" then
      if e.tick >= (v.arrive_tick or 0) then
        try_arrive(v)
      elseif v.stab and v.stab.valid then
        local scan = vessels.scan(v.stab)
        if v.fx then v.viewers = passengers(v.stab.surface, scan.set or {}) end
        for _, p in pairs(passengers(v.stab.surface, scan.set or {})) do
          local f = p.gui.top[HUD]
          if not f then hud(p, v); f = p.gui.top[HUD] end
          local total = v.arrive_tick - v.start_tick
          f.bar.value = math.min(1, (e.tick - v.start_tick) / total)
          f.left.caption = { "wpr-gui.transit-left", math.ceil((v.arrive_tick - e.tick) / 60) }
        end
      end
    end
  end
end)

---------------------------------------------------------------------------
-- Building and removing parts
---------------------------------------------------------------------------

local function on_built(e)
  local ent = e.entity or e.destination
  if not (ent and ent.valid) then return end
  if ent.name == ANCHOR then register_anchor(ent)
  elseif ent.name == STABILIZER then
    local scan = vessels.scan(ent)
    if scan.ok or scan.stabs then vessel_for(ent, scan) else vessel_for(ent) end
  end
end
for _, ev in pairs({ "on_built_entity", "on_robot_built_entity", "script_raised_built", "script_raised_revive" }) do
  events.on(defines.events[ev], on_built)
end

local function on_removed(e)
  local ent = e.entity
  if not (ent and ent.valid) then return end
  if ent.name == ANCHOR then storage.harmonic_anchors[ent.unit_number] = nil
  elseif ent.name == STABILIZER then
    -- the vessel lives on while it has another stabilizer
    local id = storage.vessel_of[ent.unit_number]
    storage.vessel_of[ent.unit_number] = nil
    local still = false
    for _, other in pairs(storage.vessel_of) do if other == id then still = true end end
    if id and not still and not (storage.vessels[id] and storage.vessels[id].crash) then
      if storage.vessels[id] then close_tunnel(storage.vessels[id]) end
      storage.vessels[id] = nil
    end
  end
end
for _, ev in pairs({ "on_player_mined_entity", "on_robot_mined_entity", "on_entity_died", "script_raised_destroy" }) do
  events.on(defines.events[ev], on_removed)
end

---------------------------------------------------------------------------
-- Windows: the console and the anchor
---------------------------------------------------------------------------

local function close_window(player)
  local w = player.gui.screen[WINDOW]
  if w then w.destroy() end
  storage.vessel_windows = storage.vessel_windows or {}
  storage.vessel_windows[player.index] = nil
end

local function window(player, caption)
  close_window(player)
  local w = player.gui.screen.add({ type = "frame", name = WINDOW, direction = "vertical" })
  local bar = w.add({ type = "flow", direction = "horizontal" })
  bar.drag_target = w
  bar.add({ type = "label", caption = caption, style = "frame_title" }).drag_target = w
  local filler = bar.add({ type = "empty-widget", style = "draggable_space_header" })
  filler.style.horizontally_stretchable = true
  filler.style.height = 24
  filler.drag_target = w
  bar.add({ type = "sprite-button", name = "wpr_vessel_close", sprite = "utility/close", style = "close_button" })
  w.auto_center = true
  player.opened = w
  local inner = w.add({ type = "frame", style = "inside_shallow_frame_with_padding", direction = "vertical" })
  return w, inner
end

local function show_problem(player, surface, pos)
  if not pos then return end
  rendering.draw_rectangle({
    color = { 1, 0.2, 0.3, 0.9 }, width = 3, left_top = { pos.x, pos.y }, right_bottom = { pos.x + 1, pos.y + 1 },
    surface = surface, players = { player }, time_to_live = 300,
  })
end

local function open_console(player, console)
  local stab, scan = vessels.stabilizer_for(console)
  local _, inner = window(player, { "wpr-gui.vessel-console" })
  storage.vessel_windows = storage.vessel_windows or {}
  storage.vessel_windows[player.index] = { console = console }
  if not stab then
    inner.add({ type = "label", caption = { "wpr-message.vessel-no-stabilizer" } })
    return
  end
  local v = vessel_for(stab, scan)
  stab = v.stab
  storage.vessel_windows[player.index].stab = stab
  inner.add({ type = "label", caption = { "", "[font=default-bold]", v.name, "[/font]  ", realm_label(stab.surface) } })
  if v.state == "transit" then
    inner.add({ type = "label", caption = { "wpr-gui.vessel-crossing", math.ceil(((v.arrive_tick or 0) - game.tick) / 60) } })
    return
  end
  if v.state == "holding" then
    -- waiting in the interstice: pick another course, or force a blind landing
    storage.vessel_windows[player.index].vessel = v.id
    local l = inner.add({ type = "label", caption = { "wpr-gui.vessel-holding-" .. (v.hold_msg or "vessel-adrift") } })
    l.style.font_color = { 1, 0.75, 0.45 }
    l.style.single_line = false
    l.style.maximal_width = 360
    local world = v.world and game.get_surface(v.world)
    local list = destinations(stab.surface, world)
    local items, courses = {}, {}
    for _, d in pairs(list) do items[#items + 1] = d.caption; courses[#courses + 1] = d.course end
    storage.vessel_windows[player.index].courses = courses
    if #items > 0 then
      inner.add({ type = "drop-down", name = "wpr_vessel_dest", items = items, selected_index = 1 })
      inner.add({ type = "button", name = "wpr_vessel_course", caption = { "wpr-gui.vessel-set-course" } })
    end
    if v.hold_msg == "vessel-landing-blocked" then
      local force = inner.add({ type = "button", name = "wpr_vessel_force", caption = { "wpr-gui.vessel-force" },
                                style = "red_button", tooltip = { "wpr-gui.vessel-force-tooltip" } })
      force.style.top_margin = 8
    end
    return
  end
  scan = vessels.scan(stab, { breaches = true })
  local open = scan.ok and scan.breaches and #scan.breaches > 0
  if scan.ok then
    inner.add({ type = "label", caption = { "wpr-gui.vessel-ready", #scan.tiles, #scan.entities } })
    if open then
      for i, t in pairs(scan.breaches) do
        if i > 40 then break end
        show_problem(player, stab.surface, t)
      end
    end
  else
    local l = inner.add({ type = "label", caption = { "wpr-message." .. scan.error } })
    l.style.font_color = { 1, 0.45, 0.5 }
    show_problem(player, stab.surface, scan.error_pos)
  end
  local docked = anchor_under(stab)
  if docked then
    local rec = storage.harmonic_anchors[docked.unit_number]
    inner.add({ type = "label", caption = { "wpr-gui.vessel-docked", rec and rec.name or "?" } })
  end

  -- docking core: which stabilizer sets down on the anchor (numbered on the ship)
  local stabs = scan.stabs or { stab }
  if #stabs > 1 then
    inner.add({ type = "line" })
    inner.add({ type = "label", caption = { "wpr-gui.vessel-core" }, style = "bold_label" })
    local items, units, selected = {}, {}, 1
    for i, s in pairs(stabs) do
      items[#items + 1] = { "wpr-gui.vessel-core-item", i }
      units[#units + 1] = s.unit_number
      if s.unit_number == v.core then selected = i end
      rendering.draw_text({
        text = tostring(i), surface = s.surface, target = { entity = s, offset = { 0, -2.2 } },
        color = s.unit_number == v.core and { 1, 0.85, 1 } or { 0.75, 0.6, 1 }, scale = 2.5,
        alignment = "center", vertical_alignment = "middle", players = { player }, time_to_live = 600,
      })
    end
    storage.vessel_windows[player.index].cores = units
    storage.vessel_windows[player.index].vessel = v.id
    inner.add({ type = "drop-down", name = "wpr_vessel_core", items = items, selected_index = selected })
  end
  inner.add({ type = "line" })
  inner.add({ type = "label", caption = { "wpr-gui.vessel-destination" }, style = "bold_label" })
  local list = destinations(stab.surface, nil, docked and docked.unit_number)
  local items, courses = {}, {}
  for _, d in pairs(list) do items[#items + 1] = d.caption; courses[#courses + 1] = d.course end
  storage.vessel_windows[player.index].courses = courses
  if #items == 0 then
    inner.add({ type = "label", caption = { "wpr-gui.vessel-no-destinations" } })
    return
  end
  inner.add({ type = "drop-down", name = "wpr_vessel_dest", items = items, selected_index = 1 })
  if open then
    -- allowed, but it'll hurt: say so right above the button
    local w = inner.add({ type = "label", caption = { "wpr-gui.vessel-unsealed", #scan.breaches } })
    w.style.font_color = { 1, 0.7, 0.3 }
    w.style.single_line = false
    w.style.maximal_width = 360
    w.style.top_margin = 6
  end
  local b = inner.add({ type = "button", name = "wpr_vessel_launch", caption = { "wpr-gui.vessel-launch" },
                        style = open and "red_button" or nil })
  b.enabled = scan.ok
end

local function open_anchor(player, anchor)
  register_anchor(anchor)
  local rec = storage.harmonic_anchors[anchor.unit_number]
  local _, inner = window(player, { "wpr-gui.anchor-title" })
  storage.vessel_windows = storage.vessel_windows or {}
  storage.vessel_windows[player.index] = { anchor = anchor }
  inner.add({ type = "label", caption = realm_label(anchor.surface) })
  local row = inner.add({ type = "flow", direction = "horizontal" })
  row.add({ type = "textfield", name = "wpr_anchor_name", text = rec.name })
  row.add({ type = "button", name = "wpr_anchor_rename", caption = { "wpr-gui.anchor-rename" } })
end

events.on("wpr-open-entity", function(e)
  local player = game.get_player(e.player_index)
  local ent = player and player.selected
  if not (ent and ent.valid) then return end
  if ent.name == CONSOLE then open_console(player, ent)
  elseif ent.name == ANCHOR then open_anchor(player, ent) end
end)

events.on(defines.events.on_gui_click, function(e)
  local el = e.element
  if not (el and el.valid) then return end
  local player = game.get_player(e.player_index)
  local ctx = storage.vessel_windows and storage.vessel_windows[e.player_index]
  if el.name == "wpr_vessel_close" then
    close_window(player)
  elseif el.name == "wpr_anchor_rename" and ctx and ctx.anchor and ctx.anchor.valid then
    local rec = storage.harmonic_anchors[ctx.anchor.unit_number]
    local field = el.parent.wpr_anchor_name
    if rec and field and field.text ~= "" then rec.name = field.text end
    close_window(player)
  elseif el.name == "wpr_vessel_launch" and ctx and ctx.stab and ctx.stab.valid then
    local dd = el.parent.wpr_vessel_dest
    local course = dd and ctx.courses and ctx.courses[dd.selected_index]
    local err = vessels.launch(ctx.stab, course and copy_course(course))
    close_window(player)
    if err then player.print({ "wpr-message." .. err }) end
  elseif el.name == "wpr_vessel_course" and ctx and ctx.vessel then
    local v = storage.vessels[ctx.vessel]
    local dd = el.parent.wpr_vessel_dest
    local course = dd and ctx.courses and ctx.courses[dd.selected_index]
    if v and course then vessels.set_course(v, copy_course(course)) end
    close_window(player)
  elseif el.name == "wpr_vessel_force" and ctx and ctx.vessel then
    local v = storage.vessels[ctx.vessel]
    if v then
      v.force_landing = true
      v.arrive_tick = game.tick
    end
    close_window(player)
  end
end)

events.on(defines.events.on_gui_selection_state_changed, function(e)
  local el = e.element
  if not (el and el.valid and el.name == "wpr_vessel_core") then return end
  local ctx = storage.vessel_windows and storage.vessel_windows[e.player_index]
  local v = ctx and ctx.vessel and storage.vessels[ctx.vessel]
  local unit = ctx and ctx.cores and ctx.cores[el.selected_index]
  if not (v and unit) then return end
  v.core = unit
  local player = game.get_player(e.player_index)
  if player and ctx.console and ctx.console.valid then open_console(player, ctx.console) end
end)

events.on(defines.events.on_gui_closed, function(e)
  if e.element and e.element.valid and e.element.name == WINDOW then
    close_window(game.get_player(e.player_index))
  end
end)

-- Anyone stranded in the interstice (no crossing under way, not aboard a ship)
-- goes home: to their force's spawn on the first world.
local function strand_check(player)
  local c = player.character
  if not (c and c.valid and realms.is_interstice(c.surface)) then return false end
  if storage.trips and storage.trips[player.index] then return false end
  for _, v in pairs(storage.vessels or {}) do
    if v.stab and v.stab.valid and v.stab.surface == c.surface then
      local scan = vessels.scan(v.stab)
      if scan.set and scan.set[key(math.floor(c.position.x), math.floor(c.position.y))] then return false end
    end
  end
  local home = game.surfaces[1]
  local spot = player.force.get_spawn_position(home)
  realms.ensure_chunks(home, spot, 1)
  spot = home.find_non_colliding_position("character", spot, 16, 0.5) or spot
  realms.move_player(player, spot, home)
  player.print({ "wpr-message.rescued" })
  return true
end
events.on_configuration_changed(function()
  for _, p in pairs(game.players) do strand_check(p) end
  -- drop vessels whose stabilizers are all gone
  for id, v in pairs(storage.vessels or {}) do
    if not (v.stab and v.stab.valid) then storage.vessels[id] = nil end
  end
end)
commands.add_command("realms-unstuck", "Brings you home if you're stranded in the interstice.", function(cmd)
  local p = game.get_player(cmd.player_index)
  if p and not strand_check(p) then p.print({ "wpr-message.not-stranded" }) end
end)

return vessels
