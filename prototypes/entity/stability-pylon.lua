---------------------------------------------------------------------------
-- Stability Pylon: a shadow realm structure that steadies the machines around
-- it. Free to run, purely a bonus: every shadow machine in its coverage gets
-- +20 points of success (scripts/stability.lua).
--
-- It's also a power pole: it joins the shadow realm's latent energy grid
-- (scripts/latent.lua), so clicking one opens the electric network panel and
-- shows what the shadow factory draws. Its supply area doesn't matter there
-- (the latent grid already covers every open cell), so it isn't drawn.
--
-- Coverage starts at about the lightning rod's reach (shared.PYLON_RANGE) and is
-- drawn as a circle when you hold or hover a pylon. Prototype art: the
-- substation, tinted purple.
---------------------------------------------------------------------------
local shared = require("prototypes.shared")

do
  local TINT = shared.TINT
  local pylon = table.deepcopy(data.raw["electric-pole"]["substation"])

  -- tint every non-shadow, non-light layer purple
  local function tint(l)
    if type(l) ~= "table" then return end
    if l.layers then for _, s in pairs(l.layers) do tint(s) end return end
    if l.filename or l.filenames or l.stripes then
      if not (l.draw_as_shadow or l.draw_as_light or l.blend_mode == "additive") then l.tint = TINT end
    end
  end
  tint(pylon.pictures)

  pylon.name = "wpr-stability-pylon"
  pylon.icon = nil
  pylon.icons = { { icon = data.raw["electric-pole"]["substation"].icon, icon_size = 64, tint = TINT } }
  pylon.minable = { mining_time = 0.5, result = "wpr-stability-pylon" }
  pylon.max_health = 300
  pylon.fast_replaceable_group = nil
  pylon.next_upgrade = nil
  pylon.supply_area_distance = 4
  pylon.radius_visualisation_picture = { filename = "__core__/graphics/empty.png", width = 1, height = 1 }
  pylon.radius_visualisation_specification = {
    sprite = { filename = shared.MOD .. "/graphics/pylon-coverage.png", size = 256 },
    distance = shared.PYLON_RANGE,
    draw_in_cursor = true,
    draw_on_selection = true,
  }
  pylon.subgroup = "wpr-structures"
  pylon.order = "b[stability-pylon]"
  data:extend({ pylon })
end
