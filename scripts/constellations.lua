-- Chords: the astral realm's production bonus.
--
-- The astral realm isn't lossy. Instead it pays for arranging machines well.
-- Every crafter is a star, and stars running DIFFERENT recipes link when
-- they're close: a gap of LINK_REACH tiles or less between footprints, any
-- direction, diagonals included (across a wide belt lane with inserters on
-- both sides still links; the same reach as shadow interference).
--
-- A chord is a group of linked machines, all on different recipes, up to
-- ASTRAL_CHORD_MAX (5, a hand on the piano). Every machine is in exactly one
-- chord, and chords form in build order:
--   * a new machine joins an unfinished chord it's linked to, if its recipe is
--     new to that chord (the oldest such chord first);
--   * otherwise it starts its own chord, which later machines can join;
--   * removing a machine, or changing its recipe, breaks only its own chord:
--     the machines left behind re-form in the order they were built;
--   * a machine alone in its chord keeps looking for one to join.
-- So in a zig-zag row 1a-2b-1c-2d (recipes 1 and 2), 1a and 2b pair up, then
-- 1c starts a chord and 2d joins it.
--
-- Bonus: per recipe. A recipe in a chord of N machines gets (N-1) x its weight
-- as productivity (prototypes/shared.lua ASTRAL_CHORD_WEIGHTS). The slow astral
-- recipes have weight 1 (xN output, up to x5); vanilla and other recipes made
-- in the astral realm use ASTRAL_CHORD_WEIGHT_OTHER (0 for now: they count as
-- notes but earn nothing, since +400% on a fast surface recipe would be wild). Astral dust ignores productivity, so a good chord
-- means less dust per item.
--
-- Shown like the shadow realm's success chance: an alt-mode label (x1 .. x5)
-- over every astral crafter. Hovering one draws every chord nearby, each as
-- its own little star shape, the hovered machine's chord bright and the rest
-- faint. Constellations (chords linked into bigger, named shapes) come later.
--
-- Applied with LuaEntity::local_effect (no hidden beacons), like stability.

local events = require("scripts.events")
local realms = require("scripts.realms")
local shared = require("prototypes.shared")

local constellations = {}

local LINK_REACH = 6              -- tiles between footprints for two stars to link
local CHORD_MAX = shared.ASTRAL_CHORD_MAX
local SHOW_RADIUS = 40            -- tiles around the hovered machine whose chords are drawn

-- Per-recipe bonus per extra note (prototypes/shared.lua). Recipes with a
-- weight above 0 get a label; the rest are supporting notes.
local WEIGHTS = shared.ASTRAL_CHORD_WEIGHTS
local OTHER = shared.ASTRAL_CHORD_WEIGHT_OTHER or 0
local function weight(recipe)
  if not recipe then return 0 end
  return WEIGHTS[recipe] or OTHER
end
local ASTRAL = setmetatable({}, { __index = function(_, recipe) return weight(recipe) > 0 or nil end })
constellations.ASTRAL = ASTRAL
constellations.weight = weight

local CRAFTERS = { ["assembling-machine"] = true, ["furnace"] = true }
local NOT_STARS = { ["wpr-star-sieve"] = true }      -- gatherers aren't notes in a chord
local CRAFTER_LIST = { "assembling-machine", "furnace" }

local GOLD = { 1.0, 0.82, 0.38 }
local PALE = { 1.0, 0.93, 0.74 }
local DIM = { 0.62, 0.60, 0.66 }

---------------------------------------------------------------------------
-- Storage
--   storage.astral_machines[unit] = { entity, recipe, seq, label }
--   storage.chords[id] = { id, members = { unit, ... } (in join order) }
--   storage.chord_of[unit] = chord id
---------------------------------------------------------------------------

local function stars()
  storage.astral_machines = storage.astral_machines or {}
  return storage.astral_machines
end

local function chords()
  storage.chords = storage.chords or {}
  storage.chord_of = storage.chord_of or {}
  return storage.chords, storage.chord_of
end

local function next_id(key)
  storage[key] = (storage[key] or 0) + 1
  return storage[key]
end

local function recipe_name(machine)
  local ok, r = pcall(function() return machine.get_recipe() end)
  if ok and r then return r.name end
  if machine.type == "furnace" then
    local ok2, prev = pcall(function() return machine.previous_recipe end)
    if ok2 and prev and prev.name then
      return type(prev.name) == "string" and prev.name or prev.name.name
    end
  end
  return nil
end

local function box_of(entity)
  local b = entity.bounding_box
  return b.left_top.x, b.left_top.y, b.right_bottom.x, b.right_bottom.y
end

