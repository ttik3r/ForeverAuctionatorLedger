-- Crafts (FAL-447): the list has a Known by column (who of your characters knows the recipe) and a Trust level for the
-- product; Known recipes only (on) can be switched off to also list recipes none of your characters knows, marked Unlearned,
-- with the recipe's price and the crafts that pay it back; a craft's detail has Sale options: the AH after the cut against
-- what a vendor pays, and which is better.
-- the Alchemy 150 recipe Free Action Potion, vendor 18s, nobody knows. Not a transmute: cooldown crafts are no Crafts
-- rows since FAL-614 (#574). The dummy AH prices the potion and two of its materials; the third, Blackmouth Oil, gets two
-- weeks of Auctionator prices below.
local ALCH, PRICE, OIL = 5642, 1800, 6370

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
  name = "fal-447-crafts-known",
  title = "A player reads who knows each craft and its Trust, lists the recipes nobody knows with their payback, and compares the AH with a vendor",
  covers = { "fal-447-crafts-known" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local U, RS = A.Util, A.RecipeSources
    local db = P.db()
    local vendor = {}

    P.game("what vendors pay; Auctionator has two weeks of Blackmouth Oil at 5s", function()
      local vp = A.History.VendorPrice
      A.History.VendorPrice = function(id, ...) return vendor[id] or vp(id, ...) end
      local D, key = P.PG.data, tostring(OIL)
      local h = {}
      for i = 1, 14 do h[i] = { rawDay = D.today() - (14 - i), minSeen = 500, maxSeen = 500, available = 20 } end
      D.hist[key], D.cur[key] = h, 500
      Auctionator.Database.db[key] = { m = 500 }
      A.History.Bump()
      A.Data.Changed()
    end)

    P.step("the Crafts list heads Known by and Trust; a known craft names who knows it and the product's trust")
    P.open("crafts")
    local page = P.view().pages.goldmaking
    local list = page.clist
    P.expect(list.frame:IsVisible(), "the Crafts list is open")
    P.expect(page.knownButton:IsVisible(), "Known recipes only sits in the bar")
    P.eq(P.Ids.plain(page.knownButton:GetText()), "Known recipes only", "its label")
    local known
    for _, r in ipairs(page.rows) do if r.who and r.trust then known = r break end end
    if not P.expect(known, "a known craft with who and trust") then return end
    local kRow = rowOf(P, list, function(d) return d == known end)
    if P.expect(kRow, "that craft is on screen") then
      P.eq(cell(P, kRow, list, "who"), P.Ids.plain(known.who), "the Known by cell names the characters")
      local lv = A.Trust.LEVELS[known.trust.level]
      P.eq(cell(P, kRow, list, "trustScore"), lv.label .. " " .. known.trust.score, "the Trust cell has the level and score")
      local tip = P.hover(kRow)
      P.expect(tip and tip:find("Known by: ", 1, true), "the tooltip lists who knows it", tip)
      P.expect(tip and tip:find("Trust: " .. lv.label .. " (" .. known.trust.score .. "/100)", 1, true), "and the Trust with its checks", tip)
      P.unhover()
    end
    for _, r in ipairs(page.rows) do
      if r.unlearned then P.expect(false, "an unlearned row is in the list with Known recipes only on") break end
    end
    P.expect(list.off[colOf(list, "recipePrice")] and list.off[colOf(list, "payback")], "Recipe and Pays back belong to the unlearned view")

    P.step("Known recipes only off: the recipes nobody knows are listed, Unlearned, with price and payback")
    P.click(page.knownButton)
    P.eq(P.db().settings.craftUnlearned, true, "the setting turned the filter off")
    P.expect(not list.off[colOf(list, "recipePrice")] and not list.off[colOf(list, "payback")], "Recipe and Pays back columns appear")
    local un
    for _, r in ipairs(page.rows) do if r.unlearned and r.learn.recipeItem == ALCH then un = r end end
    if not P.expect(un, "the Alchemy recipe nobody knows is a row") then return end
    P.eq(un.recipePrice, PRICE, "its recipe price is the vendor's")
    P.expect(un.profit and un.profit > 0, "it makes money", tostring(un.profit))
    P.eq(un.payback, RS.Payback(PRICE, un.profit), "its payback is the crafts that earn the recipe's price")
    local uRow = rowOf(P, list, function(d) return d == un end)
    if not P.expect(uRow, "the row is on screen") then return end
    P.eq(cell(P, uRow, list, "who"), "Unlearned", "Known by says Unlearned")
    P.eq(cell(P, uRow, list, "recipePrice"), P.Ids.plain(U.CoinsShort(PRICE)), "the Recipe cell has the price")
    P.expect(cell(P, uRow, list, "payback"):find("^" .. un.payback .. " craft"), "the Pays back cell counts crafts", cell(P, uRow, list, "payback"))
    local tip = P.hover(uRow)
    P.expect(tip and tip:find("Unlearned", 1, true) and tip:find("Recipe costs " .. P.Ids.plain(U.CoinsShort(PRICE)), 1, true), "the tooltip says what the recipe costs", tip)
    P.unhover()
    for _, r in ipairs(page:PlanCrafts()) do
      if r.unlearned then P.expect(false, "the Plan weighs an unlearned craft") break end
    end

    P.step("the detail of a craft has Sale options: the AH after the cut against a vendor, and which is better")
    vendor[un.itemID] = 100
    P.game("vendors pay little", function() A.Data.Changed() end)
    P.click(uRow)
    P.expect(page.craftDetail.frame:IsVisible(), "the craft's detail opens")
    local txt = P.text()
    P.expect(txt:find("Unlearned recipe:", 1, true), "it says the recipe is unlearned", txt)
    local sale = txt:match("Sale options:[^\n]*")
    P.expect(sale and sale:find("AH ", 1, true) and sale:find("net of the 5%% AH cut") and sale:find("vendor " .. P.Ids.plain(U.CoinsShort(100)), 1, true)
      and sale:find("better: the AH, by", 1, true), "the AH is better than a vendor paying 1s", sale)
    P.step("a vendor that pays more than the AH is better")
    vendor[un.itemID] = 50000
    P.game("a vendor pays more than the AH", function() A.Data.Changed() end)
    P.click(page.craftDetail.back)
    uRow = rowOf(P, list, function(d) return d.unlearned and d.learn.recipeItem == ALCH end)
    P.click(uRow)
    sale = P.text():match("Sale options:[^\n]*")
    P.expect(sale and sale:find("better: the vendor, by", 1, true), "the vendor is better", sale)
    P.click(page.craftDetail.back)

    P.step("Known recipes only on again hides the unlearned rows")
    P.click(page.knownButton)
    P.expect(not P.db().settings.craftUnlearned, "the filter is on again")
    for _, r in ipairs(page.rows) do
      if r.unlearned then P.expect(false, "an unlearned row is still listed") break end
    end
  end,
}
