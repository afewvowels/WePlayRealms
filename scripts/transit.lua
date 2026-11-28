-- Crossing the interstice: the in-between space you pass through when you go
-- through a rift (and, later, the space phase vessels warp through).
--
-- The traveller stands on a small raft of shadow dirt drifting through void.
-- The crossing takes the rift's travel time. Along the way, threats arrive from
-- all sides; how dangerous they are follows the enemy evolution of the world
-- you left from (scripts/threats.lua, shared with phase vessels):
--   * phase biters run in across the void from every side (shoot them)
--   * meteors strike after a warning circle (move out of the way)
--   * violet miasma clouds drift across the raft and hurt while you're inside

local events = require("scripts.events")
local realms = require("scripts.realms")
local rifts = require("scripts.rifts")
local SHAPES = require("scripts.island_shapes")
local tunnel = require("scripts.tunnel")   -- the crossing's visuals, shared with phase vessels
local threats = require("scripts.threats") -- phase biters, meteors and miasma, shared too

local transit = {}

---------------------------------------------------------------------------
-- Tuning
---------------------------------------------------------------------------

local SLOT_SPACING = 512          -- tiles between travellers' rafts
local GUI_EVERY = 10

---------------------------------------------------------------------------
-- The interstice surface
---------------------------------------------------------------------------

local function interstice()
  local s = game.get_surface(realms.INTERSTICE)
  if s then return s end
  s = game.create_surface(realms.INTERSTICE, {
    default_enable_all_autoplace_controls = false,
    autoplace_settings = {
      entity = { treat_missing_as_default = false, settings = {} },
      decorative = { treat_missing_as_default = false, settings = {} },
    },
    no_enemies_mode = true,
  })
  s.freeze_daytime = true
  s.daytime = 0 -- noon: the interstice is blinding white
  pcall(function() s.show_clouds = false end)   -- no drifting cloud shadows: our mist streams outward instead
  return s
end

realms.interstice_surface = interstice   -- for phase vessels (scripts/vessels.lua)

