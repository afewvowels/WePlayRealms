-- Realm inset: a window in the top left showing the paired realm centred on
-- the same coordinates as the player, at the same zoom. For lining up builds
-- across realms while playing normally in the main view.
--
-- Which realm it shows: from the normal realm, the shadow realm below; from
-- the shadow realm, the normal realm above; from the astral realm, the normal
-- realm below. Ticking "All three realms" adds the third realm as a second
-- view under the first, for lining up triple alignments. (The astral realm is
-- only shown once it exists; the inset never creates it.)
--
-- Factorio can't tell a mod the player's zoom, so the mod owns the zoom: every
-- zoom key press sets it explicitly, and the inset copies it. Opening the inset
-- never changes the main view.
-- (Mods also can't move the main view off the character, which is why this is
-- an inset rather than a split screen.)

local events = require("scripts.events")
local realms = require("scripts.realms")
local mod_gui = require("mod-gui")

local splitview = {}

local BUTTON = "wpr-split-button"
local FRAME = "wpr-split-frame"
local ZOOM_STEP = 1.2
local ZOOM_MIN, ZOOM_MAX = 0.25, 4
local INSET_FRACTION = 0.34      -- inset size as a share of the screen (same aspect ratio)
local INSET_FRACTION_TWO = 0.25  -- each view's size when two are stacked
local ALL = "wpr-split-all"      -- the "All three realms" checkbox

local function state(player)
  storage.split = storage.split or {}
  local s = storage.split[player.index]
  if not s then s = { on = false, zoom = 1 }; storage.split[player.index] = s end
  return s
end

local function realm_name(surface)
  local world = realms.world_of(surface) or surface
  local name = world.name
  if world.planet then name = world.planet.prototype.localised_name end
  if realms.is_shadow(surface) then return { "wpr-gui.split-shadow-of", name } end
  if realms.is_astral(surface) then return { "wpr-gui.split-astral-of", name } end
  return name
end

