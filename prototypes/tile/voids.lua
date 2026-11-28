local shared = require("prototypes.shared")
local MOD = shared.MOD

---------------------------------------------------------------------------
-- The interstice's bright void: impassable like out-of-map, but near-white.
---------------------------------------------------------------------------

local void = table.deepcopy(data.raw["tile"]["out-of-map"])
void.name = "wpr-interstice-void"
void.localised_name = nil
void.subgroup = "wpr-terrain"
void.order = "z[void]"
void.map_color = { 200, 120, 230 }
-- Soft pastel void. The rainbow tunnel is drawn around the platform on top of
-- it; this only shows in the gaps along the platform's jagged edge.
void.variants = {
  material_background = {
    picture = MOD .. "/graphics/terrain/interstice-void.png",
    count = 8,
    scale = 0.5,
  },
  empty_transitions = true,
}
void.transitions = nil
void.transitions_between_transitions = nil
data:extend({ void })

-- The shadow realm's void: what an unanchored cell is. Impassable like
-- out-of-map; nothing can be built on it. Opening a cell lays ground over it,
-- and shadow dirt banks against it with the same cliff edges as the interstice.
local shadow_void = table.deepcopy(data.raw["tile"]["out-of-map"])
shadow_void.name = "wpr-shadow-void"
shadow_void.localised_name = nil
shadow_void.subgroup = "wpr-terrain"
shadow_void.order = "z[void]-b"
shadow_void.map_color = { 8, 5, 14 }
shadow_void.variants = {
  material_background = { picture = MOD .. "/graphics/terrain/shadow-void.png", count = 8, scale = 0.5 },
  empty_transitions = true,
}
shadow_void.transitions = nil
shadow_void.transitions_between_transitions = nil
data:extend({ shadow_void })
