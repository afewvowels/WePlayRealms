-- Realm Anchors: built in the normal realm, each one holds open the shadow cell
-- directly beneath it. Its only upkeep is power, set by script from the cell's
-- size and distance from the starting rift. When it first powers up it lays the
-- cell's ground, charts it, and charts every neighbouring cell (so players can
-- scout their ores through the void).
--
-- Bracing: a second Realm Anchor at the same spot in the shadow realm lowers the
-- pair's total cost and takes a share of it on the shadow side.
--
-- Triple alignment: a third Realm Anchor directly above the other two, in the
-- astral realm (strict stacking: within BRACE_RANGE of the normal realm
-- anchor, like the brace). It must stand on island ground (not hull plating or
-- bridges), so players may have to move their first two anchors to where the
-- cell's island is; every cell has at least one islet big enough for one. It
-- needs no power (it draws on the starlight). With all three, an energy storm passes
-- the cell harmlessly: no arcs and no power surge. Storm rules by anchors:
--   normal only: the storm rages (arcs) and the anchor surges to 3x;
--   braced: cheaper, and the storm is held calm, but still surges;
--   triple: held calm with no surge.
-- So each step only ever helps the surface grid: the brace cuts the cost, the
-- astral anchor cuts the surge.
--
-- Brownout: an anchor short of power for GRACE seconds puts its cell in
-- brownout: no new construction, its buildings shut down and slowly take
-- damage until power returns.
--
-- Moving mode: any number of anchors can stand in a cell, in each realm. The
-- first one is the working anchor; the rest are on standby and draw no power.
-- When the working anchor is taken down, the oldest standby one in the same
-- realm takes over at once, so the cell never closes and nothing blacks out.
-- To move an anchor: build the new one, then pick up the old one. A brace or
-- astral anchor can be placed under/over any of the cell's anchors above
-- (working or standby), so the whole stack can be built at the new spot first.
--
-- Bonuses need active alignment: a brace or astral anchor only counts while it
-- stands within BRACE_RANGE of the cell's WORKING anchor above. Every second,
-- if the working brace (or astral anchor) isn't lined up but a standby one is,
-- they swap. One that isn't lined up draws nothing and says so.

local events = require("scripts.events")
local realms = require("scripts.realms")
local cells = require("scripts.cells")

local anchors = {}

local NAME = "wpr-realm-anchor"
local CHECK_EVERY = 60            -- ticks
local GRACE = 5                   -- unpowered checks before a brownout
local BRACE_DISCOUNT = 0.6        -- braced pair pays 60% of the full cost...
local BRACE_SHARE = 0.3           -- ...of which this share comes from the shadow side
local BRACE_RANGE = 2             -- tiles between an anchor and its brace
local DECAY_HITS = 2              -- buildings hit per second during a brownout
local DECAY_DAMAGE = 0.04         -- share of max health per hit

local function registry()
  storage.anchors = storage.anchors or {}
  storage.cell_anchor = storage.cell_anchor or {}   -- [world][cell id] = unit number (normal realm)
  storage.cell_brace = storage.cell_brace or {}     -- [world][cell id] = unit number (shadow realm)
  storage.cell_astral = storage.cell_astral or {}   -- [world][cell id] = unit number (astral realm)
  return storage.anchors
end

local function working(tbl, world, id)
  local u = tbl and tbl[world.index] and tbl[world.index][id]
  local rec = u and storage.anchors and storage.anchors[u]
  return (rec and rec.entity.valid) and rec or nil
end

-- Within BRACE_RANGE of each other (in x and y), across realms.
local function lined_up(a, b)
  local p, q = a.position, b.position
  return math.abs(p.x - q.x) <= BRACE_RANGE and math.abs(p.y - q.y) <= BRACE_RANGE
end

-- Is this one (a brace or astral anchor) lined up with its cell's working anchor above?
local function aligned(rec)
  local world = game.get_surface(rec.world)
  local top = world and working(storage.cell_anchor, world, rec.id)
  return (top and lined_up(rec.entity, top.entity)) or false
end

