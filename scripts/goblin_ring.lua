-- Draws Media/GoblinRing.tga: the portrait medallion's ring while Goblinomics is on (S.GoblinSwitch:SetPortrait).
-- A goblin-green metal annulus, lit from the top left, with colour, shading and alpha baked in (drawn as is, no tint).
-- 128 x 128, 32-bit, bottom-left origin, like the other Media/*.tga. The band runs from RING_IN to the texture's edge;
-- Skin.lua sizes the texture so it covers the client's own ring art (Skin.lua PORTRAIT_RING_OUT).
--
--   lua5.1 scripts/goblin_ring.lua                 # from the repo root
--   ffmpeg -y -i ForeverAuctionatorLedger/Media/GoblinRing.tga playground/media/goblin-ring.png
local SIZE = 128
local RING_IN = 0.80 / 1.03 -- the band's inner radius over its outer: 0.80 of the portrait's half width over Skin.lua PORTRAIT_RING_OUT
local SS = 4 -- supersamples per axis

local DARK = { 0.07, 0.17, 0.04 } -- shadowed metal
local BASE = { 0.36, 0.70, 0.20 } -- lit metal, around S.GOBLIN_GREEN
local SHINE = { 0.86, 1.00, 0.62 } -- the highlight
local L = { -0.55, 0.55, 0.63 } -- light from the top left, towards the viewer (x right, y up, z out)
local H = { L[1], L[2], L[3] + 1 } -- half vector to a viewer straight above

local function norm(v)
  local n = math.sqrt(v[1] ^ 2 + v[2] ^ 2 + v[3] ^ 2)
  return { v[1] / n, v[2] / n, v[3] / n }
end
L, H = norm(L), norm(H)

local function mix(a, b, t) return a + (b - a) * t end
local function clamp(x) return x < 0 and 0 or (x > 1 and 1 or x) end

-- Colour of the band at (x, y) from the centre, in texture radii (1 = the edge); nil outside it.
local function shade(x, y)
  local d = math.sqrt(x * x + y * y)
  if d < RING_IN or d > 1 then return nil end
  local t = (d - RING_IN) / (1 - RING_IN) -- 0 inner edge, 1 outer edge
  -- a round bead across the band: the normal tips inward at the inner edge and outward at the outer one
  local a = (t - 0.5) * math.pi
  local nr, nz = math.sin(a), math.cos(a)
  local n = { x / d * nr, y / d * nr, nz }
  local diff = clamp(n[1] * L[1] + n[2] * L[2] + n[3] * L[3])
  local spec = clamp(n[1] * H[1] + n[2] * H[2] + n[3] * H[3]) ^ 24
  local c = {}
  for i = 1, 3 do c[i] = mix(mix(DARK[i], BASE[i], diff), SHINE[i], spec * 0.85) end
  -- a thin dark rim on both edges, so the band reads crisp on the bronze frame and on the head
  local rim = math.min(t, 1 - t) / 0.09
  if rim < 1 then
    local k = 0.35 + 0.65 * rim
    for i = 1, 3 do c[i] = c[i] * k end
  end
  return c
end

local px = {}
for row = 0, SIZE - 1 do -- bottom-left origin: row 0 is the bottom
  for col = 0, SIZE - 1 do
    local r, g, b, n = 0, 0, 0, 0
    for sy = 0, SS - 1 do
      for sx = 0, SS - 1 do
        local x = ((col + (sx + 0.5) / SS) / SIZE) * 2 - 1
        local y = ((row + (sy + 0.5) / SS) / SIZE) * 2 - 1
        local c = shade(x, y)
        if c then r, g, b, n = r + c[1], g + c[2], b + c[3], n + 1 end
      end
    end
    local alpha = n / (SS * SS)
    if n > 0 then r, g, b = r / n, g / n, b / n end
    local function byte(v) return string.char(math.floor(clamp(v) * 255 + 0.5)) end
    px[#px + 1] = byte(b) .. byte(g) .. byte(r) .. byte(alpha)
  end
end

local header = string.char(0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, SIZE % 256, math.floor(SIZE / 256), SIZE % 256,
  math.floor(SIZE / 256), 32, 8)
local out = assert(io.open("ForeverAuctionatorLedger/Media/GoblinRing.tga", "wb"))
out:write(header, table.concat(px))
out:close()
print("wrote ForeverAuctionatorLedger/Media/GoblinRing.tga")
