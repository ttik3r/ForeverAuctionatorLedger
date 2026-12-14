-- FAL-540: each random-suffix version of gear is an item of its own in our trade records too. Covers the version a
-- record keeps (Versions.Of / Stamp through DB.Stamp, History.SuffixKey by name), the pass that fills old records
-- (Versions.Pass in frame slices, the "versions" migration step, manual costs moved to each version), units listed per
-- version, the sell curve and sell chance of a version, and posting matching that never pairs two versions.
-- Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local V = A.Versions
  local ID, SCROLL = 7455, 1181
  local OWL_N, BEAR_N, PLAIN_N = "Knight's Legguards of the Owl", "Knight's Legguards of the Bear", "Knight's Legguards"
  local OWL = "|cff1eff00|Hitem:7455::::::::21:1489:::1:12691::::::|h[" .. OWL_N .. "]|h|r"
  local BEAR = "|cff1eff00|Hitem:7455::::::::21:1489:::1:12988::::::|h[" .. BEAR_N .. "]|h|r" -- a bonus ID not in the table
  local PLAIN = "|cff1eff00|Hitem:7455::::::::21:1489:::::::::|h[" .. PLAIN_N .. "]|h|r"
  local GR_OWL, GR_BEAR = "gr:7455:4", "gr:7455:12"

  local live = A.History
  dofile("ForeverAuctionatorLedger/Source/Integration/AuctionatorHistory.lua")
  local H = A.History
  local saveA, saveCItem, saveTimer = Auctionator, C_Item, C_Timer
  local loaded = {} -- the item names the client has loaded
  Auctionator = {
    Constants = {},
    Utilities = {
      BasicDBKeyFromLink = function(link) return link:match("item:(%d+)") end,
      DBKeyFromLink = function() end, -- the item not loaded: no answer
      IsEquipment = function(classID) return classID == 4 end,
      SuffixBonusIDs = { [12691] = 2 },
      SuffixLabels = { "of Spirit", "of the Owl", "of the Bear" }, -- index -> name, a list as in Auctionator
      SuffixesToLabel = { ["of the Owl"] = 4, ["of the Bear"] = 12, ["of Spirit"] = 2 },
    },
  }
  local requested = {}
  C_Item = {
    GetItemInfoInstant = function(id) return id, "t", "s", "INVTYPE_LEGS", 1, id == ID and 4 or 0, 0 end,
    GetItemNameByID = function(id) return loaded[id] end,
    RequestLoadItemDataByID = function(id) requested[id] = true end,
  }
  C_Timer = nil

  -- ## the name rule (History.SuffixKey), Auctionator's: the suffix after the item's own name
  eq(H.SuffixKey(ID, OWL_N), nil, "the item's own name not loaded: can't tell yet")
  loaded[ID], loaded[SCROLL] = PLAIN_N, "Scroll of Spirit"
  eq(H.SuffixKey(ID, OWL_N), GR_OWL, "the Owl by its name")
  eq(H.SuffixKey(ID, BEAR_N), GR_BEAR, "the Bear by its name")
  eq(H.SuffixKey(ID, PLAIN_N), false, "the item's own name: no version")
  eq(H.SuffixKey(SCROLL, "Scroll of Spirit"), false, "not gear, though its name ends like a suffix")
  loaded[ID] = nil

  -- ## records keep their version from DB.Stamp
  fresh()
  local db = A.DB.Get()
  db.versionsPending = nil
  local function sale(name, link, t)
    return A.Match.RecordSale({ itemName = name, itemID = ID, link = link, qty = 1, gross = 1000, cut = 50,
      depositBack = 0, t = t or NOW })
  end
  eq(sale(OWL_N, OWL).vk, GR_OWL, "a sale with the Owl's link: from its suffix bonus ID, the item not loaded")
  local bear = sale(BEAR_N, nil)
  eq(bear.vk, nil, "a Bear sale without a link, the item's own name not loaded: no version yet")
  eq(db.versionsPending, true, "so the pass is due")
  local plain = sale(PLAIN_N, nil)
  eq(plain.vk, nil, "the plain item: no version")
  local p = A.Purchase.Record({ itemName = OWL_N, qty = 1, price = 300, t = NOW, itemID = ID, link = OWL })
  eq(p.vk, GR_OWL, "a purchase keeps its version")
  local other = A.DB.Stamp({ kind = "quest", amount = 5 })
  eq(other.vk, nil, "a record of no item: none")

  -- ## the pass fills what it can tell, asks for the rest, and gives up after V.TRIES logins
  V.Pass(db)
  eq(bear.vk, nil, "still unknown")
  eq(requested[ID], true, "the item's name is asked for")
  eq(db.versionsPending, true, "and the pass stays due")
  loaded[ID] = PLAIN_N
  local tv = A.Data.tradeVersion
  V.Pass(db, true)
  eq(bear.vk, GR_BEAR, "once the name is loaded, the Bear sale takes its version")
  eq(plain.vk, nil, "the plain sale keeps none")
  eq(db.versionsPending, nil, "nothing left: the pass is no longer due")
  eq(A.Data.tradeVersion > tv, true, "the trade caches see the change")

  loaded[ID] = nil
  local late = sale(BEAR_N, nil, NOW + 1)
  eq(db.versionsPending, true, "a new record it can't tell makes the pass due again")
  for _ = 1, V.TRIES do V.Pass(db, true) end
  eq(db.versionsPending, nil, "after V.TRIES looks it stops: the record counts as the item itself")
  eq(late.vk, nil, "and keeps no version")
  loaded[ID] = PLAIN_N

  -- ## old records, live and archived, through the migration step
  fresh()
  db = A.DB.Get()
  db.sales = { { itemName = OWL_N, itemID = ID, qty = 1, t = NOW - 100, char = "Hero-R" },
    -- a sale an earlier build paired with another version's posting: its link names the Bear, its mail the Owl
    { itemName = OWL_N, itemID = ID, link = BEAR, qty = 1, t = NOW - 90, char = "Hero-R" },
    { itemName = PLAIN_N, itemID = ID, link = PLAIN, qty = 1, t = NOW - 80, char = "Hero-R" } }
  db.failures = { { itemName = BEAR_N, itemID = ID, kind = "expired", qty = 1, t = NOW - 70, char = "Hero-R" } }
  db.postings = { [900] = { id = 900, itemID = ID, link = OWL, itemName = OWL_N, qty = 1, state = "sold", t = NOW - 200 } }
  db.archive = { ["2020-01"] = { sales = { { itemName = BEAR_N, itemID = ID, qty = 1, t = 1 } }, purchases = {},
    failures = {}, postings = {} } }
  db.applied.versions, db.versionsPending = nil, nil
  A.DB.Init() -- the login load: only the "versions" step is left to run
  db = A.DB.Get()
  eq(db.versionsPending, true, "the migration makes the pass due")
  V.Pass(db)
  eq(db.sales[1].vk, GR_OWL, "an old Owl sale by its name")
  eq(db.sales[2].vk, GR_OWL, "a sale whose link names another version: by its own name")
  eq(db.sales[3].vk, nil, "the plain item's sale: none")
  eq(db.failures[1].vk, GR_BEAR, "an old failure")
  eq(db.postings[900].vk, GR_OWL, "an old posting")
  eq(db.archive["2020-01"].sales[1].vk, GR_BEAR, "an archived sale")
  eq(db.versionsPending, nil, "all told")

  -- ## matching: a sale closes a posting of its own version only
  fresh()
  db = A.DB.Get()
  local char = A.Util.Char()
  local function posting(id, link, name, state)
    db.postings[id] = { id = id, itemID = ID, link = link, itemName = name, qty = 1, remaining = 1, unit = 1000,
      duration = 3, state = state or "open", t = NOW - 3600, char = char }
  end
  posting(1, OWL, OWL_N); posting(2, BEAR, BEAR_N)
  local s = sale(BEAR_N, nil)
  eq(s.postingId, 2, "the Bear sale closes the Bear posting, not the older Owl one")
  eq(s.link, BEAR, "and takes its link")
  eq(s.vk, GR_BEAR, "and its version")
  local f = A.Match.RecordFailure("expired", { itemName = PLAIN_N, itemID = ID, qty = 1, t = NOW })
  eq(f.postingId, nil, "a failure of the plain item takes no version's posting")
  eq(db.postings[1].state, "open", "the Owl posting stays open")
  -- an imported Auctionator post keeps only the item's own name: any version may close it
  db.postings[3] = { id = 3, itemID = ID, itemName = PLAIN_N, qty = 1, remaining = 1, unit = 1000, state = "imported",
    t = NOW - 7200, char = char }
  db.postings[1] = nil
  eq(sale(OWL_N, nil).postingId, 3, "an Owl sale closes an imported post of the item")

  -- ## holdings: the Owl's units are the Owl's, the rest the plain item's
  fresh()
  db = A.DB.Get()
  db.inv = { ["Hero-R"] = { bags = { [ID] = 3 }, bank = { [ID] = 1 }, t = {},
    versions = { bags = { [ID] = { [GR_OWL] = 2 } } } } }
  eq(A.Inventory.Owned(db, ID, NOW, "Hero-R", GR_OWL).total, 2, "the Owl's own units")
  eq(A.Inventory.Owned(db, ID, NOW, "Hero-R").total, 2, "the plain item: the units without a version")
  eq(A.Inventory.Owned(db, ID, NOW, "Hero-R", GR_BEAR), nil, "no Bear held")

  -- ## the Sniper's buy list asks for each version's own flips
  local asked = {}
  A.SellChance.BuyList({ { itemID = ID, vk = GR_OWL, unitPrice = 100, qty = 1, estProfitUnit = 50 },
    { itemID = ID, unitPrice = 100, qty = 1, estProfitUnit = 50 },
    { itemID = ID, vk = GR_OWL, unitPrice = 90, qty = 1, estProfitUnit = 60 } },
    { db = db, now = NOW, roi = function(id, vk) asked[#asked + 1] = vk or tostring(id) end })
  eq(table.concat(asked, ","), GR_OWL .. "," .. ID, "one flips lookup per version, the plain item apart")

  -- ## a merge: a copy without its version (an export from before) is the same record as the one with it
  fresh()
  db = A.DB.Get()
  db.sales = { { id = 1, itemName = OWL_N, itemID = ID, qty = 1, gross = 1000, cut = 50, t = NOW - 50, char = "Hero-R" } }
  local str = A.Export.Build(db, NOW)
  db.sales[1].vk = GR_OWL
  local res = A.Export.Import(str, "merge")
  eq(res.total, 0, "merging an export from before the versions adds no second copy")
  eq(#A.DB.Get().sales, 1, "one sale")
  eq(A.DB.Get().versionsPending, true, "a merge makes the pass due for the merged records")

  -- ## only Auctionator's "gr:" keys are versions; an item level's "g:" key is the item itself
  eq(V.Key(GR_OWL), GR_OWL, "a suffix version's key")
  eq(V.Key("g:7455:21"), nil, "an item level's key")
  local realVK = H.VersionKey
  H.VersionKey = function() return "g:7455:21" end
  loaded[ID] = PLAIN_N
  eq(V.Of({ itemID = ID, itemName = PLAIN_N, link = PLAIN }), false, "a link with an item level's key: the item itself")

  -- ## units on the AH per version, seen again after a change
  fresh()
  db = A.DB.Get()
  db.postings[1] = { id = 1, itemID = ID, link = PLAIN, itemName = PLAIN_N, qty = 1, remaining = 1, unit = 10, duration = 3,
    state = "open", t = NOW - 60, char = "Hero-R" } -- its link reads "g:" (above): the item itself
  A.Data.Changed()
  eq(A.Inventory.Owned(db, ID, NOW, "Hero-R").total, 1, "the item level's posting counts as the item")
  H.VersionKey = realVK
  db.postings[2] = { id = 2, itemID = ID, link = OWL, itemName = OWL_N, vk = GR_OWL, qty = 2, remaining = 2, unit = 10,
    duration = 3, state = "open", t = NOW - 60, char = "Hero-R" }
  A.Data.Changed()
  eq(A.Inventory.Owned(db, ID, NOW, "Hero-R", GR_OWL).total, 2, "a new Owl posting is counted after the change")
  eq(A.Inventory.Owned(db, ID, NOW, "Hero-R").total, 1, "the item keeps its own")

  -- ## the sell curve and Trust's sell chance of a version read its own postings
  fresh()
  db = A.DB.Get()
  local char = A.Util.Char()
  local function sold(n, vk, link)
    local p = { id = A.DB.NextId(), itemID = ID, link = link, vk = vk, qty = 1, remaining = 0, unit = 1000, mkt = 1000,
      duration = 3, state = "sold", t = NOW - 7200 - n, char = char, house = "R-A" }
    db.postings[p.id] = p
    db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = p.t + 600, itemID = ID, vk = vk, qty = 1, gross = 1000, cut = 0,
      postingId = p.id, char = char, house = "R-A" }
  end
  sold(1, GR_OWL, OWL); sold(2, GR_OWL, OWL); sold(3, GR_OWL, OWL); sold(4, nil, PLAIN)
  A.Data.Changed()
  eq(A.PriceCurve.Curve(ID, { db = db, now = NOW, vk = GR_OWL }).units, 3, "the Owl's curve: its three postings")
  eq(A.PriceCurve.Curve(ID, { db = db, now = NOW }).units, 1, "the item's curve: its own one")
  eq(A.Trust.Context(ID, NOW, nil, "faction", GR_OWL).soldQty, 3, "Trust's sell chance of the Owl: its sales")
  eq(A.Trust.Context(ID, NOW, nil, "faction").soldQty, 1, "and of the item: its own")

  -- ## a manual cost set on the item before its versions were apart goes to each version the pass finds
  fresh()
  db = A.DB.Get()
  db.costOverrides = { [tostring(ID)] = 700, [GR_BEAR] = 900 }
  db.sales = { { itemName = OWL_N, itemID = ID, qty = 1, t = NOW - 100, char = "Hero-R" },
    { itemName = BEAR_N, itemID = ID, qty = 1, t = NOW - 90, char = "Hero-R" },
    { itemName = PLAIN_N, itemID = ID, qty = 1, t = NOW - 80, char = "Hero-R" } }
  db.applied.versions, db.versionsPending = nil, nil
  A.DB.Init()
  db = A.DB.Get()
  V.Pass(db)
  eq(db.costOverrides[GR_OWL], 700, "the Owl takes the item's cost")
  eq(db.costOverrides[GR_BEAR], 900, "the Bear keeps its own")
  eq(db.costOverrides[tostring(ID)], 700, "the item keeps its cost")
  eq(db.versionsCosts, nil, "done once")

  -- ## a big save: the pass runs in frame slices of V.FRAME_MS, resumes where it stopped, skips items that aren't
  -- gear without a name lookup, and its second look reads only the records it left
  fresh()
  db = A.DB.Get()
  local GEAR, OTHER = 3000, 30000
  for i = 1, OTHER do db.sales[#db.sales + 1] = { itemName = "Scroll of Spirit", itemID = SCROLL, qty = 1, t = NOW - i } end
  for i = 1, GEAR do db.sales[#db.sales + 1] = { itemName = OWL_N, itemID = ID, qty = 1, t = NOW - i } end
  for i = 1, 1000 do db.postings[10000 + i] = { id = 10000 + i, itemName = BEAR_N, itemID = ID, qty = 1, t = NOW - i } end
  local lookups, realSK = 0, H.SuffixKey
  H.SuffixKey = function(...) lookups = lookups + 1; return realSK(...) end
  local queue, ms, savedClock = {}, 0, debugprofilestop
  C_Timer = { After = function(sec, fn) queue[#queue + 1] = { sec = sec, fn = fn } end }
  debugprofilestop = function() ms = ms + 0.001; return ms end -- each read: one record's worth of time
  -- runs the queued callbacks that are due in `upTo` seconds or less, a frame each; returns the frames and the longest
  local function frames(upTo)
    local n, longest = 0, 0
    while true do
      local k
      for j, e in ipairs(queue) do if e.sec <= upTo then k = j; break end end
      if not k then return n, longest end
      local e = table.remove(queue, k)
      local from = ms
      e.fn({}) -- as the game's timers may: an argument the callback must not take for a start time
      n, longest = n + 1, math.max(longest, ms - from)
    end
  end
  loaded[ID] = nil -- the names not loaded: every gear record is left for the second look
  db.versionsPending = true
  V.Pass(db)
  local n, longest = frames(0)
  eq(n >= 5, true, "the first look takes several frames (" .. n .. ")")
  eq(longest <= V.FRAME_MS + 0.01, true, "no frame past V.FRAME_MS (" .. longest .. " ms)")
  eq(lookups, GEAR + 1000, "a name lookup per gear record only, none for the " .. OTHER .. " scrolls")
  eq(requested[ID], true, "the names it lacks are asked for")
  loaded[ID] = PLAIN_N
  lookups = 0
  frames(V.RETRY)
  eq(lookups, GEAR + 1000, "the second look reads only the records the first left")
  eq(db.sales[OTHER + 1].vk, GR_OWL, "an Owl sale has its version")
  eq(db.postings[10001].vk, GR_BEAR, "a Bear posting has its version")
  eq(db.sales[1].vk, nil, "a scroll has none")
  eq(db.versionsPending, nil, "all told")
  H.SuffixKey, debugprofilestop, C_Timer = realSK, savedClock, nil

  Auctionator, C_Item, C_Timer, A.History = saveA, saveCItem, saveTimer, live
  fresh(); A.Data.Changed(); A.ItemStats.Invalidate()
end
