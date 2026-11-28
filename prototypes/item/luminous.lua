local shared = require("prototypes.shared")
local GFX = shared.GFX

---------------------------------------------------------------------------
-- Luminous Crystals: gathered from the shards drifting through the
-- interstice. Same crystals as Duskglass, in full rainbow. 4 belt pictures.
---------------------------------------------------------------------------

data:extend({
  {
    type = "item",
    name = "wpr-luminous-crystal",
    icon = GFX .. "/graphics/icons/luminous-crystal.png",
    icon_size = 64,
    subgroup = "wpr-intermediates",
    order = "d[luminous-crystal]",
    stack_size = 50,
    pictures = {
      { size = 64, filename = GFX .. "/graphics/icons/luminous-crystal.png", scale = 0.5 },
      { size = 64, filename = GFX .. "/graphics/icons/luminous-crystal-1.png", scale = 0.5 },
      { size = 64, filename = GFX .. "/graphics/icons/luminous-crystal-2.png", scale = 0.5 },
      { size = 64, filename = GFX .. "/graphics/icons/luminous-crystal-3.png", scale = 0.5 },
    },
  },
})
