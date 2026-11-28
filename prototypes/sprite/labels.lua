local shared = require("prototypes.shared")
local MOD = shared.MOD

---------------------------------------------------------------------------
-- Little icons for alt-mode labels (scripts/stability.lua), used in rich text
-- as [img=wpr-interference-a]. Interference: one icon per same-recipe
-- neighbour. Three looks to choose from:
--   a: two waves crossing out of step   b: a wave snapped by a spark
--   c: two sets of overlapping rings
---------------------------------------------------------------------------

local sprites = {}
for _, v in pairs({ "a", "b", "c" }) do
  sprites[#sprites + 1] = {
    type = "sprite", name = "wpr-interference-" .. v,
    filename = MOD .. "/graphics/icons/interference-" .. v .. ".png",
    size = 64, flags = { "gui-icon" },
  }
end
data:extend(sprites)
