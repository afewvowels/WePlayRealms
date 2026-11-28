local shared = require("prototypes.shared")
local GFX = shared.GFX

---------------------------------------------------------------------------
-- Astral realm fluids. Liquid Starlight: the shared droplet shape, shaded as
-- liquid gold chrome glowing from inside. No recipes yet.
---------------------------------------------------------------------------

data:extend({
  {
    type = "fluid",
    name = "wpr-liquid-starlight",
    icon = GFX .. "/graphics/icons/liquid-starlight.png",
    icon_size = 64,
    subgroup = "wpr-astral",
    order = "b[liquid-starlight]",
    default_temperature = 15,
    base_color = { 0.95, 0.72, 0.30 },
    flow_color = { 1.00, 0.95, 0.80 },
  },
})
