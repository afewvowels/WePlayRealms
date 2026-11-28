-- WePlay: Realms - last-moment fixes over every mod's prototypes.

---------------------------------------------------------------------------
-- The astral void: only Star Sieves may hang over it. The void tile collides
-- only with the wpr_astral_void layer, so every other entity (from any mod)
-- gets that layer added here (Space Exploration's trick for space tiles).
-- Entities with no collision at all (hidden helpers, decorations) are left
-- alone, and so are things that fly or are only drawn.
---------------------------------------------------------------------------
local ok_util, mask_util = pcall(require, "collision-mask-util")
local DEFAULTS = (data.raw["utility-constants"] and data.raw["utility-constants"]["default"]
                  and data.raw["utility-constants"]["default"].default_collision_masks) or {}

-- An entity's collision mask: its own, or the default for its type.
local function mask_of(type_name, proto)
  if proto.collision_mask then return proto.collision_mask end
  if ok_util and mask_util.get_mask then
    local ok, m = pcall(mask_util.get_mask, proto)
    if ok and m then return m end
  end
  return DEFAULTS[type_name]
end

local SKIP_NAMES = { ["wpr-star-sieve"] = true }
local SKIP_TYPES = {
  ["projectile"] = true, ["artillery-projectile"] = true, ["beam"] = true, ["stream"] = true,
  ["explosion"] = true, ["smoke-with-trigger"] = true, ["particle-source"] = true, ["fire"] = true,
  ["sticker"] = true, ["highlight-box"] = true, ["speech-bubble"] = true,
  ["entity-ghost"] = true, ["tile-ghost"] = true, ["deconstructible-tile-proxy"] = true,
  ["item-request-proxy"] = true, ["arrow"] = true, ["corpse"] = true, ["rail-remnants"] = true,
}

local changed = 0
for type_name, list in pairs(data.raw) do
  if not SKIP_TYPES[type_name] then
    for name, proto in pairs(list) do
      if type(proto) == "table" and proto.collision_box and not SKIP_NAMES[name] then
        local mask = mask_of(type_name, proto)
        if mask and mask.layers and next(mask.layers) then
          mask = table.deepcopy(mask)
          mask.layers["wpr_astral_void"] = true
          proto.collision_mask = mask
          changed = changed + 1
        end
      end
    end
  end
end
log("[WePlay: Realms] astral void: kept " .. changed .. " entity prototypes off the void (only Star Sieves hang over it)")
