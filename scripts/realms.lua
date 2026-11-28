-- Realm surfaces, shadow terrain and ichor bubbles.

local events = require("scripts.events")

local realms = {}

realms.PREFIX = "shadow-"
realms.ASTRAL_PREFIX = "astral-"
realms.ASTRAL_GROUND = "wpr-astral-ground"
realms.ASTRAL_VOID = "wpr-astral-void"
realms.ASTRAL_CLOSED = "wpr-astral-closed"
realms.INTERSTICE = "realms-interstice"
realms.DIRT = "wpr-shadow-dirt-dark"
realms.PALE = "wpr-shadow-dirt-light"
realms.ICHOR = "wpr-umbral-ichor"
realms.RIFT = "wpr-rift"
realms.VOID = "wpr-interstice-void"
realms.MAP = "realms-map-2"           -- the realm map's drawing surface (scripts/realm_map.lua)
-- Hidden helper entities (latent energy grid, scripts/latent.lua): never scanned,
-- carried, crushed or counted as buildings.
realms.HIDDEN = { ["wpr-latent-node"] = true, ["wpr-latent-source"] = true }

local PREFIX, DIRT, PALE, ICHOR = realms.PREFIX, realms.DIRT, realms.PALE, realms.ICHOR

function realms.is_shadow(surface)
  return surface.name:sub(1, #PREFIX) == PREFIX
end

function realms.is_astral(surface)
  return surface.name:sub(1, #realms.ASTRAL_PREFIX) == realms.ASTRAL_PREFIX
end

function realms.is_interstice(surface)
  return surface.name == realms.INTERSTICE
end

-- A surface that can have a shadow realm under it (planets and moons, not platforms).
function realms.is_world(surface)
  return not realms.is_shadow(surface) and not realms.is_astral(surface) and not realms.is_interstice(surface)
    and not surface.platform
    and surface.name ~= realms.MAP and surface.name ~= "realms-map"
end

-- Move a player's body, even while they're looking at remote view (the map):
-- LuaPlayer.teleport would move the remote camera instead of the character.
function realms.move_player(player, position, surface)
  local c = player.character
  if c and c.valid then
    if c.teleport(position, surface) then return true end
  end
  return player.teleport(position, surface)
end

function realms.ensure_chunks(surface, position, radius)
  surface.request_to_generate_chunks(position, radius or 1)
  surface.force_generate_chunk_requests()
end

-- Same seed and terrain as the surface above, so the ground lines up 1:1, but
-- none of its entities: no ores, rocks, trees, fish or decoratives. The shadow
-- realm's own resources are placed by script.
function realms.shadow_map_gen(surface)
  local mgs = surface.map_gen_settings
  mgs.no_enemies_mode = true
  if mgs.autoplace_controls and mgs.autoplace_controls["enemy-base"] then
    mgs.autoplace_controls["enemy-base"].size = 0
  end
  mgs.autoplace_settings = mgs.autoplace_settings or {}
  mgs.autoplace_settings.entity = { treat_missing_as_default = false, settings = {} }
  mgs.autoplace_settings.decorative = { treat_missing_as_default = false, settings = {} }
  return mgs
end

local function get_or_create_shadow(surface)
  local name = PREFIX .. surface.name
  local shadow = game.get_surface(name)
  if shadow then return shadow end

  shadow = game.create_surface(name, realms.shadow_map_gen(surface))
  shadow.freeze_daytime = true
  shadow.daytime = 0.5 -- midnight
  return shadow
end

-- The surface on the other side of a realm boundary, or nil if there is none.
function realms.get_paired_surface(surface)
  if realms.is_shadow(surface) then
    return game.get_surface(surface.name:sub(#PREFIX + 1))
  end
  if not realms.is_world(surface) then return nil end
  return get_or_create_shadow(surface)
end

-- The normal-realm surface a surface belongs to (itself, or the one above a shadow).
function realms.world_of(surface)
  if realms.is_shadow(surface) then
    return game.get_surface(surface.name:sub(#PREFIX + 1))
  end
  if realms.is_astral(surface) then
    return game.get_surface(surface.name:sub(#realms.ASTRAL_PREFIX + 1))
  end
  return surface
end

---------------------------------------------------------------------------
-- Shadow terrain
-- The shadow surface generates with the same settings as the surface above,
-- so every chunk first appears as vanilla tiles. We translate them here, which
-- keeps coastlines and lakes lined up 1:1 with the realm above.
---------------------------------------------------------------------------

local OURS = { [DIRT] = true, [PALE] = true, [ICHOR] = true }
local DEEP_LIQUID = { water = true, deepwater = true, ["water-green"] = true, ["deepwater-green"] = true }
local SKIP = { ["out-of-map"] = true }

local tile_map_cache = {}

function realms.shadow_tile_for(name)
  local cached = tile_map_cache[name]
  if cached ~= nil then return cached end
  local result
  if OURS[name] or SKIP[name] then
    result = false
  elseif DEEP_LIQUID[name] then
    result = ICHOR
  elseif name:find("sand", 1, true) or name:find("desert", 1, true) or name == "dry-dirt" then
    result = PALE   -- sandy, dry ground becomes pale shadow dirt
  else
    result = DIRT   -- grass, darker dirt, shallow water and mud become shadow dirt
  end
  tile_map_cache[name] = result
  return result
end

local STRIP_TYPES = { "tree", "simple-entity", "fish" }

realms.SHADOW_VOID = "wpr-shadow-void"

-- Set by cells.lua: given a shadow surface and an area, returns true (all
-- open), false (all closed) or a function(position) -> open?. Closed ground is
-- void until a cell is opened.
realms.cell_filter = nil
-- Set by cells.lua: runs after a shadow area is converted (grows Duskglass).
realms.after_convert = nil

local function convert_area(surface, area, keep_built)
  local open = true
  if realms.cell_filter then open = realms.cell_filter(surface, area) end
  -- Migrating an existing save: never pull the ground out from under buildings.
  if keep_built and open ~= true and surface.count_entities_filtered({ area = area, force = { "player" }, limit = 1 }) > 0 then
    open = true
  end
  if keep_built and open ~= true and surface.count_entities_filtered({ area = area, type = "character", limit = 1 }) > 0 then
    open = true
  end
  local changes = {}
  for _, tile in pairs(surface.find_tiles_filtered({ area = area })) do
    local target = realms.shadow_tile_for(tile.name)
    if open ~= true and (open == false or not open(tile.position)) then target = realms.SHADOW_VOID end
    if target and target ~= tile.name then
      changes[#changes + 1] = { name = target, position = tile.position }
    end
  end
  if #changes > 0 then
    surface.set_tiles(changes, true, false, true, false)
  end

  -- No trees, rocks or fish in the shadow realm (yet). Cliffs only where
  -- there's ground. Ores stay even on the void, so closed cells can be
  -- scouted on the map before they're opened.
  for _, entity in pairs(surface.find_entities_filtered({ area = area, type = STRIP_TYPES })) do
    if entity.name ~= realms.RIFT then entity.destroy() end
  end
  if open ~= true then
    for _, entity in pairs(surface.find_entities_filtered({ area = area, type = "cliff" })) do
      if surface.get_tile(entity.position).name == realms.SHADOW_VOID then entity.destroy() end
    end
  end
  -- The surface's ores don't belong down here (only Realms' own resources).
  for _, entity in pairs(surface.find_entities_filtered({ area = area, type = "resource" })) do
    if entity.name:sub(1, 4) ~= "wpr-" then entity.destroy() end
  end
  surface.destroy_decoratives({ area = area })
  if realms.after_convert then realms.after_convert(surface, area) end
end
realms.convert_area = convert_area

events.on(defines.events.on_chunk_generated, function(e)
  if realms.is_shadow(e.surface) then convert_area(e.surface, e.area) end
end)

-- Shadow surfaces made by 0.0.1 still have vanilla tiles: convert them once.
-- Existing shadow chunks from before cells (0.1.23): convert them once, a few
-- chunks per tick so loading a big save never stalls. Chunks with buildings
-- or characters keep their ground.
local MIGRATE_VERSION = 2        -- 2: also scrub the surface's ores (0.1.29)
local function migrate_existing_shadows()
  if (storage.shadow_migrated or 0) >= MIGRATE_VERSION then return end
  storage.shadow_migrated = MIGRATE_VERSION
  for _, surface in pairs(game.surfaces) do
    if realms.is_shadow(surface) then
      local world = game.get_surface(surface.name:sub(#PREFIX + 1))
      if world then pcall(function() surface.map_gen_settings = realms.shadow_map_gen(world) end) end
    end
  end
  storage.shadow_migration = {}
  for _, surface in pairs(game.surfaces) do
    if realms.is_shadow(surface) then
      for chunk in surface.get_chunks() do
        if surface.is_chunk_generated(chunk) then
          table.insert(storage.shadow_migration, { s = surface.index, x = chunk.x, y = chunk.y })
        end
      end
    end
  end
end

events.on(defines.events.on_tick, function()
  local q = storage.shadow_migration
  if not q or #q == 0 then return end
  for _ = 1, 4 do
    local job = table.remove(q)
    if not job then break end
    local surface = game.get_surface(job.s)
    if surface then
      convert_area(surface, { left_top = { x = job.x * 32, y = job.y * 32 },
                              right_bottom = { x = job.x * 32 + 32, y = job.y * 32 + 32 } }, true)
    end
  end
end)

-- 0.0.3 turned all shadow ground into dark dirt. Bring the pale dirt back by
-- looking at what lies at the same spot in the realm above.
local function remap_pale_from_parent()
  if storage.remapped_pale then return end
  storage.remapped_pale = true
  for _, surface in pairs(game.surfaces) do
    local parent = realms.is_shadow(surface) and game.get_surface(surface.name:sub(#PREFIX + 1))
    if parent then
      for chunk in surface.get_chunks() do
        if surface.is_chunk_generated(chunk) and parent.is_chunk_generated(chunk) then
          local changes = {}
          for _, tile in pairs(surface.find_tiles_filtered({ area = chunk.area, name = DIRT })) do
            if realms.shadow_tile_for(parent.get_tile(tile.position).name) == PALE then
              changes[#changes + 1] = { name = PALE, position = tile.position }
            end
          end
          if #changes > 0 then surface.set_tiles(changes, true, false, true, false) end
        end
      end
    end
  end
end

events.on_init(function()
  storage.remapped_pale = true -- nothing to fix in a new game
end)
events.on_configuration_changed(function()
  migrate_existing_shadows()
  remap_pale_from_parent()
end)

---------------------------------------------------------------------------
-- Ichor bubbles
-- Every so often, near each player in a shadow realm, try a few random spots.
-- If one is open ichor, play the bubble animation there once, at a random size.
---------------------------------------------------------------------------

local BUBBLE_FRAMES, BUBBLE_SPEED = 32, 0.4
local BUBBLE_LIFETIME = math.ceil(BUBBLE_FRAMES / BUBBLE_SPEED)
local BUBBLE_EVERY = 20   -- ticks between attempts
local BUBBLE_TRIES = 3    -- random spots per attempt
local BUBBLE_RADIUS = 24  -- tiles around the player
local BUBBLE_SHORE_GAP = 2 -- every tile this close to a bubble must be ichor (keeps them off shorelines)
local BUBBLE_CLEAR_COUNT = (BUBBLE_SHORE_GAP * 2 + 1) ^ 2

local function spawn_bubbles(player)
  local surface = player.surface
  local p = player.position
  for _ = 1, BUBBLE_TRIES do
    local x = math.floor(p.x) + math.random(-BUBBLE_RADIUS, BUBBLE_RADIUS) + math.random()
    local y = math.floor(p.y) + math.random(-BUBBLE_RADIUS, BUBBLE_RADIUS) + math.random()
    local tx, ty = math.floor(x), math.floor(y)
    local open_ichor = surface.count_tiles_filtered({
      area = { { tx - BUBBLE_SHORE_GAP, ty - BUBBLE_SHORE_GAP },
               { tx + BUBBLE_SHORE_GAP + 1, ty + BUBBLE_SHORE_GAP + 1 } },
      name = ICHOR,
    }) == BUBBLE_CLEAR_COUNT
    if open_ichor then
      local s = 0.7 + math.random() * 0.6
      rendering.draw_animation({
        animation = "wpr-ichor-bubble",
        target = { x = x, y = y },
        surface = surface,
        x_scale = s,
        y_scale = s,
        render_layer = "ground-patch-higher",
        animation_speed = BUBBLE_SPEED,
        animation_offset = -(game.tick * BUBBLE_SPEED) % BUBBLE_FRAMES, -- start on frame 0 now
        time_to_live = BUBBLE_LIFETIME,
        players = { player },
      })
    end
  end
end

events.on_nth_tick(BUBBLE_EVERY, function()
  for _, player in pairs(game.connected_players) do
    if realms.is_shadow(player.surface) then spawn_bubbles(player) end
  end
end)

return realms
