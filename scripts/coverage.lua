-- Stability Pylon coverage geometry, Fulgora style.
--
-- A pylon covers a circle of radius R. Where pylons sit near each other, the
-- gap between them fills in, the way lightning rods' protection flows together:
-- a spot is covered unless a "strike" disc of radius S could sit there without
-- touching any pylon's circle. In shape terms that's a morphological closing:
-- grow every circle by S (to G = R + S), merge them into D, then shrink back by S.
--
--   * D's outline is the free (uncovered) parts of each grown circle, plus the
--     corners where two grown circles cross;
--   * a point is covered when it's inside a pylon's circle, or inside D and at
--     least S from D's outline;
--   * the coverage outline is the set of points exactly S from D's outline:
--     each pylon's circle (radius R) where its grown circle is free, and a
--     circle of radius S around each corner, both clipped to where they really
--     are S away from everything else.
--
-- Only pylons close enough to really bridge shape each other (closer than
-- 2 * sqrt(G^2 - S^2), where a strike disc no longer fits between them). Pylons
-- are grouped by those bridges and each group is shaped on its own, so two
-- pylons just out of reach stay clean circles instead of growing points
-- toward each other.
--
-- Pure maths, no game objects: scripts/pylons.lua draws the outline and fill,
-- scripts/stability.lua uses covered() for the bonus.
--
-- Pylons are passed as a list of { x = .., y = .. }.

local geom = {}

local TAU = math.pi * 2
local STEP = 0.5          -- outline clipping resolution, in tiles along the arc

