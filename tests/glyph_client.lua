-- The headless text measure: the client's glyph table (FAL-192) when one is installed, Palatino x FRIZ otherwise.
__read = function(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a"); f:close(); return s
end
local say = print
dofile("playground/wow/load.lua")
local PG = PG
local Conv = dofile("scripts/glyphs_from_probe.lua")
local failures = 0
local function eq(got, want, what)
  if math.abs(got - want) > 1e-6 then failures = failures + 1; say("FAIL " .. what .. ": got " .. got .. ", want " .. want) end
end

local fallbackA, fallbackM = PG.measure("A", 12), PG.measure("M", 12)
local fileExists = io.open("playground/wow/glyphs_client.lua") ~= nil
if not fileExists then eq(fallbackA, 778 * 1.08 * 12 / 1000, "fallback A") end

PG.setClientGlyphs({ em = { [10] = { [65] = 600, ["·"] = 300 }, [14] = { [65] = 700 } } })
eq(PG.measure("AA", 10), 12, "client size 10")
eq(PG.measure("AA", 11), 13.2, "size 11 uses the 10 row")
eq(PG.measure("A", 14), 9.8, "client size 14")
eq(PG.measure("A·", 10), 9, "client symbol")
PG.setClientGlyphs({ em = { [10] = { [65] = 600 } } })
-- a glyph the client table lacks keeps the Palatino x FRIZ width
eq(PG.measure("M", 10), 946 * 1.08 * 10 / 1000, "missing glyph falls back")

PG.setClientGlyphs(nil)
eq(PG.measure("A", 12), fallbackA, "cleared table falls back")
eq(PG.measure("M", 12), fallbackM, "cleared table falls back, M")

-- converter: probe SavedVariables shape -> data file that loads back to the same widths
local text = assert(Conv.convert({ glyphs = { font = "Fonts\\FRIZQT__.TTF", build = 60100,
  sizes = { 12, 10 }, em = { [10] = { [65] = 600.5, ["\194\183"] = 300 }, [12] = { [65] = 610 } } } }))
local t = assert((loadstring or load)(text))()
eq(t.em[10][65], 600.5, "converted A")
eq(t.em[10]["\194\183"], 300, "converted symbol")
eq(t.em[12][65], 610, "converted size 12")
assert(t.font == "Fonts\\FRIZQT__.TTF" and t.build == 60100)
assert(not Conv.convert({}), "no glyphs is refused")
assert(not Conv.convert({ glyphs = { sizes = { 10 }, em = { [10] = { [65] = 0 } } } }), "zero width is refused")

if failures > 0 then os.exit(1) end
say("glyph_client: ok")
