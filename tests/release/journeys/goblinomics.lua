-- Goblinomics mode journeys: Plan, Sniper (Deals / My list, buying with its confirms), Crafts, the Disenchant
-- helper, Vendor and Crates, and switching modes back and forth. A Goblinomics player does all of it through the
-- window's nav row and the Auction House panel, never through the add-on's functions.

-- ------------------------------------------------------------------------------------------------- helpers
-- The row of a window list (a Lists.lua list: row.data is the row's data) matching pred, or nil.
local function rowOf(P, list, pred)
  for _, c in ipairs(P.all({ kind = "Button", within = list.frame })) do
    local d = c.f.data
    if d and pred(d) then return c.f end
  end
end

-- The player's press on a StaticPopup button: the mock shows no popup frame (StaticPopup_Show only calls OnAccept
-- when the mock auto-accepts), so a journey shows the dialog text itself and runs the dialog's own button handler
-- as the player's press. Returns { shown = list of { which, text, data } }, restore().
local function catchPopups(P)
  local rec = { shown = {} }
  local real = StaticPopup_Show
  StaticPopup_Show = function(which, text, text2, data)
    local d = { which = which, text = text, text2 = text2, data = data }
    rec.shown[#rec.shown + 1] = d
    rec.last = d
    return d
  end
  function rec.restore() StaticPopup_Show = real end
  function rec.press(button, desc)
    local d = rec.last
    local dlg = d and StaticPopupDialogs[d.which]
    if not dlg then P.emit("missing-control", "fail", desc, "no popup is showing"); return end
    local fn = button == "accept" and dlg.OnAccept or dlg.OnCancel
    rec.last = nil
    P.press((button == "accept" and "press " .. (dlg.button1 or "OK") or "press " .. (dlg.button2 or "Cancel"))
      .. " in the window: " .. (desc or d.which), function() if fn then fn(nil, d.data) end end)
  end
  return rec
end

local function sniperPage(P) return P.view().pages.goldmaking end

-- Auctionator last saw item id's listing `days` days ago (nil: what the generated data says).
local function auctionatorLastSaw(P, id, days)
  P.ages = P.ages or {}
  if not P.agesPatched then
    local api = Auctionator.API.v1
    local real = api.GetAuctionAgeByItemID
    api.GetAuctionAgeByItemID = function(caller, item)
      if type(item) == "number" and P.ages[item] then return P.ages[item] end
      return real(caller, item)
    end
    P.agesPatched = true
  end
  P.ages[id] = days
end
-- ---------------------------------------------------------------------------- Auctionator's prices (the server's side)
-- The price history Auctionator holds for one item, set before the player looks. o.lows and o.listed run oldest first
-- and end `o.ago` days before today (default 0): the lowest price and the quantity listed each day. o.now is today's
-- price when it is not the last low; o.age = days since Auctionator last saw the item (default 0); o.recorded =
-- the add-on's own daily record of the product (db.candles) says the same, for an item the player has sold before.
local function auctionatorPrices(P, id, o)
  local A_ = P.A
  local D = P.PG.data
  local key = tostring(id)
  local today, n, h = D.today(), #o.lows, {}
  for i, low in ipairs(o.lows) do
    h[i] = { rawDay = today - (o.ago or 0) - (n - i), minSeen = low, maxSeen = math.floor(low * 1.1), available = o.listed[i] }
  end
  D.hist[key] = h
  D.cur[key] = o.now or o.lows[n]
  Auctionator.Database.db[key] = { m = D.cur[key] }
  if o.recorded then -- the add-on's own record of the same days (what the player saw at the AH), replacing what it held
    local db = A_.DB.Get()
    db.candles[key] = {}
    local day = A_.Market.DayOf(time(), A_.Market.Day0())
    for i, low in ipairs(o.lows) do db.candles[key][day - (o.ago or 0) - (n - i)] = { c = low, a = o.listed[i] } end
  end
  auctionatorLastSaw(P, id, o.age)
end
-- Auctionator has new prices: its listeners run, as after one of its scans.
local function auctionatorScanned(P)
  P.game("Auctionator finishes a scan", function()
    for _, cb in ipairs(P.PG.data.dbCallbacks) do cb() end
  end)
end
-- n days of lows near base (a one percent wobble)
local function steadyLows(base, n)
  local t = {}
  for i = 1, n do t[i] = math.floor(base * (1 + ((i * 7) % 5 - 2) * 0.01)) end
  return t
end
-- n days of lows near base with today's low set to today
local function dipToday(base, n, today)
  local t = steadyLows(base, n)
  t[n] = today
  return t
end
-- n days listed, falling by perDay a day from `start`: the market takes about perDay a day
local function listedFalling(start, perDay, n)
  local t = {}
  for i = 1, n do t[i] = start - perDay * (i - 1) end
  return t
end
-- The units a day to drop off the listings for the market to take `sold` a day: DealMath reads MARKET_SHARE of the
-- drops as sales, the rest as expirations and cancels (FAL-549). listedFalling(end + 13 x drops, drops, 14) ends at
-- `end` units listed, whatever the rate.
local function drops(P, sold) return math.floor(sold / P.A.DealMath.MARKET_SHARE + 0.5) end
-- A screen text on one line.
local function oneLine(s) return (s:gsub("%s+", " ")) end
-- The number in front of a phrase in the text ("3 with prices too unsteady to trust" for "with prices too unsteady"), 0 when absent.
local function countBefore(text, phrase)
  return tonumber(oneLine(text):match("(%d+) " .. phrase)) or 0
end

