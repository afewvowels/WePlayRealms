-- Stability: how often a shadow realm craft succeeds.
--
-- Every shadow recipe succeeds SHADOW_SUCCESS (20%) of the time; the recipe's
-- result carries that chance. Stability raises it with a productivity effect on
-- the machine itself (LuaEntity::local_effect: no hidden beacons, so Space
-- Exploration's one-beacon rule is untouched). +100% productivity doubles the
-- yield, so it turns 20% into 40%.
--
-- Alignment (this file): a shadow machine with working buildings directly
-- above it in the normal realm gains up to +20 points of success (20% -> 40%),
-- scaled by how much of its footprint those buildings cover. A building above
-- only counts while it's working (crafting, smelting, researching, mining...),
-- plus a short grace period after it stops, so brief pauses like waiting for
-- ingredients don't make the bonus flicker. Chests, belts, walls and other
-- things that never "work" don't count. The "matching" setting (hard mode)
-- only counts buildings of the same kind (an assembler above an assembler).
-- Stability Pylons: every shadow machine within a pylon's coverage gains +20
-- points too (one pylon is enough; more don't stack). Research comes later.
--
-- Interference: shadow machines running the same recipe resonate and unsettle
-- each other. Every neighbouring shadow crafter on the same recipe (facing it,
-- not diagonally, up to 6 tiles out but only as far as the first crafter in
-- that direction) takes 5 points off its success bonus. Mix recipes (sushi
-- belts, zig-zag rows). The penalty eats into bonuses; it can't push a machine
-- below the base 20% (Factorio doesn't allow negative productivity).
-- Storms: exposed machines (no pylon cover, cell storming and not held calm)
-- get +30 points and +50% speed instead of a pylon's +20, and take arcs.
-- Storm recipes (Storm-charged Core) only run exposed.
--
-- Alignment works the other way too: a machine in the normal realm with
-- working shadow buildings beneath it draws on the shadow realm's latent
-- energy: up to 30% less power, scaled by how much of its footprint is
-- covered. With a perfect match (one working shadow building with exactly the
-- same footprint, not a bigger one) it also runs 10% faster.

local events = require("scripts.events")
local realms = require("scripts.realms")
local shared = require("prototypes.shared")   -- numbers shared with the prototypes
local geom = require("scripts.coverage")
local cells = require("scripts.cells")

local stability = {}

local SHADOW_SUCCESS = shared.SHADOW_SUCCESS   -- 20%
local ALIGN_BONUS = 0.2           -- extra success chance at full coverage
local PYLON = "wpr-stability-pylon"
local PYLON_BONUS = 0.2           -- extra success chance inside a pylon's coverage
-- Storms: a shadow machine exposed to a raging storm (its cell is storming, not
-- calmed by a braced anchor pair, and it isn't under a pylon's cover) draws on
-- the surge of latent energy: more success than a pylon would give, and it runs
-- faster, but arcs can strike it. Pylon cover switches this off (+20 instead).
local STORM_BONUS = 0.3           -- extra success chance when exposed
local STORM_SPEED = 0.5           -- +50% crafting speed when exposed
-- Recipes that only run exposed to a storm.
local STORM_RECIPES = { ["wpr-storm-charged-core"] = true }

local R, S = shared.PYLON_RANGE, shared.PYLON_STRIKE
local G = R + S

-- Pylons that can affect coverage at a point: anything whose grown circle, or a
-- neighbour of it, could reach (3 grown radii).
local function pylons_near(surface, force, position, ignore)
  local c = {}
  for _, p in pairs(surface.find_entities_filtered({ name = PYLON, position = position, radius = 3 * G, force = force })) do
    if p ~= ignore then c[#c + 1] = { x = p.position.x, y = p.position.y } end
  end
  return c
end

-- Is the machine's centre inside the pylons' combined coverage (ignoring one being removed)?
function stability.pylon_covered(machine, ignore)
  local c = pylons_near(machine.surface, machine.force, machine.position, ignore)
  if #c == 0 then return false end
  return geom.covered(c, machine.position.x, machine.position.y, R, S)
end

-- Shadow machines that run lossy recipes.
local CRAFTERS = { ["assembling-machine"] = true, ["furnace"] = true }
local CRAFTER_LIST = { "assembling-machine", "furnace" }

-- Normal realm machines that gain from a shadow realm below.
local SURFACE_POWER = 0.3         -- energy use cut at full coverage
local SURFACE_SPEED = 0.1         -- speed bonus for a perfect footprint match
local SURFACE = { ["assembling-machine"] = true, ["furnace"] = true, ["lab"] = true, ["mining-drill"] = true,
                  ["rocket-silo"] = true }
local SURFACE_LIST = { "assembling-machine", "furnace", "lab", "mining-drill", "rocket-silo" }

-- Things above that don't count as a building to align with.
local NOT_BUILDINGS = {
  ["character"] = true, ["car"] = true, ["spider-vehicle"] = true, ["locomotive"] = true,
  ["cargo-wagon"] = true, ["fluid-wagon"] = true, ["artillery-wagon"] = true,
  ["entity-ghost"] = true, ["tile-ghost"] = true, ["item-entity"] = true, ["item-request-proxy"] = true,
  ["corpse"] = true, ["character-corpse"] = true, ["resource"] = true, ["simple-entity"] = true,
  ["tree"] = true, ["fish"] = true, ["cliff"] = true, ["unit"] = true, ["unit-spawner"] = true,
  ["projectile"] = true, ["sticker"] = true, ["fire"] = true, ["smoke-with-trigger"] = true,
  ["construction-robot"] = true, ["logistic-robot"] = true, ["combat-robot"] = true,
  ["electric-pole"] = true,
}

-- Is a building above working? Remembered per building, so a short pause
-- (under GRACE ticks) still counts.
local GRACE = 5 * 60
local WORKING = defines.entity_status.working

local function working(entity)
  local ok, crafting = pcall(function() return entity.is_crafting() end)
  if ok and crafting then return true end
  local ok2, status = pcall(function() return entity.status end)
  return ok2 and status == WORKING
end

local function active(entity)
  local seen = storage.align_active
  if not seen then seen = {}; storage.align_active = seen end
  local id = entity.unit_number
  if not id then return false end
  if working(entity) then seen[id] = game.tick; return true end
  local last = seen[id]
  if last and game.tick - last <= GRACE then return true end
  seen[id] = nil
  return false
end

local function matching_only()
  local s = settings.global["wpr-alignment-matching"]
  return s and s.value == true
end

local function box_of(entity)
  local b = entity.bounding_box
  return b.left_top.x, b.left_top.y, b.right_bottom.x, b.right_bottom.y
end

-- How a machine lines up with working buildings in another realm: the share
-- (0..1) of its footprint they cover, whether one of them has exactly the same
-- footprint, and whether anything at all (working or not) is there.
local function line_up(machine, other, ignore)
  local x0, y0, x1, y1 = box_of(machine)
  local area = (x1 - x0) * (y1 - y0)
  if area <= 0 then return 0, false, false end
  local matching = matching_only()
  local covered, exact, any = 0, false, false
  for _, o in pairs(other.find_entities_filtered({ area = { { x0, y0 }, { x1, y1 } }, force = machine.force })) do
    if o ~= ignore and not NOT_BUILDINGS[o.type] and not realms.HIDDEN[o.name] and (not matching or o.type == machine.type) then
      any = true
      if active(o) then
        local ax0, ay0, ax1, ay1 = box_of(o)
        local w = math.min(x1, ax1) - math.max(x0, ax0)
        local h = math.min(y1, ay1) - math.max(y0, ay0)
        if w > 0 and h > 0 then covered = covered + w * h end
        if math.abs(ax0 - x0) < 0.05 and math.abs(ay0 - y0) < 0.05
           and math.abs(ax1 - x1) < 0.05 and math.abs(ay1 - y1) < 0.05 then exact = true end
      end
    end
  end
  return math.min(1, covered / area), exact, any
end

-- Share (0..1) of a shadow machine's footprint covered by working buildings in the realm above.
function stability.alignment(machine, ignore)
  local world = realms.world_of(machine.surface)
  if not world or world == machine.surface then return 0 end
  local share = line_up(machine, world, ignore)
  return share
end

local function set_effect(machine, effect)
  local ok, err = pcall(function()
    local now = machine.local_effect or {}
    local same = true
    for _, k in pairs({ "productivity", "consumption", "speed" }) do
      if math.abs((now[k] or 0) - (effect and effect[k] or 0)) > 1e-6 then same = false end
    end
    if not same then machine.local_effect = effect end
  end)
  if not ok and not stability.warned then
    stability.warned = true
    game.print("[WePlay: Realms] couldn't set a machine's alignment bonus: " .. tostring(err))
  end
end

-- A normal realm machine above the shadow realm: less power, and more speed
-- for a perfect match. Returns the share covered (nil if nothing is below).
local function refresh_surface(machine, ignore)
  local shadow = realms.get_paired_surface(machine.surface)
  if not (shadow and realms.is_shadow(shadow)) then return nil end
  local share, exact, any = line_up(machine, shadow, ignore)
  local effect
  if share > 0 then
    effect = { consumption = -SURFACE_POWER * share }
    if exact then effect.speed = SURFACE_SPEED end
  end
  set_effect(machine, effect)
  return any and share or nil, exact
end

local INTERFERENCE = 0.05        -- success points lost per same-recipe neighbour
local INTERFERENCE_REACH = 6      -- tiles to look out from each side; stops at the first crafter
local INTERFERENCE_ICON = "wpr-interference-c"   -- alt-mode icon, one per neighbour (a, b or c)

-- The recipe a crafter is set to (a furnace: the last one it ran).
local function current_recipe(machine)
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

-- Neighbouring shadow crafters on the same recipe: facing this one (their
-- footprints overlap along one axis), looking up to INTERFERENCE_REACH tiles
-- out on each side but only as far as the first crafter. So the same recipe
-- across a belt lane clashes, while a different recipe in between shields it:
-- zig-zag rows of alternating recipes (the basic astral constellation) are free.
local function interference(machine, ignore, list)
  local recipe = current_recipe(machine)
  if not recipe then return 0 end
  local x0, y0, x1, y1 = box_of(machine)
  local d = INTERFERENCE_REACH
  -- In each of the four directions, only the first crafter facing it counts:
  -- the look stops at the nearest one, so a different recipe in between
  -- (or across a belt) shields it from the same recipe further on.
  local nearest = { {}, {}, {}, {} }      -- right, left, down, up: { gap = , list = {} }
  for _, o in pairs(machine.surface.find_entities_filtered({
    area = { { x0 - d, y0 - d }, { x1 + d, y1 + d } }, type = CRAFTER_LIST, force = machine.force,
  })) do
    if o ~= machine and o ~= ignore then
      local ox0, oy0, ox1, oy1 = box_of(o)
      local across_x = math.min(x1, ox1) - math.max(x0, ox0) > 0.05     -- share a column span
      local across_y = math.min(y1, oy1) - math.max(y0, oy0) > 0.05     -- share a row span
      local dir, gap
      if across_y and ox0 >= x1 - 0.05 then dir, gap = 1, ox0 - x1
      elseif across_y and ox1 <= x0 + 0.05 then dir, gap = 2, x0 - ox1
      elseif across_x and oy0 >= y1 - 0.05 then dir, gap = 3, oy0 - y1
      elseif across_x and oy1 <= y0 + 0.05 then dir, gap = 4, y0 - oy1 end
      if dir and gap <= d + 0.05 then
        local slot = nearest[dir]
        if not slot.gap or gap < slot.gap - 0.05 then
          slot.gap, slot.list = gap, { o }
        elseif math.abs(gap - slot.gap) <= 0.05 then
          slot.list[#slot.list + 1] = o                                -- side by side at the same distance
        end
      end
    end
  end
  local n = 0
  for _, slot in pairs(nearest) do
    for _, o in pairs(slot.list or {}) do
      if current_recipe(o) == recipe then
        n = n + 1
        if list then list[#list + 1] = o end
      end
    end
  end
  return n
end
stability.interference = interference

-- Is this shadow machine out in a raging storm (and not under a pylon's cover)?
function stability.exposed(machine, ignore, covered)
  if covered == nil then covered = stability.pylon_covered(machine, ignore) end
  if covered or not cells.is_storming then return false end
  local seed = cells.at(machine.surface, machine.position)
  local world = realms.world_of(machine.surface)
  if not (seed and world) then return false end
  if not cells.is_storming(world, seed.id) then return false end
  if cells.cell_braced and cells.cell_braced(world, seed.id) then return false end   -- held calm
  return true
end

local function set_disabled(machine, flag)
  local ok = pcall(function()
    if machine.disabled_by_script ~= flag then machine.disabled_by_script = flag end
  end)
  if not ok then pcall(function() machine.active = not flag end) end
end

function stability.refresh(machine, ignore)
  if not (machine and machine.valid) then return 0 end
  if realms.is_world(machine.surface) and SURFACE[machine.type] then
    local share, exact = refresh_surface(machine, ignore)
    if share then
      stability.update_label(machine, share, exact)
    else
      stability.forget(machine)                                -- nothing below: stop sweeping it
    end
    return share or 0, exact
  end
  if not CRAFTERS[machine.type] then return 0 end
  if not realms.is_shadow(machine.surface) then return 0 end
  if machine.name == "wpr-umbral-condenser" then return 0 end   -- not lossy: scripts/ether.lua runs it
  local align = stability.alignment(machine, ignore)
  local bonus = ALIGN_BONUS * align                          -- extra success chance
  local covered = stability.pylon_covered(machine, ignore)
  local exposed = stability.exposed(machine, ignore, covered)
  if covered then bonus = bonus + PYLON_BONUS elseif exposed then bonus = bonus + STORM_BONUS end
  local clash = interference(machine, ignore)
  bonus = math.max(0, bonus - INTERFERENCE * clash)          -- can't go below the base chance
  local productivity = bonus / SHADOW_SUCCESS                -- as a productivity effect
  local effect = {}
  if productivity > 0 then effect.productivity = productivity end
  if exposed then effect.speed = STORM_SPEED end
  set_effect(machine, next(effect) and effect or nil)
  set_disabled(machine, STORM_RECIPES[current_recipe(machine) or ""] and not exposed or false)
  if stability.update_label then stability.update_label(machine, nil, nil, clash) end
  return align, clash
end

-- Shadow crafters near this one (their interference with it changed).
local function refresh_neighbours(machine, ignore)
  local x0, y0, x1, y1 = box_of(machine)
  local d = INTERFERENCE_REACH + 0.1
  for _, o in pairs(machine.surface.find_entities_filtered({
    area = { { x0 - d, y0 - d }, { x1 + d, y1 + d } }, type = CRAFTER_LIST, force = machine.force,
  })) do
    if o ~= machine then stability.refresh(o, ignore) end
  end
end

---------------------------------------------------------------------------
-- The real success chance, with every bonus: alignment, modules, beacons,
-- research. Productivity is how Factorio applies them, but the number players
-- care about is "how often does a craft succeed", so we show that instead:
-- base x (1 + productivity), capped where the recipe's productivity caps.
---------------------------------------------------------------------------

local function recipe_of(machine)
  local ok, r = pcall(function() return machine.get_recipe() end)
  if ok and r then return r end
  if machine.type == "furnace" then
    local ok2, prev = pcall(function() return machine.previous_recipe end)
    if ok2 and prev and prev.name then
      local name = type(prev.name) == "string" and prev.name or prev.name.name
      return machine.force.recipes[name]
    end
  end
  return nil
end

-- Success chance 0..1 for this machine's current recipe, or nil if it isn't a lossy shadow recipe.
function stability.success(machine)
  local recipe = recipe_of(machine)
  if not (recipe and recipe.name:sub(1, 4) == "wpr-") then return nil end
  local prod = 0
  local ok, effects = pcall(function() return machine.effects end)
  if ok and effects and effects.productivity then prod = prod + effects.productivity end
  -- in case effects doesn't include our local_effect, count it (never twice)
  local okl, loc = pcall(function() return machine.local_effect end)
  local mine = okl and loc and loc.productivity or 0
  if mine > 0 and prod < mine - 1e-6 then prod = prod + mine end
  prod = prod + (recipe.productivity_bonus or 0)
  local cap = 3
  pcall(function() cap = recipe.prototype.maximum_productivity or cap end)
  prod = math.max(0, math.min(prod, cap))
  return math.min(1, SHADOW_SUCCESS * (1 + prod))
end

local function success_pct(align, machine)
  local chance = machine and stability.success(machine)
  if chance then return math.floor(chance * 100 + 0.5) end
  return math.floor((SHADOW_SUCCESS + ALIGN_BONUS * align) * 100 + 0.5)
end

-- Alt-mode labels: every shadow machine shows its success chance over it.
local function label_colour(chance)
  if chance >= 0.6 then return { 0.55, 1.0, 0.75 } end
  if chance >= 0.4 then return { 0.85, 0.75, 1.0 } end
  return { 1.0, 0.7, 0.75 }
end

local function machines()
  storage.shadow_machines = storage.shadow_machines or {}
  return storage.shadow_machines
end

function stability.forget(machine)
  local reg = machines()
  local rec = reg[machine.unit_number]
  if not rec then return end
  for _, id in pairs({ rec.label, rec.label2 }) do
    local obj = rendering.get_object_by_id(id)
    if obj and obj.valid then obj.destroy() end
  end
  reg[machine.unit_number] = nil
  storage.shadow_sweep = nil
end

function stability.update_label(machine, share, exact, clash)
  if not (machine and machine.valid) then return end
  local reg = machines()
  local rec = reg[machine.unit_number]
  if not rec then
    rec = { entity = machine }
    reg[machine.unit_number] = rec
    storage.shadow_sweep = nil          -- new key: restart the sweep so next() stays valid
  end
  local obj = rec.label and rendering.get_object_by_id(rec.label)
  if share then
    -- a normal realm machine: power on the first line (any coverage), speed on
    -- a second line below it (perfect match only). The first line sits where
    -- the shadow realm's success label does, clear of the recipe icon
    -- same colours as the shadow labels: pink, lavender, green for a power
    -- saving under 15%, 15 to 29%, and the full 30%; speed is all or nothing,
    -- so always green
    local GREEN, LAVENDER, PINK = { 0.55, 1.0, 0.75 }, { 0.85, 0.75, 1.0 }, { 1.0, 0.7, 0.75 }
    local saving = math.floor(SURFACE_POWER * share * 100 + 0.5)
    local power_colour = saving >= 30 and GREEN or (saving >= 15 and LAVENDER or PINK)
    local function line(key, wanted, text, dy, colour)
      local o = rec[key] and rendering.get_object_by_id(rec[key])
      if not wanted then
        if o and o.valid then o.destroy() end
        rec[key] = nil
        return
      end
      if o and o.valid then
        o.text = text
        o.color = colour
        o.target = { entity = machine, offset = { 0, dy } }   -- (labels from 0.4.25 sat lower)
      else
        o = rendering.draw_text({
          text = text, surface = machine.surface, target = { entity = machine, offset = { 0, dy } },
          color = colour, scale = 1.0, alignment = "center", vertical_alignment = "middle",
          only_in_alt_mode = true, scale_with_zoom = false,
        })
        rec[key] = o.id
      end
    end
    line("label", share > 0, { "wpr-message.surface-label", saving, "" }, 0.55, power_colour)
    line("label2", share > 0 and exact, { "wpr-message.surface-label-speed-line", math.floor(SURFACE_SPEED * 100 + 0.5) }, 0.95, GREEN)
    return
  end
  local chance = stability.success(machine)
  -- second line: interference from same-recipe neighbours, when there is any
  local warn = rec.label2 and rendering.get_object_by_id(rec.label2)
  if chance and (clash or 0) > 0 then
    local text2 = string.rep("[img=" .. INTERFERENCE_ICON .. "]", clash)
    if warn and warn.valid and not rec.rich then warn.destroy(); warn = nil end   -- (text labels from 0.4.31)
    if warn and warn.valid then
      warn.text = text2
    else
      warn = rendering.draw_text({
        text = text2, surface = machine.surface, target = { entity = machine, offset = { 0, 0.95 } },
        color = { 1, 1, 1 }, scale = 0.9, alignment = "center", vertical_alignment = "middle",
        only_in_alt_mode = true, scale_with_zoom = false, use_rich_text = true,
      })
      rec.label2 = warn.id
      rec.rich = true
    end
  elseif warn and warn.valid and clash ~= nil then
    warn.destroy()
    rec.label2 = nil
  end
  if not chance then
    if obj and obj.valid then obj.destroy() end
    rec.label = nil
    return
  end
  local text = { "wpr-message.success-label", math.floor(chance * 100 + 0.5) }
  if obj and obj.valid then
    obj.text = text
    obj.color = label_colour(chance)
  else
    obj = rendering.draw_text({
      text = text, surface = machine.surface, target = { entity = machine, offset = { 0, 0.55 } },
      color = label_colour(chance), scale = 1.1, alignment = "center", vertical_alignment = "middle",
      only_in_alt_mode = true, scale_with_zoom = false,
    })
    rec.label = obj.id
  end
end

-- Modules, beacons, research, recipe changes and whether the buildings above
-- are working have no event: sweep a few machines every tick, recalculating
-- each one's bonus and label, so they're fresh within a second or two.
local SWEEP_PER_TICK = 20
events.on_nth_tick(3600, function(e)      -- forget buildings that went quiet long ago
  local seen = storage.align_active
  if not seen then return end
  for id, t in pairs(seen) do if e.tick - t > GRACE then seen[id] = nil end end
end)

events.on(defines.events.on_tick, function()
  local reg = storage.shadow_machines
  if not reg then return end
  local key = storage.shadow_sweep
  for _ = 1, SWEEP_PER_TICK do
    local rec
    key, rec = next(reg, key)
    if key == nil then break end
    if rec.entity and rec.entity.valid then
      stability.refresh(rec.entity)
    else
      reg[key] = nil
      key = nil                     -- the table changed under us: restart the sweep
      break
    end
  end
  storage.shadow_sweep = key
end)

-- Shadow machines beneath an area of the normal realm. When a player built or
-- removed the thing above, tell them what it did to each machine below, so you
-- can build the shadow side first and align with it from the surface.
-- Normal realm machines above an area of the shadow realm (a shadow building
-- was built or removed under them).
local function refresh_above(shadow_entity, ignore)
  local world = realms.world_of(shadow_entity.surface)
  if not world or world == shadow_entity.surface then return end
  local x0, y0, x1, y1 = box_of(shadow_entity)
  for _, m in pairs(world.find_entities_filtered({ area = { { x0, y0 }, { x1, y1 } }, type = SURFACE_LIST })) do
    stability.refresh(m, ignore)
  end
end

local function refresh_below(world_entity, ignore, player)
  local shadow = realms.get_paired_surface(world_entity.surface)
  if not shadow or not realms.is_shadow(shadow) then return end
  local x0, y0, x1, y1 = box_of(world_entity)
  for _, m in pairs(shadow.find_entities_filtered({ area = { { x0, y0 }, { x1, y1 } }, type = CRAFTER_LIST })) do
    local align = stability.refresh(m, ignore)
    if player and player.surface == world_entity.surface then
      player.create_local_flying_text({
        text = { "wpr-message.stability-below", m.localised_name, success_pct(align, m), math.floor(align * 100 + 0.5) },
        position = m.position,
      })
    end
  end
end

-- Shadow machines a pylon can affect (its circle and the gaps it can bridge).
-- Returns how many of them are covered now.
local function refresh_around_pylon(pylon, ignore)
  local n = 0
  for _, m in pairs(pylon.surface.find_entities_filtered({
    type = CRAFTER_LIST, position = pylon.position, radius = 2 * G, force = pylon.force,
  })) do
    stability.refresh(m, ignore)
    if stability.pylon_covered(m, ignore) then n = n + 1 end
  end
  return n
end

local function return_to_owner(entity, player)
  if player and player.mine_entity(entity, true) then return end
  if entity.valid then
    entity.surface.spill_item_stack({ position = entity.position, stack = { name = entity.name, count = 1 } })
    entity.destroy()
  end
end

local function on_built(entity, player)
  if not (entity and entity.valid) then return end
  if entity.name == PYLON then
    if not realms.is_shadow(entity.surface) then
      if player then
        player.create_local_flying_text({ text = { "wpr-message.pylon-shadow-only" }, position = entity.position })
      end
      return_to_owner(entity, player)
      return
    end
    local n = refresh_around_pylon(entity)
    if player then
      player.create_local_flying_text({ text = { "wpr-message.pylon-placed", n }, position = entity.position })
    end
    return
  end
  if realms.is_shadow(entity.surface) then
    if CRAFTERS[entity.type] then
      local align, clash = stability.refresh(entity)
      refresh_neighbours(entity)
      if player then
        player.create_local_flying_text({
          text = { "wpr-message.stability", success_pct(align, entity), math.floor(align * 100 + 0.5),
                   (clash or 0) > 0 and { "wpr-message.interference", clash * 5 } or "" },
          position = entity.position,
        })
      end
    end
    if not NOT_BUILDINGS[entity.type] then refresh_above(entity) end
  elseif realms.is_world(entity.surface) and not NOT_BUILDINGS[entity.type] then
    refresh_below(entity, nil, player)
    if SURFACE[entity.type] then
      local share, exact = stability.refresh(entity)
      if player and share and share > 0 then
        player.create_local_flying_text({
          text = { "wpr-message.surface-label", math.floor(SURFACE_POWER * share * 100 + 0.5),
                   exact and { "wpr-message.surface-label-speed", math.floor(SURFACE_SPEED * 100 + 0.5) } or "" },
          position = entity.position,
        })
      end
    end
  end
end

local function on_removed(entity, player)
  if not (entity and entity.valid) then return end
  if entity.name == PYLON and realms.is_shadow(entity.surface) then
    refresh_around_pylon(entity, entity)    -- it still exists during the event: leave it out
    return
  end
  if realms.is_world(entity.surface) and not NOT_BUILDINGS[entity.type] then
    refresh_below(entity, entity, player)   -- it still exists during the event: leave it out
  end
  if realms.is_shadow(entity.surface) and not NOT_BUILDINGS[entity.type] then
    refresh_above(entity, entity)
    if CRAFTERS[entity.type] then refresh_neighbours(entity, entity) end
  end
end

events.on(defines.events.on_built_entity, function(e) on_built(e.entity, game.get_player(e.player_index)) end)
events.on(defines.events.on_robot_built_entity, function(e) on_built(e.entity) end)
events.on(defines.events.script_raised_built, function(e) on_built(e.entity) end)
events.on(defines.events.script_raised_revive, function(e) on_built(e.entity) end)
events.on(defines.events.on_entity_cloned, function(e) on_built(e.destination) end)   -- phase vessels
events.on(defines.events.on_player_mined_entity, function(e) on_removed(e.entity, game.get_player(e.player_index)) end)
events.on(defines.events.on_robot_mined_entity, function(e) on_removed(e.entity) end)
events.on(defines.events.on_entity_died, function(e) on_removed(e.entity) end)
events.on(defines.events.script_raised_destroy, function(e) on_removed(e.entity) end)

-- Recheck every shadow machine (setting changed, or the mod was updated).
local function refresh_all()
  for _, surface in pairs(game.surfaces) do
    if realms.is_shadow(surface) then
      for _, m in pairs(surface.find_entities_filtered({ type = CRAFTER_LIST })) do stability.refresh(m) end
    elseif realms.is_world(surface) then
      local below = realms.get_paired_surface(surface)
      if below and realms.is_shadow(below) then
        for _, m in pairs(surface.find_entities_filtered({ type = SURFACE_LIST })) do stability.refresh(m) end
      end
    end
  end
end
events.on_configuration_changed(refresh_all)
events.on(defines.events.on_runtime_mod_setting_changed, function(e)
  if e.setting == "wpr-alignment-matching" then refresh_all() end
end)

-- Hovering a shadow machine with interference outlines the neighbours causing
-- it, in faint red, for that player only.
local function clear_highlight(player_index)
  local h = storage.interference_marks and storage.interference_marks[player_index]
  if not h then return end
  for _, id in pairs(h) do
    local obj = rendering.get_object_by_id(id)
    if obj and obj.valid then obj.destroy() end
  end
  storage.interference_marks[player_index] = nil
end

events.on(defines.events.on_selected_entity_changed, function(e)
  clear_highlight(e.player_index)
  local player = game.get_player(e.player_index)
  local m = player and player.selected
  if not (m and m.valid and CRAFTERS[m.type] and realms.is_shadow(m.surface)) then return end
  local list = {}
  if interference(m, nil, list) == 0 then return end
  local ids = {}
  for _, o in pairs(list) do
    local b = o.bounding_box
    local fill = rendering.draw_rectangle({
      color = { 0.35, 0.05, 0.08, 0.35 }, filled = true, left_top = b.left_top, right_bottom = b.right_bottom,
      surface = o.surface, players = { player },
    })
    local edge = rendering.draw_rectangle({
      color = { 0.9, 0.25, 0.3, 0.7 }, width = 2, left_top = b.left_top, right_bottom = b.right_bottom,
      surface = o.surface, players = { player },
    })
    ids[#ids + 1] = fill.id
    ids[#ids + 1] = edge.id
  end
  storage.interference_marks = storage.interference_marks or {}
  storage.interference_marks[e.player_index] = ids
end)

commands.add_command("realms-stability", "Show how the selected shadow machine's success chance is worked out.", function(cmd)
  local player = game.get_player(cmd.player_index)
  local m = player and player.selected
  if not (m and m.valid and CRAFTERS[m.type]) then
    if player then player.print("Hover over a shadow realm assembler or furnace first.") end
    return
  end
  local function show(v) return v == nil and "nil" or serpent.line(v) end
  local recipe = recipe_of(m)
  player.print("effects: " .. show(pcall(function() return m.effects end) and m.effects))
  player.print("local_effect: " .. show(pcall(function() return m.local_effect end) and m.local_effect))
  player.print("recipe: " .. (recipe and recipe.name or "none") .. ", recipe productivity: " .. show(recipe and recipe.productivity_bonus))
  player.print("alignment: " .. math.floor(stability.alignment(m) * 100 + 0.5) .. "%, interference: "
    .. interference(m) .. " neighbour(s), success: " .. show(stability.success(m)))
end)

return stability
