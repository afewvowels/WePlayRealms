-- Natural rifts: thin spots where you can cross between the normal and shadow
-- realm on foot. A rift sits at the same position in both realms of a world.

local events = require("scripts.events")
local realms = require("scripts.realms")

local rifts = {}

local RIFT = realms.RIFT

-- Spawning
local START_MIN, START_MAX = 24, 40   -- tiles from the world origin for the starting rift
local CHUNK_CHANCE = 1 / 120          -- chance per newly generated chunk
local MIN_SPACING = 320               -- tiles between rifts on one world
local KEEP_CLEAR_OF_SPAWN = 160       -- no random rifts this close to the origin
local SECONDS_MIN, SECONDS_MAX = 30, 60

-- Interaction
rifts.PROMPT_RANGE = 2.0              -- tiles from a rift to get the "enter" prompt

local function init_storage()
  storage.rifts = storage.rifts or {}          -- [world surface index] = { [id] = rift }
  storage.rift_next_id = storage.rift_next_id or 1
  storage.rift_tags = storage.rift_tags or {}  -- "force:surface:id" = true
end
events.on_init(init_storage)
events.on_configuration_changed(init_storage)

local function list_for(world)
  storage.rifts[world.index] = storage.rifts[world.index] or {}
  return storage.rifts[world.index]
end

local function dist2(a, b)
  local dx, dy = a.x - b.x, a.y - b.y
  return dx * dx + dy * dy
end

-- Nearest registered rift within `radius` of `position` on any realm of this world.
function rifts.find_near(surface, position, radius)
  local world = realms.world_of(surface)
  if not world then return nil end
  local best, best_d = nil, radius * radius
  for _, rift in pairs(list_for(world)) do
    local d = dist2(rift.position, position)
    if d <= best_d then best, best_d = rift, d end
  end
  return best
end

-- Make sure the rift's entity and glow exist on the given realm surface.
function rifts.ensure_entity(surface, rift, chunk_is_generated)
  local existing = surface.find_entity(RIFT, rift.position)
  if existing then return existing end
  -- Never force chunk generation from inside on_chunk_generated.
  if not chunk_is_generated then realms.ensure_chunks(surface, rift.position, 0) end
  local entity = surface.create_entity({ name = RIFT, position = rift.position, force = "neutral" })
  if not entity then return nil end
  entity.destructible = false
  rendering.draw_light({
    sprite = "utility/light_medium",
    scale = 3.5,
    intensity = 0.85,
    color = { 0.62, 0.38, 1.0 },
    target = entity,
    surface = surface,
  })
  return entity
end

local function far_from_others(world, position)
  for _, rift in pairs(list_for(world)) do
    if dist2(rift.position, position) < MIN_SPACING * MIN_SPACING then return false end
  end
  return true
end

local function add_rift(world, position, chunk_is_generated)
  local id = storage.rift_next_id
  storage.rift_next_id = id + 1
  local rift = {
    id = id,
    position = { x = math.floor(position.x) + 0.5, y = math.floor(position.y) + 0.5 },
    seconds = math.random(SECONDS_MIN, SECONDS_MAX),
  }
  list_for(world)[id] = rift
  rifts.ensure_entity(world, rift, chunk_is_generated)
  return rift
end

-- A random dry spot in the area, or nil.
local function find_spot(surface, area)
  local cx = area.left_top.x + math.random(6, 26)
  local cy = area.left_top.y + math.random(6, 26)
  return surface.find_non_colliding_position("character", { cx, cy }, 6, 1, true)
end

events.on(defines.events.on_chunk_generated, function(e)
  local surface = e.surface
  if not realms.is_world(surface) then return end
  if math.random() > CHUNK_CHANCE then return end
  local centre = { x = e.area.left_top.x + 16, y = e.area.left_top.y + 16 }
  if centre.x * centre.x + centre.y * centre.y < KEEP_CLEAR_OF_SPAWN * KEEP_CLEAR_OF_SPAWN then return end
  if not far_from_others(surface, centre) then return end
  local spot = find_spot(surface, e.area)
  if spot then add_rift(surface, spot, true) end
end)

