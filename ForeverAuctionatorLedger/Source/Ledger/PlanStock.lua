-- Plan's Free up gold feed (FAL-688): what this character holds (bags, bank, mail) that is better sold to a vendor or
-- that sat past its selling window. One action per item, priced by the Bags page's own verdict (SellAdvisor.Evaluate)
-- and Results' stop list, so the three never disagree. Advice only: the player sells and posts by hand.
local A = FAL
local L = A.L
local U = A.Util
local P = A.Plan
local DAY = 86400

P.KINDS.stock = { label = L["Free up gold"], chip = L["Stock"], color = "gold", order = 9, tool = "Bags", module = "bags" }
P.KIND_NAME.stock = "Free up gold"

local function num(v) return type(v) == "number" and v == v and v or nil end

-- Item id -> the newest purchase, craft or loot of it by char since start: when the character last took units in.
local function acquired(db, char, start, now)
  local Q, out = A.Query, {}
  local function note(id, t)
    if id and t and t >= start and t > (out[id] or 0) then out[id] = t end
  end
  for _, r in ipairs(Q.Filter(A.Archive.View(db, start).purchases, { start = start, stop = now + 1 }, char, now)) do
    note(r.itemID or U.ItemIDFromLink(r.link), r.t)
  end
  for _, list in ipairs({ db.loot or {}, db.crafts or {} }) do
    for _, r in ipairs(list) do
      if r.char == char then note(r.itemID, num(r.t)) end
    end
  end
  return out
end

-- Item id -> true for each item an auction of char's expired or was cancelled since start: units back from the AH.
local function returned(db, char, start)
  local out = {}
  for _, r in ipairs(A.Archive.View(db, start).failures or {}) do
    if r.char == char and (num(r.t) or 0) >= start then
      local id = r.itemID or U.ItemIDFromLink(r.link)
      if id then out[id] = true end
    end
  end
  return out
end

