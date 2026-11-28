-- Arcs of raw realm energy: a jagged violet bolt between two points, drawn for
-- a few ticks. Used by hull breaches and damaged stabilizers on phase vessels
-- (scripts/vessels.lua) and by energy storms in the shadow realm
-- (scripts/storms.lua). Not sky lightning: the latent energy in the air itself
-- spiking and jumping between structures.

local arcs = {}

arcs.LIFE = 8          -- ticks a bolt stays on screen

function arcs.draw(surface, p, q, life)
  life = life or arcs.LIFE
  local dx, dy = q.x - p.x, q.y - p.y
  local len = math.max(0.01, math.sqrt(dx * dx + dy * dy))
  local nx, ny = -dy / len, dx / len
  local steps = math.max(3, math.floor(len * 1.5))
  local pts = { { p.x, p.y } }
  for i = 1, steps - 1 do
    local t = i / steps
    local j = (math.random() - 0.5) * math.min(1.2, len * 0.25)
    pts[#pts + 1] = { p.x + dx * t + nx * j, p.y + dy * t + ny * j }
  end
  pts[#pts + 1] = { q.x, q.y }
  for i = 1, #pts - 1 do
    rendering.draw_line({ color = { 0.6, 0.35, 1, 0.9 }, width = 5, from = pts[i], to = pts[i + 1],
                          surface = surface, time_to_live = life })
    rendering.draw_line({ color = { 1, 0.95, 1, 1 }, width = 2, from = pts[i], to = pts[i + 1],
                          surface = surface, time_to_live = life })
  end
  for _, at in pairs({ p, q }) do
    rendering.draw_light({ sprite = "utility/light_small", scale = 2, intensity = 0.9, color = { 0.75, 0.5, 1 },
                           target = at, surface = surface, time_to_live = life })
  end
end

return arcs
