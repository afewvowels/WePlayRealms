---------------------------------------------------------------------------
-- Astral realm recipes (first pass). Not lossy: the astral realm is about
-- arranging well. Recipes are slow on purpose, and machines in a chord with
-- different recipes beside them get big productivity bonuses (xN for a chord
-- of N machines, up to x5; scripts/constellations.lua).
--
-- Every astral craft gives off Astral Dust as a second product, ignored by
-- productivity: a good chord makes more of the main product for the same dust.
-- Dust amounts are generous on purpose (to tune in playtesting): it has to go
-- somewhere, down to the combiner for Equinox Crystals.
--
-- Shadow goods in every astral science pack: Dusk Filament (Liminite),
-- Duskdust (the Lens's grit) and a Dusk Frame (the Stellar Core).
--
-- Prototype: enabled from the start; technologies and astral-only surface
-- conditions come later.
---------------------------------------------------------------------------

local shared = require("prototypes.shared")
local MAX = shared.ASTRAL_MAX_PRODUCTIVITY

local function item(name, amount) return { type = "item", name = name, amount = amount } end
local function fluid(name, amount) return { type = "fluid", name = name, amount = amount } end
local function dust(amount, chance)
  return { type = "item", name = "wpr-astral-dust", amount = amount,
           independent_probability = chance, ignored_by_productivity = amount }
end

local function recipe(t)
  t.type = "recipe"
  t.enabled = true
  t.allow_productivity = true
  t.maximum_productivity = MAX
  t.subgroup = t.subgroup or "wpr-astral"
  return t
end

data:extend({
  recipe({
    name = "wpr-liquid-starlight",
    categories = { "chemistry" },
    energy_required = 6,
    ingredients = { item("wpr-starseed", 1) },
    results = { fluid("wpr-liquid-starlight", 25), dust(1, 0.25) },
    main_product = "wpr-liquid-starlight",
    order = "b[liquid-starlight]",
  }),
  recipe({
    name = "wpr-liminite",
    categories = { "advanced-crafting" },
    energy_required = 9,
    ingredients = { item("wpr-starseed", 2), item("wpr-dusk-filament", 1) },
    results = { item("wpr-liminite", 2), dust(2) },
    main_product = "wpr-liminite",
    order = "c[liminite]",
  }),
  recipe({
    name = "wpr-prismatic-lens",
    categories = { "crafting-with-fluid" },
    energy_required = 18,
    ingredients = { item("wpr-luminous-crystal", 1), item("wpr-duskdust", 2), fluid("wpr-liquid-starlight", 20) },
    results = { item("wpr-prismatic-lens", 1), dust(2) },
    main_product = "wpr-prismatic-lens",
    order = "d[prismatic-lens]",
  }),
  recipe({
    name = "wpr-stellar-core",
    categories = { "crafting-with-fluid" },
    energy_required = 36,
    ingredients = { item("wpr-liminite", 2), item("wpr-prismatic-lens", 1), item("wpr-dusk-frame", 1),
                    fluid("wpr-liquid-starlight", 20) },
    results = { item("wpr-stellar-core", 1), dust(4) },
    main_product = "wpr-stellar-core",
    order = "e[stellar-core]",
  }),
  recipe({
    name = "wpr-astral-science-pack",
    categories = { "advanced-crafting" },
    energy_required = 60,
    ingredients = { item("wpr-stellar-core", 1), item("wpr-prismatic-lens", 1), item("processing-unit", 1) },
    results = { item("wpr-astral-science-pack", 2), dust(4) },
    main_product = "wpr-astral-science-pack",
    subgroup = "wpr-science",
    order = "z[wpr]-b[astral-science-pack]",
  }),
})
