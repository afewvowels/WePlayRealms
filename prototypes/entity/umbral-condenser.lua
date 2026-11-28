---------------------------------------------------------------------------
-- Umbral Condenser: stands on an ether cloud well and condenses Duskglass out
-- of it. Prototype art: the pumpjack, tinted purple.
--
-- It's an assembling machine with a fixed recipe rather than a mining drill,
-- so its Duskglass collects in its own output slot and inserters empty it (it
-- never drops onto a belt by itself). The script (scripts/ether.lua) only
-- lets it stand on a well, runs it at the well's yield, wears the well down,
-- and triples its output while its cell storms (productivity).
---------------------------------------------------------------------------
local shared = require("prototypes.shared")
local TINT = shared.TINT
local pj = data.raw["mining-drill"]["pumpjack"]

-- The pumpjack's base and moving parts as one 4-way animation, tinted.
-- Walks everything drawable in the pumpjack (base picture, animations and
-- working visualisations), picking each direction's art, and stacks it as
-- layers. Static sprites are held for the length of the animation.
local DIRS = { "north", "east", "south", "west" }

local function drawable(t)
  return type(t) == "table" and (t.filename or t.filenames or t.stripes) ~= nil
end

-- collect one direction's drawable layers from any picture-ish table.
-- Sheets (SpriteNWaySheet) hold all directions side by side: step along by the
-- direction's index.
local function collect(t, dir, index, out, in_sheet)
  if type(t) ~= "table" then return end
  if drawable(t) then
    local l = table.deepcopy(t)
    if in_sheet then
      l.x = (l.x or 0) + (l.width or l.size or 0) * index
      l.frames = nil
    end
    out[#out + 1] = l
    return
  end
  if t.layers then for _, l in pairs(t.layers) do collect(l, dir, index, out, in_sheet) end return end
  if t.sheets then for _, l in pairs(t.sheets) do collect(l, dir, index, out, true) end return end
  if t.sheet then collect(t.sheet, dir, index, out, true) return end
  if t[dir] then collect(t[dir], dir, index, out, false) return end
end

local function frame_total(l)
  return (l.frame_count or 1) * (l.repeat_count or 1)
end

local function direction_layers(dir, index)
  local raw = {}
  collect(pj.base_picture, dir, index, raw)
  local gs = pj.graphics_set or {}
  collect(gs.animation or pj.animations, dir, index, raw)
  for _, wv in pairs(gs.working_visualisations or pj.working_visualisations or {}) do
    if not wv.apply_tint and not wv.light then
      collect(wv[dir .. "_animation"] or wv.animation, dir, index, raw)
    end
  end
  local n = 1
  for _, l in pairs(raw) do if l.frame_count and l.frame_count > 1 then n = math.max(n, frame_total(l)) end end
  local layers = {}
  for _, l in pairs(raw) do
    local f = frame_total(l)
    if f <= 1 then
      l.frame_count, l.line_length, l.repeat_count = 1, nil, n
    elseif n % f == 0 then
      l.repeat_count = (l.repeat_count or 1) * (n / f)
    else
      l = nil                                       -- frame counts that don't fit: leave it out
    end
    if l then
      if not (l.draw_as_shadow or l.draw_as_light or l.blend_mode == "additive") then l.tint = TINT end
      layers[#layers + 1] = l
    end
  end
  return layers
end

local animation
local ok, err = pcall(function()
  local result = {}
  for i, d in ipairs(DIRS) do
    local layers = direction_layers(d, i - 1)
    if #layers == 0 then error("no pumpjack layers for " .. d) end
    result[d] = { layers = layers }
  end
  animation = result
end)
if not ok then
  log("[WePlay: Realms] Umbral Condenser: couldn't reuse the pumpjack art (" .. tostring(err) .. "), using the assembler's")
  log("[WePlay: Realms] pumpjack graphics: base_picture=" .. serpent.line(pj.base_picture, { comment = false, nocode = true })
      .. " graphics_set=" .. serpent.line(pj.graphics_set, { comment = false, nocode = true }))
  local am = data.raw["assembling-machine"]["assembling-machine-2"]
  animation = table.deepcopy(am.graphics_set and am.graphics_set.animation or am.animation)
end

data:extend({
  { type = "recipe-category", name = "wpr-condensing" },
  {
    type = "assembling-machine",
    name = "wpr-umbral-condenser",
    icons = { { icon = pj.icon, icon_size = pj.icon_size or 64, tint = TINT } },
    flags = { "placeable-neutral", "placeable-player", "player-creation" },
    minable = { mining_time = 0.5, result = "wpr-umbral-condenser" },
    max_health = 200,
    corpse = pj.corpse,
    dying_explosion = pj.dying_explosion,
    collision_box = pj.collision_box,
    selection_box = pj.selection_box,
    drawing_box_vertical_extension = pj.drawing_box_vertical_extension,
    damaged_trigger_effect = pj.damaged_trigger_effect,
    resistances = pj.resistances,
    crafting_categories = { "wpr-condensing" },
    crafting_speed = 1,
    fixed_recipe = "wpr-condense-duskglass",
    energy_source = { type = "electric", usage_priority = "secondary-input" },
    energy_usage = "90kW",
    module_slots = 2,
    allowed_effects = { "consumption", "speed", "productivity", "pollution" },
    graphics_set = { animation = animation },
    working_sound = pj.working_sound,
    open_sound = pj.open_sound,
    close_sound = pj.close_sound,
    impact_category = pj.impact_category,
    subgroup = "wpr-structures",
    order = "c[umbral-condenser]",
  },
  {
    type = "item",
    name = "wpr-umbral-condenser",
    icons = { { icon = pj.icon, icon_size = pj.icon_size or 64, tint = TINT } },
    subgroup = "wpr-structures",
    order = "c[umbral-condenser]",
    place_result = "wpr-umbral-condenser",
    stack_size = 20,
  },
  {
    type = "recipe",
    name = "wpr-umbral-condenser",
    enabled = true,
    energy_required = 5,
    ingredients = {
      { type = "item", name = "steel-plate", amount = 5 },
      { type = "item", name = "iron-gear-wheel", amount = 10 },
      { type = "item", name = "electronic-circuit", amount = 5 },
      { type = "item", name = "pipe", amount = 10 },
    },
    results = { { type = "item", name = "wpr-umbral-condenser", amount = 1 } },
  },
  {
    -- 1 Duskglass a second at 100% yield; the script sets the pace from the well
    type = "recipe",
    name = "wpr-condense-duskglass",
    enabled = true,
    hide_from_player_crafting = true,
    categories = { "wpr-condensing" },
    energy_required = 1,
    ingredients = {},
    results = { { type = "item", name = "wpr-duskglass", amount = 1 } },
    allow_productivity = true,
  },
})
