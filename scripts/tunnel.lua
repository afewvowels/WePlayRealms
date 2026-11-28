-- The interstice tunnel: the visuals of a crossing, shared by travellers on
-- foot (scripts/transit.lua) and phase vessels (scripts/vessels.lua).
--
-- Give it a floor (the tiles that cross: a raft of shadow dirt or a ship's hull)
-- and it draws the rest around it:
--   * the baked backdrop, locked to each viewer's screen (one per viewer)
--   * glow bands travelling down the tube (per viewer, they follow its bends)
--   * Luminous shards tumbling down the tube with them, out near its walls
--   * white streaks and rings racing outward from the floor
--   * a bow shock streaming off the floor's rim, and aurora curtains rising from it
--   * the floor itself redrawn as sprites, so the tunnel passes beneath it
--
--   local fx = tunnel.open({ surface = s, tiles = { {x=, y=}, ... }, floor = "dirt" | "hull" })
--   tunnel.tick(fx, viewers, tick)    -- every tick; viewers = list of LuaPlayer
--   tunnel.burst(fx, n, colour)       -- a flare of glow bands (meteor hits...)
--   tunnel.close(fx)                  -- remove everything
--
-- fx.centre, fx.rim, fx.reach_max and tunnel.reach_at(fx, angle) describe the
-- floor's shape, for whatever else happens on it (threats).
--
-- Layering, bottom to top (all above the real tiles, which can't be drawn under):
--   backdrop (ground-patch) < streaks, rings, bow shock, glow (ground-patch-higher)
--   < floor sprites < characters, buildings, aurora (object)
-- A raft's dirt sits on lower-object layers (nothing stands on it but people
-- and biters); a ship's hull sits on ground-patch-higher2, so belts, pipes and
-- floor-level buildings aboard still draw over it.

local tunnel = {}

local TUBE = require("scripts.tube_shape")

---------------------------------------------------------------------------
-- Tuning
---------------------------------------------------------------------------

local TRAIL = 30                 -- tiles past the floor's edge where streaks and rings fade out
local RING_EVERY = 18            -- ticks between new white rings
local STREAKS_EVERY = 2          -- ticks between batches of streaks
local STREAKS_PER_BATCH = 3
local AURORA_EVERY = 3           -- ticks between flicker updates
local AURORA_MAX = 90            -- curtains at most (big ships thin them out)
local SHOCK_EVERY = 2
local SHOCK_PER_RIM = 1 / 25     -- bow-shock streamers per batch, per rim tile (at least 3)
local SHOCK_LIFE = 26
local SHOCK_SPEED = 0.085
local SEGMENTS = 12              -- directions in the floor's reach profile

local BACK_LAYER = "ground-patch"
local LINE_LAYER = "ground-patch-higher"
local FLOORS = {
  dirt = { layer = "lower-object", edge_layer = "lower-object-above-shadow", edges = true },
  hull = { layer = "ground-patch-higher2", edges = false },
}
local EDGE_VARIANTS = 3
local HULL_VARIANTS = 4

local RING_SPRITE_R = 3.90625
local STREAK_SPRITE_LEN = 2

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

local function key(x, y) return x .. "," .. y end

local function destroy(id)
  local obj = id and rendering.get_object_by_id(id)
  if obj and obj.valid then obj.destroy() end
end

local function hsv(h, alpha, sat)
  sat = sat or 0.6
  h = (h % 1) * 6
  local i = math.floor(h)
  local f = h - i
  local q, t = 1 - f, f
  local r, g, b
  if i == 0 then r, g, b = 1, t, 0
  elseif i == 1 then r, g, b = q, 1, 0
  elseif i == 2 then r, g, b = 0, 1, t
  elseif i == 3 then r, g, b = 0, q, 1
  elseif i == 4 then r, g, b = t, 0, 1
  else r, g, b = 1, 0, q end
  return { 1 - sat + sat * r, 1 - sat + sat * g, 1 - sat + sat * b, alpha }
end
tunnel.hsv = hsv

local function rainbow(t, alpha) return hsv(t / 400, alpha) end

local function smoothstep(t) t = math.max(0, math.min(1, t)); return t * t * (3 - 2 * t) end

---------------------------------------------------------------------------
-- The floor's shape
---------------------------------------------------------------------------

-- Floor tiles that touch the outside, with the outward direction (nx, ny).
local function rim_of(tiles, set)
  local rim = {}
  for _, t in pairs(tiles) do
    local x, y = t.x, t.y
    local e, w, s, n = set[key(x + 1, y)], set[key(x - 1, y)], set[key(x, y + 1)], set[key(x, y - 1)]
    if not (e and w and s and n) then
      local nx = (e and 0 or 1) - (w and 0 or 1)
      local ny = (s and 0 or 1) - (n and 0 or 1)
      if nx == 0 and ny == 0 then nx, ny = nil, nil end   -- open on opposite sides: radial
      rim[#rim + 1] = { x = x + 0.5, y = y + 0.5, nx = nx, ny = ny }
    end
  end
  return rim
end

-- The rim tiles on the floor's outside edge (not round holes inside it, like a
-- ring ship's hollow middle): the ones touching the void that reaches the edge
-- of the floor's bounding box.
local function outer_rim_of(rim, set, x0, y0, x1, y1)
  local bx0, by0, bx1, by1 = x0 - 1, y0 - 1, x1 + 1, y1 + 1
  local outside, queue, head = {}, {}, 1
  local function seed(x, y)
    local k = key(x, y)
    if not set[k] and not outside[k] then outside[k] = true; queue[#queue + 1] = { x, y } end
  end
  for x = bx0, bx1 do seed(x, by0); seed(x, by1) end
  for y = by0, by1 do seed(bx0, y); seed(bx1, y) end
  while queue[head] do
    local x, y = queue[head][1], queue[head][2]
    head = head + 1
    for _, d in pairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
      local nx, ny = x + d[1], y + d[2]
      if nx >= bx0 and nx <= bx1 and ny >= by0 and ny <= by1 then seed(nx, ny) end
    end
  end
  local out = {}
  for _, r in pairs(rim) do
    local tx, ty = math.floor(r.x), math.floor(r.y)
    if outside[key(tx + 1, ty)] or outside[key(tx - 1, ty)] or outside[key(tx, ty + 1)] or outside[key(tx, ty - 1)] then
      out[#out + 1] = r
    end
  end
  return out
end

-- How far the floor reaches from its centre in each direction, so streaks
-- start at its edge instead of on a circle around it. 0 = east, clockwise.
local function reach_profile(tiles, centre)
  local step = 2 * math.pi / SEGMENTS
  local prof = {}
  for k = 1, SEGMENTS do prof[k] = 0.5 end
  for _, t in pairs(tiles) do
    for _, c in pairs({ { 0, 0 }, { 1, 0 }, { 0, 1 }, { 1, 1 } }) do
      local dx, dy = t.x + c[1] - centre.x, t.y + c[2] - centre.y
      local k = math.floor((math.atan2(dy, dx) % (2 * math.pi)) / step) % SEGMENTS + 1
      prof[k] = math.max(prof[k], math.sqrt(dx * dx + dy * dy))
    end
  end
  local out = {}
  for k = 1, SEGMENTS do
    out[k] = math.max(prof[k], prof[(k - 2) % SEGMENTS + 1], prof[k % SEGMENTS + 1]) + 0.4
  end
  return out
end

function tunnel.reach_at(fx, angle)
  local prof = fx.profile
  if not prof then return fx.reach_max or 8 end
  local step = 2 * math.pi / #prof
  return prof[math.floor((angle % (2 * math.pi)) / step) % #prof + 1]
end

---------------------------------------------------------------------------
-- The floor, redrawn over the tunnel
---------------------------------------------------------------------------

local function draw_floor(fx, set)
  local style = FLOORS[fx.floor] or FLOORS.dirt
  local corners = {}
  for _, t in pairs(fx.tiles) do
    local sprite = fx.floor == "hull"
      and ("wpr-hull-panel-" .. ((t.x * 7 + t.y * 13) % HULL_VARIANTS))
      or ("wpr-isle-dirt-" .. (t.x % 8) .. "-" .. (t.y % 8))
    local obj = rendering.draw_sprite({ sprite = sprite, target = { t.x + 0.5, t.y + 0.5 },
                                        surface = fx.surface, render_layer = style.layer })
    fx.floor_ids[#fx.floor_ids + 1] = obj.id
    if style.edges then
      for dx = 0, 1 do for dy = 0, 1 do corners[key(t.x + dx, t.y + dy)] = { t.x + dx, t.y + dy } end end
    end
  end
  -- dual-grid edge pieces (lip and cliff) on every corner touching the void
  for _, c in pairs(corners) do
    local x, y = c[1], c[2]
    local bits = (set[key(x - 1, y - 1)] and 1 or 0) + (set[key(x, y - 1)] and 2 or 0)
               + (set[key(x - 1, y)] and 4 or 0) + (set[key(x, y)] and 8 or 0)
    if bits ~= 15 then
      local obj = rendering.draw_sprite({
        sprite = "wpr-isle-edge-" .. bits .. "-" .. ((x * 7 + y * 13) % EDGE_VARIANTS),
        target = { x, y + 0.5 }, surface = fx.surface, render_layer = style.edge_layer,
      })
      fx.floor_ids[#fx.floor_ids + 1] = obj.id
    end
  end
end

local function build_aurora(fx)
  local stride = math.max(3, math.ceil(#fx.rim / AURORA_MAX))
  for i, p in ipairs(fx.rim) do
    if i % stride == 0 then
      local h = 0.55 + math.random() * 0.5
      local obj = rendering.draw_sprite({
        sprite = "wpr-aurora",
        target = { p.x + (math.random() - 0.5) * 0.3, p.y + 0.3 },
        surface = fx.surface,
        x_scale = 0.9 + math.random() * 0.6, y_scale = h,
        tint = rainbow(game.tick + i * 6, 0.6),
        render_layer = "object",
      })
      fx.aurora[#fx.aurora + 1] = { id = obj.id, phase = math.random() * 6.28, h = h, i = i }
    end
  end
end

---------------------------------------------------------------------------
-- Per viewer: the backdrop and its glow bands
---------------------------------------------------------------------------

-- The backdrop is a looping animation rendered in Blender (from the graphics
-- mod), locked to the viewer's screen: it follows their character and is
-- rescaled against their zoom every tick so it always just covers the screen.
local BACKDROP_W, BACKDROP_H = 960, 540
local BACKDROP_COVER = 1.02
local CLIP_FRAMES, CLIP_SPEED = 45, 0.5
local CLIP_TICKS = CLIP_FRAMES / CLIP_SPEED

-- Clip chaining: straight for a while, ease into a turn, hold it, ease out.
-- Every clip ends where the next begins, so switching on a boundary is seamless.
local HOLD_STRAIGHT = { 4, 8 }
local HOLD_TURN = { 2, 5 }

local function next_clip(seq)
  if seq.left > 0 then seq.left = seq.left - 1; return seq.clip end
  local c = seq.clip
  if c == "straight" then
    seq.side = math.random() < 0.5 and "left" or "right"
    seq.clip = "to_" .. seq.side
  elseif c == "to_left" or c == "to_right" then
    seq.clip = seq.side; seq.left = math.random(HOLD_TURN[1], HOLD_TURN[2]) - 1
  elseif c == "left" or c == "right" then
    seq.clip = "from_" .. seq.side
  else
    seq.clip = "straight"; seq.left = math.random(HOLD_STRAIGHT[1], HOLD_STRAIGHT[2]) - 1
  end
  return seq.clip
end

local function open_view(fx, player)
  local tick = game.tick
  local view = {
    seq = { clip = "straight", left = math.random(0, HOLD_STRAIGHT[2] - 1), clip_end = tick + CLIP_TICKS },
    flip = math.random(0, 1) * 0.5,          -- half the crossings run upside down
    glow = {},
  }
  view.backdrop = rendering.draw_animation({
    animation = "wpr-tunnel-straight",
    orientation = view.flip,
    animation_offset = (CLIP_FRAMES - (tick * CLIP_SPEED) % CLIP_FRAMES) % CLIP_FRAMES,
    target = (player.character and player.character.valid) and player.character or fx.centre,
    surface = fx.surface, players = { player },
    render_layer = BACK_LAYER,
  }).id
  fx.views[player.index] = view
  return view
end

local function close_view(view)
  destroy(view.backdrop)
  for _, g in pairs(view.glow or {}) do destroy(g.id) end
  for _, sh in pairs(view.shards or {}) do destroy(sh.id); destroy(sh.glow) end
end

local function update_backdrop(view, player)
  local obj = rendering.get_object_by_id(view.backdrop)
  if not (obj and obj.valid) then return end
  local res = player.display_resolution
  local zoom = (storage.split and storage.split[player.index] and storage.split[player.index].zoom) or 1
  local sc = math.max(res.width / BACKDROP_W, res.height / BACKDROP_H) * BACKDROP_COVER / zoom
  if obj.x_scale ~= sc then obj.x_scale = sc; obj.y_scale = sc end
  view.sc = sc
  local seq = view.seq
  if game.tick >= seq.clip_end then
    obj.animation = "wpr-tunnel-" .. next_clip(seq)
    seq.clip_end = seq.clip_end + CLIP_TICKS
  end
end

-- Glow bands: soft rings travelling down the baked tube at the rainbow's own
-- speed and following its bends. Where the tube is on screen comes from
-- Blender (tube_shape.lua: per clip, per frame, 24 depth slices).
local GLOW_RING_R = 100 / 256 * 4
local GLOW_CALM = { 100, 170 }
local GLOW_BRIGHT = 0.75
local GLOW_SPEED = { 2, 3 }
local GLOW_SPIN = 0.004
local GLOW_ZONE = 0.75

local LN_RATIO = math.log(TUBE.flow.ratio)
local function along_of(depth) return math.log(depth + TUBE.flow.near) * TUBE.flow.period / LN_RATIO end
local function depth_of(along) return math.exp(along * LN_RATIO / TUBE.flow.period) - TUBE.flow.near end
local D0, DN = TUBE.depths[1], TUBE.depths[#TUBE.depths]
local ALONG_FAR, ALONG_NEAR = along_of(DN), along_of(D0 * 1.4)
local ALONG_START = ALONG_NEAR + GLOW_ZONE * (ALONG_FAR - ALONG_NEAR)
local FLOW_PER_TICK = TUBE.flow.cycles * TUBE.flow.period / (TUBE.clip_seconds * 60)
local LN_SPAN = math.log(DN / D0) / (#TUBE.depths - 1)

local function tube_ring(clip, frame, depth)
  local f = TUBE.data[clip] and TUBE.data[clip][frame + 1]
  if not f then return nil end
  local k = math.log(math.max(depth, D0) / D0) / LN_SPAN
  local i = math.min(math.floor(k), #TUBE.depths - 2)
  local t = math.min(1, k - i)
  local a, b = i * 4, (i + 1) * 4
  local function lerp(n) return f[a + n] + (f[b + n] - f[a + n]) * t end
  return lerp(1), lerp(2), lerp(3), lerp(4)
end

-- Where the tube is on this viewer's screen right now: the clip, its frame,
-- the screen's centre in the world, the frame's size in tiles and its flip.
local function view_geometry(fx, view, player, tick)
  local seq = view.seq
  local frame = math.floor((tick - (seq.clip_end - CLIP_TICKS)) * CLIP_SPEED)
  frame = math.max(0, math.min(TUBE.frames - 1, frame))
  local ch = player.character
  local anchor = (ch and ch.valid) and ch.position or fx.centre
  return seq, frame, anchor, BACKDROP_W * view.sc / 32, BACKDROP_H * view.sc / 32, view.flip ~= 0 and -1 or 1
end

local function spawn_glow(fx, view, player, colour)
  local c = colour
  if not c then
    local h = hsv(math.random(), 1, 0.22)
    c = { h[1], h[2], h[3] }
  end
  local obj = rendering.draw_sprite({
    sprite = "wpr-tunnel-glow-ring-" .. math.random(0, 3), target = fx.centre, surface = fx.surface,
    players = { player }, render_layer = LINE_LAYER, x_scale = 0.01, y_scale = 0.01,
    orientation = math.random(), tint = { 0, 0, 0, 0 }, visible = false,
  })
  view.glow[#view.glow + 1] = {
    id = obj.id, along = ALONG_START, c = c,
    speed = GLOW_SPEED[1] + math.random() * (GLOW_SPEED[2] - GLOW_SPEED[1]),
    bright = 0.6 + 0.4 * math.random(),
    spin = (math.random() - 0.5) * 2 * GLOW_SPIN,
  }
end

local function update_glow(fx, view, player, tick)
  if not view.sc then return end
  view.glow_next = view.glow_next or tick + math.random(GLOW_CALM[1], GLOW_CALM[2])
  if tick >= view.glow_next then
    spawn_glow(fx, view, player)
    view.glow_next = tick + math.random(GLOW_CALM[1], GLOW_CALM[2])
  end
  local q = view.queue
  if q then
    for i = #q, 1, -1 do
      if tick >= q[i].at then spawn_glow(fx, view, player, q[i].c); table.remove(q, i) end
    end
  end
  if #view.glow == 0 then return end

  local seq, frame, anchor, w_tiles, h_tiles, flip = view_geometry(fx, view, player, tick)

  for i = #view.glow, 1, -1 do
    local g = view.glow[i]
    local obj = rendering.get_object_by_id(g.id)
    g.along = g.along - FLOW_PER_TICK * g.speed
    if g.along < ALONG_NEAR or not (obj and obj.valid) then
      if obj and obj.valid then obj.destroy() end
      table.remove(view.glow, i)
    else
      local cx, cy, hw, hh = tube_ring(seq.clip, frame, depth_of(g.along))
      if cx then
        obj.target = { anchor.x + flip * (cx - 0.5) * w_tiles, anchor.y + flip * (cy - 0.5) * h_tiles }
        obj.x_scale = hw * w_tiles / GLOW_RING_R
        obj.y_scale = hh * h_tiles / GLOW_RING_R
        local t = (g.along - ALONG_NEAR) / (ALONG_START - ALONG_NEAR)
        local a = GLOW_BRIGHT * g.bright * smoothstep((1 - t) / 0.3) * smoothstep(t / 0.3)
        obj.orientation = (obj.orientation + g.spin) % 1
        obj.color = { g.c[1] * a, g.c[2] * a, g.c[3] * a, a }
        obj.visible = true
      end
    end
  end
end

-- Luminous shards: crystal urchins and geodes tumbling down the tube with the
-- flow, out towards its walls (around the floor, not through it). Each sits at
-- an angle round the tube and a share of its radius, and grows as it rushes
-- past, like the glow bands.
local SHARD_VARIANTS = 6
local SHARD_EVERY = { 20, 55 }          -- ticks between new shards
local SHARD_SPEED = { 1.2, 2.0 }        -- times the flow's speed
local SHARD_SIZE = 0.035                -- shard size vs the tube's radius there
local SHARD_MAX = 2.2                   -- tiles: the largest a shard gets before it's gone
local SHARD_RING = { 0.55, 0.95 }       -- share of the tube's radius: away from the middle
local SHARD_SPRITE = 1.5                -- tiles across a shard frame at scale 1

local function spawn_shard(fx, view, player)
  local v = math.random(0, SHARD_VARIANTS - 1)
  local offset = math.random(0, 31)
  local orient = math.random()
  local common = {
    target = fx.centre, surface = fx.surface, players = { player }, render_layer = LINE_LAYER,
    x_scale = 0.01, y_scale = 0.01, orientation = orient, animation_offset = offset,
    animation_speed = 0.6 + math.random() * 0.8, visible = false,
  }
  common.animation = "wpr-shard-" .. v
  local body = rendering.draw_animation(common)
  common.animation = "wpr-shard-" .. v .. "-glow"
  local glow = rendering.draw_animation(common)
  view.shards = view.shards or {}
  view.shards[#view.shards + 1] = {
    id = body.id, glow = glow.id, along = ALONG_START,
    speed = SHARD_SPEED[1] + math.random() * (SHARD_SPEED[2] - SHARD_SPEED[1]),
    angle = math.random() * 2 * math.pi,
    k = SHARD_RING[1] + math.random() * (SHARD_RING[2] - SHARD_RING[1]),
    spin = (math.random() - 0.5) * 0.004,
  }
end

local function update_shards(fx, view, player, tick)
  if not view.sc then return end
  view.shard_next = view.shard_next or tick + math.random(SHARD_EVERY[1], SHARD_EVERY[2])
  if tick >= view.shard_next then
    spawn_shard(fx, view, player)
    view.shard_next = tick + math.random(SHARD_EVERY[1], SHARD_EVERY[2])
  end
  if not view.shards or #view.shards == 0 then return end
  local seq, frame, anchor, w_tiles, h_tiles, flip = view_geometry(fx, view, player, tick)
  for i = #view.shards, 1, -1 do
    local sh = view.shards[i]
    local body = rendering.get_object_by_id(sh.id)
    local glow = rendering.get_object_by_id(sh.glow)
    sh.along = sh.along - FLOW_PER_TICK * sh.speed
    local cx, cy, hw, hh
    if sh.along >= ALONG_NEAR then cx, cy, hw, hh = tube_ring(seq.clip, frame, depth_of(sh.along)) end
    local size = hw and math.min(SHARD_MAX, SHARD_SIZE * hw * w_tiles)
    if not cx or size >= SHARD_MAX or not (body and body.valid) then
      destroy(sh.id); destroy(sh.glow)
      table.remove(view.shards, i)
    else
      local px = cx + math.cos(sh.angle) * hw * sh.k
      local py = cy + math.sin(sh.angle) * hh * sh.k
      local pos = { anchor.x + flip * (px - 0.5) * w_tiles, anchor.y + flip * (py - 0.5) * h_tiles }
      local sc = size / SHARD_SPRITE
      -- fade in from the deep end, out as it grows past
      local t = (sh.along - ALONG_NEAR) / (ALONG_START - ALONG_NEAR)
      local a = smoothstep(t / 0.25) * smoothstep((SHARD_MAX - size) / (SHARD_MAX * 0.3))
      sh.angle = sh.angle + sh.spin
      for _, obj in pairs({ body, glow }) do
        if obj and obj.valid then
          obj.target = pos
          obj.x_scale = sc; obj.y_scale = sc
          obj.color = { a, a, a, a }
          obj.visible = true
        end
      end
    end
  end
end

-- Keep one view per viewer: open for newcomers, close for anyone gone.
local function sync_views(fx, viewers)
  local here = {}
  for _, p in pairs(viewers) do
    if p.valid then
      here[p.index] = p
      if not fx.views[p.index] then open_view(fx, p) end
    end
  end
  for index, view in pairs(fx.views) do
    if not here[index] then close_view(view); fx.views[index] = nil end
  end
  return here
end

---------------------------------------------------------------------------
-- Shared: streaks, rings, bow shock, aurora
---------------------------------------------------------------------------

local function grow(list, step, max_r, on_update)
  for i = #list, 1, -1 do
    local e = list[i]
    local obj = rendering.get_object_by_id(e.id)
    e.r = step(e)
    if not (obj and obj.valid) or e.r > max_r then
      if obj and obj.valid then obj.destroy() end
      table.remove(list, i)
    else
      on_update(obj, e)
    end
  end
end

local function spawn_streaks(fx)
  for _ = 1, STREAKS_PER_BATCH do
    local a = math.random() * 2 * math.pi
    local r = tunnel.reach_at(fx, a) * (0.4 + math.random() * 0.7)   -- some emerge from under the floor
    local obj = rendering.draw_sprite({
      sprite = "wpr-tunnel-streak",
      orientation = (a / (2 * math.pi) + 0.25) % 1,
      x_scale = 0.6 + math.random() * 0.8, y_scale = 0.2,
      tint = { 0.5, 0.5, 0.5, 0.5 },
      target = fx.centre, surface = fx.surface, render_layer = LINE_LAYER,
    })
    fx.streaks[#fx.streaks + 1] = { id = obj.id, a = a, r = r, v = 0.08 + math.random() * 0.08 }
  end
end

local function spawn_ring(fx)
  local r = 1
  local obj = rendering.draw_sprite({
    sprite = "wpr-tunnel-ring", x_scale = r / RING_SPRITE_R, y_scale = r / RING_SPRITE_R,
    tint = { 0.45, 0.45, 0.45, 0.45 },
    target = fx.centre, surface = fx.surface, render_layer = LINE_LAYER,
  })
  fx.rings[#fx.rings + 1] = { id = obj.id, r = r }
end

local function spawn_shock(fx, tick)
  local rim = fx.rim
  if #rim == 0 then return end
  for _ = 1, math.max(3, math.floor(#rim * SHOCK_PER_RIM)) do
    local p = rim[math.random(#rim)]
    local nx, ny = p.nx, p.ny
    if not nx then nx, ny = p.x - fx.centre.x, p.y - fx.centre.y end
    local len = math.sqrt(nx * nx + ny * ny)
    if len > 0 then
      nx, ny = nx / len, ny / len
      local x, y = p.x - nx * 0.2, p.y - ny * 0.2
      local hue = tick / 400 + math.random() * 0.15
      local obj = rendering.draw_sprite({
        sprite = "wpr-shock", target = { x, y },
        orientation = (math.atan2(nx, -ny) / (2 * math.pi)) % 1,
        x_scale = 0.7 + math.random() * 0.6, y_scale = 0.4,
        tint = hsv(hue, 0), surface = fx.surface, render_layer = LINE_LAYER,
      })
      fx.shock[#fx.shock + 1] = { id = obj.id, x = x, y = y, nx = nx, ny = ny, age = 0,
                                  hue = hue, grow = 0.9 + math.random() * 0.8 }
    end
  end
end

local function animate_shock(fx)
  for i = #fx.shock, 1, -1 do
    local s = fx.shock[i]
    local obj = rendering.get_object_by_id(s.id)
    s.age = s.age + 1
    if not (obj and obj.valid) or s.age >= SHOCK_LIFE then
      if obj and obj.valid then obj.destroy() end
      table.remove(fx.shock, i)
    else
      local k = s.age / SHOCK_LIFE
      s.x, s.y = s.x + s.nx * SHOCK_SPEED, s.y + s.ny * SHOCK_SPEED
      obj.target = { s.x, s.y }
      obj.y_scale = 0.4 + s.grow * k
      obj.color = hsv(s.hue + k * 0.1, 0.85 * math.sin(math.pi * k))
    end
  end
end

local function animate_aurora(fx, tick)
  for _, c in pairs(fx.aurora) do
    local obj = rendering.get_object_by_id(c.id)
    if obj and obj.valid then
      local flicker = 0.45 + 0.35 * math.sin(tick * 0.08 + c.phase) + 0.15 * math.sin(tick * 0.23 + c.phase * 2)
      obj.color = rainbow(tick + c.i * 6, math.max(0.1, math.min(0.85, flicker)))
      obj.y_scale = c.h * (0.85 + 0.25 * math.sin(tick * 0.05 + c.phase))
    end
  end
end

---------------------------------------------------------------------------
-- Open / tick / burst / close
---------------------------------------------------------------------------

function tunnel.open(args)
  local tiles = {}
  local set = {}
  local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
  for _, t in pairs(args.tiles) do
    local x, y = t.x or t[1], t.y or t[2]
    tiles[#tiles + 1] = { x = x, y = y }
    set[key(x, y)] = true
    x0, y0, x1, y1 = math.min(x0, x), math.min(y0, y), math.max(x1, x), math.max(y1, y)
  end
  local centre = args.centre or { x = (x0 + x1 + 1) / 2, y = (y0 + y1 + 1) / 2 }
  local fx = {
    v = 2, surface = args.surface, floor = args.floor or "dirt",
    tiles = tiles, set = set, centre = centre,
    box = { x0 = x0, y0 = y0, x1 = x1, y1 = y1 },
    views = {}, floor_ids = {}, streaks = {}, rings = {}, shock = {}, aurora = {},
  }
  fx.rim = rim_of(tiles, set)
  fx.outer_rim = outer_rim_of(fx.rim, set, x0, y0, x1, y1)
  fx.profile = reach_profile(tiles, centre)
  fx.reach_max = 0
  for _, r in pairs(fx.profile) do fx.reach_max = math.max(fx.reach_max, r) end
  draw_floor(fx, set)
  build_aurora(fx)
  return fx
end

function tunnel.tick(fx, viewers, tick)
  if not (fx.surface and fx.surface.valid) then return end
  local cx, cy = fx.centre.x, fx.centre.y
  local trail = fx.reach_max + TRAIL

  grow(fx.streaks, function(e) e.v = e.v * 1.045; return e.r + e.v end, trail,
    function(obj, e)
      local len = 0.4 + e.r * 0.18
      local mid = e.r + len / 2
      obj.target = { cx + math.cos(e.a) * mid, cy + math.sin(e.a) * mid }
      obj.y_scale = len / STREAK_SPRITE_LEN
      local al = math.min(0.8, 0.2 + e.r / trail)
      obj.color = { al, al, al, al }
    end)
  grow(fx.rings, function(e) return e.r * 1.035 + 0.04 end, trail,
    function(obj, e)
      obj.x_scale = e.r / RING_SPRITE_R; obj.y_scale = e.r / RING_SPRITE_R
      local al = 0.5 * (1 - e.r / trail)
      obj.color = { al, al, al, al }
    end)
  if tick % STREAKS_EVERY == 0 then spawn_streaks(fx) end
  if tick % RING_EVERY == 0 then spawn_ring(fx) end
  if tick % SHOCK_EVERY == 0 then spawn_shock(fx, tick) end
  animate_shock(fx)
  if tick % AURORA_EVERY == 0 then animate_aurora(fx, tick) end

  for index, p in pairs(sync_views(fx, viewers)) do
    local view = fx.views[index]
    update_backdrop(view, p)
    update_glow(fx, view, p, tick)
    update_shards(fx, view, p, tick)
  end
end

-- A flare: n glow bands for every viewer, a few ticks apart.
function tunnel.burst(fx, n, colour)
  if not fx then return end
  for _, view in pairs(fx.views) do
    view.queue = view.queue or {}
    for k = 1, n do view.queue[#view.queue + 1] = { at = game.tick + (k - 1) * 8, c = colour } end
  end
end

-- Removes everything. Also clears tunnels drawn by older versions (any list of
-- { id = ... } entries).
function tunnel.close(fx)
  if not fx then return end
  for _, view in pairs(fx.views or {}) do close_view(view) end
  for _, id in pairs(fx.floor_ids or {}) do destroy(id) end
  for k, list in pairs(fx) do
    if type(list) == "table" and k ~= "views" and k ~= "floor_ids" and k ~= "tiles" and k ~= "rim" and k ~= "outer_rim"
       and k ~= "set" and k ~= "box" then
      for _, e in pairs(list) do
        if type(e) == "table" then
          destroy(e.id)
          for _, seg in pairs(e.segs or {}) do destroy(seg.id) end
        end
      end
    end
  end
end

return tunnel
