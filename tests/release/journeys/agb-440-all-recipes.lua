-- Crafts > Can learn > All recipes (AGB-440): every recipe none of the characters knows, even above their skill or in a
-- profession nobody has, by profit per craft; a profession button filters it; the Source says AH when the recipe sells
-- there; a recipe sold for Merchant's Favor is priced at the cheapest crate fill. Its Who column shows first names only
-- ("Aldric 142/175") so a "Name Surname" character fits at the largest text; the row's tooltip names each in full.
local RS_ENG, RS_FA, RS_FA_AH, RS_LW = 13310, 16112, 16113, 15724
-- 13310 Engineering 180 (vendor, 20s), 16112 First Aid 180 (vendor 22s, 4306 x2 -> 6451), 16113 First Aid 210 (vendor 50s,
-- 4338 -> 8544), 15724 Leatherworking 255 (vendor 1g 20s, sold for Merchant's Favor)
local PRICE = { [4306] = 100, [6451] = 2000, [4338] = 300, [8544] = 1500, [16113] = 3000, -- the AH: reagents, products, a recipe
  [4371] = 100, [1529] = 100, [3864] = 100, [4407] = 5000, [8170] = 50, [15408] = 50, [14341] = 50, [15077] = 6000 }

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
  name = "agb-440-all-recipes",
  title = "A player lists every recipe they could get in Crafts > Can learn > All recipes, filters it, and reads who and what it costs",
  covers = { "agb-440-all-recipes", "agb-440-who-fit" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local M, U = A.Market, A.Util
    local db = P.db()
    local cut = function(v) return math.floor(M.AfterCut(v, "faction")) end
    local me = "Thaddeus Longshadow-Normal"

    P.game("a character named Name Surname with Engineering 150 and Leatherworking 262; prices for the recipes' materials and products", function()
      A.LevelUp.RecordSkill(db, me, "Engineering", 150, 225)
      A.LevelUp.RecordSkill(db, me, "Leatherworking", 262, 300)
      local fair, home = M.FairPrice, A.History.HomePrice
      M.FairPrice = function(id, ...) return PRICE[id] or fair(id, ...) end
      A.History.HomePrice = function(id, ...) return PRICE[id] or home(id, ...) end
      -- the Leatherworking recipe is sold for Merchant's Favor at 40 each; the cheapest crate fill values a Favor at 1s 50c
      A.RecipeSources.RecordSeen(db, RS_LW, 7001, { name = "Quartermaster Ada", zone = "Camp Town", currency = "Merchant's Favor", amount = 40 }, time())
      A.Favor.Crates = function() return { { perFavor = 150 } } end
      A.RecipeSources.FavorRate(db, time() + 3600) -- drop the kept rate
      A.Data.Changed()
    end)

    P.step("open Can learn: it starts on Can learn now")
    P.open("crafts")
    local page = P.view().pages.goldmaking
    P.click(page.learnButton)
    local learn = page.learn
    if not P.expect(learn.frame:IsVisible(), "Can learn opens over the Crafts list") then return end
    local list = learn.list
    P.expect(learn.nowChip.selected and not learn.allChip.selected, "Can learn now is the scope it opens on")
    P.expect(not rowOf(P, list, function(d) return d.spell == nil and d.itemID == RS_FA end), "a First Aid recipe is not in Can learn now")
    local nNow = #learn.rows

    P.step("All recipes lists the recipes of a profession nobody has, and those above your skill")
    P.click(learn.allChip)
    P.expect(learn.allChip.selected, "All recipes is selected")
    P.expect(#learn.rows > nNow, "All recipes lists more than Can learn now: " .. #learn.rows .. " against " .. nNow)
    P.expect(P.Ids.plain(learn.allChip.fs:GetText() or ""):find("^All recipes %(%d+%)$"), "the chip counts its rows")
    P.expect(page:HelpText():find("recipes none of your characters knows, by profit per craft", 1, true), "the help says what the list is", page:HelpText())

    P.step("the profession button filters the list to First Aid, which nobody has")
    P.choose(learn.profButton, "First Aid")
    P.eq(P.db().settings.learnProf or A.UI.Settings().learnProf, "First Aid", "the filter is First Aid")
    P.expect(#learn.rows > 0, "First Aid recipes are listed")
    for _, r in ipairs(learn.rows) do
      if r.prof ~= "First Aid" then P.expect(false, "a " .. r.prof .. " recipe is in the First Aid list") break end
    end
    local fa, faRow = rowOf(P, list, function(d) return d.itemID == RS_FA end)
    if not P.expect(fa, "the First Aid recipe is on screen") then return end
    P.eq(faRow.status, "new", "nobody has First Aid: a new profession")
    P.eq(cell(P, fa, list, "who"), "New profession", "its Who says so")
    local profit = cut(PRICE[6451]) - 2 * PRICE[4306]
    P.eq(faRow.profit, profit, "profit per craft: the product after the cut less 2 materials")
    P.eq(cell(P, fa, list, "source"), "Vendor", "sold by a vendor and not on the AH: Source says Vendor")
    P.eq(faRow.price, 2200, "the recipe costs what the vendor asks")
    local top
    for _, r in ipairs(learn.rows) do if r.profit and (not top or r.profit > top) then top = r.profit end end
    P.eq(learn.rows[1].profit, top, "the list starts with the best profit per craft")

    P.step("a recipe that sells on the AH says AH in Source, and is priced at the AH")
    local ah, ahRow = rowOf(P, list, function(d) return d.itemID == RS_FA_AH end)
    if P.expect(ah, "the First Aid recipe on the AH is listed") then
      P.eq(cell(P, ah, list, "source"), "AH, Vendor", "Source says AH, then how else to get it")
      P.eq(ahRow.price, PRICE[RS_FA_AH], "the AH price is lower than the vendor's 50s, so it is the price")
      local tip = P.hover(ah)
      P.expect(tip and tip:find("On the AH: " .. P.Ids.plain(U.Coins(PRICE[RS_FA_AH], true)), 1, true), "its tooltip names the AH price", tip)
      P.unhover()
    end

    P.step("the profession button also filters Engineering: a recipe above your best skill, its Who with a first name only")
    P.choose(learn.profButton, "Engineering")
    local eng, engRow = rowOf(P, list, function(d) return d.itemID == RS_ENG end)
    if not P.expect(eng, "the Engineering recipe is listed") then return end
    P.eq(engRow.status, "skill", "a character has Engineering, below the skill the recipe needs")
    P.eq(cell(P, eng, list, "who"), "Thaddeus 150/180", "Who: the best character by first name, their skill and the one needed")
    local tip = P.hover(eng)
    P.expect(tip and tip:find("Your best: Thaddeus Longshadow at 150", 1, true), "the tooltip names the character in full", tip)
    P.unhover()

    P.step("a recipe sold for Merchant's Favor is priced at the cheapest crate fill; both characters who can learn it are named")
    P.choose(learn.profButton, "Leatherworking")
    local lw, lwRow = rowOf(P, list, function(d) return d.itemID == RS_LW end)
    if not P.expect(lw, "the Leatherworking recipe is listed") then return end
    P.eq(lwRow.status, "can", "a character has the skill")
    P.eq(lwRow.favor, 40, "the recipe asks 40 Favor")
    P.eq(lwRow.favorGold, 40 * 150, "which is 40 x the crate fill's gold per Favor")
    P.eq(lwRow.price, 40 * 150, "the Favor in gold is the cheapest way to get it")
    P.eq(cell(P, lw, list, "who"), "Brynna, Thaddeus", "Who lists first names only")
    tip = P.hover(lw)
    P.expect(tip and tip:find("40 Favor: about " .. P.Ids.plain(U.Coins(40 * 150, true)) .. " at the cheapest crate fill", 1, true),
      "the tooltip prices the Favor", tip)
    P.expect(tip and tip:find("Can learn: Brynna, Thaddeus Longshadow", 1, true), "and names each character in full", tip)
    P.unhover()

    P.step("at the largest text the Who cells still fit")
    P.textSize("largest")
    P.choose(learn.profButton, "Engineering")
    eng = rowOf(P, list, function(d) return d.itemID == RS_ENG end)
    if P.expect(eng, "the Engineering row is still listed") then
      local fs = eng.cells[colOf(list, "who")].fs
      local lay = P.PG.textLayout(fs, fs:GetWidth())
      P.expect(lay and not lay.cut, "the Who cell is not cut: " .. cell(P, eng, list, "who"))
      P.eq(cell(P, eng, list, "who"), "Thaddeus 150/180", "still the first name")
    end
    P.choose(learn.profButton, "Leatherworking")
    lw = rowOf(P, list, function(d) return d.itemID == RS_LW end)
    if P.expect(lw, "the Leatherworking row is still listed") then
      local fs = lw.cells[colOf(list, "who")].fs
      local lay = P.PG.textLayout(fs, fs:GetWidth())
      P.expect(lay and not lay.cut, "the Who cell with two characters is not cut: " .. cell(P, lw, list, "who"))
    end
    P.look("Can learn, All recipes, largest text")
  end,
}
