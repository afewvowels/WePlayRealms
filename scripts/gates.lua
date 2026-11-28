-- Warpgates: built at a rift, in both realms at once. Belts facing into a gate
-- send items to its partner; belts facing away receive them. Opening a gate
-- lets you cross through the interstice, like entering the rift on foot.

local events = require("scripts.events")
local realms = require("scripts.realms")
local rifts = require("scripts.rifts")
local transit = require("scripts.transit")

local GATE = "wpr-warpgate"
local GATE_RIFT_RANGE = 3         -- a gate must be within this many tiles of a rift
local REFRESH_TICKS = 30          -- how often each gate re-scans its neighbouring belts

local CHEST = defines.inventory.chest
local D = defines.direction

-- For each side: offset of the neighbouring tile, the belt direction that
-- points INTO the gate, and the belt direction that points AWAY from it.
local SIDES = {
  { dx = 0,  dy = -1, into = D.south, away = D.north },
  { dx = 1,  dy = 0,  into = D.west,  away = D.east  },
  { dx = 0,  dy = 1,  into = D.north, away = D.south },
  { dx = -1, dy = 0,  into = D.east,  away = D.west  },
}

local function init_storage()
  storage.gates = storage.gates or {}
end
events.on_init(init_storage)
events.on_configuration_changed(init_storage)

---------------------------------------------------------------------------
-- Building and removing gate pairs
---------------------------------------------------------------------------

local function new_record(entity, partner)
  return { entity = entity, partner = partner, inputs = {}, outputs = {}, next_refresh = 0, out_index = 1 }
end

local function link(a, b)
  storage.gates[a.unit_number] = new_record(a, b)
  storage.gates[b.unit_number] = new_record(b, a)
  script.register_on_object_destroyed(a)
  script.register_on_object_destroyed(b)
end

local function refund(entity, player_index, message)
  local surface, position = entity.surface, entity.position
  local player = player_index and game.get_player(player_index)
  entity.destroy()
  if player then
    if player.insert({ name = GATE, count = 1 }) == 0 then
      surface.spill_item_stack({ position = player.position, stack = { name = GATE, count = 1 } })
    end
    player.create_local_flying_text({ text = message, position = position })
  else
    surface.spill_item_stack({ position = position, stack = { name = GATE, count = 1 } })
  end
end

local function on_built(e)
  local entity = e.entity
  if not (entity and entity.valid and entity.name == GATE) then return end
  if storage.gates[entity.unit_number] then return end

  if not rifts.find_near(entity.surface, entity.position, GATE_RIFT_RANGE) then
    refund(entity, e.player_index, { "wpr-message.need-rift" })
    return
  end

  local other_surface = realms.get_paired_surface(entity.surface)
  if not other_surface then
    refund(entity, e.player_index, { "wpr-message.no-pair" })
    return
  end

  realms.ensure_chunks(other_surface, entity.position, 1)

  -- A gate may already be waiting on the other side (for example from a blueprint).
  local partner = other_surface.find_entity(GATE, entity.position)
  if partner and storage.gates[partner.unit_number] then
    refund(entity, e.player_index, { "wpr-message.blocked" })
    return
  end

  if not partner then
    if not other_surface.can_place_entity({ name = GATE, position = entity.position, force = entity.force }) then
      refund(entity, e.player_index, { "wpr-message.blocked" })
      return
    end
    partner = other_surface.create_entity({ name = GATE, position = entity.position, force = entity.force })
    if not partner then
      refund(entity, e.player_index, { "wpr-message.blocked" })
      return
    end
  end

  link(entity, partner)
end

-- Removes the partner of a gate that is going away. Its contents go to the
-- player who mined the gate if there is one, otherwise onto the ground.
local function remove_pair(entity, player)
  local data = storage.gates[entity.unit_number]
  if not data then return end
  storage.gates[entity.unit_number] = nil

  local partner = data.partner
  if not (partner and partner.valid) then return end
  storage.gates[partner.unit_number] = nil

  local inv = partner.get_inventory(CHEST)
  if inv then
    for i = 1, #inv do
      local stack = inv[i]
      if stack.valid_for_read then
        local left = stack.count
        if player then left = left - player.insert(stack) end
        if left > 0 then
          stack.count = left
          local where = player and player.surface == partner.surface and player.position or partner.position
          partner.surface.spill_item_stack({ position = where, stack = stack, enable_looted = true })
        end
      end
    end
  end
  partner.destroy()
end

local BUILT = {
  defines.events.on_built_entity, defines.events.on_robot_built_entity,
  defines.events.script_raised_built, defines.events.script_raised_revive,
}
for _, id in pairs(BUILT) do events.on(id, on_built) end

events.on(defines.events.on_player_mined_entity, function(e)
  if e.entity.valid and e.entity.name == GATE then
    remove_pair(e.entity, game.get_player(e.player_index))
  end
end)

local function on_other_removed(e)
  if e.entity and e.entity.valid and e.entity.name == GATE then remove_pair(e.entity, nil) end
