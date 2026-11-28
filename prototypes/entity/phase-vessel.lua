local shared = require("prototypes.shared")
local util = require("prototypes.util")

---------------------------------------------------------------------------
-- Phase vessel parts. A vessel is the hull plating within a Harmonic
-- Stabilizer's reach, sealed by polychromatic walls (holes inside the hull are
-- fine: a ring ship shelters its middle). The console launches it; it docks
-- on a Harmonic Anchor at the other end. The stabilizer can sit right on top
-- of an anchor: anchors use their own collision layer.
-- Prototype art: tinted vanilla buildings and a drawn anchor pad.
---------------------------------------------------------------------------

local TINT = shared.VESSEL_TINT
local R = shared.SHIP_RADIUS

data:extend({ { type = "collision-layer", name = "wpr_harmonic_anchor" } })

-- Polychromatic wall: seals the hull.
local wall = table.deepcopy(data.raw["wall"]["stone-wall"])
wall.name = "wpr-polychromatic-wall"
wall.minable = { mining_time = 0.2, result = "wpr-polychromatic-wall" }
wall.icons = { { icon = wall.icon, icon_size = wall.icon_size or 64, tint = TINT } }
wall.icon = nil
wall.max_health = 450
wall.fast_replaceable_group = "wall"
wall.next_upgrade = nil
util.tint_all(wall.pictures, TINT)
wall.subgroup = "wpr-vessels"
wall.order = "a[wall]"

