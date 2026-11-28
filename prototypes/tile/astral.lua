local shared = require("prototypes.shared")
local MOD = shared.MOD

---------------------------------------------------------------------------
-- Astral realm tiles: pale gold ground on floating islands, over a deep
-- starry void (impassable like out-of-map; ships and future bridges bring
-- their own floor). Same 4096x512 strip setup as the shadow tiles.
---------------------------------------------------------------------------

local ground = table.deepcopy(data.raw["tile"]["sand-1"])
ground.name = "wpr-astral-ground"
ground.autoplace = nil
ground.localised_name = nil
ground.subgroup = "wpr-terrain"
ground.map_color = { 222, 202, 150 }
ground.layer = (ground.layer or 10) + 3
ground.variants = {
  material_background = { picture = MOD .. "/graphics/terrain/astral-ground.png", count = 8, scale = 0.5 },
  transition = {
    spritesheet = "__base__/graphics/terrain/masks/transition-4.png",     -- crisp, scalloped coast
    layout = {
      scale = 0.5, count = 8, double_side_count = 0,
      u_transition_count = 1, o_transition_count = 1,
      u_transition_line_length = 1, o_transition_line_length = 2,
      outer_corner_x = 576, side_x = 1152, u_transition_x = 1728, o_transition_x = 2304,
      mask = { y_offset = 0 },
    },
  },
}
ground.transitions = nil
ground.transitions_between_transitions = nil

local void = table.deepcopy(data.raw["tile"]["out-of-map"])
void.name = "wpr-astral-void"
void.localised_name = nil
void.subgroup = "wpr-terrain"
void.order = "z[void]-c"
void.map_color = { 10, 8, 24 }
void.variants = {
  material_background = { picture = MOD .. "/graphics/terrain/astral-void.png", count = 8, scale = 0.5 },
  empty_transitions = true,
}
void.transitions = nil
void.transitions_between_transitions = nil

-- A closed (unrevealed) cell: plain black, on screen and on the map alike, so
-- the edge of what's been revealed follows the cells, not the chunks. It keeps
-- out-of-map's collision: nothing at all stands over it, Star Sieves included.
local closed = table.deepcopy(void)
closed.name = "wpr-astral-closed"
closed.order = "z[void]-d"
closed.map_color = { 0, 0, 0 }
closed.variants = {
  material_background = { picture = MOD .. "/graphics/terrain/astral-closed.png", count = 8, scale = 0.5 },
  empty_transitions = true,
}

-- The open void collides only with its own layer, which data-final-fixes.lua
-- adds to every entity except the Star Sieve, so sieves can hang over it.
void.collision_mask = { layers = { wpr_astral_void = true } }

data:extend({ ground, void, closed })
