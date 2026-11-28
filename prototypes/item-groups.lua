local shared = require("prototypes.shared")
local TINT = shared.TINT

---------------------------------------------------------------------------
-- Realms crafting tab
---------------------------------------------------------------------------

data:extend({
  {
    type = "item-group",
    name = "wpr-realms",
    order = "z[wpr-realms]",
    -- placeholder icon until there's real art
    icons = { { icon = "__base__/graphics/icons/iron-chest.png", icon_size = 64, tint = TINT } },
  },
  { type = "item-subgroup", name = "wpr-crossings",     group = "wpr-realms", order = "a" },
  { type = "item-subgroup", name = "wpr-structures",    group = "wpr-realms", order = "b" },
  { type = "item-subgroup", name = "wpr-vessels",       group = "wpr-realms", order = "b2" },
  { type = "item-subgroup", name = "wpr-intermediates", group = "wpr-realms", order = "c" },
  { type = "item-subgroup", name = "wpr-astral",        group = "wpr-realms", order = "c1" },
  { type = "item-subgroup", name = "wpr-science",       group = "wpr-realms", order = "c2" },
  { type = "item-subgroup", name = "wpr-modules",       group = "wpr-realms", order = "d" },
  { type = "item-subgroup", name = "wpr-terrain",       group = "wpr-realms", order = "e" },
})
