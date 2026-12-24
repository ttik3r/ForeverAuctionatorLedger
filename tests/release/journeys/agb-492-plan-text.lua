-- Plan reasons (AGB-492): each action's reason is a few short facts the table's columns do not show, the detail panel
-- opens with one action line ("Buy 3 at 4g, post at 6g"), and the note under the summary counts what it left out in the
-- same words as the unused-gold line.

local function planView(P) return P.view().pages.goldmaking.planView end
local function plain(P, s) return P.Ids.plain(s or "") end

local function rowFor(P, pv, a)
  for _, c in ipairs(P.all({ kind = "Button", within = pv.list.frame })) do
    local d = c.f.data
    if d == a or (d and d.action == a) then return c.f end
  end
end

local function auctionatorPrices(P, id, o)
  local D = P.PG.data
  local key = tostring(id)
  local today, n, h = D.today(), #o.lows, {}
  for i, low in ipairs(o.lows) do
    h[i] = { rawDay = today - (n - i), minSeen = low, maxSeen = math.floor(low * 1.1), available = o.listed[i] }
  end
  D.hist[key] = h
  D.cur[key] = o.lows[n]
  Auctionator.Database.db[key] = { m = D.cur[key] }
end
local function steadyLows(base, n) local t = {} for i = 1, n do t[i] = math.floor(base * (1 + ((i * 7) % 5 - 2) * 0.01)) end return t end
local function listedFalling(start, perDay, n) local t = {} for i = 1, n do t[i] = start - perDay * (i - 1) end return t end

