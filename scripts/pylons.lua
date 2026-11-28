-- Coverage overlays: while you hold or hover a Stability Pylon (shadow realm)
-- or a Harmonic Stabilizer (anywhere), the ones around you show their combined
-- reach as one flowing, filled outline (scripts/coverage.lua: circles that
-- merge and fill the gaps between neighbours, like Fulgora's lightning rods).
-- For stabilizers that's the ship's bounds. The one in your hand shows its own
-- circle through its prototype.

local events = require("scripts.events")
local realms = require("scripts.realms")
local shared = require("prototypes.shared")
local geom = require("scripts.coverage")

local PYLON = "wpr-stability-pylon"
local STABILIZER = "wpr-harmonic-stabilizer"
local KINDS = {
  [PYLON] = { R = shared.PYLON_RANGE, S = shared.PYLON_STRIKE, shadow_only = true },
  [STABILIZER] = { R = shared.SHIP_RADIUS, S = shared.SHIP_STRIKE },
}
local R, S             -- the kind being drawn (set in draw)
local VIEW = 120                    -- show pylons within this many tiles of you
local MAX_PYLONS = 300
local REDRAW_MOVE = 24              -- redraw after walking this far
local COLOUR = { 0.75, 0.55, 1.0, 0.85 }
-- lavender at low opacity, premultiplied (Factorio rendering colours are)
local FILL_ALPHA = 0.2
local FILL = { 0.8 * FILL_ALPHA, 0.68 * FILL_ALPHA, 1.0 * FILL_ALPHA, FILL_ALPHA }
local ROW = 1                       -- fill strip height in tiles

-- Name of the overlay kind in the player's hand, if any.
local function held_kind(player)
  local ok, name = pcall(function()
    local s = player.cursor_stack
    if s and s.valid_for_read and KINDS[s.name] then return s.name end
    local g = player.cursor_ghost
    if g then
      local n = g.name
      n = type(n) == "string" and n or (n and n.name)
      if KINDS[n] then return n end
    end
    return nil
  end)
  return ok and name or nil
end

local function views()
  storage.pylon_view = storage.pylon_view or {}
  return storage.pylon_view
end

local function clear(index)
  local v = views()[index]
  if not v then return end
  for _, id in pairs(v.ids) do
    local obj = rendering.get_object_by_id(id)
    if obj and obj.valid then obj.destroy() end
  end
  views()[index] = nil
end

local function hovered_kind(player)
  local sel = player.selected
  if sel and sel.valid and KINDS[sel.name] then return sel.name end
  return nil
end

local function kind_for(player)
  local name = held_kind(player) or hovered_kind(player)
  if not name then return nil end
  if KINDS[name].shadow_only and not realms.is_shadow(player.surface) then return nil end
  return name
end

---------------------------------------------------------------------------
-- Fill: the covered region is bounded by the outline's arcs, so a horizontal
-- line crosses it where it crosses those arcs. Pair the crossings up and you
-- have the covered spans on that line. The fill is a stack of thin strips,
-- each a trapezoid joining the spans at its top and bottom edges, so it
-- follows the curves smoothly and never overlaps itself (no darker patches).
---------------------------------------------------------------------------
local TAU = math.pi * 2

local function crossings(arcs, y)
  local xs = {}
  for _, a in pairs(arcs) do
    local dy = y - a.y
    if dy > -a.radius and dy < a.radius then
      local h = math.sqrt(a.radius * a.radius - dy * dy)
      for _, x in pairs({ a.x - h, a.x + h }) do
        local ang = math.atan2(dy, x - a.x)
        if (ang - a.start) % TAU <= a.angle then xs[#xs + 1] = x end
      end
    end
  end
  table.sort(xs)
  return xs
end

-- Covered spans on line y: between each pair of neighbouring crossings, test
-- the middle (robust even where the outline's clipped ends don't meet exactly).
local function spans_at(arcs, y, centres, prep)
  local xs = crossings(arcs, y)
  local spans = {}
  for k = 1, #xs - 1 do
    if xs[k + 1] - xs[k] > 1e-6 and geom.covered(centres, (xs[k] + xs[k + 1]) / 2, y, R, S, prep) then
      local last = spans[#spans]
      if last and math.abs(last[2] - xs[k]) < 1e-6 then last[2] = xs[k + 1]
      else spans[#spans + 1] = { xs[k], xs[k + 1] } end
    end
  end
  return spans
end

local function draw_fill(arcs, parts, centres, surface, player, ids)
  if #centres == 0 then return end
  local y0, y1 = math.huge, -math.huge
  for _, a in pairs(arcs) do
    if a.y - a.radius < y0 then y0 = a.y - a.radius end
    if a.y + a.radius > y1 then y1 = a.y + a.radius end
  end
  -- bucket arcs by row so each line only checks the arcs that can reach it
  local rows = {}
  local base = math.floor(y0)
  for _, a in pairs(arcs) do
    for r = math.floor(a.y - a.radius) - base, math.floor(a.y + a.radius) - base do
      rows[r] = rows[r] or {}
      table.insert(rows[r], a)
    end
  end
  local eps = 1e-4                  -- keep lines off exact tangents
  for r = 0, math.floor(y1) - base do
    local list = rows[r]
    if list then
      local top, bottom = base + r + eps, base + r + ROW - eps
      local st, sb = spans_at(list, top, centres, parts), spans_at(list, bottom, centres, parts)
      local function quad(ax, bx, cx, dx, ya, yc)
        ids[#ids + 1] = rendering.draw_polygon({
          color = FILL, surface = surface, players = { player },
          vertices = { { x = ax, y = ya }, { x = bx, y = ya }, { x = cx, y = yc }, { x = dx, y = yc } },
        }).id
      end
      if #st == #sb and #st > 0 then
        for k = 1, #st do quad(st[k][1], st[k][2], sb[k][1], sb[k][2], top, bottom) end
      else
        -- the shape splits or joins inside this strip: fill it as two half-height
        -- strips of flat spans, which is plenty at this size
        local mid = (top + bottom) / 2
        for _, half in pairs({ { top, mid }, { mid, bottom } }) do
          local sm = spans_at(list, (half[1] + half[2]) / 2, centres, parts)
          for k = 1, #sm do quad(sm[k][1], sm[k][2], sm[k][1], sm[k][2], half[1], half[2]) end
        end
      end
    end
  end
end

local function draw(player)
  clear(player.index)
  local name = kind_for(player)
  if not name then return end
  R, S = KINDS[name].R, KINDS[name].S
  local surface = player.surface
  local found = surface.find_entities_filtered({
    name = name, position = player.position, radius = VIEW, force = player.force, limit = MAX_PYLONS,
  })
  local centres = {}
  for _, p in pairs(found) do centres[#centres + 1] = { x = p.position.x, y = p.position.y } end
  local ids = {}
  local arcs, parts = geom.outline(centres, R, S)
  draw_fill(arcs, parts, centres, surface, player, ids)
  for _, arc in pairs(arcs) do
    ids[#ids + 1] = rendering.draw_arc({
      color = COLOUR, max_radius = arc.radius + 0.08, min_radius = arc.radius - 0.08,
      start_angle = arc.start, angle = arc.angle,
      target = { x = arc.x, y = arc.y }, surface = surface, players = { player },
    }).id
  end
  views()[player.index] = { ids = ids, x = player.position.x, y = player.position.y }
end

local function redraw_holders()
  for index in pairs(views()) do
    local player = game.get_player(index)
    if player then draw(player) else views()[index] = nil end
  end
end

events.on(defines.events.on_player_cursor_stack_changed, function(e)
  local player = game.get_player(e.player_index)
  if player then draw(player) end
end)
events.on(defines.events.on_selected_entity_changed, function(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  -- hovering a pylon, or leaving one: (re)draw, unless holding one already shows it
  if hovered_kind(player) or (views()[player.index] and not held_kind(player)) then draw(player) end
end)
events.on(defines.events.on_player_changed_surface, function(e)
  local player = game.get_player(e.player_index)
  if player then draw(player) end
end)

-- Pylons added or removed: redraw for whoever is holding one (next check,
-- since a removed pylon still exists during its own event).
local function mark(e)
  if e.entity and e.entity.valid and KINDS[e.entity.name] then storage.pylon_redraw = true end
end
for _, ev in pairs({ "on_built_entity", "on_robot_built_entity", "script_raised_built", "script_raised_revive",
                     "on_player_mined_entity", "on_robot_mined_entity", "on_entity_died", "script_raised_destroy" }) do
  events.on(defines.events[ev], mark)
end

events.on_nth_tick(15, function()
  if storage.pylon_redraw then storage.pylon_redraw = nil; redraw_holders(); return end
  for index, v in pairs(views()) do
    local player = game.get_player(index)
    if not player then
      views()[index] = nil
    else
      local dx, dy = player.position.x - v.x, player.position.y - v.y
      if dx * dx + dy * dy > REDRAW_MOVE * REDRAW_MOVE then draw(player) end
    end
  end
end)
