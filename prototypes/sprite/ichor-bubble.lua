local shared = require("prototypes.shared")
local MOD = shared.MOD

-- Ichor bubble animation (played by control.lua on random ichor tiles)
-- 64x64 frames, 8 per row, 32 frames: 18 rise, 4 pop, 10 ripple.
---------------------------------------------------------------------------

data:extend({
  {
    type = "animation",
    name = "wpr-ichor-bubble",
    filename = MOD .. "/graphics/terrain/ichor-bubble-sheet.png",
    width = 64,
    height = 64,
    frame_count = 32,
    line_length = 8,
    scale = 0.5,
    animation_speed = 0.4,
  },
})
