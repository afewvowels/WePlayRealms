-- Ether clouds and Umbral Condensers.
--
-- Clouds: a cloud patch (invisible infinite resource tiles, placed by
-- cells.lua like an ore patch) is covered by overlapping cloud puffs. Now and then a cloud flashes with
-- lightning inside: the idle loop hides and the flash loop plays once, both
-- starting and ending on the same frame of the churn so the swap is seamless.
-- Clouds flash far more often while their cell storms.
--
-- Condensers: assembling machines with a fixed recipe (Duskglass from
-- nothing), so their output waits in their own slot for inserters. This file
-- only lets one stand on a cloud patch, runs it at the yield of the tiles it
-- covers (average over its footprint, so half on the patch runs at half pace),
-- wears those tiles down as it works, and triples its output while its cell
-- storms (productivity), unless the cell is held calm by a braced anchor pair.

local events = require("scripts.events")
local realms = require("scripts.realms")
local cells = require("scripts.cells")

local ether = {}

local CLOUD = "wpr-ether-cloud"
local CONDENSER = "wpr-umbral-condenser"
local IDLE, FLASH = "wpr-ether-cloud-idle", "wpr-ether-cloud-flash"
local IDLE_FRAMES, FLASH_FRAMES = 32, 24
local IDLE_SPEED = 0.12            -- frames per tick (a loop of about 4.4 s)
local FLASH_SPEED = 0.3            -- frames per tick (the flash runs 1.3 s)
local SCALE = { 0.75, 1.25 }       -- each puff drawn between 75% and 125% size
local MIRROR = 0.5                 -- share of puffs drawn mirrored left to right
local FLASH_CHANCE = 0.02          -- per cloud, per second, in calm weather
local STORM_FLASH = 8              -- that many times more often while storming
local LAYER = "air-object"           -- above the condensers: they stand inside the mist
local MIST = 0.7                     -- cloud opacity, so the condenser shows through

local NORMAL = 100000              -- a tile's 100% yield (prototype)
local MINIMUM = 30000              -- and its floor
local DEPLETE = 10                 -- amount taken per Duskglass made (shared over the tiles under it)
local MIN_SPEED = -0.8             -- Factorio's floor for a speed effect
local STORM_PRODUCTIVITY = 2       -- x3 output while storming

local function data()
  storage.ether = storage.ether or { clouds = {}, condensers = {}, pending = {}, flashing = {} }
  local d = storage.ether
  d.pending = d.pending or {}
  d.flashing = d.flashing or {}
  return d
end

local function key(surface, p) return surface.index .. ":" .. p.x .. "," .. p.y end

local function storming(surface, position)
  if not cells.is_storming then return false end
  local seed = cells.at(surface, position)
  local world = realms.world_of(surface)
  if not (seed and world) then return false end
  if not cells.is_storming(world, seed.id) then return false end
  if cells.cell_braced and cells.cell_braced(world, seed.id) then return false end
  return true
end

---------------------------------------------------------------------------
-- Clouds
---------------------------------------------------------------------------

local function draw_cloud(rec)
  if not rec.scale then
    rec.scale = SCALE[1] + math.random() * (SCALE[2] - SCALE[1])
    rec.flip = math.random() < MIRROR
  end
  local obj = rendering.draw_animation({
    animation = IDLE, target = rec.position, surface = rec.surface, render_layer = LAYER,
    animation_speed = IDLE_SPEED, animation_offset = math.random(0, IDLE_FRAMES - 1),
    x_scale = rec.scale * (rec.flip and -1 or 1), y_scale = rec.scale, tint = { MIST, MIST, MIST, MIST },
  })
  rec.idle = obj.id
end

function ether.add_puff(surface, position)
  local d = data()
  local k = key(surface, position)
  local rec = d.clouds[k]
  if rec and rec.surface and rec.surface.valid then return end
  rec = { surface = surface, position = { x = position.x, y = position.y } }
  d.clouds[k] = rec
  draw_cloud(rec)
end
cells.on_cloud_puff = ether.add_puff

-- Is the cloud patch still under this puff?
local function puff_alive(rec)
  if not (rec.surface and rec.surface.valid) then return false end
  return rec.surface.count_entities_filtered({ name = CLOUD, position = rec.position, radius = 4, limit = 1 }) > 0
end

local function obj(id) return id and rendering.get_object_by_id(id) end

local function drop_cloud(k, rec)
  for _, id in pairs({ rec.idle, rec.flash }) do
    local o = obj(id)
    if o and o.valid then o.destroy() end
  end
  local d = data()
  d.clouds[k], d.pending[k], d.flashing[k] = nil, nil, nil
end

-- Ticks until the idle loop is back at frame 0 (so the flash starts seamlessly).
local function to_loop_start(o, tick)
  local f = (tick * IDLE_SPEED + (o.animation_offset or 0)) % IDLE_FRAMES
  return math.ceil((IDLE_FRAMES - f) / IDLE_SPEED) % math.ceil(IDLE_FRAMES / IDLE_SPEED)
end

local function start_flash(k, rec, tick)
  local idle = obj(rec.idle)
  if not (idle and idle.valid) then return end
  idle.visible = false
  local ttl = math.ceil(FLASH_FRAMES / FLASH_SPEED)
  local f = rendering.draw_animation({
    animation = FLASH, target = rec.position, surface = rec.surface, render_layer = LAYER,
    animation_speed = FLASH_SPEED, animation_offset = -(tick * FLASH_SPEED) % FLASH_FRAMES,
    x_scale = rec.scale * (rec.flip and -1 or 1), y_scale = rec.scale, time_to_live = ttl,
    tint = { MIST, MIST, MIST, MIST },
  })
  rec.flash = f.id
  data().flashing[k] = tick + ttl
end