-- Uncovered parts of a circle, given covered {from, to} angle ranges: {start, length} arcs.
local function free_arcs(ranges)
  local segs = {}
  for _, r in pairs(ranges) do
    if r.full then return {} end
    local s, e = r[1] % TAU, r[2] % TAU
    if s <= e then segs[#segs + 1] = { s, e }
    else segs[#segs + 1] = { s, TAU }; segs[#segs + 1] = { 0, e } end
  end
  table.sort(segs, function(p, q) return p[1] < q[1] end)
  local arcs, at = {}, 0
  for _, sg in ipairs(segs) do
    if sg[1] > at then arcs[#arcs + 1] = { at, sg[1] - at } end
    if sg[2] > at then at = sg[2] end
  end
  if at < TAU then arcs[#arcs + 1] = { at, TAU - at } end
  return arcs
end

-- A coarse grid so each lookup only checks nearby pylons and corners.
local function grid_key(cell, x, y) return math.floor(x / cell) * 65536 + math.floor(y / cell) end
local function grid_add(grid, cell, x, y, v)
  local k = grid_key(cell, x, y)
  local b = grid[k]
  if not b then b = {}; grid[k] = b end
  b[#b + 1] = v
end
local function grid_near(grid, cell, x, y, fn)
  local gx, gy = math.floor(x / cell), math.floor(y / cell)
  for ix = gx - 1, gx + 1 do
    for iy = gy - 1, gy + 1 do
      local b = grid[ix * 65536 + iy]
      if b then for k = 1, #b do fn(b[k]) end end
    end
  end
end

-- D's outline: free arcs per pylon and the uncovered corners, with lookup grids.
function geom.grown_parts(c, G)
  local n, G2, cell = #c, G * G, 2 * G
  local pgrid = {}
  for i = 1, n do grid_add(pgrid, cell, c[i].x, c[i].y, i) end
  local arcs, corners, cgrid = {}, {}, {}
  for i = 1, n do
    local ranges = {}
    grid_near(pgrid, cell, c[i].x, c[i].y, function(j)
      if j == i then return end
      local dx, dy = c[j].x - c[i].x, c[j].y - c[i].y
      local d = math.sqrt(dx * dx + dy * dy)
      if d < 1e-6 then
        if j < i then ranges[#ranges + 1] = { full = true } end      -- duplicate: keep the first
      elseif d < 2 * G then
        local theta = math.atan2(dy, dx)
        local alpha = math.acos(d / (2 * G))
        ranges[#ranges + 1] = { theta - alpha, theta + alpha }
      end
    end)
    arcs[i] = free_arcs(ranges)
  end
  for i = 1, n do
    grid_near(pgrid, cell, c[i].x, c[i].y, function(j)
      if j <= i then return end
      local a, b = c[i], c[j]
      local dx, dy = b.x - a.x, b.y - a.y
      local d2 = dx * dx + dy * dy
      local d = math.sqrt(d2)
      if d > 1e-6 and d < 2 * G then
        local h = math.sqrt(math.max(0, G2 - d2 / 4))
        local mx, my = a.x + dx / 2, a.y + dy / 2
        local ox, oy = -dy / d * h, dx / d * h
        for _, p in pairs({ { mx + ox, my + oy }, { mx - ox, my - oy } }) do
          local hidden = false
          grid_near(pgrid, cell, p[1], p[2], function(k)
            if hidden or k == i or k == j then return end
            local ex, ey = p[1] - c[k].x, p[2] - c[k].y
            if ex * ex + ey * ey < G2 - 1e-6 then hidden = true end
          end)
          if not hidden then
            local corner = { x = p[1], y = p[2] }
            corners[#corners + 1] = corner
            grid_add(cgrid, cell, corner.x, corner.y, corner)
          end
        end
      end
    end)
  end
  return { arcs = arcs, corners = corners, G = G, cell = cell, pgrid = pgrid, cgrid = cgrid }
end

local function in_arcs(arcs, angle)
  for _, a in pairs(arcs) do
    if (angle - a[1]) % TAU <= a[2] then return true end
  end
  return false
end

-- Is (x, y) inside D and at least `need` from D's outline?
local function deep_enough(c, parts, x, y, need)
  local G, inside, ok = parts.G, false, true
  grid_near(parts.pgrid, parts.cell, x, y, function(i)
    if not ok then return end
    local dx, dy = x - c[i].x, y - c[i].y
    local d = math.sqrt(dx * dx + dy * dy)
    if d < G then inside = true end
    if math.abs(G - d) < need and d > 1e-9 and in_arcs(parts.arcs[i], math.atan2(dy, dx)) then ok = false end
  end)
  if not (ok and inside) then return false end
  local need2 = need * need
  grid_near(parts.cgrid, parts.cell, x, y, function(p)
    if ok and (x - p.x) ^ 2 + (y - p.y) ^ 2 < need2 then ok = false end
  end)
  return ok
end

-- Split pylons into groups linked by real bridges, and shape each group.
-- Returns a list of { c = pylons, parts = grown_parts }.
function geom.prepare(c, R, S)
  local G = R + S
  local reach = 2 * math.sqrt(math.max(0, G * G - S * S))
  local reach2 = reach * reach
  local n = #c
  local parent = {}
  for i = 1, n do parent[i] = i end
  local function find(i)
    while parent[i] ~= i do parent[i] = parent[parent[i]]; i = parent[i] end
    return i
  end
  local pgrid, cell = {}, math.max(reach, 1)
  for i = 1, n do grid_add(pgrid, cell, c[i].x, c[i].y, i) end
  for i = 1, n do
    grid_near(pgrid, cell, c[i].x, c[i].y, function(j)
      if j > i and (c[i].x - c[j].x) ^ 2 + (c[i].y - c[j].y) ^ 2 < reach2 then
        parent[find(i)] = find(j)
      end
    end)
  end
  local groups, order = {}, {}
  for i = 1, n do
    local r = find(i)
    if not groups[r] then groups[r] = {}; order[#order + 1] = r end
    table.insert(groups[r], c[i])
  end
  local prep = {}
  for _, r in ipairs(order) do
    local sub = groups[r]
    prep[#prep + 1] = { c = sub, parts = (S > 0 and #sub > 1) and geom.grown_parts(sub, G) or nil }
  end
  return prep
end

-- Is (x, y) covered? `prep` from prepare(c, R, S) (built if missing).
function geom.covered(c, x, y, R, S, prep)
  local R2 = R * R
  for i = 1, #c do
    local dx, dy = x - c[i].x, y - c[i].y
    if dx * dx + dy * dy <= R2 then return true end
  end
  if S <= 0 or #c < 2 then return false end
  prep = prep or geom.prepare(c, R, S)
  for _, g in pairs(prep) do
    if g.parts and deep_enough(g.c, g.parts, x, y, S - 1e-6) then return true end
  end
  return false
end

-- Keep only the parts of an arc that really sit S from D's outline.
local function clip(c, parts, S, cx, cy, r, start, len, out)
  local n = math.max(1, math.ceil(len * r / STEP))
  local run
  for k = 0, n - 1 do
    local a = start + len * (k + 0.5) / n
    local ok = deep_enough(c, parts, cx + r * math.cos(a), cy + r * math.sin(a), S - 0.05)
    if ok then
      if not run then run = start + len * k / n end
    elseif run then
      out[#out + 1] = { x = cx, y = cy, radius = r, start = run, angle = start + len * k / n - run }
      run = nil
    end
  end
  if run then out[#out + 1] = { x = cx, y = cy, radius = r, start = run, angle = start + len - run } end
end

-- The coverage outline: a list of { x, y, radius, start, angle } arcs
-- (x, y = the arc's centre; angles in radians, increasing clockwise on screen),
-- and the prepared groups, for covered() checks on the same set.
function geom.outline(c, R, S)
  local out = {}
  local prep = geom.prepare(c, R, S)
  for _, g in pairs(prep) do
    local gc, parts = g.c, g.parts
    if not parts then
      for i = 1, #gc do out[#out + 1] = { x = gc[i].x, y = gc[i].y, radius = R, start = 0, angle = TAU } end
    else
      for i = 1, #gc do
        for _, a in pairs(parts.arcs[i]) do
          if a[2] > 1e-3 then clip(gc, parts, S, gc[i].x, gc[i].y, R, a[1], a[2], out) end
        end
      end
      for _, p in pairs(parts.corners) do clip(gc, parts, S, p.x, p.y, S, 0, TAU, out) end
    end
  end
  return out, prep
end

return geom
