local shared = require("prototypes.shared")
local GFX = shared.GFX

---------------------------------------------------------------------------
-- Shadow realm fluids. Both share one droplet icon shape (Liquid Starlight
-- will join them): Ichor dark and oily, Essence glowing with Duskdust flecks.
-- No recipes yet: they arrive with the shadow production chain.
---------------------------------------------------------------------------

data:extend({
  {
    type = "fluid",
    name = "wpr-umbral-ichor",        -- (the pool tile shares this name; different prototype type)
    icon = GFX .. "/graphics/icons/umbral-ichor.png",
    icon_size = 64,
    subgroup = "wpr-intermediates",
    order = "e[fluid]-a[umbral-ichor]",
    default_temperature = 15,
    base_color = { 0.12, 0.08, 0.18 },
    flow_color = { 0.45, 0.30, 0.70 },
  },
  {
    type = "fluid",
    name = "wpr-umbral-essence",
    icon = GFX .. "/graphics/icons/umbral-essence.png",
    icon_size = 64,
    subgroup = "wpr-intermediates",
    order = "e[fluid]-b[umbral-essence]",
    default_temperature = 15,
    base_color = { 0.78, 0.40, 0.95 },
    flow_color = { 0.95, 0.80, 1.00 },
  },
})