local function end_flash(k, rec, tick)
  local idle = obj(rec.idle)
  if idle and idle.valid then
    idle.animation_offset = -(tick * IDLE_SPEED) % IDLE_FRAMES     -- back at frame 0, where the flash left off
    idle.visible = true
  else
    draw_cloud(rec)
  end
  rec.flash = nil
  data().flashing[k] = nil
end

-- Once a second: roll flashes. Once a minute: tidy puffs whose patch is gone.
events.on_nth_tick(3600, function()
  local d = data()
  for k, rec in pairs(d.clouds) do
    if not puff_alive(rec) then drop_cloud(k, rec) end
  end
end)

events.on_nth_tick(60, function(e)
  local d = data()
  for k, rec in pairs(d.clouds) do
    if not (rec.surface and rec.surface.valid) then
      drop_cloud(k, rec)
    elseif not d.pending[k] and not d.flashing[k] then
      local chance = FLASH_CHANCE * (storming(rec.surface, rec.position) and STORM_FLASH or 1)
      if math.random() < chance then
        local idle = obj(rec.idle)
        if idle and idle.valid then d.pending[k] = e.tick + to_loop_start(idle, e.tick) end
      end
    end
  end
end)

events.on(defines.events.on_tick, function(e)
  local d = storage.ether
  if not d then return end
  for k, at in pairs(d.pending) do
    if e.tick >= at then
      d.pending[k] = nil
      local rec = d.clouds[k]
      if rec and rec.surface and rec.surface.valid then start_flash(k, rec, e.tick) end
    end
  end
  for k, at in pairs(d.flashing) do
    if e.tick >= at then
      local rec = d.clouds[k]
      if rec then end_flash(k, rec, e.tick) else d.flashing[k] = nil end
    end
  end
end)

---------------------------------------------------------------------------
-- Condensers
---------------------------------------------------------------------------

local function tiles_under(entity)
  return entity.surface.find_entities_filtered({ name = CLOUD, area = entity.bounding_box })
end

local function refuse(entity, player, message)
  local surface, pos = entity.surface, entity.position
  if player then
    player.insert({ name = CONDENSER, count = 1 })
    player.create_local_flying_text({ text = { message }, position = pos, create_at_cursor = true })
  else
    surface.spill_item_stack({ position = pos, stack = { name = CONDENSER, count = 1 } })
  end
  entity.destroy()
end

local function footprint(entity)
  local b = entity.bounding_box
  return math.max(1, math.floor(b.right_bottom.x - b.left_top.x + 0.5) * math.floor(b.right_bottom.y - b.left_top.y + 0.5))
end

local function update(rec)
  local m = rec.entity
  if not (m and m.valid) then return false end
  local tiles = tiles_under(m)
  if #tiles == 0 then pcall(function() m.disabled_by_script = true end); return true end
  pcall(function() m.disabled_by_script = false end)
  -- wear the tiles down by what was made since last time, shared out evenly
  local done = m.products_finished or 0
  local made = done - (rec.done or done)
  rec.done = done
  if made > 0 then
    local each = made * DEPLETE / #tiles
    for _, t in pairs(tiles) do t.amount = math.max(MINIMUM, math.floor(t.amount - each)) end
  end
  -- run at the yield of the tiles it covers (empty ground counts as nothing)
  local total = 0
  for _, t in pairs(tiles) do total = total + t.amount end
  local yield = total / NORMAL / footprint(m)
  local effect = { speed = math.max(MIN_SPEED, yield - 1) }
  if storming(m.surface, m.position) then effect.productivity = STORM_PRODUCTIVITY end
  pcall(function() m.local_effect = effect end)
  return true
end

local function on_built(e)
  local m = e.entity or e.destination
  if not (m and m.valid and m.name == CONDENSER) then return end
  local player = e.player_index and game.get_player(e.player_index)
  if #tiles_under(m) == 0 then return refuse(m, player, "wpr-message.condenser-no-cloud") end
  local rec = { entity = m, done = m.products_finished or 0 }
  data().condensers[m.unit_number] = rec
  update(rec)
end
events.on(defines.events.on_built_entity, on_built)
events.on(defines.events.on_robot_built_entity, on_built)
events.on(defines.events.script_raised_built, on_built)
events.on(defines.events.script_raised_revive, on_built)

events.on_nth_tick(60, function()
  local d = storage.ether
  if not d then return end
  for unit, rec in pairs(d.condensers) do
    if not update(rec) then d.condensers[unit] = nil end
  end
end)

-- Updates: clouds from 0.4.59 (one per well) go; cells.lua re-places the
-- patches and their puffs. Missing cloud drawings are redrawn.
events.on_configuration_changed(function()
  local d = data()
  for k, rec in pairs(d.clouds) do
    if rec.entity ~= nil or not rec.surface then drop_cloud(k, rec) end
  end
  if (d.look or 0) < 2 then                        -- 0.4.61: 75-125% sizes, half of them mirrored
    d.look = 2
    for _, rec in pairs(d.clouds) do
      rec.scale = SCALE[1] + math.random() * (SCALE[2] - SCALE[1])
      rec.flip = math.random() < MIRROR
      local o = obj(rec.idle)
      if o and o.valid then
        pcall(function()
          o.x_scale = rec.scale * (rec.flip and -1 or 1)
          o.y_scale = rec.scale
        end)
      end
    end
  end
  for k, rec in pairs(d.clouds) do
    local o = obj(rec.idle)
    if not (o and o.valid) and rec.surface and rec.surface.valid then
      draw_cloud(rec)
    elseif o and o.valid then
      pcall(function()                               -- clouds from older versions: lift them over the condensers
        o.render_layer = LAYER
        o.color = { MIST, MIST, MIST, MIST }
      end)
    end
  end
end)

return ether