local function is_star(entity)
  return entity and entity.valid and CRAFTERS[entity.type] and not realms.HIDDEN[entity.name]
    and not NOT_STARS[entity.name] and realms.is_astral(entity.surface)
end

-- Stars linked to this one: close by and on a different recipe (both set).
local function links(machine, ignore)
  local mine = recipe_name(machine)
  if not mine then return {} end
  local x0, y0, x1, y1 = box_of(machine)
  local d = LINK_REACH
  local out = {}
  for _, o in pairs(machine.surface.find_entities_filtered({
    area = { { x0 - d, y0 - d }, { x1 + d, y1 + d } }, type = CRAFTER_LIST, force = machine.force,
  })) do
    if o ~= machine and o ~= ignore and not realms.HIDDEN[o.name] and not NOT_STARS[o.name] then
      local theirs = recipe_name(o)
      if theirs and theirs ~= mine then out[#out + 1] = o end
    end
  end
  return out
end
constellations.links = links

---------------------------------------------------------------------------
-- Labels and bonuses
---------------------------------------------------------------------------

local function chord_size(unit)
  local all, of = chords()
  local ch = all[of[unit] or 0]
  return ch and #ch.members or 1
end

-- Productivity this machine earns from its chord: its recipe's weight per extra note.
local function bonus_for(machine)
  return (chord_size(machine.unit_number) - 1) * weight(recipe_name(machine))
end

local function set_effect(machine, productivity)
  pcall(function()
    local now = machine.local_effect or {}
    if math.abs((now.productivity or 0) - productivity) > 1e-6 then
      machine.local_effect = productivity > 0 and { productivity = productivity } or nil
    end
  end)
end

local function destroy_label(rec)
  local obj = rec.label and rendering.get_object_by_id(rec.label)
  if obj and obj.valid then obj.destroy() end
  rec.label = nil
end

-- Alt-mode label: the output multiplier, x1 (dim), up to x5 (gold). Only on
-- recipes that earn a bonus (weight above 0); a fractional one shows x1.2 etc.
local function update_star(rec)
  local machine = rec.entity
  if not (machine and machine.valid) then return end
  local productivity = bonus_for(machine)
  set_effect(machine, productivity)
  if not ASTRAL[recipe_name(machine) or ""] then destroy_label(rec); return end
  local mult = 1 + productivity
  local colour = mult >= CHORD_MAX - 0.01 and GOLD or (mult > 1.01 and PALE or DIM)
  local text = math.abs(mult - math.floor(mult + 0.5)) < 0.05 and ("×" .. math.floor(mult + 0.5))
               or string.format("×%.1f", mult)
  local obj = rec.label and rendering.get_object_by_id(rec.label)
  if obj and obj.valid then
    obj.text = text
    obj.color = colour
  else
    obj = rendering.draw_text({
      text = text, surface = machine.surface, target = { entity = machine, offset = { 0, 0.55 } },
      color = colour, scale = 1.3, alignment = "center", vertical_alignment = "middle",
      only_in_alt_mode = true, scale_with_zoom = false,
    })
    rec.label = obj.id
  end
end

local function update_chord(id)
  local all = chords()
  local ch = all[id]
  if not ch then return end
  local reg = stars()
  for _, unit in pairs(ch.members) do
    local rec = reg[unit]
    if rec then update_star(rec) end
  end
end

---------------------------------------------------------------------------
-- Forming and breaking chords
---------------------------------------------------------------------------

local function has_recipe(ch, recipe)
  local reg = stars()
  for _, unit in pairs(ch.members) do
    local rec = reg[unit]
    if rec and rec.recipe == recipe then return true end
  end
  return false
end

-- The oldest unfinished chord this machine is linked to that lacks its recipe.
local function chord_to_join(rec, except)
  local all, of = chords()
  local best
  for _, o in pairs(links(rec.entity)) do
    local id = of[o.unit_number]
    local ch = id and id ~= except and all[id]
    if ch and #ch.members < CHORD_MAX and not has_recipe(ch, rec.recipe) and (not best or id < best) then
      best = id
    end
  end
  return best
end

-- Put a machine (with a recipe, in no chord) into a chord. Returns the chord's id.
local function join(rec)
  local all, of = chords()
  local unit = rec.entity.unit_number
  local id = chord_to_join(rec)
  if id then
    table.insert(all[id].members, unit)
  else
    id = next_id("chord_next")
    all[id] = { id = id, members = { unit } }
  end
  of[unit] = id
  return id
end

-- Take a machine out of its chord. The chord breaks up and the machines left
-- re-form in the order they were built. Returns the chords that changed.
local function leave(unit)
  local all, of = chords()
  local id = of[unit]
  of[unit] = nil
  local touched = {}
  local ch = id and all[id]
  if not ch then return touched end
  all[id] = nil
  local reg = stars()
  local rest = {}
  for _, u in pairs(ch.members) do
    if u ~= unit then
      of[u] = nil
      local rec = reg[u]
      if rec and rec.entity and rec.entity.valid and rec.recipe then rest[#rest + 1] = rec end
    end
  end
  table.sort(rest, function(a, b) return (a.seq or 0) < (b.seq or 0) end)
  for _, rec in ipairs(rest) do touched[join(rec)] = true end
  return touched
end

-- A machine alone in its chord tries to join an unfinished one beside it.
local function seek(rec)
  local all, of = chords()
  local unit = rec.entity.unit_number
  local own = of[unit]
  if not (own and all[own] and #all[own].members == 1) then return nil end
  local id = chord_to_join(rec, own)
  if not id then return nil end
  all[own] = nil
  table.insert(all[id].members, unit)
  of[unit] = id
  return id
end

-- Bring one machine up to date: recipe changes, joining, seeking. Refreshes
-- the bonus and label of every machine whose chord changed.
local function process(rec)
  local machine = rec.entity
  local unit = machine.unit_number
  local _, of = chords()
  local recipe = recipe_name(machine)
  local touched = {}
  if recipe ~= rec.recipe then
    if of[unit] then for id in pairs(leave(unit)) do touched[id] = true end end
    rec.recipe = recipe
    if recipe then touched[join(rec)] = true end
  elseif recipe and not of[unit] then
    touched[join(rec)] = true
  elseif recipe then
    local id = seek(rec)
    if id then touched[id] = true end
  end
  for id in pairs(touched) do update_chord(id) end
  update_star(rec)
end

local function register(machine)
  local reg = stars()
  local rec = reg[machine.unit_number]
  if not rec then
    rec = { entity = machine, seq = next_id("star_next") }
    reg[machine.unit_number] = rec
    storage.astral_sweep = nil          -- new key: restart the sweep so next() stays valid
  end
  return rec
end

local function forget(unit)
  local reg = stars()
  local rec = reg[unit]
  local touched = leave(unit)
  if rec then destroy_label(rec) end
  reg[unit] = nil
  storage.astral_sweep = nil
  for id in pairs(touched) do update_chord(id) end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

-- Recipe changes have no event: sweep a few astral machines every tick.
local SWEEP_PER_TICK = 20
events.on(defines.events.on_tick, function()
  local reg = storage.astral_machines
  if not reg then return end
  local key = storage.astral_sweep
  for _ = 1, SWEEP_PER_TICK do
    local rec
    key, rec = next(reg, key)
    if key == nil then break end
    if rec.entity and rec.entity.valid then
      process(rec)
    else
      forget(key)
      key = nil                     -- the table changed under us: restart the sweep
      break
    end
  end
  storage.astral_sweep = key
end)

local function on_built(entity, player)
  if not is_star(entity) then return end
  local rec = register(entity)
  process(rec)
  if player and ASTRAL[recipe_name(entity) or ""] then
    player.create_local_flying_text({ text = string.format("×%g", 1 + bonus_for(entity)), position = entity.position })
  end
end

local function on_removed(entity)
  if not is_star(entity) then return end
  forget(entity.unit_number)
end

events.on(defines.events.on_built_entity, function(e) on_built(e.entity, game.get_player(e.player_index)) end)
events.on(defines.events.on_robot_built_entity, function(e) on_built(e.entity) end)
events.on(defines.events.script_raised_built, function(e) on_built(e.entity) end)
events.on(defines.events.script_raised_revive, function(e) on_built(e.entity) end)
events.on(defines.events.on_entity_cloned, function(e) on_built(e.destination) end)
events.on(defines.events.on_player_mined_entity, function(e) on_removed(e.entity) end)
events.on(defines.events.on_robot_mined_entity, function(e) on_removed(e.entity) end)
events.on(defines.events.on_entity_died, function(e) on_removed(e.entity) end)
events.on(defines.events.script_raised_destroy, function(e) on_removed(e.entity) end)

-- Pasting settings or picking a recipe in the GUI: update at once instead of
-- waiting for the sweep.
local function touched_now(entity)
  if not is_star(entity) then return end
  process(register(entity))
end
events.on(defines.events.on_entity_settings_pasted, function(e) touched_now(e.destination) end)
events.on(defines.events.on_gui_closed, function(e) touched_now(e.entity) end)

-- Start over from what's built (mod updated): every astral crafter joins in
-- the order it was built (unit numbers rise with build order).
local function rebuild_all()
  for _, rec in pairs(storage.astral_machines or {}) do destroy_label(rec) end
  storage.astral_machines, storage.chords, storage.chord_of = {}, {}, {}
  storage.astral_sweep = nil
  local list = {}
  for _, surface in pairs(game.surfaces) do
    if realms.is_astral(surface) then
      for _, m in pairs(surface.find_entities_filtered({ type = CRAFTER_LIST })) do
        if not realms.HIDDEN[m.name] and not NOT_STARS[m.name] then list[#list + 1] = m end
      end
    end
  end
  table.sort(list, function(a, b) return (a.unit_number or 0) < (b.unit_number or 0) end)
  for _, m in ipairs(list) do register(m) end
  for _, m in ipairs(list) do process(stars()[m.unit_number]) end
  for id in pairs(storage.chords) do update_chord(id) end
end
events.on_configuration_changed(rebuild_all)

---------------------------------------------------------------------------
-- Hover: draw every chord nearby, the hovered machine's bright.
---------------------------------------------------------------------------

local function clear_lines(player_index)
  local marks = storage.constellation_marks and storage.constellation_marks[player_index]
  if not marks then return end
  for _, id in pairs(marks) do
    local obj = rendering.get_object_by_id(id)
    if obj and obj.valid then obj.destroy() end
  end
  storage.constellation_marks[player_index] = nil
end

local function dist2(a, b)
  local dx, dy = a.position.x - b.position.x, a.position.y - b.position.y
  return dx * dx + dy * dy
end

events.on(defines.events.on_selected_entity_changed, function(e)
  clear_lines(e.player_index)
  local player = game.get_player(e.player_index)
  local start = player and player.selected
  if not is_star(start) then return end
  local all, of = chords()
  local mine = of[start.unit_number]
  if not mine then return end
  -- chords with a machine near the hovered one
  local shown = {}
  for _, m in pairs(start.surface.find_entities_filtered({
    position = start.position, radius = SHOW_RADIUS, type = CRAFTER_LIST, force = start.force,
  })) do
    local id = of[m.unit_number]
    if id and all[id] then shown[id] = true end
  end
  local reg = stars()
  local ids = {}
  for id in pairs(shown) do
    local bright = id == mine
    local members = {}
    for _, unit in ipairs(all[id].members) do
      local rec = reg[unit]
      if rec and rec.entity and rec.entity.valid then members[#members + 1] = rec.entity end
    end
    -- lines: each machine to the nearest one that joined before it (a little tree)
    for i = 2, #members do
      local best, bd
      for j = 1, i - 1 do
        local d = dist2(members[i], members[j])
        if not bd or d < bd then best, bd = members[j], d end
      end
      local line = rendering.draw_line({
        color = bright and { 1.0, 0.85, 0.5, 0.9 } or { 0.85, 0.75, 0.55, 0.3 },
        width = bright and 3 or 1, from = members[i], to = best,
        surface = start.surface, players = { player }, draw_on_ground = false,
      })
      ids[#ids + 1] = line.id
    end
    local full = #members >= 2
    for _, m in ipairs(members) do
      local astral = ASTRAL[recipe_name(m) or ""]
      local lit = full and astral
      local alpha = bright and 1 or 0.4
      local star = rendering.draw_circle({
        color = lit and { 1.0, 0.9, 0.55, 0.95 * alpha } or { 0.6, 0.58, 0.66, 0.8 * alpha },
        radius = bright and (lit and 0.32 or 0.22) or 0.16, filled = true, target = m,
        surface = m.surface, players = { player },
      })
      ids[#ids + 1] = star.id
      if lit and bright then
        local halo = rendering.draw_circle({
          color = { 1.0, 0.8, 0.4, 0.35 }, radius = 0.55, width = 2, filled = false, target = m,
          surface = m.surface, players = { player },
        })
        ids[#ids + 1] = halo.id
      end
    end
  end
  storage.constellation_marks = storage.constellation_marks or {}
  storage.constellation_marks[e.player_index] = ids
end)

commands.add_command("realms-chord", "Show the selected astral machine's chord and bonus.", function(cmd)
  local player = game.get_player(cmd.player_index)
  local m = player and player.selected
  if not is_star(m) then
    if player then player.print("Hover over an astral realm assembler, chemical plant or furnace first.") end
    return
  end
  local all, of = chords()
  local ch = all[of[m.unit_number] or 0]
  if not ch then player.print("Not in a chord yet (no recipe set?).") return end
  local names = {}
  for _, unit in ipairs(ch.members) do
    local rec = stars()[unit]
    names[#names + 1] = rec and rec.recipe or "?"
  end
  player.print("chord #" .. ch.id .. " of " .. #ch.members .. ": " .. table.concat(names, ", ")
    .. "; this machine's productivity +" .. math.floor(bonus_for(m) * 100 + 0.5) .. "%")
end)

return constellations
