-- Capital tied up (AHL-80): what your held stock cost, what it is worth after the AH cut, how long your own
-- sale rate takes to turn it and which items sit under their break-even. Pure Lua (offline tests).
--   Held      bags, bank and mail snapshots (Inventory) plus units still listed on the AH, per character
--             (char nil = every character not ignored)
--   Cost      Cost.Basis per unit (manual, purchases, crafts); nil = unknown
--   Value     after the AH cut: the market value (Market.ValueOf) - floor(value x cut), as Verdict, else the
--             vendor price of an item Auctionator has never priced (Market.VendorOnlyPrice, no cut), as
--             Market.HeldValue (what the net worth item columns use too). Random-suffix gear is an item per version: each
--             version held is a row of its own, priced at its own key (Market.PriceKey of the snapshot's versions),
--             the rest at the item id; a version without a price of its own has no value, whatever the others hold.
--             Bound units (Inventory.SplitHeld) are a row of their own too, worth the vendor price, uncut: no AH sale,
--             so no days to sell, deposit or break-even
--   Market    market value before the cut: the latest Auctionator price (Market.CurrentPrice), else the median
--   Counted   an item with both a cost and a value. The totals (cost, value, market, P/L), per character too,
--             sum counted items only, so value and cost always cover the same stock; the others are listed
--             as not counted (no price, or no known cost)
--   P/L       held x (value - cost), counted items
--   Days      held / your shrunk sale rate (SellChance lambda, sales per unit-day listed: a unit at a time);
--             inferred when you never posted the item (the class prior only)
--   Turn      days per item weighted by its gold (market net, else cost)
--   Break-even  the lowest price P with P - floor(P x cut) - deposit loss >= cost; deposit loss = deposit x
--             (1 - sell chance) for one 24 h post (Verdict: learned deposit, else the formula, at 24 h; SellChance
--             within its 24 h horizon, its prior estimate when you never posted the item). Underwater: market < break-even; at risk = held x (cost + deposit loss - market net).
--   Age       Results.Aging (open flip lots, dated crafts and loot), its 14/30/60 day buckets.
local A = FAL
local L = A.L
local U, Q = A.Util, A.Query
local CP = {}
A.Capital = CP

local function num(v) return type(v) == "number" and v == v and v or nil end
local function round(x) return math.floor(x + 0.5) end

local function defaultValue(now)
  return function(itemID)
    if not (itemID and A.Market and A.Market.ValueOf) then return nil end
    local ok, v = pcall(A.Market.ValueOf, tostring(itemID), now)
    return ok and type(v) == "table" and num(v.value) or nil
  end
end
local function defaultLatest(itemID)
  if not (itemID and A.Market and A.Market.CurrentPrice) then return nil end
  local ok, v = pcall(A.Market.CurrentPrice, tostring(itemID))
  return ok and num(v) or nil
end
local function defaultVendor(itemID)
  if not (A.History and A.History.VendorPrice) then return nil end
  local ok, v = pcall(A.History.VendorPrice, itemID)
  return ok and num(v) or nil
end
local function defaultVendorOnly(key)
  if not (A.Market and A.Market.VendorOnlyPrice) then return nil end
  local ok, v = pcall(A.Market.VendorOnlyPrice, tostring(key))
  return ok and num(v) or nil
end
local function defaultName(itemID)
  local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  if not (itemID and get) then return nil end
  local ok, n = pcall(get, itemID)
  n = ok and U.ReadableString(n, "item name") or nil
  return n ~= "" and n or nil
end

-- Lowest whole price P with P - floor(P x cut) - loss >= cost (copper per unit).
function CP.BreakEven(cost, loss, cut)
  local need = cost + (loss or 0)
  if need <= 0 then return 0 end
  local p = math.ceil(need / (1 - cut))
  while p > 1 and (p - 1) - math.floor((p - 1) * cut) >= need do p = p - 1 end
  return p
end

-- Units per item and character, each random-suffix version and the bound units apart from the item itself: { [priceKey]
-- = { id, key, qty, bags, bank, mail, ah, chars = { [char] = qty } } }; price keys as Inventory.SplitHeld (the item id,
-- a version's own key, or Inventory.BoundKey for the bound units). realm (optional): leave out
-- characters whose records are on another realm (Query.CharRealms, as Wallet.Chars); characters without records stay.
local function holdings(db, char, now, realm)
  local by = {}
  local function add(key, n, id, c, loc)
    if type(id) ~= "number" or type(n) ~= "number" or n <= 0 then return end
    local e = by[key]
    if not e then e = { id = id, key = key, qty = 0, bags = 0, bank = 0, mail = 0, ah = 0, chars = {} }; by[key] = e end
    e.qty, e[loc] = e.qty + n, e[loc] + n
    e.chars[c] = (e.chars[c] or 0) + n
  end
  local realms = realm and Q.CharRealms(db)
  local function wanted(c)
    if realms and realms[c] and realms[c] ~= realm then return false end
    if char then return c == char end
    return not Q.IsIgnored(c)
  end
  local I = A.Inventory
  for c, inv in pairs(db.inv or {}) do
    if wanted(c) then
      for _, loc in ipairs(I.LOCS) do
        local vers, bnd = I.VersionsAt(inv, loc) or {}, I.BoundAt(inv, loc) or {}
        for id, n in pairs(inv[loc] or {}) do I.SplitHeld(id, n, vers[id], bnd[id], add, c, loc) end
      end
    end
  end
  local listed, listedVers = I.ListedByChar(db, now, true)
  for c, m in pairs(listed) do
    if wanted(c) then
      local vers = listedVers[c] or {}
      for id, n in pairs(m) do I.Split(id, n, vers[id], add, c, "ah") end
    end
  end
  return by
end

-- db, char (nil = every character not ignored), now, extra ({ search, tagMatch } as Query.Filter; realm keeps the
-- characters of that realm).
-- opts: { valueOf(key) -> market value (Market.ValueOf), latestOf(key) -> latest price (key: the item id, or a version's own price key:
--   Market.PriceKey), costOf(itemID, name, vk) -> unit cost, source (vk: the version held, nil for the item itself),
--   vendorOf(itemID), vendorOnlyOf(key) -> vendor price of
--   an item never priced (FAL-475), nameOf(itemID), ah (AH sold at for the cut, default faction), build
--   (SellChance.Build result), priceFn (reagent prices) }.
-- Returns { qty, items, counted, uncounted (items not counted), uncountedQty, cost, value, market, unrealised
--   (cost, value, market and unrealised over counted items), costUnknownQty, costUnknownItems, unpricedQty,
--   unpriced, turnDays (nil without a weighted item), inferredShare, underwater, atRisk, cut,
--   rows (most value first, one per item, per version held and per item's bound units) = { itemID, vk, bound,
--     itemName, held, bags, bank, mail, ah, chars, unitCost, costSource, cost,
--     market (median), marketNet (median after the cut), latest, value, marketValue (latest x held), counted,
--     unrealised, rate, days, inferred, confidence, deposit, depositSource, chance, noData, depositLoss, breakEven,
--     underwater, atRisk, age, bucket },
--   chars (most value first) = { char, qty, items, cost, value, market, unrealised, costUnknownQty, unpricedQty,
--     turnDays }, aging = Results.Aging }.
function CP.Compute(db, char, now, extra, opts)
  opts = opts or {}
  now = num(now) or time()
  local V, SC = A.Verdict, A.SellChance
  local valueOf = opts.valueOf or defaultValue(now)
  local latestOf = opts.latestOf or defaultLatest
  local vendorOf = opts.vendorOf or defaultVendor
  local vendorOnlyOf = opts.vendorOnlyOf or defaultVendorOnly
  local nameOf = opts.nameOf or defaultName
  local costOf = opts.costOf or function(id, name, vk) return A.Cost.Basis(db, { itemID = id, name = name, vk = vk }) end
  local cut = U.Cut(opts.ah)
  local build = opts.build or SC.Build(db, now)
  local learned = V.LearnedDeposits(db.postings)
  local aging = A.Results.Aging(db, char, now, extra, { valueOf = valueOf, vendorOf = vendorOf, nameOf = nameOf,
    priceFn = opts.priceFn })
  local ageOf = {}
  for _, r in ipairs(aging.rows) do
    local k = r.bound and A.Inventory.BoundKey(r.itemID) or r.vk or r.itemID
    if k then ageOf[k] = r.age end
  end

  local R = { qty = 0, items = 0, counted = 0, uncounted = 0, uncountedQty = 0, cost = 0, value = 0, market = 0,
    unrealised = 0, costUnknownQty = 0, costUnknownItems = 0, unpricedQty = 0, unpriced = 0, underwater = 0,
    atRisk = 0, cut = cut, rows = {}, chars = {}, aging = aging }
  local charBy = {}
  local wSum, wDays, wInferred = 0, 0, 0
  local held = holdings(db, char, now, extra and extra.realm)
  -- Unit prices per price key: { market, net (after the cut), latest }, false without a price. A version without a
  -- price of its own has none, never the item id's. An item Auctionator has never priced is worth its vendor price,
  -- uncut, and so are bound units (Inventory.BoundKey): no AH sale.
  local priced = {}
  local function priceOf(key)
    local p = priced[key]
    if p == nil then
      local bound = A.Inventory.BoundId(key)
      local m = not bound and num(valueOf(key))
      if m and m > 0 then
        local l = num(latestOf(key))
        p = { market = m, net = m - math.floor(m * cut), latest = l and l > 0 and l or m }
      else
        local v
        if bound then v = num(vendorOf(bound)) else v = num(vendorOnlyOf(key)) end
        p = v and v > 0 and { market = v, net = v, latest = v } or false
      end
      priced[key] = p
    end
    return p
  end
  local search = extra and extra.search ~= "" and extra.search or nil
  if search then search = search:lower() end -- once per call, not per item
  local entries = {}
  for _, h in pairs(held) do entries[#entries + 1] = h end
  table.sort(entries, function(a, b)
    if a.id ~= b.id then return a.id < b.id end
    return tostring(a.key) < tostring(b.key)
  end)
  for _, h in ipairs(entries) do
    local id, key = h.id, h.key
    local bound = A.Inventory.BoundId(key) ~= nil
    local vk = not bound and type(key) == "string" and key or nil
    local name = nameOf(id)
    if vk then name = A.Results.VersionName(name, vk) end
    local pass = true
    if extra then
      if extra.tagMatch and not extra.tagMatch({ itemID = id, itemName = name, vk = vk }) then pass = false end
      if pass and search and not (name or ""):lower():find(search, 1, true) then pass = false end
    end
    if pass then
      local r = { itemID = id, vk = vk, bound = bound or nil, itemName = name, held = h.qty, bags = h.bags, bank = h.bank,
        mail = h.mail, ah = h.ah, chars = {} }
      for c, n in pairs(h.chars) do r.chars[#r.chars + 1] = { char = c, qty = n } end
      table.sort(r.chars, function(a, b) if a.qty ~= b.qty then return a.qty > b.qty end return a.char < b.char end)
      local unit, src = costOf(id, name, vk)
      r.unitCost, r.costSource = num(unit), src
      local p = priceOf(key)
      if p then
        r.market, r.marketNet, r.latest = p.market, p.net, p.latest
        r.value, r.marketValue = p.net * h.qty, p.latest * h.qty
      end
      local market = r.market
      if r.unitCost then r.cost = round(r.unitCost * h.qty) end
      if r.cost and r.value then r.unrealised, r.counted = r.value - r.cost, true end

      -- Days to sell at your own rate, and the break-even after the cut and the expected deposit loss of one post:
      -- bound units never go on the AH.
      if not bound then
        local lf = learned[id]
        local duration = SC.HORIZON_DURATION -- the deposit of the post the chance is for
        local c = SC.Chance(id, { build = build, now = now, vk = vk })
        r.rate, r.confidence, r.inferred = c.lambda, c.confidence, c.confidence == "inferred"
        if c.lambda and c.lambda > 0 then r.days = h.qty / c.lambda end

        local deposit, dsrc = V.Deposit(lf, vendorOf(id), duration, opts.ah)
        r.deposit, r.depositSource = deposit, dsrc
        r.chance, r.noData = c.chance, c.noData
        r.depositLoss = deposit and round(deposit * (1 - r.chance)) or 0
        if r.unitCost then
          r.breakEven = CP.BreakEven(r.unitCost, r.depositLoss, cut)
          if market and market < r.breakEven then
            r.underwater = true
            r.atRisk = round((r.unitCost + r.depositLoss) * h.qty - r.value)
            R.underwater, R.atRisk = R.underwater + 1, R.atRisk + r.atRisk
          end
        end
      end
      r.age = ageOf[key]
      if r.age then
        for _, b in ipairs(A.Results.AGE_BUCKETS) do if r.age >= b.days * 86400 then r.bucket = b.label end end
      end

      R.qty, R.items = R.qty + h.qty, R.items + 1
      if not r.cost then R.costUnknownQty, R.costUnknownItems = R.costUnknownQty + h.qty, R.costUnknownItems + 1 end
      if not r.value then R.unpricedQty, R.unpriced = R.unpricedQty + h.qty, R.unpriced + 1 end
      if r.counted then
        R.counted = R.counted + 1
        R.cost, R.value, R.market = R.cost + r.cost, R.value + r.value, R.market + r.marketValue
        R.unrealised = R.unrealised + r.unrealised
      else
        R.uncounted, R.uncountedQty = R.uncounted + 1, R.uncountedQty + h.qty
      end
      local w = r.value or r.cost
      if w and w > 0 and r.days then
        wSum, wDays = wSum + w, wDays + w * r.days
        if r.inferred then wInferred = wInferred + w end
      end

      -- Per character.
      for _, e in ipairs(r.chars) do
        local cr = charBy[e.char]
        if not cr then
          cr = { char = e.char, qty = 0, items = 0, cost = 0, value = 0, market = 0, unrealised = 0, costUnknownQty = 0,
            unpricedQty = 0, w = 0, wd = 0 }
          charBy[e.char] = cr; R.chars[#R.chars + 1] = cr
        end
        cr.qty, cr.items = cr.qty + e.qty, cr.items + 1
        local cc = r.unitCost and round(r.unitCost * e.qty)
        local cv, cl
        if p then cv, cl = p.net * e.qty, p.latest * e.qty end
        if not cc then cr.costUnknownQty = cr.costUnknownQty + e.qty end
        if not cv then cr.unpricedQty = cr.unpricedQty + e.qty end
        if cc and cv then
          cr.cost, cr.value, cr.market = cr.cost + cc, cr.value + cv, cr.market + cl
          cr.unrealised = cr.unrealised + cv - cc
        end
        local cw = cv or cc
        if cw and cw > 0 and r.days then cr.w, cr.wd = cr.w + cw, cr.wd + cw * r.days end
      end
      R.rows[#R.rows + 1] = r
    end
  end
  if wSum > 0 then R.turnDays, R.inferredShare = wDays / wSum, wInferred / wSum end
  for _, cr in ipairs(R.chars) do
    if cr.w > 0 then cr.turnDays = cr.wd / cr.w end
    cr.w, cr.wd = nil, nil
  end
  CP.Sort(R.rows, "value", false)
  table.sort(R.chars, function(a, b)
    if a.value ~= b.value then return a.value > b.value end
    if a.cost ~= b.cost then return a.cost > b.cost end
    return a.char < b.char
  end)
  return R
end

-- Sort item rows in place by a field (value, days, atRisk, held, ...), nil values last whichever the direction;
-- ties by name. "value" falls back to the cost for unpriced items.
function CP.Sort(rows, key, asc)
  local function get(r)
    if key == "value" then return r.value or r.cost end
    return r[key]
  end
  table.sort(rows, function(a, b)
    local x, y = get(a), get(b)
    if x ~= y then
      if x == nil then return false end
      if y == nil then return true end
      if type(x) == "string" then x, y = x:lower(), y:lower() end
      if x ~= y then if asc then return x < y end return x > y end
    end
    return tostring(a.itemName or a.itemID) < tostring(b.itemName or b.itemID)
  end)
  return rows
end

-- Compute for the UI: one value per data version and view (character, filters), rebuilt when the inventory snapshot,
-- the price data (History.Stamp: a scan, a recorded candle) or the hour moves (shared and read-only).
function CP.Cached(db, char, now, extra)
  local key = table.concat({ "cap", tostring(char), tostring(extra and extra.search), tostring(extra and extra.tagMatch),
    tostring(extra and extra.realm) }, "|")
  local slot = A.Data.Memo(db, key, function() return {} end)
  local stamp = table.concat({ tostring(A.Inventory.Stamp()), tostring(A.History.Stamp()), tostring(math.floor(now / 3600)) }, "|")
  if slot.stamp ~= stamp then slot.stamp, slot.value = stamp, CP.Compute(db, char, now, extra) end
  return slot.value
end

-- "~14 days" (nil: "-"), "<1 day" under a day; short: "~14 d", "<1 d".
function CP.DaysText(d, short)
  if not d then return "-" end
  if d < 1 then return short and L["<1d"] or L["<1 day"] end
  local n = round(d)
  if short then return "~" .. L["%sd"]:format(n) end
  return "~" .. (n == 1 and L["%s day"] or L["%s days"]):format(n)
end

-- Ledger page line (Net worth panel): "Stock 1,234g (cost 900g) - ~14 days to turn", over counted items (value
-- after the cut and cost both known), with "N of M items" when some are not counted. nil when nothing is held.
function CP.Summary(R, fmt)
  if not R or R.qty == 0 then return nil end
  fmt = fmt or U.CoinsShort
  local function items(n) return (n == 1 and L["%s item"] or L["%s items"]):format(n) end
  if (R.counted or 0) == 0 then return L["Stock: %s, no price and cost known"]:format(items(R.items)) end
  local s = L["Stock %s (cost %s"]:format(fmt(R.value), fmt(R.cost))
    .. ((R.uncounted or 0) > 0 and (", " .. L["%s of %s"]:format(R.counted, items(R.items))) or "") .. ")"
  if R.turnDays then s = s .. " - " .. L["%s to turn"]:format(CP.DaysText(R.turnDays)) end
  return s
end
