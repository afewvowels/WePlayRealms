local shared = require("prototypes.shared")
local GFX = shared.GFX

---------------------------------------------------------------------------
-- Shadow intermediates made from Ichor. Umbral Resin: a chunky moulded bar of
-- set sealant, plum with amber edges and Duskdust specks. It lies top left to
-- bottom right, the other way from the Dusk Plate. 4 belt pictures.
-- No recipes yet: they arrive with the shadow production chain.
---------------------------------------------------------------------------

data:extend({
  {
    type = "item",
    name = "wpr-umbral-resin",
    icon = GFX .. "/graphics/icons/umbral-resin.png",
    icon_size = 64,
    subgroup = "wpr-intermediates",
    order = "c[duskdust]-b[umbral-resin]",
    stack_size = 100,
    pictures = {
      { size = 64, filename = GFX .. "/graphics/icons/umbral-resin.png", scale = 0.5 },
      { size = 64, filename = GFX .. "/graphics/icons/umbral-resin-1.png", scale = 0.5 },
      { size = 64, filename = GFX .. "/graphics/icons/umbral-resin-2.png", scale = 0.5 },
      { size = 64, filename = GFX .. "/graphics/icons/umbral-resin-3.png", scale = 0.5 },
    },
  },
  {
    -- The key shadow component: an armoured shell in the Dusk palette, split by
    -- glowing seams, with a lavender gem set into it. The other cores (Storm-charged,
    -- Stellar, Eclipse) will share this shape in their own materials.
    type = "item",
    name = "wpr-umbral-core",
    icon = GFX .. "/graphics/icons/umbral-core.png",
    icon_size = 64,
    subgroup = "wpr-intermediates",
    order = "c[duskdust]-e[umbral-core]",
    stack_size = 50,
    pictures = {
      { size = 64, filename = GFX .. "/graphics/icons/umbral-core.png", scale = 0.5 },
      { size = 64, filename = GFX .. "/graphics/icons/umbral-core-1.png", scale = 0.5 },
      { size = 64, filename = GFX .. "/graphics/icons/umbral-core-2.png", scale = 0.5 },
      { size = 64, filename = GFX .. "/graphics/icons/umbral-core-3.png", scale = 0.5 },
    },
  },
  {
    -- An Umbral Core charged in a storming cell (optional, never required):
    -- the same panels, jagged branching seams and a blue-violet gem with dark
    -- lightning. Art to revisit (the navy lightning).
    type = "item",
    name = "wpr-storm-charged-core",
    icon = GFX .. "/graphics/icons/storm-charged-core.png",
    icon_size = 64,
    subgroup = "wpr-intermediates",
    order = "c[duskdust]-f[storm-charged-core]",
    stack_size = 50,
    pictures = {
      { size = 64, filename = GFX .. "/graphics/icons/storm-charged-core.png", scale = 0.5 },
      { size = 64, filename = GFX .. "/graphics/icons/storm-charged-core-1.png", scale = 0.5 },
      { size = 64, filename = GFX .. "/graphics/icons/storm-charged-core-2.png", scale = 0.5 },
      { size = 64, filename = GFX .. "/graphics/icons/storm-charged-core-3.png", scale = 0.5 },
    },
  },
})
