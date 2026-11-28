local shared = require("prototypes.shared")

---------------------------------------------------------------------------
-- Phase vessel items. Placeholder icons: tinted vanilla.
---------------------------------------------------------------------------

local TINT = shared.VESSEL_TINT
local function tinted(proto) return { { icon = proto.icon, icon_size = proto.icon_size or 64, tint = TINT } } end

local hull_item = table.deepcopy(data.raw["item"]["refined-concrete"])
hull_item.name = "wpr-hull-plating"
hull_item.icons = tinted(data.raw["item"]["refined-concrete"])
hull_item.icon = nil
hull_item.place_as_tile = {
  result = "wpr-hull-plating",
  condition_size = 1,
  condition = { layers = { water_tile = true } },
}
hull_item.subgroup = "wpr-vessels"
hull_item.order = "0[hull-plating]"
hull_item.stack_size = 100

data:extend({
  hull_item,
  {
    type = "item", name = "wpr-polychromatic-wall", icons = tinted(data.raw["item"]["stone-wall"]),
    subgroup = "wpr-vessels", order = "a[wall]", place_result = "wpr-polychromatic-wall", stack_size = 100,
  },
  {
    type = "item", name = "wpr-polychromatic-gate", icons = tinted(data.raw["item"]["gate"]),
    subgroup = "wpr-vessels", order = "a[wall]-b[gate]", place_result = "wpr-polychromatic-gate", stack_size = 50,
  },
  {
    type = "item", name = "wpr-repair-tower", icons = tinted(data.raw["item"]["roboport"]),
    subgroup = "wpr-vessels", order = "c[console]-b[repair-tower]", place_result = "wpr-repair-tower", stack_size = 10,
  },
  {
    type = "item", name = "wpr-harmonic-stabilizer", icons = tinted(data.raw["item"]["radar"]),
    subgroup = "wpr-vessels", order = "b[stabilizer]", place_result = "wpr-harmonic-stabilizer", stack_size = 5,
  },
  {
    type = "item", name = "wpr-ship-console", icons = tinted(data.raw["item"]["accumulator"]),
    subgroup = "wpr-vessels", order = "c[console]", place_result = "wpr-ship-console", stack_size = 10,
  },
  {
    type = "item", name = "wpr-harmonic-anchor", icon = shared.MOD .. "/graphics/icons/harmonic-anchor.png",
    icon_size = 64, subgroup = "wpr-vessels", order = "d[anchor]", place_result = "wpr-harmonic-anchor",
    stack_size = 10,
  },
})