-- Is this cell's anchor braced (a working Realm Anchor below it too, lined up
-- with the working one above)? A braced pair holds its cell calm through an
-- energy storm, at a steep power cost.
cells.cell_braced = function(world, id)
  local b = working(storage.cell_brace, world, id)
  return (b and b.ok and aligned(b)) or false
end

-- All three realms anchored: the brace holds, and an astral anchor stands
-- lined up over the working anchor.
cells.cell_triple = function(world, id)
  if not cells.cell_braced(world, id) then return false end
  local a = working(storage.cell_astral, world, id)
  return (a and aligned(a)) or false
end

-- If this cell's working brace (or astral anchor) isn't lined up with the
-- working anchor above but a standby one is, swap them.
local function realign(tbl_root, side, world, id)
  local tbl = tbl_root[world.index]
  if not tbl then return end
  local reg = storage.anchors
  local cur = tbl[id] and reg[tbl[id]]
  if cur and cur.entity.valid and aligned(cur) then return end
  for u, rec in pairs(reg) do
    if rec.spare and rec.side == side and rec.world == world.index and rec.id == id
       and rec.entity.valid and aligned(rec) then
      rec.spare = nil
      rec.unpowered = 0
      if cur and cur.entity.valid then cur.spare = true; cur.ok = false end
      tbl[id] = u
      return
    end
  end
end

local function on_island(entity)
  local b = entity.bounding_box
  for x = math.floor(b.left_top.x), math.ceil(b.right_bottom.x) - 1 do
    for y = math.floor(b.left_top.y), math.ceil(b.right_bottom.y) - 1 do
      if entity.surface.get_tile(x, y).name ~= realms.ASTRAL_GROUND then return false end
    end
  end
  return true
end

local function by_cell(tbl, world)
  tbl[world.index] = tbl[world.index] or {}
  return tbl[world.index]
end

-- Every normal realm anchor standing in this cell, working or on standby.
local function tops(world, id)
  local out = {}
  for _, rec in pairs(storage.anchors or {}) do
    if rec.side == "world" and rec.world == world.index and rec.id == id and rec.entity.valid then
      out[#out + 1] = rec
    end
  end
  return out
end

-- Is `entity` lined up with (within BRACE_RANGE of) any anchor above in its cell?
local function under_a_top(entity, world, id)
  local p = entity.position
  for _, top in pairs(tops(world, id)) do
    local q = top.entity.position
    if math.abs(p.x - q.x) <= BRACE_RANGE and math.abs(p.y - q.y) <= BRACE_RANGE then return true end
  end
  return false
end

-- Register a new anchor, as the cell's working one or (if it has one) on standby.
local function add(reg, tbl, entity, world, id, rec)
  local current = tbl[id] and reg[tbl[id]]
  if current and current.entity.valid then
    rec.spare = true
  else
    tbl[id] = entity.unit_number
  end
  reg[entity.unit_number] = rec
  return not rec.spare
end

---------------------------------------------------------------------------
-- Cost
---------------------------------------------------------------------------

-- The draw itself is worked out in cells.lua (size and cells from the nearest rift).
function anchors.cost_mw(world, seed)
  return cells.anchor_cost_mw(world, seed)
end

---------------------------------------------------------------------------
-- Placement
---------------------------------------------------------------------------

-- Astral, standby and not-lined-up anchors do no work. They still sip a token
-- 1 kW: an empty energy buffer makes the game flash its red "no power" icon
-- over them, and this keeps it away whenever they're on a grid (the latent
-- grid covers astral islands).
local IDLE_W = 1000
local function set_draw_early(entity)
  pcall(function()
    local per_tick = IDLE_W / 60
    if math.abs((entity.power_usage or 0) - per_tick) > 1e-6 then
      entity.power_usage = per_tick
      entity.electric_buffer_size = per_tick * 10
    end
  end)
end

local function refuse(entity, player, robot, message)
  if player then
    player.create_local_flying_text({ text = message, position = entity.position })
    if player.mine_entity(entity, true) then return end
  elseif robot and robot.valid then
    local inv = robot.get_inventory(defines.inventory.robot_cargo)
    local stack = { name = NAME, count = 1, quality = entity.quality and entity.quality.name }
    if not (inv and inv.insert(stack) > 0) then
      entity.surface.spill_item_stack({ position = entity.position, stack = stack })
    end
  end
  if entity.valid then entity.destroy() end
