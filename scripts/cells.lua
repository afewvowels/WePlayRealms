-- Cells: the shadow realm is divided into Voronoi cells. A cell is closed to
-- construction until it's opened (by a rift in it, or later a Realm Anchor).
--
-- Cells are a pure function of the world's map seed, so the same seed gives the
-- same cells in every save and for every player, with no stored geometry:
--   * the map is cut into GRID-tile squares; each square may hold one seed point,
--     placed anywhere in roughly its square;
--   * a smooth, low-frequency noise sets how likely each square keeps its seed:
--     where seeds are dropped, neighbouring cells grow, giving regions of bigger
--     and smaller cells;
--   * two seeds closer than MIN_SPACING can't both exist: the one with the lower
--     priority roll is dropped, so there are no sliver cells;
--   * the starting rift gets its own seed with extra weight (its border sits
--     further out than halfway), and no other seed within START_RADIUS, so the
--     first foothold is a large, round cell.
-- A tile belongs to the cell whose seed is nearest (minus the seed's weight).

local events = require("scripts.events")
local realms = require("scripts.realms")

local cells = {}

local GRID = 96                -- tiles per grid square
local JITTER = 0.45            -- seed offset from its square's centre, as a share of GRID
local KEEP_MIN, KEEP_MAX = 0.2, 1.0    -- chance a square keeps its seed (sparse .. dense regions)
local DENSITY_SCALE = 6        -- grid squares per step of the density noise (bigger = broader regions)
local MIN_SPACING = 70         -- no two seeds closer than this
local START_RADIUS = 220       -- no other seeds this close to the starting rift
local START_WEIGHT = 17600     -- tiles^2: pushes the starting cell's border out to ~150 tiles
local SEARCH = 3               -- grid squares searched around a point for the nearest seed (seeds are cached)
local POLY_SEARCH = 5          -- grid squares of neighbours used to build a cell's outline

---------------------------------------------------------------------------
-- Deterministic hashing (exact in doubles; no math.random)
---------------------------------------------------------------------------

-- 32-bit integer mixing. Multiplication is split into 16-bit halves so every
-- step stays exact in doubles (and identical on every machine).
local M32 = 4294967296
local bxor, rshift = bit32.bxor, bit32.rshift
local function mul32(a, m)
  local lo = a % 65536
  local hi = (a - lo) / 65536
  return ((hi * m % 65536) * 65536 + lo * m) % M32
end
local function rnd(x, y, salt)
  local h = (mul32(x % M32, 374761393) + mul32(y % M32, 668265263) + mul32(salt % M32, 982451653)) % M32
  h = mul32(bxor(h, rshift(h, 13)), 1274126177)
  h = bxor(h, rshift(h, 16))
  h = mul32(h, 2246822519)
  h = bxor(h, rshift(h, 13))
  return h / M32
end

local function smooth(t) return t * t * (3 - 2 * t) end
cells.rnd = rnd          -- shared with the astral realm's island generator

-- value noise over grid squares, 0..1
local function density(ctx, gx, gy)
  local fx, fy = gx / DENSITY_SCALE, gy / DENSITY_SCALE
  local ix, iy = math.floor(fx), math.floor(fy)
  local tx, ty = smooth(fx - ix), smooth(fy - iy)
  local s = ctx.salt + 7
  local a, b = rnd(ix, iy, s), rnd(ix + 1, iy, s)
  local c, d = rnd(ix, iy + 1, s), rnd(ix + 1, iy + 1, s)
  return (a + (b - a) * tx) * (1 - ty) + (c + (d - c) * tx) * ty
end

---------------------------------------------------------------------------
-- Per-world context: map seed and the starting rift
---------------------------------------------------------------------------

local function start_rift_of(world)
  local list = storage.rifts and storage.rifts[world.index]
  if not list then return nil end
  local best, best_d
  for _, rift in pairs(list) do
    if rift.start then return rift end
    local d = rift.position.x ^ 2 + rift.position.y ^ 2
    if world.name == "nauvis" and d < 50 * 50 and (not best_d or d < best_d) then best, best_d = rift, d end
  end
  if best then best.start = true end               -- older saves: mark the one near spawn
  return best
end

-- Lookups are hot (every tile of a generating shadow chunk), so everything
-- below is cached outside storage: it's all deterministic, so the caches are
-- simply rebuilt after loading. No string building on the hot path.
local ctx_cache = {}      -- world index -> ctx (salt, start, caches)

local function context(world)
  local ctx = ctx_cache[world.index]
  local n = storage.rifts and storage.rifts[world.index] and table_size(storage.rifts[world.index]) or 0
  if ctx and (ctx.start or ctx.rift_n == n) then return ctx end
  storage.cell_ctx = storage.cell_ctx or {}
  local saved = storage.cell_ctx[world.index]
  if not saved then
    saved = { salt = (world.map_gen_settings.seed % 1000003) + 11 }
    storage.cell_ctx[world.index] = saved
  end
  if not saved.start then
    local rift = start_rift_of(world)            -- only re-checked when the rift count changes
    if rift then saved.start = { x = rift.position.x, y = rift.position.y } end
  end
  ctx = { salt = saved.salt, start = saved.start, rift_n = n, seeds = {}, around = {} }
  ctx_cache[world.index] = ctx
  return ctx
end

-- A square's candidate seed (before spacing), or nil: { x, y, priority }.
local function candidate(ctx, gx, gy)
  local keep = KEEP_MIN + (KEEP_MAX - KEEP_MIN) * density(ctx, gx, gy)
  if rnd(gx, gy, ctx.salt) > keep then return nil end
  return {
    x = (gx + 0.5 + (rnd(gx, gy, ctx.salt + 1) - 0.5) * 2 * JITTER) * GRID,
    y = (gy + 0.5 + (rnd(gx, gy, ctx.salt + 2) - 0.5) * 2 * JITTER) * GRID,
    pri = rnd(gx, gy, ctx.salt + 3),
  }
end

local NONE = {}
local function gkey(gx, gy) return gx * 1048576 + gy end   -- numeric key, unique for |gy| < 2^19

-- The seed in grid square (gx, gy), or nil.
local function seed_at(ctx, gx, gy)
  local key = gkey(gx, gy)
  local hit = ctx.seeds[key]
  if hit then return hit ~= NONE and hit or nil end

  local result = nil
  local c = candidate(ctx, gx, gy)
  local s = ctx.start
  if c and not (s and (c.x - s.x) ^ 2 + (c.y - s.y) ^ 2 < START_RADIUS * START_RADIUS) then
    result = { x = c.x, y = c.y, w = 0, id = gx .. "," .. gy }
    for dx = -1, 1 do
      for dy = -1, 1 do
        if dx ~= 0 or dy ~= 0 then
          local o = candidate(ctx, gx + dx, gy + dy)
          if o and o.pri > c.pri and (o.x - c.x) ^ 2 + (o.y - c.y) ^ 2 < MIN_SPACING * MIN_SPACING then
            result = nil
          end
        end
      end
    end
  end
  ctx.seeds[key] = result or NONE
  return result
end

local function start_seed(ctx)
  if not ctx.start then return nil end
  ctx.start_seed = ctx.start_seed or { x = ctx.start.x, y = ctx.start.y, w = START_WEIGHT, id = "start" }
  return ctx.start_seed
end

-- Seeds within `radius` grid squares of (gx, gy), plus the starting cell.
local function collect(ctx, gx, gy, radius)
  local out = {}
  for dx = -radius, radius do
    for dy = -radius, radius do
      local s = seed_at(ctx, gx + dx, gy + dy)
      if s then out[#out + 1] = s end
    end
  end
  local st = start_seed(ctx)
  if st then out[#out + 1] = st end
  return out
end

local function seeds_around(ctx, x, y, radius)
  return collect(ctx, math.floor(x / GRID), math.floor(y / GRID), radius)
end

-- The cell at a position on a world (or its shadow): its id and seed.
function cells.at(surface, position)
  local world = realms.world_of(surface)
  if not world then return nil end
  local ctx = context(world)
  local gx, gy = math.floor(position.x / GRID), math.floor(position.y / GRID)
  local key = gkey(gx, gy)
  local list = ctx.around[key]
  if not list then list = collect(ctx, gx, gy, SEARCH); ctx.around[key] = list end
  local px, py = position.x, position.y
  local best, best_d
  for i = 1, #list do
    local s = list[i]
    local dx, dy = s.x - px, s.y - py
    local d = dx * dx + dy * dy - s.w
    if not best_d or d < best_d then best, best_d = s, d end
  end
  return best
end

---------------------------------------------------------------------------
-- Cell outline: clip a big square by the bisector with every nearby seed
---------------------------------------------------------------------------

local function clip(poly, nx, ny, c)          -- keep points with nx*x + ny*y <= c
  local out = {}
  local n = #poly
  for i = 1, n do
    local a, b = poly[i], poly[i % n + 1]
    local da, db = nx * a.x + ny * a.y - c, nx * b.x + ny * b.y - c
    if da <= 0 then out[#out + 1] = a end
    if (da < 0 and db > 0) or (da > 0 and db < 0) then
      local t = da / (da - db)
      out[#out + 1] = { x = a.x + (b.x - a.x) * t, y = a.y + (b.y - a.y) * t }
    end
  end
  return out
end

function cells.outline(world, seed)
  local ctx = context(world)
  ctx.outlines = ctx.outlines or {}
  local hit = ctx.outlines[seed.id]
  if hit then return hit end
  local poly = cells.outline_raw(ctx, seed)
  ctx.outlines[seed.id] = poly
  return poly
end

function cells.outline_raw(ctx, seed)
  local r = (POLY_SEARCH + 1) * GRID
  local poly = { { x = seed.x - r, y = seed.y - r }, { x = seed.x + r, y = seed.y - r },
                 { x = seed.x + r, y = seed.y + r }, { x = seed.x - r, y = seed.y + r } }
  for _, o in pairs(seeds_around(ctx, seed.x, seed.y, POLY_SEARCH)) do
    if o.id ~= seed.id then
      -- weighted bisector: |p-s|^2 - ws <= |p-o|^2 - wo
      local nx, ny = o.x - seed.x, o.y - seed.y
      local c = (o.x * o.x + o.y * o.y - seed.x * seed.x - seed.y * seed.y + (seed.w or 0) - (o.w or 0)) / 2
      poly = clip(poly, nx, ny, c)
      if #poly < 3 then break end
    end
  end
  return poly
end

local function area_of(poly)
  local a = 0
  for i = 1, #poly do
    local p, q = poly[i], poly[i % #poly + 1]
    a = a + p.x * q.y - q.x * p.y
  end
  return math.abs(a) / 2
end

---------------------------------------------------------------------------
-- State: closed (default), open (a rift is in it, or opened by hand/anchor)
---------------------------------------------------------------------------

local function states(world)
  storage.cell_state = storage.cell_state or {}
  storage.cell_state[world.index] = storage.cell_state[world.index] or {}
  return storage.cell_state[world.index]
end

-- Cells that hold a natural rift are open. Rebuilt when the rift count changes.
local function rift_cells(world)
  storage.rift_cells = storage.rift_cells or {}
  local list = storage.rifts and storage.rifts[world.index] or {}
  local n = table_size(list)
  local cache = storage.rift_cells[world.index]
  if not cache or cache.n ~= n then
    cache = { n = n, ids = {} }
    for _, rift in pairs(list) do
      local s = cells.at(world, rift.position)
      if s then cache.ids[s.id] = true end
    end
    storage.rift_cells[world.index] = cache
  end
  return cache.ids
end

-- A cell's state. Cell states are shared by every realm of a world (a Realm
-- Anchor holds its cell open in the shadow and astral realms alike), except
-- that rifts only steady the shadow realm: pass realm = "astral" for the
-- astral realm, where rift cells start closed like any other.
function cells.state(world, id, realm)
  if realm ~= "astral" and rift_cells(world)[id] then return "open" end   -- a rift always steadies its cell
  return states(world)[id] or "closed"
end

-- Every open cell of a world in the shadow realm (rift cells included).
function cells.open_ids(world)
  local out = {}
  for id, st in pairs(states(world)) do if st == "open" then out[id] = true end end
  for id in pairs(rift_cells(world)) do out[id] = true end
  return out
end

-- Other modules can listen for cell state changes: fn(world, id, was, now).
cells.listeners = {}

function cells.is_open(surface, position)
  local world = realms.world_of(surface)
  local s = world and cells.at(world, position)
  return s ~= nil and cells.state(world, s.id, realms.is_astral(surface) and "astral" or nil) == "open"
end

---------------------------------------------------------------------------
-- Ground: closed cells are void in the shadow realm; opening a cell lays its
-- ground (converted from the realm above), and charts it for every force.
---------------------------------------------------------------------------

-- Which states have real ground (everything except "closed", which is void).
local GROUND = { open = true, revealed = true, brownout = true }
cells.GROUND = GROUND

-- Used by realms.lua when a shadow chunk generates: true / false / function(pos).
realms.cell_filter = function(surface, area)
  local world = realms.world_of(surface)
  if not world or world == surface then return true end
  local lt, rb = area.left_top, area.right_bottom
  local first, mixed
  for _, p in pairs({ lt, rb, { x = lt.x, y = rb.y - 0.5 }, { x = rb.x - 0.5, y = lt.y },
                      { x = (lt.x + rb.x) / 2, y = (lt.y + rb.y) / 2 } }) do
    local s = cells.at(world, p)
    local id = s and s.id
    if first == nil then first = id elseif id ~= first then mixed = true end
  end
  if not mixed then return first ~= nil and GROUND[cells.state(world, first)] == true end
  return function(pos)
    local s = cells.at(world, { x = pos.x + 0.5, y = pos.y + 0.5 })
    return s ~= nil and GROUND[cells.state(world, s.id)] == true
  end
end

-- The chunks a cell touches (3 x 3 samples per chunk).
local function chunks_of(world, seed)
  local poly = cells.outline(world, seed)
  if #poly < 3 then return {} end
  local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
  for _, p in pairs(poly) do
    x0, y0 = math.min(x0, p.x), math.min(y0, p.y)
    x1, y1 = math.max(x1, p.x), math.max(y1, p.y)
  end
  local out = {}
  for cx = math.floor(x0 / 32), math.floor(x1 / 32) do
    for cy = math.floor(y0 / 32), math.floor(y1 / 32) do
      local hit = false
      for sx = 0, 2 do
        for sy = 0, 2 do
          local c = cells.at(world, { x = cx * 32 + 1 + sx * 15, y = cy * 32 + 1 + sy * 15 })
          if c and c.id == seed.id then hit = true end
        end
      end
      if hit then out[#out + 1] = { x = cx, y = cy } end
    end
  end
  return out
end

local function seed_by_id(world, id)
  local ctx = context(world)
  if id == "start" then
    return ctx.start and { x = ctx.start.x, y = ctx.start.y, w = START_WEIGHT, id = "start" }
  end
  local gx, gy = id:match("^(-?%d+),(-?%d+)$")
  return gx and seed_at(ctx, tonumber(gx), tonumber(gy))
end

cells.seed = function(world, id) return seed_by_id(world, id) end

---------------------------------------------------------------------------
-- Latent power budgets: shown on the planner, and powering open shadow cells
-- (scripts/latent.lua).
-- Each open shadow cell has a budget scaled by its area, boosted for every
-- open neighbour; open cells that touch share one grid, so the planner shows
-- the combined total for each connected group. Deliberately on the low side:
-- a power source item can top it up (see the design doc).
---------------------------------------------------------------------------

local BUDGET_MW = 5               -- for a typical cell (about 150 x 150 tiles) on its own
local BUDGET_AREA = 150 * 150
local NEIGHBOUR_BOOST = 0.25      -- +25% for every open neighbour

local function open_shadow(world, id) return cells.state(world, id) == "open" end

function cells.cell_budget_mw(world, seed)
  local poly = cells.outline(world, seed)
  if #poly < 3 then return 0 end
  local n = 0
  for _, nb in pairs(cells.neighbours(world, seed)) do
    if open_shadow(world, nb.id) then n = n + 1 end
  end
  return BUDGET_MW * area_of(poly) / BUDGET_AREA * (1 + NEIGHBOUR_BOOST * n)
end

local budget_groups = {}          -- world index -> { [cell id] = group }, rebuilt when a cell opens or closes

-- The connected group of open cells this one belongs to: { total MW, count }.
function cells.budget_group(world, id)
  local groups = budget_groups[world.index]
  if not groups then groups = {}; budget_groups[world.index] = groups end
  if groups[id] then return groups[id] end
  if not open_shadow(world, id) then return nil end
  local group = { total = 0, count = 0 }
  local queue, head, seen = { id }, 1, { [id] = true }
  while queue[head] do
    local cid = queue[head]; head = head + 1
    local seed = seed_by_id(world, cid)
    if seed then
      group.total = group.total + cells.cell_budget_mw(world, seed)
      group.count = group.count + 1
      groups[cid] = group
      for _, nb in pairs(cells.neighbours(world, seed)) do
        if not seen[nb.id] and open_shadow(world, nb.id) then
          seen[nb.id] = true
          queue[#queue + 1] = nb.id
        end
      end
    end
  end
  return group
end

-- Every cell with ground in the shadow realm (opened, revealed, browned out, or
-- holding a rift): id -> seed. (Storm fronts sweep across these.)
function cells.ground_cells(world)
  local out = {}
  for id, st in pairs(states(world)) do
    if GROUND[st] then out[id] = seed_by_id(world, id) end
  end
  for id in pairs(rift_cells(world)) do out[id] = out[id] or seed_by_id(world, id) end
  return out
end

-- Cells sharing an edge with this one: step just outside each edge's middle
-- and both ends, and see whose cell that is.
function cells.neighbours(world, seed)
  local ctx = context(world)
  ctx.neighbours = ctx.neighbours or {}
  if ctx.neighbours[seed.id] then return ctx.neighbours[seed.id] end
  local result = cells.neighbours_raw(world, seed)
  ctx.neighbours[seed.id] = result
  return result
end

function cells.neighbours_raw(world, seed)
  local poly = cells.outline(world, seed)
  local found, out = {}, {}
  local n = #poly
  for k = 1, n do
    local a, b = poly[k], poly[k % n + 1]
    local ex, ey = b.x - a.x, b.y - a.y
    local len = math.sqrt(ex * ex + ey * ey)
    if len > 1 then
      local nx, ny = ey / len, -ex / len                    -- one of the two normals
      for _, f in pairs({ 0.2, 0.5, 0.8 }) do
        local px, py = a.x + ex * f, a.y + ey * f
        for _, sgn in pairs({ 1, -1 }) do
          local c = cells.at(world, { x = px + sgn * nx * 4, y = py + sgn * ny * 4 })
          if c and c.id ~= seed.id and not found[c.id] then found[c.id] = true; out[#out + 1] = c end
        end
      end
    end
  end
  return out
end

-- How many cells away the nearest rift cell is (0 = a rift cell). Breadth-
-- first over cell neighbours; cached until the rift count changes.
local MAX_HOPS = 15
local hop_cache = {}
function cells.hops(world, seed)
  local rc = rift_cells(world)
  local n = table_size(storage.rifts and storage.rifts[world.index] or {})
  local cache = hop_cache[world.index]
  if not cache or cache.n ~= n then cache = { n = n, at = {} }; hop_cache[world.index] = cache end
  local hit = cache.at[seed.id]
  if hit then return hit end
  local result = MAX_HOPS
  if rc[seed.id] then
    result = 0
  else
    local frontier, seen, h = { seed }, { [seed.id] = true }, 0
    while #frontier > 0 and h < MAX_HOPS and result == MAX_HOPS do
      h = h + 1
      local nxt = {}
      for _, c in pairs(frontier) do
        for _, nb in pairs(cells.neighbours(world, c)) do
          if not seen[nb.id] then
            seen[nb.id] = true
            if rc[nb.id] then result = h; break end
            nxt[#nxt + 1] = nb
          end
        end
        if result ~= MAX_HOPS then break end
      end
      frontier = nxt
    end
  end
  cache.at[seed.id] = result
  return result
end

-- A Realm Anchor's power draw for a cell: grows with the cell's size and,
-- steeply, with how many cells it is from the nearest rift.
local ANCHOR_BASE_MW, ANCHOR_MIN_MW, ANCHOR_MAX_MW = 10, 5, 500
function cells.anchor_cost_mw(world, seed)
  local size = area_of(cells.outline(world, seed)) / (150 * 150)
  local hops = math.max(1, cells.hops(world, seed))
  local mw = ANCHOR_BASE_MW * size ^ 0.8 * hops ^ 1.6
  return math.floor(math.max(ANCHOR_MIN_MW, math.min(ANCHOR_MAX_MW, mw)) + 0.5)
end

-- Jobs run a couple of chunks per tick, so opening a cell never hitches.
-- kind "open": lay the cell's ground (and chart it); "chart": just chart it.
local CHUNKS_PER_TICK = 2
local function queue(world, id, kind)
  local seed = seed_by_id(world, id)
  if not seed then return end
  storage.cell_jobs = storage.cell_jobs or {}
  table.insert(storage.cell_jobs, { world = world.index, id = id, kind = kind, chunks = chunks_of(world, seed), i = 1 })
end
-- kind "open" lays the cell's ground and charts it; "chart" only charts.
cells.reveal = queue

local function lay_ground(world, shadow, id, chunk)
  local area = { left_top = { x = chunk.x * 32, y = chunk.y * 32 }, right_bottom = { x = chunk.x * 32 + 32, y = chunk.y * 32 + 32 } }
  local changes = {}
  for _, tile in pairs(shadow.find_tiles_filtered({ area = area, name = realms.SHADOW_VOID })) do
    local s = cells.at(world, { x = tile.position.x + 0.5, y = tile.position.y + 0.5 })
    if s and s.id == id then
      changes[#changes + 1] = {
        name = realms.shadow_tile_for(world.get_tile(tile.position).name) or "wpr-shadow-dirt-dark",
        position = tile.position,
      }
    end
  end
  if #changes > 0 then shadow.set_tiles(changes, true, false, true, false) end
  cells.place_crystals(world, shadow, area)
end

---------------------------------------------------------------------------
-- Duskglass: one patch per cell, placed by script (the shadow realm
-- has no autoplace), well inside the cell so it never straddles a border.
-- Like the cells themselves, a patch is a pure function of the map seed.
-- Duskglass appears whenever a cell's ground does: open and revealed cells alike,
-- so scouting a revealed cell shows what an anchor there would unlock.
---------------------------------------------------------------------------

local CRYSTAL = "wpr-duskglass"
local CRYSTAL_RADIUS = { 7, 14 }     -- tiles
local CRYSTAL_MARGIN = 12            -- tiles kept clear of the cell's border
local CRYSTAL_START_GAP = 30          -- tiles kept clear of the starting rift
local CRYSTAL_AMOUNT = 1500          -- per tile at the heart of a patch
local CRYSTAL_FAR = 1500             -- patches grow richer with distance from the start, up to x3

-- Signed distance from p to the inside of a convex polygon's border (negative = outside).
local function inside_distance(poly, px, py)
  local n, sign = #poly, 0
  for i = 1, n do
    local a, b = poly[i], poly[i % n + 1]
    sign = sign + a.x * b.y - b.x * a.y
  end
  sign = sign >= 0 and 1 or -1
  local best = math.huge
  for i = 1, n do
    local a, b = poly[i], poly[i % n + 1]
    local ex, ey = b.x - a.x, b.y - a.y
    local len = math.sqrt(ex * ex + ey * ey)
    if len > 1e-6 then
      local d = sign * (ex * (py - a.y) - ey * (px - a.x)) / len
      if d < best then best = d end
    end
  end
  return best
end
cells.inside_distance = inside_distance

local function id_salt(id)
  if id == "start" then return 7 end
  local gx, gy = id:match("^(-?%d+),(-?%d+)$")
  return (tonumber(gx) or 0) * 7919 + (tonumber(gy) or 0) * 104729
end

-- The cell's patch: { x, y, r, lobes = {8 radii}, amount } or false.
local function crystal_patch(world, seed)
  local ctx = context(world)
  ctx.patches = ctx.patches or {}
  local hit = ctx.patches[seed.id]
  if hit ~= nil then return hit end
  local poly = cells.outline(world, seed)
  local patch = false
  if #poly >= 3 then
    local salt = id_salt(seed.id)
    local cx, cy = 0, 0
    for _, p in pairs(poly) do cx, cy = cx + p.x, cy + p.y end
    cx, cy = cx / #poly, cy / #poly
    local st = start_seed(ctx)
    -- try a few spots around the middle; keep the roomiest one clear of the start
    local best, best_room
    for k = 0, 7 do
      local a = rnd(k, salt, 11) * math.pi * 2
      local d = k == 0 and 0 or rnd(k, salt, 12) * 40
      local x, y = cx + math.cos(a) * d, cy + math.sin(a) * d
      local room = inside_distance(poly, x, y) - CRYSTAL_MARGIN
      if st then
        local sd = math.sqrt((x - st.x) ^ 2 + (y - st.y) ^ 2) - CRYSTAL_START_GAP
        room = math.min(room, sd)
      end
      if not best_room or room > best_room then best, best_room = { x = x, y = y }, room end
    end
    if best and best_room >= CRYSTAL_RADIUS[1] then
      local r = math.min(best_room, CRYSTAL_RADIUS[1] + rnd(salt, 3, 13) * (CRYSTAL_RADIUS[2] - CRYSTAL_RADIUS[1]))
      local lobes = {}
      for k = 1, 8 do lobes[k] = 0.7 + 0.45 * rnd(k, salt, 14) end
      local far = 1
      if st then far = 1 + math.min(2, math.sqrt((best.x - st.x) ^ 2 + (best.y - st.y) ^ 2) / CRYSTAL_FAR) end
      patch = { x = math.floor(best.x) + 0.5, y = math.floor(best.y) + 0.5, r = r, lobes = lobes,
                amount = CRYSTAL_AMOUNT * far, salt = salt }
    end
  end
  ctx.patches[seed.id] = patch
  return patch
end

-- How far the patch reaches in a direction (wobbly outline from 8 lobes).
local function patch_reach(patch, dx, dy)
  local t = (math.atan2(dy, dx) / (math.pi * 2) % 1) * 8
  local i = math.floor(t)
  local f = smooth(t - i)
  local a, b = patch.lobes[i % 8 + 1], patch.lobes[(i + 1) % 8 + 1]
  return patch.r * (a + (b - a) * f)
end

-- A cell's ether cloud: a patch of resource tiles, like an ore patch, with
-- cloud puffs drawn over it (scripts/ether.lua). Pure function of the map seed.
local CLOUD = "wpr-ether-cloud"
local CLOUD_AMOUNT = 100000          -- yield per tile at the heart: 100% near the start, up to 300% far out
local PUFF_STEP = { 6, 3.5 }         -- tiles between cloud puffs (squashed, like the clouds)

-- Cloud puff positions over a patch (each drawn once, by whichever chunk holds it).
local function cloud_puffs(patch)
  if patch.puffs then return patch.puffs end
  local puffs = {}
  local reach = patch.r * 1.2
  local row = 0
  for y = patch.y - reach, patch.y + reach, PUFF_STEP[2] do
    row = row + 1
    local shift = (row % 2) * PUFF_STEP[1] / 2
    for x = patch.x - reach + shift, patch.x + reach, PUFF_STEP[1] do
      local jx = (rnd(math.floor(x), math.floor(y), patch.salt + 31) - 0.5) * PUFF_STEP[1] * 0.5
      local jy = (rnd(math.floor(x), math.floor(y), patch.salt + 32) - 0.5) * PUFF_STEP[2] * 0.5
      local px, py = x + jx, y + jy
      local dx, dy = px - patch.x, py - patch.y
      if math.sqrt(dx * dx + dy * dy) < patch_reach(patch, dx, dy) - 1 then
        puffs[#puffs + 1] = { x = px, y = py }
      end
    end
  end
  patch.puffs = puffs
  return puffs
end

-- Place ether cloud tiles (and their puffs) in `area` of the shadow surface for every cell there that has ground.
local function place_crystals(world, shadow, area)
  local lt, rb = area.left_top, area.right_bottom
  local seen = {}
  for _, p in pairs({ { x = lt.x + 1, y = lt.y + 1 }, { x = rb.x - 1, y = lt.y + 1 }, { x = lt.x + 1, y = rb.y - 1 },
                      { x = rb.x - 1, y = rb.y - 1 }, { x = (lt.x + rb.x) / 2, y = (lt.y + rb.y) / 2 } }) do
    local seed = cells.at(world, p)
    if seed and not seen[seed.id] then
      seen[seed.id] = true
      local patch = GROUND[cells.state(world, seed.id)] and crystal_patch(world, seed)
      if patch then
        local reach = patch.r * 1.2
        local x0, x1 = math.max(lt.x, math.floor(patch.x - reach)), math.min(rb.x - 1, math.ceil(patch.x + reach))
        local y0, y1 = math.max(lt.y, math.floor(patch.y - reach)), math.min(rb.y - 1, math.ceil(patch.y + reach))
        for x = x0, x1 do
          for y = y0, y1 do
            local dx, dy = x + 0.5 - patch.x, y + 0.5 - patch.y
            local edge = patch_reach(patch, dx, dy)
            local d = math.sqrt(dx * dx + dy * dy)
            if d < edge then
              local pos = { x = x + 0.5, y = y + 0.5 }
              -- dry shadow ground only: not the void, not ichor
              if shadow.get_tile(x, y).name:sub(1, 15) == "wpr-shadow-dirt"
                 and not shadow.find_entity(CLOUD, pos) then
                local heart = 1 - d / edge
                local amount = CLOUD_AMOUNT * (patch.amount / CRYSTAL_AMOUNT)
                               * (0.4 + 0.6 * heart) * (0.85 + 0.3 * rnd(x, y, patch.salt))
                shadow.create_entity({ name = CLOUD, position = pos, amount = math.max(30000, math.floor(amount)) })
              end
            end
          end
        end
        if cells.on_cloud_puff then
          for _, puff in pairs(cloud_puffs(patch)) do
            if puff.x >= lt.x and puff.x < rb.x and puff.y >= lt.y and puff.y < rb.y then
              cells.on_cloud_puff(shadow, puff)
            end
          end
        end
      end
    end
  end
end
cells.place_crystals = place_crystals

-- Chunks generated after a cell already has ground get their crystals here.
realms.after_convert = function(surface, area)
  local world = realms.world_of(surface)
  if world and world ~= surface then place_crystals(world, surface, area) end
end

-- Older saves (before 0.1.33: no ore; before 0.4.59: ore instead of clouds):
-- place the ether clouds in every shadow chunk that has ground, a few chunks
-- per tick. The old Duskglass ore is gone with its prototype.
events.on_configuration_changed(function()
  if (storage.crystals_version or 0) >= 3 then return end
  storage.crystals_version = 3               -- 2: ether clouds replace the Duskglass ore; 3: cloud patches
  storage.crystal_migration = {}
  for _, surface in pairs(game.surfaces) do
    if realms.is_shadow(surface) then
      for chunk in surface.get_chunks() do
        if surface.is_chunk_generated(chunk) then
          table.insert(storage.crystal_migration, { s = surface.index, x = chunk.x, y = chunk.y })
        end
      end
    end
  end
end)
events.on(defines.events.on_tick, function()
  local q = storage.crystal_migration
  if not q or #q == 0 then return end
  for _ = 1, 4 do
    local job = table.remove(q)
    if not job then break end
    local surface = game.get_surface(job.s)
    local world = surface and realms.world_of(surface)
    if world and world ~= surface then
      place_crystals(world, surface, { left_top = { x = job.x * 32, y = job.y * 32 },
                                       right_bottom = { x = job.x * 32 + 32, y = job.y * 32 + 32 } })
    end
  end
end)

local function run_job(job)
  local world = game.get_surface(job.world)
  if not world then return true end
  local shadow = realms.get_paired_surface(world)
  local astral = game.get_surface(realms.ASTRAL_PREFIX .. world.name)
  for _ = 1, CHUNKS_PER_TICK do
    local chunk = job.chunks[job.i]
    if not chunk then return true end
    job.i = job.i + 1
    local pos = { x = chunk.x * 32 + 16, y = chunk.y * 32 + 16 }
    realms.ensure_chunks(world, pos, 0)
    if not shadow.is_chunk_generated(chunk) then realms.ensure_chunks(shadow, pos, 0) end
    if job.kind == "open" then lay_ground(world, shadow, job.id, chunk) end
    local area = { { chunk.x * 32, chunk.y * 32 }, { chunk.x * 32 + 31, chunk.y * 32 + 31 } }
    for _, force in pairs(game.forces) do
      if #force.players > 0 then force.chart(shadow, area) end
    end
    -- the astral realm above: raise the cell's islands, and chart them (never for
    -- rift reveals: rifts don't reach the astral realm)
    if astral and job.kind == "open" and realms.astral_lay then
      if not astral.is_chunk_generated(chunk) then realms.ensure_chunks(astral, pos, 0) end
      realms.astral_lay(world, astral, job.id, chunk)
      for _, force in pairs(game.forces) do
        if #force.players > 0 then force.chart(astral, area) end
      end
    end
  end
  return false
end

events.on(defines.events.on_tick, function()
  local jobs = storage.cell_jobs
  if not jobs or #jobs == 0 then return end
  if run_job(jobs[1]) then table.remove(jobs, 1) end
end)

-- Rift cells are open from the start; chart each one when its rift is first
-- seen on the map above (a one-time snapshot, not live coverage).
local function rift_chunk_index(world)
  storage.rift_chunk_index = storage.rift_chunk_index or {}
  local list = storage.rifts and storage.rifts[world.index] or {}
  local idx = storage.rift_chunk_index[world.index]
  if not idx or idx.n ~= table_size(list) then
    idx = { n = table_size(list), at = {} }
    for _, rift in pairs(list) do
      local key = math.floor(rift.position.x / 32) .. "," .. math.floor(rift.position.y / 32)
      idx.at[key] = idx.at[key] or {}
      table.insert(idx.at[key], rift)
    end
    storage.rift_chunk_index[world.index] = idx
  end
  return idx.at
end

local function reveal_rift_cells(world, chunk)
  local here = rift_chunk_index(world)[chunk.x .. "," .. chunk.y]
  if not here then return end
  storage.revealed = storage.revealed or {}
  storage.revealed[world.index] = storage.revealed[world.index] or {}
  for _, rift in pairs(here) do
    local s = cells.at(world, rift.position)
    if s and not storage.revealed[world.index][s.id] then
      storage.revealed[world.index][s.id] = true
      queue(world, s.id, "open")              -- also lays ground generated before the rift existed
    end
  end
end

---------------------------------------------------------------------------
-- Cell planner: a map view with every cell outlined and labelled, shown only
-- to players who opened it (the normal map stays clean).
---------------------------------------------------------------------------

local EDGE = { closed = { 0.62, 0.45, 0.95, 0.75 }, revealed = { 0.85, 0.8, 1.0, 0.85 },
               open = { 0.45, 0.95, 1.0, 0.95 }, brownout = { 1.0, 0.3, 0.3, 0.95 } }
local FILL_OPEN = { 0.12, 0.35, 0.4, 0.18 }
local FILL_STORM = { 0.35, 0.25, 0.05, 0.3 }       -- premultiplied amber
local EDGE_STORM = { 1.0, 0.85, 0.3, 0.95 }
local LABEL = { 0.85, 0.8, 1.0, 0.9 }
local LABEL_SCALE = 6             -- in map units: shrinks with the cells as you zoom out

local function planners()
  storage.planners = storage.planners or {}
  local list = {}
  for index in pairs(storage.planners) do
    local p = game.get_player(index)
    if p and p.connected then list[#list + 1] = p end
  end
  return list
end

local function drawn(surface)
  storage.cell_draw = storage.cell_draw or {}
  storage.cell_draw[surface.index] = storage.cell_draw[surface.index] or {}
  return storage.cell_draw[surface.index]
end

local function erase(surface, id)
  local d = drawn(surface)
  for _, rid in pairs(d[id] or {}) do
    local obj = rendering.get_object_by_id(rid)
    if obj and obj.valid then obj.destroy() end
  end
  d[id] = nil
end

local function show(obj, who)
  if #who == 0 then obj.visible = false else obj.players = who; obj.visible = true end
end

local function draw_cell(surface, seed)
  local world = realms.world_of(surface)
  erase(surface, seed.id)
  local poly = cells.outline(world, seed)
  if #poly < 3 then return end
  local astral = realms.is_astral(surface)
  local state = cells.state(world, seed.id, astral and "astral" or nil)
  local who = planners()
  local ids = {}
  -- storms are a shadow realm thing; shown on the normal realm too, where the anchors are
  local storming = not astral and cells.is_storming ~= nil and cells.is_storming(world, seed.id)
  if state == "open" or storming then
    -- convex polygon as a triangle strip: 1, 2, n, 3, n-1, ...
    local strip, i, j = { poly[1] }, 2, #poly
    while i <= j do
      strip[#strip + 1] = poly[i]; i = i + 1
      if i <= j then strip[#strip + 1] = poly[j]; j = j - 1 end
    end
    local o = rendering.draw_polygon({ color = storming and FILL_STORM or FILL_OPEN, vertices = strip,
      surface = surface, render_mode = "chart" })
    show(o, who); ids[#ids + 1] = o.id
  end
  for k = 1, #poly do
    local edge = EDGE[state] or EDGE.closed
    if storming and state ~= "brownout" then edge = EDGE_STORM end
    local o = rendering.draw_line({ color = edge, width = 2, from = poly[k],
      to = poly[k % #poly + 1], surface = surface, render_mode = "chart" })
    show(o, who); ids[#ids + 1] = o.id
  end
  local across = math.floor(math.sqrt(area_of(poly)) / 10 + 0.5) * 10
  local hops = cells.hops(world, seed)
  local text
  if astral then
    text = { "wpr-gui.planner-label-astral", across, cells.anchor_cost_mw(world, seed) }   -- no rifts up here
  elseif hops == 0 then
    text = { "wpr-gui.planner-label-rift", across }
  else
    text = { "wpr-gui.planner-label", across, hops, cells.anchor_cost_mw(world, seed) }
  end
  if realms.is_shadow(surface) and state == "open" then
    local group = cells.budget_group(world, seed.id)
    if group then
      text = { "wpr-gui.planner-budget", text, math.floor(group.total + 0.5), group.count }
    end
  end
  if storming then
    if cells.cell_triple and cells.cell_triple(world, seed.id) then
      text = { "wpr-gui.planner-storm-anchored", text }                       -- all three realms anchored
    elseif cells.cell_braced and cells.cell_braced(world, seed.id) then
      text = { "wpr-gui.planner-storm", text, cells.storm_surge or 1 }        -- held off by a braced pair
    else
      text = { "wpr-gui.planner-storm-raging", text, cells.storm_surge or 1 }  -- arcing through the cell
    end
  end
  local o = rendering.draw_text({ text = text, target = { seed.x, seed.y },
    surface = surface, color = LABEL, scale = LABEL_SCALE, alignment = "center",   -- sized to the map, not the screen
    vertical_alignment = "middle", render_mode = "chart" })
  show(o, who); ids[#ids + 1] = o.id
  drawn(surface)[seed.id] = ids
end

-- Other planner drawings (the storm front): shown and hidden with the cells.
function cells.planner_objects(surface, key, ids)
  erase(surface, key)
  local who = planners()
  for _, rid in pairs(ids) do
    local obj = rendering.get_object_by_id(rid)
    if obj and obj.valid then show(obj, who) end
  end
  if #ids > 0 then drawn(surface)[key] = ids end
end

local function draw_chunk(surface, chunk)
  local d = drawn(surface)
  for sx = 0, 2 do
    for sy = 0, 2 do
      local s = cells.at(surface, { x = chunk.x * 32 + sx * 16, y = chunk.y * 32 + sy * 16 })
      if s and not d[s.id] then draw_cell(surface, s) end
    end
  end
end

local function wants_map(surface)
  return surface and surface.valid and (realms.is_shadow(surface) or realms.is_astral(surface)
    or (realms.is_world(surface) and storage.rifts and storage.rifts[surface.index]))
end

-- Re-apply who can see the planner drawings.
local function update_visibility()
  local who = planners()
  for _, d in pairs(storage.cell_draw or {}) do
    for _, ids in pairs(d) do
      for _, rid in pairs(ids) do
        local obj = rendering.get_object_by_id(rid)
        if obj and obj.valid then show(obj, who) end
      end
    end
  end
end

events.on(defines.events.on_chunk_charted, function(e)
  local surface = game.get_surface(e.surface_index)
  if not wants_map(surface) then return end
  draw_chunk(surface, e.position)
  if realms.is_world(surface) then reveal_rift_cells(surface, e.position) end
end)

function cells.refresh(world, id)
  local s = seed_by_id(world, id)
  if not s then return end
  for _, surface in pairs({ world, game.get_surface(realms.PREFIX .. world.name),
                            game.get_surface(realms.ASTRAL_PREFIX .. world.name) }) do
    if surface and drawn(surface)[id] then draw_cell(surface, s) end
  end
end

-- (latent power budgets, below: drawn on the planner)
local refresh_open_cells

function cells.set_state(world, id, state)
  local was = cells.state(world, id)
  local was_astral = cells.state(world, id, "astral")
  states(world)[id] = state
  for _, fn in ipairs(cells.listeners) do fn(world, id, was, state) end
  if (was == "open") ~= (state == "open") then
    budget_groups[world.index] = nil
    refresh_open_cells(world)                  -- groups and their totals changed
  end
  cells.refresh(world, id)
  -- any state with ground, reached from closed (in either realm): lay the ground and chart it
  if GROUND[state or ""] and (not GROUND[was] or not GROUND[was_astral]) then queue(world, id, "open") end
end

refresh_open_cells = function(world)
  for id, st in pairs(states(world)) do
    if st == "open" then cells.refresh(world, id) end
  end
  for id in pairs(rift_cells(world)) do cells.refresh(world, id) end
end

-- Draw every cell in the already-charted parts of the map.
function cells.redraw_all()
  for _, surface in pairs(game.surfaces) do
    local d = storage.cell_draw and storage.cell_draw[surface.index]
    if d then for id in pairs(d) do erase(surface, id) end end
  end
  for _, surface in pairs(game.surfaces) do
    if wants_map(surface) then
      for chunk in surface.get_chunks() do
        for _, force in pairs(game.forces) do
          if force.is_chunk_charted(surface, chunk) then
            draw_chunk(surface, chunk)
            if realms.is_world(surface) then reveal_rift_cells(surface, chunk) end
            break
          end
        end
      end
    end
  end
end
events.on_configuration_changed(function()
  -- cells opened or revealed before the astral realm followed them: lay their
  -- ground again (raises their islands, charts them), once
  if (storage.cells_astral_version or 0) < 1 then
    storage.cells_astral_version = 1
    for windex, list in pairs(storage.cell_state or {}) do
      local world = game.get_surface(windex)
      if world then
        for id, st in pairs(list) do
          if GROUND[st] then queue(world, id, "open") end
        end
      end
    end
  end
  cells.redraw_all()
end)

local mod_gui = require("mod-gui")
local PLANNER_BUTTON = "wpr-planner-button"

local function set_planning(player, on)
  storage.planners = storage.planners or {}
  storage.planners[player.index] = on or nil
  local btn = mod_gui.get_button_flow(player)[PLANNER_BUTTON]
  if btn then btn.toggled = on and true or false end
  update_visibility()
end

function cells.toggle_planner(player)
  storage.planners = storage.planners or {}
  if storage.planners[player.index] then
    set_planning(player, false)
    if player.controller_type == defines.controllers.remote then pcall(function() player.exit_remote_view() end) end
    return
  end
  local total = 0
  for _, list in pairs(storage.rifts or {}) do total = total + table_size(list) end
  if storage.label_rift_total ~= total then
    storage.label_rift_total = total
    cells.redraw_all()                     -- distances to the nearest rift may have changed
  end
  set_planning(player, true)
  -- open the map over where you stand, zoomed out to map scale
  pcall(function()
    player.set_controller({ type = defines.controllers.remote, position = player.position, surface = player.surface })
  end)
  pcall(function() player.zoom = 0.1 end)
end

local function ensure_button(player)
  local flow = mod_gui.get_button_flow(player)
  if flow[PLANNER_BUTTON] then return end
  flow.add({ type = "sprite-button", name = PLANNER_BUTTON, sprite = "wpr-cell-planner",
             style = mod_gui.button_style, tooltip = { "wpr-gui.planner-tooltip" } })
end

events.on_init(function() for _, p in pairs(game.players) do ensure_button(p) end end)
events.on_configuration_changed(function() for _, p in pairs(game.players) do ensure_button(p) end end)
events.on(defines.events.on_player_created, function(e)
  local p = game.get_player(e.player_index)
  if p then ensure_button(p) end
end)
events.on(defines.events.on_gui_click, function(e)
  if e.element and e.element.valid and e.element.name == PLANNER_BUTTON then
    cells.toggle_planner(game.get_player(e.player_index))
  end
end)
events.on("wpr-toggle-planner", function(e) cells.toggle_planner(game.get_player(e.player_index)) end)
-- closing the map ends planning
events.on(defines.events.on_player_controller_changed, function(e)
  local player = game.get_player(e.player_index)
  if player and storage.planners and storage.planners[player.index]
     and player.controller_type ~= defines.controllers.remote then
    set_planning(player, false)
  end
end)

---------------------------------------------------------------------------
-- Construction: closed cells in the shadow realm can't be built in
---------------------------------------------------------------------------

local ALWAYS_ALLOWED = { character = true, car = true, ["spider-vehicle"] = true }

local function refuse(entity, player, robot)
  if player then
    player.create_local_flying_text({ text = { "wpr-message.cell-closed" }, position = entity.position })
  end
  if entity.type == "entity-ghost" then entity.destroy(); return end
  if player then
    if player.mine_entity(entity, true) then return end
  elseif robot and robot.valid then
    local items = entity.prototype.items_to_place_this
    local item = items and items[1]
    if item then
      local inv = robot.get_inventory(defines.inventory.robot_cargo)
      local stack = { name = item.name, count = item.count or 1, quality = entity.quality and entity.quality.name }
      if not (inv and inv.insert(stack) > 0) then
        entity.surface.spill_item_stack({ position = entity.position, stack = stack })
      end
    end
  end
  if entity.valid then entity.destroy() end
end

local function check_built(entity, player, robot)
  if not (entity and entity.valid) then return end
  local surface = entity.surface
  if not (realms.is_shadow(surface) or realms.is_astral(surface)) or ALWAYS_ALLOWED[entity.type] then return end
  if cells.is_open(surface, entity.position) then return end
  -- a phase vessel can always be worked on: anything standing on hull plating is fine
  if surface.get_tile(entity.position).name == "wpr-hull-plating" then return end
  refuse(entity, player, robot)
end

events.on(defines.events.on_built_entity, function(e)
  check_built(e.entity, game.get_player(e.player_index), nil)
end)
events.on(defines.events.on_robot_built_entity, function(e)
  check_built(e.entity, nil, e.robot)
end)

---------------------------------------------------------------------------
-- Commands (testing, until Realm Anchors exist)
---------------------------------------------------------------------------

commands.add_command("realms-cell", "Show the cell you're standing in.", function(cmd)
  local player = game.get_player(cmd.player_index)
  if not player then return end
  local world = realms.world_of(player.surface)
  local s = world and cells.at(world, player.position)
  if not s then player.print("No cells here."); return end
  local poly = cells.outline(world, s)
  local across = math.floor(math.sqrt(area_of(poly)) + 0.5)
  local hops = cells.hops(world, s)
  player.print({ "", "Cell ", s.id, ": ", cells.state(world, s.id), ", about ", across, " tiles across, ",
                 hops, " cells from a rift, anchor draw ", cells.anchor_cost_mw(world, s), " MW." })
end)

local function set_here(cmd, state)
  local player = game.get_player(cmd.player_index)
  if not (player and player.admin) then return end
  local world = realms.world_of(player.surface)
  local s = world and cells.at(world, player.position)
  if not s then return end
  cells.set_state(world, s.id, state)
  player.print({ "", "Cell ", s.id, " is now ", state, "." })
end
commands.add_command("realms-open-cell", "Open the cell you're standing in (testing).", function(cmd) set_here(cmd, "open") end)
commands.add_command("realms-close-cell", "Close the cell you're standing in (testing).", function(cmd) set_here(cmd, "closed") end)
commands.add_command("realms-cells-redraw", "Redraw the cell map overlay.", function(cmd)
  local player = game.get_player(cmd.player_index)
  if player and not player.admin then return end
  cells.redraw_all()
  if player then player.print("Cell map redrawn.") end
end)

return cells
