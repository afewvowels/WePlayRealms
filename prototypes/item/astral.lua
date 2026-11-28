local shared = require("prototypes.shared")
local GFX = shared.GFX

---------------------------------------------------------------------------
-- Astral realm items. Palette: off-white and white-gold, warm gold towards
-- the edges, with an orange-gold stroke.
---------------------------------------------------------------------------

local function pictures(name)
  return {
    { size = 64, filename = GFX .. "/graphics/icons/" .. name .. ".png", scale = 0.5 },
    { size = 64, filename = GFX .. "/graphics/icons/" .. name .. "-1.png", scale = 0.5 },
    { size = 64, filename = GFX .. "/graphics/icons/" .. name .. "-2.png", scale = 0.5 },
    { size = 64, filename = GFX .. "/graphics/icons/" .. name .. "-3.png", scale = 0.5 },
  }
end

data:extend({
  {
    -- The astral raw resource: glowing stars with a round hole, caught by star
    -- sieves on island edges. Icon a 5-point star; on belts also a chunkier
    -- 5-point, a 4-point and a 6-point, each tipped at its own angle.
    type = "item",
    name = "wpr-starseed",
    icon = GFX .. "/graphics/icons/starseed.png",
    icon_size = 64,
    pictures = pictures("starseed"),
    subgroup = "wpr-astral",
    order = "a[starseed]",
    stack_size = 100,
  },
  {
    -- The astral structural material (Starseed + Dusk Filament): the Umbral
    -- Resin's bar in gold chrome, lying the same way. Light bridges are built from it.
    type = "item",
    name = "wpr-liminite",
    icon = GFX .. "/graphics/icons/liminite.png",
    icon_size = 64,
    pictures = pictures("liminite"),
    subgroup = "wpr-astral",
    order = "c[liminite]",
    stack_size = 100,
  },
  {
    -- The astral optics intermediate: a powder-blue faceted gem ringed by a
    -- rainbow band, so it still reads as a lens when tiny on a belt.
    type = "item",
    name = "wpr-prismatic-lens",
    icon = GFX .. "/graphics/icons/prismatic-lens.png",
    icon_size = 64,
    pictures = pictures("prismatic-lens"),
    subgroup = "wpr-astral",
    order = "d[prismatic-lens]",
    stack_size = 100,
  },
  {
    -- The astral counterpart to the Umbral Core: the same shell in warm glowing
    -- gold, with gold seams and a gold-orange gem.
    type = "item",
    name = "wpr-stellar-core",
    icon = GFX .. "/graphics/icons/stellar-core.png",
    icon_size = 64,
    pictures = pictures("stellar-core"),
    subgroup = "wpr-astral",
    order = "e[stellar-core]",
    stack_size = 50,
  },
  {
    -- Astral waste: every astral craft gives some off. Goes down to the combiner
    -- for Equinox Crystals. The Duskdust pile in pale gold with off-white flecks.
    type = "item",
    name = "wpr-astral-dust",
    icon = GFX .. "/graphics/icons/astral-dust.png",
    icon_size = 64,
    pictures = pictures("astral-dust"),
    subgroup = "wpr-astral",
    order = "z[astral-dust]",
    stack_size = 200,
  },
})
