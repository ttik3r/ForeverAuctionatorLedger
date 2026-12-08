-- Tests for AHL-125: profit per recipe for the profession window (Ledger/CraftStats.lua: ProfitTag, Profits, Top,
-- ClassicRecipeID). Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local CS, C = A.CraftStats, A.Crafting

  -- tag text: one unit, sign, colour; unknown and zero muted
  local function tag(p) local t, c = CS.ProfitTag(p); return t .. " " .. c end
  eq(tag(123456), "+12g green", "tag in gold")
  eq(tag(-345), "-3s red", "loss in silver")
  eq(tag(40), "+40c green", "copper profit")
  eq(tag(9999), "+99s green", "just under a gold stays silver")
  eq(tag(0), "0 muted", "no profit either way")
  eq(tag(nil), "- muted", "unpriced")
  eq(tag(0 / 0), "- muted", "nan is unpriced")

  fresh()
  local db = A.DB.Get()
  db.recipes[7] = { n = "Elixir", p = "Alchemy", o = 100, q = 2, r = { { 10, 3 } } }
  db.recipes[8] = { n = "Tonic", p = "Alchemy", o = 101, q = 1, r = { { 11, 1 } } }
  db.recipes[9] = { n = "Bolt", p = "Tailoring", o = 102, q = 1, r = { { 10, 1 } } }
  db.recipes[10] = { n = "Odd", p = "Alchemy", o = 103, q = 1, r = { { 12, 1 } } } -- material without a price
  local price = { [10] = 1000, [11] = 500, [100] = 3000, [101] = 200, [102] = 5000, [103] = 9000 }
  local builds = 0
  local realChains = C.Chains
  C.Chains = function()
    builds = builds + 1
    local function p(id) return price[id], "test" end
    return p, p
  end
  local cut = A.Util.Cut()
  local function net(g) return A.Market.AfterCut(g, nil, cut) end

  local R = CS.Profits(db, NOW)
  eq(R.byID[7], net(6000) - 3000, "profit of 2 units after the cut less 3 materials")
  eq(R.byID[8], net(200) - 500, "a losing craft")
  eq(R.byID[10], false, "a missing price is false, not nil")
  eq(R.byID[999], nil, "an uncached recipe is nil")
  eq(R.byName.Tonic, 8, "name to recipe")
  eq(R.ranked[1].id, 9, "best recipe first")
  eq(#R.ranked, 3, "unpriced recipes are not ranked")
  eq(builds, 1, "built once")

  -- one memo per key: same answer without a rebuild; records, recipes and prices move it
  eq(CS.Profits(db, NOW), R, "memo hit")
  eq(builds, 1, "no rebuild on a hit")
  eq(CS.Recipe(db, 8, NOW), db.recipes[8], "a cached recipe from the map")
  eq(CS.Recipe(db, 999, NOW), nil, "an unknown recipe")
  eq(builds, 1, "a recipe lookup reads the map, no rebuild")
  A.Data.Changed()
  local R2 = CS.Profits(db, NOW)
  eq(builds, 2, "a records change rebuilds")
  db.recipes[11] = { n = "New", p = "Alchemy", o = 100, q = 1, r = { { 11, 1 } } }
  eq(CS.Profits(db, NOW).byID[11], net(3000) - 500, "a new recipe is priced")
  eq(builds, 3, "a new recipe rebuilds")
  A.History.Bump()
  price[100] = 4000
  local R4 = CS.Profits(db, NOW)
  eq(builds, 4, "a price stamp move rebuilds")
  eq(R4.byID[7], net(8000) - 3000, "new price used")
  eq(R2 ~= R4, true, "a new table per key")

  -- best recipes of a profession
  local top = CS.Top(R4, 2, "Alchemy")
  eq(#top, 2, "two best of Alchemy")
  eq(top[1].id, 7, "Alchemy best first")
  for _, e in ipairs(top) do eq(e.rec.p, "Alchemy", "only that profession") end
  eq(#CS.Top(R4, 5, "Tailoring"), 1, "one Tailoring recipe")
  eq(#CS.Top(nil, 5), 0, "no map, no list")

  -- classic lines: spell or enchant id in the link when known, else the name
  eq(CS.ClassicRecipeID(R4, "|cffffffff|Henchant:8|h[Tonic]|h|r", "Tonic"), 8, "enchant link")
  eq(CS.ClassicRecipeID(R4, "|Hspell:9|h[Bolt]|h", "Bolt"), 9, "spell link")
  eq(CS.ClassicRecipeID(R4, "|Hspell:4242|h[Elixir]|h", "Elixir"), 7, "unknown spell id falls back to the name")
  eq(CS.ClassicRecipeID(R4, nil, "Nothing"), nil, "unknown name")
  eq(CS.ClassicRecipeID(nil, nil, "Tonic"), nil, "no map")

  C.Chains = realChains
  fresh()
end
