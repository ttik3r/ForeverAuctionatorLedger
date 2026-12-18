-- Stats page numbers: money, listings, losses, records and patterns for a range and the
-- character / realm filters. Pure functions over AHLEDGER_DB (scoping and totals come from
-- Query); only date() is used from the client, so they run offline in tests.
local A = FAL
local Q = A.Query
local U = A.Util
local ST = {}
A.Stats = ST

ST.TOP_N = 5
ST.WEEKDAYS = { A.L["Mon"], A.L["Tue"], A.L["Wed"], A.L["Thu"], A.L["Fri"], A.L["Sat"], A.L["Sun"] }
ST.WEEKDAY_NAMES = { "Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun" } -- English, for CSV

-- Day number of a civil date (days since 1970-01-01), so consecutive days compare without time().
local function dayNum(y, m, d)
  if m <= 2 then y = y - 1 end
  local era = math.floor(y / 400)
  local yoe = y - era * 400
  local doy = math.floor((153 * (m + (m > 2 and -3 or 9)) + 2) / 5) + d - 1
  local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
  return era * 146097 + doe - 719468
end
ST.DayNum = dayNum

local function median(list)
  local n = #list
  if n == 0 then return nil end
  table.sort(list)
  if n % 2 == 1 then return list[(n + 1) / 2] end
  return (list[n / 2] + list[n / 2 + 1]) / 2
end

local function ratio(a, total) return total > 0 and a / total or nil end

local function byValueDesc(key, key2)
  return function(a, b)
    if a[key] ~= b[key] then return a[key] > b[key] end
    if key2 and a[key2] ~= b[key2] then return a[key2] > b[key2] end
    return (a.name or "") < (b.name or "")
  end
end

