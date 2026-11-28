local shared = require("prototypes.shared")
local GFX = shared.GFX

---------------------------------------------------------------------------
-- Duskglass and what it refines into. Each has 4 belt pictures.
---------------------------------------------------------------------------

data:extend({
  {
    type = "item",
    name = "wpr-duskglass",
    icon = GFX .. "/graphics/icons/duskglass.png",
    icon_size = 64,
    subgroup = "wpr-intermediates",
    order = "a[duskglass]",
    stack_size = 50,
    -- belt and ground variety, like vanilla ores
    pictures = {
      { size = 64, filename = GFX .. "/graphics/icons/duskglass.png", scale = 0.5 },
      { size = 64, filename = GFX .. "/graphics/icons/duskglass-1.png", scale = 0.5 },
      { size = 64, filename = GFX .. "/graphics/icons/duskglass-2.png", scale = 0.5 },
      { size = 64, filename = GFX .. "/graphics/icons/duskglass-3.png", scale = 0.5 },
    },
  },
  {
    type = "item",
    name = "wpr-dusk-plate",
    icon = GFX .. "/graphics/icons/dusk-plate.png",
    icon_size = 64,
    subgroup = "wpr-intermediates",
    order = "b[dusk-plate]",
    stack_size = 100,
    pictures = {
      { size = 64, filename = GFX .. "/graphics/icons/dusk-plate.png", scale = 0.5 },
      { size = 64, filename = GFX .. "/graphics/icons/dusk-plate-1.png", scale = 0.5 },
      { size = 64, filename = GFX .. "/graphics/icons/dusk-plate-2.png", scale = 0.5 },
      { size = 64, filename = GFX .. "/graphics/icons/dusk-plate-3.png", scale = 0.5 },
    },
  },
  {
    type = "item",
    name = "wpr-duskdust",
    icon = GFX .. "/graphics/icons/duskdust.png",
    icon_size = 64,
    pictures = {
      { size = 64, filename = GFX .. "/graphics/icons/duskdust.png", scale = 0.5 },
      { size = 64, filename = GFX .. "/graphics/icons/duskdust-1.png", scale = 0.5 },
      { size = 64, filename = GFX .. "/graphics/icons/duskdust-2.png", scale = 0.5 },
      { size = 64, filename = GFX .. "/graphics/icons/duskdust-3.png", scale = 0.5 },
    },
    subgroup = "wpr-intermediates",
    order = "c[duskdust]",
    stack_size = 200,
  },
  {
    -- Shadow wiring: a flat spiral like vanilla's cable items, in a concentric
    -- Dusk gradient (lavender centre, violet outside).
    type = "item",
    name = "wpr-dusk-filament",
    icon = GFX .. "/graphics/icons/dusk-filament.png",
    icon_size = 64,
    pictures = {
      { size = 64, filename = GFX .. "/graphics/icons/dusk-filament.png", scale = 0.5 },
      { size = 64, filename = GFX .. "/graphics/icons/dusk-filament-1.png", scale = 0.5 },
      { size = 64, filename = GFX .. "/graphics/icons/dusk-filament-2.png", scale = 0.5 },
      { size = 64, filename = GFX .. "/graphics/icons/dusk-filament-3.png", scale = 0.5 },
    },
    subgroup = "wpr-intermediates",
    order = "c[duskdust]-c[dusk-filament]",
    stack_size = 200,
  },
  {
    -- Structural: a tesseract, a violet cube frame with a glowing lavender
    -- cube inside, for realm buildings and ships.
    type = "item",
    name = "wpr-dusk-frame",
    icon = GFX .. "/graphics/icons/dusk-frame.png",
    icon_size = 64,
    pictures = {
      { size = 64, filename = GFX .. "/graphics/icons/dusk-frame.png", scale = 0.5 },
      { size = 64, filename = GFX .. "/graphics/icons/dusk-frame-1.png", scale = 0.5 },
      { size = 64, filename = GFX .. "/graphics/icons/dusk-frame-2.png", scale = 0.5 },
      { size = 64, filename = GFX .. "/graphics/icons/dusk-frame-3.png", scale = 0.5 },
    },
    subgroup = "wpr-intermediates",
    order = "c[duskdust]-d[dusk-frame]",
    stack_size = 100,
  },
  {
    -- Waste: given off when shadow goods are used in surface recipes. The
    -- Duskdust pile, greyed out (waste stays plain).
    type = "item",
    name = "wpr-shadow-ash",
    icon = GFX .. "/graphics/icons/shadow-ash.png",
    icon_size = 64,
    pictures = {
      { size = 64, filename = GFX .. "/graphics/icons/shadow-ash.png", scale = 0.5 },
      { size = 64, filename = GFX .. "/graphics/icons/shadow-ash-1.png", scale = 0.5 },
      { size = 64, filename = GFX .. "/graphics/icons/shadow-ash-2.png", scale = 0.5 },
      { size = 64, filename = GFX .. "/graphics/icons/shadow-ash-3.png", scale = 0.5 },
    },
    subgroup = "wpr-intermediates",
    order = "z[waste]-a[shadow-ash]",
    stack_size = 200,
  },
})
