-- Crafts > Can learn > All recipes reads where to get a recipe from what players saw in WoW: Forever (EG Link and
-- Polestar's recordings, AGB-625): a Classic vendor recipe a Forever vendor was seen selling names that vendor, its zone
-- and price, and is no longer "Classic data"; a recipe new in Forever names the vendor that sells it and the Merchant's
-- Favor it asks; another names the mob Polestar's players saw drop it, with the chance they measured.
local STEW, NEW, DROP = 728, 252836, 255727
-- 728 Recipe: Westfall Stew, Cooking (729, 730, 731 -> 733), seen sold by Kendor Kabonka in Stormwind City for 1s 80c;
-- 252836 a Forever Leatherworking pattern (-> 252524), seen sold by Daniel Stitchsong in Redridge Mountains for 60 Favor;
-- 255727 a Forever First Aid recipe (7070, 2692, 2596 -> 255718), dropped by Syndicate Sentry 18.75% of the time
local PRICE = { [729] = 10, [730] = 10, [731] = 10, [733] = 50000, [252524] = 900000,
  [4234] = 10, [4236] = 10, [249428] = 10, [4291] = 10, [1529] = 10, [249427] = 10,
  [7070] = 10, [2692] = 10, [2596] = 10, [255718] = 900000 }

local function rowOf(P, list, pred)
  for _, c in ipairs(P.all({ kind = "Button", within = list.frame })) do
    local d = c.f.data
    if d and pred(d) then return c.f, d end
  end
end
local function colOf(list, key)
  for i, c in ipairs(list.columns) do if c.key == key then return i end end
end
local function cell(P, row, list, key) return P.Ids.plain(row.cells[colOf(list, key)].fs:GetText() or "") end

return {
  name = "agb-625-forever-sources",
  title = "A player reads where to buy a recipe from the vendors players saw in Forever, with no vendor visit of their own",
  covers = { "agb-625-eglink-recipe-sources" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local M = A.Market
    local db = P.db()

    P.game("prices for the recipes' materials and products; this character has opened no vendor", function()
      local fair, home = M.FairPrice, A.History.HomePrice
      M.FairPrice = function(id, ...) return PRICE[id] or fair(id, ...) end
      A.History.HomePrice = function(id, ...) return PRICE[id] or home(id, ...) end
      db.recipeSeen = {}
      A.Data.Changed()
    end)

    P.step("open All recipes, only Cooking")
    P.open("crafts")
    local page = P.view().pages.goldmaking
    P.click(page.learnButton)
    local learn = page.learn
    local list = learn.list
    P.click(learn.allChip)
    P.choose(learn.profButton, "Cooking")

    P.step("a Classic vendor recipe seen sold in Forever: that vendor, its zone and price, not Classic data")
    local stew, stewRow = rowOf(P, list, function(d) return d.itemID == STEW end)
    if P.expect(stew, "Westfall Stew is listed") then
      P.eq(cell(P, stew, list, "source"), "Vendor", "Source says Vendor")
      P.eq(stewRow.price, 180, "the recipe costs what the Forever vendor asks")
      local tip = P.hover(stew)
      P.expect(tip and tip:find("Sold by Kendor Kabonka (Stormwind City)", 1, true), "the tooltip names the vendor players saw and its zone", tip)
      P.expect(tip and not tip:find("Classic data", 1, true), "and does not call it Classic data", tip)
      P.unhover()
    end
    P.eq(db.recipeSeen[STEW], nil, "nothing is saved for a vendor this character never opened")

    P.step("a recipe new in Forever: the vendor that sells it and the Merchant's Favor it asks")
    P.choose(learn.profButton, "Leatherworking")
    local new = rowOf(P, list, function(d) return d.itemID == NEW end)
    if P.expect(new, "the Forever pattern is listed") then
      P.eq(cell(P, new, list, "source"), "Vendor", "Source says Vendor")
      local tip = P.hover(new)
      P.expect(tip and tip:find("Sold by Daniel Stitchsong (Redridge Mountains) for 60 Merchant's Favor", 1, true), "the tooltip names the vendor and the Favor", tip)
      P.unhover()
    end

    P.step("a recipe new in Forever that drops: the mob Polestar's players saw drop it and the chance they measured")
    P.choose(learn.profButton, "First Aid")
    local drop = rowOf(P, list, function(d) return d.itemID == DROP end)
    if P.expect(drop, "the Forever First Aid recipe is listed") then
      local tip = P.hover(drop)
      P.expect(tip and tip:find("Drops from Syndicate Sentry", 1, true) and tip:find("18.8%", 1, true), "the tooltip names the mob and its chance", tip)
      P.expect(tip and not tip:find("Classic data", 1, true), "and does not call it Classic data", tip)
      P.unhover()
    end
  end,
}
