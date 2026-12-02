-- Tests for AHL-72: flag prices that are not for the exact item version (History.IsExact, the Trust note, the
-- tooltip line, Sniper hits, Restock candidates, the bag verdict). Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local H, T, TT = A.History, A.Trust, A.Tooltip
  local saveA = Auctionator
  local LINK = "|cff1eff00|Hitem:15000:0:0:0:0:0:-17:0:0:0|h[Monkey Thing of the Monkey]|h|r"
  local LINK2 = "|cff1eff00|Hitem:15000:0:0:0:0:0:-18:0:0:0|h[Monkey Thing of the Eagle]|h|r"

  -- Auctionator stub: counts calls, remembers the DB-update callbacks, answers from tables
  local calls, byLink, byID, hooks = { link = 0, id = 0 }, {}, {}, {}
  local function stub(withLink, withID, withHook)
    calls, byLink, byID, hooks = { link = 0, id = 0 }, {}, {}, {}
    local v1 = {}
    if withLink then v1.IsAuctionDataExactByItemLink = function(_, l) calls.link = calls.link + 1; return byLink[l] end end
    if withID then v1.IsAuctionDataExactByItemID = function(_, id) calls.id = calls.id + 1; return byID[id] end end
    if withHook then v1.RegisterForDBUpdate = function(_, fn) hooks[#hooks + 1] = fn end end
    Auctionator = { API = { v1 = v1 } }
  end
  local function dbUpdate() for _, fn in ipairs(hooks) do fn() end end

  -- ## IsExact: exact, inexact, unknown
  stub(true, true, true)
  byLink[LINK], byLink[LINK2] = true, false
  eq(H.IsExact(LINK), true, "exact link")
  eq(H.IsExact(LINK2), false, "inexact link")
  eq(H.IsExact("|cffffffff|Hitem:99999::::::::|h[Never priced]|h|r"), nil, "API answers nil: unknown")
  byID[15000] = true
  eq(H.IsExact(15000), true, "item id variant"); eq(H.IsExact(15001), nil, "id unknown")
  eq(H.IsExact(nil), nil, "nothing to ask about"); eq(H.IsExact({}), nil, "bad argument type")

  -- ## the link variant is preferred over the id variant
  stub(true, true, true)
  byLink[LINK], byID[15000] = false, true
  eq(H.IsExact(LINK), false, "link answer wins over the id answer")
  eq(calls.link, 1, "link variant called"); eq(calls.id, 0, "id variant not called when the link variant exists")
  byLink[LINK2] = nil -- link variant unknown: unknown, not the base item's id answer
  eq(H.IsExact(LINK2), nil, "an unknown link answer is not replaced by the id answer"); eq(calls.id, 0, "id still not asked")

  -- ## API missing or failing: unknown, never an error, never a flag
  stub(false, true, true)
  byID[15000] = false
  eq(H.IsExact(LINK), false, "no link variant: the id from the link stands in")
  eq(calls.id, 1, "id variant used for the link")
  stub(false, false, true)
  eq(H.IsExact(LINK), nil, "both variants missing: unknown"); eq(H.IsExact(15000), nil, "id with no API: unknown")
  Auctionator = {}
  eq(H.IsExact(LINK), nil, "no API table at all"); eq(H.IsExact(15000), nil, "no API table, id")
  Auctionator = nil
  eq(H.IsExact(LINK), nil, "no Auctionator")
  stub(true, true, true)
  Auctionator.API.v1.IsAuctionDataExactByItemLink = function() error("boom") end
  byID[15000] = false
  eq(H.IsExact(LINK), false, "a failing link variant falls back to the id variant")
  stub(true, true, true)
  byLink[LINK] = "yes"
  eq(H.IsExact(LINK), nil, "a non-boolean answer is unknown")

  -- ## cache per link until Auctionator's database updates
  stub(true, true, true)
  byLink[LINK] = false
  eq(H.IsExact(LINK), false, "first answer"); eq(H.IsExact(LINK), false, "second answer")
  for _ = 1, 50 do H.IsExact(LINK) end
  eq(calls.link, 1, "one Auctionator call for 51 reads")
  eq(H.IsExact(LINK2), nil, "another link is its own entry"); H.IsExact(LINK2)
  eq(calls.link, 2, "unknown answers are cached too")
  eq(#hooks, 1, "registered for database updates once")
  byLink[LINK] = true
  eq(H.IsExact(LINK), false, "no refresh without an update")
  dbUpdate()
  eq(H.IsExact(LINK), true, "database update drops the cache")
  eq(calls.link, 3, "re-asked once after the update")
  eq(H.IsExact(LINK2), nil, "after the update the other link is asked again"); eq(calls.link, 4, "LINK2 re-asked")

  -- no update hook to follow: the cache expires by time instead
  stub(true, true, false)
  byLink[LINK] = false
  local saveTime = time
  local clock = NOW
  time = function() return clock end
  eq(H.IsExact(LINK), false, "answer without a hook"); byLink[LINK] = true
  eq(H.IsExact(LINK), false, "cached within the TTL")
  clock = clock + H.EXACT_TTL + 1
  eq(H.IsExact(LINK), true, "re-asked after the TTL")
  time = saveTime

  -- a secret link is never read
  stub(true, true, true)
  byLink[LINK] = false
  local saveSecret = issecretvalue
  issecretvalue = function(v) return v == LINK end
  eq(H.IsExact(LINK), nil, "secret link: unknown"); eq(calls.link, 0, "secret link never reaches Auctionator")
  issecretvalue = saveSecret

  -- ## Trust: a note, small, never alone a reason for low
  local day0 = A.Market.Day0()
  local today = A.Market.DayOf(NOW, day0)
  local candles = {}
  for i = 1, 20 do candles[today - 20 + i] = { c = 1000, a = 50 } end
  local seller = { sold = 30, hours = 200, posts = 12, chance = 0.86, confidence = "high" }
  local ctx = T.Build(candles, nil, NOW, day0, seller, { listed = 40, listings = { { unit = 700, qty = 1 } } })
  local function check(r, name) for _, c in ipairs(r.checks) do if c.check == name then return c end end end
  local base = T.Assess(ctx, 700, 0.05)
  local inexact = T.Assess(ctx, 700, 0.05, { exact = false })
  eq(check(base, "exact"), nil, "no note without the flag")
  eq(check(T.Assess(ctx, 700, 0.05, { exact = true }), "exact"), nil, "no note for an exact price")
  eq(#inexact.checks, #base.checks + 1, "one extra check")
  eq(check(inexact, "exact").status, "warn", "note is a warning"); eq(check(inexact, "exact").points, T.EXACT_PTS, "points from T.EXACT_PTS")
  eq(inexact.score, base.score + T.EXACT_PTS, "score lowers by EXACT_PTS")
  eq(T.EXACT_PTS < 0 and T.EXACT_PTS >= -10, true, "no heavier than the other warnings (-10)")
  eq(base.level, "high", "healthy deal is high"); eq(inexact.level, "high", "a little lower, still high")
  eq(check(inexact, "exact").text:find("another version", 1, true) ~= nil, true, "reason names the cause")
  eq(T.Assess(ctx, 700, 0.05, { purpose = "de", deValue = 900, exact = false }).checks[1].check, "purpose", "DE hit judged on DE value")
  eq(check(T.Assess(ctx, 700, 0.05, { purpose = "de", deValue = 900, exact = false }), "exact"), nil, "no exact note on a DE hit")
  -- an item with only an unknown margin stays unknown: the note is not evidence
  local bare = T.Assess(T.Build({}, nil, NOW, day0, nil, nil), 700, 0.05, { exact = false })
  eq(bare.level, "unknown", "exact note alone does not make a hit known")

  -- ## Tooltip line: own toggle, off hides it, unknown and exact show nothing
  local def = TT.Defaults()
  eq(def.lines.exact, "always", "exact line default")
  local cfg = TT.Config({})
  local function stats(exact) return { exact = exact, soldQty = 0, lostQty = 0, boughtQty = 0, depositLost = 0 } end
  local S = stats(false)
  local function keys(s, shift)
    local out = {}
    for _, l in ipairs(TT.BuildLines(s, nil, cfg, shift, NOW)) do out[#out + 1] = l.key end
    return table.concat(out, ",")
  end
  eq(keys(S, false):find("exact", 1, true) ~= nil, true, "inexact: line shown")
  eq(TT.ExactText(false):find(TT.EXACT_TEXT, 1, true) ~= nil, true, "line text")
  eq(keys(stats(true), true):find("exact", 1, true), nil, "exact: no line")
  eq(keys(stats(nil), true):find("exact", 1, true), nil, "unknown: no line")
  cfg.lines.exact = "off"
  eq(keys(S, true):find("exact", 1, true), nil, "toggle off hides the line")
  cfg.lines.exact = "shift"
  eq(keys(S, false):find("exact", 1, true), nil, "Shift mode hides it without Shift")
  eq(keys(S, true):find("exact", 1, true) ~= nil, true, "Shift mode shows it with Shift")
  -- Gather asks Auctionator only while the line is on
  fresh()
  stub(true, true, true); byLink[LINK] = false
  cfg = TT.Config(); cfg.lines.exact = "always"
  local item = { itemID = 15000, name = "Monkey Thing", link = LINK, flags = {} }
  local g = TT.Gather(item, "15000", cfg, NOW)
  eq(g.exact, false, "Gather: inexact from the link variant")
  cfg.lines.exact = "off"
  calls.link = 0; H.IsExact(LINK) -- cached
  g = TT.Gather(item, "15000", cfg, NOW)
  eq(g.exact, nil, "Gather: line off, nothing gathered")

  -- ## Restock candidates carry the flag
  local rows = { { itemName = "Monkey", itemID = 15000, link = LINK, saleRate = 0.9, soldQty = 10, perDay = 1 },
    { itemName = "Eagle", itemID = 15001, link = LINK2, saleRate = 0.9, soldQty = 10, perDay = 1 },
    { itemName = "Plain", itemID = 2, saleRate = 0.9, soldQty = 10, perDay = 1 } }
  local exact = { [15000] = false, [15001] = true }
  local c = A.Restock.Candidates(rows, function() return 1000 end, function() return 500 end,
    { exactOf = function(r) return exact[r.itemID] end })
  local by = {}
  for _, x in ipairs(c) do by[x.itemName] = x end
  eq(by.Monkey.inexact, true, "restock: inexact row flagged"); eq(by.Eagle.inexact, nil, "restock: exact row clean")
  eq(by.Plain.inexact, nil, "restock: unknown row clean")
  eq(A.Restock.Candidates(rows, function() return 1000 end, function() return 500 end, {})[1].inexact, nil, "restock: no callback, no flag")
  local short = A.Restock.Short(c, function() return 0 end, 20)
  local nflag = 0
  for _, x in ipairs(short) do if x.inexact then nflag = nflag + 1; eq(x.itemName, "Monkey", "flag stays on its own row through Short") end end
  eq(nflag, 1, "exactly one flagged row after Short")

  -- ## Bag verdict carries the flag only with a market value behind it
  fresh()
  stub(true, true, true); byLink[LINK] = false; byLink[LINK2] = true
  local db = A.DB.Get()
  local saveV, saveGI = A.Market.ValueOf, GetItemInfo
  A.Market.ValueOf = function() return { value = 100000 } end
  GetItemInfo = function() return nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, 50000 end
  local SA = A.SellAdvisor
  local sctx = SA.Context(db, NOW, "faction")
  local v = SA.Evaluate({ itemID = 15000, link = LINK, name = "Monkey Thing" }, sctx)
  eq(v and v.inexact, true, "bag verdict: inexact price flagged")
  v = SA.Evaluate({ itemID = 15000, link = LINK2, name = "Monkey Thing" }, sctx)
  eq(v and v.inexact, nil, "bag verdict: exact price clean")
  A.Market.ValueOf = function() return nil end
  v = SA.Evaluate({ itemID = 15000, link = LINK, name = "Monkey Thing" }, sctx)
  eq(v and v.inexact, nil, "bag verdict: vendor-only verdict has no market value to flag")
  A.Market.ValueOf, GetItemInfo = saveV, saveGI

  -- ## Sniper hit: flagged, Trust note, DE hits exempt
  local SN = A.Sniper
  local savedAH, savedEnum = C_AuctionHouse, Enum
  local rowsAH = {}
  C_AuctionHouse = {
    MakeItemKey = function(id) return { itemID = id } end,
    SendSearchQuery = function() end,
    IsThrottledMessageSystemReady = function() return true end,
    GetNumCommoditySearchResults = function() return 0 end,
    GetNumItemSearchResults = function(key) return #(rowsAH[key.itemID] or {}) end,
    GetItemSearchResultInfo = function(key, i) return rowsAH[key.itemID][i] end,
  }
  Enum = { AuctionHouseSortOrder = { Price = 4 } }
  local function scan(link, purpose)
    A.Events.Dispatch("AUCTION_HOUSE_CLOSED"); fresh()
    SN.SetValueProvider(function() return 5000 end); SN.SetAgeProvider(function() return 0 end)
    A.Events.Dispatch("AUCTION_HOUSE_SHOW")
    SN.Add(15000, { pct = 0.5 })
    rowsAH[15000] = { { buyoutAmount = 2000, quantity = 1, auctionID = 31, itemLink = link } }
    SN.ScanPress()
    A.Events.Dispatch("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 15000 })
    return SN.Hits()[1]
  end
  stub(true, true, true); byLink[LINK] = false; byLink[LINK2] = true
  local hit = scan(LINK)
  eq(hit ~= nil and hit.inexact, true, "sniper: inexact hit flagged")
  eq(hit and check(hit.trust, "exact") ~= nil, true, "sniper: Trust note on the hit")
  local clean = scan(LINK2)
  eq(clean ~= nil and clean.inexact, nil, "sniper: exact hit clean")
  eq(clean and check(clean.trust, "exact"), nil, "sniper: no Trust note on an exact hit")
  if hit and clean then
    eq(hit.trustScore, clean.trustScore + T.EXACT_PTS, "sniper: the note lowers the score by EXACT_PTS")
  end
  stub(false, false, true)
  hit = scan(LINK)
  eq(hit ~= nil and hit.inexact, nil, "sniper: API missing, no flag")
  eq(hit and check(hit.trust, "exact"), nil, "sniper: API missing, no note")
  A.Events.Dispatch("AUCTION_HOUSE_CLOSED")
  C_AuctionHouse, Enum = savedAH, savedEnum

  Auctionator = saveA
  fresh()
end
