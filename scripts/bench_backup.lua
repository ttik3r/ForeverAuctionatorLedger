-- Login cost of the saved-data backup and migrations (Core/DB.lua Init), measured on a synthetic heavy save
-- (40k postings, 25k sales, 5k purchases, 10k failures, 20k other records, 20k loot lines, 2k crafts, 2k
-- imported keys, candles for 2,000 items x 365 days; the candles are not backed up) or on a SavedVariables
-- file. Run from the repo root:
--   lua5.1 scripts/bench_backup.lua                 synthetic heavy save
--   lua5.1 scripts/bench_backup.lua <file.lua>      a SavedVariables file (it sets AGB_DB, META, BAK)
-- Each line is one DB.Init: its time and the bytes allocated (garbage collector stopped).
io.stdout:setvbuf("no")
local NOW = 1800000000
function time() return NOW end
date = os.date
SlashCmdList = {}
function UnitName() return "Hero" end
function GetRealmName() return "Realm" end
function UnitFactionGroup() return "Alliance" end
-- The .toc's files in its order, as tests/run.lua loads them: DB.Init's migrations call into the other modules.
for line in io.lines("AuctionatorGoblin/AuctionatorGoblin.toc") do
  local f = line:match("^Source/(.+)%.lua%s*$")
  if f and (not f:match("^UI/") or f == "UI/Common") then dofile("AuctionatorGoblin/Source/" .. f .. ".lua") end
end
local A = AGB

math.randomseed(42)
local rnd = math.random
local chars = { "Char1-Realm", "Char2-Realm", "Char3-Realm", "Char4-Realm", "Char5-Realm" }
local house = "Realm-Alliance"
local DAYS = 365

local function build()
  AGB_DB, AGB_META, AGB_BAK = nil, nil, nil
  A.DB.Init()
  local db = A.DB.Get()
  local function rec(extra)
    local r = { id = A.DB.NextId(), t = NOW - rnd(0, DAYS * 86400 - 1), char = chars[rnd(1, 5)], house = house,
      itemID = 1000 + rnd(1, 2000), itemName = "Item", link = "|cff1eff00|Hitem:1000::::::::|h[Item]|h|r", qty = rnd(1, 20) }
    for k, v in pairs(extra) do r[k] = v end
    return r
  end
  for _ = 1, 40000 do local p = rec({ unit = rnd(100, 500000), remaining = 1, duration = 2, deposit = 50, state = "sold" }); db.postings[p.id] = p end
  for i = 1, 25000 do db.sales[i] = rec({ gross = 500, cut = 25, depositBack = 5, postingId = 1, buyer = "B" }) end
  for i = 1, 5000 do db.purchases[i] = rec({ unit = 50, price = 500, seller = "S" }) end
  for i = 1, 10000 do db.failures[i] = rec({ kind = "expired", depositLost = 50 }) end
  for i = 1, 20000 do db.other[i] = rec({ kind = "loot", amount = 100, source = "s", itemCount = 1 }) end
  for _ = 1, 20000 do db.loot[#db.loot + 1] = { t = NOW, char = chars[1], itemID = 1000, qty = 1, source = "mob", sourceName = "Boar" } end
  for i = 1, 2000 do db.crafts[i] = { t = NOW, char = chars[1], recipeID = i, itemID = 1000, qty = 1, reagents = { { 1300, 2 } } } end
  for i = 1, 2000 do db.importedKeys["key" .. i] = true end
  local today = math.floor(NOW / 86400)
  for i = 1, 2000 do
    local byDay = {}
    for d = today - DAYS + 1, today do byDay[d] = { c = 1000 + rnd(0, 5000), n = 1, a = rnd(1, 500) } end
    db.candles[tostring(1000 + i)] = byDay
  end
end

local file = arg[1]
if file then
  dofile(file)
  -- a save still under the old names (the file ForeverAuctionatorLedger.lua, before the rename to AGB): the same move Core/Rename.lua makes -- rename-agb: keep
  if AGB_DB == nil and AHLEDGER_DB ~= nil then A.Rename.Saves() end -- rename-agb: keep
else build() end
local function measure(label, mutate)
  if mutate then mutate() end
  collectgarbage(); collectgarbage("stop")
  local before, t0 = collectgarbage("count"), os.clock()
  A.DB.Init()
  local ms, mb = (os.clock() - t0) * 1000, (collectgarbage("count") - before) / 1024
  collectgarbage("restart"); collectgarbage()
  print(string.format("%-46s %8.1f ms  %7.1f MB allocated", label, ms, mb))
end
print(file and ("saved file " .. file) or "synthetic heavy save")
measure("login on the loaded save")
measure("second login, nothing recorded in between")
measure("login after one new sale", function()
  local d = A.DB.Get(); d.sales[#d.sales + 1] = { id = A.DB.NextId(), t = NOW, char = chars[1], house = house, qty = 1, gross = 100 }
end)
measure("login after a settings change only", function() A.DB.Get().settings.benchMarker = true end)
