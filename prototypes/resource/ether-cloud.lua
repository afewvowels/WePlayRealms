---------------------------------------------------------------------------
-- Ether clouds: the shadow realm's Duskglass source (clouds only; the old
-- Duskglass ore is gone). Each cell has one cloud patch, laid out tile by tile
-- like an ore patch (scripts/cells.lua), so hovering it shows the patch's
-- blocky outline. On the ground it's invisible: what you see is the churning
-- cloud (and its lightning), drawn by script over the patch and over the
-- condensers standing in it, with a soft edge (scripts/ether.lua).
--
-- Tiles never run dry: a tile's yield eases down to a minimum. Umbral
-- Condensers anywhere on the patch condense Duskglass from the tiles they
-- stand on.
---------------------------------------------------------------------------
local GFX = "__WePlayRealmsGraphics1__/graphics/"
local EMPTY = { filename = "__core__/graphics/empty.png", width = 1, height = 1 }

local cloud = table.deepcopy(data.raw["resource"]["stone"])   -- a plain one-tile ore: boxes, sounds
cloud.name = "wpr-ether-cloud"
cloud.icon = nil
cloud.icons = { { icon = GFX .. "icons/duskglass.png", icon_size = 64 } }
cloud.category = "wpr-ether"
cloud.autoplace = nil
cloud.factoriopedia_simulation = nil
cloud.order = "z[wpr-ether-cloud]"
cloud.minable = { mining_time = 1, result = "wpr-duskglass" }
cloud.infinite = true
cloud.normal = 100000
cloud.minimum = 30000            -- 30% yield at worst
cloud.infinite_depletion_amount = 10
cloud.stage_counts = { 0 }
cloud.stages = { sheet = { filename = EMPTY.filename, width = 1, height = 1, frame_count = 1, variation_count = 1 } }
cloud.stages_effect = nil
cloud.map_color = { 0.55, 0.30, 0.85 }
cloud.mining_visualisation_tint = { 0.80, 0.65, 1.0, 1.0 }

data:extend({
  { type = "resource-category", name = "wpr-ether" },
  cloud,
  {
    type = "animation", name = "wpr-ether-cloud-idle",
    filename = GFX .. "resources/ether-cloud-idle.png",
    width = 512, height = 288, frame_count = 32, line_length = 8, scale = 0.5,
  },
  {
    type = "animation", name = "wpr-ether-cloud-flash",
    filename = GFX .. "resources/ether-cloud-flash.png",
    width = 512, height = 288, frame_count = 24, line_length = 8, scale = 0.5,
  },
})
