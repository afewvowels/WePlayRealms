local shared = require("prototypes.shared")
local MOD = shared.MOD

---------------------------------------------------------------------------
-- GUI buttons and hotkeys
---------------------------------------------------------------------------

-- Split view: a button and hotkey to show the paired realm beside this one.
-- The zoom keys are mirrored so the two halves stay at the same scale.
data:extend({
  { type = "sprite", name = "wpr-split-view", filename = MOD .. "/graphics/icons/split-view.png",
    width = 64, height = 64, flags = { "gui-icon" } },
  { type = "sprite", name = "wpr-split-view-white", filename = MOD .. "/graphics/icons/split-view-white.png",
    width = 64, height = 64, flags = { "gui-icon" } },
  { type = "custom-input", name = "wpr-toggle-split", key_sequence = "ALT + S", consuming = "none" },
  { type = "sprite", name = "wpr-cell-planner", filename = MOD .. "/graphics/icons/cell-planner.png",
    width = 64, height = 64, flags = { "gui-icon" } },
  { type = "custom-input", name = "wpr-toggle-planner", key_sequence = "ALT + C", consuming = "none" },
  { type = "sprite", name = "wpr-realm-map", filename = MOD .. "/graphics/icons/realm-map.png",
    width = 64, height = 64, flags = { "gui-icon" } },
  { type = "custom-input", name = "wpr-toggle-realm-map", key_sequence = "ALT + R", consuming = "none" },
  -- clicking a ship console or Harmonic Anchor opens our window for it
  { type = "custom-input", name = "wpr-open-entity", key_sequence = "", linked_game_control = "open-gui", consuming = "none" },
  { type = "custom-input", name = "wpr-zoom-in", key_sequence = "", linked_game_control = "zoom-in", consuming = "none" },
  { type = "custom-input", name = "wpr-zoom-out", key_sequence = "", linked_game_control = "zoom-out", consuming = "none" },
})
