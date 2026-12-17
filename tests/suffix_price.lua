-- FAL-350, FAL-539: random-suffix gear is priced from its own Auctionator key ("gr:<id>:<suffix>"), never the item
-- id's, which holds the cheapest listing of any suffix, nor another suffix's: each version is an item of its own, and
-- one without prices of its own has no AH price. Covers History.DBKeyForItem / HomePriceOf / VersionKey, the bag
-- verdict and bag rows, the tooltip verdict cache, the Sniper's per-listing value, Posting's market price, the chat
-- price check, net worth, Capital, aging stock, Flips, loot and purchases.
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
  eq(H.DBKeyForItem(OWL), GR_NONE, "a suffix without prices: still its own key, never the item id's")
  eq(H.DBKeyForItem(PLAIN), BASE, "no suffix: the item id's key")
  eq(H.DBKeyForItem(ID), BASE, "an item id: its key")
  -- through a wrapper, so next's sources (no HomePriceOf) fail these checks rather than stop the file
  local function homePriceOf(id, link) return H.HomePriceOf and H.HomePriceOf(id, link) end
  eq(homePriceOf(ID, BEAR), 50000, "home price of the Bear version")
  eq(homePriceOf(ID, OWL), nil, "a suffix without prices: no home price, not the item id's 520")
  eq(homePriceOf(ID), 520, "no link: the item id's price")
  eq(H.AuctionAge(GR), 0, "age of one price key: from its scan days")
  Auctionator.Utilities.DBKeyFromLink = function() end -- the item is not loaded: no answer yet
  eq(H.DBKeyForItem(BEAR), BASE, "no answer from Auctionator: the item id's key")
  Auctionator.Utilities.DBKeyFromLink = function() error("changed") end
  eq(H.DBKeyForItem(BEAR), BASE, "a failing DBKeyFromLink: the item id's key")
  -- Forever links carry the suffix as a bonus ID: Auctionator's SuffixBonusIDs maps it to the key's index, so the version
  -- is known before the client has loaded the item (DBKeyFromLink still failing here)
  local FOREVER = "|cff1eff00|Hitem:7455::::::::21:1489:::1:12691::::::|h[Knight's Legguards of the Owl]|h|r"
  local FOREVER2 = "|cff1eff00|Hitem:7455::::::::21:1489:::2:5240:12747::::::|h[Knight's Legguards]|h|r"
  Auctionator.Utilities.SuffixBonusIDs = { [12691] = 4, [12747] = 32 }
  eq(H.VersionKey(FOREVER), "gr:7455:4", "a suffix bonus ID gives the version key")
  eq(H.VersionKey(FOREVER2), "gr:7455:32", "the suffix bonus ID after another bonus ID")
  eq(H.DBKeyForItem(FOREVER), "gr:7455:4", "and the price key, with no answer from DBKeyFromLink")
  eq(homePriceOf(ID, FOREVER), nil, "that version has no prices: none, not the item id's")
  eq(H.VersionKey("|cff1eff00|Hitem:7455::::::::21:1489:::1:5240::::::|h[Knight's Legguards]|h|r"), nil,
    "a bonus ID that is not a suffix: no version from it")
  -- two bonus IDs share a suffix name ("of Intellect" is 1 and 14): Auctionator keys gear by that name, so a bonus ID
  -- takes the index its name holds in SuffixesToLabel; a bonus ID that changes the base name keeps its own
  local INT1 = "|cff1eff00|Hitem:7455::::::::21:1489:::1:12688::::::|h[Knight's Legguards of Intellect]|h|r"
  local INT14 = "|cff1eff00|Hitem:7455::::::::21:1489:::1:12729::::::|h[Knight's Legguards of Intellect]|h|r"
  local U = Auctionator.Utilities
  U.SuffixBonusIDs = { [12688] = 1, [12729] = 14, [12691] = 4 }
  U.SuffixLabels = { [1] = "of Intellect", [4] = "of the Owl", [14] = "of Intellect" }
  U.SuffixesToLabel = { ["of Intellect"] = 14, ["of the Owl"] = 4 }
  eq(H.VersionKey(INT1), "gr:7455:14", "a shared suffix name: the index Auctionator keeps for that name")
  eq(H.VersionKey(INT14), "gr:7455:14", "the other bonus ID of that name: the same key")
  U.SuffixesExtraChecks = { 12688 }
  eq(H.VersionKey(INT1), "gr:7455:1", "a bonus ID that changes the base name keeps its own index")
  U.SuffixLabels, U.SuffixesToLabel, U.SuffixesExtraChecks = nil, nil, nil
  U.DBKeyFromLink = function(link, cb) cb({ "gr:7455:7", "7455" }) end
  eq(H.VersionKey(FOREVER), "gr:7455:7", "Auctionator's own answer wins over the bonus ID")
  Auctionator.Utilities.SuffixBonusIDs = nil
  Auctionator.Utilities.DBKeyFromLink = function(link, cb) cb(keysOf(link)) end

  -- ## the bag verdict: the Bear version sells on the AH; the Owl has no AH price of its own, so vendor
  local adb = A.DB.Get()
  local v = SA.Evaluate({ itemID = ID, link = BEAR }, SA.Context(adb, NOW, "faction"))
  eq(v and v.best, "ah", "suffix gear priced from its own key: AH")
  eq(v and v.options.ah and v.options.ah.price, 50000, "the Bear version's market value")
  v = SA.Evaluate({ itemID = ID, link = OWL }, SA.Context(adb, NOW, "faction"))
  eq(v and v.best, "vendor", "a suffix without prices: vendor")
  eq(v and v.options.ah, nil, "and no AH option: neither the item id's nor the Bear's price stands in")

  -- ## the tooltip verdict is cached per version, not per item id
  local tb = SA.ForItem({ itemID = ID, link = BEAR, flags = {}, held = "bags" }, NOW)
  local to = SA.ForItem({ itemID = ID, link = OWL, flags = {}, held = "bags" }, NOW)
  eq(type(tb) == "table" and tb.best, "ah", "tooltip: Bear version AH")
  eq(type(to) == "table" and to.best, "vendor", "tooltip: the Owl version right after it is not served the Bear's verdict")

  -- ## bag rows: each version its own row, a version without prices too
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
  table.sort(rows, function(a, b) if a.action ~= b.action then return a.action < b.action end return a.link < b.link end)
  eq(#rows, 3, "three rows: the Bear version, the plain item and the Owl version")
  eq(rows[1] and rows[1].action, "ah", "Bear row: AH"); eq(rows[1] and rows[1].count, 2, "both Bear copies")
  eq(rows[1] and rows[1].link, BEAR, "Bear row link")
  eq(rows[2] and rows[2].link, OWL, "Owl row"); eq(rows[2] and rows[2].count, 1, "only the Owl copy")
  eq(rows[2] and rows[2].action, "vendor", "Owl row: vendor")
  eq(rows[3] and rows[3].link, PLAIN, "plain row"); eq(rows[3] and rows[3].count, 1, "only the plain copy")
  eq(A.API.v1.GetMarketValue(BEAR), 50000, "addon API: a link's market value is its version's")
  eq(A.API.v1.GetMarketValue(OWL), nil, "addon API: a version without prices has none")
  eq(A.API.v1.GetMarketValue(ID), 520, "addon API: an id's is the item id's")

  -- a SkillUp route's hold folds back into its own version's row when the marks change (Regroup), never into another version's
  local saveRoute = A.SkillUp.RouteHold
  local held = 2
  A.SkillUp.RouteHold = function() return held, "Tailoring", 150 end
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
  A.SkillUp.RouteHold = saveRoute
  C_Container, SA.after, SA.BATCH, SA.listeners = saveC, realAfter, realBatch, realListeners

  -- ## Posting's market price and the chat price check read the link's version
  eq(A.Posting.Market(ID, BEAR), 50000, "post market price of the Bear version")
  eq(A.Posting.Market(ID, OWL), nil, "post market price of a version without prices: none")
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
    { itemLink = OWL, buyoutAmount = 250, quantity = 1, auctionID = 4 },    -- no Owl price: no value to judge it by
  }
  SN.Start({ ID }); SN.Step()
  A.Events.Dispatch("ITEM_SEARCH_RESULTS_UPDATED", { itemID = ID })
  local hits = {}
  for _, h in ipairs(SN.Hits()) do hits[h.auctionID] = h end
  eq(hits[1] ~= nil, true, "a Bear listing at 20000 is a hit against the Bear value")
  eq(hits[1] and hits[1].value, 50000, "its value: the Bear version's")
  eq(hits[2], nil, "a Bear listing above half its value: no hit")
  eq(hits[3] and hits[3].value, 520, "a plain listing: the item id's value")
  eq(hits[4], nil, "a suffix without prices: no hit, the item id's value never stands in")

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

  -- # FAL-358: held stock, Capital, Results, Flips, loot and purchases price random-suffix gear at its own version
  eq(H.VersionKey and H.VersionKey(BEAR), GR, "version key of the Bear link")
  eq(H.VersionKey and H.VersionKey(OWL), GR_NONE, "version key of a suffix nobody priced")
  eq(H.VersionKey and H.VersionKey(PLAIN), nil, "no version key without a suffix")
  eq(H.VersionKey and H.VersionKey(ID), nil, "no version key for an item id")
  eq(H.PriceKey and H.PriceKey(ID, GR), GR, "a version with prices is priced at its own key")
  eq(H.PriceKey and H.PriceKey(ID, GR_NONE), GR_NONE, "a version without prices: still its own key")
  local CH, I, M = A.Util.Char(), A.Inventory, A.Market

  -- ## the bag scan keeps the versions; a snapshot that only changes them bumps the stamp
  fresh(); local db0 = A.DB.Get()
  local slots = { [0] = { { itemID = ID, stackCount = 1, hyperlink = BEAR }, { itemID = ID, stackCount = 1, hyperlink = OWL },
    { itemID = ID, stackCount = 1, hyperlink = PLAIN } } }
  local counts, versions = A.InventoryRecorder.Count({ 0 }, function(b) return slots[b] and #slots[b] or 0 end,
    function(b, s) return slots[b][s] end)
  eq(counts[ID], 3, "bag count of the item, every version")
  eq(versions and versions[ID] and versions[ID][GR], 1, "bag scan: the Bear version")
  eq(versions and versions[ID] and versions[ID][GR_NONE], 1, "bag scan: the Owl version")
  I.Set(db0, CH, "bags", counts, NOW, versions)
  local stored = db0.inv[CH].versions and db0.inv[CH].versions.bags
  eq(stored and stored[ID] and stored[ID][GR], 1, "the snapshot keeps the Bear version")
  local stamp = I.Stamp()
  I.Set(db0, CH, "bags", counts, NOW, versions)
  eq(I.Stamp(), stamp, "the same snapshot again: no new stamp")
  I.Set(db0, CH, "bags", counts, NOW, { [ID] = { [GR] = 2 } })
  eq(I.Stamp() ~= stamp, true, "a snapshot whose versions changed: a new stamp")
  I.Set(db0, CH, "bags", counts, NOW, versions)

  -- ## net worth: the Bear at its version's price, the plain one at the item id's, the Owl unpriced
  local function held(key) return M.HeldValue(tostring(key), NOW, db0) end
  eq((held(GR) or 0) > (held(BASE) or 0), true, "the Bear's after-cut value is above the item id's")
  eq(held(GR_NONE), nil, "the Owl has no value of its own")
  local worth, unpricedN = I.Value(db0, CH, held, NOW)
  eq(worth, held(GR) + held(BASE), "net worth prices each version at its own price, the Owl at none")
  eq(unpricedN, 1, "the Owl counts as unpriced")
  local oldInv = { [CH] = { t = {}, bags = { [ID] = 3 } } }
  eq((I.Value({ inv = oldInv, postings = {} }, CH, held, NOW)), 3 * held(BASE), "a snapshot without versions: the item id's price")
  eq((I.Value(db0, CH, function(key) return ({ [ID] = 400 })[key] end, NOW)), 400, "versions without a value of their own: none, only the plain one counts")

  -- ## Stats > Capital and Results' aging stock
  local values = { [ID] = 520, [GR] = 50000 }
  local function valueOf(key) return values[key] end
  db0.loot = { { t = NOW - 30 * 86400, char = CH, itemID = ID, qty = 1, source = "mob", vk = GR },
    { t = NOW - 29 * 86400, char = CH, itemID = ID, qty = 1, source = "mob" },
    { t = NOW - 28 * 86400, char = CH, itemID = ID, qty = 1, source = "mob", vk = GR_NONE } }
  local function capOpts() return { valueOf = valueOf, latestOf = valueOf,
    costOf = function() return 100, "manual" end, nameOf = function() return "Knight's Legguards" end } end
  local function byVersion(rows)
    local out = {}
    for _, r in ipairs(rows) do out[r.bound and "bound" or r.vk or "plain"] = r end
    return out
  end
  local C = A.Capital.Compute(db0, nil, NOW, nil, capOpts())
  local cut = C.cut
  local function net(v) return v - math.floor(v * cut) end
  local rows = byVersion(C.rows)
  eq(#C.rows, 3, "Capital: a row per version held, each an item of its own")
  eq(rows.plain and rows.plain.held, 1, "Capital: the plain item's row holds its own unit")
  eq(rows[GR] and rows[GR].held, 1, "Capital: the Bear's row")
  eq(rows[GR_NONE] and rows[GR_NONE].held, 1, "Capital: the Owl's row")
  eq(rows[GR_NONE] and rows[GR_NONE].value, nil, "Capital: the Owl has no price, so the row is not priced from the item id")
  eq(rows.plain and rows.plain.value, net(520), "Capital: the plain item keeps its value")
  eq(C.unpricedQty, 1, "Capital: the Owl's unit is unpriced")
  values[GR_NONE] = 3000
  C = A.Capital.Compute(db0, nil, NOW, nil, capOpts())
  rows = byVersion(C.rows)
  eq(rows[GR_NONE] and rows[GR_NONE].value, net(3000), "Capital: the Owl at its own price")
  eq(rows[GR] and rows[GR].marketValue, 50000, "Capital: market value, each version at its price")
  eq(C.value, net(50000) + net(3000) + net(520), "Capital: value after the cut, each version at its price")
  eq(C.chars[1] and C.chars[1].value, net(50000) + net(3000) + net(520), "Capital: the character's value")
  local function aging() return A.Results.Aging(db0, nil, NOW, nil, { valueOf = valueOf, nameOf = function() return "Knight's Legguards" end }) end
  local ag = aging()
  local agRows = byVersion(ag.rows)
  eq(#ag.rows, 3, "aging: a row per version")
  eq(ag.qty, 3, "aging: three units from the loot, the plain loot capped at the unit held")
  eq(ag.value, 50000 + 3000 + 520, "aging: the Bear and the Owl at their own prices, the plain one at the item id's")
  values[GR_NONE] = nil
  ag = aging()
  agRows = byVersion(ag.rows)
  eq(agRows[GR_NONE] and agRows[GR_NONE].value, nil, "aging: an Owl without a price leaves the row unpriced, not at the item id's")
  eq(agRows.plain and agRows.plain.value, 520, "aging: the plain row keeps its price")
  eq(ag.unpriced, 1, "aging: the row counts as unpriced")
  -- FAL-551: a worn Bear is soulbound; the recorder keeps versions for free units only, so the snapshot holds the Owl's
  -- version, the plain unit and one bound unit. Capital and aging give the bound unit a row of its own at the vendor
  -- price, uncut, never at the item id's AH price (I.Split would have priced it as a plain unit) nor the Bear's
  values[GR_NONE] = 3000
  I.Set(db0, CH, "bags", counts, NOW, { [ID] = { [GR_NONE] = 1 } }, { [ID] = 1 })
  local function vendorOf(id) return id == ID and 500 or nil end
  local function boundOpts(vend)
    local o = capOpts()
    o.vendorOf = vend
    return o
  end
  C = A.Capital.Compute(db0, nil, NOW, nil, boundOpts(vendorOf))
  rows = byVersion(C.rows)
  eq(#C.rows, 3, "Capital: the plain item, the Owl and the bound unit, no Bear row")
  eq(rows.bound and rows.bound.held, 1, "Capital: the bound unit in a row of its own")
  eq(rows.bound and rows.bound.vk, nil, "Capital: the bound row is no version")
  eq(rows.bound and rows.bound.value, 500, "Capital: the bound unit at the vendor price, uncut")
  eq(rows.bound and rows.bound.days, nil, "Capital: a bound unit never sells on the AH: no days to sell")
  eq(rows.bound and rows.bound.breakEven, nil, "Capital: nor a break-even")
  eq(rows.bound and rows.bound.age, 30 * 86400, "Capital: the bound row ages from the Bear loot the free units leave")
  eq(rows[GR_NONE] and rows[GR_NONE].value, net(3000), "Capital: the Owl next to it keeps its own price")
  eq(rows.plain and rows.plain.value, net(520), "Capital: the plain unit keeps the item id's")
  eq(C.value, net(3000) + net(520) + 500, "Capital: the bound unit at the vendor price, uncut; the Owl and the plain one at theirs")
  eq(C.chars[1] and C.chars[1].value, net(3000) + net(520) + 500, "Capital: the character's value")
  C = A.Capital.Compute(db0, nil, NOW, nil, boundOpts(function() return nil end))
  rows = byVersion(C.rows)
  eq(rows.bound and rows.bound.value, nil, "Capital: a bound unit without a vendor price is unpriced, not at the AH price")
  eq(C.unpricedQty, 1, "Capital: it counts as unpriced")
  ag = A.Results.Aging(db0, nil, NOW, nil, { valueOf = valueOf, vendorOf = vendorOf, nameOf = function() return "Knight's Legguards" end })
  agRows = byVersion(ag.rows)
  eq(#ag.rows, 3, "aging: the plain item, the Owl and the bound unit")
  eq(agRows.bound and agRows.bound.qty, 1, "aging: the bound unit from the Bear loot no free unit holds")
  eq(agRows.bound and agRows.bound.value, 500, "aging: the bound unit at the vendor price")
  eq(ag.value, 3000 + 520 + 500, "aging: the bound unit at the vendor price, the others at theirs")
  ag = A.Results.Aging(db0, nil, NOW, nil, { valueOf = valueOf, vendorOf = function() return nil end, nameOf = function() return "Knight's Legguards" end })
  agRows = byVersion(ag.rows)
  eq(agRows.bound and agRows.bound.value, nil, "aging: a bound unit without a vendor price leaves its row unpriced, not at the AH price")
  eq(ag.unpriced, 1, "aging: only the bound row is unpriced")
  eq((I.Value(db0, CH, valueOf, NOW, nil, vendorOf)), 3000 + 520 + 500, "net worth: the same units at the same prices")
  -- a plain lot of two bought 40 days ago: the free plain unit takes one, the bound unit (bought, then worn) the other
  db0.loot = {}
  db0.purchases = { { id = A.DB.NextId(), t = NOW - 40 * 86400, itemID = ID, itemName = "Knight's Legguards", qty = 2,
    price = 2000, unit = 1000, char = CH, house = "R-A" } }
  ag = A.Results.Aging(db0, nil, NOW, nil, { valueOf = valueOf, vendorOf = vendorOf, nameOf = function() return "Knight's Legguards" end })
  agRows = byVersion(ag.rows)
  eq(agRows.plain and agRows.plain.qty, 1, "aging: the lot covers the free plain unit")
  eq(agRows.bound and agRows.bound.qty, 1, "aging: what the free units leave of the lot is the bound unit")
  eq(agRows.bound and agRows.bound.cost, 1000, "aging: at the lot's unit cost")
  eq(agRows.bound and agRows.bound.value, 500, "aging: and the vendor price")
  eq(agRows.bound and agRows.bound.sources, "bought", "aging: bought")
  db0.purchases = {}
  I.Set(db0, CH, "bags", counts, NOW, versions)
  values[GR_NONE] = nil
  db0.loot = {}

  -- ## Flips: an open lot bought as a Bear is valued at the Bear's price
  fresh(); db0 = A.DB.Get()
  db0.purchases[1] = { id = A.DB.NextId(), t = NOW - 86400, itemID = ID, itemName = "Knight's Legguards", qty = 1,
    price = 10000, unit = 10000, char = CH, house = "R-A", link = BEAR, vk = GR }
  db0.purchases[2] = { id = A.DB.NextId(), t = NOW - 86400, itemID = ID, itemName = "Knight's Legguards", qty = 1,
    price = 300, unit = 300, char = CH, house = "R-A" }
  local F = A.Flips.Compute(db0, "all", nil, NOW, { valueOf = valueOf })
  local lotValue = {}
  for _, p in ipairs(F.open) do lotValue[p.link or "none"] = p.value end
  eq(lotValue[BEAR], 50000, "open lot bought as a Bear: the Bear's value")
  eq(lotValue.none, 520, "open lot without a link: the item id's value")

  -- ## gold per hour: looted Bear at the Bear's price, the Owl at none
  db0.loot = { { t = NOW - 60, char = CH, itemID = ID, qty = 1, source = "mob", vk = GR },
    { t = NOW - 50, char = CH, itemID = ID, qty = 1, source = "mob", vk = GR_NONE } }
  local gph = A.Sessions.GoldPerHour(db0, { start = NOW - 3600, stop = NOW, char = CH }, nil, NOW)
  eq(gph.itemValue, 50000, "session loot: the Bear at its price, the Owl not priced from the item id")
  eq(A.Sessions.DefaultPrice(ID, GR), 50000, "default price of the Bear version")
  eq(A.Sessions.DefaultPrice(ID, GR_NONE), nil, "default price of an unpriced version: none")

  -- ## the loot window records the slot's version
  do
    local saved = { GetNumLootItems, GetLootSlotType, GetLootSlotLink, GetLootSlotInfo, GetLootSourceInfo, UnitExists }
    fresh(); db0 = A.DB.Get()
    function GetNumLootItems() return 1 end
    function GetLootSlotType() return 1 end
    function GetLootSlotLink() return BEAR end
    function GetLootSlotInfo() return "icon", "name", 1 end
    function GetLootSourceInfo() return "Creature-0-1-2-3-4-5", 1 end
    function UnitExists() return false end
    A.CaptureRec.Reset()
    A.Events.Dispatch("LOOT_READY")
    A.Events.Dispatch("LOOT_SLOT_CLEARED", 1)
    local last = db0.loot[#db0.loot]
    eq(last and last.vk, GR, "the loot record keeps the Bear version")
    GetNumLootItems, GetLootSlotType, GetLootSlotLink, GetLootSlotInfo, GetLootSourceInfo, UnitExists = unpack(saved)
    A.CaptureRec.Reset()
  end
  local _, _, chatLink = A.Loot.ParseChat("You receive loot: " .. BEAR .. ".")
  eq(chatLink, BEAR, "the chat loot line gives its link")

  -- ## a Sniper purchase's market price is its version's
  fresh(); db0 = A.DB.Get()
  local tag = { score = 1 }
  A.Purchase.StashSnipe(ID, tag, BEAR)
  A.Events.Dispatch("ITEM_PURCHASED", ID)
  local pend = db0.pendingPurchase[#db0.pendingPurchase]
  eq(pend and pend.mkt, 50000, "purchase event: the Bear's market price")
  eq(pend and pend.link, BEAR, "purchase event keeps the hit's link")
  eq(tag.link, nil, "the saved tag does not carry the link")
  local rec = A.Purchase.Record({ itemName = "Knight's Legguards", qty = 1, price = 20000, t = time(), itemID = ID })
  eq(rec.link, BEAR, "purchase record takes the event's link"); eq(rec.mkt, 50000, "and its market price")
  A.Events.Dispatch("ITEM_PURCHASED", ID)
  pend = db0.pendingPurchase[#db0.pendingPurchase]
  eq(pend and pend.mkt, 520, "a purchase outside the Sniper: the item id's market price")

  -- The Sniper buys an Owl, then a Bear; both invoices are read later. Each record takes its own version's event,
  -- not the newest one of the item id.
  fresh(); db0 = A.DB.Get()
  A.Purchase.StashSnipe(ID, { score = 1 }, OWL); A.Events.Dispatch("ITEM_PURCHASED", ID)
  A.Purchase.StashSnipe(ID, { score = 1 }, BEAR); A.Events.Dispatch("ITEM_PURCHASED", ID)
  local owl = A.Purchase.Record({ itemName = "Knight's Legguards of the Owl", qty = 1, price = 300, t = time(), itemID = ID, link = OWL })
  eq(owl.mkt, nil, "the Owl invoice: the Owl purchase's market price (none of its own), not the newer Bear's")
  eq(owl.link, OWL, "and its own link")
  local bear = A.Purchase.Record({ itemName = "Knight's Legguards of the Bear", qty = 1, price = 20000, t = time(), itemID = ID, link = BEAR })
  eq(bear.mkt, 50000, "the Bear invoice: the Bear purchase's market price")
  -- Only another version's event: none of its market price
  fresh(); db0 = A.DB.Get()
  A.Purchase.StashSnipe(ID, { score = 1 }, BEAR); A.Events.Dispatch("ITEM_PURCHASED", ID)
  owl = A.Purchase.Record({ itemName = "Knight's Legguards of the Owl", qty = 1, price = 300, t = time(), itemID = ID, link = OWL })
  eq(owl.mkt, nil, "an Owl invoice with only a Bear purchase event: no market price")
  eq(owl.link, OWL, "the invoice's own link")
  -- An invoice without a link still takes the newest event
  local plain = A.Purchase.Record({ itemName = "Knight's Legguards", qty = 1, price = 300, t = time(), itemID = ID })
  eq(plain.mkt, 50000, "an invoice without a link: the newest event's market price")

  Auctionator, GetItemInfo, C_Item, A.History = saveA, saveInfo, saveCItem, live
  fresh(); A.Data.Changed(); A.ItemStats.Invalidate()
end