-- The saved data for a cooldown, a crate and a flip: Elowen's Mooncloth and Cassiel's transmutes are ready, Auctionator prices a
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
  name = "agb-492-plan-text",
  title = "Each Plan action has a short reason of facts the columns lack, its detail opens with one action line, and the note and the unused line count what was left out in one set of words",
  covers = { "agb-492-plan-text" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    feedData(P)
    P.game("Auctionator saw Heart of Fire fall hard today: a Buy from Sniper's recommendations", function()
      local lows = steadyLows(280000, 14)
      lows[14] = 150000
      auctionatorPrices(P, 7077, { lows = lows, listed = listedFalling(60, 4, 14) })
      for _, cb in ipairs(P.PG.data.dbCallbacks) do cb() end
    end)
    P.wait(65) -- the add-on reads Auctionator's prices again after a minute
    P.open("plan")
    P.wait(3)
    local pv = planView(P)
    local by = {}
    for _, a in ipairs(pv.result.actions) do by[a.kind] = by[a.kind] or a end
    if not P.expect(by.buy and by.craft and by.de and by.cooldown and by.flips and by.crates,
      "the Plan holds a Buy, a Craft, a Disenchant, a Cooldown, a Flip and a Crate") then return end

    P.step("every reason is a few short facts, none repeating the columns")
    for _, a in ipairs(pv.result.actions) do
      local why = plain(P, a.whyEn)
      local facts = 0
      for fact in (why .. " · "):gmatch("(.-) · ") do
        facts = facts + 1
        P.expect(#fact <= 60, a.kind .. ": each fact is short (" .. #fact .. " characters): " .. fact)
      end
      P.expect(facts >= 2 and facts <= 4, a.kind .. ": the reason is 2 to 4 facts, not a sentence: " .. why)
      P.expect(not why:find("sells within", 1, true) and not why:find("within 2 days", 1, true), a.kind .. ": the sell chance is the SELLS column's, not the reason's: " .. why)
      P.expect(not why:find(string.format("%d%% ", math.floor((a.chance or 0) * 100 + 0.5)), 1, true) or a.kind == "crates", a.kind .. ": the chance to sell is not repeated: " .. why)
    end
    local function facts(kind) local n = 0; for _ in (plain(P, by[kind].whyEn) .. " · "):gmatch("(.-) · ") do n = n + 1 end return n end
    P.eq(facts("craft"), 4, "a Craft names the profit per craft, the materials, its record and the market pace")
    P.expect(plain(P, by.craft.whyEn):find("market takes .* a day, you have %d+"), "the market pace: " .. by.craft.whyEn)
    P.eq(facts("buy"), 4, "a Buy names the scan, that it is not checked live, the resale and the pace")
    P.expect(plain(P, by.buy.whyEn):find("^Lead from Auctionator's scan today · not checked live, run Scan first · resells net .- · .- a day of %d+ listed$"), "a Buy's reason: " .. by.buy.whyEn)
    P.expect(plain(P, by.de.whyEn):find("^Materials net .- %(.-%) · needs Enchanting %d+, you have %d+$"), "a Disenchant's reason: " .. by.de.whyEn)
    P.expect(plain(P, by.flips.whyEn):find("buy at faction AH, resell at Blackwater, net .- · trust %a+ %d+"), "a Flip's reason names the two houses and its trust: " .. by.flips.whyEn)
    P.expect(plain(P, by.cooldown.whyEn):find("^Cooldown ready on %a+%-?%a*: %+"), "a Cooldown's reason starts with the character: " .. by.cooldown.whyEn)
    P.look("plan with short reasons")

    P.step("a row's tooltip shows the reason")
    local tip = P.hover(rowFor(P, pv, by.craft))
    P.expect(tip and tip:find(plain(P, by.craft.why), 1, true), "the tooltip carries the reason", tip)
    P.unhover()

    P.step("the detail opens with one action line under What to do")
    local function whatOf(a)
      local r = rowFor(P, pv, a)
      if pv.sel == a.key then P.click(r) end
      P.click(r)
      return plain(P, A.PlanDetail.Build(a, { horizon = pv.horizon, ah = pv.result.inputs and pv.result.inputs.ah }).what)
    end
    local cases = {
      { "buy", "^Buy 1 at %S+.-, post at %S+.-$" },
      { "craft", "^Craft %d+, post at " },
      { "de", "^Buy at .-, disenchant, post the materials$" },
      { "flips", "^Buy %d+ at .-, post at " },
      { "cooldown", "^Craft %d+, post at " },
      { "crates", "^Fill %d+ crates, turn them in for Favor$" },
    }
    for _, c in ipairs(cases) do
      local a = by[c[1]]
      local what = whatOf(a)
      P.expect(what:find(c[2]), c[1] .. ": the action line reads '" .. what .. "'")
      local shown = false
      for _, reg in ipairs({ pv.body:GetRegions() }) do
        if reg.GetText and reg:IsShown() and plain(P, reg:GetText()) == what then shown = true end
      end
      P.expect(shown, c[1] .. ": the panel shows the line")
      P.expect(#what < 70, c[1] .. ": it is one short line")
    end
    P.look("plan detail action line")

    P.step("the note counts what the Plan left out in the words of the unused line")
    local note = plain(P, pv.note:GetText())
    P.expect(note:find("%d+ under Min profit %S+"), "the note counts what the Min profit left out", note)
    P.expect(note:find("%d+ under 10%% return"), "and what is under the return", note)
    P.expect(not note:find("left out", 1, true), "no 'left out' wording", note)
    local under = note:match("(%d+ under 10%% return)")
    P.expect(under and plain(P, pv.bannerFull or ""):find(under, 1, true),
      "the unused-gold line uses the same words: " .. tostring(under) .. " in " .. tostring(pv.bannerFull))
    P.notSee("left out")

    P.step("raise the Min profit: the same words, a bigger count")
    local before = pv.result.small
    P.type(pv.minBox.edit, "3", { enter = true })
    P.expect(pv.result.small > before, "a 3g minimum leaves more out: " .. before .. " then " .. pv.result.small)
    note = plain(P, pv.note:GetText())
    P.expect(note:find(pv.result.small .. " under Min profit 3"), "the note counts them under Min profit 3g: " .. note)
    P.expect(not note:find("left out", 1, true), "still no 'left out': " .. note)
  end,
}
