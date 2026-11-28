-- The realm map: a full-screen overlay showing every world's realms as linked
-- nodes (astral above, normal in the middle, shadow below), with players and
-- phase vessels drawn where they are, and moving along the links while they
-- cross the interstice.
--
-- It's drawn with rendering objects on its own empty, black surface, and
-- opening it switches you to remote view of that surface, so it replaces the
-- main view like Space Age's map (scroll and zoom work as usual). Closing it
-- (Esc, Alt + R or the button) returns you to where you were.

local events = require("scripts.events")
-- (realms.MAP names the surface; 0.2.3/0.2.4 made a 1x1 one called "realms-map",
-- which is deleted on update)
local realms = require("scripts.realms")
local mod_gui = require("mod-gui")

local realm_map = {}

local FRAME = "wpr_realm_map"          -- the slim title bar shown while the map is open
local BUTTON = "wpr-realm-map-button"
local COL = 22               -- tiles between worlds
local ROW = 10               -- tiles between realms of one world
local NODE_R = 1
local UPDATE_EVERY = 10      -- ticks between marker updates while someone has it open

local COLOURS = {
  astral = { 1.0, 0.88, 0.55 },
  normal = { 0.45, 0.9, 0.8 },
  shadow = { 0.72, 0.5, 1.0 },
  locked = { 0.35, 0.33, 0.4 },
  link = { 0.6, 0.5, 0.85 },
  vessel = { 0.9, 0.8, 1.0 },
}

local function state()
  storage.realm_map = storage.realm_map or { static = {}, dyn = {}, columns = {} }
  return storage.realm_map
end

local function map_surface()
  local s = game.get_surface(realms.MAP)
  if s then return s end
  -- an ordinary-sized surface: every chunk it generates is turned to black
  -- out-of-map below (a 1x1 map can't be charted, and remote view only draws
  -- charted ground)
  s = game.create_surface(realms.MAP, {
    default_enable_all_autoplace_controls = false,
    autoplace_settings = {
      entity = { treat_missing_as_default = false, settings = {} },
      decorative = { treat_missing_as_default = false, settings = {} },
    },
    no_enemies_mode = true,
  })
  s.always_day = true
  pcall(function() s.show_clouds = false end)
  return s
end

