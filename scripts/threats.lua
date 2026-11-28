-- Threats of the interstice, shared by travellers on foot (scripts/transit.lua)
-- and phase vessels (scripts/vessels.lua).
--
-- How MANY follows the ship's size: N = its Harmonic Stabilizers (a traveller
-- on a raft counts as 1); every stabilizer adds to the hum that draws them.
-- How STRONG follows the enemy evolution (Nauvis's for every crossing,
-- threats.evolution, so it keeps pace with damage research and tech).
--
--   * Echoes (luminous figures; placeholder art: tinted biters) come out of the
--     tunnel wall close to the floor, a whole wave at once: a mix of sizes per
--     stabilizer, rising with evolution (WAVE_MIX), from one side of the hexagon round
--     the floor (two sides once there are 4 or more). On a ship they go for
--     the stabilizers and nothing else, chewing through what's in the way and
--     ignoring turrets; when their stabilizer falls they go for the nearest
--     one left, until the ship has none and makes an uncontrolled landing.
--     Over a raft, they go for the traveller. Lasers only half work on them.
--   * Shards: Luminous Crystal debris streaking down the tunnel, striking after
--     a warning circle, more often the bigger the ship (interval / sqrt(N)).
--     Over a raft, anywhere on it; on a ship, only along its outer edge (the
--     walls), unless the hull is breached, then anywhere aboard. On a ship
--     they hit buildings too. Each strike leaves a Luminous Crystal on the deck.
--   * Miasma: clouds of 3-4 drifting puffs. Over a raft they float across it,
--     hurting anyone inside. Around a ship they start outside the hull and push
--     in until they meet a wall, then crawl along the walls in fits and starts,
--     spreading out round the hull and eating at the walls as they go; once a
--     wall falls they pour through the gap.
--
--   local st = threats.new(evo, start_tick, stabilizers)
--   threats.tick(st, ctx, tick)   -- ctx = { surface, fx (scripts/tunnel.lua),
--                                 --   mode = "raft" | "hull", targets = { characters },
--                                 --   stabilizers = { ship's stabilizers }, stabilizer_count = N,
--                                 --   active = spawn new threats?, breached = hull open? }
--   threats.clear(st)

local tunnel = require("scripts.tunnel")

local threats = {}

---------------------------------------------------------------------------
-- Tuning
---------------------------------------------------------------------------

local CALM_START = 5 * 60          -- ticks before the first threat
local PHASE = "wpr-phase"          -- damage type ordinary armor does not resist

local function wave_interval(evo) return math.floor((9 - 5 * evo) * 60) end
-- A wave's mix, per stabilizer: { min, max } of each size at key evolution
-- points, blended in between, then rolled. Multiplied by the ship's
-- stabilizers (a raft counts as 1). A wave always has at least one Echo.
local WAVE_MIX = {
  { evo = 0.0,  small = { 0, 5 },   medium = { 0, 2 },  big = { 0, 0 }, behemoth = { 0, 0 } },
  { evo = 0.5,  small = { 5, 15 },  medium = { 1, 5 },  big = { 0, 1 }, behemoth = { 0, 0 } },
  { evo = 0.75, small = { 8, 18 },  medium = { 3, 8 },  big = { 1, 3 }, behemoth = { 0, 1 } },
  { evo = 1.0,  small = { 10, 20 }, medium = { 5, 10 }, big = { 2, 5 }, behemoth = { 1, 3 } },
}
local SIZES = { "small", "medium", "big", "behemoth" }

-- How many of each size this wave: { small = 7, medium = 2, ... }.
local function wave_mix(evo, n)
  evo = math.max(0, math.min(1, evo or 0))
  local lo, hi = WAVE_MIX[1], WAVE_MIX[#WAVE_MIX]
  for i = 1, #WAVE_MIX - 1 do
    if evo >= WAVE_MIX[i].evo and evo <= WAVE_MIX[i + 1].evo then lo, hi = WAVE_MIX[i], WAVE_MIX[i + 1]; break end
  end
  local k = (hi.evo > lo.evo) and (evo - lo.evo) / (hi.evo - lo.evo) or 0
  local out, total = {}, 0
  for _, size in pairs(SIZES) do
    local a = lo[size][1] + (hi[size][1] - lo[size][1]) * k
    local b = lo[size][2] + (hi[size][2] - lo[size][2]) * k
    local count = 0
    for _ = 1, math.max(1, n) do
      count = count + math.floor(a + math.random() * (b - a + 1))
    end
    out[size], total = count, total + count
  end
  if total == 0 then out.small = 1 end
  return out
end
local RETARGET_EVERY = 60          -- ticks between pointing Echoes at the nearest stabilizer left
local SPAWN_DISTANCE = { 2.5, 5 }  -- tiles past the floor's edge where Echoes appear (close: little run-up)
local SPLIT_FROM = 4               -- waves this big come from two sides
local SLICES = 6                   -- the hexagon round the floor
local ADJACENT_CHANCE = 0.5        -- a wave's two slices side by side (else opposite)

local function biter_for(evo)
  if evo < 0.25 then return "wpr-phase-small-biter" end
  if evo < 0.55 then return "wpr-phase-medium-biter" end
  if evo < 0.85 then return "wpr-phase-big-biter" end
  return "wpr-phase-behemoth-biter"
end

local function meteor_interval(evo, n) return math.floor((7 - 3 * evo) * 60 / math.sqrt(math.max(1, n))) end
local SHARD_LOOT = "wpr-luminous-crystal"   -- what a shard leaves on the deck
local METEOR_WARNING = 90
local METEOR_RADIUS = 2.0
local function meteor_damage(evo) return 60 + 200 * evo end

local function miasma_count(n) return math.max(1, math.ceil(n / 2)) end   -- n = stabilizers
local MIASMA_SPEED = 0.035         -- tiles per tick, the cloud as a whole
local MIASMA_EVERY = 15            -- ticks between damage pulses
local function miasma_damage(evo) return (6 + 14 * evo) * 0.25 end
local BUILDING_SHARE = 0.5         -- miasma eats buildings at half the rate it hurts people
-- Health per second miasma takes from a building at full strength (Repair Towers mend at this rate).
-- The one evolution factor every interstice crossing uses, wherever it set out
-- from: Nauvis's (the starting planet), or the game's default if there's no
-- Nauvis. So a crossing from a shadow or astral realm, or another planet, is
-- as dangerous as any other.
function threats.evolution()
  local enemy = game.forces.enemy
  local ok, evo = pcall(function()
    local nauvis = game.get_surface("nauvis")
    if nauvis then return enemy.get_evolution_factor(nauvis) end
    return enemy.get_evolution_factor()
  end)
  return (ok and evo) or 0
end

function threats.miasma_building_rate(evo)
  return miasma_damage(evo or 0) * BUILDING_SHARE * (60 / MIASMA_EVERY)
end
local PUFFS = { 3, 4 }             -- puffs per cloud
local PUFF_R = { 1.4, 2.2 }        -- puff radius
local PUFF_SPREAD = 1.6            -- how far puffs wander from the cloud's middle
local PUFF_PULL = 0.004            -- spring back towards the middle
local PUFF_JITTER = 0.006          -- random push per tick
local PUFF_DAMP = 0.94
-- Crawling along a ship's walls
local CRAWL_SPEED = 0.07           -- tiles per tick during a lunge
local LUNGE = { 30, 100 }          -- ticks a lunge lasts
local REST = { 40, 160 }           -- ticks between lunges (it lingers, eating the wall)
local TURN_CHANCE = 0.25           -- chance a lunge goes back the other way
local HUG = 0.025                  -- push into the wall while crawling, so it keeps contact
local SPREAD = 11                  -- clouds closer than this along the wall turn away from each other
-- On the wall, a cloud's puffs string out along it, barely overlapping, so it
-- eats at a stretch of wall slowly; now and then they gather into a dense clump
-- that eats faster.
local PUFF_GAP = 0.85              -- puff spacing along the wall, as a share of two puff radii
local PUFF_OUT = 0.9               -- how far the line of puffs sits out from the wall (tiles)
local GATHER_CHANCE = 0.15         -- chance a lunge ends in a gathering
local GATHER = { 180, 360 }        -- ticks a gathering lasts
local GATHERED = 0.25              -- how strung out a gathered cloud is (1 = fully)
local SPREAD_RATE = 0.6            -- damage share when fully strung out (1 when gathered)

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

local retarget                     -- (defined below, with the tick)

local function destroy(id)
  local obj = id and rendering.get_object_by_id(id)
  if obj and obj.valid then obj.destroy() end
end

local function random_floor_point(fx)
  local t = fx.tiles[math.random(#fx.tiles)]
  return { x = t.x + 0.5 + (math.random() - 0.5) * 0.6, y = t.y + 0.5 + (math.random() - 0.5) * 0.6 }
end

local function pick(list)
  local valid = {}
  for _, e in pairs(list or {}) do if e and e.valid then valid[#valid + 1] = e end end
  if #valid == 0 then return nil end
  return valid[math.random(#valid)]
end

function threats.new(evo, start_tick, stabilizers)
  local now = start_tick or game.tick
  return {
    evo = evo or 0, start = now, n = math.max(1, stabilizers or 1),
    next_wave = now + CALM_START, next_meteor = now + CALM_START + 90,
    units = {}, meteors = {}, miasma = {}, miasma_spawned = false,
  }
end

---------------------------------------------------------------------------
-- Phase biters
---------------------------------------------------------------------------

local function spawn_wave(st, ctx)
  local fx, surface = ctx.fx, ctx.surface
  -- on a ship they go for its stabilizers; over a raft, for the traveller
  local target = (ctx.mode == "hull" and pick(ctx.stabilizers)) or pick(ctx.targets)
  -- two slices of the hexagon: side by side, or facing each other
  local step = 2 * math.pi / SLICES
  local first = math.random(0, SLICES - 1)
  local second = (first + (math.random() < ADJACENT_CHANCE and (math.random() < 0.5 and 1 or -1) or SLICES / 2)) % SLICES
  local spin = st.hex_spin or math.random() * step       -- the hexagon's turn, fixed per crossing
  st.hex_spin = spin
  local mix = wave_mix(st.evo, ctx.stabilizer_count or st.n or 1)
  local names = {}
  for _, sz in pairs(SIZES) do
    local name = "wpr-phase-" .. sz .. "-biter"
    if prototypes.entity[name] then for _ = 1, mix[sz] do names[#names + 1] = name end end
  end
  if #names == 0 then names[1] = biter_for(st.evo) end
  local size = #names
  for n = 1, size do
    local name = names[n]
    local slice = (size >= SPLIT_FROM and n % 2 == 0) and second or first
    local a = spin + (slice + math.random()) * step
    local d = tunnel.reach_at(fx, a) + SPAWN_DISTANCE[1] + math.random() * (SPAWN_DISTANCE[2] - SPAWN_DISTANCE[1])
    local p = { x = fx.centre.x + math.cos(a) * d, y = fx.centre.y + math.sin(a) * d }
    surface.request_to_generate_chunks(p, 1)
    surface.force_generate_chunk_requests()
    local spot = surface.find_non_colliding_position(name, p, 4, 0.5)
    if spot then
      local biter = surface.create_entity({ name = name, position = spot, force = "enemy" })
      if biter then
        st.units[#st.units + 1] = biter
        local c = biter.commandable
        if c then
          if target then
            -- single-minded: they ignore turrets and anything else shooting
            -- them, and only chew through what's in the way of their target
            local hull = ctx.mode == "hull"
            c.set_command({ type = defines.command.attack, target = target,
                            distraction = hull and defines.distraction.none or defines.distraction.by_damage })
            if hull then
              st.aim = st.aim or {}
              st.aim[biter.unit_number] = target
            end
          else
            c.set_command({ type = defines.command.attack_area, destination = fx.centre,
                            radius = fx.reach_max, distraction = defines.distraction.by_anything })
          end
        end
      end
    end
  end
end

---------------------------------------------------------------------------
-- Meteors
---------------------------------------------------------------------------

local function queue_meteor(st, ctx)
  local target
  local who = math.random() < 0.5 and pick(ctx.targets)
  if ctx.mode == "hull" and not ctx.breached then
    -- a sealed ship: they only strike its outer edge
    local rim = (ctx.fx.outer_rim and #ctx.fx.outer_rim > 0) and ctx.fx.outer_rim or ctx.fx.rim
    if rim and #rim > 0 then
      local r = rim[math.random(#rim)]
      target = { x = r.x + (math.random() - 0.5) * 0.6, y = r.y + (math.random() - 0.5) * 0.6 }
    end
    who = nil
  end
  if target then
    -- (chosen above)
  elseif who then
    local p = who.position
    target = { x = p.x + (math.random() - 0.5) * 4, y = p.y + (math.random() - 0.5) * 4 }
  else
    target = random_floor_point(ctx.fx)
  end
  local surface = ctx.surface
  local warn = rendering.draw_circle({
    color = { 0.55, 0.85, 1, 0.3 }, radius = METEOR_RADIUS, filled = true,
    target = target, surface = surface, time_to_live = METEOR_WARNING + 2,
  })
  local ring = rendering.draw_circle({
    color = { 0.75, 0.95, 1, 0.9 }, radius = METEOR_RADIUS, filled = false, width = 3,
    target = target, surface = surface, time_to_live = METEOR_WARNING + 2,
  })
  local streak = rendering.draw_line({
    color = { 0.85, 0.97, 1, 0.85 }, width = 3,
    from = { target.x - 6, target.y - 12 }, to = target,
    surface = surface, time_to_live = METEOR_WARNING,
    dash_length = 0.6, gap_length = 0.4,
  })
  st.meteors[#st.meteors + 1] = { x = target.x, y = target.y, impact = game.tick + METEOR_WARNING,
                                  ids = { warn.id, ring.id, streak.id } }
end

local function impact(st, ctx, m)
  local surface = ctx.surface
  local pos = { x = m.x, y = m.y }
  surface.create_entity({ name = "big-explosion", position = pos })
  tunnel.burst(ctx.fx, 2, { 0.7, 0.92, 1 })    -- the tunnel flares with the blast
  local amount = meteor_damage(st.evo)
  local filter = { position = pos, radius = METEOR_RADIUS }
  if ctx.mode ~= "hull" then filter.type = { "character", "unit" } end
  for _, ent in pairs(surface.find_entities_filtered(filter)) do
    if ent.valid and ent.destructible and ent.health then
      ent.damage(amount, "enemy", PHASE)
    end
  end
  -- what's left of the shard: a Luminous Crystal on the deck
  if prototypes.item[SHARD_LOOT] then
    pcall(function() surface.spill_item_stack({ position = pos, stack = { name = SHARD_LOOT, count = 1 } }) end)
  end
end

---------------------------------------------------------------------------
-- Miasma
---------------------------------------------------------------------------

local function draw_puff(surface, x, y, r)
  local outer = rendering.draw_circle({
    color = { 0.45, 0.18, 0.75, 0.22 }, radius = r, filled = true, target = { x, y }, surface = surface,
  })
  local core = rendering.draw_circle({
    color = { 0.25, 0.08, 0.45, 0.26 }, radius = r * 0.55, filled = true, target = { x, y }, surface = surface,
  })
  return { outer.id, core.id }
end

local function spawn_miasma(st, ctx)
  local fx = ctx.fx
  local a = math.random() * 2 * math.pi
  local reach = tunnel.reach_at(fx, a)
  local out = ctx.mode == "hull" and 3 or 1
  local x, y = fx.centre.x + math.cos(a) * (reach + out), fx.centre.y + math.sin(a) * (reach + out)
  -- a raft: drift across it; a ship: push in towards its middle
  local aim = ctx.mode == "hull" and fx.centre or random_floor_point(fx)
  local dx, dy = aim.x - x, aim.y - y
  local len = math.max(0.01, math.sqrt(dx * dx + dy * dy))
  local cloud = { x = x, y = y, vx = dx / len * MIASMA_SPEED, vy = dy / len * MIASMA_SPEED,
                  wander = math.random() * 6.28, puffs = {} }
  for _ = 1, math.random(PUFFS[1], PUFFS[2]) do
    local ox, oy = (math.random() - 0.5) * PUFF_SPREAD * 2, (math.random() - 0.5) * PUFF_SPREAD * 2
    local r = PUFF_R[1] + math.random() * (PUFF_R[2] - PUFF_R[1])
    cloud.puffs[#cloud.puffs + 1] = {
      ox = ox, oy = oy, vx = 0, vy = 0, r = r, phase = math.random() * 6.28,
      ids = draw_puff(ctx.surface, x + ox, y + oy, r),
    }
  end
  st.miasma[#st.miasma + 1] = cloud
end

-- A wall on this spot? (Miasma slides along walls instead of passing them.)
local function walled(surface, x, y)
  local tx, ty = math.floor(x), math.floor(y)
  return surface.count_entities_filtered({ area = { { tx + 0.1, ty + 0.1 }, { tx + 0.9, ty + 0.9 } },
                                           type = { "wall", "gate" }, limit = 1 }) > 0
end

-- Move the cloud's middle, sliding along walls like a cursor along a wall:
-- try the full step, then only its x part, then only its y part.
-- Returns true if a wall got in the way.
local function slide(surface, c)
  local nx, ny = c.x + c.vx, c.y + c.vy
  if not walled(surface, nx, ny) then c.x, c.y = nx, ny; return false end
  if c.vx ~= 0 and not walled(surface, c.x + c.vx, c.y) then c.x = c.x + c.vx; return true end
  if c.vy ~= 0 and not walled(surface, c.x, c.y + c.vy) then c.y = c.y + c.vy; return true end
  return true                                     -- a corner: wait for the next lunge
end

-- Around a ship: approach, then crawl the walls. The crawl goes round the hull
-- (sideways to the direction of its middle), hugging inward so the slide keeps
-- it on the wall; on a straight wall that's a clean glide, at a corner the
-- inward push carries it round. Lunges alternate with rests, and clouds that
-- crowd each other turn apart, so they spread over the whole hull.
-- Which way the wall beside a cloud runs. Looks for wall tiles straight left,
-- right, up and down of it, and takes the side that best faces the ship's
-- middle. Returns the direction into the wall (nx, ny), or the direction to
-- the middle when there's no wall near. Ships are mostly boxes, so this keeps
-- the puffs flat against straight walls instead of tilting with the angle to
-- the middle.
local AXES = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
local function wall_normal(surface, c, ix, iy)
  for _, reach in pairs({ 0.8, 1.6 }) do
    local best, bx, by = -2, nil, nil
    for _, a in pairs(AXES) do
      local dot = a[1] * ix + a[2] * iy
      if dot > -0.2 and dot > best and walled(surface, c.x + a[1] * reach, c.y + a[2] * reach) then
        best, bx, by = dot, a[1], a[2]
      end
    end
    if bx then return bx, by end
  end
  return ix, iy
end

local function move_hull_cloud(st, ctx, c, tick)
  local fx = ctx.fx
  local dx, dy = fx.centre.x - c.x, fx.centre.y - c.y
  local len = math.max(0.01, math.sqrt(dx * dx + dy * dy))
  local ix, iy = dx / len, dy / len                       -- towards the middle
  if c.crawling then
    ix, iy = wall_normal(ctx.surface, c, ix, iy)          -- into the wall it's on
  end
  c.nx, c.ny = ix, iy
  c.ax, c.ay = -iy, ix                                    -- along the wall (for the puffs)
  if not c.crawling then
    c.vx, c.vy = ix * MIASMA_SPEED, iy * MIASMA_SPEED
    if slide(ctx.surface, c) or len < 1 then
      c.crawling = true
      c.dir = math.random() < 0.5 and 1 or -1
      c.rest_until = tick + math.random(REST[1], REST[2])
    end
    return
  end
  if tick < (c.rest_until or 0) then
    -- lingering: just a little wobble against the wall
    c.vx, c.vy = ix * HUG * 0.3 + (math.random() - 0.5) * 0.01, iy * HUG * 0.3 + (math.random() - 0.5) * 0.01
    slide(ctx.surface, c)
    return
  end
  if not c.lunge_until or tick >= c.lunge_until + 1 then
    -- a new lunge: maybe turn back, and turn away from a crowding neighbour
    if math.random() < TURN_CHANCE then c.dir = -c.dir end
    local tx, ty = -iy * c.dir, ix * c.dir
    for _, o in pairs(st.miasma) do
      if o ~= c and o.crawling then
        local ox, oy = o.x - c.x, o.y - c.y
        if ox * ox + oy * oy < SPREAD * SPREAD and ox * tx + oy * ty > 0 then c.dir = -c.dir; break end
      end
    end
    c.lunge_until = tick + math.random(LUNGE[1], LUNGE[2])
    if math.random() < GATHER_CHANCE then c.gather_until = tick + math.random(GATHER[1], GATHER[2]) end
  end
  if tick >= c.lunge_until then
    c.rest_until = tick + math.random(REST[1], REST[2])
    return
  end
  local tx, ty = -iy * c.dir, ix * c.dir                  -- round the hull
  for _, o in pairs(st.miasma) do                         -- don't crawl into another cloud
    if o ~= c and o.crawling then
      local ox, oy = o.x - c.x, o.y - c.y
      if ox * ox + oy * oy < SPREAD * SPREAD and ox * tx + oy * ty > 0 then
        c.dir = -c.dir; tx, ty = -tx, -ty
        break
      end
    end
  end
  c.vx, c.vy = tx * CRAWL_SPEED + ix * HUG, ty * CRAWL_SPEED + iy * HUG
  local before_x, before_y = c.x, c.y
  slide(ctx.surface, c)
  if math.abs(c.x - before_x) + math.abs(c.y - before_y) < CRAWL_SPEED * 0.2 then
    c.dir = -c.dir                                        -- wedged: try the other way
  end
  -- drifted off the wall (round a corner)? drop back into approach
  if not walled(ctx.surface, c.x + ix * 1.5, c.y + iy * 1.5) and not walled(ctx.surface, c.x + ix * 0.6, c.y + iy * 0.6) then
    c.crawling = false
  end
end

local function move_miasma(st, ctx, tick)
  local fx = ctx.fx
  for _, c in pairs(st.miasma) do
    c.wander = c.wander + (math.random() - 0.5) * 0.15
    local wx, wy = math.cos(c.wander) * 0.012, math.sin(c.wander) * 0.012
    if ctx.mode == "hull" then
      move_hull_cloud(st, ctx, c, tick)
    else
      c.x, c.y = c.x + c.vx + wx, c.y + c.vy + wy
      local ox, oy = c.x - fx.centre.x, c.y - fx.centre.y
      if ox * ox + oy * oy > (fx.reach_max + 2) ^ 2 then      -- bounce back over the raft
        c.vx, c.vy = -c.vx + (math.random() - 0.5) * 0.01, -c.vy + (math.random() - 0.5) * 0.01
      end
    end
    -- how strung out along the wall it is: fully, unless gathering (or not on a wall yet)
    local want = (c.crawling and tick >= (c.gather_until or 0)) and 1 or (c.crawling and GATHERED or 0)
    c.spread = (c.spread or 0) + (want - (c.spread or 0)) * 0.01
    local slot = 0
    for _, p in pairs(c.puffs) do slot = slot + 2 * p.r * PUFF_GAP end
    local at = -slot / 2
    -- the puffs drift on their own springs, merging and parting, round their
    -- place in the line (or the middle, when gathered)
    for i, p in ipairs(c.puffs) do
      local step = 2 * p.r * PUFF_GAP
      local along = (at + step / 2) * c.spread
      at = at + step
      local out = c.crawling and PUFF_OUT or 0             -- hug the outside face of the wall
      local gx, gy = (c.ax or 0) * along - (c.nx or 0) * out, (c.ay or 0) * along - (c.ny or 0) * out
      p.vx = (p.vx + (math.random() - 0.5) * 2 * PUFF_JITTER - (p.ox - gx) * PUFF_PULL) * PUFF_DAMP
      p.vy = (p.vy + (math.random() - 0.5) * 2 * PUFF_JITTER - (p.oy - gy) * PUFF_PULL) * PUFF_DAMP
      p.ox, p.oy = p.ox + p.vx, p.oy + p.vy
      local ex, ey = p.ox - gx, p.oy - gy
      local d = math.sqrt(ex * ex + ey * ey)
      if d > PUFF_SPREAD * 1.5 then p.ox, p.oy = gx + ex / d * PUFF_SPREAD * 1.5, gy + ey / d * PUFF_SPREAD * 1.5 end
      local breathe = 1 + 0.08 * math.sin(tick * 0.04 + p.phase)
      for k, id in pairs(p.ids) do
        local obj = rendering.get_object_by_id(id)
        if obj and obj.valid then
          obj.target = { c.x + p.ox, c.y + p.oy }
          obj.radius = p.r * breathe * (k == 1 and 1 or 0.55)
        end
      end
    end
  end
end

local function hurt_in_miasma(st, ctx)
  local seen = {}
  for _, c in pairs(st.miasma) do
    -- strung out along the wall it eats slower; gathered, at full strength
    local amount = miasma_damage(st.evo) * (SPREAD_RATE + (1 - SPREAD_RATE) * (1 - (c.spread or 0)))
    for _, p in pairs(c.puffs) do
      local filter = { position = { c.x + p.ox, c.y + p.oy }, radius = p.r }
      if ctx.mode ~= "hull" then filter.type = "character" end
      for _, ent in pairs(ctx.surface.find_entities_filtered(filter)) do
        local id = ent.valid and (ent.unit_number or ent)
        if ent.valid and not seen[id] and ent.destructible and ent.health and ent.force.name ~= "enemy" then
          seen[id] = true
          ent.damage(ent.type == "character" and amount or amount * BUILDING_SHARE, "enemy", PHASE)
        end
      end
    end
  end
end

---------------------------------------------------------------------------
-- Tick / clear
---------------------------------------------------------------------------

-- On a ship, an Echo whose stabilizer is gone (or that lost its orders) goes
-- for the nearest stabilizer left: they keep at it until the ship has none and
-- falls out of the interstice.
retarget = function(st, ctx)
  local stabs = {}
  for _, s in pairs(ctx.stabilizers or {}) do if s.valid then stabs[#stabs + 1] = s end end
  if #stabs == 0 then return end
  st.aim = st.aim or {}
  for _, u in pairs(st.units) do
    if u.valid then
      local aim = st.aim[u.unit_number]
      local c = u.commandable
      local ok, has = pcall(function() return c and c.has_command end)
      local idle = ok and c ~= nil and not has
      if c and (not (aim and aim.valid) or idle) then
        local best, bd
        for _, s in pairs(stabs) do
          local dx, dy = s.position.x - u.position.x, s.position.y - u.position.y
          local d = dx * dx + dy * dy
          if not bd or d < bd then best, bd = s, d end
        end
        pcall(function()
          c.set_command({ type = defines.command.attack, target = best, distraction = defines.distraction.none })
        end)
        st.aim[u.unit_number] = best
      end
    end
  end
end

function threats.tick(st, ctx, tick)
  if not (ctx.fx and ctx.surface and ctx.surface.valid) then return end
  if ctx.active ~= false and tick >= st.start + CALM_START then
    if not st.miasma_spawned then
      st.miasma_spawned = true
      for _ = 1, miasma_count(ctx.stabilizer_count or st.n or 1) do spawn_miasma(st, ctx) end
    end
    if tick >= st.next_wave then
      spawn_wave(st, ctx)
      st.next_wave = tick + wave_interval(st.evo)
    end
    if tick >= st.next_meteor then
      queue_meteor(st, ctx)
      st.next_meteor = tick + meteor_interval(st.evo, ctx.stabilizer_count or st.n or 1)
    end
  end
  for i = #st.meteors, 1, -1 do
    local m = st.meteors[i]
    if tick >= m.impact then
      impact(st, ctx, m)
      table.remove(st.meteors, i)
    end
  end
  if ctx.mode == "hull" and tick % RETARGET_EVERY == 0 then retarget(st, ctx) end
  move_miasma(st, ctx, tick)
  if tick % MIASMA_EVERY == 0 then hurt_in_miasma(st, ctx) end
  if tick % 300 == 0 then
    for i = #st.units, 1, -1 do if not st.units[i].valid then table.remove(st.units, i) end end
  end
end

-- Removes every threat: biters vanish back into the void, clouds and warnings go.
function threats.clear(st)
  if not st then return end
  for _, u in pairs(st.units or {}) do if u.valid then u.destroy() end end
  for _, m in pairs(st.meteors or {}) do
    for _, id in pairs(m.ids or { m.warn }) do destroy(id) end
  end
  for _, c in pairs(st.miasma or {}) do
    for _, p in pairs(c.puffs or {}) do for _, id in pairs(p.ids) do destroy(id) end end
    for _, id in pairs(c.ids or {}) do destroy(id) end
  end
  st.units, st.meteors, st.miasma = {}, {}, {}
end

return threats
