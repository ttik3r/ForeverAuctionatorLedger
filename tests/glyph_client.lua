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

-- Palatino x FRIZ without a client table; the same key is measured again after each table change, so a stale
-- PG.measure cache shows as a wrong width
PG.setClientGlyphs(nil)
eq(PG.measure("A", 12), 778 * 1.08 * 12 / 1000, "fallback A")
eq(PG.measure("M", 12), 946 * 1.08 * 12 / 1000, "fallback M")

PG.setClientGlyphs({ em = { [10] = { [65] = 600, ["·"] = 300 }, [14] = { [65] = 700 } } })
eq(PG.measure("A", 12), 600 * 12 / 1000 + 0, "client table replaces the cached fallback")
eq(PG.measure("AA", 10), 12, "client size 10")
eq(PG.measure("AA", 11), 13.2, "size 11 uses the 10 row")
eq(PG.measure("A", 14), 9.8, "client size 14")
eq(PG.measure("A·", 10), 9, "client symbol")
PG.setClientGlyphs({ em = { [10] = { [65] = 600 } } })
-- a glyph the client table lacks keeps the Palatino x FRIZ width
eq(PG.measure("M", 10), 946 * 1.08 * 10 / 1000, "missing glyph falls back")

PG.setClientGlyphs(nil)
eq(PG.measure("A", 12), 778 * 1.08 * 12 / 1000, "cleared table falls back (cached under the client table before)")
eq(PG.measure("M", 12), 946 * 1.08 * 12 / 1000, "cleared table falls back, M")
eq(PG.measure("A", 10), 778 * 1.08 * 10 / 1000, "cleared table falls back, A at 10")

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

-- a size with 14 glyphs writes every one, exactly (the row writer wraps at 6 per line)
local row, n = {}, 0
for b = 65, 76 do row[b] = 500 + b + 0.5; n = n + 1 end
row["\194\183"], row["\226\128\148"] = 250.5, 1000; n = n + 2
local big = { glyphs = { font = "F", build = 1, sizes = { 12 }, em = { [12] = row } } }
local function check(tt, what)
  local count = 0
  for k, w in pairs(tt.em[12]) do count = count + 1; eq(w, row[k], what .. " " .. tostring(k)) end
  if count ~= n then failures = failures + 1; say("FAIL " .. what .. ": " .. count .. " glyphs, want " .. n) end
end
check((loadstring or load)(assert(Conv.convert(big))) (), "converted row")

-- the command line: lua scripts/glyphs_from_probe.lua <SavedVariables> --out FILE
local sv, out = os.tmpname(), os.tmpname()
local f = assert(io.open(sv, "wb"))
f:write("AHLEDGER_PROBE = {\n  [\"log\"] = {},\n  [\"glyphs\"] = {\n    [\"font\"] = \"F\", [\"build\"] = 1, [\"sizes\"] = { 12 },\n    [\"em\"] = { [12] = {")
for k, w in pairs(row) do f:write((type(k) == "number" and string.format("[%d]", k) or string.format("[%q]", k)) .. " = " .. w .. ", ") end
f:write("} },\n  },\n}\n"); f:close()
local interp = arg and arg[-1] or "lua5.1"
local ok = os.execute(string.format("%s scripts/glyphs_from_probe.lua '%s' --out '%s' >/dev/null", interp, sv, out))
assert(ok == 0 or ok == true, "converter CLI failed")
local cli = assert((loadstring or load)(assert(io.open(out, "rb")):read("*a")))()
check(cli, "cli row")
os.remove(sv); os.remove(out)

if failures > 0 then os.exit(1) end
say("glyph_client: ok")
