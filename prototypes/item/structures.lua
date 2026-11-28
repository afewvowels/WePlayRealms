local shared = require("prototypes.shared")
local GATE = shared.GATE

---------------------------------------------------------------------------
-- Placeable Realms buildings. Placeholder icons: tinted vanilla.
---------------------------------------------------------------------------

local beacon = data.raw["beacon"]["beacon"]

data:extend({
  {
    type = "item",
    name = GATE,
    icons = { { icon = "__base__/graphics/icons/iron-chest.png", icon_size = 64, tint = shared.TINT } },
    subgroup = "wpr-crossings",
    order = "a[warpgate]",
    place_result = GATE,
    stack_size = 50,
  },
  {
    type = "item",
    name = "wpr-realm-anchor",
    icons = { { icon = beacon.icon, icon_size = beacon.icon_size or 64, tint = shared.ANCHOR_TINT } },
    subgroup = "wpr-structures",
    order = "a[anchor]",
    place_result = "wpr-realm-anchor",
    stack_size = 10,
  },
  {
    type = "item",
    name = "wpr-stability-pylon",
    icons = { { icon = data.raw["electric-pole"]["substation"].icon, icon_size = 64, tint = shared.TINT } },
    subgroup = "wpr-structures",
    order = "b[stability-pylon]",
    place_result = "wpr-stability-pylon",
    stack_size = 20,
  },
})
