local shared = require("prototypes.shared")
local GFX = shared.GFX

---------------------------------------------------------------------------
-- Realms science packs. Shadow science: an open Erlenmeyer flask of glowing
-- Umbral Essence, in vanilla's science-pack language. Astral science: the
-- same flask filled with Liquid Starlight. No recipe or labs yet.
---------------------------------------------------------------------------

data:extend({
  {
    type = "tool",
    name = "wpr-shadow-science-pack",
    icon = GFX .. "/graphics/icons/shadow-science-pack.png",
    icon_size = 64,
    pictures = {
      { size = 64, filename = GFX .. "/graphics/icons/shadow-science-pack.png", scale = 0.5 },
      { size = 64, filename = GFX .. "/graphics/icons/shadow-science-pack-1.png", scale = 0.5 },
      { size = 64, filename = GFX .. "/graphics/icons/shadow-science-pack-2.png", scale = 0.5 },
      { size = 64, filename = GFX .. "/graphics/icons/shadow-science-pack-3.png", scale = 0.5 },
    },
    subgroup = "wpr-science",
    order = "z[wpr]-a[shadow-science-pack]",
    stack_size = 200,
    durability = 1,
    durability_description_key = "description.science-pack-remaining-amount-key",
    factoriopedia_durability_description_key = "description.factoriopedia-science-pack-remaining-amount-key",
    durability_description_value = "description.science-pack-remaining-amount-value",
  },  {
    type = "tool",
    name = "wpr-astral-science-pack",
    icon = GFX .. "/graphics/icons/astral-science-pack.png",
    icon_size = 64,
    pictures = {
      { size = 64, filename = GFX .. "/graphics/icons/astral-science-pack.png", scale = 0.5 },
      { size = 64, filename = GFX .. "/graphics/icons/astral-science-pack-1.png", scale = 0.5 },
      { size = 64, filename = GFX .. "/graphics/icons/astral-science-pack-2.png", scale = 0.5 },
      { size = 64, filename = GFX .. "/graphics/icons/astral-science-pack-3.png", scale = 0.5 },
    },
    subgroup = "wpr-science",
    order = "z[wpr]-b[astral-science-pack]",
    stack_size = 200,
    durability = 1,
    durability_description_key = "description.science-pack-remaining-amount-key",
    factoriopedia_durability_description_key = "description.factoriopedia-science-pack-remaining-amount-key",
    durability_description_value = "description.science-pack-remaining-amount-value",
  },
})