-- The Crafts toolbar has no "Recipes by profit." line since FAL-486: the (?) says how the list is ranked, and the
-- list itself runs from the best profit down.
local function craftsRankedByProfit(P, dp, what)
  local help = oneLine(P.hover("(?)") or "")
  P.expect(help:find("How it is ranked", 1, true) and help:find("Profit = sale x sell chance - deposit - materials", 1, true),
    what .. ": the (?) says the recipes are ranked by profit", help)
  P.unhover()
  local rows = {}
  for _, c in ipairs(P.all({ kind = "Button", within = dp.clist.frame })) do
    if c.f.data and c.f.data.profit then rows[#rows + 1] = { y = c.y, profit = c.f.data.profit } end
  end
  table.sort(rows, function(a, b) return a.y > b.y end)
  P.expect(#rows > 1, what .. ": the list shows recipes")
  for i = 2, #rows do
    if not P.expect(rows[i - 1].profit >= rows[i].profit, what .. ": the list runs from the best profit down", rows[i - 1].profit .. " above " .. rows[i].profit) then break end
  end
end

-- Can learn has no "N recipes you can learn" line in its toolbar since FAL-486: the "Can learn now (N)" chip counts them
-- and the (?) says what the list is, with the same count.
local function canLearnListed(P, what)
  P.see("Can learn now (", what .. ": the chip counts the recipes the player can learn now")
  local chip = tonumber(P.text():match("Can learn now %((%d+)%)"))
  local help = oneLine(P.hover("(?)") or "")
  local n = tonumber(help:match("(%d+) recipes your characters can learn now, by profit per craft%."))
  P.expect(n, what .. ": the (?) counts the recipes the characters can learn now, by profit per craft", help)
  P.eq(n, chip, what .. ": the (?) and the chip count the same recipes")
  P.unhover()
end

-- FAL-421: six Deals at 60% of their usual price, from 12g to 90g, each making several gold after the cut.
local function sniperFilterDeals(P)
  P.step("Auctionator holds six deals at 60% of their usual price")
  for _, d in ipairs({ { 13468, 1500000 }, { 13467, 400000 }, { 12360, 900000 }, { 7910, 250000 }, { 8846, 200000 }, { 13463, 300000 } }) do
    auctionatorPrices(P, d[1], { recorded = true, lows = dipToday(d[2], 14, math.floor(d[2] * 0.6)), listed = listedFalling(100, 2, 14) })
  end
  auctionatorScanned(P)
  P.wait(65) -- the add-on reads Auctionator's prices again after a minute
end

return {
  -- ------------------------------------------------------------------------------------------------ Plan
  {
    name = "goblinomics-plan",
    title = "A Goblinomics player reads the Plan: invest, horizon, a row's reason, and where it points",
    covers = { "fal-548-quick-label" },
    features = { "Goblinomics tools" },
    boot = { pro = true },
    run = function(P)
      local A = P.A
      P.step("open the Plan")
      P.open("plan")
      P.eq(P.view().page, "goldmaking", "the Plan tab opens the Goldmaking page")
      P.eq(A.DB.Get().settings.goldTab, "plan", "the Plan tab is remembered as the tool")
      local why = oneLine(P.hover("(?)") or "")
      P.expect(why:find("Buys, crafts, cooldowns, crates, disenchants and vendor deals.", 1, true), "the (?) says what the Plan holds", why)
      P.expect(why:find("Best net per trade first, until your amount is used.", 1, true), "the (?) says the Plan is ranked by the net of each trade", why)
      P.unhover()
      P.see("Quick")
      local quickTip = oneLine(P.hover("Quick") or "")
      P.expect(quickTip:find("Sells each item within 2 to 7 days, by how fast it sells.", 1, true), "Quick says its window per item", quickTip)
      P.unhover()
      P.see("Week (7d)")
      P.look("plan")

      P.step("select a row")
      local dp = sniperPage(P)
      local first = rowOf(P, dp.planView.list, function(a) return a.step == 1 end)
      P.expect(first ~= nil, "the Plan has a first funded row")
      P.click(first)
      P.see("Open in", "the detail panel offers the tool the action belongs to")
      P.look("plan row selected")
      local tip = P.hover(first)
      P.expect(tip and #tip > 0, "a Plan row has a tooltip with the reason")
      P.unhover()
      P.click(first) -- a second click clears it
      P.notSee("Open in", "a second click clears the selection")

      P.step("horizon and invest")
      local quickText = P.text()
      P.click("Week (7d)")
      P.eq(A.DB.Get().settings.planHorizon, "week", "Week is saved as the horizon")
      P.expect(P.text() ~= quickText, "the summary changes with the horizon")
      P.see("back within 7 days")
      P.click("Quick")
      P.see("back within 2 days")
      P.type(dp.planView.box.edit or dp.planView.box, "5g", { enter = true })
      P.eq(A.DB.Get().settings.planInvest, 50000, "an Invest of 5g is saved in copper")
      P.see("Nothing fits 5", "the summary names the typed amount: no action stays under a quarter of it")
      P.look("plan 5g")

      P.step("Open Sniper from the no-scan banner")
      P.click("Open Sniper")
      P.eq(A.DB.Get().settings.goldTab, "sniper", "Open Sniper lands on the Sniper tool")
      P.see("Open the AH to scan")
      P.step("back to Plan")
      P.open("plan")
      P.eq(A.DB.Get().settings.planInvest, 50000, "the Invest of 5g is still saved after leaving the Plan")
      P.see("5g")
    end,
  },

  {
    name = "goblinomics-plan-min-profit",
    title = "A Goblinomics player types a Min profit on the Plan and the small actions leave it, then takes it off",
    covers = { "fal-318-plan-min-profit" },
    features = { "Goblinomics tools" },
    boot = { pro = true },
    run = function(P)
      local A = P.A
      local plain = P.Ids.plain
      -- the actions on screen (funded rows and the ones past the budget), with their profit if everything sells
      local function planRows(pv)
        local out = {}
        for _, c in ipairs(P.all({ kind = "Button", within = pv.list.frame })) do
          local d = c.f.data
          if d and d.profit and not d.divider then out[#out + 1] = d end
        end
        return out
      end

      P.step("open the Plan and find the Min profit box")
      P.open("plan")
      local pv = sniperPage(P).planView
      P.see("MIN PROFIT", "the Min profit label is drawn on the Plan's top row")
      if not P.expect(pv.minBox and P.has(pv.minBox.edit), "the Min profit box is on screen") then return end
      local bl, _, bw = pv.box:GetRect()
      local ml = pv.minBox:GetRect()
      P.expect(bl and ml and ml >= bl + bw, "the Min profit box sits right of Invest")
      P.expect(pv.reserveLink == nil, "the Plan has no Reserve link")
      -- FAL-364 (#287): an empty box is the default 1g minimum; 0 is no minimum
      P.eq(A.DB.Get().settings.planMinProfit, nil, "no minimum is typed at first")
      P.wait(1) -- the disenchant actions join the plan a moment after the page opens
      local rowsDefault = #planRows(pv)
      P.see("under Min profit", "the default 1g minimum leaves the smallest actions out and counts them")
      P.type(pv.minBox.edit, "0", { enter = true })
      P.eq(A.DB.Get().settings.planMinProfit, 0, "a typed 0 is saved: no minimum")
      P.notSee("under Min profit", "with no minimum the note counts nothing")
      local rows0 = planRows(pv)
      P.expect(#rows0 > rowsDefault, "with no minimum the actions under 1g come back")
      local MIN = 30000 -- 3g: a few actions make more, most make less
      local under = 0
      for _, r in ipairs(rows0) do if r.net < MIN then under = under + 1 end end
      if not P.expect(under > 0 and under < #rows0, "the Plan has actions on both sides of 3g (" .. under .. " of " .. #rows0 .. " under it)") then return end
      P.look("plan without a minimum")

      P.step("type a minimum: the smaller actions leave the plan")
      P.type(pv.minBox.edit, "3g", { enter = true })
      P.eq(A.DB.Get().settings.planMinProfit, MIN, "the typed minimum is saved in copper")
      local rows1 = planRows(pv)
      P.eq(#rows1, #rows0 - under, "only the actions under the minimum leave the plan")
      for _, r in ipairs(rows1) do
        P.expect(r.net >= MIN, "an action under the minimum stayed: " .. tostring(r.itemName) .. " nets " .. tostring(r.net))
      end
      -- the note counts every action the minimum left out, some of which have no row (FAL-364)
      P.see(pv.result.small .. " under Min profit 3", "the note counts what the minimum left out")
      P.see("under Min profit", "the note says they were left out")
      P.look("plan with a minimum")

      P.step("the smallest window and largest text keep the count")
      P.size(840, 498)
      P.textSize("largest")
      P.see("under Min profit", "the note keeps its Min profit count")
      P.expect(pv.summary:GetUnboundedStringWidth() <= pv.summary:GetWidth() + 0.5, "the plan summary is not cut off: " .. plain(pv.summary:GetText() or ""))
      P.look("plan with a minimum, smallest")
      P.textSize("normal")
      P.size(960, 588)

      P.step("a minimum nothing reaches")
      P.type(pv.minBox.edit, "9999g", { enter = true })
      P.eq(#planRows(pv), 0, "no action reaches 9999g")
      P.see("Nothing makes 9,999", "the summary names the minimum nothing reaches")
      P.see("profit or more right now.", "the summary says why the plan is empty")
      P.look("plan, nothing reaches the minimum")

      P.step("an empty box goes back to the default minimum, 0 takes it off")
      P.type(pv.minBox.edit, "", { enter = true })
      P.eq(A.DB.Get().settings.planMinProfit, nil, "an empty box clears the saved minimum")
      P.eq(#planRows(pv), rowsDefault, "the default 1g minimum is back")
      P.type(pv.minBox.edit, "0", { enter = true })
      P.eq(#planRows(pv), #rows0, "every action is back in the plan")
      P.notSee("under Min profit", "no minimum: the note counts none")
      P.look("plan without a minimum again")
    end,
  },
  {
    name = "goblinomics-sniper-recommended-deals",
    title = "Sniper Deals offers a dip only when its prices can back it: thin, unsteady, old, flooded and already-settled ones stay out",
    covers = { "fal-343-plan-deals", "fal-546-fresh-dip" },
    features = { "Goblinomics tools" },
    boot = { pro = true },
    run = function(P)
      local A = P.A
      local DAYS = 14
      local ID = { good = 7077, thin = 7075, unsteady = 11370, old = 14256, flood = 7081, fell = 12363, settled = 7068 }
      local function shownPicks()
        local out = {}
        for _, c in ipairs(P.all({ kind = "Button", within = sniperPage(P).plist.frame })) do
          local d = c.f.data
          if d and d.itemID then out[#out + 1] = d end
        end
        return out
      end
      -- a minute on, so the page looks again at Auctionator's prices
      local function lookAgain()
        P.wait(65)
        P.open("plan")
        P.open("snipe")
        P.wait(2)
      end

      P.step("what Deals says before the market moves")
      P.open("snipe")
      local before = oneLine(P.text())
      P.see("Deals (0)", "the generated market has no deal")
      P.see("No deals right now.")
      local base = {
        unsteady = countBefore(before, "with prices too unsteady"),
        stale = countBefore(before, "not seen today"),
        short = countBefore(before, "with under 3 days"),
        flooded = countBefore(before, "cheap only because"),
        settled = countBefore(before, "already as cheap yesterday"),
      }

      P.step("Auctionator sees one real dip and five lookalikes")
      -- usual 28k today at 15k, steady for two weeks, about two units a day leave the listings
      auctionatorPrices(P, ID.good, { lows = dipToday(28000, DAYS, 15000), listed = listedFalling(100, 2, DAYS) })
      -- cheap, but only two days of prices
      auctionatorPrices(P, ID.thin, { lows = { 25000, 12000 }, listed = { 100, 96 } })
      -- cheap today, but the daily low swings between 20k and 60k
      local swing = {}
      for i = 1, DAYS do swing[i] = i % 2 == 0 and 20000 or 60000 end
      swing[DAYS] = 14000
      auctionatorPrices(P, ID.unsteady, { lows = swing, listed = listedFalling(100, 4, DAYS) })
      -- cheap, steady, but Auctionator last saw it five days ago
      auctionatorPrices(P, ID.old, { recorded = true, lows = dipToday(27000, DAYS, 14000), listed = listedFalling(100, 2, DAYS), ago = 5, age = 5, now = 14000 })
      -- cheap only because 200 are listed today where 50 usually are
      local crowd = {}
      for i = 1, DAYS do crowd[i] = 50 end
      crowd[DAYS] = 200
      auctionatorPrices(P, ID.flood, { lows = dipToday(22000, DAYS, 11000), listed = crowd })
      -- fell to half eight days ago and has stayed there: the new price, not a dip
      local fell = {}
      for i = 1, DAYS do fell[i] = i <= 8 and 150000 or 75000 end
      auctionatorPrices(P, ID.fell, { recorded = true, lows = fell, listed = listedFalling(100, 2, DAYS) })
      -- fell to 15k yesterday and was still there today: the second scan at that level, the new price (FAL-546)
      local settled = steadyLows(28000, DAYS)
      settled[DAYS - 1], settled[DAYS] = 15000, 15000
      auctionatorPrices(P, ID.settled, { lows = settled, listed = listedFalling(100, 2, DAYS) })
      auctionatorScanned(P)
      lookAgain()

      P.step("Deals lists the dip and none of the lookalikes")
      P.see("Deals (1)", "one deal is recommended")
      local picks = shownPicks()
      P.eq(#picks, 1, "Deals lists one row")
      local pick = picks[1]
      if P.expect(pick and pick.itemID == ID.good, "the row is the steady dip, not a lookalike") then
        P.expect(pick.current <= pick.value * A.Sniper.DefaultPct(), "the row is cheap against its usual price")
        local atUsual = A.Market.AfterCut(pick.value, nil, A.Sniper.Cut()) - pick.current
        P.expect(pick.profit > 0 and pick.profit < atUsual,
          "the profit is priced at a safe price below the usual one (" .. tostring(pick.profit) .. " against " .. tostring(atUsual) .. ")")
      end
      P.look("recommended with one deal")

      P.step("the dip ends: the page says why the lookalikes stay out")
      auctionatorPrices(P, ID.good, { lows = steadyLows(28000, DAYS), listed = listedFalling(100, 2, DAYS) })
      auctionatorScanned(P)
      lookAgain()
      P.see("Deals (0)", "nothing is recommended any more")
      P.eq(#shownPicks(), 0, "no row is listed")
      local after = oneLine(P.text())
      P.eq(countBefore(after, "with prices too unsteady"), base.unsteady + 1, "the page counts the item with swinging prices")
      P.eq(countBefore(after, "not seen today"), base.stale + 1, "the page counts the item Auctionator has not seen today")
      P.eq(countBefore(after, "with under 3 days"), base.short + 1, "the page counts the item with too few days of prices")
      P.eq(countBefore(after, "cheap only because"), base.flooded + 1, "the page counts the dip that is only a flood of listings")
      P.eq(countBefore(after, "already as cheap yesterday"), base.settled + 1, "the page counts the low that already held yesterday")
      P.look("recommended with no deal")
    end,
  },
  {
    name = "goblinomics-plan-deals",
    title = "The Plan buys only what the market takes, leaves out small actions and thin or unsteady prices, gives each item its own window, and caps one item at a quarter bar one sure buy",
    covers = { "fal-343-plan-deals", "fal-549-market-demand", "fal-547-plan-rank-per-trade", "fal-548-plan-selling-window" },
    features = { "Goblinomics tools" },
    boot = { pro = true },
    run = function(P)
      local A = P.A
      local DAYS = 14
      local ID = { fast = 7081, slow = 7077, thin = 7075, unsteady = 11370, flood = 7068, cheap = 12208 }
      local DEMAND = { [ID.fast] = 6, [ID.slow] = 2 } -- units a day the market takes, as seeded below (drops(P, n) a day off the listings)
      local names = { [ID.fast] = "Breath of Wind", [ID.slow] = "Heart of Fire", [ID.thin] = "Core of Earth",
        [ID.unsteady] = "Dark Iron Ore", [ID.flood] = "Elemental Fire", [ID.cheap] = "Tender Wolf Meat" }
      local function planRows(pv)
        local out = {}
        for _, c in ipairs(P.all({ kind = "Button", within = pv.list.frame })) do
          local d = c.f.data
          if d and not d.divider and d.itemID then out[#out + 1] = d end
        end
        return out
      end
      local function dividers(pv)
        local out = {}
        for _, c in ipairs(P.all({ kind = "Button", within = pv.list.frame })) do
          local d = c.f.data
          if d and d.divider then out[#out + 1] = oneLine(P.Ids.plain(d.text or "")) end
        end
        return out
      end
      local function unitsOf(rows, id)
        local n = 0
        for _, r in ipairs(rows) do if r.itemID == id then n = n + r.qty end end
        return n
      end

      P.step("the player keeps to buying: Disenchant, Vendor and Crafts are off")
      P.game("modules off in the saved settings", function()
        for _, m in ipairs({ "disenchant", "vendor", "crafts" }) do A.Modules.Set(m, false) end
      end)

      P.step("Auctionator holds prices for six items on the player's list")
      -- both good items sit far under their usual price today
      auctionatorPrices(P, ID.fast, { lows = dipToday(22000, DAYS, 11000), listed = listedFalling(122 + 13 * drops(P, 6), drops(P, 6), DAYS) })
      auctionatorPrices(P, ID.slow, { lows = dipToday(28000, DAYS, 15000), listed = listedFalling(74 + 13 * drops(P, 2), drops(P, 2), DAYS) })
      -- only two days of prices
      auctionatorPrices(P, ID.thin, { lows = { 25000, 25500 }, listed = { 100, 96 } })
      -- the daily low swings between 20k and 60k
      local swing = {}
      for i = 1, DAYS do swing[i] = i % 2 == 0 and 20000 or 60000 end
      swing[DAYS] = 14000
      auctionatorPrices(P, ID.unsteady, { lows = swing, listed = listedFalling(100, 4, DAYS) })
      -- cheap today because 200 are listed where 50 usually are
      local crowd = {}
      for i = 1, DAYS do crowd[i] = 50 end
      crowd[DAYS] = 200
      auctionatorPrices(P, ID.flood, { lows = dipToday(9000, DAYS, 4000), listed = crowd })
      -- a real dip, but on an item worth 6s: the whole action makes far less than 1g
      auctionatorPrices(P, ID.cheap, { lows = dipToday(600, DAYS, 252), listed = listedFalling(100, 4, DAYS) })
      auctionatorScanned(P)
      P.wait(65) -- the add-on reads Auctionator's prices again after a minute

      P.step("My list holds just those six, and risky deals show")
      P.open("snipe")
      local dp = sniperPage(P)
      P.click({ pattern = "^My list" })
      local guard = 0
      while #A.Sniper.List() > 0 and guard < 100 do
        guard = guard + 1
        P.click({ text = "Remove", within = dp.elist.frame })
      end
      P.eq(#A.Sniper.List(), 0, "My list is empty")
      for _, id in ipairs({ ID.fast, ID.slow, ID.thin, ID.unsteady, ID.flood, ID.cheap }) do
        P.type(dp.itemBox.edit, names[id], { enter = true })
      end
      P.eq(#A.Sniper.List(), 6, "My list holds the six items")
      if not A.Trust.ShowRisky(A.DB.Get().settings) then P.click(dp.riskyButton) end
      P.expect(A.Trust.ShowRisky(A.DB.Get().settings), "low-trust deals show: the player sees every listing")

      P.step("scan them at the Auction House")
      P.ah(true)
      local panel = A.UI.AHPanelFrame()
      for _, tab in ipairs(panel.tabs) do if tab.key == "snipe" then P.click(tab) break end end
      local presses = 0
      while not A.Sniper.Status().done and presses < 20 do
        presses = presses + 1
        P.click(panel.scanBtn)
        P.wait(1)
      end
      P.expect(A.Sniper.Status().done, "the scan has gone through all six items")
      P.click(panel.open) -- the panel's Open button brings up the window; the AH stays open, so the scan's hits stay
      local listed = {}
      for _, h in ipairs(A.Sniper.Hits()) do listed[h.itemID] = (listed[h.itemID] or 0) + h.qty end
      for _, id in ipairs({ ID.fast, ID.slow, ID.thin, ID.unsteady, ID.flood, ID.cheap }) do
        P.expect((listed[id] or 0) > 0, names[id] .. " has listings under its value in the scan")
      end
      local firstListing = {}
      for _, h in ipairs(A.Sniper.Hits()) do
        if not firstListing[h.itemID] or h.unitPrice < firstListing[h.itemID].unitPrice then firstListing[h.itemID] = h end
      end

      P.step("Quick: the Plan buys what the market takes and leaves the rest out")
      P.open("plan")
      local pv = sniperPage(P).planView
      P.click("Quick")
      local rows = planRows(pv)
      P.expect(#rows > 0, "the Plan has a row to buy")
      for _, r in ipairs(rows) do
        P.expect(r.itemID == ID.fast or r.itemID == ID.slow, "the Plan buys " .. tostring(r.itemName) .. ", only what the market takes")
        P.expect(r.net >= 10000, "a row under 1g stayed: " .. tostring(r.itemName) .. " nets " .. tostring(r.net))
      end
      -- FAL-548: each item sells within the days its market needs: 2 days for the one that sells 6 a day, 4 for 2 a day
      local quick = unitsOf(rows, ID.fast)
      P.expect(quick > 0 and quick <= DEMAND[ID.fast] * 2,
        "the Plan buys at most what sells in 2 days: " .. quick .. " against " .. DEMAND[ID.fast] * 2 .. " a day-pair")
      -- FAL-549: its listings lose drops(6) a day, and the Plan counts only 40% of them as sales: 6 a day, not 15
      for _, r in ipairs(rows) do
        if r.itemID == ID.fast then
          P.expect(math.abs(r.demand - DEMAND[ID.fast]) < 0.5, "the market takes " .. tostring(r.demand) .. " a day, " .. DEMAND[ID.fast] .. " of the " .. drops(P, DEMAND[ID.fast]) .. " listings that drop")
        end
      end
      P.expect(quick < firstListing[ID.fast].qty, "the Plan does not take the whole cheapest listing (" .. quick .. " of " .. firstListing[ID.fast].qty .. ")")
      local slowQuick = unitsOf(rows, ID.slow)
      P.expect(slowQuick > 0 and slowQuick <= DEMAND[ID.slow] * 4,
        "Heart of Fire sells 2 a day, so it gets 4 days: " .. slowQuick .. " bought against " .. DEMAND[ID.slow] * 4)
      P.see("back within 2-4 days", "the summary names the two windows")
      P.eq(unitsOf(rows, ID.cheap), 0, "Tender Wolf Meat stays out: the whole action costs under the minimum item cost")
      for _, id in ipairs({ ID.thin, ID.unsteady, ID.flood }) do
        P.eq(unitsOf(rows, id), 0, names[id] .. " stays out: its prices are too thin or unsteady")
      end
      P.see("3 with prices too thin or unsteady", "the note counts the three items left out for their prices")
      -- FAL-364 (#287): the note names each reason apart, Min profit (1g by default) first; FAL-547: a purchase under the
      -- minimum item cost is counted before the return
      P.see("costing under", "the note counts what cost under the minimum item cost")
      P.see("under 10% return", "the note counts what was under the return")
      P.look("plan quick", { P.window() })

      P.step("Week: more of the market's units fit")
      P.click("Week (7d)")
      rows = planRows(pv)
      for _, r in ipairs(rows) do
        P.expect(r.net >= 10000, "a row under 1g stayed: " .. tostring(r.itemName) .. " nets " .. tostring(r.net))
      end
      for _, id in ipairs({ ID.fast, ID.slow }) do
        P.expect(unitsOf(rows, id) <= DEMAND[id] * 7,
          names[id] .. ": " .. unitsOf(rows, id) .. " bought against " .. DEMAND[id] * 7 .. " the market takes in a week")
      end
      P.expect(unitsOf(rows, ID.fast) > quick, "a week of sales takes more units than two days")
      P.expect(unitsOf(rows, ID.slow) > 0, "Heart of Fire is worth buying over a week")
      for _, id in ipairs({ ID.thin, ID.unsteady, ID.flood }) do
        P.eq(unitsOf(rows, id), 0, names[id] .. " stays out of the week plan too")
      end
      -- the week's longer summary leaves room for the short note only: what was left out for its return (FAL-364, FAL-547)
      P.see("under 10% return", "the short note counts what was under the return")
      P.eq(pv.result.noData, 3, "the week plan still leaves the three items with thin or unsteady prices out")
      P.look("plan week", { P.window() })

      P.step("an amount of 10g: one item would take more than a quarter of it")
      P.click("Quick")
      P.type(pv.box.edit, "10g", { enter = true })
      P.eq(A.DB.Get().settings.planInvest, 100000, "an Invest of 10g is saved")
      P.eq(#pv.result.steps, 0, "no action is funded")
      P.see("Nothing fits 10", "the summary says nothing fits the amount")
      P.see("more than a quarter of it on one item", "the summary names the quarter rule")
      P.look("plan nothing fits", { P.window() })

      P.step("an amount of 30g funds what stays under a quarter, 7.5g, and one sure buy may go to half")
      P.click("Week (7d)")
      P.type(pv.box.edit, "30g", { enter = true })
      local funded, bigRows = {}, {}
      for _, r in ipairs(planRows(pv)) do
        if r.step then funded[#funded + 1] = r end
        if r.over then bigRows[#bigRows + 1] = r end
      end
      P.expect(#funded > 0, "some actions are funded")
      -- FAL-548: one buy that returns 30% or more and sells at 1.4 times its price may put up to half of the amount on its item
      P.eq(#bigRows, 1, "one action goes over a quarter of the amount")
      for _, r in ipairs(funded) do
        local cap = r.over and 150000 or 75000
        P.expect(r.gold <= cap, "a funded row puts " .. tostring(r.gold) .. " on " .. tostring(r.itemName) .. ", over its cap of 30g")
      end
      if bigRows[1] then
        P.expect(bigRows[1].gold > 75000, "the exception is over a quarter of 30g: " .. tostring(bigRows[1].gold))
        P.click(rowOf(P, pv.list, function(d) return d.over end))
        P.see("on purpose", "the detail panel says why the row is over a quarter")
        P.look("plan over a quarter row", { P.window() })
        P.click(rowOf(P, pv.list, function(d) return d.over end))
      end

      P.step("an amount of 18g: the buy is over half of it, so the quarter holds and the actions over it are listed apart")
      P.type(pv.box.edit, "18g", { enter = true })
      local over = {}
      for _, r in ipairs(planRows(pv)) do
        P.expect(not r.over, "no exception when the buy is over half of the amount: " .. tostring(r.itemName))
        if r.step then
          P.expect(r.gold <= 45000, "a funded row puts " .. tostring(r.gold) .. " on " .. tostring(r.itemName) .. ", over a quarter of 18g")
        else
          over[#over + 1] = r
        end
      end
      P.expect(#over > 0, "the actions over a quarter are listed apart")
      local found = false
      for _, text in ipairs(dividers(pv)) do
        if text:find("Over a quarter of the amount on one item", 1, true) then found = true end
      end
      P.expect(found, "a divider says which rows put more than a quarter on one item")
      P.look("plan over a quarter", { P.window() })
    end,
  },
  {
    name = "goblinomics-plan-deals-crafts",
    title = "The Plan crafts only what the market takes and leaves out a craft whose product price is thin, unsteady or old",
    covers = { "fal-343-plan-deals" },
    features = { "Goblinomics tools" },
    boot = { pro = true },
    run = function(P)
      local A = P.A
      local DAYS = 14
      -- two recipes the generated character knows: Coarse Dynamite (from Coarse Stone) and Iron Grenade
      local ID = { good = 4365, stone = 2836, grenade = 4390 }
      local function craftRows(pv)
        local out = {}
        for _, c in ipairs(P.all({ kind = "Button", within = pv.list.frame })) do
          local d = c.f.data
          if d and not d.divider and d.kind == "craft" then out[#out + 1] = d end
        end
        return out
      end
      local function craftsOf(rows, id)
        local n = 0
        for _, r in ipairs(rows) do if r.itemID == id then n = n + r.qty end end
        return n
      end
      local batch = A.Crafting.Batch(A.DB.Get().settings)
      local grenade = {} -- Iron Grenade's prices, set as each step needs them: a craft worth 6g a unit if its price could be trusted
      local swing = {}
      for i = 1, DAYS do swing[i] = i % 2 == 0 and 3000 or 15000 end

      P.step("the player plans crafts only: Disenchant and Vendor are off")
      P.game("modules off in the saved settings", function()
        for _, m in ipairs({ "disenchant", "vendor" }) do A.Modules.Set(m, false) end
      end)

      P.step("Auctionator's prices: Coarse Dynamite is worth crafting, Iron Grenade has two days of prices")
      -- Coarse Dynamite sells for 6g and its Coarse Stone costs 3g: a craft pays only while it is likely to sell;
      -- the market takes about three of them a day
      auctionatorPrices(P, ID.stone, { lows = steadyLows(30000, DAYS), listed = listedFalling(200, 1, DAYS) })
      auctionatorPrices(P, ID.good, { recorded = true, lows = steadyLows(60000, DAYS), listed = listedFalling(81 + 13 * drops(P, 3), drops(P, 3), DAYS) })
      auctionatorPrices(P, ID.grenade, { recorded = true, lows = { 9000, 9100 }, listed = { 100, 98 } })
      auctionatorScanned(P)
      P.wait(65) -- the add-on reads Auctionator's prices again after a minute

      P.step("Quick: the Plan crafts what sells in two days")
      P.open("plan")
      local pv = sniperPage(P).planView
      P.click("Quick")
      local rows = craftRows(pv)
      local quick = craftsOf(rows, ID.good)
      P.expect(quick > 0, "the Plan crafts Coarse Dynamite")
      P.expect(quick < batch, "the Plan crafts fewer than the usual batch of " .. batch .. ": " .. quick)
      P.expect(quick <= 3 * 2, "the Plan crafts at most what sells in 2 days: " .. quick .. " against 6")
      for _, r in ipairs(rows) do
        P.expect(r.net >= 10000, "a craft under 1g stayed: " .. tostring(r.itemName) .. " nets " .. tostring(r.net))
      end
      P.eq(craftsOf(rows, ID.grenade), 0, "Iron Grenade is not crafted: two days of prices are too thin")
      P.see("1 with prices too thin or unsteady", "the note counts the item left out")
      P.look("plan crafts quick", { P.window() })

      P.step("Week: more crafts fit, up to the batch")
      P.click("Week (7d)")
      rows = craftRows(pv)
      local week = craftsOf(rows, ID.good)
      P.expect(week > quick, "a week of sales takes more crafts than two days (" .. quick .. ", then " .. week .. ")")
      P.expect(week <= batch, "the Plan crafts at most the batch of " .. batch .. ": " .. week)
      P.eq(craftsOf(rows, ID.grenade), 0, "Iron Grenade stays out of the week plan too")
      P.see("1 with prices too thin or unsteady")
      P.look("plan crafts week", { P.window() })

      -- the same craft, with each of the other prices that cannot be trusted
      for _, case in ipairs({
        { name = "its daily low swings between 3g and 15g", prices = { lows = swing, listed = listedFalling(100, 4, DAYS) } },
        { name = "Auctionator last saw it five days ago", prices = { lows = steadyLows(9000, DAYS), listed = listedFalling(100, 4, DAYS), ago = 5, age = 5 } },
      }) do
        P.step("Iron Grenade: " .. case.name)
        case.prices.recorded = true
        auctionatorPrices(P, ID.grenade, case.prices)
        auctionatorScanned(P)
        P.wait(65)
        P.open("market")
        P.open("plan")
        P.eq(craftsOf(craftRows(pv), ID.grenade), 0, "Iron Grenade is not crafted when " .. case.name)
        P.see("1 with prices too thin or unsteady", "the note counts it when " .. case.name)
        P.expect(craftsOf(craftRows(pv), ID.good) > 0, "Coarse Dynamite is still crafted")
      end
    end,
  },
  {
    name = "goblinomics-plan-typo",
    title = "A typo in Invest or Min profit keeps the amount the player had and chat says what it could not read",
    covers = { "fal-318-plan-typo" },
    features = { "Goblinomics tools" },
    boot = { pro = true },
    run = function(P)
      local A = P.A
      local function lastChat() return P.PG.chat[#P.PG.chat] or "" end
      P.open("plan")
      local pv = sniperPage(P).planView
      local st = A.DB.Get().settings
      if not P.expect(pv.minBox, "the Plan has a Min profit box") then return end

      for _, box in ipairs({
        { name = "Invest", box = pv.box, key = "planInvest", good = "5g", saved = 50000, shown = "5g" },
        { name = "Min profit", box = pv.minBox, key = "planMinProfit", good = "20s", saved = 2000, shown = "20s" },
      }) do
        P.step(box.name .. ": a good amount is saved")
        P.type(box.box.edit, box.good, { enter = true })
        P.eq(st[box.key], box.saved, box.name .. " " .. box.good .. " is saved in copper")
        P.eq(box.box:GetText(), box.shown, box.name .. " shows the amount")
        local plan = P.text()

        P.step(box.name .. ": Enter on a typo")
        local mark = #P.PG.chat
        P.type(box.box.edit, "5xg", { enter = true })
        P.eq(st[box.key], box.saved, "a typo keeps the saved " .. box.name)
        P.eq(box.box:GetText(), box.shown, "the " .. box.name .. " box shows the saved amount again")
        P.expect(#P.PG.chat > mark and lastChat():find("not an amount: 5xg", 1, true), "chat says it could not read the typo: " .. lastChat())
        P.eq(P.text(), plan, "the Plan did not change")

        P.step(box.name .. ": leaving the box on a typo")
        mark = #P.PG.chat
        P.type(box.box.edit, "lots")
        P.click(pv.week) -- click away: the box loses focus
        P.click(pv.quick)
        P.eq(st[box.key], box.saved, "a typo left with a click away keeps the saved " .. box.name)
        P.eq(box.box:GetText(), box.shown, "the box shows the saved amount after the click away")
        P.expect(#P.PG.chat > mark and lastChat():find("not an amount: lots", 1, true), "chat names the unreadable text: " .. lastChat())
        P.look("plan after a typo in " .. box.name)
      end
    end,
  },
  {
    name = "goblinomics-plan-min-profit-width",
    title = "A Min profit in gold, silver and copper shows whole once the box loses focus, at the smallest and largest sizes",
    covers = { "fal-348-min-profit-width" },
    features = { "Goblinomics tools" },
    boot = { pro = true },
    run = function(P)
      local A = P.A
      local Sk = A.UI.Skin
      P.open("plan")
      local pv = sniperPage(P).planView
      if not P.expect(pv.minBox, "the Plan has a Min profit box") then return end
      local box, st = pv.minBox, A.DB.Get().settings
      -- the text as the box draws it, measured in the box's own font
      local fs = UIParent:CreateFontString(nil, "OVERLAY", Sk.FONT)
      fs:Hide()
      local function room()
        local il, ir = box.edit:GetTextInsets()
        return box.edit:GetWidth() - il - ir
      end
      for _, amount in ipairs({ { "3g 55s 26c", 35526 }, { "99g 99s 99c", 999999 } }) do
        for _, size in ipairs({ { "normal", 960, 588 }, { "largest", 840, 498 } }) do
          local where = amount[1] .. ", " .. size[1] .. " text"
          P.step("Min profit " .. where)
          P.size(size[2], size[3])
          P.textSize(size[1])
          P.type(box.edit, amount[1])
          P.click(pv.week) -- click away: the box loses focus
          P.click(pv.quick)
          P.expect(not box.edit:HasFocus(), "the box lost focus")
          P.eq(st.planMinProfit, amount[2], "Min profit " .. amount[1] .. " is saved in copper")
          P.eq(box:GetText(), amount[1], "the box shows " .. amount[1] .. " whole after losing focus")
          fs:SetText(box:GetText())
          P.expect(fs:GetUnboundedStringWidth() <= room() + 0.5,
            string.format("the box cuts off %s (%s): text %.0f px, room %.0f px", amount[1], where, fs:GetUnboundedStringWidth(), room()))
          local bl, bb, bw = box:GetRect()
          local fl, _, fw = pv.frame:GetRect()
          P.expect(bl + bw <= fl + fw + 0.5, "the box stays on the page: " .. where)
          local hl, _, hw = pv.hint:GetRect()
          local wl, _, ww = pv.week:GetRect()
          local ql, qb, _, qh = pv.quick:GetRect()
          P.expect(qb + qh <= bb + 0.5 or bl + bw <= ql + 0.5, "the box runs under Quick: " .. where)
          P.expect(wl + ww <= fl + fw + 0.5, "Week leaves the page: " .. where)
          P.expect(pv.hint:GetText() == "" or (hl >= wl + ww and hl + hw <= fl + fw + 0.5), "the hint runs under Week or off the page: " .. where)
          P.look("plan, Min profit " .. where)
        end
      end
      P.textSize("normal")
      P.size(960, 588)
    end,
  },

  {
    name = "goblinomics-plan-top-row",
    title = "The Plan's top row reads Invest, Min profit and the gold on hand, the filter row under it Quick and Week; an empty Invest plans with all of it",
    covers = { "fal-367-plan-top-row" },
    features = { "Goblinomics tools" },
    boot = { pro = true },
    phases = {
      function(P)
        P.step("an earlier version kept 50g back from the Plan")
        P.game("the saved settings hold a Plan reserve of 50g", function() P.db().settings.planReserve = 500000 end)
      end,
      function(P)
        local A = P.A
        local U = A.Util
        P.step("open the Plan after the update")
        P.open("plan")
        P.wait(3) -- Disenchant and Vendor walk Auctionator's prices over a few frames
        local pv = sniperPage(P).planView
        local gold = GetMoney()
        P.eq(A.DB.Get().settings.planReserve, nil, "the old reserve is gone from the settings")
        P.eq(A.DB.Get().settings.planInvest, nil, "Invest is empty")
        P.eq(pv.result.amount, gold, "an empty Invest plans with all the gold on hand, nothing kept back")
        P.eq(pv.box.edit.placeholder:GetText(), U.PlainMoney(gold), "the empty Invest box offers the gold on hand")

        P.step("read the top row from left to right")
        local function right(f) local l, _, w = f:GetRect(); return l + w end
        local investLabel
        for _, r in ipairs({ pv.frame:GetRegions() }) do
          if r:GetObjectType() == "FontString" and P.Ids.plain(r:GetText() or ""):upper() == "INVEST" then investLabel = r end
        end
        if not P.expect(investLabel, "the Invest label is drawn") then return end
        local order = { { "Invest label", investLabel }, { "Invest box", pv.box }, { "Min profit box", pv.minBox },
          { "gold on hand", pv.hint }, { "(?)", pv.help } }
        for i = 2, #order do
          P.expect(order[i][2]:GetLeft() >= right(order[i - 1][2]) - 0.5, order[i][1] .. " sits right of " .. order[i - 1][1])
        end
        -- the filter row under it: the Filters label, Quick, Week, then a chip per tool
        local filterLabel
        for _, r in ipairs({ pv.frame:GetRegions() }) do
          if r:GetObjectType() == "FontString" and P.Ids.plain(r:GetText() or ""):upper() == "FILTERS" then filterLabel = r end
        end
        if P.expect(filterLabel, "the Filters label is drawn") then
          P.expect(pv.quick:GetLeft() >= right(filterLabel) - 0.5, "Quick sits right of the Filters label")
        end
        P.expect(pv.week:GetLeft() >= right(pv.quick) - 0.5, "Week sits right of Quick")
        P.expect(pv.quick:GetTop() < pv.minBox:GetBottom() + 0.5, "the filter row sits under the top row")
        P.expect(math.abs(right(pv.help) - right(pv.frame)) <= 3, "the (?) sits at the right end")
        P.expect(math.abs(right(pv.hint) - (pv.help:GetLeft() - 8)) <= 3, "the gold on hand sits at the right end, just left of the (?)")
        P.expect(pv.hint:GetText():find("on hand", 1, true), "the right end says the gold is on hand", pv.hint:GetText())
        P.notSee("Reserve", "the top row has no Reserve")
        P.look("plan top row")

        P.step("amounts take gold, silver and copper, and silver rolls over")
        P.type(pv.box.edit, "1050s", { enter = true })
        P.eq(A.DB.Get().settings.planInvest, 105000, "1050s is saved as 10g 50s")
        P.eq(pv.box:GetText(), "10g 50s", "the box shows 10g 50s")
        P.eq(pv.result.amount, 105000, "the Plan invests the typed amount")
        P.type(pv.box.edit, "", { enter = true })
        P.eq(A.DB.Get().settings.planInvest, nil, "an empty box clears the amount")
        P.eq(pv.result.amount, gold, "and the Plan is back to all the gold on hand")

        P.step("the smallest window folds Quick and Week under the boxes")
        P.size(840, 498)
        P.textSize("largest")
        local ml, _, mw = pv.minBox:GetRect()
        local ql, qb, _, qh = pv.quick:GetRect()
        local _, mb = pv.minBox:GetRect()
        P.expect(ql >= ml + mw - 0.5 or qb + qh <= mb + 0.5, "Quick never sits on the Min profit box")
        P.expect(right(pv.week) <= right(pv.frame) + 0.5, "Week stays on the page")
        P.expect(right(pv.help) <= right(pv.frame) + 0.5, "the (?) stays on the page")
        P.expect(pv.hint:GetText() == "" or right(pv.hint) <= pv.help:GetLeft() + 0.5, "the gold on hand stays on the page, left of the (?)")
        P.look("plan top row, smallest")
        P.textSize("normal")
        P.size(960, 588)

        P.step("Settings has no Plan reserve")
        P.open("settings")
        P.type(P.view().pages.settings.search.edit, "plan reserve")
        P.see("No setting matches.", "nothing in Settings keeps gold back from the Plan")
      end,
    },
  },
  {
    name = "goblinomics-plan-scan-hint",
    title = "An empty Plan says to scan the AH in Sniper for new buys",
    covers = { "fal-372-plan-scan-hint" },
    features = { "Goblinomics tools" },
    boot = { pro = true },
    run = function(P)
      local A = P.A
      local HINT = "scan the AH in Sniper for new buys"
      P.step("a Min profit nothing reaches")
      P.open("plan")
      P.wait(3) -- Disenchant and Vendor walk Auctionator's prices over a few frames
      local pv = sniperPage(P).planView
      P.type(pv.minBox.edit, "9999g", { enter = true })
      P.eq(#pv.result.steps, 0, "nothing reaches 9999g")
      P.see("Lower Min profit, or " .. HINT .. ".", "the empty plan says where new buys come from")
      P.look("plan, nothing reaches the minimum")
      P.type(pv.minBox.edit, "", { enter = true })

      P.step("only Sniper on, and no scan yet")
      P.game("modules off in the saved settings", function()
        for _, m in ipairs({ "disenchant", "vendor", "crafts" }) do A.Modules.Set(m, false) end
      end)
      P.open("snipe")
      P.open("plan")
      P.eq(#pv.result.steps, 0, "there is nothing to invest in")
      -- Sniper's Flips feed the Plan (FAL-455): the playground holds Blackwater prices, whose flips all return under 10%
      P.expect(pv.result.dropped > 0, "the playground's Blackwater flips are in the plan, and under the return floor")
      P.see("Nothing returns 10% or more right now. Scan the AH in Sniper for new buys, or check Crafts.",
        "the empty plan names the scan as the way to new buys, and that the flips it found return too little")
      P.see(pv.result.dropped .. " under 10% return", "the note counts the flips the plan left out")
      P.see("Scan the AH in Sniper", "the banner points at the scan")
      P.look("plan, nothing returns enough")

      P.step("no Blackwater prices to flip")
      P.game("a player who never looked at Blackwater has no prices there", function()
        A.DB.Get().candlesBW = nil
        A.Data.Invalidate() -- the Plan's inputs are kept until the data changes
      end)
      P.open("snipe")
      P.open("plan")
      P.eq(#pv.result.steps, 0, "there is still nothing to invest in")
      P.eq(pv.result.dropped, 0, "no flip is left out for its return")
      P.see("Nothing to invest in right now. Scan the AH in Sniper for new buys, or check Crafts.",
        "the empty plan names the scan as the way to new buys")
      P.see("Scan the AH in Sniper", "the banner points at the scan")
      P.look("plan, nothing to invest in")
      P.click("Open Sniper")
      P.eq(A.DB.Get().settings.goldTab, "sniper", "Open Sniper lands on the Sniper tool")
    end,
  },
  {
    name = "goblinomics-plan-picks",
    title = "With no Sniper scan the Plan buys Deals one unit each, its Profit matches the summary, and a sold-out deal leaves",
    covers = { "fal-364-plan-picks" },
    features = { "Goblinomics tools" },
    boot = { pro = true },
    run = function(P)
      local A = P.A
      local DAYS, ID = 14, 7077
      local function planRows(pv)
        local out = {}
        for _, c in ipairs(P.all({ kind = "Button", within = pv.list.frame })) do
          local d = c.f.data
          if d and not d.divider and d.itemID then out[#out + 1] = { d = d, row = c.f } end
        end
        return out
      end
      local function pickRow(pv)
        for _, r in ipairs(planRows(pv)) do if r.d.itemID == ID then return r end end
      end
      local function cellText(pv, row, key)
        for i, col in ipairs(pv.list.columns) do
          if col.key == key then local c = row.cells and row.cells[i]; return c and c.fs and P.Ids.plain(c.fs:GetText() or "") or "" end
        end
        return ""
      end

      P.step("the player keeps to buying: Disenchant, Vendor and Crafts are off")
      P.game("modules off in the saved settings", function()
        for _, m in ipairs({ "disenchant", "vendor", "crafts" }) do A.Modules.Set(m, false) end
      end)
      P.step("Auctionator sees one real dip")
      -- usual 28g, 15g today, steady for two weeks, about four units a day leave short listings
      auctionatorPrices(P, ID, { lows = dipToday(280000, DAYS, 150000), listed = listedFalling(60, 4, DAYS) })
      auctionatorScanned(P)
      P.wait(65) -- the add-on reads Auctionator's prices again after a minute
      P.open("snipe")
      P.see("Deals (1)", "Sniper recommends the dip")

      P.step("the Plan buys the Deals deal without a scan")
      P.open("plan")
      P.wait(2)
      local pv = sniperPage(P).planView
      P.eq(A.Sniper.Status().total, 0, "there is no Sniper scan this session")
      local r = pickRow(pv)
      if not P.expect(r, "the Plan lists the Deals deal") then return end
      P.eq(r.d.qty, 1, "one unit: the listing Auctionator saw")
      P.eq(r.d.gold, 150000, "at the price Auctionator saw")
      P.eq(r.d.confidence, "low", "a pick is a lead for a live scan: low confidence")
      local tip = P.hover(r.row) or ""
      P.expect(tip:find("Lead from Auctionator's scan today · not checked live", 1, true), "the row calls the pick a lead, says when the price was seen and that it is not checked live", tip)
      P.unhover()
      P.see("Scan the AH in Sniper for live listings", "the banner points at a live scan")
      P.look("plan with a Deals deal")

      P.step("Profit is the expected profit the summary adds up")
      local sum = 0
      for _, x in ipairs(planRows(pv)) do
        if x.d.step then sum = sum + math.floor(x.d.net + 0.5) end
        local want = P.Ids.plain(A.UI.Skin.Signed(math.floor(x.d.net + 0.5), A.Util.CoinsShort)):gsub("%s", "")
        P.eq(cellText(pv, x.row, "profit"):gsub("%s", ""), want, tostring(x.d.itemName) .. ": the Profit cell shows the expected profit")
        P.expect(x.d.net < x.d.profit or x.d.chance >= 1, tostring(x.d.itemName) .. ": expected profit is under the profit if everything sells")
      end
      P.expect(math.abs(sum - math.floor(pv.result.totals.net + 0.5)) <= #planRows(pv), "the funded rows' Profit adds up to the summary (" .. sum .. " against " .. pv.result.totals.net .. ")")

      P.step("a click opens the deal in Sniper Deals")
      P.click(r.row)
      P.see("Open in Sniper", "the detail offers Sniper")
      P.click("Open in Sniper")
      P.eq(A.DB.Get().settings.goldTab, "sniper", "the click lands on Sniper")
      P.expect(sniperPage(P).plist.frame:IsVisible(), "on the Deals list")
      P.expect(rowOf(P, sniperPage(P).plist, function(d) return d.itemID == ID end), "the deal's row is on screen")

      P.step("the deal sells out at the next scan")
      P.game("this morning's scan record shows the dip sold out", function()
        local db, now = A.DB.Get(), time()
        local house = A.ScanDiff.House(A.Sniper.ResaleAH())
        db.scanDiff = db.scanDiff or {}
        db.scanDiff[house] = db.scanDiff[house] or {}
        db.scanDiff[house][ID] = { { now - 3600, 6, 150000 }, { now - 60, 0 } }
      end)
      P.open("plan")
      P.wait(2)
      P.expect(pickRow(pv) == nil, "a deal sold out since Auctionator saw it leaves the Plan")
      P.look("plan after the deal sold out")
    end,
  },

  -- --------------------------------------------------------------------------------------------- Sniper layout
  {
    name = "goblinomics-sniper-lists",
    title = "A Sniper player works with Deals and My list at three window sizes",
    covers = { "fal-319-sniper-top-area" },
    features = { "Goblinomics tools" },
    boot = { pro = true },
    run = function(P)
      local A = P.A
      local dp
      -- the view bar and the shown list (Deals, or My list with its add row) from the page's top edge
      local function topShare()
        local lv = A.DB.Get().settings.sniperView == "list"
        local list = lv and dp.elist.frame or dp.plist.frame
        return dp.snipe:GetTop() - list:GetBottom(), dp.snipe:GetHeight()
      end
      local function resultsFit() return dp.rlist.frame:GetHeight() >= dp.rlist.headerH + 3 * dp.rlist.rowH - 1 end
      -- 75% of the page, unless the results would then lose their header and three rows: they come first
      local function checkShare(label)
        local top, H = topShare()
        local want = math.floor(H * 0.75)
        P.expect(top <= want + 1, string.format("%s: the top area takes %.0f of %.0f, over 75%%", label, top, H))
        P.expect(top >= want - 1 or dp.rlist.frame:GetHeight() < dp.rlist.headerH + 4 * dp.rlist.rowH,
          string.format("%s: the top area takes only %.0f of %.0f, want 75%% while the results keep room", label, top, H))
        P.expect(resultsFit(), label .. ": the results keep their header and three rows")
      end

      P.step("Auctionator holds one deal at 85% of its usual price")
      -- a Black Lotus that is usually 150g, 127g 50s today: a deal only once the buy price allows 85%
      auctionatorPrices(P, 13468, { recorded = true, lows = dipToday(1500000, 14, 1275000), listed = listedFalling(100, 2, 14) })
      auctionatorScanned(P)
      P.wait(65) -- the add-on reads Auctionator's prices again after a minute

      P.step("open the Sniper")
      P.open("snipe")
      dp = sniperPage(P)
      P.see("Deals (")
      P.see("My list (")
      P.expect(dp.plist.frame:IsShown() and not dp.elist.frame:IsShown(), "Sniper opens on Deals")
      P.see("Open the AH to scan")
      P.look("sniper recommended")

      P.step("Deals takes three quarters of the page")
      checkShare("960x588")
      P.size(1240, 760)
      P.settle()
      checkShare("large window")
      P.look("sniper recommended large")
      P.size(840, 498)
      P.settle()
      checkShare("small window")
      P.look("sniper recommended small")

      P.step("My list takes the same share")
      P.size(1240, 760)
      P.click({ pattern = "^My list" })
      P.eq(A.DB.Get().settings.sniperView, "list", "the My list chip is remembered")
      P.expect(dp.elist.frame:IsShown() and not dp.plist.frame:IsShown(), "My list replaces Deals")
      checkShare("My list, large window")
      P.look("sniper my list large")
      P.size(840, 498)
      P.settle()
      P.look("sniper my list small")
      P.size(960, 588)
      P.settle()
      checkShare("My list, 960x588")

      P.step("add to My list")
      local box = dp.itemBox.edit
      local n0 = #A.Sniper.List()
      P.type(box, "Linen Cloth", { enter = true })
      P.expect(#A.Sniper.List() == n0 + 1, "Enter in the item box adds the item")
      P.see("Added Linen Cloth")
      P.type(box, "Linen Cloth")
      P.click("Add")
      P.see("already on My list", "adding the same item again is refused")
      P.expect(#A.Sniper.List() == n0 + 1, "the duplicate is not added")
      P.type(box, "Zzzz Nothing")
      P.click("Add")
      P.see("No item called", "an unknown name is refused with a message")
      P.type(box, "2592", { enter = true })
      P.expect(#A.Sniper.List() == n0 + 2, "an item id adds the item")
      P.look("sniper my list added")

      P.step("change and remove a list entry")
      local row = rowOf(P, dp.elist, function(e) return e.itemID == 2592 end)
      P.expect(row ~= nil, "the added item has a row")
      local pctBtn = P.find({ within = row, kind = "Button", pattern = "of value$" })
      P.expect(pctBtn ~= nil, "the row has its buy-at menu")
      if pctBtn then
        P.choose(pctBtn.f, "85%")
        local pct
        for _, e in ipairs(A.Sniper.List()) do if e.itemID == 2592 then pct = e.pct end end
        P.eq(pct, 0.85, "the buy-at menu saves 85%")
      end
      local removes = P.all({ text = "Remove", within = dp.elist.frame })
      local before = #A.Sniper.List()
      P.click(removes[1].f)
      P.expect(#A.Sniper.List() == before - 1, "Remove takes the entry off the list")

      P.step("Deal limits and the picks")
      P.click({ pattern = "^Deals %(" })
      P.expect(A.DB.Get().settings.sniperView ~= "list", "the Deals chip is remembered")
      local before = A.SniperPicks.Compute and #(A.SniperPicks.Compute()) or 0
      P.click("Deal limits")
      P.eq(P.view().page, "settings", "Deal limits opens Settings")
      local pct = P.view().pages.settings.keys.sniperDefaultPct.control -- the link opened the Sniper card
      P.settingsReach(pct)
      P.choose(pct, "95%")
      P.eq(A.Sniper.DefaultPct(), 0.95, "Default buy price takes 95%")
      P.open("snipe")
      local after = #(A.SniperPicks.Compute())
      P.expect(after > before, "a higher buy price brings recommendations (" .. before .. " before, " .. after .. " after)")
      P.see("Deals (" .. after .. ")")
      P.look("sniper recommended after settings")
      checkShare("Deals after settings")
      P.size(1240, 760)
      P.settle()
      checkShare("Deals with deals, large window")
      P.look("sniper recommended deals large")
      P.size(840, 498)
      P.settle()
      checkShare("Deals with deals, small window")
      P.look("sniper recommended deals small")
      if after > 0 then
        local pick = rowOf(P, dp.plist, function() return true end)
        P.expect(pick ~= nil, "Deals lists its deals")
        if pick then
          local t = P.hover(pick)
          P.expect(t and #t > 0, "a Deals row has a tooltip")
          P.unhover()
        end
      end
    end,
  },
  {
    name = "goblinomics-sniper-help-overlap",
    title = "The Sniper and Crafts bar buttons never cover the (?) after a click through Crates",
    covers = { "fal-346-sniper-help-overlap" },
    features = { "Goblinomics tools" },
    boot = { pro = true },
    run = function(P)
      local function rect(f) local l, b, w, h = f:GetRect(); return l and { l, b, l + w, b + h } end
      local function overlaps(a, b) return a[1] < b[3] - 1 and b[1] < a[3] - 1 and a[2] < b[4] - 1 and b[2] < a[4] - 1 end
      local helpSeen = 0
      -- the (?) and every bar button on screen: none covers another
      local function checkBar(label)
        local dp = sniperPage(P)
        local help = dp.helpButton
        if not P.expect(help:IsVisible(), label .. ": the toolbar shows the (?)") then return end
        helpSeen = helpSeen + 1
        local hr, shown = rect(help), 0
        for _, b in ipairs({ dp.minProfitButton, dp.targetsButton, dp.learnButton, dp.riskyButton, dp.deHelperButton, dp.createButton }) do
          if b:IsVisible() then
            shown = shown + 1
            local br = rect(b)
            P.expect(not overlaps(br, hr), string.format("%s: %s (%.0f-%.0f) covers the (?) (%.0f-%.0f)", label,
              P.Ids.label(b), br[1], br[3], hr[1], hr[3]))
          end
        end
        P.expect(shown > 1, label .. ": the bar shows its buttons")
        P.look(label)
      end

      P.step("Crates: shift-click its tab, click the first crate")
      P.open("plan")
      local view = P.view()
      P.shiftClick(view.tradeTabs.crates)
      local dp = sniperPage(P)
      local crate = rowOf(P, dp.cr.list, function() return true end)
      if not P.expect(crate ~= nil, "Crates lists a crate to click") then return end
      P.shiftClick(crate)
      P.expect((P.PG.chat[#P.PG.chat] or ""):find("to \"(FAL) Crates\"", 1, true), "the Shift-click on a crate says what it did in chat")

      P.step("Crafts")
      P.click(view.tradeTabs.crafts)
      checkBar("Crafts after Crates")

      P.step("Sniper")
      P.click(view.tradeTabs.snipe)
      checkBar("Sniper after Crafts")
      P.expect(helpSeen == 2, "the (?) showed on both tools")
    end,
  },
  {
    name = "goblinomics-sniper-buy",
    title = "A player scans the AH, starts a quote, and must approve the higher price before paying",
    covers = { "fal-293-buy-safety" },
    features = { "Goblinomics tools", "Selling" },
    boot = { pro = true },
    run = function(P)
      local A, Sn = P.A, P.A.Sniper
      local function noPayment(mark, why)
        P.eq(P.calls("ConfirmCommoditiesPurchase", mark + 1), 0, why)
        P.eq(P.calls("PlaceBid", mark + 1), 0, why)
      end
      -- Since FAL-486 the scan's summary and the last message (a refusal, a quote) are the status lines of the (?)
      local function status(want, why)
        local tip = oneLine(P.hover("(?)") or "")
        P.expect(tip:find(want), why, tip)
        P.unhover()
      end

      P.step("scan a listing from My list")
      local start = P.mark()
      P.ah(true)
      local panel = A.UI.AHPanelFrame()
      for _, tab in ipairs(panel.tabs) do if tab.key == "snipe" then P.click(tab); break end end
      P.see("No deals yet")
      P.click(panel.scanBtn)
      P.wait(1)
      P.eq(Sn.Status().scanned, 1, "one press searches exactly one item")
      P.look("AH Sniper results", { panel })
      P.click(panel.open)
      P.open("snipe")
      status("1 of %d+ items searched", "the (?) counts the item the scan searched")
      local dp = sniperPage(P)
      local row = rowOf(P, dp.rlist, function(h) return h.rank == 1 and h.commodity end)
      if not P.expect(row ~= nil, "the scan ranked a commodity listing first") then return end
      local scannedUnit = row.data.unitPrice
      local buy = { text = "Buy", within = row }
      local button = P.find(buy)
      P.look("sniper listings", { P.window() })
      noPayment(start, "scanning and opening results do not pay")
      P.eq(P.calls("StartCommoditiesPurchase", start + 1), 0, "scanning does not even request a purchase quote")
      if not P.expect(button ~= nil, "the scan shows a Buy button") then return end

      P.step("refuse a buy that exceeds the per-purchase cap")
      -- Fixture: the player's previously saved max, as if they set it in Settings > Prices and deals > Sniper.
      local st = A.DB.Get().settings
      P.game("load a saved 1 copper purchase cap", function() st.sniperSpendCap = 1 end)
      P.click(button.f)
      status("Not bought:", "the (?) says the cap refused the buy")
      P.eq(P.calls("StartCommoditiesPurchase", start + 1), 0, "the cap blocks the quote request")
      noPayment(start, "a refused Buy does not pay")
      P.game("load saved settings without a cap", function() st.sniperSpendCap = nil end)

      P.step("press Buy to ask the server for a quote")
      P.eq(Sn.AskMode(), "rise", "the default is to ask when the price went up")
      local popups = catchPopups(P)
      P.click(buy)
      P.eq(P.calls("StartCommoditiesPurchase", start + 1), 1, "Buy requests exactly one quote")
      status("Price quoted:", "the (?) says the server quoted a price")
      local quote = Sn.Pending()
      if not P.expect(quote and quote.status == "confirm", "Buy quotes the commodity and offers Confirm") then popups.restore(); return end
      P.eq(P.Guard.calls[start + 1].press, true, "the quote needed a player press")
      P.wait(1)
      noPayment(start, "waiting for the quote does not pay")

      P.step("read the price, click Confirm, and stop before paying")
      local unit = scannedUnit + 1
      P.event("COMMODITY_PRICE_UPDATED", unit, unit * quote.qty)
      P.wait(1)
      quote = Sn.Pending()
      noPayment(start, "an auctioneer quote and timer do not pay")
      if quote.status == "confirm" then
        local confirm = { pattern = "^Confirm ", within = dp.rlist.frame }
        P.expect(P.has(confirm), "the listing offers Confirm at the quoted price")
        P.click(confirm)
        noPayment(start, "Confirm at a higher price opens the Buy dialog without paying")
      end
      local dialog = popups.last
      if P.expect(dialog and dialog.which == "FAL_SNIPER_BUY", "the new price has its own Buy dialog") then
        P.expect(dialog.text:find("The scan showed", 1, true), "the dialog discloses the price from the scan")
        P.expect(dialog.text:find(A.Util.Coins(unit * quote.qty, true), 1, true), "the dialog shows the new total")
        P.wait(1)
        noPayment(start, "leaving the Buy dialog untouched does not pay")
        local before = P.mark()
        popups.press("accept", "accept the new quoted price")
        P.eq(P.calls("ConfirmCommoditiesPurchase", before + 1), 1, "the dialog's Buy pays once")
        local paid = P.Guard.calls[before + 1]
        P.expect(paid and paid.press and paid.name == "ConfirmCommoditiesPurchase", "the paying call belongs to the dialog's Buy press")
        P.wait(1)
        P.eq(P.calls("ConfirmCommoditiesPurchase", start + 1), 1, "there is no extra payment after the server answers")
        P.eq(Sn.Pending(), nil, "the completed purchase no longer shows a confirm")
        P.look("after buying", { P.window() })
      end
      popups.restore()
      for i = start + 1, P.mark() do
        local call = P.Guard.calls[i]
        P.expect(call.press, "guard found an unpressed call to " .. call.name)
      end
    end,
  },
  {
    name = "goblinomics-crafts",
    title = "A crafter reads recipe profits and material prices, then opens Targets and Can learn",
    covers = { "fal-257-crafts-memo", "fal-313-drop-mastercraft" },
    features = { "Goblinomics tools" },
    boot = { pro = true },
    run = function(P)
      local A = P.A
      P.step("Craft rankings and detail")
      -- Keep the memo's ten-second bucket steady while measuring just the clicks, not a timed refresh.
      local realTime, now = time, time()
      time = function() return now end
      P.open("crafts")
      local dp = sniperPage(P)
      craftsRankedByProfit(P, dp, "Crafts")
      P.see("MATERIALS")
      P.look("craft rankings")
      local craft = rowOf(P, dp.clist, function(r) return r.itemID == 4374 end) -- Coarse Dynamite
        or rowOf(P, dp.clist, function(r) return r.recipe ~= nil end)
      if not P.expect(craft ~= nil, "known recipes have clickable rows") then time = realTime; return end
      local name, profit = craft.data.itemName, craft.data.profit
      local priceRows, rows = A.Crafting.Rows, 0
      A.Crafting.Rows = function(...) rows = rows + 1; return priceRows(...) end
      P.click(craft)
      P.see("AH CUT 5%")
      P.see("PRICE FROM")
      P.see(name)
      P.see("Auctionator")
      P.eq(dp.craftDetail.bd and dp.craftDetail.bd.profit, profit, "the detail agrees with the profit on the list")
      P.look("craft detail")
      P.click("< Crafts")
      craftsRankedByProfit(P, dp, "Back from the detail")
      P.expect(dp.clist.frame:IsVisible(), "Back shows the recipe list")
      P.eq(rows, 0, "opening and closing detail does not reprice every recipe")
      A.Crafting.Rows, time = priceRows, realTime

      P.step("Targets and Can learn")
      P.click(dp.targetsButton)
      P.see("All targets")
      P.see("(FAL) Targets")
      P.look("targets")
      P.click(dp.learnButton)
      canLearnListed(P, "Can learn")
      P.see("PAYS BACK")
      P.look("can learn")
      P.click(dp.learnButton)
      P.expect(dp.clist.frame:IsVisible(), "closing Can learn restores the craft list")

      P.step("only the profession-window command remains")
      P.slash("/fal craft probe")
      local chat = P.PG.chat[#P.PG.chat] or ""
      P.expect(chat:find("recipes cached", 1, true) and chat:find("/fal craft scan", 1, true),
        "the old probe falls back to showing the supported profession window command")
      P.open("settings")
      P.type(P.view().pages.settings.search.edit, "Use Mastercraft data")
      P.see("No setting matches.")
    end,
  },
  {
    name = "goblinomics-recipe-sources",
    title = "A player turns off Recipe sources, reloads, and turns it back on when they want Can learn",
    covers = { "fal-279-recipe-data-lazy" },
    features = { "Goblinomics tools", "Setup, profiles and settings" },
    boot = { pro = true },
    phases = {
      function(P)
        P.step("turn off Recipe sources")
        P.open("settings")
        local page = P.view().pages.settings
        P.settingsCard("crafting", "recipes")
        P.click(page.cards.recipes.switch)
        P.eq(P.A.Modules.On("recipes"), false, "the Recipe sources switch is off")
        P.open("crafts")
        P.expect(not P.has("Can learn"), "the module switch hides Can learn")
      end,
      function(P)
        P.step("log in with the recipe module off")
        local A = P.A
        P.eq(A.Modules.On("recipes"), false, "the switch stays off after login")
        P.eq(A.RecipeData, nil, "no recipe source table was built during login")
        P.open("crafts")
        craftsRankedByProfit(P, sniperPage(P), "Crafts with Recipe sources off")
        P.expect(not P.has("Can learn"), "regular Crafts works but Can learn is not shown")
        P.eq(A.RecipeData, nil, "visiting Crafts with Recipe sources off still does not allocate the table")
        P.step("turn on Recipe sources and open Can learn")
        P.open("settings")
        local page = P.view().pages.settings
        P.settingsCard("crafting", "recipes")
        P.click(page.cards.recipes.switch)
        P.eq(A.Modules.On("recipes"), true, "Recipe sources is back on")
        P.open("crafts")
        P.click("Can learn")
        canLearnListed(P, "Can learn after enabling Recipe sources")
        P.expect(A.RecipeData and next(A.RecipeData.recipes), "the recipe source table is built when needed")
        P.look("can learn after enabling Recipe sources")
      end,
    },
  },
  {
    name = "goblinomics-disenchant-helper",
    title = "An enchanter opens the Bags helper, casts once per click, and cannot cast in combat",
    covers = { "fal-291-de-helper" },
    features = { "Goblinomics tools", "Selling" },
    boot = { pro = true },
    run = function(P)
      local A, PG = P.A, P.PG
      P.step("open the helper from Bags")
      P.open("bags")
      P.wait(1)
      P.look("Bags")
      P.click({ pattern = "^Disenchant %(%d+%)$" })
      local helper, btn = A.UI.DisenchantFrame(), A.UI.DisenchantButton()
      P.expect(helper and helper:IsVisible(), "the Bags button opens the helper")
      P.see("Disenchant next")
      P.see("disenchanted this session")
      P.see("Faction AH")
      P.see("Blackwater")
      P.look("Disenchant helper", { helper })
      local target = A.UI.DisenchantTarget()
      if not P.expect(target and btn, "the helper queues a bag item") then return end
      P.expect(not target.bound, "the helper skips bound gear by default")
      P.eq(btn:GetAttribute("type"), "spell", "the click is a spell, not a macro")
      P.eq(btn:GetAttribute("target-slot"), target.slot, "the helper is armed for the shown item")

      P.step("one click disenchants one item")
      local before = #PG.secureClicks
      P.wait(1)
      P.eq(#PG.secureClicks, before, "waiting does not cast anything")
      P.click(btn)
      P.eq(#PG.secureClicks, before + 1, "one press yields one secure cast")
      P.wait(1)
      P.eq(#PG.secureClicks, before + 1, "the helper does not repeat the cast")

      P.step("nothing is cast in combat")
      -- The combat event is delivered before secure lockdown, as on the client.
      P.event("PLAYER_REGEN_DISABLED")
      P.combat(true)
      P.see("In combat")
      P.click(btn)
      P.eq(#PG.secureClicks, before + 1, "the button cannot cast while in combat")
      P.combat(false)
      P.expect(btn:GetAttribute("type") == "spell", "the helper rearms after combat")
      P.look("Disenchant helper after combat", { helper })

      P.step("the finished cast increments the session count")
      -- The mock records the secure click but does not run a spell simulation. Deliver the client's cast/loot
      -- events, then remove just the cast's bag slot as the game would.
      local count = A.DEHelper.SessionCount(A.DB.Get())
      P.event("UNIT_SPELLCAST_SENT", "player", target.link, "Cast-Release", 13262)
      P.event("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-Release", 13262)
      local bagInfo = C_Container.GetContainerItemInfo
      local loot = PG.data.linkOf(PG.data.byId[16204]) -- Illusion Dust
      P.game("the disenchanted item becomes its loot", function()
        C_Container.GetContainerItemInfo = function(bag, slot)
          if bag ~= target.bag or slot ~= target.slot then return bagInfo(bag, slot) end
        end
        GetNumLootItems = function() return 1 end
        GetLootSlotLink = function() return loot end
        GetLootSlotInfo = function() return nil, "Illusion Dust", 2 end
      end)
      P.event("LOOT_OPENED", true)
      P.event("BAG_UPDATE_DELAYED")
      P.see((count + 1) .. " disenchanted this session")
      local nextTarget = A.UI.DisenchantTarget()
      P.expect(not nextTarget or nextTarget.bag ~= target.bag or nextTarget.slot ~= target.slot,
        "the consumed bag slot is no longer the next item")
      P.eq(#PG.secureClicks, before + 1, "processing materials does not cast again")
      P.look("after disenchanting", { helper })
    end,
  },
  {
    name = "goblinomics-vendor-crates",
    title = "A trader compares disenchant and vendor deals and checks crate fills and writs",
    features = { "Goblinomics tools" },
    boot = { pro = true },
    run = function(P)
      -- Since FAL-486 what a tool is sits in the (?) tooltip, not in a line of the toolbar.
      local function help(pattern, why)
        local tip = oneLine(P.hover("(?)") or "")
        P.expect(tip:find(pattern), why, tip)
        P.unhover()
      end
      P.step("disenchant deal listings")
      P.open("de")
      P.wait(3) -- the walk over Auctionator's prices runs over a few frames
      help("Gear worth more disenchanted at the .- %d+ deals%.", "the (?) says Disenchant lists gear that makes money disenchanted")
      P.see("DE VALUE")
      P.see("measured")
      P.look("Disenchant deals")
      local dp = sniperPage(P)
      local de = rowOf(P, dp.de.list, function(r) return r.profit > 0 end)
      if P.expect(de ~= nil, "a profitable disenchant is listed") then
        local tip = P.hover(de)
        P.expect(tip and tip:find("Shift-click", 1, true) and tip:find("Auctionator List", 1, true), "the deal explains what a Shift-click does")
        P.unhover()
      end
      P.step("vendor deals and craft for vendor")
      P.open("vendor")
      help("Items the AH sells under the vendor price, seen within a day%.", "the (?) says Vendor lists items under the vendor price")
      P.see("under vendor")
      P.look("Vendor deals")
      P.click("Craft for vendor")
      P.expect(not dp.vd.list.frame:IsVisible(), "Craft for vendor replaces the under-vendor list")
      P.look("Craft for vendor")
      P.click("Under the vendor price")
      help("Items the AH sells under the vendor price, seen within a day%.", "the (?) says Vendor lists items under the vendor price again")
      P.step("crate fills and writs")
      P.open("crates")
      help("Cheapest fill per crate, by gold per Favor%. %d+ of %d+ priced%.", "the (?) says how many crates are priced")
      P.see("CHEAPEST FILL")
      P.see("PER FAVOR")
      P.look("Crates")
      P.click("Writs")
      P.expect(dp.cr:Writs(), "the Writs chip shows writs instead of crates")
      P.notSee("CHEAPEST FILL")
      P.look("Writs")
    end,
  },
  {
    name = "goblinomics-de-count",
    title = "The Disenchant help counts every deal, also when the list keeps only its first rows",
    covers = { "fal-320-de-count" },
    features = { "Goblinomics tools" },
    boot = { pro = true },
    run = function(P)
      local A = P.A
      local DD = A.DEDeals
      local function footer() local t = oneLine(P.text()); return tonumber(t:match("(%d+) of %d+ shown") or t:match("(%d+) shown")) end
      local function helpCount() -- the (?) help counts every deal
        local tip = P.hover("(?)")
        P.unhover()
        return tonumber(oneLine(tip or ""):match("(%d+) deals"))
      end
      local function shown(list)
        local n = 0
        for _, c in ipairs(P.all({ kind = "Button", within = list.frame })) do if c.f.data and c.f.data.itemID then n = n + 1 end end
        return n
      end

      P.step("read the footer with every deal listed")
      P.open("de")
      P.wait(3)
      local dp = sniperPage(P)
      local all = helpCount()
      if not P.expect(all, "the Disenchant help reads \"N deals\"") then return end
      P.eq(#dp.de.rows, all, "the list keeps a row for every deal")
      P.eq(footer(), all, "the footer counts the rows listed")
      local limit = 10
      P.expect(all > limit, "the list holds more deals than the limit this journey sets (" .. all .. ")")
      P.look("Disenchant deals, all listed")

      P.step("the list keeps only its first rows, past the limit")
      P.game("the list keeps only the first " .. limit .. " deals", function()
        DD.LIMIT = limit
        DD.ResetCache()
        A.Data.Changed()
      end)
      P.open("crafts")
      P.open("de")
      P.wait(1)
      P.eq(shown(dp.de.list), limit, "the list now shows only " .. limit .. " rows")
      P.eq(footer(), limit, "the footer counts the " .. limit .. " rows kept, of all the deals")
      P.see("of " .. all .. " shown", "the footer says how many deals exist")
      P.eq(helpCount(), all, "the help still counts every deal, not the " .. limit .. " rows")
      P.look("Disenchant deals, past the limit")
    end,
  },
  {
    name = "goblinomics-de-deals-money",
    title = "Disenchant lists only gear that makes money; an old listing or a thin material is counted, not listed",
    covers = { "fal-344-de-deals" },
    features = { "Goblinomics tools" },
    boot = { pro = true },
    run = function(P)
      -- Raider Shortsword: a disenchant deal on the generated market, priced by its item id; Lesser Astral Essence is one of its materials
      local SWORD, ESSENCE, GREATER = 15210, 10998, 11082
      local function rows() return sniperPage(P).de.rows end
      local function rowFor(id) for _, r in ipairs(rows()) do if r.itemID == id then return r end end end
      local function header() return tonumber(oneLine(P.text()):match("(%d+) shown")) end
      local function lookAgain()
        auctionatorScanned(P)
        P.wait(65) -- the add-on reads Auctionator's prices again after a minute
        P.open("crafts")
        P.open("de")
        P.wait(3)
      end

      P.step("the Disenchant list holds only deals")
      P.open("de")
      P.wait(3) -- the walk over Auctionator's prices runs over a few frames
      local n = header()
      if not P.expect(n and n > 0, "the footer counts the deals (\"N shown\")") then return end
      P.eq(#rows(), n, "the list holds a row for each deal the footer counts")
      for _, r in ipairs(rows()) do
        P.expect(r.profit > 0, "a listed gear makes money: " .. tostring(r.itemName) .. " " .. tostring(r.profit))
      end
      P.notSee("profitable", "every listed gear makes money: the footer has no profitable part")
      local fresh = P.hover("(?)")
      P.expect(fresh and not fresh:find("no data", 1, true), "every listing is fresh and every material trusted: the (?) counts nothing", fresh)
      P.unhover()
      local sword = rowFor(SWORD)
      if not P.expect(sword, "Raider Shortsword is a deal") then return end
      P.look("disenchant deals")

      P.step("a row's materials are priced at what they sell for within a day")
      local tip = P.hover(rowOf(P, sniperPage(P).de.list, function(r) return r.itemID == SWORD end))
      P.expect(tip and tip:find("Value = material price x sell chance in a day - deposit lost", 1, true), "the tooltip says how the materials are priced", tip)
      P.expect(tip and tip:find("%d+%% sell"), "each material shows its chance to sell", tip)
      P.unhover()

      P.step("Auctionator last saw the Raider Shortsword two days ago")
      auctionatorLastSaw(P, SWORD, 2)
      lookAgain()
      P.expect(not rowFor(SWORD), "an auction lasts a day at most: the old listing is gone from the list")
      P.eq(header(), n - 1, "the footer counts one deal fewer")
      local help = P.hover("(?)")
      P.expect(help and help:find("1 no data: 1 old", 1, true), "the (?) counts the old listing", help)
      P.unhover()
      P.look("disenchant with an old listing")

      P.step("the listing is fresh again, but Lesser Astral Essence has only two days of prices")
      auctionatorLastSaw(P, SWORD, nil)
      auctionatorPrices(P, ESSENCE, { lows = { 1900, 1880 }, listed = { 40, 38 } })
      -- an essence counts as the better of its two sizes, a lesser as a third of a greater (FAL-560, #524): the greater's
      -- price is thin too, else the lesser would be sold as a third of a trusted greater and the sword would pay again
      auctionatorPrices(P, GREATER, { lows = { 5700, 5640 }, listed = { 14, 13 } })
      lookAgain()
      P.expect(not rowFor(SWORD), "the sword pays only on the essence, whose price is too thin to trust: not listed")
      help = oneLine(P.hover("(?)") or "")
      local thin = tonumber(help:match("(%d+) shaky"))
      P.expect(thin and thin >= 1, "the (?) counts gear that pays only on a thin material", help)
      P.expect(help:find(" 0 old", 1, true), "no listing is old any more", help)
      P.unhover()
      for _, r in ipairs(rows()) do
        P.expect(r.profit > 0, "a listed gear still makes money: " .. tostring(r.itemName))
      end
      P.look("disenchant with a thin material")
    end,
  },
  {
    name = "goblinomics-vendor-deals-money",
    title = "Vendor lists only items under the vendor price; an old listing is counted, and gear to use then vendor waits for its setting",
    covers = { "fal-344-vendor-deals" },
    features = { "Goblinomics tools", "Setup, profiles and settings" },
    boot = { pro = true },
    run = function(P)
      local SWORD = 15210 -- Raider Shortsword, listed under its vendor price on the generated market
      local function rows() return sniperPage(P).vd.rows end
      local function rowFor(id) for _, r in ipairs(rows()) do if r.itemID == id then return r end end end
      local function header() return tonumber(oneLine(P.text()):match("(%d+) shown")) end
      local function useRows()
        local out = {}
        for _, r in ipairs(rows()) do if r.kind ~= "under" then out[#out + 1] = r end end
        return out
      end
      local function setGear()
        P.open("settings")
        local page = P.view().pages.settings
        P.type(page.search.edit, "List gear to use then vendor")
        P.click({ pattern = "List gear to use then vendor", within = page.hits })
        P.click("List gear to use then vendor")
        P.open("vendor")
        P.wait(3)
      end

      P.step("Vendor lists only what you can buy under a vendor's price")
      P.open("vendor")
      P.wait(3)
      local n = header()
      if not P.expect(n and n > 0, "the footer counts the deals (\"N shown\")") then return end
      P.eq(#rows(), n, "the list holds a row for each deal")
      for _, r in ipairs(rows()) do
        P.expect(r.kind == "under" and r.profit > 0, "a listed item makes money at a vendor: " .. tostring(r.itemName) .. " " .. tostring(r.profit))
      end
      P.notSee("use, then vendor", "gear that loses money is off by default")
      if not P.expect(rowFor(SWORD), "Raider Shortsword is under its vendor price") then return end
      P.look("vendor deals")

      P.step("Auctionator last saw the Raider Shortsword two days ago")
      auctionatorLastSaw(P, SWORD, 2)
      auctionatorScanned(P)
      P.wait(65)
      P.open("crafts")
      P.open("vendor")
      P.wait(3)
      P.expect(not rowFor(SWORD), "an auction lasts a day at most: the old listing is gone")
      P.eq(header(), n - 1, "the footer counts one deal fewer")
      local tip = P.hover("(?)")
      P.expect(tip and tip:find("1 need a scan", 1, true), "the (?) counts the old listing", tip)
      P.unhover()
      P.look("vendor with an old listing")

      P.step("the player turns on gear to use, then vendor")
      setGear()
      local use = useRows()
      P.expect(#use > 0, "gear to use then vendor is listed with its setting on")
      for _, r in ipairs(use) do
        P.expect(r.profit <= 0, "a use-then-vendor row shows its loss: " .. tostring(r.itemName) .. " " .. tostring(r.profit))
      end
      P.see("use, then vendor")
      P.eq(header(), n - 1 + #use, "the footer counts them with the deals")
      P.see((n - 1) .. " profitable", "the footer counts the deals apart from the gear")
      P.look("vendor with gear to use")

      P.step("and turns it off again")
      setGear()
      P.eq(#useRows(), 0, "the setting off hides the losing rows again")
      P.notSee("use, then vendor")
    end,
  },
  {
    name = "goblinomics-crafts-money",
    title = "Crafts lists only recipes that make money, and counts a craft whose product price is too thin to trust",
    covers = { "fal-344-crafts" },
    features = { "Goblinomics tools" },
    boot = { pro = true },
    run = function(P)
      local GRENADE, DAYS = 4390, 14 -- Iron Grenade: the generated character knows it, and it loses money at today's prices
      local function rows() return sniperPage(P).rows or {} end
      local function rowFor(id) for _, r in ipairs(rows()) do if r.itemID == id then return r end end end
      local function lookAgain()
        auctionatorScanned(P)
        P.wait(65)
        P.open("market")
        P.open("crafts")
      end

      P.step("Crafts lists only recipes that make money")
      P.open("crafts")
      local n = tonumber(oneLine(P.text()):match("(%d+) shown"))
      if not P.expect(n and n > 0, "the footer counts the recipes (\"N shown\")") then return end
      P.eq(#rows(), n, "the list holds a row for each recipe the footer counts")
      for _, r in ipairs(rows()) do
        P.expect((r.profit or 0) > 0, "a listed recipe makes money: " .. tostring(r.itemName) .. " " .. tostring(r.profit))
      end
      P.expect(not rowFor(GRENADE), "Iron Grenade loses money: not listed")
      local clear = P.hover("(?)")
      P.expect(clear and not clear:find("need a scan", 1, true), "nothing is left to count", clear)
      P.unhover()
      P.look("crafts that make money")

      P.step("Iron Grenade sells for 9g today, but Auctionator has two days of its prices")
      auctionatorPrices(P, GRENADE, { recorded = true, lows = { 90000, 91000 }, listed = { 100, 98 } })
      lookAgain()
      P.expect(not rowFor(GRENADE), "a product price too thin to trust is not listed")
      local thinTip = P.hover("(?)")
      P.expect(thinTip and thinTip:find("1 need a scan", 1, true), "the (?) counts the craft that would pay at today's price", thinTip)
      P.unhover()
      P.look("crafts with a thin product")

      P.step("two weeks of steady prices: Iron Grenade is a craft")
      auctionatorPrices(P, GRENADE, { recorded = true, lows = steadyLows(90000, DAYS), listed = listedFalling(100, 4, DAYS) })
      lookAgain()
      local g = rowFor(GRENADE)
      P.expect(g and g.profit > 0, "with trusted prices Iron Grenade is listed with its profit")
      local done = P.hover("(?)")
      P.expect(done and not done:find("need a scan", 1, true), "nothing is left to count", done)
      P.unhover()
      P.look("crafts with a trusted product")
    end,
  },
  {
    name = "goblinomics-deal-clicks",
    title = "A Shift-click on a Disenchant or Vendor row puts that item on its Auctionator shopping list with the AH shut, and searches it on Auctionator's Shopping tab with the AH open; a plain click peeks at it",
    covers = { "fal-320-deal-clicks", "fal-612-shift-search" },
    features = { "Goblinomics tools" },
    boot = { pro = true },
    run = function(P)
      local A = P.A
      local api = Auctionator.API.v1
      -- the server's side of the shopping lists: every list write, whether a press made it, the AH searches and
      -- Auctionator's exact Shopping searches
      local writes, searches, exact = {}, 0, {}
      -- Auctionator's list writes to one list (the add-on also keeps its "(FAL) Targets" list up to date by itself)
      local function writesTo(name)
        local n = 0
        for _, w in ipairs(writes) do if w.name == name then n = n + 1 end end
        return n
      end
      P.game("Auctionator and the AH record what the add-on asks of them", function()
        local create = api.CreateShoppingList
        api.CreateShoppingList = function(caller, name, strings)
          writes[#writes + 1] = { name = name, press = P.Guard.depth > 0, n = #strings }
          return create(caller, name, strings)
        end
        local send = C_AuctionHouse.SendSearchQuery
        C_AuctionHouse.SendSearchQuery = function(...) searches = searches + 1; return send(...) end
        local multi = api.MultiSearchExact
        api.MultiSearchExact = function(caller, names)
          exact[#exact + 1] = names
          if multi then return multi(caller, names) end
        end
      end)
      local function listItems(name)
        local ok, items = pcall(api.GetShoppingListItems, nil, name)
        return ok and items or nil
      end
      local function rowFor(list, pred) return rowOf(P, list, function(d) return d.name and pred(d) end) end
      -- the entry for the item among the list's strings: its name, with the value it is bought up to
      local function hasEntry(items, name, max)
        for _, e in ipairs(items or {}) do
          if e:find('"' .. name .. '"', 1, true) and e:find(";" .. max .. ";", 1, true) then return true end
        end
        return false
      end
      local dp

      -- one tool at a time. AH shut: nothing is on the list before the click, the click adds the clicked row, the page
      -- stays. AH open (FAL-612, #581): the row offers an AH search instead, and the click searches the item on
      -- Auctionator's Shopping tab and leaves the list alone.
      local function clickRow(label, key, listName, lst, pickRow, maxOf, ahOpen)
        P.step(label .. (ahOpen and " with the AH open" or " with the AH shut"))
        P.open(key)
        P.wait(3) -- the walk over Auctionator's prices runs over a few frames
        dp = sniperPage(P)
        local row = pickRow()
        if not P.expect(row ~= nil, label .. " lists a deal to click") then return end
        local d = row.data
        local before = listItems(listName)
        local nWrites, nSearch, nExact = writesTo(listName), searches, #exact
        local tip = P.hover(row)
        P.wait(1)
        if ahOpen then
          P.expect(tip and tip:find("search the AH", 1, true), "the row says a Shift-click searches the AH", tip)
          P.expect(tip and not tip:find(listName, 1, true), "the row no longer offers the \"" .. listName .. "\" list", tip)
        else
          P.expect(tip and tip:find("Auctionator List", 1, true) and tip:find(listName, 1, true), "the row says a click goes on the \"" .. listName .. "\" list", tip)
          P.expect(tip and not tip:find("search the AH", 1, true), "the row no longer offers an AH search", tip)
        end
        P.unhover()
        P.eq(writesTo(listName), nWrites, "looking at the row writes no shopping list")
        P.eq(#(before or {}), #(listItems(listName) or {}), "the list is unchanged before the click")
        local entries = #(before or {})
        P.shiftClick(row)
        if ahOpen then
          P.eq(#exact, nExact + 1, "the click makes one Auctionator Shopping search")
          P.eq(exact[#exact] and exact[#exact][1], d.itemName, "the search is for the clicked item")
          P.eq(writesTo(listName), nWrites, "the click writes no shopping list")
          P.eq(#(listItems(listName) or {}), entries, "the list is unchanged")
          P.expect(lst.frame:IsVisible() and A.DB.Get().settings.goldTab == key, "the page stays on " .. label)
          return d
        end
        P.eq(writesTo(listName), nWrites + 1, "the click writes the shopping list once")
        local last
        for _, w in ipairs(writes) do if w.name == listName then last = w end end
        P.expect(last and last.press, "the write to \"" .. listName .. "\" is the player's click")
        local items = listItems(listName)
        P.expect(items ~= nil, "Auctionator now has the list \"" .. listName .. "\"")
        P.eq(#(items or {}), entries + 1, "the list gained exactly one item")
        P.expect(hasEntry(items, d.name, maxOf(d)), "the list holds " .. tostring(d.name) .. ", bought up to " .. tostring(maxOf(d)))
        P.expect((P.PG.chat[#P.PG.chat] or ""):find("Added " .. d.itemName .. " to \"" .. listName .. "\"", 1, true), "chat tells the player what it added")
        P.eq(searches, nSearch, "the click starts no AH search")
        P.eq(#exact, nExact, "the click starts no Auctionator search")
        P.expect(lst.frame:IsVisible() and A.DB.Get().settings.goldTab == key, "the page stays on " .. label)
        P.look(label .. " after the click")
        return d
      end

      for _, ahOpen in ipairs({ false, true }) do
        if ahOpen then P.step("open the Auction House"); P.ah(true) end
        -- Disenchant: the best deal; with the AH open, another row
        local skip = ahOpen and 1 or 0
        clickRow("Disenchant", "de", "(FAL) Disenchant", sniperPage(P).de, function()
          local n = 0
          return rowFor(sniperPage(P).de.list, function(d)
            if d.de and d.profit > 0 then n = n + 1; return n == skip + 1 end
          end)
        end, function(d) return d.de end, ahOpen)
        -- Vendor: an item under the vendor price; with the AH open, another row (gear to use then vendor loses money and
        -- is off by default)
        clickRow("Vendor", "vendor", "(FAL) Vendor", sniperPage(P).vd, function()
          local n = 0
          return rowFor(sniperPage(P).vd.list, function(d)
            if d.kind == "under" then n = n + 1; return n == skip + 1 end
          end)
        end, function(d) return d.vendor end, ahOpen)
      end

      P.step("a second click on the same row does not duplicate it")
      P.ah(false)
      P.open("vendor")
      P.wait(3)
      local list = listItems("(FAL) Vendor")
      local n = #list
      P.shiftClick(rowFor(sniperPage(P).vd.list, function(d) return d.kind == "under" end))
      P.eq(#(listItems("(FAL) Vendor")), n, "the same item is not added twice")
      P.expect(listItems("(FAL) Disenchant") ~= nil, "the Disenchant list is still there")
    end,
  },
  {
    name = "goblinomics-deal-shift-click",
    title = "Shift-click on a Disenchant, Vendor or Writs row does not open Market",
    covers = { "fal-335-shift-click", "fal-355-356-cuts" },
    features = { "Goblinomics tools" },
    boot = { pro = true },
    run = function(P)
      -- One kind of row: Shift-click no longer opens the item in Market (the item peek's Open in Market does).
      -- label: what the player calls it; open(): gets to the list; pick(): the row to click
      local function rowClicks(label, open, pick)
        P.step(label .. ": Shift-click does not open Market")
        open()
        P.wait(3) -- Disenchant and Vendor walk Auctionator's prices over a few frames
        local row = pick()
        if not P.expect(row ~= nil, label .. " lists a row to click") then return end
        P.shiftClick(row)
        P.expect(P.view().page ~= "market", "Shift-click on a " .. label .. " row does not open the Market page")
        local peek = P.window().peek
        if peek and peek.frame:IsVisible() then P.click(peek.closeButton) end
      end

      rowClicks("Disenchant", function() P.open("de") end, function()
        return rowOf(P, sniperPage(P).de.list, function(d) return d.de and d.profit > 0 and d.itemID and d.name end)
      end)
      rowClicks("Vendor", function() P.open("vendor") end, function()
        return rowOf(P, sniperPage(P).vd.list, function(d) return d.kind == "under" and d.itemID and d.name end)
      end)
      rowClicks("Craft for vendor", function()
        P.open("vendor")
        P.click("Craft for vendor")
      end, function()
        return rowOf(P, sniperPage(P).vd.craftList, function(d) return d.itemID and d.itemName end)
      end)
      rowClicks("Writs", function()
        P.open("crates")
        P.click("Writs")
        -- the client knows a writ's item by name once it has loaded it
        P.game("the client has loaded the writs' items", function()
          local D = P.PG.data
          for _, r in ipairs(sniperPage(P).cr.writRows or {}) do
            if r.itemID and not D.byId[r.itemID] then
              D.byId[r.itemID] = { id = r.itemID, name = r.itemName, quality = 1, ilvl = 10, classID = 4, subClassID = 0, vendor = 100 }
            end
          end
        end)
      end, function()
        return rowOf(P, sniperPage(P).cr.writList, function(d) return d.itemID and d.itemName end)
      end)
    end,
  },
  {
    name = "goblinomics-deal-refresh",
    title = "A trader sees Disenchant and Vendor give up on unreadable prices, then recover over several frames",
    covers = { "fal-265-walk-giveup", "fal-268-walk-frame" },
    features = { "Goblinomics tools" },
    boot = { pro = true },
    run = function(P)
      local A = P.A
      local realKeys, realLog, realClock = A.History.Keys, A.UI.LogOnce, debugprofilestop
      local st = A.DB.Get().settings
      local pending = "Looking through Auctionator's prices for deals..."
      for _, spec in ipairs({
        { key = "de", fail = 3, recover = "1s", help = "Gear worth more disenchanted at the .- %d+ deals%." },
        { key = "vendor", fail = 4, recover = "2s", help = "Items the AH sells under the vendor price, seen within a day%." },
      }) do
        P.step(spec.key .. ": a price read fails three times")
        local attempts, logged = 0, false
        P.game("Auctionator prices cannot be read", function()
          -- Use a new hard key so neither view can fall back to an older price snapshot.
          st.dealMinProfit = spec.fail
          A.History.Keys = function() attempts = attempts + 1; error("test price reader fault") end
          A.UI.LogOnce = function(key, message)
            if key == "deals-walk" and message:find("test price reader fault", 1, true) then logged = true
            else realLog(key, message) end
          end
        end)
        P.open(spec.key)
        P.wait(1)
        P.eq(attempts, 3, "the visible tool stops after three failed walks")
        P.expect(logged, "the failed walk is recorded")
        P.see("Couldn't read Auctionator's prices for deals.")
        P.notSee(pending, "the tool stops promising to finish")
        P.look("deal prices unavailable")
        P.wait(2)
        P.eq(attempts, 3, "time passing does not start an endless retry")

        P.step(spec.key .. ": a deal setting retries and fills the list")
        A.History.Keys, A.UI.LogOnce = realKeys, realLog
        P.open("settings")
        local page = P.view().pages.settings
        P.type(page.search.edit, "Min profit")
        for _, h in ipairs(page.hits.rows) do -- Crafts has a Min profit too: the deal limit is on the Sniper card
          if h:IsShown() and h.rec.section == "market" and h.rec.text == "Min profit" then P.click(h); break end
        end
        local field = page.keys.dealMinProfit.control.edit -- the hit opened the Sniper card
        P.settingsReach(field)
        P.type(field, spec.recover, { enter = true })
        local frameCount, lastFrame, ms = 0, nil, 0
        -- Give each unit of walk work a deterministic profiler cost: we assert yielding, not machine speed.
        debugprofilestop = function()
          local frame = GetTime()
          if lastFrame ~= frame then lastFrame = frame; frameCount = frameCount + 1 end
          ms = ms + 0.5
          return ms
        end
        local settle = P.SETTLE
        P.SETTLE = { 0 }
        P.open(spec.key)
        P.see(pending, "the first frame yields instead of doing the whole walk")
        P.SETTLE = settle
        P.wait(4)
        debugprofilestop = realClock
        P.expect(frameCount > 1, "finishing the deal walk takes more than one frame")
        -- since FAL-486 the (?) holds what the tool lists and the walk's status; the pending sentence is gone from it
        local tip = oneLine(P.hover("(?)") or "")
        P.expect(tip:find(spec.help), "the successful price walk updates the page", tip)
        P.expect(not tip:find(pending, 1, true), "the (?) stops promising to finish", tip)
        P.unhover()
        P.notSee(pending)
        P.look("deals after retry")
      end
    end,
  },
  {
    name = "goblinomics-profession-tool",
    title = "A skinner's knife stays in Keep; the same knife gets normal sell advice for a non-skinner",
    covers = { "fal-311-profession-tools" },
    features = { "Goblinomics tools", "Selling" },
    boot = { pro = true },
    run = function(P)
      local A, D = P.A, P.PG.data
      local id, skinning = 7005, true
      P.step("a skinner inspects their own tool")
      P.game("the skinner has a Skinning Knife in their backpack", function()
        local knife = { id = id, name = "Skinning Knife", quality = 1, ilvl = 4, classID = 2, subClassID = 14, vendor = 82 }
        D.byId[id] = knife
        local item = { itemID = id, stackCount = 1, hyperlink = D.linkOf(knife), quality = 1 }
        C_Container.GetContainerNumSlots = function(bag) return bag == 0 and 1 or 0 end
        C_Container.GetContainerItemInfo = function(bag, slot) if bag == 0 and slot == 1 then return item end end
        GetProfessions = function() if skinning then return 1 end end
        GetProfessionInfo = function() return "Skinning", nil, 225, 300, 0, 0, 393 end
      end)
      P.event("BAG_UPDATE_DELAYED")
      P.ah(true)
      local panel = A.UI.AHPanelFrame()
      for _, tab in ipairs(panel.tabs) do if tab.key == "bags" then P.click(tab); break end end
      P.wait(1)
      local function knifeRow()
        for _, row in ipairs(panel.bags.rows) do
          if row:IsVisible() and row.e and row.e.it and row.e.it.itemID == id then return row end
        end
      end
      P.see("Keep")
      P.see("Skinning Knife")
      P.notSee("Sell to a vendor", "the only bag item is not advised for sale")
      P.look("the skinner keeps the tool")
      local row = knifeRow()
      if P.expect(row ~= nil, "the tool appears in the Keep group") then
        local tip = P.hover(row)
        P.expect(tip and tip:find("Profession tool x1", 1, true) and tip:find("keep or ignore", 1, true) and not tip:find("Sell to a vendor", 1, true), "the tooltip says it is a profession tool the player keeps", tip)
        P.unhover()
      end

      P.step("a character without Skinning receives ordinary advice")
      P.game("the same knife is in a non-skinner's backpack", function() skinning = false end)
      P.event("SKILL_LINES_CHANGED")
      P.event("BAG_UPDATE_DELAYED")
      P.wait(1)
      P.see("Sell to a vendor")
      P.see("Skinning Knife")
      row = knifeRow()
      if P.expect(row ~= nil, "the knife now appears with ordinary vendor advice") then
        local tip = P.hover(row)
        P.expect(tip and not tip:find("Profession tool", 1, true), "the non-skinner's knife is not called a profession tool", tip)
        P.unhover()
      end
      P.look("the non-skinner can sell the tool")
    end,
  },
  {
    name = "goblinomics-de-info-line-and-helper",
    title = "Disenchant's bar at the smallest window and largest text: the toolbar has no info line and its (?) says the deals load, and the Disenchant helper button opens the helper",
    covers = { "fal-378-info-line", "fal-378-de-helper-button" },
    features = { "Goblinomics tools" },
    boot = { pro = true },
    run = function(P)
      local dp = sniperPage(P)
      P.step("open Disenchant at the smallest window and the largest text, before its first walk ends")
      P.size(840, 498)
      P.textSize("largest")
      P.open("de")
      P.expect(dp.info == nil, "the toolbar has no info line")
      P.look("Disenchant while it looks through the prices")
      local tip = oneLine(P.hover("(?)") or "")
      P.expect(tip:find("Looking through Auctionator's prices for deals...", 1, true), "the (?) says the deals are still loading", tip)
      P.unhover()

      P.step("the walk ends")
      P.wait(3)
      P.see("shown", "the footer counts the deals")
      P.look("Disenchant with its deals counted")

      P.step("open the Disenchant helper from the Disenchant bar")
      local UI = P.A.UI
      local btn = dp.deHelperButton
      if P.expect(btn:IsVisible(), "the Disenchant bar shows the Disenchant helper button") then
        P.see("Disenchant helper")
        P.click(btn)
        P.expect(UI.DisenchantFrame() and UI.DisenchantFrame():IsShown(), "the button opens the Disenchant helper")
        P.look("the Disenchant helper", { UI.DisenchantFrame() }) -- its own window, over the main one
        P.game("the player closes the Disenchant helper", function() UI.CloseDisenchant() end)
      end
      P.open("snipe")
      P.expect(not btn:IsVisible(), "the Disenchant helper button is Disenchant's only")
      P.textSize("normal")
      P.size(960, 588)
    end,
  },

  {
    name = "fal-421-sniper-filters",
    title = "A player narrows Sniper > Deals with Min profit and Max price, and finds them after a reload",
    covers = { "fal-421-sniper-filters", "fal-512-terms" },
    features = { "Goblinomics tools" },
    boot = { pro = true },
    phases = {
      function(P)
        local A = P.A
        local U = A.Util
        local st = A.DB.Get().settings
        sniperFilterDeals(P)
        P.open("snipe")
        P.wait(5) -- the Deals walk runs over a few frames
        local dp = P.view().pages.goldmaking
        P.step("Deals opens with Min profit and Max price on the toolbar")
        if not P.expect(dp.minProfitBox:IsVisible() and dp.maxPriceBox:IsVisible(), "both boxes show on Deals") then return end
        P.see("MIN PROFIT")
        P.see("MAX PRICE")
        P.notSee("Deals from Auctionator's prices. Scan on the AH panel.", "the description left the toolbar")
        P.look("sniper filters empty", { P.window() })
        local all = #dp.picks
        if not P.expect(all >= 2, "the world has Deals to narrow, got " .. all .. ": " .. tostring(dp.plist.empty:GetText())) then return end
        local prices, profits = {}, {}
        for i, r in ipairs(dp.picks) do prices[i], profits[i] = r.current, r.profit end
        table.sort(prices)
        table.sort(profits)
        local cap, floor = prices[math.floor(all / 2)], profits[math.floor(all / 2) + 1]

        P.step("Max price while typing: deals priced over it go")
        P.type(dp.maxPriceBox.edit, U.PlainMoney(cap))
        P.wait(2)
        P.eq(st.sniperMaxPrice, cap, "Max price is saved as typed")
        P.expect(#dp.picks > 0 and #dp.picks < all, "Max price hides the dearer deals: " .. #dp.picks .. " of " .. all)
        for _, r in ipairs(dp.picks) do P.expect(r.current <= cap, "a deal over Max price stayed: " .. tostring(r.itemName)) end
        P.see(A.L["Deals (%d)"]:format(#dp.picks))

        P.step("Max price 1c: the empty list names it")
        P.type(dp.maxPriceBox.edit, "1c", { enter = true })
        P.wait(2)
        P.eq(#dp.picks, 0, "no deal costs 1c or less")
        local empty = dp.plist.empty:GetText() or ""
        P.expect(empty:find(A.L["Current Max price: %s"]:format(U.CoinsShort(1)), 1, true) ~= nil, "the empty list names Max price: " .. empty)
        P.look("sniper max price empties the list", { P.window() })

        P.step("Min profit with Enter: deals making less go")
        P.type(dp.maxPriceBox.edit, "", { enter = true })
        P.wait(2)
        P.eq(#dp.picks, all, "an empty Max price brings every deal back")
        P.type(dp.minProfitBox.edit, U.PlainMoney(floor), { enter = true })
        P.wait(5) -- the walk at the new minimum runs over a few frames
        P.eq(st.sniperMinProfit, floor, "Min profit is saved as typed")
        P.expect(#dp.picks > 0 and #dp.picks < all, "Min profit hides the smaller deals: " .. #dp.picks .. " of " .. all)
        for _, r in ipairs(dp.picks) do P.expect(r.profit >= floor, "a deal under Min profit stayed: " .. tostring(r.itemName)) end
        P.type(dp.maxPriceBox.edit, U.PlainMoney(cap), { enter = true })
        P.wait(2)
        P.look("sniper filters set", { P.window() })

        P.step("My list has no boxes")
        P.click({ pattern = "^My list %(" })
        P.expect(not dp.minProfitBox:IsVisible() and not dp.maxPriceBox:IsVisible(), "My list hides Min profit and Max price")
        P.notSee("MAX PRICE")
        P.click({ pattern = "^Deals %(" })

        P.step("Deal limits says where it goes and opens Settings")
        local tip = P.hover("Deal limits")
        P.expect(tip and tip:find("Opens Settings > Prices and deals >", 1, true), "the button's tooltip names Settings", tip)
        P.unhover()
        P.click("Deal limits")
        P.eq(P.view().page, "settings", "Deal limits opens Settings")
        P.see("Min listed per day")
        P.notSee("Min profit per unit", "Min profit moved to the Sniper tab")
      end,
      function(P)
        local A = P.A
        local U = A.Util
        local st = A.DB.Get().settings
        sniperFilterDeals(P) -- the server still has them after the reload
        P.step("after a reload the boxes keep their amounts")
        P.open("snipe")
        P.wait(5)
        local dp = P.view().pages.goldmaking
        local minP, maxP = st.sniperMinProfit, st.sniperMaxPrice
        if not P.expect(minP and maxP, "Min profit and Max price survive the reload") then return end
        P.eq(dp.minProfitBox:GetText(), U.PlainMoney(minP), "the Min profit box shows the saved amount")
        P.eq(dp.maxPriceBox:GetText(), U.PlainMoney(maxP), "the Max price box shows the saved amount")
        for _, r in ipairs(dp.picks) do
          P.expect(r.current <= maxP and r.profit >= minP, "a deal outside the saved filters shows: " .. tostring(r.itemName))
        end

        P.step("clearing Max price shows the dearer deals again")
        local narrowed = #dp.picks
        P.type(dp.maxPriceBox.edit, "", { enter = true })
        P.wait(2)
        P.eq(st.sniperMaxPrice, nil, "an empty Max price is no limit")
        P.expect(#dp.picks > narrowed, "the deals over the old Max price come back: " .. #dp.picks .. " after " .. narrowed)
        P.look("sniper filters after reload", { P.window() })
      end,
    },
  },
}
