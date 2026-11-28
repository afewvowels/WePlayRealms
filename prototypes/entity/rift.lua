local shared = require("prototypes.shared")
local MOD = shared.MOD

-- Natural rift: a glowing tear in reality, present at the same spot in both
-- realms. Not buildable, minable or destructible; you walk up to it to cross.
---------------------------------------------------------------------------

data:extend({
  {
    type = "simple-entity",
    name = "wpr-rift",
    icon = MOD .. "/graphics/entity/rift-icon.png",
    icon_size = 64,
    subgroup = "wpr-crossings",
    order = "z[rift]",
    flags = { "placeable-neutral", "not-deconstructable", "not-blueprintable", "not-flammable", "not-repairable" },
    max_health = 1000,
    collision_box = { { -0.3, -0.3 }, { 0.3, 0.3 } },
    collision_mask = { layers = {} },        -- walk right up to (and through) it
    selection_box = { { -0.7, -1.6 }, { 0.7, 0.4 } },
    render_layer = "object",
    map_color = { 0.62, 0.38, 1.0 },
    picture = {
      filename = MOD .. "/graphics/entity/rift.png",
      width = 128,
      height = 256,
      scale = 0.5,
      shift = { 0, -1 },
      draw_as_glow = true,                   -- stays bright in the dark
    },
  },
})
