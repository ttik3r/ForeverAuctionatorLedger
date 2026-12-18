-- Amounts no longer say "after the AH cut" where every amount already is (FAL-488): the Bags Stash line, the Net worth
-- tooltip, the Disenchant helper; and where a list also shows a price before the cut (Sniper's Flips), the long wording
-- is the short "net". Stats > Capital and the Capital tied up tooltip name their after-cut value (FAL-633: Market value
-- always means before the cut).
local LINEN, RUNECLOTH = 2589, 14047

-- Any of the retired phrases, in any case.
local function cutWording(text)
  local t = (text or ""):lower()
  return t:find("after the ah cut", 1, true) or t:find("after the cut", 1, true) or t:find("after cut", 1, true)
    or t:find("after ah cut", 1, true)
end

return {
  name = "fal-488-after-cut-wording",
  title = "A Goblinomics player reads the net worth, Capital, Stash, Flips and Disenchant helper: amounts are just amounts, and 'net' where a price before the cut is shown too",
  covers = { "fal-488-after-cut-wording" },
  features = { "Stats", "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local plain = P.Ids.plain
    local function noCut(where)
      P.expect(not cutWording(plain(P.text())), where .. ": no 'after the cut' wording on screen", plain(P.text()):match(".-[Aa]fter [^\n]*[Cc]ut[^\n]*") or "")
    end

    P.step("Ledger: the Net worth row and the Capital tied up line say the amount, not 'after the AH cut'")
    P.open("ledger")
    P.click(P.view().pages.ledger.layoutButtons.simple)
    local me = A.Util.Char()
    local row, stock
    for _, c in ipairs(P.all({ kind = "Button" })) do
      local f = c.f
      if f.d and f.d.char == me and f.d.items then row = f end
      if f.R and f.text and f.R.value then stock = f end
    end
    if P.expect(row, "the player's Net worth row is on the Ledger page") then
      local tip = P.hover(row)
      P.expect(tip and plain(tip):find("Items and postings", 1, true), "the row's tooltip lists Items and postings", tip)
      P.expect(tip and not cutWording(plain(tip)), "and does not add 'after the AH cut'", tip)
      P.unhover()
    end
    if P.expect(stock, "the Capital tied up line is on the Ledger page") then
      local tip = P.hover(stock)
      P.expect(tip and plain(tip):find("Capital tied up", 1, true) and plain(tip):find("At cost", 1, true), "its tooltip shows the capital tied up", tip)
      P.expect(tip and plain(tip):find("Value after AH cut", 1, true) and not plain(tip):find("Market value", 1, true),
        "its value is named after the AH cut, not Market value (FAL-633)", tip)
      P.unhover()
    end
    noCut("Ledger page")

    P.step("Bags > Stash: the Stash line is the amount alone")
    P.open("bags")
    local bc = P.view().pages.bags.columns
    P.click(bc.viewButtons.stash)
    P.wait(1)
    P.see("Stash")
    noCut("Stash view")
    P.look("bags stash line")

    P.step("Stats > Capital: the after-cut figures say so, next to the market price (FAL-633)")
    P.open("stats")
    local page = P.view().pages.stats
    P.click(page.rows.capital)
    local cs = page.sections.capital
    P.see("AFTER CUT", "the Items list has an After cut column")
    P.notSee("Market value")
    local frame
    cs.itemList.scrollBox:ForEachFrame(function(f) if not frame and f:IsVisible() and f.data and f.data.market then frame = f end end)
    if P.expect(frame, "Capital lists an item with a market price") then
      local tip = P.hover(frame)
      P.expect(tip and plain(tip):find("14-day median, after AH cut", 1, true), "its tooltip gives the 14-day median after the AH cut", tip)
      P.unhover()
    end
    P.look("Stats > Capital net columns")

    P.step("Sniper > Flips: the Sell column is Net")
    local db, M = P.db(), A.Market
    local day, now = M.DayOf(time()), time()
    P.game("two items have prices on both auction houses", function()
      local function both(id, home, bw)
        local k = tostring(id)
        db.candles, db.candlesBW = db.candles or {}, db.candlesBW or {}
        db.candles[k], db.candlesBW[k] = {}, {}
        for d = 0, 3 do
          db.candles[k][day - d] = { o = home, h = home, l = home, c = home, n = 3, a = 40 }
          db.candlesBW[k][day - d] = { o = bw, h = bw, l = bw, c = bw, n = 3, a = 12, t = now - 3600 }
        end
      end
      both(LINEN, 10000, 6000)
      both(RUNECLOTH, 10000, 15000)
      A.Data.Changed()
    end)
    P.open("snipe")
    local dp = P.view().pages.goldmaking
    P.click(dp.flipsChip)
    P.see(A.L["Net"]:upper(), "the Flips list has a Net column")
    noCut("Sniper > Flips")
    P.look("Sniper Flips net column", { P.window() })

    P.step("Plan: a Disenchant action's reason says 'net', not 'after the cut'")
    P.open("plan")
    P.wait(3)
    local pv = P.view().pages.goldmaking.planView
    local deAction
    for _, a in ipairs(pv.result.actions) do if a.kind == "de" and not deAction then deAction = a end end
    if P.expect(deAction, "the Plan holds a Disenchant action") then
      local planRow
      for _, c in ipairs(P.all({ kind = "Button", within = pv.list.frame })) do
        local d = c.f.data
        if d == deAction or (d and d.action == deAction) then planRow = c.f end
      end
      if P.expect(planRow, "its row is on the Plan") then
        local tip = P.hover(planRow)
        P.expect(tip and plain(tip):find("Materials net", 1, true), "the row's tooltip carries the reason, with 'net'", tip)
        P.expect(tip and not cutWording(plain(tip)), "and no 'after the cut'", tip)
        P.unhover()
      end
    end
    noCut("Plan")

    P.step("Sniper > Disenchant: a deals row's tooltip gives the value 'net'")
    P.open("de")
    P.wait(3)
    local deRow
    for _, c in ipairs(P.all({ kind = "Button", within = P.view().pages.goldmaking.de.list.frame })) do
      local d = c.f.data
      if d and d.de and d.itemID and d.mats and not deRow then deRow = c.f end
    end
    if P.expect(deRow, "Disenchant lists a deal") then
      local tip = P.hover(deRow)
      P.expect(tip and plain(tip):find("Disenchant value at the", 1, true) and plain(tip):find(" net", 1, true), "its tooltip gives the Disenchant value 'net'", tip)
      P.expect(tip and not cutWording(plain(tip)), "and not 'after the cut'", tip)
      P.unhover()
    end
    noCut("Sniper > Disenchant")

    P.step("Crafts > Cooldowns: a cooldown's tooltip gives the materials and what the product sells for, no 'after the cut'")
    local MOON, FELCLOTH, MOONBOLT = 18560, 14256, 14342
    local me2 = A.Util.Char()
    P.game("Mooncloth is a cooldown this character knows, with prices", function()
      A.LevelUp.RecordSkill(db, me2, "Tailoring", 300, 300)
      db.recipes[MOON] = { n = "Mooncloth", o = MOONBOLT, q = 1, r = { { FELCLOTH, 2 } }, p = "Tailoring", kb = { [me2] = true } }
      db.cooldowns[me2] = db.cooldowns[me2] or {}
      db.cooldowns[me2][MOON] = { name = "Mooncloth", readyAt = now + 3 * 86400, len = 4 * 86400 }
      local price = { [FELCLOTH] = 20000, [MOONBOLT] = 120000 }
      local fair, home = M.FairPrice, A.History.HomePrice
      M.FairPrice = function(id, ...) return price[id] or fair(id, ...) end
      A.History.HomePrice = function(id, ...) return price[id] or home(id, ...) end
      A.Data.Changed()
    end)
    P.open("crafts")
    local cpage = P.view().pages.goldmaking
    P.click(cpage.cooldownsButton)
    local cdRow
    for _, c in ipairs(P.all({ kind = "Button", within = cpage.cooldowns.list.frame })) do
      local d = c.f.data
      if d and d.name == "Mooncloth" then cdRow = c.f end
    end
    if P.expect(cdRow, "the Mooncloth cooldown is listed") then
      local tip = P.hover(cdRow)
      P.expect(tip and plain(tip):find("Materials", 1, true) and plain(tip):find("the product sells for", 1, true), "its tooltip gives the materials and what the product sells for", tip)
      P.expect(tip and not cutWording(plain(tip)), "and not 'after the cut'", tip)
      P.unhover()
    end
    noCut("Crafts > Cooldowns")

    P.step("Stats > Results: a stop-posting reason names the vendor price and the AH's expected net, no 'after the cut'")
    local vendorPrice = A.History.VendorPrice
    P.game("a vendor pays more than the AH for every stopped item", function()
      A.History.VendorPrice = function() return 10000000 end
      A.Data.Changed()
    end)
    P.open("stats")
    local spage = P.view().pages.stats
    P.click(spage.rows.results)
    local stopRow
    for _, c in ipairs(P.all({ kind = "Button", within = spage.sections.results.stopList.frame })) do
      local d = c.f.data
      if d and d.action == "vendor" and not stopRow then stopRow = c.f end
    end
    if P.expect(stopRow, "Results lists an item to vendor instead of posting") then
      local tip = P.hover(stopRow)
      P.expect(tip and plain(tip):find("beats", 1, true) and plain(tip):find("expected on the AH", 1, true), "its tooltip gives the reason: the vendor beats the AH's expected net", tip)
      P.expect(tip and not cutWording(plain(tip)), "and not 'after the cut'", tip)
      P.unhover()
    end
    noCut("Stats > Results")
    P.game("the vendor prices are the real ones again", function()
      A.History.VendorPrice = vendorPrice
      A.Data.Changed()
    end)

    P.step("the Disenchant helper says what materials sell for, with no 'after the cut'")
    P.open("bags")
    P.click(bc.viewButtons.sell)
    P.click(bc.de)
    local win = A.UI.DisenchantFrame()
    if not P.expect(win and win:IsVisible(), "the Disenchant helper opens") then return end
    P.see("Materials sell for", "the helper tells what the worth columns mean")
    noCut("Disenchant helper")
    P.look("Disenchant helper", { win })
  end,
}