-- The realms the inset shows from here: the partner first, then (with "All
-- three realms" ticked) the third realm, if it exists.
local function views(player)
  local here = player.surface
  if realms.is_interstice(here) then return {} end
  local s = storage.split and storage.split[player.index]
  local world = realms.world_of(here)
  if not (world and world.valid) then return {} end
  local shadow = realms.is_shadow(here) and here or realms.get_paired_surface(world)
  local astral = game.get_surface(realms.ASTRAL_PREFIX .. world.name)
  local partner, third
  if realms.is_shadow(here) then partner, third = world, astral
  elseif realms.is_astral(here) then partner, third = world, shadow
  else partner, third = shadow, astral end
  local out = {}
  if partner and partner.valid then out[#out + 1] = partner end
  if s and s.all and third and third.valid then out[#out + 1] = third end
  return out
end
splitview.views = views

local function cameras(frame)
  local out = {}
  if not frame then return out end
  for _, child in pairs(frame.children) do
    if child.name:sub(1, 5) == "view-" and child.camera then out[#out + 1] = child.camera end
  end
  return out
end

local function ensure_button(player)
  local flow = mod_gui.get_button_flow(player)
  if flow[BUTTON] then return end
  flow.add({
    type = "sprite-button", name = BUTTON, sprite = "wpr-split-view",
    style = mod_gui.button_style, tooltip = { "wpr-gui.split-tooltip" },
  })
end

local function destroy_ids(list)
  for _, id in pairs(list or {}) do
    local obj = rendering.get_object_by_id(id)
    if obj and obj.valid then obj.destroy() end
  end
end

local function get_frame(player)
  return mod_gui.get_frame_flow(player)[FRAME]
end

local function destroy_frame(player)
  local f = get_frame(player)
  if f then f.destroy() end
  local s = storage.split and storage.split[player.index]
  if s and s.marker then
    local m = rendering.get_object_by_id(s.marker)
    if m and m.valid then m.destroy() end
    s.marker = nil
  end
  if s then destroy_ids(s.markers); s.markers = {} end
  if s then
    destroy_ids(s.hover); s.hover = {}
    for _, f in pairs(s.flashes or {}) do destroy_ids(f.ids) end
    s.flashes = {}
  end
  if s then
    for _, id in pairs(s.overlay or {}) do
      local obj = rendering.get_object_by_id(id)
      if obj and obj.valid then obj.destroy() end
    end
    s.overlay = {}
  end
end

local function build_frame(player)
  destroy_frame(player)
  local s = state(player)
  local list = views(player)
  if #list == 0 then return false end
  local res, scale = player.display_resolution, player.display_scale
  local frac = #list > 1 and INSET_FRACTION_TWO or INSET_FRACTION

  local frame = mod_gui.get_frame_flow(player).add({
    type = "frame", name = FRAME, caption = #list == 1 and realm_name(list[1]) or { "wpr-gui.split-all-caption" },
    direction = "vertical",
  })
  frame.add({ type = "checkbox", name = ALL, state = s.all == true, caption = { "wpr-gui.split-all" },
              tooltip = { "wpr-gui.split-all-tooltip" } })
  s.markers = {}
  for i, other in ipairs(list) do
    if #list > 1 then frame.add({ type = "label", caption = realm_name(other), style = "caption_label" }) end
    local inner = frame.add({ type = "frame", name = "view-" .. i, style = "inside_deep_frame" })
    local cam = inner.add({
      type = "camera", name = "camera",
      position = player.position, surface_index = other.index, zoom = s.zoom / scale,
    })
    cam.style.width = math.floor(res.width * frac / scale)
    cam.style.height = math.floor(res.height * frac / scale)
    cam.ignored_by_interaction = true                   -- the mouse wheel still zooms

    -- a small marker where you stand, seen only in the inset
    s.markers[#s.markers + 1] = rendering.draw_circle({
      color = { 1, 1, 1, 0.9 }, radius = 0.35, width = 2, filled = false,
      target = player.position, surface = other, players = { player },
    }).id

    realms.ensure_chunks(other, player.position, 2)
  end
  return true
end

local function refresh(player)
  local s = state(player)
  local btn = mod_gui.get_button_flow(player)[BUTTON]
  if btn then btn.toggled = s.on end
  if s.on and #views(player) > 0 then
    build_frame(player)
  else
    destroy_frame(player)
  end
end

function splitview.toggle(player)
  local s = state(player)
  if not s.on and #views(player) == 0 then
    player.create_local_flying_text({ text = { "wpr-message.split-no-pair" }, create_at_cursor = true })
    return
  end
  s.on = not s.on
  refresh(player)
end

---------------------------------------------------------------------------
-- Alignment overlay: while split view is on and you're holding something to
-- build, each realm's buildings are outlined in the other one. In the main
-- view you see where the other realm's machines stand; in the camera you see
-- your own. The game's normal placement ghost then shows the fit.
---------------------------------------------------------------------------

local OVERLAY_RADIUS = 48
local OVERLAY_EVERY = 30
local SKIP_TYPES = { character = true, corpse = true, ["character-corpse"] = true,
                     ["entity-ghost"] = true, ["tile-ghost"] = true, ["item-entity"] = true }
-- Only the buildings worth lining up across realms are outlined, to keep the
-- view legible: anything that crafts (assemblers, chemical plants, refineries,
-- furnaces, silos), beacons, and the mod's own realm structures.
local OUTLINE_TYPES = { "assembling-machine", "furnace", "rocket-silo", "beacon" }
local OUTLINE_NAMES = { "wpr-warpgate", "wpr-stabilizer", "wpr-realm-anchor", realms.RIFT }
local HOVER_COLOUR = { 1, 1, 1 }
local FLASH_TICKS = 50
local MATCH = { 0.35, 1, 0.45 }                  -- same footprint as a building on the other side
local OVERLAP = { 1, 0.6, 0.2 }                  -- partly overlapping one
local CLEAR = { 1, 1, 1 }                        -- nothing on the other side
local COLOUR_WORLD = { 1, 0.78, 0.3 }            -- buildings from the normal realm: warm gold
local COLOUR_SHADOW = { 0.7, 0.45, 1 }           -- buildings from the shadow realm: violet
local COLOUR_ASTRAL = { 0.55, 0.85, 1 }          -- buildings from the astral realm: starlight blue

local function colour_of(surface)
  if realms.is_shadow(surface) then return COLOUR_SHADOW end
  if realms.is_astral(surface) then return COLOUR_ASTRAL end
  return COLOUR_WORLD
end

local function holding_building(player)
  local stack = player.cursor_stack
  if stack and stack.valid_for_read and stack.prototype.place_result then return true end
  local ok, has = pcall(function()                  -- a ghost item picked with Q while you have none
    local ghost = player.cursor_ghost
    if not (ghost and ghost.name) then return false end
    local name = type(ghost.name) == "string" and ghost.name or ghost.name.name
    local item = prototypes.item[name]
    return item and item.place_result ~= nil
  end)
  return ok and has or false
end

local function clear_overlay(s)
  for _, id in pairs(s.overlay or {}) do
    local obj = rendering.get_object_by_id(id)
    if obj and obj.valid then obj.destroy() end
  end
  s.overlay = {}
end

-- Outline `from`'s buildings around `pos`, drawn on surface `onto`.
local function outline(player, s, from, onto, pos, colour)
  local area = { { pos.x - OVERLAY_RADIUS, pos.y - OVERLAY_RADIUS }, { pos.x + OVERLAY_RADIUS, pos.y + OVERLAY_RADIUS } }
  local found = from.find_entities_filtered({ area = area, force = player.force, type = OUTLINE_TYPES })
  local names = {}
  for _, n in pairs(OUTLINE_NAMES) do if prototypes.entity[n] then names[#names + 1] = n end end
  for _, e in pairs(from.find_entities_filtered({ area = area, name = names })) do found[#found + 1] = e end
  for _, ent in pairs(found) do
    if ent.valid and not SKIP_TYPES[ent.type] then
      local box = ent.bounding_box
      local fill = rendering.draw_rectangle({
        color = { colour[1] * 0.18, colour[2] * 0.18, colour[3] * 0.18, 0.18 }, filled = true,
        left_top = box.left_top, right_bottom = box.right_bottom,
        surface = onto, players = { player }, time_to_live = OVERLAY_EVERY + 5,
      })
      local edge = rendering.draw_rectangle({
        color = { colour[1], colour[2], colour[3], 1 }, filled = false, width = 2,
        left_top = box.left_top, right_bottom = box.right_bottom,
        surface = onto, players = { player }, time_to_live = OVERLAY_EVERY + 5,
      })
      s.overlay[#s.overlay + 1] = fill.id
      s.overlay[#s.overlay + 1] = edge.id
    end
  end
end

local function update_overlay(player)
  local s = state(player)
  clear_overlay(s)
  if not (s.on and get_frame(player) and holding_building(player)) then return end
  local here = player.surface
  for _, other in pairs(views(player)) do
    outline(player, s, other, here, player.position, colour_of(other))     -- seen in the main view
    outline(player, s, here, other, player.position, colour_of(here))      -- seen in the inset
  end
end

---------------------------------------------------------------------------
-- Hover highlight: the building under your mouse is marked at the same spot in
-- the inset, and whatever stands there in the other realm lights up on both
-- sides. Placement flash: a new building pulses in both views, green if it
-- matches a building's footprint on the other side exactly, orange if it only
-- partly overlaps one, white if the other side is empty.
---------------------------------------------------------------------------

local function box_of(ent)
  local b = ent.bounding_box
  return { { b.left_top.x, b.left_top.y }, { b.right_bottom.x, b.right_bottom.y } }
end

local function draw_box(list, surface, player, box, colour, fill_alpha, width, ttl)
  if fill_alpha > 0 then
    list[#list + 1] = rendering.draw_rectangle({
      color = { colour[1] * fill_alpha, colour[2] * fill_alpha, colour[3] * fill_alpha, fill_alpha }, filled = true,
      left_top = box[1], right_bottom = box[2], surface = surface, players = { player }, time_to_live = ttl,
    }).id
  end
  list[#list + 1] = rendering.draw_rectangle({
    color = { colour[1], colour[2], colour[3], 1 }, filled = false, width = width,
    left_top = box[1], right_bottom = box[2], surface = surface, players = { player }, time_to_live = ttl,
  }).id
end

-- Buildings in `surface` overlapping `box` (a little shrunk, so mere neighbours don't count).
local function counterparts(surface, player, box)
  local area = { { box[1][1] + 0.1, box[1][2] + 0.1 }, { box[2][1] - 0.1, box[2][2] - 0.1 } }
  local out = {}
  for _, e in pairs(surface.find_entities_filtered({ area = area })) do
    if e.valid and not SKIP_TYPES[e.type] and (e.force == player.force or e.name == realms.RIFT) then
      out[#out + 1] = e
    end
  end
  return out
end

local function update_hover(player)
  local s = state(player)
  destroy_ids(s.hover); s.hover = {}
  if not (s.on and get_frame(player)) then return end
  local sel = player.selected
  if not (sel and sel.valid) or SKIP_TYPES[sel.type] then return end
  local here = player.surface
  local box = box_of(sel)
  for _, other in pairs(views(player)) do
    draw_box(s.hover, other, player, box, HOVER_COLOUR, 0.25, 3)                  -- in the inset: "you are here"
    for _, e in pairs(counterparts(other, player, box)) do
      local b = box_of(e)
      local c = colour_of(other)
      draw_box(s.hover, other, player, b, c, 0.35, 3)                              -- in the inset
      draw_box(s.hover, here, player, b, c, 0.25, 3)                               -- in the main view
    end
  end
end

local function same_box(a, b)
  local function near(x, y) return math.abs(x - y) < 0.05 end
  return near(a[1][1], b[1][1]) and near(a[1][2], b[1][2]) and near(a[2][1], b[2][1]) and near(a[2][2], b[2][2])
end

local function flash_built(player, ent)
  local s = state(player)
  if not (s.on and get_frame(player)) or SKIP_TYPES[ent.type] then return end
  local here = player.surface
  if ent.surface ~= here then return end
  local box = box_of(ent)
  -- each view flashes on its own; the main view takes the best result
  -- (green only if every realm shown matches)
  local rank = { [CLEAR] = 1, [OVERLAP] = 2, [MATCH] = 3 }
  local main
  s.flashes = s.flashes or {}
  for _, other in pairs(views(player)) do
    local colour = CLEAR
    for _, e in pairs(counterparts(other, player, box)) do
      if same_box(box_of(e), box) then colour = MATCH; break end
      colour = OVERLAP
    end
    local ids = {}
    draw_box(ids, other, player, box, colour, 0.45, 4, FLASH_TICKS)
    s.flashes[#s.flashes + 1] = { ids = ids, born = game.tick, colour = colour }
    if not main or rank[colour] < rank[main] then main = colour end
  end
  if main then
    local ids = {}
    draw_box(ids, here, player, box, main, 0.3, 4, FLASH_TICKS)
    s.flashes[#s.flashes + 1] = { ids = ids, born = game.tick, colour = main }
  end
end

-- fade the flashes out (fill and outline both)
local function fade_flashes(s, tick)
  if not s.flashes then return end
  for i = #s.flashes, 1, -1 do
    local f = s.flashes[i]
    local k = (tick - f.born) / FLASH_TICKS
    if k >= 1 then
      table.remove(s.flashes, i)
    else
      local a = (1 - k) * (0.6 + 0.4 * math.cos(k * 12))          -- a couple of pulses as it fades
      for _, id in pairs(f.ids) do
        local obj = rendering.get_object_by_id(id)
        if obj and obj.valid then
          local fa = obj.filled and a * 0.4 or a
          obj.color = { f.colour[1] * fa, f.colour[2] * fa, f.colour[3] * fa, fa }
        end
      end
    end
  end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local function setup_all()
  for _, player in pairs(game.players) do
    local old = player.gui.screen[FRAME]               -- the 0.1.11-0.1.12 split screen
    if old then old.destroy() end
    ensure_button(player)
    refresh(player)
  end
end
events.on_init(setup_all)
events.on_configuration_changed(setup_all)

events.on(defines.events.on_player_created, function(e)
  local player = game.get_player(e.player_index)
  if player then ensure_button(player) end
end)

events.on(defines.events.on_gui_click, function(e)
  if e.element and e.element.valid and e.element.name == BUTTON then
    splitview.toggle(game.get_player(e.player_index))
  end
end)

events.on(defines.events.on_gui_checked_state_changed, function(e)
  if not (e.element and e.element.valid and e.element.name == ALL) then return end
  local player = game.get_player(e.player_index)
  if not player then return end
  state(player).all = e.element.state
  refresh(player)
end)

for _, ev in pairs({ defines.events.on_player_changed_surface,
                     defines.events.on_player_display_resolution_changed,
                     defines.events.on_player_display_scale_changed }) do
  events.on(ev, function(e)
    local player = game.get_player(e.player_index)
    if player and storage.split and storage.split[e.player_index] then refresh(player) end
  end)
end

local function zoom(e, factor)
  local player = game.get_player(e.player_index)
  if not player then return end
  -- Always tracked (not only while the inset is open), so the inset opens at
  -- the zoom you're actually using. Map view has its own zoom: leave it alone.
  if player.render_mode ~= defines.render_mode.game then return end
  local s = state(player)
  s.zoom = math.max(ZOOM_MIN, math.min(ZOOM_MAX, s.zoom * factor))
  player.zoom = s.zoom                               -- replaces the game's own zoom step
  for _, cam in pairs(cameras(get_frame(player))) do cam.zoom = s.zoom / player.display_scale end
end
events.on(defines.events.on_selected_entity_changed, function(e)
  local player = game.get_player(e.player_index)
  if player and storage.split and storage.split[e.player_index] then update_hover(player) end
end)

events.on(defines.events.on_built_entity, function(e)
  local player = game.get_player(e.player_index)
  if player and e.entity and e.entity.valid and storage.split and storage.split[e.player_index] then
    flash_built(player, e.entity)
  end
end)

events.on(defines.events.on_player_cursor_stack_changed, function(e)
  local player = game.get_player(e.player_index)
  if player and storage.split and storage.split[e.player_index] then update_overlay(player) end
end)

events.on_nth_tick(OVERLAY_EVERY, function()
  if not storage.split then return end
  for index, s in pairs(storage.split) do
    local player = s.on and game.get_player(index)
    if player and player.connected and get_frame(player) then update_overlay(player) end
  end
end)

events.on("wpr-zoom-in", function(e) zoom(e, ZOOM_STEP) end)
events.on("wpr-zoom-out", function(e) zoom(e, 1 / ZOOM_STEP) end)
events.on("wpr-toggle-split", function(e) splitview.toggle(game.get_player(e.player_index)) end)

-- Follow the player; hide while the map or remote view is open.
events.on(defines.events.on_tick, function()
  if not storage.split then return end
  for index, s in pairs(storage.split) do
    if s.on then
      local player = game.get_player(index)
      local f = player and player.connected and get_frame(player)
      if f then
        local in_game = player.render_mode == defines.render_mode.game
                        and player.controller_type ~= defines.controllers.remote
        if f.visible ~= in_game then f.visible = in_game end
        if in_game then
          for _, cam in pairs(cameras(f)) do cam.position = player.position end
          for _, id in pairs(s.markers or {}) do
            local m = rendering.get_object_by_id(id)
            if m and m.valid then m.target = player.position end
          end
          if s.flashes and #s.flashes > 0 then fade_flashes(s, game.tick) end
        end
      end
    end
  end
end)

-- Keep the other side generated as the player walks around.
events.on_nth_tick(120, function()
  if not storage.split then return end
  for index, s in pairs(storage.split) do
    local player = s.on and game.get_player(index)
    if player and player.connected then
      for _, other in pairs(views(player)) do
        other.request_to_generate_chunks(player.position, 3)
      end
    end
  end
end)

return splitview