-- Keep the map surface empty and black, whatever the remote view generates.
events.on(defines.events.on_chunk_generated, function(e)
  if e.surface.name ~= realms.MAP then return end
  local tiles = {}
  local lt = e.area.left_top
  for x = lt.x, lt.x + 31 do
    for y = lt.y, lt.y + 31 do tiles[#tiles + 1] = { name = "out-of-map", position = { x, y } } end
  end
  e.surface.set_tiles(tiles, false, false, false, false)
  for _, ent in pairs(e.surface.find_entities_filtered({ area = e.area })) do
    if ent.valid and ent.type ~= "character" then ent.destroy() end
  end
end)

-- Draw something twice: once for the live view and once for the chart (map)
-- view, so it stays visible whichever way remote view is drawing the map
-- (without live vision there, remote view falls back to the chart).
local function put(ids, fn, params)
  params.render_mode = "game"
  ids[#ids + 1] = rendering[fn](params).id
  params.render_mode = "chart"
  ids[#ids + 1] = rendering[fn](params).id
end

local function destroy_all(ids)
  for _, id in pairs(ids) do
    local obj = rendering.get_object_by_id(id)
    if obj and obj.valid then obj.destroy() end
  end
end

---------------------------------------------------------------------------
-- Layout
---------------------------------------------------------------------------

local function world_label(surface)
  local ok, name = pcall(function() return surface.planet and surface.planet.prototype.localised_name end)
  if ok and name then return name end
  return surface.name
end

-- Worlds worth showing: ones with a shadow realm, people, or the home planet.
local function worlds()
  local out = {}
  for _, s in pairs(game.surfaces) do
    if realms.is_world(s) then
      local shadow = game.get_surface(realms.PREFIX .. s.name)
      local occupied = false
      for _, p in pairs(game.connected_players) do if p.surface == s then occupied = true end end
      if shadow or occupied or s.name == "nauvis" then out[#out + 1] = s end
    end
  end
  table.sort(out, function(a, b) return a.index < b.index end)
  return out
end

-- Where a surface's node is on the map, or nil.
local function node_of(surface)
  if not (surface and surface.valid) then return nil end
  local cols = state().columns
  local world = realms.world_of(surface)
  local x = world and cols[world.index]
  if not x then return nil end
  if realms.is_shadow(surface) then return { x = x, y = ROW } end
  if realms.is_astral(surface) then return { x = x, y = -ROW } end
  return { x = x, y = 0 }
end

local function draw_node(surface, ids, pos, colour, label, sub, locked)
  put(ids, "draw_circle", {
    surface = surface, target = pos, radius = NODE_R, filled = true, color = { 0.06, 0.05, 0.09, 1 },
  })
  put(ids, "draw_circle", {
    surface = surface, target = pos, radius = NODE_R, filled = false, width = 3,
    color = locked and COLOURS.locked or colour,
  })
  if not locked then
    put(ids, "draw_circle", {
      surface = surface, target = pos, radius = NODE_R * 0.45, filled = true,
      color = { colour[1] * 0.5, colour[2] * 0.5, colour[3] * 0.5, 0.5 },
    })
  else
    put(ids, "draw_text", {
      surface = surface, target = pos, text = "?", scale = 1.3, color = COLOURS.locked,
      alignment = "center", vertical_alignment = "middle",
    })
  end
  put(ids, "draw_text", {
    surface = surface, target = { pos.x + NODE_R + 0.6, pos.y - (sub and 0.3 or 0) }, text = label, scale = 1.6,
    color = locked and COLOURS.locked or { 0.95, 0.95, 1 }, vertical_alignment = "middle",
  })
  if sub then
    put(ids, "draw_text", {
      surface = surface, target = { pos.x + NODE_R + 0.6, pos.y + 0.45 }, text = sub, scale = 1.1,
      color = locked and COLOURS.locked or colour, vertical_alignment = "middle",
    })
  end
end

local function draw_link(surface, ids, a, b, live)
  put(ids, "draw_line", {
    surface = surface, from = { a.x, a.y + NODE_R }, to = { b.x, b.y - NODE_R }, width = 2,
    color = live and COLOURS.link or COLOURS.locked,
    dash_length = live and 0 or 0.6, gap_length = live and 0 or 0.4,
  })
  put(ids, "draw_text", {
    surface = surface, target = { a.x + 0.6, (a.y + b.y) / 2 }, text = { "wpr-gui.map-interstice" }, scale = 1.0,
    color = live and { 0.7, 0.62, 0.9 } or COLOURS.locked, vertical_alignment = "middle",
  })
end

local function draw_static()
  local st = state()
  destroy_all(st.static)
  st.static, st.columns = {}, {}
  local surface = map_surface()
  local list = worlds()
  for i, w in ipairs(list) do
    local x = (i - 1) * COL
    st.columns[w.index] = x
    local label = world_label(w)
    local astral, normal, shadow = { x = x, y = -ROW }, { x = x, y = 0 }, { x = x, y = ROW }
    local has_shadow = game.get_surface(realms.PREFIX .. w.name) ~= nil
    local has_astral = game.get_surface(realms.ASTRAL_PREFIX .. w.name) ~= nil
    draw_link(surface, st.static, astral, normal, has_astral)
    draw_link(surface, st.static, normal, shadow, has_shadow)
    local several = #list > 1
    draw_node(surface, st.static, astral, COLOURS.astral, { "wpr-gui.map-astral" }, several and label or nil, not has_astral)
    draw_node(surface, st.static, normal, COLOURS.normal, label, nil, false)
    draw_node(surface, st.static, shadow, COLOURS.shadow, { "wpr-gui.map-shadow" }, several and label or nil, not has_shadow)
  end
  st.count = #list
end

---------------------------------------------------------------------------
-- Markers: players and vessels
---------------------------------------------------------------------------

local function lerp(a, b, t) return { x = a.x + (b.x - a.x) * t, y = a.y + (b.y - a.y) * t } end

-- A vessel's spot on the map, or nil.
local function vessel_spot(v)
  local stab = v.stab
  if not (stab and stab.valid) then return nil end
  if v.state == "transit" or v.state == "adrift" or v.state == "holding" then
    local from = node_of(v.from_surface and game.get_surface(v.from_surface))
    local to
    if v.course and v.course.blind then
      to = node_of(game.get_surface(v.course.blind))
    else
      local rec = storage.harmonic_anchors and storage.harmonic_anchors[v.dest]
      to = rec and rec.entity and rec.entity.valid and node_of(rec.entity.surface)
    end
    if not (from and to) then return from end
    local t = math.min(1, (game.tick - v.start_tick) / math.max(1, v.arrive_tick - v.start_tick))
    return lerp(from, to, t), true
  end
  return node_of(stab.surface)
end

-- A player's spot on the map, or nil.
local function player_spot(p)
  local trip = storage.trips and storage.trips[p.index]
  if trip then
    local from = node_of(game.get_surface(trip.origin_surface))
    local to = node_of(game.get_surface(trip.dest_surface))
    if from and to then
      local t = math.min(1, (game.tick - trip.start_tick) / math.max(1, trip.end_tick - trip.start_tick))
      return lerp(from, to, t), true
    end
  end
  local surface = p.physical_surface or p.surface
  local position = p.physical_position or p.position
  if realms.is_interstice(surface) then
    -- aboard a phase vessel: ride with the nearest one
    local best, bd
    for _, v in pairs(storage.vessels or {}) do
      if v.stab and v.stab.valid and v.stab.surface == surface then
        local d = (v.stab.position.x - position.x) ^ 2 + (v.stab.position.y - position.y) ^ 2
        if not bd or d < bd then best, bd = v, d end
      end
    end
    if best then return vessel_spot(best) end
    return nil
  end
  return node_of(surface)
end

local function draw_markers()
  local st = state()
  destroy_all(st.dyn)
  st.dyn = {}
  local surface = map_surface()
  local crowd = {}           -- how many markers already sit at a node, to fan them out
  local function place(pos, moving)
    if moving then return pos end
    local k = pos.x .. "," .. pos.y
    crowd[k] = (crowd[k] or 0) + 1
    local n = crowd[k]
    local a = n * 0.9
    return { x = pos.x + math.cos(a) * (NODE_R + 0.7), y = pos.y + math.sin(a) * (NODE_R + 0.7) }
  end
  for _, v in pairs(storage.vessels or {}) do
    local pos, moving = vessel_spot(v)
    if pos then
      pos = place(pos, moving)
      put(st.dyn, "draw_polygon", {
        surface = surface, color = COLOURS.vessel,
        vertices = { { x = pos.x, y = pos.y - 0.4 }, { x = pos.x - 0.3, y = pos.y }, { x = pos.x + 0.3, y = pos.y },
                     { x = pos.x, y = pos.y + 0.4 } },
      })
      put(st.dyn, "draw_text", {
        surface = surface, target = { pos.x - 0.5, pos.y }, text = v.name, scale = 1.0,
        color = COLOURS.vessel, alignment = "right", vertical_alignment = "middle",
      })
    end
  end
  for _, p in pairs(game.connected_players) do
    local pos, moving = player_spot(p)
    if pos then
      pos = place(pos, moving)
      local c = p.chat_color
      put(st.dyn, "draw_circle", {
        surface = surface, target = pos, radius = 0.3, filled = true, color = { c.r, c.g, c.b, 1 },
      })
      put(st.dyn, "draw_text", {
        surface = surface, target = { pos.x + 0.5, pos.y }, text = p.name, scale = 1.0,
        color = { c.r, c.g, c.b, 1 }, vertical_alignment = "middle",
      })
    end
  end
end

---------------------------------------------------------------------------
-- The overlay
---------------------------------------------------------------------------

local function viewing()
  storage.realm_map_open = storage.realm_map_open or {}
  return storage.realm_map_open
end

local function viewers()
  local n = 0
  for _ in pairs(viewing()) do n = n + 1 end
  return n
end

local function remove_bar(player)
  local f = player.gui.screen[FRAME]
  if f then f.destroy() end
end

function realm_map.close(player)
  if not viewing()[player.index] then remove_bar(player); return end
  viewing()[player.index] = nil
  remove_bar(player)
  if player.surface.name == realms.MAP then
    local ok = pcall(function() player.exit_remote_view() end)
    if not ok and player.character then
      pcall(function() player.set_controller({ type = defines.controllers.character, character = player.character }) end)
    end
  end
end

-- Zoom so every world's three realms fit on screen.
local function fit_zoom(player, cols)
  local res = player.display_resolution
  local span_w = (cols - 1) * COL + 16
  local span_h = 2 * ROW + 6
  -- (remote view draws about twice as big as the plain tile maths says, so halve it)
  local z = 0.5 * math.min(res.width / (span_w * 32), res.height / (span_h * 32))
  return math.max(0.05, math.min(2, z))
end

-- Remote view only shows charted chunks: generate and chart the map's area.
local function reveal(surface, force, cols, centre, half_w, half_h)
  local x0, x1 = centre.x - half_w - 32, centre.x + half_w + 32
  local y0, y1 = centre.y - half_h - 32, centre.y + half_h + 32
  local cx0, cx1 = math.floor(x0 / 32), math.floor(x1 / 32)
  local cy0, cy1 = math.floor(y0 / 32), math.floor(y1 / 32)
  for cx = cx0, cx1 do
    for cy = cy0, cy1 do surface.request_to_generate_chunks({ cx * 32 + 16, cy * 32 + 16 }, 0) end
  end
  surface.force_generate_chunk_requests()
  force.chart(surface, { { cx0 * 32, cy0 * 32 }, { cx1 * 32 + 32, cy1 * 32 + 32 } })
end

function realm_map.open(player)
  draw_static()
  draw_markers()
  local st = state()
  local cols = math.max(1, st.count or 1)
  local surface = map_surface()
  local centre = { x = (cols - 1) * COL / 2 + 3, y = 0 }
  local zoom = fit_zoom(player, cols)
  local res = player.display_resolution
  reveal(surface, player.force, cols, centre, res.width / (64 * zoom), res.height / (64 * zoom))
  local ok = pcall(function()
    player.set_controller({ type = defines.controllers.remote, position = centre, surface = surface })
  end)
  if not ok then return end
  pcall(function() player.zoom = zoom end)
  viewing()[player.index] = { x = centre.x, y = centre.y, zoom = zoom }

  remove_bar(player)
  local bar = player.gui.screen.add({ type = "frame", name = FRAME, direction = "horizontal" })
  bar.add({ type = "label", caption = { "wpr-gui.map-title" }, style = "frame_title" })
  local hint = bar.add({ type = "label", caption = { "wpr-gui.map-hint" } })
  hint.style.left_margin = 12
  hint.style.right_margin = 8
  bar.add({ type = "sprite-button", name = "wpr_realm_map_close", sprite = "utility/close", style = "close_button" })
  local res, scale = player.display_resolution, player.display_scale
  bar.location = { math.floor(res.width / 2 - 160 * scale), math.floor(8 * scale) }
end

function realm_map.toggle(player)
  if viewing()[player.index] then realm_map.close(player) else realm_map.open(player) end
end

-- The map holds still: scrolling or panning snaps straight back.
events.on(defines.events.on_tick, function()
  local open = storage.realm_map_open
  if not open or not next(open) then return end
  for index, v in pairs(open) do
    local p = game.get_player(index)
    if type(v) == "table" and p and p.connected and p.surface.name == realms.MAP then
      local pos = p.position
      if math.abs(pos.x - v.x) > 0.01 or math.abs(pos.y - v.y) > 0.01 then
        pcall(function()
          p.set_controller({ type = defines.controllers.remote, position = { v.x, v.y }, surface = p.surface })
        end)
      end
      pcall(function() p.zoom = v.zoom end)
    end
  end
end)

-- Leaving the map's remote view any other way (Esc, the map key, switching
-- surface) closes it too.
events.on(defines.events.on_player_controller_changed, function(e)
  local p = game.get_player(e.player_index)
  if p and viewing()[p.index] and (p.controller_type ~= defines.controllers.remote or p.surface.name ~= realms.MAP) then
    viewing()[p.index] = nil
    remove_bar(p)
  end
end)

events.on_nth_tick(UPDATE_EVERY, function()
  if viewers() == 0 then return end
  for index in pairs(viewing()) do
    local p = game.get_player(index)
    if not (p and p.connected and p.surface.name == realms.MAP) then
      viewing()[index] = nil
      if p then remove_bar(p) end
    end
  end
  local st = state()
  local sig = 0
  for _, s2 in pairs(game.surfaces) do sig = sig + 1 end
  if #worlds() ~= (st.count or 0) or sig ~= st.surfaces then
    draw_static()                -- a world gained a realm, or someone arrived somewhere new
    st.surfaces = sig
  end
  draw_markers()
end)

local function ensure_button(player)
  local flow = mod_gui.get_button_flow(player)
  if flow[BUTTON] then return end
  flow.add({ type = "sprite-button", name = BUTTON, sprite = "wpr-realm-map",
             style = mod_gui.button_style, tooltip = { "wpr-gui.map-tooltip" } })
end
events.on_init(function() for _, p in pairs(game.players) do ensure_button(p) end end)
events.on_configuration_changed(function() for _, p in pairs(game.players) do ensure_button(p) end end)
events.on(defines.events.on_player_created, function(e)
  local p = game.get_player(e.player_index)
  if p then ensure_button(p) end
end)

events.on("wpr-toggle-realm-map", function(e)
  local p = game.get_player(e.player_index)
  if p then realm_map.toggle(p) end
end)
events.on(defines.events.on_gui_click, function(e)
  local el = e.element
  if not (el and el.valid) then return end
  if el.name == BUTTON then realm_map.toggle(game.get_player(e.player_index))
  elseif el.name == "wpr_realm_map_close" then realm_map.close(game.get_player(e.player_index)) end
end)
events.on_configuration_changed(function()
  local old = game.get_surface("realms-map")
  if old then
    for _, p in pairs(game.players) do
      if p.surface == old then pcall(function() p.exit_remote_view() end) end
    end
    game.delete_surface(old)
  end
  storage.realm_map = nil            -- forget old drawings...
  storage.realm_map_open = nil
  -- ...and remove them, or they'd linger on the map as ghosts (the duplicate
  -- "Vessel 1" was one of these)
  for _, obj in pairs(rendering.get_all_objects(script.mod_name)) do
    if obj.valid and obj.surface and obj.surface.name == realms.MAP then obj.destroy() end
  end
  for _, p in pairs(game.players) do  -- windows left open by any version
    for _, name in pairs({ FRAME, "wpr_realm_map_bar" }) do
      local f = p.gui.screen[name]
      if f then f.destroy() end
    end
  end
end)

return realm_map
