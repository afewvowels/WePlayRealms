local shared = require("prototypes.shared")
local GATE = shared.GATE
local TINT = shared.TINT

---------------------------------------------------------------------------
-- Warpgate: carries belts of items between realms at a rift (scripts/gates.lua).
-- Prototype art: the iron chest, tinted Realms purple.
---------------------------------------------------------------------------

local gate = table.deepcopy(data.raw["container"]["iron-chest"])
gate.name = GATE
gate.minable = { mining_time = 0.3, result = GATE }
gate.inventory_size = 16
gate.fast_replaceable_group = nil
gate.next_upgrade = nil
gate.icons = { { icon = "__base__/graphics/icons/iron-chest.png", icon_size = 64, tint = TINT } }
gate.icon = nil
gate.subgroup = "wpr-crossings"

if gate.picture and gate.picture.layers then
  for _, layer in pairs(gate.picture.layers) do
    if not layer.draw_as_shadow then layer.tint = TINT end
  end
end

data:extend({ gate })
