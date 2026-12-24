-- Plan feeds (AGB-455): a ready profession cooldown of another character, a crate fill for Merchant's Favor and a
-- cross-AH flip are Plan actions with their own chip and confidence; their button opens Crafts > Cooldowns, Crates or
-- Sniper > Flips and nothing is bought, crafted or posted.

local function planView(P) return P.view().pages.goldmaking.planView end
local function page(P) return P.view().pages.goldmaking end
local function plain(P, s) return P.Ids.plain(s or "") end

local function actionOf(pv, kind)
  for _, a in ipairs(pv.result.actions) do if a.kind == kind then return a end end
end

local function rowFor(P, pv, a)
  for _, c in ipairs(P.all({ kind = "Button", within = pv.list.frame })) do
    local d = c.f.data
    if d and d.action == a or d == a then return c.f end
  end
end

-- The saved data the three feeds read: Elowen's Mooncloth and Cassiel's transmutes are ready, Auctionator prices a
-- recipe Cassiel can learn from a Favor vendor far above its crate fill (the player holds two crates), and an item's
-- price at the other auction house has stood three times its home price for two weeks.
local FLIP, RECIPE, CRATE = "13464", 12958, 248704
local function feedData(P)
  P.game("Elowen's Mooncloth and Cassiel's transmutes are ready, the player holds crates, a Favor vendor sells a pricey recipe, "
    .. "and an item sells at three times its home price at the other auction house", function()
    local A, PG = P.A, P.PG
    local db = A.DB.Get()
    local now = time()
    for _, cds in pairs(db.cooldowns) do
      for _, cd in pairs(cds) do if cd.readyAt then cd.readyAt = now - 3600 end end
    end
    -- Cassiel holds no Arcanite: the transmute pays on its materials
    for _, inv in pairs(db.inv) do
      for _, where in ipairs({ "bags", "bank", "mail" }) do if inv[where] then inv[where][12360] = nil end end
    end
    -- Mooncloth sells fast: 35 a day leave its listings, of which DealMath reads 40% as sales (its listings fell by
    -- that much the days before, in Auctionator's history and in the add-on's own candles)
    local D, drop = PG.data, math.floor(35 / A.DealMath.MARKET_SHARE)
    local old, h = D.hist["14342"], {}
    for i, e in ipairs(old) do h[i] = { rawDay = e.rawDay, minSeen = e.minSeen, maxSeen = e.maxSeen, available = 84 + drop * (#old - i) } end
    D.hist["14342"] = h
    Auctionator.Database.db["14342"] = { m = D.cur["14342"] } -- the mock answers from its history, not from the stored entry
    local mday = A.Market.DayOf(now, A.Market.Day0())
    for day, c in pairs(db.candles["14342"] or {}) do c.a = 84 + drop * (mday - day) end
    A.History.Bump()
    -- the flip
    local days = db.candlesBW[FLIP]
    local today = A.Market.DayOf(now, A.Market.Day0())
    local home = days[today].c
    local hist = {}
    -- listings falling to 12: the market takes 2 a day, which is 5 a day off the listings (DealMath reads 40% of them)
    local drop = math.floor(2 / A.DealMath.MARKET_SHARE + 0.5)
    for ago = 14, 0, -1 do hist[today - ago] = { c = home * 3, a = 12 + drop * ago, n = 4 } end
    db.candlesBW[FLIP] = hist
    -- the crate: a recipe that costs 10 Merchant's Favor, priced far above the fill
    A.RecipeSources.RecordSeen(db, RECIPE, 1234, { name = "Favor Vendor", zone = "Town", currency = "Merchant's Favor", amount = 10 }, now)
    Auctionator.Database.db[tostring(RECIPE)] = { m = 300000 }
    PG.data.cur[tostring(RECIPE)] = 300000
    db.inv["Aldric-Normal"].bags[CRATE] = 2
    -- the two crates lie in the player's real bags, so a bag scan keeps them
    local bagInfo = C_Container.GetContainerItemInfo
    local slot
    for sl = 1, C_Container.GetContainerNumSlots(0) do if not bagInfo(0, sl) then slot = sl; break end end
    C_Container.GetContainerItemInfo = function(bag, sl)
      if bag == 0 and sl == slot then
        return { itemID = CRATE, stackCount = 2, quality = 2, isBound = false,
          hyperlink = "|cff1eff00|Hitem:" .. CRATE .. "::::::::80:::::|h[Waylaid Crate: Apprentice Parts]|h|r" }
      end
      return bagInfo(bag, sl)
    end
    -- A cooldown row abbreviates its name in the Item column like an item row does; the layout check lets a row cut a
    -- name it knows (the detail panel shows it whole), so it learns the two names the Plan builds.
    PG.itemNames = PG.itemNames or {}
    PG.itemNames["cd1"] = { name = "Mooncloth on Elowen" }
    PG.itemNames["cd2"] = { name = "Transmute: Arcanite on Cassiel" }
    A.Data.Changed()
  end)
  P.event("BAG_UPDATE_DELAYED")
end

return {
  name = "agb-455-plan-feeds",
  title = "The Plan suggests a ready cooldown, a crate fill and a cross-AH flip, each with its chip and confidence, opens the tool for each, and buys, crafts and posts nothing",
  covers = { "agb-455-plan-feeds", "agb-616-plan-cooldown-first" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local st = A.DB.Get().settings
    feedData(P)
    local start = P.mark() -- every purchase, post or mail call the client sees from here on

    P.step("open the Plan: the new tools have their chip and count")
    P.open("plan")
    P.wait(3)
    local pv = planView(P)
    P.eq(plain(P, pv.chips.cooldown:GetText()), "Cooldown 2", "two ready cooldowns: Elowen's Mooncloth and Cassiel's transmute group")
    P.eq(plain(P, pv.chips.flips:GetText()), "Flips 1", "one flip")
    P.eq(plain(P, pv.chips.crates:GetText()), "Crates 1", "one crate fill")
    local cd, flip, crate
    for _, a in ipairs(pv.result.actions) do
      if a.kind == "cooldown" and plain(P, a.itemName):find("^Mooncloth") then cd = a end
    end
    flip, crate = actionOf(pv, "flips"), actionOf(pv, "crates")
    if not P.expect(cd and flip and crate, "the Plan lists a cooldown, a flip and a crate action") then return end
    P.look("plan with cooldown, flip and crate")

    P.step("the cooldown is named <recipe> on <character>, one per group, for a character that is not the one playing")
    P.eq(plain(P, cd.itemName), "Mooncloth on Elowen", "the ready Mooncloth cooldown of Elowen")
    local per, groups = {}, 0
    for _, a in ipairs(pv.result.actions) do
      if a.kind == "cooldown" then
        per[a.itemName] = (per[a.itemName] or 0) + 1
        groups = groups + 1
        P.expect(a.itemName:find(" on %u%l+$"), "a cooldown action reads '<recipe> on <character>': " .. a.itemName)
      end
    end
    for name, n in pairs(per) do P.eq(n, 1, "one action for " .. name) end
    P.eq(per["Transmute: Arcanite on Cassiel"], 1, "Cassiel's three transmutes are one action: the group, not each recipe")
    P.eq(groups, 2, "two cooldown actions in all")
    -- AGB-616: a ready cooldown is the first step whatever else the Plan lists
    P.eq(pv.result.actions[1].kind, "cooldown", "the first action is a ready cooldown")
    P.eq(pv.result.actions[2].kind, "cooldown", "the second is the other ready cooldown, before the flip and the crate")
    P.eq(cd.confidence, "low", "a cooldown with no craft on record is low confidence")
    local rc = rowFor(P, pv, cd)
    if P.expect(rc, "the cooldown has a row") then
      P.click(rc)
      P.see("Cooldown ready on Elowen", "the detail says which cooldown is ready")
      P.eq(pv.go:GetText(), "Open in Crafts", "the button opens Crafts")
      P.click(pv.go)
      local dp = page(P)
      P.eq(dp.mode, "crafts", "Crafts opens")
      P.expect(dp.cdOpen, "on its Cooldowns list")
      P.expect(dp.cooldownsButton:IsShown(), "the Cooldowns button is on the toolbar")
      P.look("cooldown opened in Crafts")
    end

    P.step("the crate is a fill for Merchant's Favor that buys a recipe worth more than the fill")
    P.open("plan")
    P.wait(1)
    pv = planView(P)
    crate = actionOf(pv, "crates")
    if not P.expect(crate, "the crate action is still there") then return end
    P.eq(plain(P, crate.itemName), "Apprentice Parts", "the crate named by its fill")
    P.eq(crate.confidence, "low", "a crate's Favor is an estimate: low confidence")
    P.expect(crate.net > 0, "the crate pays")
    for _, a in ipairs(pv.result.actions) do
      P.expect(not (a.target and a.target.kind == "writ"), "writs give reputation, not gold: no writ action")
    end
    local rr = rowFor(P, pv, crate)
    if P.expect(rr, "the crate has a row") then
      P.click(rr)
      P.see("10 Favor (est.)", "the detail counts the Favor as an estimate")
      P.eq(pv.go:GetText(), "Open in Crates", "the button opens Crates")
      P.click(pv.go)
      local dp = page(P)
      P.eq(dp.mode, "crates", "Crates opens")
      P.expect(dp.cr.frame:IsVisible(), "the crates list shows")
      P.look("crate opened in Crates")
    end

    P.step("the flip is bought at the cheap auction house and sold at the other, with the flip's trust as its confidence")
    P.open("plan")
    P.wait(1)
    pv = planView(P)
    flip = actionOf(pv, "flips")
    if not P.expect(flip, "the flip action is still there") then return end
    P.eq(plain(P, flip.itemName), "Golden Sansam", "the flip is the item priced three times higher at the other AH")
    P.eq(flip.confidence, "medium", "the flip's trust is medium")
    P.expect(flip.net > 0, "the flip pays")
    local rf = rowFor(P, pv, flip)
    if P.expect(rf, "the flip has a row") then
      P.click(rf)
      P.see("trust medium", "the reason names the flip's trust")
      P.eq(pv.go:GetText(), "Open in Sniper", "the button opens Sniper")
      P.click(pv.go)
      local dp = page(P)
      P.eq(dp.mode, "snipe", "Sniper opens")
      P.eq(st.sniperView, "flips", "on its Flips view")
      P.look("flip opened in Sniper Flips")
    end

    P.step("the confidence floor applies to the three: High hides them, Medium+ keeps only the flip")
    P.open("plan")
    P.wait(1)
    pv = planView(P)
    P.choose(pv.riskMenu.frame, "Medium+ confidence")
    P.expect(actionOf(pv, "flips") and not actionOf(pv, "cooldown") and not actionOf(pv, "crates"), "Medium+ keeps the flip, drops the low cooldown and crate")
    P.choose(pv.riskMenu.frame, "High confidence")
    P.expect(not actionOf(pv, "flips"), "High hides the flip")
    P.click(pv.reset)

    P.step("a chip turns a feed off")
    P.click(pv.chips.flips)
    P.expect(not actionOf(pv, "flips"), "Flips off: the flip leaves the Plan")
    P.eq(plain(P, pv.chips.flips:GetText()), "Flips 1", "its chip still counts it")
    P.click(pv.chips.flips)
    P.expect(actionOf(pv, "flips"), "Flips on: it is back")

    P.step("through all of it nothing was bought, posted or sent")
    P.eq(P.calls(nil, start + 1), 0, "the Plan only advises: opening the tools buys and posts nothing")
  end,
}
