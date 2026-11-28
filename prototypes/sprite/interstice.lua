local shared = require("prototypes.shared")
local MOD = shared.MOD
local GFX = shared.GFX

---------------------------------------------------------------------------
-- The interstice: island sprites, the tunnel, its backdrop clips, glow
-- rings, bow shock and aurora (all drawn by scripts/transit.lua).
---------------------------------------------------------------------------

-- Interstice islands redrawn as sprites, so the tunnel can pass beneath them.
-- Dirt squares reuse the dirt tile's own texture (first 8x8 variant); edge
-- pieces come from a procedural dual-grid sheet (14 shapes x 3 variants).
do
  local sprites = {}
  for x = 0, 7 do
    for y = 0, 7 do
      sprites[#sprites + 1] = {
        type = "sprite", name = "wpr-isle-dirt-" .. x .. "-" .. y,
        filename = MOD .. "/graphics/terrain/shadow-dirt-dark.png",
        x = x * 64, y = y * 64, width = 64, height = 64, scale = 0.5,
      }
    end
  end
  for bits = 1, 14 do
    for v = 0, 2 do
      sprites[#sprites + 1] = {
        type = "sprite", name = "wpr-isle-edge-" .. bits .. "-" .. v,
        filename = MOD .. "/graphics/terrain/island-edges.png",
        x = bits * 64, y = v * 128, width = 64, height = 128, scale = 0.5,
      }
    end
  end
  data:extend(sprites)
end

-- The interstice tunnel, all sprites (they sort by render layer; script arcs
-- and lines don't). White, tinted at runtime. Bands are ragged rings whose
-- inner/outer radius ratio matches the band growth, so they nest seamlessly.
do
  local sprites = {
    { type = "sprite", name = "wpr-tunnel-ring", filename = MOD .. "/graphics/entity/tunnel-ring.png",
      width = 512, height = 512, scale = 0.5 },
    { type = "sprite", name = "wpr-tunnel-streak", filename = MOD .. "/graphics/entity/tunnel-streak.png",
      width = 8, height = 128, scale = 0.5 },
  }
  for v = 0, 2 do
    sprites[#sprites + 1] = { type = "sprite", name = "wpr-tunnel-mist-" .. v,
      filename = MOD .. "/graphics/entity/tunnel-mist-" .. v .. ".png", width = 512, height = 512, scale = 0.5 }
  end
  for v = 0, 3 do
    sprites[#sprites + 1] = { type = "sprite", name = "wpr-tunnel-band-" .. v,
      filename = MOD .. "/graphics/entity/tunnel-band-" .. v .. ".png", width = 512, height = 512, scale = 0.5 }
  end
  data:extend(sprites)
end

-- The tunnel backdrop, from the graphics mod: seven 3-second clips that
-- chain seamlessly (see transit.lua). Each is 45 frames of 960x540 (16:9) at
-- 30 fps (half the game's 60), 4 x 7 frames per sheet over two sheets.
-- No transparency, so they're stored as RGB only (BC1): half the video memory.
for _, clip in pairs({ "straight", "to_right", "right", "from_right", "to_left", "left", "from_left" }) do
  data:extend({ {
    type = "animation", name = "wpr-tunnel-" .. clip,
    filenames = {
      GFX .. "/graphics/interstice/tunnel-" .. clip .. "-1.jpg",
      GFX .. "/graphics/interstice/tunnel-" .. clip .. "-2.jpg",
    },
    lines_per_file = 7, line_length = 4,
    priority = "no-atlas", color_channels = 3,
    width = 960, height = 540, frame_count = 45,
    animation_speed = 0.5,
  } })
end

-- Glow band ring for the tunnel (transit.lua): white, tinted at runtime and
-- drawn additively so it brightens the tunnel like light.
-- Four variants, each masked by its own noise around the ring, so a band is
-- bright arcs and dim gaps rather than an even circle.
for v = 0, 3 do
  data:extend({ {
    type = "sprite", name = "wpr-tunnel-glow-ring-" .. v,
    filename = MOD .. "/graphics/entity/tunnel-glow-ring-" .. v .. ".png",
    width = 256, height = 256, scale = 0.5, blend_mode = "additive",
  } })
end

-- Bow-shock streamer: plasma streaming outward over the platform's rim.
-- White, tinted at runtime; rotated at runtime to point away from the centre.
data:extend({
  {
    type = "sprite",
    name = "wpr-shock",
    filename = MOD .. "/graphics/entity/shock.png",
    width = 24,
    height = 96,
    scale = 0.5,
  },
})

-- Aurora curtain that rises from the platform's rim during a crossing.
-- White, tinted at runtime; 0.5 x 2 tiles, anchored at its base.
data:extend({
  {
    type = "sprite",
    name = "wpr-aurora",
    filename = MOD .. "/graphics/entity/aurora.png",
    width = 32,
    height = 128,
    scale = 0.5,
    shift = { 0, -1 },
  },
})

-- A phase vessel's hull in the interstice, redrawn as sprites over the tunnel
-- (scripts/tunnel.lua) like the raft's dirt. Plain panels, lavender like the plating.
do
  local sprites = {}
  for v = 0, 3 do
    sprites[#sprites + 1] = {
      type = "sprite", name = "wpr-hull-panel-" .. v,
      filename = MOD .. "/graphics/terrain/hull-panel-" .. v .. ".png",
      width = 64, height = 64, scale = 0.5, tint = shared.VESSEL_TINT,
    }
  end
  data:extend(sprites)
end

-- Luminous shards drifting down the tunnel (scripts/tunnel.lua), from the
-- graphics mod: urchins (0, 2, 4) and geodes (1, 3, 5). 32 tumble frames of
-- 96 px (1.5 tiles at scale 1; resized at runtime as they rush past), plus a
-- glow layer on black, drawn additively.
for v = 0, 5 do
  data:extend({
    {
      type = "animation", name = "wpr-shard-" .. v,
      filename = GFX .. "/graphics/interstice/shards-" .. v .. ".png",
      width = 96, height = 96, frame_count = 32, line_length = 8, scale = 0.5,
      animation_speed = 0.25,
    },
    {
      type = "animation", name = "wpr-shard-" .. v .. "-glow",
      filename = GFX .. "/graphics/interstice/shards-" .. v .. "-glow.png",
      width = 96, height = 96, frame_count = 32, line_length = 8, scale = 0.5,
      animation_speed = 0.25, blend_mode = "additive", color_channels = 3,
    },
  })
end