end
events.on(defines.events.on_robot_mined_entity, on_other_removed)
events.on(defines.events.on_entity_died, on_other_removed)
events.on(defines.events.script_raised_destroy, on_other_removed)

-- Fallback for anything that removes a gate without raising an event.
events.on(defines.events.on_object_destroyed, function(e)
  local data = storage.gates and storage.gates[e.useful_id]
  if not data then return end
  storage.gates[e.useful_id] = nil
  local partner = data.partner
  if partner and partner.valid then
    storage.gates[partner.unit_number] = nil
    partner.destroy()
  end
end)

---------------------------------------------------------------------------
-- Belt transfer
---------------------------------------------------------------------------

local function refresh_belts(data)
  local gate = data.entity
  local surface, pos = gate.surface, gate.position
  data.inputs, data.outputs = {}, {}
  for _, side in ipairs(SIDES) do
    local x, y = pos.x + side.dx, pos.y + side.dy
    local belt = surface.find_entities_filtered({
      type = "transport-belt",
      area = { { x - 0.1, y - 0.1 }, { x + 0.1, y + 0.1 } },
      limit = 1,
    })[1]
    if belt then
      if belt.direction == side.into then
        data.inputs[#data.inputs + 1] = belt
      elseif belt.direction == side.away then
        data.outputs[#data.outputs + 1] = belt
      end
    end
  end
end

-- Pull items off belts pointing into this gate, into the partner's buffer.
local function pull_inputs(data)
  if #data.inputs == 0 then return end
  local target = data.partner.get_inventory(CHEST)
  for _, belt in ipairs(data.inputs) do
    if belt.valid then
      for lane = 1, 2 do
        local line = belt.get_transport_line(lane)
        local first = line.get_contents()[1]
        if first then
          local item = { name = first.name, quality = first.quality, count = 1 }
          if target.insert(item) > 0 then line.remove_item(item) end
        end
      end
    end
  end
end

-- Push items from this gate's buffer onto belts pointing away from it,
-- rotating through the lanes so every side gets a share.
local function push_outputs(data)
  if #data.outputs == 0 then return end
  local inv = data.entity.get_inventory(CHEST)
  if inv.is_empty() then return end

  local lanes = {}
  for _, belt in ipairs(data.outputs) do
    if belt.valid then
      lanes[#lanes + 1] = belt.get_transport_line(1)
      lanes[#lanes + 1] = belt.get_transport_line(2)
    end
  end
  local n = #lanes
  if n == 0 then return end

  local contents = inv.get_contents()
  local c = 1
  local start = data.out_index
  for k = 0, n - 1 do
    local line = lanes[((start + k - 1) % n) + 1]
    local entry = contents[c]
    if not entry then break end
    if line.can_insert_at_back() then
      local item = { name = entry.name, quality = entry.quality, count = 1 }
      if line.insert_at_back(item) then
        inv.remove(item)
        entry.count = entry.count - 1
        if entry.count <= 0 then c = c + 1 end
      end
    end
  end
  data.out_index = (start % n) + 1
end

events.on(defines.events.on_tick, function(e)
  if not storage.gates then return end
  for _, data in pairs(storage.gates) do
    if data.entity.valid and data.partner.valid then
      if e.tick >= data.next_refresh then
        refresh_belts(data)
        data.next_refresh = e.tick + REFRESH_TICKS
      end
      pull_inputs(data)
      push_outputs(data)
    end
  end
end)

---------------------------------------------------------------------------
-- Crossing from a gate
---------------------------------------------------------------------------

events.on(defines.events.on_gui_opened, function(e)
  local entity = e.entity
  if not (entity and entity.valid and entity.name == GATE) then return end
  local player = game.get_player(e.player_index)

  local rel = player.gui.relative
  if rel.wpr_warpgate_frame then rel.wpr_warpgate_frame.destroy() end
  local frame = rel.add({
    type = "frame",
    name = "wpr_warpgate_frame",
    caption = { "wpr-gui.title" },
    direction = "vertical",
    anchor = {
      gui = defines.relative_gui_type.container_gui,
      position = defines.relative_gui_position.right,
      name = GATE,
    },
  })
  frame.add({
    type = "button",
    name = "wpr_warpgate_travel",
    caption = realms.is_shadow(entity.surface) and { "wpr-gui.to-normal" } or { "wpr-gui.to-shadow" },
  })
end)

events.on(defines.events.on_gui_click, function(e)
  if not (e.element.valid and e.element.name == "wpr_warpgate_travel") then return end
  local player = game.get_player(e.player_index)
  local gate = player.opened
  if not (gate and gate.object_name == "LuaEntity" and gate.valid and gate.name == GATE) then return end
  local data = storage.gates[gate.unit_number]
  if not (data and data.partner.valid) then return end
  local rift = rifts.find_near(gate.surface, gate.position, GATE_RIFT_RANGE)
  local seconds = rift and rift.seconds or 45
  local island = rift and rifts.island_of(rift) or nil
  transit.start(player, gate.surface, gate.position, data.partner.surface, data.partner.position, seconds, island)
end)

return {}
