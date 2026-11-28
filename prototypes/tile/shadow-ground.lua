local shared = require("prototypes.shared")
local MOD = shared.MOD

---------------------------------------------------------------------------
-- Shadow realm tiles
--
-- Each tile copies a vanilla tile (so collision, sounds and walking speed
-- stay correct) and swaps its graphics for one of our 4096x512 strips:
-- 8 seamless variants, each 512x512 px = 8x8 tiles at high resolution.
-- This is the same material_background setup the base game uses for
-- landfill and nuclear ground.
---------------------------------------------------------------------------

local function shadow_tile(name, source, picture, map_color, layer_offset, transition)
  local t = table.deepcopy(data.raw["tile"][source])
  t.name = name
  t.autoplace = nil            -- never appears on normal surfaces
  t.map_color = map_color
  t.localised_name = nil
  t.subgroup = "wpr-terrain"
  t.layer = (t.layer or 10) + layer_offset
  t.variants = {
    material_background = {
      picture = MOD .. "/graphics/terrain/" .. picture,
      count = 8,
      scale = 0.5,
    },
  }
  if transition then
    t.variants.transition = transition
  else
    t.variants.empty_transitions = true
  end
  -- no vanilla shoreline art (it's coloured for normal dirt)
  t.transitions = nil
  t.transitions_between_transitions = nil
  return t
end

-- Edge masks, set up exactly like vanilla's tile_variations_template:
--   transition-1.png = soft, cloudy edge (vanilla dirt)
--   transition-4.png = crisp, scalloped edge (vanilla sand)
-- The masks cut each tile's own texture, so no recoloured edge art is needed.
-- Where two tiles meet, the one on the higher layer draws its edge.
local function mask_transition(mask)
  return {
    spritesheet = "__base__/graphics/terrain/masks/" .. mask,
    layout = {
      scale = 0.5,
      count = 8,
      double_side_count = 0,
      u_transition_count = 1,
      o_transition_count = 1,
      u_transition_line_length = 1,
      o_transition_line_length = 2,
      outer_corner_x = 576,
      side_x = 1152,
      u_transition_x = 1728,
      o_transition_x = 2304,
      mask = { y_offset = 0 },
    },
  }
end

-- Pale shadow dirt: soft, cloudy edges, lower layer.
local light = shadow_tile("wpr-shadow-dirt-light", "sand-1", "shadow-dirt-light.png", { 178, 143, 178 }, 1,
  mask_transition("transition-1.png"))

-- Shadow dirt: crisp, scalloped edges, higher layer (draws over pale dirt and ichor).
local dirt = shadow_tile("wpr-shadow-dirt-dark", "dirt-1", "shadow-dirt-dark.png", { 51, 37, 49 }, 2,
  mask_transition("transition-4.png"))

local ichor = shadow_tile("wpr-umbral-ichor", "water", "umbral-ichor.png", { 34, 29, 34 }, 1, nil)
ichor.fluid = "wpr-umbral-ichor"   -- offshore pumps draw Umbral Ichor from the pools

-- Tint the water shader's moving highlights a dark violet instead of blue.
ichor.effect_color = { 40, 22, 70 }
ichor.effect_color_secondary = { 18, 10, 32 }

---------------------------------------------------------------------------
-- Eroded banks where shadow dirt meets ichor.
-- The overlay (painted bank) is our own procedurally generated art in
-- shadow-dirt-shore.png. The mask that decides the shape of the edge is
-- referenced straight from the base game's dark-dirt shoreline sheet, so the
-- banks line up with it. Layout matches tile_spritesheet_layout.transition_8_8_8_2_4.
---------------------------------------------------------------------------

local SHORE_POSITIONS = {
  scale = 0.5,
  inner_corner_count = 8,
  outer_corner_count = 8,
  side_count = 8,
  u_transition_count = 2,
  o_transition_count = 4,
  inner_corner_y = 0,
  outer_corner_y = 576,
  side_y = 1152,
  u_transition_y = 1728,
  o_transition_y = 2304,
}

local overlay_layout = table.deepcopy(SHORE_POSITIONS)
overlay_layout.inner_corner_tile_height = 2
overlay_layout.outer_corner_tile_height = 2
overlay_layout.side_tile_height = 2
overlay_layout.u_transition_tile_height = 2
overlay_layout.overlay = { x_offset = 0 }

local mask_layout = table.deepcopy(SHORE_POSITIONS)
mask_layout.spritesheet = "__base__/graphics/terrain/water-transitions/dark-dirt.png"
mask_layout.x = 2176

dirt.transitions = {
  {
    to_tiles = { "wpr-umbral-ichor", "wpr-interstice-void", "wpr-shadow-void" },   -- banks against ichor and the voids
    transition_group = water_transition_group_id or 1,
    spritesheet = MOD .. "/graphics/terrain/shadow-dirt-shore.png",
    layout = overlay_layout,
    mask_layout = mask_layout,
    background_enabled = false,
  },
}

-- Three-way junctions (shadow dirt + other land + ichor): small bank fragments
-- that taper the cliff off where the shore changes to a soft edge.
-- Layout matches tile_spritesheet_layout.transition_3_3_3_1_0; again our own
-- art on top, with the shape mask referenced from the base game.
local JUNCTION_POSITIONS = {
  scale = 0.5,
  inner_corner_count = 3,
  outer_corner_count = 3,
  side_count = 3,
  u_transition_count = 1,
  o_transition_count = 0,
  inner_corner_y = 0,
  outer_corner_y = 576,
  side_y = 1152,
  u_transition_y = 1728,
  o_transition_y = 2304,
}

local junction_overlay = table.deepcopy(JUNCTION_POSITIONS)
junction_overlay.inner_corner_tile_height = 2
junction_overlay.outer_corner_tile_height = 2
junction_overlay.side_tile_height = 2
junction_overlay.u_transition_tile_height = 2
junction_overlay.overlay = { x_offset = 0 }

local junction_mask = table.deepcopy(JUNCTION_POSITIONS)
junction_mask.spritesheet = "__base__/graphics/terrain/water-transitions/dark-dirt-transition.png"
junction_mask.x = 2176

dirt.transitions_between_transitions = {
  {
    transition_group1 = default_transition_group_id or 0,
    transition_group2 = water_transition_group_id or 1,
    spritesheet = MOD .. "/graphics/terrain/shadow-dirt-shore-transition.png",
    layout = junction_overlay,
    mask_layout = junction_mask,
    background_enabled = false,
  },
}

data:extend({ light, dirt, ichor })
