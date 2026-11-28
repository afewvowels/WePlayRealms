local shared = require("prototypes.shared")
local GATE = shared.GATE

---------------------------------------------------------------------------
-- Realms buildings. Prototype: enabled from the start, no technologies yet.
---------------------------------------------------------------------------

data:extend({
  {
    type = "recipe",
    name = GATE,
    enabled = true,
    energy_required = 2,
    ingredients = {
      { type = "item", name = "iron-plate", amount = 10 },
      { type = "item", name = "electronic-circuit", amount = 5 },
    },
    results = { { type = "item", name = GATE, amount = 1 } },
    subgroup = "wpr-crossings",
    order = "a[warpgate]",
  },
  {
    type = "recipe",
    name = "wpr-realm-anchor",
    enabled = true,
    energy_required = 10,
    ingredients = {
      { type = "item", name = "steel-plate", amount = 20 },
      { type = "item", name = "advanced-circuit", amount = 10 },
      { type = "item", name = "copper-cable", amount = 40 },
    },
    results = { { type = "item", name = "wpr-realm-anchor", amount = 1 } },
  },
  {
    type = "recipe",
    name = "wpr-stability-pylon",
    enabled = true,
    energy_required = 5,
    ingredients = {
      { type = "item", name = "wpr-dusk-plate", amount = 10 },
      { type = "item", name = "wpr-duskdust", amount = 10 },
      { type = "item", name = "advanced-circuit", amount = 5 },
    },
    results = { { type = "item", name = "wpr-stability-pylon", amount = 1 } },
  },
})