end

local function on_built(entity, player, robot)
  if not (entity and entity.valid and entity.name == NAME) then return end
  local reg = registry()
  local surface = entity.surface
  local shadow_side = realms.is_shadow(surface)
  local astral_side = realms.is_astral(surface)
  if not (shadow_side or astral_side or realms.is_world(surface)) then
    return refuse(entity, player, robot, { "wpr-message.anchor-wrong-surface" })
  end
  local world = realms.world_of(surface)
  local seed = cells.at(world, entity.position)
  if not seed then return refuse(entity, player, robot, { "wpr-message.anchor-wrong-surface" }) end

  if astral_side then
    -- the third anchor: on the island's own ground, anywhere in a cell that has an anchor above
    if not on_island(entity) then
      return refuse(entity, player, robot, { "wpr-message.anchor-astral-island" })
    end
    if #tops(world, seed.id) == 0 then
      return refuse(entity, player, robot, { "wpr-message.anchor-astral-needs-top" })
    end
    if not under_a_top(entity, world, seed.id) then
      return refuse(entity, player, robot, { "wpr-message.anchor-astral-stack" })
    end
    local working = add(reg, by_cell(storage.cell_astral, world), entity, world, seed.id,
                        { entity = entity, world = world.index, id = seed.id, side = "astral", unpowered = 0 })
    set_draw_early(entity)
    if player then
      local msg = not working and "wpr-message.anchor-standby"
                  or (cells.cell_braced(world, seed.id) and "wpr-message.anchor-triple" or "wpr-message.anchor-astral-placed")
      player.create_local_flying_text({ text = { msg }, position = entity.position })
    end
    return
  end

  if not shadow_side then
    -- (rift cells are open in the shadow realm already, but an anchor there
    -- still opens the cell in the astral realm)
    local cost = anchors.cost_mw(world, seed)
    local working = add(reg, by_cell(storage.cell_anchor, world), entity, world, seed.id,
                        { entity = entity, world = world.index, id = seed.id, side = "world", cost = cost, unpowered = 0 })
    if not working then set_draw_early(entity) end
    local msg = working and { "wpr-message.anchor-placed", cost } or { "wpr-message.anchor-standby" }
    if player then player.create_local_flying_text({ text = msg, position = entity.position }) end
  else
    -- a brace: directly beneath this cell's anchor
    if not under_a_top(entity, world, seed.id) then
      return refuse(entity, player, robot, { "wpr-message.anchor-brace-needs-top" })
    end
    local working = add(reg, by_cell(storage.cell_brace, world), entity, world, seed.id,
                        { entity = entity, world = world.index, id = seed.id, side = "shadow", unpowered = 0 })
    if not working then set_draw_early(entity) end
    if player then
      player.create_local_flying_text({ text = { working and "wpr-message.anchor-braced" or "wpr-message.anchor-standby" },
                                        position = entity.position })
    end
  end
end

---------------------------------------------------------------------------
-- Brownout: buildings in the cell shut down and slowly take damage
---------------------------------------------------------------------------