-- Everything that generates in the interstice becomes void.
events.on(defines.events.on_chunk_generated, function(e)
  if not realms.is_interstice(e.surface) then return end
  local tiles = {}
  local lt = e.area.left_top
  for x = lt.x, lt.x + 31 do
    for y = lt.y, lt.y + 31 do
      tiles[#tiles + 1] = { name = realms.VOID, position = { x, y } }
    end
  end
  e.surface.set_tiles(tiles, false, true, true, false)
  for _, ent in pairs(e.surface.find_entities_filtered({ area = e.area })) do
    if ent.valid and ent.type ~= "character" and ent.type ~= "unit" then ent.destroy() end   -- (phase biters spawn as chunks appear)
  end
end)

local function init_storage()
  storage.trips = storage.trips or {}
end
events.on_init(init_storage)
events.on_configuration_changed(init_storage)

events.on_configuration_changed(function()
  local s = game.get_surface(realms.INTERSTICE)
  if not s then return end
  s.daytime = 0
  pcall(function() s.show_clouds = false end)
  for chunk in s.get_chunks() do
    if s.is_chunk_generated(chunk) then
      local tiles = {}
      for _, t in pairs(s.find_tiles_filtered({ area = chunk.area, name = "out-of-map" })) do
        tiles[#tiles + 1] = { name = realms.VOID, position = t.position }
      end
      if #tiles > 0 then s.set_tiles(tiles, false, true, true, false) end
    end
  end
end)

---------------------------------------------------------------------------
-- Raft
---------------------------------------------------------------------------

local SHAPE_NAMES = {}
for name in pairs(SHAPES) do SHAPE_NAMES[#SHAPE_NAMES + 1] = name end
table.sort(SHAPE_NAMES)

function transit.random_island()
  return SHAPE_NAMES[math.random(#SHAPE_NAMES)]
end

-- Tiles of a preset island around `centre`, randomly rotated (90 degree steps)
-- and mirrored, so a familiar shape still comes at you from different angles.
local function island_tiles(centre, shape_name, name)
  local rows = SHAPES[shape_name] or SHAPES[SHAPE_NAMES[1]]
  local n = #rows
  local c = (n + 1) / 2
  local rot = math.random(0, 3)
  local flip = math.random() < 0.5
  local cx, cy = math.floor(centre.x), math.floor(centre.y)
  local tiles = {}
  for row = 1, n do
    local line = rows[row]
    for col = 1, n do
      if line:sub(col, col) == "#" then
        local dx, dy = col - c, row - c
        if flip then dx = -dx end
        for _ = 1, rot do dx, dy = -dy, dx end
        tiles[#tiles + 1] = { name = name, position = { cx + dx, cy + dy } }
      end
    end
  end
  return tiles
end

local function build_island(surface, centre, shape_name)
  realms.ensure_chunks(surface, centre, 1)
  local tiles = island_tiles(centre, shape_name, realms.DIRT)
  surface.set_tiles(tiles, true, true, true, false)
  return tiles
end

local function clear_island(surface, trip)
  local c = trip.centre
  local area = { { c.x - 16, c.y - 16 }, { c.x + 16, c.y + 16 } }
  for _, ent in pairs(surface.find_entities_filtered({ area = area })) do
    if ent.valid and ent.type ~= "character" then ent.destroy() end
  end
  local tiles = {}
  for x = math.floor(c.x) - 13, math.floor(c.x) + 13 do
    for y = math.floor(c.y) - 13, math.floor(c.y) + 13 do
      tiles[#tiles + 1] = { name = realms.VOID, position = { x, y } }
    end
  end
  surface.set_tiles(tiles, false, true, true, false)
end

---------------------------------------------------------------------------
-- GUI
---------------------------------------------------------------------------

local function show_gui(player, trip)
  local old = player.gui.top.wpr_transit
  if old then old.destroy() end
  local f = player.gui.top.add({ type = "frame", name = "wpr_transit", direction = "vertical",
                                 caption = { "wpr-gui.transit-title" } })
  f.add({ type = "progressbar", name = "bar", value = 0 }).style.horizontally_stretchable = true
  f.add({ type = "label", name = "left", caption = "" })
  f.style.minimal_width = 320
end

local function update_gui(player, trip, tick)
  local f = player.gui.top.wpr_transit
  if not f then return end
  local total = trip.end_tick - trip.start_tick
  f.bar.value = math.min(1, (tick - trip.start_tick) / total)
  f.left.caption = { "wpr-gui.transit-left", math.max(0, math.ceil((trip.end_tick - tick) / 60)) }
end

local function hide_gui(player)
  local f = player.gui.top.wpr_transit
  if f then f.destroy() end
end

---------------------------------------------------------------------------
-- The tunnel (scripts/tunnel.lua draws it; threats use the raft's shape)
---------------------------------------------------------------------------

local function open_tunnel(trip, surface)
  trip.fx = tunnel.open({ surface = surface, tiles = trip.tiles, centre = trip.centre, floor = "dirt" })
  trip.rim = trip.fx.rim
  trip.reach_max = trip.fx.reach_max
end

---------------------------------------------------------------------------
-- Start / finish
---------------------------------------------------------------------------

local function destroy_ids(ids)
  for _, id in pairs(ids) do
    local obj = rendering.get_object_by_id(id)
    if obj and obj.valid then obj.destroy() end
  end
end

local function end_trip(player_index, trip)
  local surface = game.get_surface(realms.INTERSTICE)
  tunnel.close(trip.fx)
  trip.fx = nil
  threats.clear(trip.threats)
  for _, m in pairs(trip.miasma or {}) do destroy_ids(m.ids) end        -- (crossings from before 0.4.8)
  for _, m in pairs(trip.meteors or {}) do destroy_ids({ m.warn }) end
  if surface then clear_island(surface, trip) end
  storage.trips[player_index] = nil
  local player = game.get_player(player_index)
  if player then hide_gui(player) end
end

-- A brief violet flash where someone enters or leaves a rift.
local function flash(surface, position)
  rendering.draw_light({
    sprite = "utility/light_medium", scale = 6, intensity = 1,
    color = { 0.75, 0.5, 1 }, target = position, surface = surface, time_to_live = 30,
  })
end

local function place_at(player, surface, position)
  realms.ensure_chunks(surface, position, 1)
  local spot = surface.find_non_colliding_position("character", position, 8, 0.5) or position
  realms.move_player(player, spot, surface)
end

local function arrive(player, trip)
  local surface = game.get_surface(trip.dest_surface)
  if surface and player.character then
    local rift = rifts.find_near(surface, trip.dest, 1)
    if rift then rifts.ensure_entity(surface, rift) end
    place_at(player, surface, trip.dest)
    flash(surface, player.position)
  end
  end_trip(player.index, trip)
  rifts.update_prompt(player)
end

-- Start a crossing. Returns true if the player is now in the interstice.
function transit.start(player, origin_surface, origin_pos, dest_surface, dest_pos, seconds, island)
  init_storage()
  if storage.trips[player.index] then return false end
  if not (player.character and player.character.valid) then return false end
  if player.vehicle then
    player.create_local_flying_text({ text = { "wpr-message.leave-vehicle" }, create_at_cursor = true })
    return false
  end

  local surface = interstice()
  local centre = { x = player.index * SLOT_SPACING + 0.5, y = 0.5 }
  local raft = build_island(surface, centre, island or transit.random_island())

  local evo = threats.evolution()
  local now = game.tick
  local trip = {
    origin_surface = origin_surface.index,
    origin = { x = origin_pos.x, y = origin_pos.y },
    dest_surface = dest_surface.index,
    dest = { x = dest_pos.x, y = dest_pos.y },
    start_tick = now,
    end_tick = now + seconds * 60,
    centre = centre,
    evo = evo,
    threats = threats.new(evo, now),
  }
  local points = {}
  for _, t in pairs(raft) do points[#points + 1] = { x = t.position[1], y = t.position[2] } end
  trip.tiles = points
  open_tunnel(trip, surface)
  storage.trips[player.index] = trip

  rifts.hide_prompt(player)
  player.opened = nil
  flash(origin_surface, player.position)
  realms.move_player(player, centre, surface)
  show_gui(player, trip)
  return true
end

events.on(defines.events.on_tick, function(e)
  if not storage.trips or not next(storage.trips) then return end
  local surface = game.get_surface(realms.INTERSTICE)
  if not surface then return end
  local tick = e.tick
  for index, trip in pairs(storage.trips) do
    local player = game.get_player(index)
    if not player then
      storage.trips[index] = nil
    elseif tick >= trip.end_tick or not trip.tiles then   -- (no tiles: started before 0.1.6)
      arrive(player, trip)
    else
      if not (trip.fx and trip.fx.v == 2) then          -- crossing started before 0.4.8
        tunnel.close(trip.fx)
        open_tunnel(trip, surface)
      end
      tunnel.tick(trip.fx, { player }, tick)
      if not trip.threats then                          -- (crossings from before 0.4.8)
        threats.clear({ miasma = trip.miasma, meteors = trip.meteors })
        trip.miasma, trip.meteors = nil, nil
        trip.threats = threats.new(trip.evo, trip.start_tick)
        trip.threats.miasma_spawned = tick > trip.start_tick + 300
      end
      threats.tick(trip.threats, { surface = surface, fx = trip.fx, mode = "raft",
                                   targets = { player.character } }, tick)
      if tick % GUI_EVERY == 0 then update_gui(player, trip, tick) end
    end
  end
end)

-- Dying in the interstice: the void spits your body back out at the rift you
-- entered, so your corpse (and inventory) is somewhere you can reach.
events.on(defines.events.on_pre_player_died, function(e)
  local trip = storage.trips and storage.trips[e.player_index]
  if not trip then return end
  local player = game.get_player(e.player_index)
  local origin = game.get_surface(trip.origin_surface)
  if player and origin and player.character then
    place_at(player, origin, trip.origin)
  end
  end_trip(e.player_index, trip)
end)

-- Leaving the game mid-crossing: finish the crossing instantly.
events.on(defines.events.on_player_left_game, function(e)
  local trip = storage.trips and storage.trips[e.player_index]
  if not trip then return end
  local player = game.get_player(e.player_index)
  if player then arrive(player, trip) else end_trip(e.player_index, trip) end
end)

---------------------------------------------------------------------------
-- Nothing can be built out here, except aboard a phase vessel: only hull
-- plating holds steady in the interstice. Buildings and tiles placed anywhere
-- else (a raft, on foot) are refused and handed back.
---------------------------------------------------------------------------

local HULL = "wpr-hull-plating"

local function on_hull(entity)
  local b = entity.bounding_box
  for x = math.floor(b.left_top.x), math.ceil(b.right_bottom.x) - 1 do
    for y = math.floor(b.left_top.y), math.ceil(b.right_bottom.y) - 1 do
      if entity.surface.get_tile(x, y).name ~= HULL then return false end
    end
  end
  return true
end

local function unstable(entity, player, robot)
  if not (entity and entity.valid and realms.is_interstice(entity.surface)) then return end
  if on_hull(entity) then return end
  local pos = entity.position
  if entity.type == "entity-ghost" or entity.type == "tile-ghost" then
    entity.destroy()
  elseif player and player.mine_entity(entity, true) then
    -- handed back
  elseif entity.valid then
    local stack = entity.prototype.items_to_place_this and entity.prototype.items_to_place_this[1]
    if stack then
      local item = { name = stack.name, count = stack.count or 1, quality = entity.quality and entity.quality.name }
      local inv = robot and robot.valid and robot.get_inventory(defines.inventory.robot_cargo)
      if not (inv and inv.insert(item) > 0) then entity.surface.spill_item_stack({ position = pos, stack = item }) end
    end
    if entity.valid then entity.destroy() end
  end
  if player then
    player.create_local_flying_text({ text = { "wpr-message.interstice-unstable" }, position = pos })
  end
end

events.on(defines.events.on_built_entity, function(e) unstable(e.entity, game.get_player(e.player_index)) end)
events.on(defines.events.on_robot_built_entity, function(e) unstable(e.entity, nil, e.robot) end)

local function tiles_back(e, give)
  local surface = game.get_surface(e.surface_index)
  if not (surface and realms.is_interstice(surface)) then return end
  local restore = {}
  for _, t in pairs(e.tiles) do
    restore[#restore + 1] = { name = t.old_tile.name, position = t.position }
  end
  surface.set_tiles(restore, true, true, true, false)
  if e.item and #e.tiles > 0 then
    give({ name = e.item.name, count = #e.tiles, quality = e.quality and e.quality.name })
  end
end

events.on(defines.events.on_player_built_tile, function(e)
  local player = game.get_player(e.player_index)
  tiles_back(e, function(item)
    if player and player.insert(item) == 0 and player.character then
      player.surface.spill_item_stack({ position = player.position, stack = item })
    end
  end)
  local surface = game.get_surface(e.surface_index)
  if player and surface and realms.is_interstice(surface) and e.tiles[1] then
    player.create_local_flying_text({ text = { "wpr-message.interstice-unstable" }, position = e.tiles[1].position })
  end
end)
events.on(defines.events.on_robot_built_tile, function(e)
  tiles_back(e, function(item)
    local inv = e.robot and e.robot.valid and e.robot.get_inventory(defines.inventory.robot_cargo)
    if not (inv and inv.insert(item) > 0) and e.robot and e.robot.valid then
      e.robot.surface.spill_item_stack({ position = e.robot.position, stack = item })
    end
  end)
end)

---------------------------------------------------------------------------
-- Entering a rift on foot
---------------------------------------------------------------------------

events.on(defines.events.on_gui_click, function(e)
  if not (e.element.valid and e.element.name == "wpr_rift_enter") then return end
  local player = game.get_player(e.player_index)
  local surface = player.surface
  local rift = rifts.find_near(surface, player.position, rifts.PROMPT_RANGE + 1)
  if not rift then return end
  local dest_surface = realms.get_paired_surface(surface)
  if not dest_surface then return end
  transit.start(player, surface, rift.position, dest_surface, rift.position, rift.seconds, rifts.island_of(rift))
end)

return transit
