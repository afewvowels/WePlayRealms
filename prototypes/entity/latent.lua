---------------------------------------------------------------------------
-- Latent energy (scripts/latent.lua): hidden helpers that let the shadow
-- realm power itself. Nothing here is visible, selectable or collidable.
--   wpr-latent-node:   an invisible pole, one per 16 x 16 square of open cells,
--                      supplying exactly its square, wired by script.
--   wpr-latent-source: an invisible generator, one per open cell, whose output
--                      the script sets to the cell's budget. Shows up as
--                      "Latent Energy" in the power statistics.
---------------------------------------------------------------------------
local shared = require("prototypes.shared")

local EMPTY = { filename = "__core__/graphics/empty.png", width = 1, height = 1 }
local HIDDEN_FLAGS = {
  "not-on-map", "placeable-off-grid", "not-blueprintable", "not-deconstructable",
  "not-selectable-in-game", "hide-alt-info", "not-upgradable", "no-copy-paste",
  "not-in-kill-statistics", "not-flammable",
}
local ICON = { { icon = "__base__/graphics/icons/accumulator.png", icon_size = 64, tint = shared.TINT } }

data:extend({
  {
    type = "electric-pole",
    name = "wpr-latent-node",
    icons = ICON,
    hidden = true,
    flags = HIDDEN_FLAGS,
    selectable_in_game = false,
    collision_mask = { layers = {} },
    collision_box = { { -0.1, -0.1 }, { 0.1, 0.1 } },
    max_health = 1,
    supply_area_distance = 8,          -- STEP / 2 in scripts/latent.lua
    maximum_wire_distance = 24,
    auto_connect_up_to_n_wires = 0,    -- the script wires the grid
    draw_copper_wires = false,
    draw_circuit_wires = false,
    pictures = { filename = EMPTY.filename, width = 1, height = 1, direction_count = 1 },
    connection_points = { { wire = { copper = { 0, 0 } }, shadow = { copper = { 0, 0 } } } },
    radius_visualisation_picture = EMPTY,
  },
  {
    type = "electric-energy-interface",
    name = "wpr-latent-source",
    icons = ICON,
    hidden = true,
    flags = HIDDEN_FLAGS,
    selectable_in_game = false,
    collision_mask = { layers = {} },
    collision_box = { { -0.1, -0.1 }, { 0.1, 0.1 } },
    max_health = 1,
    energy_source = {
      type = "electric",
      usage_priority = "primary-output",   -- used before any generators players add
      buffer_capacity = "1MJ",
      input_flow_limit = "0W",
      output_flow_limit = "10GW",
      render_no_power_icon = false,
      render_no_network_icon = false,
    },
    energy_production = "0W",
    picture = EMPTY,
  },
})