local function cell_buildings(world, id)
  local shadow = game.get_surface(realms.PREFIX .. world.name)
  if not shadow then return {} end
  local seed = cells.seed(world, id)
  if not seed then return {} end
  local poly = cells.outline(world, seed)
  local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
  for _, pt in pairs(poly) do
    x0, y0 = math.min(x0, pt.x), math.min(y0, pt.y)
    x1, y1 = math.max(x1, pt.x), math.max(y1, pt.y)
  end
  local out = {}
  for _, e in pairs(shadow.find_entities_filtered({ area = { { x0, y0 }, { x1, y1 } }, force = "player" })) do
    if e.valid and e.name ~= NAME and e.type ~= "character" and not realms.HIDDEN[e.name] then
      local c = cells.at(world, e.position)
      if c and c.id == id then out[#out + 1] = e end
    end
  end
  return out
end

local function start_brownout(rec, world)
  cells.set_state(world, rec.id, "brownout")
  rec.down = cell_buildings(world, rec.id)
  for _, e in pairs(rec.down) do
    if e.valid then e.active = false end
  end
end

local function end_brownout(rec, world)
  for _, e in pairs(rec.down or {}) do
    if e.valid then e.active = true end
  end
  rec.down = nil
  cells.set_state(world, rec.id, "open")
end

local function decay(rec)
  local list = rec.down
  if not list or #list == 0 then return end
  for _ = 1, DECAY_HITS do
    local i = math.random(#list)
    local e = list[i]
    if e and e.valid and e.destructible and e.max_health and e.max_health > 0 then
      e.damage(e.max_health * DECAY_DAMAGE, "enemy", "wpr-phase")
    end
    if not (e and e.valid) then table.remove(list, i) end
    if #list == 0 then return end
  end
end

---------------------------------------------------------------------------
-- Power check, once a second
---------------------------------------------------------------------------

local function set_draw(entity, mw)
  local per_tick = mw * 1000000 / 60
  entity.power_usage = per_tick
  entity.electric_buffer_size = per_tick * 10
end

local function powered(entity)
  local buf = entity.electric_buffer_size
  return buf > 0 and entity.energy >= buf * 0.8
end

local function status(entity, ok, label)
  pcall(function()
    entity.custom_status = {
      diode = ok and defines.entity_status_diode.green or defines.entity_status_diode.red,
      label = label,
    }
  end)
end

events.on_nth_tick(CHECK_EVERY, function()
  local reg = storage.anchors
  if not reg then return end
  for unit, rec in pairs(reg) do
    if not rec.entity.valid then
      reg[unit] = nil
    elseif rec.spare then
      set_draw_early(rec.entity)
      status(rec.entity, true, { "wpr-gui.anchor-status-standby" })
    elseif rec.side == "world" then
      local world = game.get_surface(rec.world)
      local seed = cells.seed(world, rec.id)
      if seed then rec.cost = anchors.cost_mw(world, seed) end
      -- an energy storm sweeping through the cell: a braced pair holds it calm,
      -- and its draw surges; an unbraced anchor lets it rage (scripts/storms.lua)
      local storming = cells.is_storming and cells.is_storming(world, rec.id)
      local calming = storming and cells.cell_braced(world, rec.id)
      local anchored = calming and cells.cell_triple(world, rec.id)
      -- every anchor in a storm surges, unless all three realms are anchored
      if storming and not anchored then rec.cost = rec.cost * (cells.storm_surge or 1) end
      realign(storage.cell_brace, "shadow", world, rec.id)
      realign(storage.cell_astral, "astral", world, rec.id)
      local brace = working(storage.cell_brace, world, rec.id)
      if brace and not aligned(brace) then brace = nil end     -- not lined up: it doesn't count
      local braced = brace and brace.ok
      local total = braced and rec.cost * BRACE_DISCOUNT or rec.cost
      local mine = braced and total * (1 - BRACE_SHARE) or total
      set_draw(rec.entity, mine)
      if brace then set_draw(brace.entity, rec.cost * BRACE_DISCOUNT * BRACE_SHARE) end

      local ok = powered(rec.entity)
      if ok then
        rec.unpowered = 0
        if rec.down then end_brownout(rec, world)
        elseif cells.state(world, rec.id, "astral") ~= "open" then cells.set_state(world, rec.id, "open") end
        if not rec.revealed then
          rec.revealed = true
          local seed = cells.seed(world, rec.id)
          if seed then
            -- neighbours become "revealed": real ground you can see and walk on, but not build on
            for _, n in pairs(cells.neighbours(world, seed)) do
              if cells.state(world, n.id, "astral") == "closed" then cells.set_state(world, n.id, "revealed") end
            end
          end
        end
        status(rec.entity, true, { "wpr-gui.anchor-status-ok", math.floor(mine + 0.5),
          { "", braced and { "wpr-gui.anchor-braced" } or "",
            anchored and { "wpr-gui.anchor-storm-anchored" } or (calming and { "wpr-gui.anchor-storm" }
              or (storming and { "wpr-gui.anchor-storm-raging" } or "")) } })
      else
        rec.unpowered = rec.unpowered + 1
        if rec.unpowered >= GRACE and cells.state(world, rec.id, "astral") == "open" then start_brownout(rec, world) end
        if rec.down then decay(rec) end
        status(rec.entity, false, { "", { "wpr-gui.anchor-status-low", math.floor(mine + 0.5) },
          calming and { "wpr-gui.anchor-storm" } or (storming and { "wpr-gui.anchor-storm-raging" } or "") })
      end
    elseif rec.side == "astral" then
      local world = game.get_surface(rec.world)
      set_draw_early(rec.entity)                     -- token draw (also fixes anchors from older saves)
      if not aligned(rec) then
        status(rec.entity, false, { "wpr-gui.anchor-status-misaligned" })
      else
        local triple = world and cells.cell_triple(world, rec.id)
        status(rec.entity, triple, triple and { "wpr-gui.anchor-status-astral-triple" } or { "wpr-gui.anchor-status-astral" })
      end
    else
      -- a brace: remembers whether it got its share last check
      if not aligned(rec) then
        set_draw_early(rec.entity)
        rec.ok = false
        status(rec.entity, false, { "wpr-gui.anchor-status-misaligned" })
      else
        rec.ok = powered(rec.entity)
        status(rec.entity, rec.ok, rec.ok and { "wpr-gui.anchor-status-brace" } or { "wpr-gui.anchor-status-low", 0 })
      end
    end
  end
end)

---------------------------------------------------------------------------
-- Removal: the cell closes again (its ground stays; nothing new can be built)
---------------------------------------------------------------------------

local function on_removed(entity)
  if not (entity and entity.valid and entity.name == NAME) then return end
  local reg = registry()
  local rec = reg[entity.unit_number]
  if not rec then return end
  reg[entity.unit_number] = nil
  local world = game.get_surface(rec.world)
  if rec.spare then return end                       -- a standby anchor: nothing else changes
  -- moving mode: the oldest standby anchor in the same realm takes over
  local next_unit
  for u, other in pairs(reg) do
    if other.spare and other.side == rec.side and other.world == rec.world and other.id == rec.id
       and other.entity.valid and (not next_unit or u < next_unit) then
      next_unit = u
    end
  end
  if next_unit and world then
    local heir = reg[next_unit]
    heir.spare = nil
    heir.unpowered = 0
    if rec.side == "world" then
      heir.revealed = rec.revealed
      heir.down = rec.down                           -- carries an ongoing brownout over
      by_cell(storage.cell_anchor, world)[rec.id] = next_unit
    elseif rec.side == "astral" then
      by_cell(storage.cell_astral, world)[rec.id] = next_unit
    else
      by_cell(storage.cell_brace, world)[rec.id] = next_unit
    end
    return
  end
  if rec.side == "world" then
    by_cell(storage.cell_anchor, world)[rec.id] = nil
    local bu = storage.cell_brace[rec.world] and storage.cell_brace[rec.world][rec.id]
    local brace = bu and reg[bu]
    if brace and brace.entity.valid then set_draw(brace.entity, 0) end
    for _, e in pairs(rec.down or {}) do if e.valid then e.active = true end end
    if world then cells.set_state(world, rec.id, nil) end
  elseif rec.side == "astral" then
    by_cell(storage.cell_astral, world)[rec.id] = nil
  else
    by_cell(storage.cell_brace, world)[rec.id] = nil
  end
end

events.on(defines.events.on_built_entity, function(e) on_built(e.entity, game.get_player(e.player_index), nil) end)
events.on(defines.events.on_robot_built_entity, function(e) on_built(e.entity, nil, e.robot) end)
events.on(defines.events.script_raised_built, function(e) on_built(e.entity, nil, nil) end)
events.on(defines.events.script_raised_revive, function(e) on_built(e.entity, nil, nil) end)
events.on(defines.events.on_player_mined_entity, function(e) on_removed(e.entity) end)
events.on(defines.events.on_robot_mined_entity, function(e) on_removed(e.entity) end)
events.on(defines.events.on_entity_died, function(e) on_removed(e.entity) end)
events.on(defines.events.script_raised_destroy, function(e) on_removed(e.entity) end)

---------------------------------------------------------------------------
-- Alignment guide: while a player holds a Realm Anchor, the anchors in the
-- other two realms nearby are outlined where they stand (normal realm gold,
-- shadow violet, astral starlight blue; standby ones fainter), and each
-- working one's line-up zone (its footprint grown by BRACE_RANGE) is drawn in
-- green: put the new anchor's footprint inside it to line up.
---------------------------------------------------------------------------

local GUIDE_EVERY = 30
local GUIDE_RADIUS = 64
local GUIDE_COLOURS = {
  world = { 1, 0.78, 0.3 }, shadow = { 0.7, 0.45, 1 }, astral = { 0.55, 0.85, 1 },
}
local ZONE = { 0.35, 1, 0.45 }

local function holding_anchor(player)
  local stack = player.cursor_stack
  if stack and stack.valid_for_read and stack.name == NAME then return true end
  local ok, yes = pcall(function()
    local ghost = player.cursor_ghost
    local name = ghost and ghost.name and (type(ghost.name) == "string" and ghost.name or ghost.name.name)
    return name == NAME
  end)
  return ok and yes or false
end

local function draw_guide(player)
  local here = player.surface
  if not (realms.is_world(here) or realms.is_shadow(here) or realms.is_astral(here)) then return end
  local world = realms.world_of(here)
  if not world then return end
  local pos = player.position
  for _, rec in pairs(storage.anchors or {}) do
    local e = rec.entity
    if e.valid and rec.world == world.index and e.surface ~= here
       and math.abs(e.position.x - pos.x) <= GUIDE_RADIUS and math.abs(e.position.y - pos.y) <= GUIDE_RADIUS then
      local c = GUIDE_COLOURS[rec.side] or GUIDE_COLOURS.world
      local a = rec.spare and 0.45 or 1
      local b = e.bounding_box
      rendering.draw_rectangle({
        color = { c[1] * 0.25 * a, c[2] * 0.25 * a, c[3] * 0.25 * a, 0.25 * a }, filled = true,
        left_top = b.left_top, right_bottom = b.right_bottom,
        surface = here, players = { player }, time_to_live = GUIDE_EVERY + 5,
      })
      rendering.draw_rectangle({
        color = { c[1] * a, c[2] * a, c[3] * a, a }, width = 2, filled = false,
        left_top = b.left_top, right_bottom = b.right_bottom,
        surface = here, players = { player }, time_to_live = GUIDE_EVERY + 5,
      })
      if not rec.spare then
        local r = BRACE_RANGE
        rendering.draw_rectangle({
          color = { ZONE[1], ZONE[2], ZONE[3], 0.9 }, width = 2, filled = false,
          left_top = { b.left_top.x - r, b.left_top.y - r }, right_bottom = { b.right_bottom.x + r, b.right_bottom.y + r },
          surface = here, players = { player }, time_to_live = GUIDE_EVERY + 5,
        })
      end
    end
  end
end

events.on(defines.events.on_player_cursor_stack_changed, function(e)
  local player = game.get_player(e.player_index)
  if player and holding_anchor(player) then draw_guide(player) end
end)

events.on_nth_tick(GUIDE_EVERY, function()
  for _, player in pairs(game.connected_players) do
    if holding_anchor(player) then draw_guide(player) end
  end
end)

-- Anchors placed before 0.1.30 charted their neighbours as void: reveal them
-- properly on the next power check.
-- 3: anchors placed before 0.4.2 skipped neighbours that hold a rift (they were
-- open below already), so those stayed closed in the astral realm: reveal again.
events.on_configuration_changed(function()
  if (storage.anchor_reveal_version or 0) >= 3 then return end
  storage.anchor_reveal_version = 3
  for _, rec in pairs(storage.anchors or {}) do
    if rec.side == "world" then rec.revealed = nil end
  end
end)

return anchors
