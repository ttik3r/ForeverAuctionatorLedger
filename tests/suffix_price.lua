-- FAL-350: random-suffix gear is priced from its own Auctionator key ("gr:<id>:<suffix>"), not the item id's, which
-- holds the cheapest listing of any suffix. Without data for the suffix the item id's price stands in, flagged
-- inexact. Covers History.DBKeyForItem / HomePriceOf, the bag verdict and bag rows, the tooltip verdict cache, the
-- Sniper's per-listing value, Posting's market price and the chat price check.
-- Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local SA, SN = A.SellAdvisor, A.Sniper
  local ID = 7455
  local BEAR = "|cff1eff00|Hitem:7455::::::-12:::|h[Knight's Legguards of the Bear]|h|r"
  local OWL = "|cff1eff00|Hitem:7455::::::-99:::|h[Knight's Legguards of the Owl]|h|r" -- a suffix nobody priced
  local PLAIN = "|cff1eff00|Hitem:7455::::::::|h[Knight's Legguards]|h|r"
  local BASE, GR, GR_NONE = "7455", "gr:7455:12", "gr:7455:99"

  -- a pristine adapter: earlier tests replace functions on A.History and never restore them
  local live = A.History
  dofile("ForeverAuctionatorLedger/Source/Integration/AuctionatorHistory.lua")
  local H = A.History

  -- Auctionator: the item id's key at 520 (any suffix's cheapest listing, near the 500 vendor price), the Bear suffix's
  -- own key at 50000, five days of history each
  local day0 = NOW - 100 * 86400
  local today = math.floor((NOW - day0) / 86400)
  local db = {}
  local function entry(price)
    local e = { m = price, h = {}, l = {}, a = {} }
    for d = today - 4, today do e.h[tostring(d)], e.l[tostring(d)], e.a[tostring(d)] = price, price, 5 end
    return e
  end
  db[BASE], db[GR] = entry(520), entry(50000)
  local function keysOf(link)
    if link:find("of the Bear", 1, true) then return { GR, BASE } end
    if link:find("of the Owl", 1, true) then return { GR_NONE, BASE } end
    return { link:match("item:(%d+)") }
  end
  local saveA, saveInfo, saveCItem = Auctionator, GetItemInfo, C_Item
  Auctionator = {
    API = { v1 = {
      GetAuctionPriceByItemID = function(_, id) return db[tostring(id)] and db[tostring(id)].m end,
      IsAuctionDataExactByItemLink = function(_, link) return db[keysOf(link)[1]] ~= nil end,
    } },
    Database = { db = db,
      GetPrice = function(self, k) return db[k] and db[k].m end,
      GetPriceHistory = function(self, k)
        local out, e = {}, db[k]
        if e then for d, v in pairs(e.l) do out[#out + 1] = { rawDay = tonumber(d), minSeen = v, maxSeen = e.h[d], available = e.a[d] } end end
        return out
      end,
      GetPriceAge = function(self, k)
        local e, last = db[k], nil
        for d in pairs(e and e.h or {}) do if not last or tonumber(d) > last then last = tonumber(d) end end
        return last and today - last
      end },
    Constants = { SCAN_DAY_0 = day0 },
    Utilities = {
      BasicDBKeyFromLink = function(link) return link:match("item:(%d+)") end,
      DBKeyFromLink = function(link, cb) cb(keysOf(link)) end,
    },
  }
  local function info(item)
    local name = type(item) == "string" and item:match("%[(.-)%]") or "Knight's Legguards"
    return name, type(item) == "string" and item or PLAIN, 2, 30, 25, "Armor", "Leather", 1, "INVTYPE_LEGS", 1, 500, 4, 2
  end
  GetItemInfo, C_Item = info, { GetItemInfo = info }
  fresh(); A.Data.Changed(); H.Bump(); A.ItemStats.Invalidate()

  -- ## the price key
  eq(H.DBKeyForItem(BEAR), GR, "a suffix Auctionator has prices for: its own key")
  eq(H.DBKeyForItem(OWL), BASE, "a suffix without prices: the item id's key")
  eq(H.DBKeyForItem(PLAIN), BASE, "no suffix: the item id's key")
  eq(H.DBKeyForItem(ID), BASE, "an item id: its key")
  eq(H.IsExact(BEAR), true, "the suffix's own price is exact"); eq(H.IsExact(OWL), false, "the stand-in is not")
  -- through a wrapper, so next's sources (no HomePriceOf) fail these checks rather than stop the file
  local function homePriceOf(id, link) return H.HomePriceOf and H.HomePriceOf(id, link) end
  eq(homePriceOf(ID, BEAR), 50000, "home price of the Bear version"); eq(homePriceOf(ID, OWL), 520, "stand-in price")
  eq(homePriceOf(ID), 520, "no link: the item id's price")
  eq(H.AuctionAge(GR), 0, "age of one price key: from its scan days")
  Auctionator.Utilities.DBKeyFromLink = function() end -- the item is not loaded: no answer yet
  eq(H.DBKeyForItem(BEAR), BASE, "no answer from Auctionator: the item id's key")
  Auctionator.Utilities.DBKeyFromLink = function() error("changed") end
  eq(H.DBKeyForItem(BEAR), BASE, "a failing DBKeyFromLink: the item id's key")
  Auctionator.Utilities.DBKeyFromLink = function(link, cb) cb(keysOf(link)) end

  -- ## the bag verdict: the Bear version sells on the AH, the stand-in price says vendor
  local adb = A.DB.Get()
  local v = SA.Evaluate({ itemID = ID, link = BEAR }, SA.Context(adb, NOW, "faction"))
  eq(v and v.best, "ah", "suffix gear priced from its own key: AH")
  eq(v and v.options.ah and v.options.ah.price, 50000, "the Bear version's market value")
  eq(v and v.inexact, nil, "its own price: no inexact flag")
  v = SA.Evaluate({ itemID = ID, link = OWL }, SA.Context(adb, NOW, "faction"))
  eq(v and v.best, "vendor", "a suffix without prices: the item id's price, vendor")
  eq(v and v.inexact, true, "and flagged inexact")

  -- ## the tooltip verdict is cached per version, not per item id
  local tb = SA.ForItem({ itemID = ID, link = BEAR, flags = {}, held = "bags" }, NOW)
  local to = SA.ForItem({ itemID = ID, link = OWL, flags = {}, held = "bags" }, NOW)
  eq(type(tb) == "table" and tb.best, "ah", "tooltip: Bear version AH")
  eq(type(to) == "table" and to.best, "vendor", "tooltip: the Owl version right after it is not served the Bear's verdict")

  -- ## bag rows: each version its own row; a version without prices joins the item id's
  local queue = {}
  local realAfter, realBatch, realListeners = SA.after, SA.BATCH, SA.listeners
  SA.after = function(_, fn) queue[#queue + 1] = fn end
  local bag = {
    { itemID = ID, stackCount = 1, hyperlink = BEAR },
    { itemID = ID, stackCount = 1, hyperlink = PLAIN },
    { itemID = ID, stackCount = 1, hyperlink = BEAR },
    { itemID = ID, stackCount = 1, hyperlink = OWL },
  }
  local saveC = C_Container
  C_Container = { GetContainerNumSlots = function(b) return b == 0 and #bag or 0 end,
    GetContainerItemInfo = function(b, s) return b == 0 and bag[s] or nil end,
    GetContainerItemQuestInfo = function() return { isQuestItem = false } end }
  local got
  SA.listeners = {}
  SA.Subscribe(function(R) got = R end)
  SA.Scan()
  while #queue > 0 do table.remove(queue, 1)() end
  local rows = {}
  for _, g in ipairs(got and got.groups or {}) do
    for _, it in ipairs(g.items) do rows[#rows + 1] = { action = g.action, count = it.count, link = it.link } end
  end
  table.sort(rows, function(a, b) return a.action < b.action end)
  eq(#rows, 2, "two rows: the Bear version, and the rest priced from the item id")
  eq(rows[1] and rows[1].action, "ah", "Bear row: AH"); eq(rows[1] and rows[1].count, 2, "both Bear copies")
  eq(rows[1] and rows[1].link, BEAR, "Bear row link")
  eq(rows[2] and rows[2].action, "vendor", "item id row: vendor"); eq(rows[2] and rows[2].count, 2, "plain and Owl copies")
  eq(A.API.v1.GetMarketValue(BEAR), 50000, "addon API: a link's market value is its version's")
  eq(A.API.v1.GetMarketValue(ID), 520, "addon API: an id's is the item id's")

  -- a Targets hold folds back into its own version's row when the marks change (Regroup), never into another version's
  local saveHeld = A.Targets.Held
  local held = 2
  A.Targets.Held = function(_, _, n) return math.min(held, n) end
  bag = { { itemID = ID, stackCount = 1, hyperlink = BEAR }, { itemID = ID, stackCount = 3, hyperlink = OWL } }
  SA.Scan()
  while #queue > 0 do table.remove(queue, 1)() end
  local function units(R)
    local n = {}
    for _, it in ipairs(R and R.items or {}) do n[it.link] = (n[it.link] or 0) + it.count end
    return n
  end
  local n = units(got)
  eq(n[BEAR], 1, "held 2 of 4: the one Bear copy"); eq(n[OWL], 3, "and the three Owl copies, one of them held")
  held = 1
  SA.Regroup(adb)
  n = units(got)
  eq(n[BEAR], 1, "after Regroup: still one Bear copy"); eq(n[OWL], 3, "and three Owl copies, the held one back in its row")
  A.Targets.Held = saveHeld
  C_Container, SA.after, SA.BATCH, SA.listeners = saveC, realAfter, realBatch, realListeners

  -- ## Posting's market price and the chat price check read the link's version
  eq(A.Posting.Market(ID, BEAR), 50000, "post market price of the Bear version")
  eq(A.Posting.Market(ID), 520, "post market price without a link")
  local req = A.PriceCheck.Parse("!pc " .. BEAR)
  eq(req and req.link ~= nil and H.DBKeyForItem(req.link), GR, "price check keeps the link")

  -- ## Sniper: a listing is judged against its own version's value
  local savedAH, savedEnum = C_AuctionHouse, Enum
  local listings = {}
  C_AuctionHouse = {
    MakeItemKey = function(id) return { itemID = id } end,
    SendSearchQuery = function() end,
    IsThrottledMessageSystemReady = function() return true end,
    GetNumItemSearchResults = function() return #listings end,
    GetItemSearchResultInfo = function(_, i) return listings[i] end,
  }
  Enum = { AuctionHouseSortOrder = { Price = 4 } }
  A.Events.Dispatch("AUCTION_HOUSE_SHOW")
  SN.SetValueProvider(nil); SN.SetAgeProvider(function() return 0 end)
  SN.Add(ID, { pct = 0.5 }) -- the item id's threshold 260, the Bear version's 25000
  listings = {
    { itemLink = BEAR, buyoutAmount = 20000, quantity = 1, auctionID = 1 }, -- cheap for a Bear version
    { itemLink = BEAR, buyoutAmount = 30000, quantity = 1, auctionID = 2 }, -- above the Bear threshold
    { itemLink = PLAIN, buyoutAmount = 250, quantity = 1, auctionID = 3 },  -- under the item id's threshold
    { itemLink = OWL, buyoutAmount = 250, quantity = 1, auctionID = 4 },    -- no Bear price: the item id's
  }
  SN.Start({ ID }); SN.Step()
  A.Events.Dispatch("ITEM_SEARCH_RESULTS_UPDATED", { itemID = ID })
  local hits = {}
  for _, h in ipairs(SN.Hits()) do hits[h.auctionID] = h end
  eq(hits[1] ~= nil, true, "a Bear listing at 20000 is a hit against the Bear value")
  eq(hits[1] and hits[1].value, 50000, "its value: the Bear version's"); eq(hits[1] and hits[1].inexact, nil, "exact")
  eq(hits[2], nil, "a Bear listing above half its value: no hit")
  eq(hits[3] and hits[3].value, 520, "a plain listing: the item id's value")
  eq(hits[4] and hits[4].value, 520, "a suffix without prices: the item id's value"); eq(hits[4] and hits[4].inexact, true, "flagged")

  -- a version whose own price is older than the Sniper's age limit is no hit: the item's price is fresh, the Bear's not
  local saveBear = db[GR]
  db[GR] = entry(50000)
  local old = {}
  for d, p in pairs(db[GR].h) do old[tostring(tonumber(d) - SN.MaxAgeDays() - 10)] = p end
  db[GR].h, db[GR].l, db[GR].a = old, old, {}
  SN.SetAgeProvider(nil) -- History.AuctionAge: the item id's age unknown here (not a reason to skip), the key's from its days
  SN.Start({ ID }); SN.Step()
  A.Events.Dispatch("ITEM_SEARCH_RESULTS_UPDATED", { itemID = ID })
  hits = {}
  for _, h in ipairs(SN.Hits()) do hits[h.auctionID] = h end
  eq(hits[1], nil, "a stale Bear price: the cheap Bear listing is no hit")
  eq(hits[3] and hits[3].value, 520, "the plain listing is still judged against the item id's fresh price")
  db[GR] = saveBear
  SN.Remove(ID)
  A.Events.Dispatch("AUCTION_HOUSE_CLOSED")
  C_AuctionHouse, Enum = savedAH, savedEnum

  Auctionator, GetItemInfo, C_Item, A.History = saveA, saveInfo, saveCItem, live
  fresh(); A.Data.Changed(); A.ItemStats.Invalidate()
end