local function top(list, n)
  local out = {}
  for i = 1, math.min(n, #list) do out[i] = list[i] end
  return out
end

-- Everything the Stats page shows. range / char / extra are the same arguments Query takes.
function ST.Compute(db, range, char, now, extra)
  local start = Q.StartOf(range, now)
  db = A.Archive.View(db, start)
  local sales = Q.Filter(db.sales, range, char, now, extra)
  local posts = Q.Filter(Q.PostingList(db, start), range, char, now, extra)
  local fails = Q.Filter(db.failures, range, char, now, extra)
  local buys = Q.Filter(db.purchases, range, char, now, extra)
  local T = Q.TotalsOf(sales, posts, fails, buys)
  local R = { totals = T }

  -- One walk over the sales: the daily net, weekday and hour patterns and the sale-day streak.
  -- ## Daily net, from the records the activity feed shows (its amounts add up to Totals.net) -----
  local days, dayList = {}, {}
  local function addDay(key, amount)
    local d = days[key]
    if not d then d = { date = key, net = 0, events = 0 }; days[key] = d; dayList[#dayList + 1] = d end
    d.net = d.net + amount
    d.events = d.events + 1
  end
  local weekday, hour = {}, {}
  for i = 1, 7 do weekday[i] = { label = ST.WEEKDAYS[i], count = 0, gold = 0 } end
  for h = 0, 23 do hour[h + 1] = { label = tostring(h), count = 0, gold = 0 } end
  local saleDays, seenSaleDay = {}, {}
  for _, s in ipairs(sales) do
    local d = date("*t", s.t or 0)
    local key = string.format("%04d-%02d-%02d", d.year, d.month, d.day)
    addDay(key, (s.gross or 0) + (s.depositBack or 0) - (s.cut or 0))
    local w = weekday[(d.wday + 5) % 7 + 1] -- wday 1 = Sunday
    w.count = w.count + 1; w.gold = w.gold + (s.gross or 0)
    local h = hour[d.hour + 1]
    h.count = h.count + 1; h.gold = h.gold + (s.gross or 0)
    if not seenSaleDay[key] then
      seenSaleDay[key] = true
      saleDays[#saleDays + 1] = { num = dayNum(d.year, d.month, d.day), date = key }
    end
  end
  for _, p in ipairs(posts) do addDay(date("%Y-%m-%d", p.t or 0), -(p.deposit or 0)) end
  for _, r in ipairs(fails) do -- an expiry moves no money (its deposit is in "posted"); a cancel costs its fee
    addDay(date("%Y-%m-%d", r.t or 0), r.kind == "cancelled" and -(r.fee or 0) or 0)
  end
  for _, r in ipairs(buys) do addDay(date("%Y-%m-%d", r.t or 0), -(r.price or 0)) end
  table.sort(dayList, function(a, b) return a.date < b.date end)
  local best, worst, busiest
  for _, d in ipairs(dayList) do
    if not best or d.net > best.net then best = d end
    if not worst or d.net < worst.net then worst = d end
    if not busiest or d.events > busiest.events then busiest = d end
  end

  -- ## Money ----------------------------------------------------------------
  R.money = {
    gross = T.gross, cut = T.cut, depositPaid = T.depositPaid, depositBack = T.depositBack,
    depositLost = T.depositLost, depositLostExpired = T.depositLostExpired,
    depositLostCancelled = T.depositLostCancelled, cancelFees = T.cancelFees, spent = T.spent, net = T.net,
    activeDays = #dayList,
    avgNetPerDay = #dayList > 0 and math.floor(T.net / #dayList) or nil,
    bestDay = best and { date = best.date, net = best.net } or nil,
    worstDay = worst and { date = worst.date, net = worst.net } or nil,
  }

  -- ## Listings -------------------------------------------------------------
  local postUnits = 0
  for _, p in ipairs(posts) do postUnits = postUnits + (p.qty or 0) end
  -- Sale rate = Rate.SaleRate (a cancel is no failure), expiry rate its complement (the page shows only the sale
  -- rate), cancel rate the share of closed units cancelled.
  local closed = T.soldQty + T.expiredQty + T.cancelledQty
  local L = {
    posts = T.postCount, postUnits = postUnits,
    soldCount = T.soldCount, soldQty = T.soldQty,
    expiredCount = T.expiredCount, expiredQty = T.expiredQty,
    cancelledCount = T.cancelledCount, cancelledQty = T.cancelledQty,
    saleRate = T.saleRate, cancelRate = ratio(T.cancelledQty, closed),
    expiryRate = ratio(T.expiredQty, T.soldQty + T.expiredQty),
  }
  local sum, n, changes, times = 0, 0, {}, {}
  for _, s in ipairs(sales) do
    local p = A.Archive.PostingByID(db, s.postingId)
    if p and p.t and s.t and s.t >= p.t then sum = sum + (s.t - p.t); n = n + 1; times[n] = s.t - p.t end
    if p and (p.unit or 0) > 0 and (s.qty or 0) > 0 and (s.gross or 0) > 0 then
      local unit = s.gross / s.qty
      changes[#changes + 1] = (unit - p.unit) / p.unit
    end
  end
  L.avgTimeToSell = n > 0 and math.floor(sum / n) or nil
  L.medianTimeToSell = median(times) -- the same sales, so StatsMore.TimeToSell's median
  L.timedSales = n
  L.medianPriceChange = median(changes)
  L.pricedSales = #changes
  R.listings = L

  -- ## Losses: items by deposits lost and by cancels -----------------------
  local items, itemList = {}, {}
  for _, f in ipairs(fails) do
    local name = f.itemName or "?"
    local it = items[name]
    if not it then
      it = { name = name, depositLost = 0, cancels = 0, cancelQty = 0 }
      items[name] = it; itemList[#itemList + 1] = it
    end
    it.link = it.link or f.link
    it.itemID = it.itemID or f.itemID or U.ItemIDFromLink(f.link)
    it.depositLost = it.depositLost + (f.depositLost or 0)
    if f.kind == "cancelled" then it.cancels = it.cancels + 1; it.cancelQty = it.cancelQty + (f.qty or 0) end
  end
  local byDeposit, byCancel = {}, {}
  for _, it in ipairs(itemList) do
    if it.depositLost > 0 then byDeposit[#byDeposit + 1] = it end
    if it.cancels > 0 then byCancel[#byCancel + 1] = it end
  end
  table.sort(byDeposit, byValueDesc("depositLost"))
  table.sort(byCancel, byValueDesc("cancels", "cancelQty"))
  R.losses = { byDeposit = top(byDeposit, ST.TOP_N), byCancel = top(byCancel, ST.TOP_N) }

  -- ## Records --------------------------------------------------------------
  local rec = { activeChars = 0, distinctItems = 0, itemRows = 0, soldItems = 0 }
  for _, s in ipairs(sales) do
    if not rec.biggestSale or (s.gross or 0) > rec.biggestSale.gross then
      rec.biggestSale = { name = s.itemName or "?", link = s.link, itemID = s.itemID or U.ItemIDFromLink(s.link),
        gross = s.gross or 0, qty = s.qty or 0, t = s.t }
    end
  end
  if rec.biggestSale then rec.biggestSale.date = date("%Y-%m-%d", rec.biggestSale.t or 0) end -- once, not per new best
  local rows = Q.ItemsOf(db, range, now, extra, sales, fails, buys)
  local traded, nTraded, nSold = {}, 0, 0
  -- Most profitable: by profit (sales after the cut and lost deposits, minus the cost basis) among items with a
  -- known cost; by net only when no item has one. value = the number it ranked by, basis = "profit" | "net";
  -- estimated = true when the profit rests on today's prices (a crafted cost from crafts recorded without their
  -- reagent cost: Crafts.CostOf).
  local byProfit, byNet, anyCost
  local function better(cur, v, name) return not cur or v > cur.value or (v == cur.value and name < cur.name) end
  for _, it in ipairs(rows) do
    if it.soldQty > 0 or it.boughtQty > 0 then traded[it.itemName] = true; nTraded = nTraded + 1 end
    if it.soldQty > 0 then nSold = nSold + 1 end
    if it.soldQty > 0 and (not rec.mostSold or it.soldQty > rec.mostSold.qty
        or (it.soldQty == rec.mostSold.qty and it.itemName < rec.mostSold.name)) then
      rec.mostSold = { name = it.itemName, link = it.link, itemID = it.itemID, qty = it.soldQty }
    end
    if it.profit then
      anyCost = true
      if it.profit > 0 and better(byProfit, it.profit, it.itemName) then
        byProfit = { name = it.itemName, link = it.link, itemID = it.itemID, value = it.profit, profit = it.profit,
          net = it.net, basis = "profit", costSource = it.costSource }
      end
    elseif it.net > 0 and better(byNet, it.net, it.itemName) then
      byNet = { name = it.itemName, link = it.link, itemID = it.itemID, value = it.net, net = it.net, basis = "net" }
    end
  end
  local mp = anyCost and byProfit or (not anyCost and byNet) or nil
  if mp and mp.costSource == "crafted" and A.Crafts and mp.itemID then
    local _, est = A.Crafts.CostOf(mp.itemID, db)
    mp.estimated = est or nil
  end
  rec.mostProfitable = mp
  rec.distinctItems = nTraded
  rec.itemRows = #rows -- every item with a record in the range: the rows of By item
  rec.soldItems = nSold
  if busiest then rec.busiestDay = { date = busiest.date, events = busiest.events } end

  -- longest run of consecutive days with at least one sale (saleDays came from the walk over the sales)
  table.sort(saleDays, function(a, b) return a.num < b.num end)
  local run, bestRun, bestEnd = 0, 0, nil
  for i, d in ipairs(saleDays) do
    run = (i > 1 and d.num == saleDays[i - 1].num + 1) and run + 1 or 1
    if run > bestRun then bestRun = run; bestEnd = d.date end
  end
  rec.streak = bestRun
  rec.streakEnd = bestEnd

  local chars, nChars = {}, 0
  for _, list in ipairs({ sales, posts, fails, buys }) do
    for _, r in ipairs(list) do
      if r.char and not chars[r.char] then chars[r.char] = true; nChars = nChars + 1 end
    end
  end
  rec.activeChars = nChars
  R.records = rec

  -- ## Patterns (counted in the walk over the sales) -------------------------------------
  R.weekday, R.hour = weekday, hour

  -- one pass over the records for every character's totals
  local charNames = {}
  for _, c in ipairs(Q.Chars(db)) do
    if (not char or c == char) and not Q.IsIgnored(c) then charNames[#charNames + 1] = c end
  end
  local one = {}
  local function byChar(r) local c = r.char; if c == nil then return nil end; one[1] = c; return one end
  local cSales, cPosts = Q.Partition(charNames, byChar, sales), Q.Partition(charNames, byChar, posts)
  local cFails, cBuys = Q.Partition(charNames, byChar, fails), Q.Partition(charNames, byChar, buys)
  local perChar = {}
  for _, c in ipairs(charNames) do
    local ct = Q.TotalsOf(cSales[c], cPosts[c], cFails[c], cBuys[c])
    if ct.soldCount + ct.postCount + ct.expiredCount + ct.cancelledCount + ct.purchaseCount > 0 then
      perChar[#perChar + 1] = { name = c, gross = ct.gross, net = ct.net, saleRate = ct.saleRate,
        soldQty = ct.soldQty, soldCount = ct.soldCount }
    end
  end
  table.sort(perChar, byValueDesc("gross"))
  R.chars = perChar
  R.tags = A.Tags and A.Tags.Totals(db, range, char, now, extra) or {}

  R.empty = #sales + #posts + #fails + #buys == 0 and T.soldCount + T.expiredCount + T.cancelledCount == 0
  -- Without an AH record, the range's other gold (Other records: quests, loot, vendor, mail) still fills Money's "All
  -- gold, by source" and Overview's "All gold net" (StatsMore.GoldFlow).
  R.otherGold = R.empty and #Q.Filter(A.Archive.OtherList(db), range, char, now, Q.RealmScope(extra)) > 0 or nil
  return R
end

-- The memo slot of one Stats view (range, character, filters) for the data version (A.Data.Memo); the slot holds one
-- value, rebuilt when the inventory snapshot, the price data (History.Stamp: a scan, a recorded candle) or the hour
-- (relative ranges slide with `now`) moves, so a view never keeps more than one value.
local function viewValue(prefix, db, range, char, now, extra, build)
  extra = extra or {}
  local key = table.concat({ prefix, tostring(type(range) == "table" and (tostring(range.start) .. "-" .. tostring(range.stop)) or range),
    tostring(char), tostring(extra.search), tostring(extra.realm), tostring(extra.ah), tostring(extra.faction),
    tostring(extra.tagMatch) }, "|")
  local slot = A.Data.Memo(db, key, function() return {} end)
  local stamp = table.concat({ tostring(A.Inventory and A.Inventory.Stamp and A.Inventory.Stamp()),
    tostring(A.History and A.History.Stamp and (A.History.Stamp())), tostring(math.floor(now / 3600)) }, "|")
  if slot.stamp ~= stamp then slot.stamp, slot.value = stamp, build() end
  return slot.value
end

-- Compute for the UI, computed once per data version and view (shared and read-only).
function ST.Cached(db, range, char, now, extra)
  return viewValue("st", db, range, char, now, extra, function() return ST.Compute(db, range, char, now, extra) end)
end

-- The table the Stats page keeps its per-section data in (StatsMore calls, Flips, Crafts...), one per view and data
-- version: a section computes its numbers when it is first shown and keeps them until the data or the view changes.
function ST.Scratch(db, range, char, now, extra)
  return viewValue("stx", db, range, char, now, extra, function() return {} end)
end

-- ## Stats page sections: master list, headline numbers and the money waterfall ----------

-- Sections of the Stats page in list order. icon = Blizzard icon file (a missing one draws an empty square).
-- pro = only in Goblinomics mode. group = header the section sits under in the list (nil = alone at the top); a header row is shown
-- wherever the group changes (ST.ListEntries).
-- ignores = { range, char, ah } the header chips the section's numbers do not follow (a chip for one is not shown);
-- scope = the texts that lead the header instead (what the section covers: "Stock now", "Account-wide"). A section
-- whose parts differ (Results, Characters) ignores nothing and keeps every chip.
ST.SECTIONS = {
  { key = "overview", label = A.L["Overview"], icon = "Interface\\Icons\\INV_Misc_Map_01" },
  { key = "records", label = A.L["Records"], icon = "Interface\\Icons\\INV_Misc_Gem_Ruby_01" },
  { key = "money", label = A.L["Gold flow"], group = A.L["Money"], icon = "Interface\\Icons\\INV_Misc_Coin_02" },
  { key = "fees", label = A.L["Fees"], group = A.L["Money"], icon = "Interface\\Icons\\INV_Misc_Coin_06" },
  { key = "losses", label = A.L["Failed postings"], group = A.L["Money"], icon = "Interface\\Icons\\INV_Misc_Bone_HumanSkull_01" },
  { key = "results", label = A.L["Results"], group = A.L["Selling"], icon = "Interface\\Icons\\INV_Misc_Book_09" },
  { key = "listings", label = A.L["Postings"], group = A.L["Selling"], icon = "Interface\\Icons\\INV_Scroll_03" },
  { key = "tts", label = A.L["Selling speed"], group = A.L["Selling"], icon = "Interface\\Icons\\INV_Misc_PocketWatch_02" },
  { key = "timing", label = A.L["When to post"], group = A.L["Selling"], icon = "Interface\\Icons\\Spell_Nature_TimeStop" },
  { key = "market", label = A.L["Price vs market"], group = A.L["Selling"], icon = "Interface\\Icons\\INV_Misc_Spyglass_02" },
  { key = "items", label = A.L["By item"], group = A.L["Items"], icon = "Interface\\Icons\\INV_Misc_Bag_10_Blue" },
  { key = "categories", label = A.L["Categories"], group = A.L["Items"], icon = "Interface\\Icons\\INV_Misc_Bag_07" },
  { key = "tags", label = A.L["Tags"], group = A.L["Items"], icon = "Interface\\Icons\\INV_Misc_Note_05" },
  { key = "flips", pro = true, label = A.L["Flips"], group = A.L["Trading"], icon = "Interface\\Icons\\INV_Misc_Coin_03",
    ignores = { ah = true } },
  { key = "capital", pro = true, label = A.L["Capital"], group = A.L["Trading"], icon = "Interface\\Icons\\INV_Misc_Bag_17",
    ignores = { range = true, ah = true }, scope = { A.L["Stock now"] } },
  { key = "crafts", pro = true, label = A.L["Crafts"], group = A.L["Trading"], icon = "Interface\\Icons\\INV_Hammer_20" },
  { key = "blackwater", pro = true, label = A.L["Blackwater"], group = A.L["Trading"], icon = "Interface\\Icons\\INV_Misc_Coin_05" },
  { key = "phases", pro = true, label = A.L["Before & after"], group = A.L["Trading"], icon = "Interface\\Icons\\INV_Misc_Note_06",
    ignores = { range = true, char = true, ah = true }, scope = { A.L["Account-wide"] } },
  { key = "chars", label = A.L["Characters"], group = A.L["More"], icon = "Interface\\Icons\\INV_Misc_GroupNeedMore",
    scope = { A.L["Net worth now"] } },
  { key = "buyers", label = A.L["Buyers & sellers"], group = A.L["More"], icon = "Interface\\Icons\\INV_Misc_GroupLooking" },
}
ST.DEFAULT_SECTION = "overview"
-- Keys of sections that were merged into another; saved selections and links still resolve.
ST.KEY_ALIASES = { weekday = "timing", hour = "timing", besttimes = "timing", durations = "timing" }
-- The part of its new section an old key opens (Stats page sections' SetView): Weekday, Hour and Best times are When
-- to post's sale rate by posting time, Durations its auction lengths.
ST.ALIAS_VIEWS = { weekday = "rate", hour = "rate", besttimes = "rate", durations = "length" }

-- Valid section key for a stored value (old keys map to the section that replaced them).
-- pro = false (Ledger mode) refuses the Goblinomics-only sections; nil accepts all.
function ST.SectionKey(key, pro)
  key = ST.KEY_ALIASES[key] or key
  for _, d in ipairs(ST.SECTIONS) do
    if d.key == key and not (d.pro and pro == false) then return key end
  end
  return ST.DEFAULT_SECTION
end

-- The section list top to bottom: { header = "Money" } rows between { section = def } rows. pro = false drops
-- the Goblinomics-only sections (trading); nil lists all.
function ST.ListEntries(pro)
  local list, group = {}, nil
  for _, d in ipairs(ST.SECTIONS) do
    if not (d.pro and pro == false) then -- Ledger mode: accounting only
      if d.group and d.group ~= group then list[#list + 1] = { header = d.group } end
      group = d.group
      list[#list + 1] = { section = d }
    end
  end
  return list
end

-- Index of the bucket with the most gold (first on ties); nil when there is none.
function ST.PeakIndex(buckets)
  local idx, best = nil, 0
  for i, b in ipairs(buckets or {}) do
    if (b.gold or 0) > best then idx, best = i, b.gold end
  end
  return idx
end

local function signedCoins(v)
  if v > 0 then return "+" .. U.CoinsShort(v), "green" end
  if v < 0 then return U.CoinsShort(v), "red" end
  return "0", "muted"
end
ST.SignedCoins = signedCoins

-- Does the Stats page show section key's numbers for st? Without an AH record in the range only the sections that run
-- on prices or the stock held now (markers, raid prep, Blackwater, Crafts, Results, Capital, Characters' net worth)
-- do, and Money and Overview when the range has other gold; the rest show "Nothing recorded".
local SHOWN_EMPTY = { phases = true, blackwater = true, crafts = true, results = true, capital = true, chars = true }
function ST.Shows(key, st)
  if SHOWN_EMPTY[key] or not st.empty then return true end
  return st.otherGold == true and (key == "money" or key == "overview")
end

-- Net worth now of the characters Stats > Characters lists (Wallet.PerChar, the Desk's Net worth panel): total, count.
function ST.Worth(char)
  local db = A.DB and A.DB.ready and A.DB.Get()
  local total, n = 0, 0
  if db and A.Wallet then
    for _, d in ipairs(A.Wallet.PerChar(db, char, time())) do total = total + (d.value or 0); n = n + 1 end
  end
  return total, n
end

-- Headline number of a section for the list: text, colour token name. "-", "dim" when there is nothing. char = the
-- character picked (nil: all), which Characters' net worth follows. Money's list figure is the page's all-gold total
-- (UI/StatsExtra.lua ExtraHead); the one here is the AH net only.
function ST.Headline(key, st, char)
  local m, L, rec = st.money, st.listings, st.records
  if key == "overview" then return signedCoins(m.net)
  elseif key == "money" then return signedCoins(m.net)
  elseif key == "items" then
    return tostring(rec.itemRows), rec.itemRows > 0 and "text" or "dim"
  elseif key == "listings" then
    if not L.saleRate then return "-", "dim" end
    local r = L.saleRate
    return string.format("%.0f%%", r * 100), (r >= 0.5 and "green" or r >= 0.25 and "orange" or "red")
  elseif key == "losses" then
    if m.depositLost > 0 then return U.CoinsShort(m.depositLost), "red" end
    return "0", "dim"
  elseif key == "records" then
    if rec.biggestSale then return U.CoinsShort(rec.biggestSale.gross), "green" end
    return "-", "dim"
  elseif key == "timing" then
    local i = ST.PeakIndex(st.hour)
    return i and string.format("%02d:00", tonumber(st.hour[i].label)) or "-", i and "gold" or "dim"
  elseif key == "chars" then
    local total, n = ST.Worth(char) -- the net worth, not the count
    if n == 0 then return "-", "dim" end
    return U.CoinsShort(total), "gold"
  elseif key == "tags" then
    return tostring(#st.tags), #st.tags > 0 and "text" or "dim"
  end
  return "-", "dim"
end

-- Money waterfall: gross, then what is taken off, down to net. Steps add up to money.net exactly:
-- value is signed copper (negative = taken off), kind "up" | "down" | "total". The deposits step is refunded - paid:
-- positive when the refunds of the range exceed the deposits paid in it.
function ST.Waterfall(m)
  return {
    { key = "gross", label = A.L["Gross sales"], value = m.gross, kind = "up" },
    { key = "cut", label = A.L["AH cut"], value = -m.cut, kind = "down" },
    { key = "deposits", label = A.L["Deposits (refunded - paid)"], value = m.depositBack - m.depositPaid, kind = "down" },
    { key = "spent", label = A.L["Purchases"], value = -m.spent, kind = "down" },
    { key = "fees", label = A.L["Cancel fees"], value = -(m.cancelFees or 0), kind = "down" },
    { key = "net", label = A.L["AH net"], value = m.net, kind = "total" },
  }
end

local function pct(p) return p and string.format("%.1f", p * 100) or "" end

-- CSV of the By item table. rows: Query.Items rows.
function ST.ItemsCSV(rows)
  local lines = {}
  for _, r in ipairs(rows) do
    lines[#lines + 1] = { r.itemName, r.soldQty, r.perDay and string.format("%.2f", r.perDay) or "", r.avgPrice, r.avgBuy, r.avgCost,
      r.saleRate and string.format("%.1f", r.saleRate * 100) or "", r.depositLost, r.net, r.profit,
      r.profitPct and string.format("%.1f", r.profitPct) or "",
      r.sellChance and string.format("%.1f", r.sellChance * 100) or "",
      r.sellThrough and string.format("%.1f", r.sellThrough * 100) or "",
      r.lostDepositRate and string.format("%.1f", r.lostDepositRate * 100) or "", r.stopEn or r.stop or "" }
  end
  return Q.CSV({ "Item", "Sold", "Per day", "Avg sell", "Avg buy", "Avg cost", "Sale rate %", "Deposits lost", "Sales net", "Profit", "Profit %",
    "Sell chance %", "Sell-through %", "Deposit lost %", "Stop posting" }, lines)
end

-- CSV: label/value rows by section, then the weekday, hour and character tables.
-- Money columns are copper, rates are percent.
function ST.CSV(st)
  local m, L, rec = st.money, st.listings, st.records
  local lines = {}
  local function add(section, label, value, count) lines[#lines + 1] = { section, label, value, count } end
  add("Money", "Gross sales", m.gross); add("Money", "AH cut paid", m.cut)
  add("Money", "Deposits paid", m.depositPaid); add("Money", "Deposits refunded", m.depositBack)
  add("Money", "Deposits lost", m.depositLost)
  add("Money", "Deposits lost to expiries", m.depositLostExpired)
  add("Money", "Deposits lost to cancels", m.depositLostCancelled)
  add("Money", "Cancel fees", m.cancelFees)
  add("Money", "Purchases spent", m.spent); add("Money", "Net", m.net)
  add("Money", "Active days", m.activeDays); add("Money", "Average net per active day", m.avgNetPerDay)
  if m.bestDay then add("Money", "Best day " .. m.bestDay.date, m.bestDay.net) end
  if m.worstDay then add("Money", "Worst day " .. m.worstDay.date, m.worstDay.net) end
  add("Listings", "Posts", L.posts, L.postUnits)
  add("Listings", "Sold", L.soldCount, L.soldQty)
  add("Listings", "Expired", L.expiredCount, L.expiredQty)
  add("Listings", "Cancelled", L.cancelledCount, L.cancelledQty)
  add("Listings", "Sale rate %", pct(L.saleRate)); add("Listings", "Cancel rate %", pct(L.cancelRate))
  add("Listings", "Expiry rate %", pct(L.expiryRate))
  add("Listings", "Average seconds to sell", L.avgTimeToSell)
  add("Listings", "Median price vs listing %", L.medianPriceChange and string.format("%.1f", L.medianPriceChange * 100) or "")
  for _, it in ipairs(st.losses.byDeposit) do add("Top deposits lost", it.name, it.depositLost) end
  for _, it in ipairs(st.losses.byCancel) do add("Top cancels", it.name, it.cancels, it.cancelQty) end
  if rec.biggestSale then add("Records", "Biggest sale " .. rec.biggestSale.name .. " " .. rec.biggestSale.date, rec.biggestSale.gross, rec.biggestSale.qty) end
  if rec.mostSold then add("Records", "Most sold item " .. rec.mostSold.name, rec.mostSold.qty) end
  if rec.mostProfitable then add("Records", "Most profitable item " .. rec.mostProfitable.name, rec.mostProfitable.value) end
  if rec.busiestDay then add("Records", "Most active day " .. rec.busiestDay.date, rec.busiestDay.events) end
  add("Records", "Longest sale streak (days)", rec.streak)
  add("Records", "Distinct items traded", rec.distinctItems)
  add("Records", "Characters active", rec.activeChars)
  for i, b in ipairs(st.weekday) do add("By weekday", ST.WEEKDAY_NAMES[i], b.gold, b.count) end
  for _, b in ipairs(st.hour) do add("By hour", b.label, b.gold, b.count) end
  for _, c in ipairs(st.chars) do
    add("By character", c.name .. " gross", c.gross, c.soldCount)
    add("By character", c.name .. " net", c.net)
    add("By character", c.name .. " sale rate %", pct(c.saleRate))
  end
  for _, t in ipairs(st.tags or {}) do
    add("By tag", t.name .. " gross", t.gross, t.soldQty)
    add("By tag", t.name .. " net", t.net)
    add("By tag", t.name .. " profit", t.profitItems > 0 and t.profit or "", t.profitItems)
    add("By tag", t.name .. " sale rate %", pct(t.saleRate))
  end
  local headers = { "Section", "Label", "Value", "Count" }
  return Q.CSV(headers, lines)
end
