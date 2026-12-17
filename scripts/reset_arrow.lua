-- Draws Media/Reset.tga: the Settings page's "back to its default" arrow (FAL-605). A white ring open at the top
-- right with an arrowhead at its right end, turning anticlockwise; the UI tints it with the vertex colour, like
-- Media/Cog.tga. 64 x 64, 32-bit, bottom-left origin, like the other Media/*.tga. playground/app.js draws the same shape.
--
--   lua5.1 scripts/reset_arrow.lua                 # from the repo root
local SIZE = 64
local SS = 4 -- supersamples per axis

-- x right, y up, 0..1: the ring (centre, radius, thickness), its gap (degrees, anticlockwise from the right), the head
local CX, CY, R, T = 0.5, 0.5, 0.32, 0.13
local GAP0, GAP1 = 20, 80 -- the head sits at GAP0 and points into the gap
local HEAD_W, HEAD_L = 0.17, 0.22 -- the head's half-width across the ring and its length along it

local rad = math.pi / 180
local function side(a, b, x, y) return (b[1] - a[1]) * (y - a[2]) - (b[2] - a[2]) * (x - a[1]) end
local function inTri(p, x, y)
  local d1, d2, d3 = side(p[1], p[2], x, y), side(p[2], p[3], x, y), side(p[3], p[1], x, y)
  return (d1 >= 0 and d2 >= 0 and d3 >= 0) or (d1 <= 0 and d2 <= 0 and d3 <= 0)
end
local a = GAP0 * rad
local ux, uy = math.cos(a), math.sin(a) -- outwards at the head
local tx, ty = -math.sin(a), math.cos(a) -- anticlockwise along the ring
local bx, by = CX + ux * R, CY + uy * R
local HEAD = { { bx + ux * HEAD_W, by + uy * HEAD_W }, { bx - ux * HEAD_W, by - uy * HEAD_W },
  { bx + tx * HEAD_L, by + ty * HEAD_L } }

local function inside(x, y)
  if inTri(HEAD, x, y) then return true end
  local dx, dy = x - CX, y - CY
  local d = math.sqrt(dx * dx + dy * dy)
  if d < R - T / 2 or d > R + T / 2 then return false end
  local deg = math.atan2(dy, dx) / rad
  if deg < 0 then deg = deg + 360 end
  return not (deg > GAP0 and deg < GAP1)
end

local px = {}
for row = 0, SIZE - 1 do
  for col = 0, SIZE - 1 do
    local n = 0
    for sy = 0, SS - 1 do
      for sx = 0, SS - 1 do
        if inside((col + (sx + 0.5) / SS) / SIZE, (row + (sy + 0.5) / SS) / SIZE) then n = n + 1 end
      end
    end
    local alpha = string.char(math.floor(n / (SS * SS) * 255 + 0.5))
    px[#px + 1] = "\255\255\255" .. alpha
  end
end

local header = string.char(0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, SIZE % 256, math.floor(SIZE / 256), SIZE % 256,
  math.floor(SIZE / 256), 32, 8)
local out = assert(io.open("ForeverAuctionatorLedger/Media/Reset.tga", "wb"))
out:write(header, table.concat(px))
out:close()
print("wrote ForeverAuctionatorLedger/Media/Reset.tga")
