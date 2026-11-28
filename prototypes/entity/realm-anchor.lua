---------------------------------------------------------------------------
-- Realm Anchor: holds a shadow cell open. Placed in the normal realm above the
-- cell; a second one at the same spot in the shadow realm braces it. Its only
-- upkeep is power, set by script (anchors.lua). Prototype art: the beacon's own
-- graphics, tinted dark purple.
---------------------------------------------------------------------------
local shared = require("prototypes.shared")

do
  local TINT = shared.ANCHOR_TINT
  local beacon = data.raw["beacon"]["beacon"]

  -- Collect the beacon's sprite layers as a static picture (first frame).
  local layers = {}
  local function add_layer(l)
    if type(l) ~= "table" then return end
    if l.layers then for _, sub in pairs(l.layers) do add_layer(sub) end return end
    if not l.filename then return end              -- skip stripes/filenames sheets
    if l.draw_as_light or l.blend_mode == "additive" then return end
    layers[#layers + 1] = {
      filename = l.filename, width = l.width or l.size, height = l.height or l.size, scale = l.scale,
      shift = l.shift, x = 0, y = 0, draw_as_shadow = l.draw_as_shadow,
      tint = (not l.draw_as_shadow) and TINT or nil,
    }
  end
  local gs = beacon.graphics_set
  if gs and gs.animation_list then
    for _, entry in pairs(gs.animation_list) do add_layer(entry.animation) end
  end
  local picture
  if #layers > 0 then
    picture = { layers = layers }
  else                                             -- fallback: the beacon icon
    picture = { filename = beacon.icon, size = 64, scale = 0.75, tint = TINT }
  end

  data:extend({
    {
      type = "electric-energy-interface",
      name = "wpr-realm-anchor",
      icons = { { icon = beacon.icon, icon_size = beacon.icon_size or 64, tint = TINT } },
      flags = { "placeable-player", "player-creation" },
      minable = { mining_time = 0.5, result = "wpr-realm-anchor" },
      max_health = 400,
      corpse = "beacon-remnants",
      collision_box = { { -1.2, -1.2 }, { 1.2, 1.2 } },
      selection_box = { { -1.5, -1.5 }, { 1.5, 1.5 } },
      energy_source = {
        type = "electric",
        usage_priority = "secondary-input",
        buffer_capacity = "20MJ",
        input_flow_limit = "1GW",
        output_flow_limit = "0W",
      },
      energy_production = "0W",
      energy_usage = "1MW",                         -- replaced by script per cell
      gui_mode = "none",
      picture = picture,
      subgroup = "wpr-structures",
      order = "a[anchor]",
    },
  })
end
