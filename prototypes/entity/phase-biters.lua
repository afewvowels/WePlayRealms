local util = require("prototypes.util")

---------------------------------------------------------------------------
-- Echoes: what lives in the interstice (scripts/threats.lua). Luminous
-- figures, afterimages of whatever has passed between the realms; out of the
-- in-between they unravel, which is why the realms are empty. They're drawn to
-- the hum of a phase field and go for a ship's Harmonic Stabilizers, chewing
-- through the polychromatic walls to get at them. They run across the void,
-- which nothing else can cross, but are solid against buildings.
-- Made of light: ECHO_LASER_RESIST of laser damage passes through them.
-- Prototype art: the vanilla biters, tinted pale luminous gold (the story:
-- biters that fell through open rifts and were changed). Custom art later.
-- (Prototype names stay wpr-phase-*-biter so existing saves keep them.)
---------------------------------------------------------------------------

local collision_mask_util = require("__core__/lualib/collision-mask-util")

local PHASE_TINT = { r = 1.0, g = 0.93, b = 0.72, a = 1.0 }   -- pale luminous gold
local ECHO_LASER_RESIST = 50                                     -- percent, to tune

-- Their collision: a biter's usual layers, minus the ones the interstice void
-- blocks with (it's a copy of out-of-map), so the void is open ground to them.
local void = data.raw["tile"]["wpr-interstice-void"]
local function phase_mask(unit)
  local mask = table.deepcopy(collision_mask_util.get_mask(unit))
  for layer in pairs((void.collision_mask or {}).layers or {}) do mask.layers[layer] = nil end
  -- still solid against buildings and each other
  mask.layers.is_object = true
  mask.layers.is_lower_object = true
  return mask
end

for _, size in pairs({ "small", "medium", "big", "behemoth" }) do
  local base = data.raw["unit"][size .. "-biter"]
  if base then
    local u = table.deepcopy(base)
    u.name = "wpr-phase-" .. size .. "-biter"
    u.localised_name = { "entity-name.wpr-phase-biter", { "entity-name." .. size .. "-biter" } }
    u.localised_description = { "entity-description.wpr-phase-biter" }
    u.collision_mask = phase_mask(base)
    u.run_animation = util.tint_all(table.deepcopy(base.run_animation), PHASE_TINT)
    if u.attack_parameters and u.attack_parameters.animation then
      u.attack_parameters.animation = util.tint_all(table.deepcopy(base.attack_parameters.animation), PHASE_TINT)
    end
    -- made of light: lasers mostly pass through
    local res = {}
    for _, r in pairs(u.resistances or {}) do if r.type ~= "laser" then res[#res + 1] = r end end
    res[#res + 1] = { type = "laser", percent = ECHO_LASER_RESIST }
    u.resistances = res
    u.loot = nil
    u.absorptions_to_join_attack = nil
    u.order = "z[wpr]-" .. (u.order or size)
    u.hidden_in_factoriopedia = true
    data:extend({ u })
  end
end
