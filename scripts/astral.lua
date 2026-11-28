-- The astral realm: floating islands over a starry void, above each world.
--
-- It uses the same Voronoi cells as the shadow realm (they're the same for every
-- realm of a world). Each cell holds one island, centred on the cell's seed and
-- kept MARGIN tiles clear of the cell's border, so an island never crosses a
-- cell, plus a few tiny islets out in the void. Everything else is void.
-- Like the cells, the islands are a pure function of the map seed.
--
-- Island kinds: blob (most common), atoll (a ring around a void lagoon),
-- crescent, twin (two lobes joined by a neck), archipelago (a scatter of
-- islets) and empty (void only, apart from islets).
--
-- Like the shadow realm, a cell only shows its islands once it's revealed or
-- opened by a Realm Anchor (cell states are shared by both realms; rifts don't
-- open astral cells). Closed cells are all void, and nothing can be built in
-- them except on a phase vessel's hull. No technology gate yet (testing).
-- Reach it by phase vessel (a blind crossing).

local events = require("scripts.events")
local realms = require("scripts.realms")
local cells = require("scripts.cells")

local astral = {}

local GROUND, VOID, CLOSED = realms.ASTRAL_GROUND, realms.ASTRAL_VOID, realms.ASTRAL_CLOSED
local MARGIN = 10                 -- void kept between an island and its cell's border
local FILL = { 0.65, 0.95 }       -- island size, as a share of the room in its cell
local WARP = 0.35                 -- how ragged coasts are
local ISLETS = { 1, 5 }           -- tiny islands per cell
local ISLET_SIZE = { 5, 10 }      -- tiles across
local ISLET_GAP = 6               -- tiles of void around each islet
local ANCHOR_ISLET = 6            -- radius of the one sure islet every cell gets: its solid core
                                  -- (60% of this) always fits a Realm Anchor, so triple alignment
                                  -- is possible in every cell, archipelagos and empty ones included
local KINDS = {                   -- name, weight
  { "blob", 4 }, { "atoll", 1.2 }, { "crescent", 1.2 }, { "archipelago", 1.5 }, { "twin", 1.2 }, { "empty", 0.6 },
}
local TAU = math.pi * 2
local rnd = cells.rnd

---------------------------------------------------------------------------
-- Surfaces
---------------------------------------------------------------------------

function astral.surface_of(world)
  return game.get_surface(realms.ASTRAL_PREFIX .. world.name)
end

-- The astral realm above a world, made on first use.
function astral.get_or_create(world)
  local s = astral.surface_of(world)
  if s then return s end
  local mgs = world.map_gen_settings
  mgs.no_enemies_mode = true
  mgs.autoplace_controls = {}
  mgs.autoplace_settings = {
    entity = { treat_missing_as_default = false, settings = {} },
    decorative = { treat_missing_as_default = false, settings = {} },
  }
  mgs.cliff_settings = { cliff_elevation_0 = 1024, cliff_elevation_interval = 10, richness = 0 }
  s = game.create_surface(realms.ASTRAL_PREFIX .. world.name, mgs)
  s.freeze_daytime = true
  s.daytime = 0                   -- always bright
  pcall(function() s.show_clouds = false end)
  return s
end
realms.get_astral = astral.get_or_create

---------------------------------------------------------------------------
-- Noise (deterministic value noise from the cell hash)
---------------------------------------------------------------------------

local function smooth(t) return t * t * (3 - 2 * t) end

local function vnoise(x, y, scale, salt)
  local fx, fy = x / scale, y / scale
  local ix, iy = math.floor(fx), math.floor(fy)
  local tx, ty = smooth(fx - ix), smooth(fy - iy)
  local a, b = rnd(ix, iy, salt), rnd(ix + 1, iy, salt)
  local c, d = rnd(ix, iy + 1, salt), rnd(ix + 1, iy + 1, salt)
  return (a + (b - a) * tx) * (1 - ty) + (c + (d - c) * tx) * ty
end

-- two octaves, -1..1
local function fbm(x, y, scale, salt)
  return (vnoise(x, y, scale, salt) + 0.5 * vnoise(x, y, scale / 2, salt + 7)) / 1.5 * 2 - 1
end

---------------------------------------------------------------------------
-- Islands
---------------------------------------------------------------------------

local function id_salt(id)
  if id == "start" then return 9001 end
  local gx, gy = tostring(id):match("^(-?%d+),(-?%d+)$")
  return ((tonumber(gx) or 0) * 7919 + (tonumber(gy) or 0) * 104729) % 4294967296
