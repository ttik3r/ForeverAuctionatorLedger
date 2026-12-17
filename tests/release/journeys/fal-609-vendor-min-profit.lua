-- The Vendor tab's Min profit and Max price boxes (FAL-609), as the Sniper's Deals view has: typing in either hides the
-- deals that make less or cost more, in both sections (per craft for Craft for vendor, on the profit and the materials).
-- The Min profit in Settings > Prices and deals still applies when it is higher; empty boxes bring every row back.

local function vendorPage(P) return P.view().pages.goldmaking.vd end
local function coins(P, copper) return P.A.Util.PlainMoney(copper) end

-- The extremes of the listed rows: the best profit, the cheapest price (key: "price" or "cost").
local function extremes(rows, key)
  local best, cheapest = nil, nil
  for _, r in ipairs(rows) do
    if not best or r.profit > best then best = r.profit end
    if not cheapest or r[key] < cheapest then cheapest = r[key] end
  end
  return best, cheapest
end

local function count(rows, keep)
  local n = 0
  for _, r in ipairs(rows) do if keep(r) then n = n + 1 end end
  return n
end

return {
  name = "fal-609-vendor-min-profit",
  title = "A player types a Min profit and a Max price on the Vendor tab: the deals that make less or cost more leave both sections, the Settings minimum still applies, and empty boxes bring them back",
  covers = { "fal-609-vendor-min-profit" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local st = P.db().settings

    P.step("open the Vendor tab: Min profit and Max price boxes beside the section chips, both empty")
    P.open("vendor")
    P.wait(3)
    local vd = vendorPage(P)
    local minBox, maxBox = vd.minProfitBox, vd.maxPriceBox
    P.expect(minBox:IsVisible() and maxBox:IsVisible(), "both boxes show on the Vendor tab")
    P.see("MIN PROFIT"); P.see("MAX PRICE")
    P.eq(st.vendorMinProfit, nil, "no Min profit is set by default")
    P.eq(st.vendorMaxPrice, nil, "no Max price is set by default")
    P.eq(minBox.edit:GetText(), "", "the Min profit box starts empty")
    P.eq(maxBox.edit:GetText(), "", "the Max price box starts empty")
    P.eq(P.Ids.plain(maxBox.edit.placeholder:GetText() or ""), "empty = no limit", "an empty Max price says it is no limit")
    local all = #vd.rows
    local best, cheapest = extremes(vd.rows, "price")
    if not P.expect(all >= 2 and best and cheapest, "the Vendor tab lists deals to filter (" .. all .. ")") then return end
    local atBest = count(vd.rows, function(r) return r.profit >= best end)
    local atCheapest = count(vd.rows, function(r) return r.price <= cheapest end)
    P.expect(atBest < all and atCheapest < all, "some deals make less than the best and cost more than the cheapest")
    P.look("vendor deals with both boxes empty")

    P.step("type the best deal's profit into Min profit: only the deals that make at least that stay")
    P.type(minBox.edit, coins(P, best))
    P.wait(3)
    P.eq(st.vendorMinProfit, best, "the Min profit is kept")
    P.eq(count(vd.rows, function(r) return r.kind ~= "use" and r.profit < best end), 0, "no under-vendor deal under the Min profit is listed")
    P.eq(count(vd.rows, function(r) return r.kind ~= "use" end), atBest, "every deal at the Min profit is still listed")
    P.look("vendor deals at the best deal's Min profit")

    P.step("a Min profit over every deal empties the list and names the minimum")
    P.type(minBox.edit, coins(P, best + 1))
    P.wait(3)
    P.eq(count(vd.rows, function(r) return r.kind ~= "use" end), 0, "no under-vendor deal clears it")
    P.see(A.L["Current min profit: %s"]:format(""), "the empty list names the current min profit")

    P.step("empty the Min profit box on Craft for vendor: the recipes to filter")
    P.click(vd.chips.craft)
    P.type(minBox.edit, "")
    P.wait(3)
    local craftAll = #vd.craftRows
    local craftBest, cheapCraft = extremes(vd.craftRows, "cost")
    if not P.expect(craftAll >= 2 and craftBest, "Craft for vendor lists recipes to filter (" .. craftAll .. ")") then return end
    local craftAtBest = count(vd.craftRows, function(r) return r.profit >= craftBest end)
    local craftAtCheap = count(vd.craftRows, function(r) return r.cost <= cheapCraft end)
    P.expect(craftAtBest < craftAll and craftAtCheap < craftAll, "some recipes make less per craft than the best and cost more than the cheapest")

    P.step("Craft for vendor follows Min profit, per craft")
    P.type(minBox.edit, coins(P, craftBest))
    P.wait(3)
    P.eq(count(vd.craftRows, function(r) return r.profit < craftBest end), 0, "no recipe under the Min profit per craft is listed")
    P.eq(#vd.craftRows, craftAtBest, "every recipe at the Min profit per craft is still listed")
    P.look("craft for vendor at a Min profit")
    P.click(vd.chips.deals)
    P.wait(1)

    P.step("empty the Min profit box: every deal is back")
    P.type(minBox.edit, "")
    P.wait(3)
    P.eq(st.vendorMinProfit, nil, "an empty box clears the Min profit")
    P.eq(#vd.rows, all, "every deal is listed again")

    P.step("type the cheapest deal's price into Max price: only the deals priced at most that stay")
    P.type(maxBox.edit, coins(P, cheapest))
    P.wait(3)
    P.eq(st.vendorMaxPrice, cheapest, "the Max price is kept")
    P.eq(count(vd.rows, function(r) return r.price > cheapest end), 0, "no deal priced over the Max price is listed")
    P.eq(#vd.rows, atCheapest, "every deal at the Max price is still listed")
    P.look("vendor deals at the cheapest deal's Max price")

    P.step("Craft for vendor follows Max price, on the materials of one craft")
    P.click(vd.chips.craft)
    P.type(maxBox.edit, coins(P, cheapCraft))
    P.wait(3)
    P.eq(count(vd.craftRows, function(r) return r.cost > cheapCraft end), 0, "no recipe whose materials cost more per craft is listed")
    P.eq(#vd.craftRows, craftAtCheap, "every recipe at the Max price is still listed")
    P.look("craft for vendor at a Max price")
    P.type(maxBox.edit, "")
    P.wait(3)
    P.eq(#vd.craftRows, craftAll, "an empty Max price lists every recipe again")
    P.click(vd.chips.deals)
    P.wait(1)
    P.eq(st.vendorMaxPrice, nil, "an empty box clears the Max price")
    P.eq(#vd.rows, all, "every deal is listed again")

    P.step("the Min profit in Settings still applies when it is higher than the box")
    P.open("settings")
    local page = P.view().pages.settings
    P.type(page.search.edit, "Min profit")
    for _, h in ipairs(page.hits.rows) do -- Crafts has a Min profit too: the deal limit is on the Sniper card
      if h:IsShown() and h.rec.section == "market" and h.rec.text == "Min profit" then P.click(h); break end
    end
    local field = page.keys.dealMinProfit.control.edit
    P.settingsReach(field)
    P.type(field, coins(P, best), { enter = true })
    P.eq(st.dealMinProfit, best, "the Settings Min profit is the best deal's profit")
    P.open("vendor")
    P.wait(3)
    vd = vendorPage(P)
    P.type(vd.minProfitBox.edit, "1")
    P.wait(3)
    P.eq(count(vd.rows, function(r) return r.kind ~= "use" and r.profit < best end), 0, "a lower box leaves the higher Settings minimum in force")
    P.type(vd.minProfitBox.edit, "")
    P.wait(3)
    P.expect(P.Ids.plain(vd.minProfitBox.edit.placeholder:GetText() or ""):find(coins(P, best), 1, true) ~= nil,
      "an empty box shows the Settings minimum as its placeholder")
    P.open("settings")
    P.settingsReach(field)
    P.type(field, "", { enter = true })
    P.open("vendor")
    P.wait(3)
    P.eq(#vendorPage(P).rows, all, "with no minimum anywhere every deal is listed")
  end,
}
