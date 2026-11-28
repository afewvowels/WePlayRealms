---------------------------------------------------------------------------
-- Star Sieve: hangs off an island's edge and catches Starseed drifting past in
-- the void. Slow and never runs out, so players build lots of them along the
-- coasts. Placeholder art: a brass 3x3 platform (the entity) and a truss arm
-- with a sieve ring at its tip, drawn by script reaching out over the void
-- (scripts/sieves.lua).
--
-- An assembling machine with a fixed recipe (like the Umbral Condenser), so
-- its Starseed collects in its output slot and inserters empty it.
--
-- Hanging over the void: the astral void tile only has its own collision
-- layer, wpr_astral_void, and data-final-fixes.lua adds that layer to every
-- other entity, so only the sieve can stand over it (Space Exploration's
-- trick for space tiles). The script then checks the footprint: at least
-- MIN_LAND land tiles (uneven coasts are fine) and at least one void tile.
---------------------------------------------------------------------------
local shared = require("prototypes.shared")
local MOD = shared.MOD
local DIR = MOD .. "/graphics/entity/star-sieve/"

local am = data.raw["assembling-machine"]["assembling-machine-2"]

data:extend({
  { type = "collision-layer", name = "wpr_astral_void" },
  { type = "recipe-category", name = "wpr-star-sieving" },
  {
    type = "assembling-machine",
    name = "wpr-star-sieve",
    icon = MOD .. "/graphics/icons/star-sieve.png",
    icon_size = 64,
    flags = { "placeable-neutral", "placeable-player", "player-creation" },
    minable = { mining_time = 0.5, result = "wpr-star-sieve" },
    max_health = 250,
    corpse = am.corpse,
    dying_explosion = am.dying_explosion,
    collision_box = { { -1.35, -1.35 }, { 1.35, 1.35 } },
    selection_box = { { -1.5, -1.5 }, { 1.5, 1.5 } },
    -- the default assembler mask, without wpr_astral_void: it may hang over the void
    collision_mask = { layers = { item = true, meltable = true, object = true, player = true, water_tile = true,
                                  is_object = true, is_lower_object = true } },
    damaged_trigger_effect = am.damaged_trigger_effect,
    crafting_categories = { "wpr-star-sieving" },
    crafting_speed = 1,
    fixed_recipe = "wpr-catch-starseed",
    energy_source = { type = "electric", usage_priority = "secondary-input" },
    energy_usage = "150kW",
    module_slots = 2,
    allowed_effects = { "consumption", "speed", "pollution" },
    graphics_set = {
      animation = {
        layers = {
          { filename = DIR .. "star-sieve-base.png", width = 192, height = 192, scale = 0.5 },
        },
      },
    },
    working_sound = am.working_sound,
    open_sound = am.open_sound,
    close_sound = am.close_sound,
    impact_category = am.impact_category,
    subgroup = "wpr-structures",
    order = "c[umbral-condenser]-b[star-sieve]",
  },
  {
    -- the arm, drawn by script; points north from its pivot at the bottom middle
    type = "sprite",
    name = "wpr-star-sieve-arm",
    filename = DIR .. "star-sieve-arm.png",
    width = 128, height = 256, scale = 0.5,
  },
  {
    type = "item",
    name = "wpr-star-sieve",
    icon = MOD .. "/graphics/icons/star-sieve.png",
    icon_size = 64,
    subgroup = "wpr-structures",
    order = "c[umbral-condenser]-b[star-sieve]",
    place_result = "wpr-star-sieve",
    stack_size = 20,
  },
  {
    type = "recipe",
    name = "wpr-star-sieve",
    enabled = true,
    energy_required = 5,
    ingredients = {
      { type = "item", name = "steel-plate", amount = 10 },
      { type = "item", name = "wpr-dusk-frame", amount = 2 },
      { type = "item", name = "electronic-circuit", amount = 5 },
    },
    results = { { type = "item", name = "wpr-star-sieve", amount = 1 } },
  },
  {
    -- slow on purpose: build lots of them
    type = "recipe",
    name = "wpr-catch-starseed",
    enabled = true,
    hide_from_player_crafting = true,
    categories = { "wpr-star-sieving" },
    energy_required = 8,
    ingredients = {},
    results = { { type = "item", name = "wpr-starseed", amount = 1 } },
  },
})
