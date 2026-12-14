-- FAL-540: the Market tab and the item stats per random-suffix version: Market.OurItems / ParseKey / Resolve /
-- RecMatches / ItemRecords / ItemPostings, ItemStats.Stats / LastTrades / SoldLostByItem, SellChance per version, the
-- tooltip's item identity and the API's.
-- Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local M, IS, SC, T = A.Market, A.ItemStats, A.SellChance, A.Tooltip
  local DAY = 86400
  local ID = 7455
  local PLAIN_N, OWL_N, BEAR_N = "Knight's Legguards", "Knight's Legguards of the Owl", "Knight's Legguards of the Bear"
  local OWL = "|cff1eff00|Hitem:7455::::::::21:1489:::1:12691::::::|h[" .. OWL_N .. "]|h|r"
  local BEAR = "|cff1eff00|Hitem:7455::::::::21:1489:::1:12988::::::|h[" .. BEAR_N .. "]|h|r"
  local PLAIN = "|cff1eff00|Hitem:7455::::::::21:1489:::::::::|h[" .. PLAIN_N .. "]|h|r"
  local GR_OWL, GR_BEAR = "gr:7455:4", "gr:7455:12"
  local CHAR = "Hero-Realm-Alliance"

  local live = A.History
  dofile("ForeverAuctionatorLedger/Source/Integration/AuctionatorHistory.lua")
  local H = A.History
  local saveA, saveCItem = Auctionator, C_Item
  Auctionator = {
    Constants = {},
    Utilities = {
      BasicDBKeyFromLink = function(link) return link:match("item:(%d+)") end,
      DBKeyFromLink = function() end, -- the item not loaded: the suffix bonus ID tells the version
      SuffixBonusIDs = { [12691] = 4, [12988] = 12 },
    },
  }
  C_Item = { GetItemInfoInstant = function(id) return id, "t", "s", "INVTYPE_LEGS", 1, 4, 0 end,
    GetItemNameByID = function(id) return id == ID and PLAIN_N or nil end }
  eq(H.VersionKey(OWL), GR_OWL, "the Owl link's version key")
  eq(H.VersionKey(PLAIN), nil, "the plain link has none")

  -- ## records of one item id in three versions: the plain item, the Owl and the Bear
  fresh()
  local db = A.DB.Get()
  db.versionsPending = nil
  local function ver(name) return name == OWL_N and GR_OWL or name == BEAR_N and GR_BEAR or nil end
  local function link(name) return name == OWL_N and OWL or name == BEAR_N and BEAR or PLAIN end
  local function post(id, name, qty, state)
    db.postings[id] = { id = id, itemID = ID, itemName = name, link = link(name), vk = ver(name), qty = qty, remaining = 0,
      unit = 1000, deposit = 10, duration = 3, state = state, t = NOW - 5 * DAY, endT = NOW - 5 * DAY + 3 * 3600,
      char = CHAR }
    return db.postings[id]
  end
  local function sale(p, gross)
    table.insert(db.sales, { id = #db.sales + 1, postingId = p.id, itemID = ID, itemName = p.itemName, link = p.link,
      vk = p.vk, qty = p.qty, gross = gross, cut = 50, depositBack = 10, t = p.t + 3600, char = CHAR })
  end
  local function fail(p, kind, lost)
    table.insert(db.failures, { id = #db.failures + 1, postingId = p.id, itemID = ID, itemName = p.itemName, link = p.link,
      vk = p.vk, qty = p.qty, kind = kind, depositLost = lost, t = p.t + 7200, char = CHAR })
  end
  local function buy(name, qty, price, t)
    table.insert(db.purchases, { id = #db.purchases + 1, itemID = ID, itemName = name, link = link(name), vk = ver(name),
      qty = qty, price = price, t = t, char = CHAR })
  end
  sale(post(1, PLAIN_N, 1, "sold"), 1000)                 -- plain: 1 sold, 3 expired
  fail(post(7, PLAIN_N, 3, "expired"), "expired", 30)
  sale(post(2, OWL_N, 1, "sold"), 5000)                   -- Owl: 3 sold (the newest at 6000 a unit), 1 expired
  local p3 = post(3, OWL_N, 2, "sold"); p3.t = p3.t + 600; sale(p3, 12000)
  fail(post(4, OWL_N, 1, "expired"), "expired", 10)
  sale(post(5, BEAR_N, 1, "sold"), 9000)                  -- Bear: 1 sold, 2 cancelled
  fail(post(6, BEAR_N, 2, "cancelled"), "cancelled", 0)
  buy(PLAIN_N, 1, 800, NOW - 3 * DAY)
  buy(OWL_N, 1, 3000, NOW - 2 * DAY)
  buy(BEAR_N, 2, 7000, NOW - 1 * DAY)
  A.Data.Changed(); IS.Invalidate()

  -- ## OurItems: three entries
  local map, order = M.OurItems(db, NOW)
  eq(#order, 3, "three items, not one")
  local plain, owl, bear = map[tostring(ID)], map[GR_OWL], map[GR_BEAR]
  eq(plain ~= nil and owl ~= nil and bear ~= nil, true, "keyed by the id, and by each version's key")
  eq(plain.vk, nil, "the plain item has no vk"); eq(owl.vk, GR_OWL, "the Owl's vk"); eq(bear.vk, GR_BEAR, "the Bear's vk")
  eq(plain.itemID == ID and owl.itemID == ID and bear.itemID == ID, true, "all of the one item id")
  eq(owl.name, OWL_N, "a version's own name, suffix and all"); eq(plain.name, PLAIN_N, "the plain item's name")
  eq(owl.link, OWL, "a version's own link"); eq(plain.link, PLAIN, "the plain item's link")
  eq(M.DisplayName(owl, M.NameOf), OWL_N, "a row of a version shows its own name")

  -- ## keys and descriptors
  local d = M.ParseKey(GR_OWL)
  eq(d.vk, GR_OWL, "ParseKey of a gr key: vk is the key"); eq(d.kind, "gear", "kind gear"); eq(d.itemID, ID, "its item id")
  eq(M.ParseKey("7455").vk, nil, "a plain key: no vk"); eq(M.ParseKey("g:7455:200").vk, nil, "an item level key: no vk")
  local r = M.Resolve(GR_OWL, map)
  eq(r.vk, GR_OWL, "Resolve of a version we have records of: its vk"); eq(r.name, OWL_N, "its name from our records")
  eq(r.link, OWL, "its own link"); eq(r.displayName, OWL_N, "shown by that name")
  r = M.Resolve("gr:7455:99", map)
  eq(r.vk, "gr:7455:99", "Resolve of a version we have no records of: its vk")
  eq(r.link, nil, "and no link: the plain item's link is another item's")
  eq(r.itemID, ID, "its item id")
  eq(M.Resolve("g:7455:200", map).link, PLAIN, "an item level key still borrows the item's link")
  eq(M.Resolve(tostring(ID), map).vk, nil, "the plain item's descriptor has no vk")
  local owlItem, bearItem, plainItem = M.Resolve(GR_OWL, map), M.Resolve(GR_BEAR, map), M.Resolve(tostring(ID), map)
  eq(M.Resolve(GR_OWL, map).key, GR_OWL, "the descriptor's key is the vk")

  -- ## records belong to one version
  local function eachRec(list, item) local n = 0; for _, x in ipairs(list) do if M.RecMatches(x, item, item.name) then n = n + 1 end end; return n end
  eq(eachRec(db.sales, owlItem), 2, "RecMatches: the Owl's two sales")
  eq(eachRec(db.sales, plainItem), 1, "RecMatches: the plain item's one sale")
  eq(M.RecMatches({ itemID = ID, itemName = PLAIN_N }, owlItem), false, "a plain record is no Owl's")
  eq(M.RecMatches({ itemID = ID, vk = GR_OWL, itemName = OWL_N }, plainItem), false, "an Owl record is not the plain item's")
  eq(M.RecMatches({ itemID = ID, vk = GR_BEAR, itemName = BEAR_N }, owlItem), false, "nor another version's")
  eq(M.RecMatches({ link = OWL, vk = GR_OWL }, owlItem), true, "a record with only a link: its id from the link")

  local function counts(item)
    local recs = M.ItemRecords(db, item, nil, item.name)
    return #recs.sales, #recs.purchases, #recs.failures, #M.ItemPostings(db, item, nil, item.name)
  end
  local s, p, f, ps = counts(plainItem)
  eq(s == 1 and p == 1 and f == 1 and ps == 2, true, "ItemRecords / ItemPostings of the plain item: its own only")
  s, p, f, ps = counts(owlItem)
  eq(s == 2 and p == 1 and f == 1 and ps == 3, true, "ItemRecords / ItemPostings of the Owl: its own only")
  s, p, f, ps = counts(bearItem)
  eq(s == 1 and p == 1 and f == 1 and ps == 2, true, "ItemRecords / ItemPostings of the Bear: its own only")
  local bare = M.ParseKey(GR_OWL) -- no name: the item id and version decide
  eq(#M.ItemRecords(db, bare, nil).sales, 2, "a descriptor with only a vk: the Owl's sales")
  eq(M.ItemStats(M.ItemRecords(db, owlItem, nil, owlItem.name)).soldQty, 3, "Market.ItemStats of the Owl: 3 units")
  eq(M.ItemStats(M.ItemRecords(db, plainItem, nil, plainItem.name)).soldQty, 1, "Market.ItemStats of the plain item: 1 unit")

  -- ## ItemStats per version
  local P, O, B = IS.Stats(db, plainItem, "all", NOW), IS.Stats(db, owlItem, "all", NOW), IS.Stats(db, bearItem, "all", NOW)
  eq(P.soldQty, 1, "plain: sold"); eq(P.gross, 1000, "plain: gross"); eq(P.expired, 3, "plain: expired")
  eq(P.cancelled, 0, "plain: cancelled"); eq(P.boughtQty, 1, "plain: bought"); eq(P.spent, 800, "plain: spent")
  eq(O.soldQty, 3, "Owl: sold"); eq(O.gross, 17000, "Owl: gross"); eq(O.expired, 1, "Owl: expired")
  eq(O.cancelled, 0, "Owl: cancelled"); eq(O.boughtQty, 1, "Owl: bought"); eq(O.spent, 3000, "Owl: spent")
  eq(B.soldQty, 1, "Bear: sold"); eq(B.gross, 9000, "Bear: gross"); eq(B.expired, 0, "Bear: expired")
  eq(B.cancelled, 2, "Bear: cancelled"); eq(B.boughtQty, 2, "Bear: bought"); eq(B.spent, 7000, "Bear: spent")
  eq(P.lastSoldUnit, 1000, "plain: last sale"); eq(O.lastSoldUnit, 6000, "Owl: last sale, the newest of its own")
  eq(B.lastSoldUnit, 9000, "Bear: last sale")
  eq(P.lastBoughtUnit, 800, "plain: last purchase"); eq(O.lastBoughtUnit, 3000, "Owl: last purchase")
  eq(B.lastBoughtUnit, 3500, "Bear: last purchase")
  eq(IS.Stats(db, owlItem, "all", NOW), O, "cached per version")
  eq(IS.ItemKey(owlItem), GR_OWL, "the cache key of a version is its vk"); eq(IS.ItemKey(plainItem), tostring(ID), "the item's is its id")

  local LP, LO, LB = IS.LastTrades(db, plainItem, NOW), IS.LastTrades(db, owlItem, NOW), IS.LastTrades(db, bearItem, NOW)
  eq(LP.soldUnit, 1000, "LastTrades of the plain item: its sale"); eq(LP.boughtUnit, 800, "and its purchase")
  eq(LO.soldUnit, 6000, "LastTrades of the Owl: its newest sale"); eq(LO.boughtUnit, 3000, "and its purchase")
  eq(LB.soldUnit, 9000, "LastTrades of the Bear: its sale"); eq(LB.boughtUnit, 3500, "and its purchase")

  local sl = IS.SoldLostByItem(db, nil)
  eq(sl.sold(ID, nil, nil), 1, "SoldLostByItem: the plain item's sold units, no version's")
  eq(sl.sold(ID, nil, GR_OWL), 3, "the Owl's"); eq(sl.sold(ID, nil, GR_BEAR), 1, "the Bear's")
  eq(sl.lost(ID, nil, nil), 3, "the plain item's lost units"); eq(sl.lost(ID, nil, GR_OWL), 1, "the Owl's")
  eq(sl.lost(ID, nil, GR_BEAR), 2, "the Bear's")
  eq(sl.sold(ID, nil, "gr:7455:99"), 0, "a version never traded: none, not the item's")

  -- ## SellChance: each version counts its own postings and outcomes
  local cp = SC.Chance(ID, { db = db, now = NOW })
  local co = SC.Chance(ID, { db = db, now = NOW, vk = GR_OWL })
  local cb = SC.Chance(ID, { db = db, now = NOW, vk = GR_BEAR })
  eq(cp.posts == 2 and cp.sold == 1, true, "plain: 2 postings, 1 unit sold")
  eq(co.posts == 3 and co.sold == 3, true, "Owl: 3 postings, 3 units sold")
  eq(cb.posts == 2 and cb.sold == 1, true, "Bear: 2 postings, 1 unit sold")
  eq(SC.Chance(ID, { db = db, now = NOW, vk = "gr:7455:99" }).confidence, "inferred", "a version never posted: the prior only")
  eq(co.chance > cp.chance, true, "the Owl's own sales give it a higher chance than the plain item's")
  eq(IS.Compute(db, owlItem, nil, NOW).exposure.sold, 3, "ItemStats.Compute reads the Owl's sell chance")
  eq(IS.Compute(db, plainItem, nil, NOW).exposure.sold, 1, "and the plain item's its own")
  eq(SC.Build(db, NOW).byItem[GR_OWL].posts, 3, "Build keeps a version's postings under its vk")
  eq(SC.Build(db, NOW).byItem[ID].posts, 2, "and the item's under its id")

  -- ## the tooltip's item and the API's carry the version
  local seen
  local realLT, wasLT = IS.LastTrades, T.Config().lastTrades
  T.Config().lastTrades = true -- off by default since 0.1.6: the hook reads the item through the last-trades lines
  IS.LastTrades = function(dbx, item, now) seen = item; return realLT(dbx, item, now) end
  local function hover(lnk)
    seen = nil
    local tt = { GetItem = function() return "x", lnk end, Show = function() end, AddLine = function() end,
      AddDoubleLine = function() end }
    local ok, err = pcall(T.Process, tt, { id = ID, hyperlink = lnk, lines = {} })
    eq(ok, true, "the tooltip hook runs: " .. tostring(err))
    return seen
  end
  local it = hover(OWL)
  eq(it and it.vk, GR_OWL, "the tooltip's item of an Owl link carries the Owl's vk")
  eq(it and it.itemID, ID, "and its item id")
  eq(realLT(db, it, NOW).soldUnit, 6000, "so its last trades are the Owl's")
  it = hover(BEAR); eq(it and it.vk, GR_BEAR, "a Bear link: the Bear's vk")
  it = hover(PLAIN); eq(it and it.itemID, ID, "a plain link: the item"); eq(it and it.vk, nil, "with no vk")
  IS.LastTrades = realLT
  T.Config().lastTrades = wasLT
  local V1 = A.API.v1
  eq(V1.GetLastSold(OWL), 6000, "API: the last sale of an Owl link")
  eq(V1.GetLastSold(PLAIN), 1000, "API: the last sale of a plain link")
  eq(V1.GetLastSold(ID), 1000, "API: the last sale of an item id is the plain item's")
  eq(V1.GetLastBought(BEAR), 3500, "API: the last purchase of a Bear link")
  eq(V1.GetItemStats(OWL, "all").soldQty, 3, "API: the Owl's stats")

  -- ## a record with only a name joins the item and version of that name
  table.insert(db.sales, { id = 100, itemName = OWL_N, qty = 4, gross = 400, cut = 0, t = NOW - 1000, char = CHAR })
  A.Data.Changed(); IS.Invalidate()
  map, order = M.OurItems(db, NOW)
  eq(#order, 3, "the name-only record makes no item of its own")
  eq(map[GR_OWL].sold30, 3 + 4 + 0, "it joins the Owl")
  eq(IS.Stats(db, M.Resolve(GR_OWL, map), "all", NOW).soldQty, 7, "the Owl's stats count it")
  eq(IS.Stats(db, M.Resolve(tostring(ID), map), "all", NOW).soldQty, 1, "the plain item's do not")
  eq(IS.Stats(db, M.Resolve(GR_BEAR, map), "all", NOW).soldQty, 1, "nor the Bear's")

  Auctionator, C_Item, A.History = saveA, saveCItem, live
  fresh(); A.Data.Changed(); IS.Invalidate()
end