end

local cache = {}                  -- world index -> cell id -> island (rebuilt after load)

-- The island of a cell: a table describing its shape, or false for none.
local function island_of(world, seed)
  local wc = cache[world.index]
  if not wc then wc = {}; cache[world.index] = wc end
  local hit = wc[seed.id]
  if hit ~= nil then return hit end
  local salt = id_salt(seed.id) + 31
  local function roll(k) return rnd(k, 17, salt) end
  local poly = cells.outline(world, seed)
  local room = (#poly >= 3 and cells.inside_distance(poly, seed.x, seed.y) or 0) - MARGIN

  -- kind
  local total = 0
  for _, k in pairs(KINDS) do total = total + k[2] end
  local pick, kind = roll(1) * total, "blob"
  for _, k in ipairs(KINDS) do
    if pick < k[2] then kind = k[1]; break end
    pick = pick - k[2]
  end
  if room < 8 then kind = "empty" end

  local R = math.max(4, room) * (FILL[1] + roll(2) * (FILL[2] - FILL[1]))
  local isle = {
    kind = kind, x = seed.x, y = seed.y, R = R, salt = salt, id = seed.id, poly = poly,
    lobes = {
      { k = 2, a = 0.05 + roll(3) * 0.11, p = roll(4) * TAU },
      { k = 3, a = 0.05 + roll(5) * 0.11, p = roll(6) * TAU },
      { k = 5, a = 0.05 + roll(7) * 0.11, p = roll(8) * TAU },
    },
    inner = 0.45 + roll(9) * 0.15,                                   -- atoll lagoon
    angle = roll(10) * TAU,                                          -- crescent bite / twin axis
    blobs = {},
    islets = {},
  }
  if kind == "archipelago" then
    for b = 1, 4 + math.floor(roll(11) * 5) do
      local a, d = roll(20 + b) * TAU, R * roll(40 + b) * 0.9
      isle.blobs[b] = { x = seed.x + math.cos(a) * d, y = seed.y + math.sin(a) * d, r = R * (0.2 + roll(60 + b) * 0.22) }
    end
  end

  -- islets: out in the void, clear of the island and of each other
  local want = ISLETS[1] + math.floor(roll(12) * (ISLETS[2] - ISLETS[1] + 1))
  local tries = 0
  while #isle.islets < want and tries < 40 and room > 0 do
    tries = tries + 1
    local a = roll(100 + tries) * TAU
    local d = (0.3 + roll(200 + tries) * 0.7) * (room + MARGIN * 0.5)
    local r = (ISLET_SIZE[1] + roll(300 + tries) * (ISLET_SIZE[2] - ISLET_SIZE[1])) / 2
    local x, y = seed.x + math.cos(a) * d, seed.y + math.sin(a) * d
    local ok = #poly >= 3 and cells.inside_distance(poly, x, y) >= r + 6
    if ok and kind ~= "empty" and math.sqrt((x - seed.x) ^ 2 + (y - seed.y) ^ 2) < R * 1.45 + r + ISLET_GAP then ok = false end
    if ok then
      for _, o in pairs(isle.islets) do
        if math.sqrt((x - o.x) ^ 2 + (y - o.y) ^ 2) < r + o.r + ISLET_GAP then ok = false end
      end
      for _, o in pairs(isle.blobs) do
        if math.sqrt((x - o.x) ^ 2 + (y - o.y) ^ 2) < r + o.r * 1.3 + ISLET_GAP then ok = false end
      end
    end
    if ok then isle.islets[#isle.islets + 1] = { x = x, y = y, r = r } end
  end

  -- one islet every cell is sure to have, big enough for a Realm Anchor (placed
  -- after the others with its own rolls, so existing islands don't move)
  local placed = false
  for t = 1, 40 do
    local a = rnd(t, 23, salt) * TAU
    local d = (0.3 + rnd(t, 29, salt) * 0.7) * math.max(room + MARGIN * 0.5, 1)
    local x, y = seed.x + math.cos(a) * d, seed.y + math.sin(a) * d
    local r = ANCHOR_ISLET
    local ok = #poly >= 3 and cells.inside_distance(poly, x, y) >= r + 6
    if ok and kind ~= "empty" and math.sqrt((x - seed.x) ^ 2 + (y - seed.y) ^ 2) < R * 1.45 + r + ISLET_GAP then ok = false end
    if ok then
      for _, o in pairs(isle.islets) do
        if math.sqrt((x - o.x) ^ 2 + (y - o.y) ^ 2) < r + o.r + ISLET_GAP then ok = false end
      end
      for _, o in pairs(isle.blobs) do
        if math.sqrt((x - o.x) ^ 2 + (y - o.y) ^ 2) < r + o.r * 1.3 + ISLET_GAP then ok = false end
      end
    end
    if ok then
      isle.islets[#isle.islets + 1] = { x = x, y = y, r = r, sure = true }
      placed = true
      break
    end
  end
  if not placed then
    -- no room out in the void: put it at the cell's middle (on or beside the main island)
    isle.islets[#isle.islets + 1] = { x = seed.x, y = seed.y, r = ANCHOR_ISLET, sure = true }
  end
  wc[seed.id] = isle
  return isle
end

-- Is the tile centre (x, y) land, for the island of the cell it's in?
local function is_land(isle, x, y)
  -- islets first: cheap and outside the main island
  for _, o in pairs(isle.islets) do
    local d = math.sqrt((x - o.x) ^ 2 + (y - o.y) ^ 2)
    if o.sure and d < o.r * 0.6 then return true end                  -- the sure islet's solid core
    if d < o.r * 1.4 and d < o.r + fbm(x, y, 6, isle.salt + 5) * o.r * 0.35 then return true end
  end
  if isle.kind == "empty" then return false end
  local R = isle.R
  local dx0, dy0 = x - isle.x, y - isle.y
  if dx0 * dx0 + dy0 * dy0 > (R * 1.8) ^ 2 then return false end      -- far out: void

  local wx = x + fbm(x, y, 48, 101) * R * WARP
  local wy = y + fbm(x, y, 48, 202) * R * WARP
  local coast = fbm(x, y, 16, 303)
  local dx, dy = wx - isle.x, wy - isle.y
  local r = math.sqrt(dx * dx + dy * dy)
  local th = math.atan2(dy, dx)
  local lobes = 0
  for _, l in pairs(isle.lobes) do lobes = lobes + l.a * math.cos(l.k * th + l.p) end
  local edge = R * (1 + lobes) + coast * R * 0.12
  local k = isle.kind
  if k == "blob" then
    return r < edge
  elseif k == "atoll" then
    return r < edge and r > edge * isle.inner
  elseif k == "crescent" then
    local ox, oy = math.cos(isle.angle) * R * 0.55, math.sin(isle.angle) * R * 0.55
    local r2 = math.sqrt((dx - ox) ^ 2 + (dy - oy) ^ 2)
    return r < edge and r2 > edge * 0.8
  elseif k == "twin" then
    local ca, sa = math.cos(isle.angle), math.sin(isle.angle)
    local off = R * 0.55
    local ra = math.sqrt((dx - ca * off) ^ 2 + (dy - sa * off) ^ 2)
    local rb = math.sqrt((dx + ca * off) ^ 2 + (dy + sa * off) ^ 2)
    if ra < edge * 0.55 or rb < edge * 0.55 then return true end
    local along, across = dx * ca + dy * sa, -dx * sa + dy * ca
    return math.abs(along) < off and math.abs(across) < R * 0.14 * (1 + coast * 0.5)
  elseif k == "archipelago" then
    for _, b in pairs(isle.blobs) do
      if math.sqrt((wx - b.x) ^ 2 + (wy - b.y) ^ 2) < b.r * (1 + coast * 0.25) then return true end
    end
  end
  return false
end

-- Land or void for one tile of an astral surface.
function astral.tile_at(world, x, y)
  local cx, cy = x + 0.5, y + 0.5
  local seed = cells.at(world, { x = cx, y = cy })
  if not seed then return CLOSED end
  if not cells.GROUND[cells.state(world, seed.id, "astral")] then return CLOSED end   -- not revealed yet: black
  local isle = island_of(world, seed)
  if not isle or not is_land(isle, cx, cy) then return VOID end
  -- keep clear of the cell's border (islets have their own clearance)
  if #isle.poly >= 3 and cells.inside_distance(isle.poly, cx, cy) < MARGIN * 0.5 then return VOID end
  return GROUND
end

realms.astral_tile_at = astral.tile_at   -- what the ground is when a ship lifts off

---------------------------------------------------------------------------
-- Generation
---------------------------------------------------------------------------

-- Raise a newly revealed or opened cell's islands in one chunk (cells.lua's
-- ground-laying job calls this). Only void tiles change: hull plating and
-- anything else stays.
realms.astral_lay = function(world, astral_surface, id, chunk)
  local lt = { x = chunk.x * 32, y = chunk.y * 32 }
  local tiles = {}
  for _, t in pairs(astral_surface.find_tiles_filtered({
    area = { lt, { lt.x + 32, lt.y + 32 } }, name = { VOID, CLOSED },
  })) do
    local p = t.position
    local s = cells.at(world, { x = p.x + 0.5, y = p.y + 0.5 })
    if s and s.id == id then
      local name = astral.tile_at(world, p.x, p.y)
      if name ~= t.name then tiles[#tiles + 1] = { name = name, position = p } end
    end
  end
  if #tiles > 0 then astral_surface.set_tiles(tiles, true, false, true, false) end
end

events.on(defines.events.on_chunk_generated, function(e)
  local surface = e.surface
  if not realms.is_astral(surface) then return end
  local world = realms.world_of(surface)
  if not world then return end
  local lt = e.area.left_top
  local tiles = {}
  for x = lt.x, lt.x + 31 do
    for y = lt.y, lt.y + 31 do
      tiles[#tiles + 1] = { name = astral.tile_at(world, x, y), position = { x, y } }
    end
  end
  surface.set_tiles(tiles, true, false, true, false)
  for _, ent in pairs(surface.find_entities_filtered({ area = e.area })) do
    if ent.valid and ent.type ~= "character" and (ent.force.name == "neutral" or ent.force.name == "enemy") then
      ent.destroy()
    end
  end
  surface.destroy_decoratives({ area = e.area })
end)

-- Astral realms made by 0.4.0/0.4.1 showed every island: sink the islands of
-- cells that aren't revealed or open (only bare astral ground changes; hull
-- plating, and anything built, stays), a few chunks per tick.
events.on_configuration_changed(function()
  if (storage.astral_gate_version or 0) >= 2 then return end
  storage.astral_gate_version = 2
  storage.astral_regate = {}
  for _, s in pairs(game.surfaces) do
    if realms.is_astral(s) then
      for chunk in s.get_chunks() do
        if s.is_chunk_generated(chunk) then
          table.insert(storage.astral_regate, { s = s.index, x = chunk.x, y = chunk.y })
        end
      end
    end
  end
end)
-- 0.4.41: every cell gained a sure islet for a Realm Anchor. Raise the new land
-- in astral realms made before (void only becomes ground; nothing is sunk).
events.on_configuration_changed(function()
  if (storage.astral_gate_version or 0) >= 3 then return end
  storage.astral_gate_version = 3
  storage.astral_raise = {}
  for _, s in pairs(game.surfaces) do
    if realms.is_astral(s) then
      for chunk in s.get_chunks() do
        if s.is_chunk_generated(chunk) then
          table.insert(storage.astral_raise, { s = s.index, x = chunk.x, y = chunk.y })
        end
      end
    end
  end
end)
events.on(defines.events.on_tick, function()
  local q = storage.astral_raise
  if not q or #q == 0 then return end
  for _ = 1, 4 do
    local job = table.remove(q)
    if not job then break end
    local s = game.get_surface(job.s)
    local world = s and realms.world_of(s)
    if world then
      local tiles = {}
      for _, t in pairs(s.find_tiles_filtered({
        area = { { job.x * 32, job.y * 32 }, { job.x * 32 + 32, job.y * 32 + 32 } }, name = VOID,
      })) do
        if astral.tile_at(world, t.position.x, t.position.y) == GROUND then
          tiles[#tiles + 1] = { name = GROUND, position = t.position }
        end
      end
      if #tiles > 0 then s.set_tiles(tiles, true, false, true, false) end
    end
  end
end)

events.on(defines.events.on_tick, function()
  local q = storage.astral_regate
  if not q or #q == 0 then return end
  for _ = 1, 4 do
    local job = table.remove(q)
    if not job then break end
    local s = game.get_surface(job.s)
    local world = s and realms.world_of(s)
    if world then
      local tiles = {}
      for _, t in pairs(s.find_tiles_filtered({
        area = { { job.x * 32, job.y * 32 }, { job.x * 32 + 32, job.y * 32 + 32 } }, name = { GROUND, VOID },
      })) do
        local want = astral.tile_at(world, t.position.x, t.position.y)
        if want ~= t.name then
          tiles[#tiles + 1] = { name = want, position = t.position }
        end
      end
      if #tiles > 0 then s.set_tiles(tiles, true, false, true, false) end
    end
  end
end)

return astral
