-- Names and colours shared by the prototype files.
return {
  MOD = "__WePlayRealms__",
  GFX = "__WePlayRealmsGraphics1__",
  GATE = "wpr-warpgate",
  TINT = { r = 0.62, g = 0.45, b = 1.0, a = 1.0 },   -- Realms purple
  -- Shadow realm recipes are lossy: each craft succeeds this often. Stability
  -- (pylons, alignment, modules, research) raises it later through productivity.
  SHADOW_SUCCESS = 0.2,
  -- The shadow realm always loses a little: success is capped at 95%.
  -- success = SHADOW_SUCCESS x (1 + productivity), so the cap is 0.95 / 0.2 - 1.
  SHADOW_MAX_PRODUCTIVITY = 0.95 / 0.2 - 1,
  -- The astral realm isn't lossy: chords pay as productivity. A chord of N
  -- machines (all different recipes, up to ASTRAL_CHORD_MAX, a hand on the
  -- piano) gives its astral recipes xN output (+100% per extra note).
  -- Recipes are slow to make up for it.
  ASTRAL_CHORD_MAX = 5,
  ASTRAL_MAX_PRODUCTIVITY = 4.0,      -- x5, a full chord
  -- How much each recipe gains per extra note in its chord, as productivity
  -- (1.0 = +100% per note, so x5 in a full chord). Slow astral recipes earn the
  -- full amount; any recipe not listed (vanilla and other mods' recipes made in
  -- the astral realm) uses ASTRAL_CHORD_WEIGHT_OTHER. It still counts as a note
  -- in its chord either way. Tune per recipe here.
  ASTRAL_CHORD_WEIGHTS = {
    ["wpr-liquid-starlight"] = 1.0,
    ["wpr-liminite"] = 1.0,
    ["wpr-prismatic-lens"] = 1.0,
    ["wpr-stellar-core"] = 1.0,
    ["wpr-astral-science-pack"] = 1.0,
  },
  ASTRAL_CHORD_WEIGHT_OTHER = 0,      -- e.g. 0.05 = +5% per note for a fast vanilla recipe
  -- Stability Pylon reach in tiles (radius), used by the prototype's coverage
  -- circle, the coverage overlay and the bonus itself (a machine counts when
  -- its centre is inside the circle).
  PYLON_RANGE = 12.5,
  -- Gaps between nearby pylons fill in, Fulgora style: a spot stays uncovered
  -- only if a disc this big could sit there without touching any pylon's
  -- circle (scripts/coverage.lua). 0 = plain circles. At 8, four pylons in a
  -- square 28 tiles apart cover the middle too.
  PYLON_STRIKE = 8,
  -- Phase vessels: the Harmonic Stabilizers' combined reach is the ship's bounds,
  -- shaped like pylon coverage (several stabilizers flow into one bigger ship).
  SHIP_RADIUS = 10,
  SHIP_LATENT_MW = 15,          -- latent energy each Harmonic Stabilizer channels while crossing
  SHIP_STRIKE = 8,
  VESSEL_TINT = { r = 0.82, g = 0.72, b = 1.0, a = 1.0 },  -- pale polychromatic lavender
  ANCHOR_TINT = { 0.42, 0.24, 0.72 },                -- the Realm Anchor's darker purple
}
