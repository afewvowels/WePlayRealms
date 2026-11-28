---------------------------------------------------------------------------
-- Refining Duskglass: smelt it into Dusk Plates, or crush it into Duskdust.
-- Duskdust is made in an assembling machine, or in Krastorio 2's crusher when
-- that's installed. Prototype: enabled from the start; technologies and
-- shadow-only surface conditions come later.
--
-- Like every shadow recipe, refining is lossy: a craft only succeeds
-- SHADOW_SUCCESS of the time (20%); the rest of the Duskglass is lost.
---------------------------------------------------------------------------

local shared = require("prototypes.shared")
local P = shared.SHADOW_SUCCESS

do
  local crushing = data.raw["recipe-category"]["kr-crushing"] and "kr-crushing" or "advanced-crafting"

  data:extend({
    {
      type = "recipe",
      name = "wpr-dusk-plate",
      categories = { "smelting" },
      enabled = true,
      energy_required = 3.2,
      ingredients = { { type = "item", name = "wpr-duskglass", amount = 1 } },
      results = { { type = "item", name = "wpr-dusk-plate", amount = 1, independent_probability = P } },
      allow_productivity = true,
      maximum_productivity = shared.SHADOW_MAX_PRODUCTIVITY,
      subgroup = "wpr-intermediates",
      order = "b[dusk-plate]",
    },
    {
      type = "recipe",
      name = "wpr-duskdust",
      categories = { crushing },
      enabled = true,
      energy_required = 2,
      ingredients = { { type = "item", name = "wpr-duskglass", amount = 1 } },
      results = { { type = "item", name = "wpr-duskdust", amount = 1, independent_probability = P } },
      allow_productivity = true,
      maximum_productivity = shared.SHADOW_MAX_PRODUCTIVITY,
      subgroup = "wpr-intermediates",
      order = "c[duskdust]",
    },
  })
end
