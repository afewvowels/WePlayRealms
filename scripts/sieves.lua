-- Star Sieves: hang off an island's edge and catch Starseed from the void.
--
-- Placement (checked when built, the prototype lets it stand over the void):
--   * astral realm only;
--   * at least MIN_LAND of its 9 footprint tiles are island ground, so uneven
--     coasts are fine;
--   * at least one is open void (it has to hang off the edge);
--   * none is a closed (unrevealed) cell.
-- Otherwise it goes back to the player with a message.
--
-- The arm (a truss with a sieve ring) is drawn by script, reaching out from
-- the middle of the platform towards the open void around it. It's attached
-- to the entity, so it goes when the sieve does.
--
-- Catching is the fixed recipe: slow (1 Starseed / 8 s) and never runs out.

local events = require("scripts.events")
local realms = require("scripts.realms")

local sieves = {}

local NAME = "wpr-star-sieve"
local ARM = "wpr-star-sieve-arm"
local MIN_LAND = 3
local LOOK = 4                    -- tiles around the middle sampled to aim the arm
local ARM_LENGTH = 4              -- tiles, pivot to tip (the sprite is 2 x 4 tiles)

local function is_void(name) return name == realms.ASTRAL_VOID end
local function is_closed(name) return name == realms.ASTRAL_CLOSED end

-- Count the footprint's tiles: land, void, closed.
local function footprint(entity)
  local b = entity.bounding_box
  local land, void, closed = 0, 0, 0
  for x = math.floor(b.left_top.x + 0.5), math.ceil(b.right_bottom.x - 0.5) - 1 do
    for y = math.floor(b.left_top.y + 0.5), math.ceil(b.right_bottom.y - 0.5) - 1 do
      local name = entity.surface.get_tile(x, y).name
      if is_closed(name) then closed = closed + 1
      elseif is_void(name) then void = void + 1
      else land = land + 1 end
    end
  end
  return land, void, closed
end

-- Unit vector from the sieve's middle towards the open void around it.
local function aim(entity)
  local cx, cy = entity.position.x, entity.position.y
  local sx, sy, n = 0, 0, 0
  for dx = -LOOK, LOOK do
    for dy = -LOOK, LOOK do
      if dx * dx + dy * dy <= LOOK * LOOK and (dx ~= 0 or dy ~= 0) then
        local tile = entity.surface.get_tile(math.floor(cx + dx), math.floor(cy + dy))
        if is_void(tile.name) then
          local d = math.sqrt(dx * dx + dy * dy)
          sx, sy, n = sx + dx / d, sy + dy / d, n + 1
        end
      end
    end
  end
  local len = math.sqrt(sx * sx + sy * sy)
  if n == 0 or len < 1e-6 then return 0, -1 end
  return sx / len, sy / len
end

local function draw_arm(entity)
  local dx, dy = aim(entity)
  -- orientation: 0 = north, turning clockwise; the sprite points north
  local orientation = (math.atan2(dx, -dy) / (2 * math.pi)) % 1
  local half = ARM_LENGTH / 2
  local obj = rendering.draw_sprite({
    sprite = ARM, surface = entity.surface, orientation = orientation,
    target = { entity = entity, offset = { dx * half, dy * half } },
    render_layer = "higher-object-under",
  })
  storage.sieve_arms = storage.sieve_arms or {}
  storage.sieve_arms[entity.unit_number] = obj.id
end

local function refuse(entity, player, message)
  local surface, pos = entity.surface, entity.position
  if player then
    player.insert({ name = NAME, count = 1 })
    player.create_local_flying_text({ text = { message }, position = pos, create_at_cursor = true })
  else
    surface.spill_item_stack({ position = pos, stack = { name = NAME, count = 1 } })
  end
  entity.destroy()
end

local function on_built(e)
  local m = e.entity or e.destination
  if not (m and m.valid and m.name == NAME) then return end
  local player = e.player_index and game.get_player(e.player_index)
  if not realms.is_astral(m.surface) then return refuse(m, player, "wpr-message.sieve-astral-only") end
  local land, void, closed = footprint(m)
  if closed > 0 then return refuse(m, player, "wpr-message.sieve-closed") end
  if land < MIN_LAND then return refuse(m, player, "wpr-message.sieve-no-land") end
  if void < 1 then return refuse(m, player, "wpr-message.sieve-no-void") end
  draw_arm(m)
end
events.on(defines.events.on_built_entity, on_built)
events.on(defines.events.on_robot_built_entity, on_built)
events.on(defines.events.script_raised_built, on_built)
events.on(defines.events.script_raised_revive, on_built)
events.on(defines.events.on_entity_cloned, on_built)

local function on_removed(e)
  local m = e.entity
  if not (m and m.valid and m.name == NAME) then return end
  local arms = storage.sieve_arms
  local id = arms and arms[m.unit_number]
  if id then
    local obj = rendering.get_object_by_id(id)
    if obj and obj.valid then obj.destroy() end
    arms[m.unit_number] = nil
  end
end
events.on(defines.events.on_player_mined_entity, on_removed)
events.on(defines.events.on_robot_mined_entity, on_removed)
events.on(defines.events.on_entity_died, on_removed)
events.on(defines.events.script_raised_destroy, on_removed)

return sieves
