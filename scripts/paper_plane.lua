-- Draws Media/PaperPlane.tga: the Mail helper's To: button (FAL-362). A white paper plane flying to the top right,
-- its far wing a darker grey so the fold reads; the UI tints it with the vertex colour, like Media/Cog.tga.
-- 64 x 64, 32-bit, bottom-left origin, like the other Media/*.tga. playground/app.js draws the same polygons.
--
--   lua5.1 scripts/paper_plane.lua                 # from the repo root
local SIZE = 64
local SS = 4 -- supersamples per axis

-- x right, y up, 0..1. Each wing: a triangle and its grey level.
local TIP, WING, KEEL, TAIL = { 0.94, 0.86 }, { 0.06, 0.50 }, { 0.44, 0.40 }, { 0.60, 0.10 }
local PARTS = { { TIP, WING, KEEL, 1.0 }, { TIP, KEEL, TAIL, 0.62 } }

local function side(a, b, x, y) return (b[1] - a[1]) * (y - a[2]) - (b[2] - a[2]) * (x - a[1]) end
local function inside(p, x, y)
  local d1, d2, d3 = side(p[1], p[2], x, y), side(p[2], p[3], x, y), side(p[3], p[1], x, y)
  return (d1 >= 0 and d2 >= 0 and d3 >= 0) or (d1 <= 0 and d2 <= 0 and d3 <= 0)
end

local px = {}
for row = 0, SIZE - 1 do
  for col = 0, SIZE - 1 do
    local grey, n = 0, 0
    for sy = 0, SS - 1 do
      for sx = 0, SS - 1 do
        local x, y = (col + (sx + 0.5) / SS) / SIZE, (row + (sy + 0.5) / SS) / SIZE
        for _, p in ipairs(PARTS) do
          if inside(p, x, y) then grey, n = grey + p[4], n + 1; break end
        end
      end
    end
    local alpha = n / (SS * SS)
    if n > 0 then grey = grey / n end
    local g, a = string.char(math.floor(grey * 255 + 0.5)), string.char(math.floor(alpha * 255 + 0.5))
    px[#px + 1] = g .. g .. g .. a
  end
end

local header = string.char(0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, SIZE % 256, math.floor(SIZE / 256), SIZE % 256,
  math.floor(SIZE / 256), 32, 8)
local out = assert(io.open("ForeverAuctionatorLedger/Media/PaperPlane.tga", "wb"))
out:write(header, table.concat(px))
out:close()
print("wrote ForeverAuctionatorLedger/Media/PaperPlane.tga")