-- Every new game (and old saves updated to 0.1.0) gets one rift near spawn.
local function ensure_start_rift()
  init_storage()
  if storage.start_rift_done then return end
  local world = game.get_surface("nauvis")
  if not world then return end
  storage.start_rift_done = true
  for _ = 1, 12 do
    local angle = math.random() * 2 * math.pi
    local r = math.random(START_MIN, START_MAX)
    local p = { x = math.cos(angle) * r, y = math.sin(angle) * r }
    realms.ensure_chunks(world, p, 1)
    local spot = world.find_non_colliding_position("character", p, 8, 1, true)
    if spot then
      local rift = add_rift(world, spot)
      rift.start = true                -- the starting rift sits in its own large cell (cells.lua)
      return
    end
  end
end
events.on_init(ensure_start_rift)
events.on_configuration_changed(ensure_start_rift)

---------------------------------------------------------------------------
-- Map markers
---------------------------------------------------------------------------

events.on(defines.events.on_chunk_charted, function(e)
  local surface = game.get_surface(e.surface_index)
  if not surface or realms.is_astral(surface) then return end   -- rifts don't reach the astral realm
  local world = realms.world_of(surface)
  if not world or not storage.rifts[world.index] then return end
  local a = e.area
  for _, rift in pairs(storage.rifts[world.index]) do
    local p = rift.position
    if p.x >= a.left_top.x and p.x < a.right_bottom.x and p.y >= a.left_top.y and p.y < a.right_bottom.y then
      local key = e.force.index .. ":" .. surface.index .. ":" .. rift.id
      if not storage.rift_tags[key] then
        storage.rift_tags[key] = true
        e.force.add_chart_tag(surface, {
          position = p,
          text = "Rift",
          icon = { type = "virtual", name = "signal-R" },
        })
      end
    end
  end
end)

---------------------------------------------------------------------------
-- "Enter the rift" prompt
---------------------------------------------------------------------------

function rifts.hide_prompt(player)
  local f = player.gui.left.wpr_rift_prompt
  if f then f.destroy() end
end

local function show_prompt(player, rift)
  local f = player.gui.left.wpr_rift_prompt
  if f and f.tags.rift_id == rift.id then return end
  if f then f.destroy() end
  f = player.gui.left.add({
    type = "frame",
    name = "wpr_rift_prompt",
    caption = { "wpr-gui.rift-title" },
    direction = "vertical",
    tags = { rift_id = rift.id },
  })
  f.add({ type = "label", caption = { "wpr-gui.rift-info", rift.seconds } })
  f.add({ type = "button", name = "wpr_rift_enter", caption = { "wpr-gui.rift-enter" }, tags = { rift_id = rift.id } })
end

-- Called whenever a player moves or changes surface.
function rifts.update_prompt(player)
  if storage.trips and storage.trips[player.index] then
    rifts.hide_prompt(player)
    return
  end
  local surface = player.surface
  if realms.is_interstice(surface) or surface.platform then
    rifts.hide_prompt(player)
    return
  end
  local rift = rifts.find_near(surface, player.position, rifts.PROMPT_RANGE)
  if rift then
    rifts.ensure_entity(surface, rift) -- the shadow side may not have its entity yet
    show_prompt(player, rift)
  else
    rifts.hide_prompt(player)
  end
end

events.on(defines.events.on_player_changed_position, function(e)
  rifts.update_prompt(game.get_player(e.player_index))
end)
events.on(defines.events.on_player_changed_surface, function(e)
  rifts.update_prompt(game.get_player(e.player_index))
end)

-- Every rift always leads through the same island. Rifts from older saves get
-- one picked (deterministically from their id) the first time it's needed.
local ISLANDS = { "crescent", "crown", "round", "shard", "twin" }
function rifts.island_of(rift)
  if not rift.island then rift.island = ISLANDS[(rift.id - 1) % #ISLANDS + 1] end
  return rift.island
end

-- Rift markers placed on astral maps by 0.4.0 to 0.4.3: take them off.
events.on_configuration_changed(function()
  for _, surface in pairs(game.surfaces) do
    if realms.is_astral(surface) then
      for _, force in pairs(game.forces) do
        for _, tag in pairs(force.find_chart_tags(surface)) do
          if tag.valid and tag.text == "Rift" then tag.destroy() end
        end
      end
    end
  end
end)

return rifts
