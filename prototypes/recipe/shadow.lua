---------------------------------------------------------------------------
-- Shadow realm recipes (first pass). Every one is lossy: a craft succeeds
-- SHADOW_SUCCESS of the time (20%); alignment, Stability Pylons, storms and
-- research raise it through productivity, capped at 95%.
--
-- Pairs share inputs, so two mixed belts can feed both side by side (no
-- same-recipe interference):
--   Essence + Resin      Duskdust + Ichor        chemical plants
--   Filament + Frame     Dusk Plates (+ Resin)   assemblers
--   Core + science       Dusk Filament           assemblers
-- Assembler recipes use advanced-crafting so they can't be made by hand
-- (hand crafting would skip the loss). The Storm-charged Core only runs in a
-- machine exposed to a storm (scripts/stability.lua).
--
-- Prototype: enabled from the start; technologies and shadow-only surface
-- conditions come later.
---------------------------------------------------------------------------

local shared = require("prototypes.shared")
local P = shared.SHADOW_SUCCESS
local MAX = shared.SHADOW_MAX_PRODUCTIVITY

local function item(name, amount) return { type = "item", name = name, amount = amount } end
local function fluid(name, amount) return { type = "fluid", name = name, amount = amount } end
local function lossy(kind, name, amount)
  return { type = kind, name = name, amount = amount, independent_probability = P }
end

local function recipe(t)
  t.type = "recipe"
  t.enabled = true
  t.allow_productivity = true
  t.maximum_productivity = MAX
  t.subgroup = t.subgroup or "wpr-intermediates"
  return t
end

data:extend({
  recipe({
    name = "wpr-umbral-essence",
    categories = { "chemistry" },
    energy_required = 2,
    ingredients = { item("wpr-duskdust", 1), fluid("wpr-umbral-ichor", 50) },
    results = { lossy("fluid", "wpr-umbral-essence", 20) },
    main_product = "wpr-umbral-essence",
    order = "e[fluid]-b[umbral-essence]",
  }),
  recipe({
    name = "wpr-umbral-resin",
    categories = { "chemistry" },
    energy_required = 3,
    ingredients = { item("wpr-duskdust", 3), fluid("wpr-umbral-ichor", 25) },
    results = { lossy("item", "wpr-umbral-resin", 2) },
    order = "c[duskdust]-b[umbral-resin]",
  }),
  recipe({
    name = "wpr-dusk-filament",
    categories = { "advanced-crafting" },
    energy_required = 0.5,
    ingredients = { item("wpr-dusk-plate", 1) },
    results = { lossy("item", "wpr-dusk-filament", 2) },
    order = "c[duskdust]-c[dusk-filament]",
  }),
  recipe({
    name = "wpr-dusk-frame",
    categories = { "advanced-crafting" },
    energy_required = 4,
    ingredients = { item("wpr-dusk-plate", 2), item("wpr-umbral-resin", 1) },
    results = { lossy("item", "wpr-dusk-frame", 1) },
    order = "c[duskdust]-d[dusk-frame]",
  }),
  recipe({
    name = "wpr-umbral-core",
    categories = { "advanced-crafting" },
    energy_required = 10,
    ingredients = { item("wpr-dusk-frame", 1), item("wpr-dusk-filament", 4), item("advanced-circuit", 1) },
    results = { lossy("item", "wpr-umbral-core", 1) },
    order = "c[duskdust]-e[umbral-core]",
  }),
  recipe({
    -- the frame cages the lightning around the core; only runs exposed to a storm
    name = "wpr-storm-charged-core",
    categories = { "advanced-crafting" },
    energy_required = 15,
    ingredients = { item("wpr-umbral-core", 1), item("wpr-dusk-frame", 1) },
    results = { lossy("item", "wpr-storm-charged-core", 1) },
    order = "c[duskdust]-f[storm-charged-core]",
  }),
  recipe({
    name = "wpr-shadow-science-pack",
    categories = { "crafting-with-fluid" },
    energy_required = 20,
    ingredients = { item("wpr-umbral-core", 1), item("wpr-dusk-filament", 2), fluid("wpr-umbral-essence", 10) },
    results = { lossy("item", "wpr-shadow-science-pack", 2) },
    subgroup = "wpr-science",
    order = "z[wpr]-a[shadow-science-pack]",
  }),
})