-- Harmonic Stabilizer: the ship's core; its reach is the ship's bounds.
local radar = data.raw["radar"]["radar"]
local stabilizer = {
  type = "simple-entity-with-owner",
  name = "wpr-harmonic-stabilizer",
  icons = { { icon = radar.icon, icon_size = radar.icon_size or 64, tint = TINT } },
  flags = { "placeable-player", "player-creation" },
  minable = { mining_time = 1, result = "wpr-harmonic-stabilizer" },
  max_health = 600,
  corpse = "radar-remnants",
  collision_box = { { -1.4, -1.4 }, { 1.4, 1.4 } },
  selection_box = { { -1.5, -1.5 }, { 1.5, 1.5 } },
  selection_priority = 60,
  render_layer = "object",
  picture = util.still(radar.pictures, TINT) or { filename = radar.icon, size = 64, tint = TINT },
  -- (no radius ring: scripts/pylons.lua draws the ship's combined reach)
  subgroup = "wpr-vessels",
  order = "b[stabilizer]",
}

-- Ship console: open it to name the dock, pick a destination and launch.
local acc = data.raw["accumulator"]["accumulator"]
local console = {
  type = "simple-entity-with-owner",
  name = "wpr-ship-console",
  icons = { { icon = acc.icon, icon_size = acc.icon_size or 64, tint = TINT } },
  flags = { "placeable-player", "player-creation" },
  minable = { mining_time = 0.5, result = "wpr-ship-console" },
  max_health = 300,
  corpse = "accumulator-remnants",
  collision_box = { { -0.9, -0.9 }, { 0.9, 0.9 } },
  selection_box = { { -1, -1 }, { 1, 1 } },
  render_layer = "object",
  picture = util.still(acc.chargable_graphics and acc.chargable_graphics.picture, TINT)
    or { filename = acc.icon, size = 64, tint = TINT },
  subgroup = "wpr-vessels",
  order = "c[console]",
}

-- Harmonic Anchor: a named landing pad, like a train stop. Floor-level and on
-- its own collision layer, so a stabilizer (or anything else) can stand on it.
local anchor = {
  type = "simple-entity-with-owner",
  name = "wpr-harmonic-anchor",
  icon = shared.MOD .. "/graphics/icons/harmonic-anchor.png",
  icon_size = 64,
  flags = { "placeable-player", "player-creation" },
  minable = { mining_time = 1, result = "wpr-harmonic-anchor" },
  max_health = 800,
  collision_box = { { -1.4, -1.4 }, { 1.4, 1.4 } },     -- 3x3, the stabilizer's footprint
  selection_box = { { -1.5, -1.5 }, { 1.5, 1.5 } },
  collision_mask = { layers = { wpr_harmonic_anchor = true } },
  selection_priority = 40,
  render_layer = "floor",
  picture = { filename = shared.MOD .. "/graphics/harmonic-anchor.png", size = 320, scale = 0.3 },  -- 3 tiles
  map_color = { 0.7, 0.55, 1.0 },
  subgroup = "wpr-vessels",
  order = "d[anchor]",
}

-- Polychromatic gate: a wall that opens for you, so you can walk in and out of
-- the ship. It seals the hull like a wall.
local gate = table.deepcopy(data.raw["gate"]["gate"])
gate.name = "wpr-polychromatic-gate"
gate.minable = { mining_time = 0.2, result = "wpr-polychromatic-gate" }
gate.icons = { { icon = gate.icon, icon_size = gate.icon_size or 64, tint = TINT } }
gate.icon = nil
gate.max_health = 450
gate.fast_replaceable_group = "wall"
gate.next_upgrade = nil
for k, v in pairs(gate) do
  if type(v) == "table" and k ~= "icons" and k ~= "collision_box" and k ~= "selection_box"
     and k ~= "resistances" and k ~= "minable" then
    util.tint_all(v, TINT)
  end
end
gate.subgroup = "wpr-vessels"
gate.order = "a[wall]-b[gate]"

-- Repair Tower: mends the ship. Every second it heals up to REPAIR_TARGETS
-- damaged buildings aboard its ship (the whole hull, however many
-- stabilizers), each at the rate miasma eats buildings, and every few seconds
-- it rebuilds one destroyed building (a ghost) from the parts kept in its own
-- storage (scripts/repair.lua). Off a ship it works within one stabilizer's
-- reach. Needs no power. A container, so players stock it with spare parts.
-- Prototype art: the roboport's base at half size, tinted.
local roboport = data.raw["roboport"]["roboport"]
local tower_picture = util.still(roboport.base, TINT)
if tower_picture then
  for _, l in pairs(tower_picture.layers) do
    l.scale = (l.scale or 1) * 0.5
    if l.shift then l.shift = { (l.shift[1] or l.shift.x or 0) * 0.5, (l.shift[2] or l.shift.y or 0) * 0.5 } end
  end
end
local tower = {
  type = "container",
  name = "wpr-repair-tower",
  inventory_size = 20,
  icons = { { icon = roboport.icon, icon_size = roboport.icon_size or 64, tint = TINT } },
  flags = { "placeable-player", "player-creation" },
  minable = { mining_time = 0.5, result = "wpr-repair-tower" },
  max_health = 400,
  corpse = "small-remnants",
  collision_box = { { -0.9, -0.9 }, { 0.9, 0.9 } },
  selection_box = { { -1, -1 }, { 1, 1 } },
  picture = tower_picture or { filename = roboport.icon, size = 64, tint = TINT },
  open_sound = data.raw["container"]["steel-chest"].open_sound,
  close_sound = data.raw["container"]["steel-chest"].close_sound,
  subgroup = "wpr-vessels",
  order = "c[console]-b[repair-tower]",
}

-- The interstice cuts a laser turret's range: while a ship crosses, its laser
-- turrets are swapped for this copy (scripts/turret_swap.lua) and back on
-- landing, so turrets on one side of the deck don't fire across it at Echoes
-- on the other: each side has to hold its own stretch of wall. Players never
-- build it: it looks, mines and blueprints as a laser turret. Same damage and
-- power; range PHASE_TURRET_RANGE instead of 24.
local PHASE_TURRET_RANGE = 10
local laser = table.deepcopy(data.raw["electric-turret"]["laser-turret"])
laser.name = "wpr-phase-laser-turret"
laser.minable = { mining_time = 0.5, result = "laser-turret" }
laser.placeable_by = { item = "laser-turret", count = 1 }
laser.localised_name = { "entity-name.laser-turret" }
laser.localised_description = { "entity-description.wpr-phase-laser-turret" }
laser.hidden = true
laser.hidden_in_factoriopedia = true
laser.next_upgrade = nil
laser.attack_parameters.range = PHASE_TURRET_RANGE
if laser.prepare_range then laser.prepare_range = PHASE_TURRET_RANGE + 4 end
laser.subgroup = "wpr-vessels"
laser.order = "c[console]-c[phase-laser-turret]"

data:extend({ wall, gate, stabilizer, console, anchor, tower, laser })
