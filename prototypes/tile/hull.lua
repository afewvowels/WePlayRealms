local shared = require("prototypes.shared")

---------------------------------------------------------------------------
-- Hull plating: the floor of a phase vessel. Only plated tiles inside a
-- Harmonic Stabilizer's reach travel with the ship (scripts/vessels.lua).
-- Prototype art: refined concrete, tinted lavender.
---------------------------------------------------------------------------

local hull = table.deepcopy(data.raw["tile"]["refined-concrete"])
hull.name = "wpr-hull-plating"
hull.minable = { mining_time = 0.1, result = "wpr-hull-plating" }
hull.tint = shared.VESSEL_TINT
hull.map_color = { 0.55, 0.45, 0.75 }
hull.order = "z[wpr]-a[hull-plating]"
hull.mined_sound = hull.mined_sound
hull.next_direction = nil
hull.frozen_variant = nil
hull.thawed_variant = nil
data:extend({ hull })
