-- Small helpers for building prototype art out of vanilla graphics.
local util = {}

-- Tint every non-shadow, non-light layer of a sprite/animation table, in place.
function util.tint_all(t, tint)
  if type(t) ~= "table" then return t end
  if t.filename or t.filenames or t.stripes then
    if not (t.draw_as_shadow or t.draw_as_light or t.draw_as_glow or t.blend_mode == "additive") then
      t.tint = tint
    end
  end
  for k, v in pairs(t) do
    if type(v) == "table" and k ~= "tint" and k ~= "shift" then util.tint_all(v, tint) end
  end
  return t
end

-- The first frame/direction of a sprite or animation as a static, tinted picture.
function util.still(t, tint)
  local layers = {}
  local function add(l)
    if type(l) ~= "table" then return end
    if l.layers then for _, s in pairs(l.layers) do add(s) end return end
    if not l.filename then return end
    if l.draw_as_light or l.draw_as_glow or l.blend_mode == "additive" then return end
    layers[#layers + 1] = {
      filename = l.filename, width = l.width or l.size, height = l.height or l.size, scale = l.scale,
      shift = l.shift, x = 0, y = 0, draw_as_shadow = l.draw_as_shadow,
      tint = (not l.draw_as_shadow) and tint or nil,
    }
  end
  add(t)
  if #layers == 0 then return nil end
  return { layers = layers }
end

return util