-- The held stock of char as P.FromStock rows: { itemID, itemName, qty, mail, back, listed, acquired, verdict, stop } for
-- each item with free units in char's bags, bank and mail (bound units and random-suffix versions left out). Kept,
-- ignored, tool, Polestar, quest and SkillUp-held units never show. verdict is SellAdvisor.Evaluate at ah for the units
-- held (the Bags page's verdict), stop the Results stop reason, mail the units of qty in the mailbox (nil: none), back
-- true when an auction of it by char expired or was cancelled in the last P.WINDOW_MAX_DAYS days, listed your units on
-- the AH ahead of them (any character), acquired the newest purchase, craft or loot by char in those days (nil: none).
function P.StockRows(db, now, char, ah)
  local inv = db.inv and db.inv[char]
  if type(inv) ~= "table" then return {} end
  local I, SA = A.Inventory, A.SellAdvisor
  local free, inMail = {}, {}
  for _, loc in ipairs({ "bags", "bank", "mail" }) do
    local held = inv[loc]
    if type(held) == "table" then
      local bound, vers = I.BoundAt(inv, loc) or {}, I.VersionsAt(inv, loc) or {}
      for id, n in pairs(held) do
        local f = (num(n) or 0) - (num(bound[id]) or 0)
        for _, v in pairs(vers[id] or {}) do f = f - (num(v) or 0) end
        if type(id) == "number" and f > 0 then
          free[id] = (free[id] or 0) + f
          if loc == "mail" then inMail[id] = (inMail[id] or 0) + f end
        end
      end
    end
  end
  if not next(free) then return {} end
  local listed = {}
  for _, byID in pairs(I.ListedByChar(db, now)) do
    for id, n in pairs(byID) do listed[id] = (listed[id] or 0) + n end
  end
  local stop = A.Results.StopList(db, now).byID
  local newest = acquired(db, char, now - P.WINDOW_MAX_DAYS * DAY, now)
  local back = returned(db, char, now - P.WINDOW_MAX_DAYS * DAY)
  local ctx = SA.Context(db, now, ah)
  local ids = {}
  for id in pairs(free) do ids[#ids + 1] = id end
  table.sort(ids)
  local out = {}
  for _, id in ipairs(ids) do
    if not (A.IgnoredItems.Is(db, id) or A.Kept.Is(db, id)) then
      local classID, subClassID = A.StatsMore.ClassOf(id)
      local name = A.Market.NameOf(id)
      local it = { itemID = id, name = name, classID = classID, subClassID = subClassID }
      local p = SA.Plan(it, ctx)
      local n = free[id] - (SA.HeldUnits(db, id, free[id], now) or 0)
      if n > 0 and not (p.skip or p.tool or p.polestar) then
        it.count, it.noAH = n, p.noAH
        local ok, v = pcall(SA.Evaluate, it, ctx)
        if ok and v then
          local mail = math.min(inMail[id] or 0, n)
          out[#out + 1] = { itemID = id, itemName = name, qty = n, mail = mail > 0 and mail or nil, back = back[id],
            listed = listed[id] or 0, acquired = newest[id], verdict = v, stop = stop[id] }
        end
      end
    end
  end
  return out
end

local function vendorAction(r, vendor, whyIn)
  local total = vendor * r.qty
  return { kind = "stock", way = "vendor", label = L["Sell to a vendor"], labelEn = "Sell to a vendor", itemID = r.itemID,
    itemName = r.itemName, link = r.link, qty = r.qty, units = r.qty, gold = 0, cost = 0, profit = total, net = total,
    chance = 1, deposit = 0, reposts = 1, trade = 0, days = 1, slots = 0, frees = total, vendor = vendor, stop = r.stop,
    confidence = "high", source = "stock", target = { kind = "bags", itemID = r.itemID },
    why = whyIn(L), whyEn = whyIn(A.EN) }
end

-- The post of row r at its verdict's AH price, or nil: the units that beat the vendor, one by one after your units
-- on the AH (r.listed); nil (counted once in ctx.counts.noData) when the market cannot be trusted. Named Relist when
-- units came back from the AH (r.back), else List; the why names the units in the mail, and leaves out the selling
-- window when every unit is there (mail from an alt has no date in the ledger).
local function relistAction(r, v, ctx, hours)
  local id = r.itemID
  local m = ctx.marketOf and ctx.marketOf(id)
  local price = v.options and v.options.ah and num(v.options.ah.price)
  if not (m and m.ok and price) then
    local c = ctx.counts
    if c then
      c.seen = c.seen or {}
      if not c.seen[id] then c.seen[id], c.noData = true, (c.noData or 0) + 1 end
    end
    return nil
  end
  local sellNet = A.Market.AfterCut(price, nil, ctx.cut)
  local dep = ctx.depositOf and ctx.depositOf(id) or 0
  local vendor = v.options.vendor and num(v.options.vendor.net) or 0
  local reposts = hours / 24
  local n, sold = 0, 0
  for j = 1, r.qty do
    local p = P.UnitChance(m, (r.listed or 0) + j, hours)
    if A.DealMath.EV(1, p, sellNet, vendor, dep, reposts) <= 0 then break end
    n, sold = j, sold + p
  end
  if n == 0 then return nil end
  local chance, deposit = sold / n, math.floor(dep * n + 0.5)
  local mail = r.mail
  local function whyIn(L)
    local demand = m.demand < 10 and string.format("%.1f", m.demand) or tostring(math.floor(m.demand + 0.5))
    if mail and mail >= r.qty then
      return L["%d in the mail · post at %s · the market takes %s a day"]:format(mail, U.CoinsShort(price), demand)
    elseif mail then
      return L["Past its %s selling window · %d in the mail · post at %s · the market takes %s a day"]:format(
        P.WindowLabel(hours, L), mail, U.CoinsShort(price), demand)
    end
    return L["Past its %s selling window · post at %s · the market takes %s a day"]:format(P.WindowLabel(hours, L),
      U.CoinsShort(price), demand)
  end
  local labelEn = r.back and "Relist" or "List"
  local a = { kind = "stock", way = "relist", label = r.back and L["Relist"] or L["List"], labelEn = labelEn, itemID = id, itemName = r.itemName,
    link = r.link, qty = n, units = n, gold = deposit, cost = 0, profit = sellNet * n, chance = chance, deposit = deposit,
    reposts = reposts, trade = 0, slots = 0, hours = hours, price = price, vendor = vendor, listed = m.listed,
    demand = m.demand, days = math.max(1, math.min(reposts, n / m.demand)), confidence = P.MarketLevel(m),
    source = "stock", target = { kind = "bags", itemID = id }, why = whyIn(L), whyEn = whyIn(A.EN) }
  a.net = chance * a.profit - (1 - chance) * deposit * reposts
  return P.Decorate(a, ctx.cut)
end

-- The Free up gold actions of P.StockRows rows. ctx: { now, hours, cut, marketOf, depositOf, counts }. The Bags verdict
-- decides: vendor -> Sell to a vendor, the why naming the verdict's reason (the AH nets less, or it is held back as junk
-- or by the margin); AH on the stop list with a vendor price -> Sell to a vendor; AH and no units in since the item's
-- window (P.Window, the market's hours) -> post the units that beat the vendor (relistAction); disenchant, or AH still
-- inside its window -> nothing. A vendor sale frees its gold now (a.frees): P.Finish adds it to the amount.
function P.FromStock(rows, ctx)
  local out = {}
  for _, r in ipairs(rows or {}) do
    local v = r.verdict
    local vendor = v and v.options and v.options.vendor and num(v.options.vendor.net)
    local a
    if not v or not (r.qty and r.qty > 0) then
      -- nothing to go on
    elseif v.best == "vendor" and vendor and vendor > 0 then
      local held, total = v.ahHeld, U.CoinsShort(vendor * r.qty)
      a = vendorAction(r, vendor, function(L)
        if held and held.why == "junk" then return L["A vendor pays %s · you never sold one on the AH"]:format(total) end
        if held then
          return L["A vendor pays %s · the AH would net %s each, under your %s margin"]:format(total,
            U.CoinsShort(math.floor(held.net + 0.5)), ("%g%%"):format(math.floor((v.gate or 0) * 1000 + 0.5) / 10))
        end
        if v.options.ah then return L["A vendor pays %s: more than the AH nets after its cut and deposit risk"]:format(total) end
        return L["A vendor pays %s"]:format(total)
      end)
    elseif v.best == "ah" and r.stop and vendor and vendor > 0 then
      a = vendorAction(r, vendor, function(L)
        return L["Stop posting: %s · a vendor pays %s"]:format(r.stop, U.CoinsShort(vendor * r.qty))
      end)
    elseif v.best == "ah" and not r.stop then
      local m = ctx.marketOf and ctx.marketOf(r.itemID)
      local hours = m and m.ok and m.hours or ctx.hours or P.Hours()
      if not (r.acquired and (ctx.now or 0) - r.acquired <= hours * 3600) then a = relistAction(r, v, ctx, hours) end
    end
    out[#out + 1] = a
  end
  return out
end
