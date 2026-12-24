-- Tests for the sold, won and undercut cards (Recorder/Alerts.lua, AGB-297): the AH notification event in, the cards
-- and sounds out. Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local AL, U = A.Alerts, A.Util
  local EV = "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION"
  local realPlay, realKit, realTime, realSecret, realShow = PlaySound, SOUNDKIT, GetTime, issecretvalue, AL.Show
  local played, cards, clock = {}, {}, 100
  PlaySound = function(id) played[#played + 1] = id end
  SOUNDKIT = { LOOT_WINDOW_COIN_SOUND = 891, TELL_MESSAGE = 3081 }
  GetTime = function() return clock end
  AL.Show = function(c) cards[#cards + 1] = c end

  local function reset()
    fresh(); AL.Reset(); played, cards = {}, {}
    clock = clock + 100
  end
  local char = U.Char()
  local function own(list) A.DB.Get().owned = { [char] = { t = NOW, list = list } } end
  local function post(id, fields)
    local p = { id = id, char = char, itemID = 4306, itemName = "Silk Cloth", qty = 20, remaining = 20, unit = 2010,
      state = "open", duration = 3, t = NOW - 600 }
    for k, v in pairs(fields or {}) do p[k] = v end
    A.DB.Get().postings[id] = p
    return p
  end
  local function noticesOf(name)
    local n = 0
    for _, x in ipairs(A.DB.Get().soldNotices) do if x.itemName == name then n = n + 1 end end
    return n
  end

  -- ## Sold: quantity and money after the cut (the card shows the net) from the own-auction snapshot, at the posting's AH
  reset()
  own({ { auctionID = 77, itemID = 4306, qty = 20, buyout = 40200, status = 0, link = "|cffffffff|Hitem:4306::::::::|h[Silk Cloth]|h|r" } })
  A.Events.Dispatch(EV, 4, "Silk Cloth", 77)
  eq(#cards, 1, "sold: one card")
  local c = cards[1] or {}
  eq(c.kind, "sold", "sold: kind"); eq(c.name, "Silk Cloth", "sold: the event's item name")
  eq(c.count, 20, "sold: the auction's quantity"); eq(c.itemID, 4306, "sold: item id for the icon")
  eq(c.detail, ("%s · mail in ~1h"):format(U.Coins(38190)),
    "sold: buyout less the faction cut (5%, rounded down once)")
  eq(played[1], 891, "sold: the coin sound")
  eq(noticesOf("Silk Cloth"), 1, "sold: the sale notice is kept for the sale time")

  reset()
  own({ { auctionID = 77, itemID = 4306, qty = 20, buyout = 40200, status = 0 } })
  post(5, { auctionID = 77, ah = "blackwater" })
  A.Events.Dispatch(EV, 4, "Silk Cloth", 77)
  eq(cards[1] and cards[1].detail, ("%s · mail in ~1h"):format(U.Coins(34170)),
    "sold at Blackwater: the 15% cut")

  reset()
  post(6, { auctionID = 78, qty = 5, unit = 1000 })
  A.Events.Dispatch(EV, 4, "Silk Cloth", 78)
  eq(cards[1] and cards[1].count, 5, "sold, no snapshot: the posting's quantity")
  eq(cards[1] and cards[1].detail, ("%s · mail in ~1h"):format(U.Coins(4750)),
    "sold, no snapshot: unit x quantity less the cut")

  reset()
  A.Events.Dispatch(EV, 4, "Peacebloom", 999)
  eq(cards[1] and cards[1].detail, "In your mailbox in about an hour", "sold, auction unknown: no money")
  eq(cards[1] and cards[1].count, nil, "sold, auction unknown: no count")

  -- a link payload reads as its plain name: the card title and the notice the sale mail pairs with
  reset()
  A.Events.Dispatch(EV, 4, "|cffffffff|Hitem:4306::::::::|h[Silk Cloth]|h|r", 999)
  eq(cards[1] and cards[1].name, "Silk Cloth", "link payload: the card names the item")
  eq(noticesOf("Silk Cloth"), 1, "link payload: the notice keeps the plain name")

  -- the chat line and the notification of one sale keep one notice; two sales keep two
  reset()
  A.System.Note("Silk Cloth", "chat")
  A.Events.Dispatch(EV, 4, "Silk Cloth", 1)
  eq(noticesOf("Silk Cloth"), 1, "notice: chat line and notification of one sale are one notice")
  A.System.Note("Silk Cloth", "chat")
  A.Events.Dispatch(EV, 4, "Silk Cloth", 2)
  eq(noticesOf("Silk Cloth"), 2, "notice: a second sale of the item is a second notice")
  A.Events.Dispatch(EV, 4, "Silk Cloth", 3)
  eq(noticesOf("Silk Cloth"), 3, "notice: two notifications are two sales")

  -- ## Won: what the bid cost when this session placed it
  reset()
  AL.OnBid(50, 12000)
  A.Events.Dispatch(EV, 2, "Expert Cookbook", 50)
  eq(cards[1] and cards[1].kind, "won", "won: kind")
  eq(cards[1] and cards[1].detail, ("%s paid"):format(U.Coins(12000)), "won: the bid paid")
  A.Events.Dispatch(EV, 2, "Expert Cookbook", 51)
  eq(cards[2] and cards[2].detail, "In your mailbox", "won, bid not seen: no money")
  eq(noticesOf("Expert Cookbook"), 0, "won: no sale notice")

  -- a commodity buy: its own event, name and quantity
  reset()
  A.Events.Dispatch("AUCTION_HOUSE_SHOW_COMMODITY_WON_NOTIFICATION", "Silk Cloth", 40)
  eq(cards[1] and cards[1].kind, "won", "commodity won: a won card")
  eq(cards[1] and cards[1].count, 40, "commodity won: the quantity")
  eq(cards[1] and cards[1].detail, "In your mailbox", "commodity won: no money")
  A.DB.Get().settings.alertWon = false
  A.Events.Dispatch("AUCTION_HOUSE_SHOW_COMMODITY_WON_NOTIFICATION", "Silk Cloth", 40)
  eq(#cards, 1, "commodity won, switch off: no card")

  -- other notifications (outbid, removed, expired) show nothing
  reset()
  for _, k in ipairs({ 0, 1, 3, 5 }) do A.Events.Dispatch(EV, k, "Silk Cloth", 9) end
  eq(#cards, 0, "other kinds: no card")

  -- the switches: off shows no card and plays nothing, the sale notice is still kept
  reset()
  local s = A.DB.Get().settings
  s.alertSold, s.alertWon = false, false
  A.Events.Dispatch(EV, 4, "Silk Cloth", 1); A.Events.Dispatch(EV, 2, "Linen Cloth", 2)
  eq(#cards, 0, "switches off: no card"); eq(#played, 0, "switches off: no sound")
  eq(noticesOf("Silk Cloth"), 1, "sold switch off: the notice is still kept")
  s.alertSold, s.alertWon, s.alertSound = nil, nil, false
  A.Events.Dispatch(EV, 4, "Silk Cloth", 3)
  eq(#cards, 1, "sound off: the card shows"); eq(#played, 0, "sound off: silent")
  s.alertSound = nil

  -- secret values: a secret name is skipped, a secret auction id gives a card without money
  reset()
  issecretvalue = function(v) return v == "SECRET" or v == 4242 end
  A.Events.Dispatch(EV, 4, "SECRET", 1)
  eq(#cards, 0, "secret name: no card")
  own({ { auctionID = 4242, itemID = 4306, qty = 20, buyout = 40200, status = 0 } })
  A.Events.Dispatch(EV, 4, "Silk Cloth", 4242)
  eq(cards[1] and cards[1].count, nil, "secret auction id: not looked up")
  AL.OnBid(60, 4242)
  A.Events.Dispatch(EV, 2, "Expert Cookbook", 60)
  eq(cards[2] and cards[2].detail, "In your mailbox", "secret bid amount: not kept")
  issecretvalue = realSecret

  -- two sales inside the sound gap play one sound, both cards show
  reset()
  A.Events.Dispatch(EV, 4, "Silk Cloth", 1); A.Events.Dispatch(EV, 4, "Linen Cloth", 2)
  eq(#cards, 2, "burst: a card each"); eq(#played, 1, "burst: one sound")
  clock = clock + AL.GAP
  A.Events.Dispatch(EV, 4, "Wool Cloth", 3)
  eq(#played, 2, "after the gap: a sound again")

  -- ## Undercut: a new or lower price once per auction
  reset()
  local row = { auctionID = 31, itemID = 2589, ilvl = 5, suffix = 0, qty = 10, buyout = 3000, status = 0,
    link = "|cffffffff|Hitem:2589::::::::|h[Linen Cloth]|h|r" }
  own({ row })
  local cheapest = 200
  local function verdict(r)
    if r.unit > cheapest then return { status = "undercut", under = r.unit - cheapest, ahead = 5, cheapest = cheapest, t = NOW } end
    return { status = "lowest", ahead = 0, cheapest = cheapest, t = NOW }
  end
  AL.CheckUndercuts(verdict)
  eq(#cards, 1, "undercut: one card")
  eq(cards[1] and cards[1].name, "Linen Cloth", "undercut: the item name from the link")
  eq(cards[1] and cards[1].detail, ("Someone lists it at %s, %s under yours"):format(U.Coins(200), U.Coins(100)),
    "undercut: their price and the gap")
  eq(played[1], 3081, "undercut: its own sound")
  AL.CheckUndercuts(verdict)
  eq(#cards, 1, "undercut: the same price never shows twice")
  cheapest = 150; clock = clock + 10
  AL.CheckUndercuts(verdict)
  eq(#cards, 2, "undercut: a lower price shows again")
  cheapest = 180
  AL.CheckUndercuts(verdict)
  eq(#cards, 2, "undercut: a price back up shows nothing")
  cheapest = 400
  AL.CheckUndercuts(verdict)
  eq(#cards, 2, "undercut: the lowest shows nothing")
  AL.CheckUndercuts(function(r) return { status = "matched", tied = 3, ahead = 0, cheapest = r.unit, t = NOW } end)
  eq(#cards, 2, "undercut: matched at the lowest shows nothing")
  s = A.DB.Get().settings
  s.alertUndercut = false; cheapest = 100
  AL.CheckUndercuts(verdict)
  eq(#cards, 2, "undercut switch off: no card")
  s.alertUndercut = nil

  -- many at once: MAX_UNDERCUT cards and one that counts the rest
  reset()
  local list = {}
  for i = 1, AL.MAX_UNDERCUT + 4 do
    list[i] = { auctionID = 100 + i, itemID = 2589, ilvl = 5, suffix = 0, qty = 1, buyout = 1000 + i, status = 0 }
  end
  own(list)
  cheapest = 500
  AL.CheckUndercuts(verdict)
  eq(#cards, AL.MAX_UNDERCUT + 1, "many undercuts: capped, plus one card for the rest")
  eq(cards[#cards] and cards[#cards].name, ("%s more postings"):format(4), "many undercuts: the rest counted")
  eq(cards[#cards] and cards[#cards].icon, AL.MORE_ICON, "many undercuts: the count card has its own icon")
  eq(cards[#cards] and cards[#cards].detail, nil, "many undercuts: the count card has no line of its own")
  cheapest = 400; cards = {}
  AL.CheckUndercuts(verdict)
  eq(cards[#cards] and cards[#cards].name, ("%s more postings"):format(4), "many undercuts again: the rest counted")
  eq(#played, 1, "many undercuts: one sound")

  -- ## An Auctionator scan: an item's lowest price under your own lowest for it. The rows hold your listings too.
  reset()
  own({ { auctionID = 1, itemID = 2589, ilvl = 0, suffix = 0, qty = 10, buyout = 3000, status = 0 },
    { auctionID = 5, itemID = 2589, ilvl = 0, suffix = 0, qty = 5, buyout = 1250, status = 0 },
    { auctionID = 2, itemID = 2592, ilvl = 0, suffix = 0, qty = 1, buyout = 500, status = 0 },
    { auctionID = 3, itemID = 7000, ilvl = 30, suffix = 1200, qty = 1, buyout = 50000, status = 0 },
    { auctionID = 6, itemID = 7001, ilvl = 33, suffix = 0, qty = 1, buyout = 50000, status = 0 },
    { auctionID = 4, itemID = 2996, ilvl = 0, suffix = 0, qty = 1, buyout = 900, status = 1 } })
  local function srow(id, units, price)
    return { itemKey = { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, totalQuantity = units,
      minPrice = price, containsOwnerItem = false }
  end
  local function scanOf(rows) return { family = "incremental", data = rows, n = #rows } end
  -- yours at 300 and 250: the 250 row is your own, nobody is under you
  local data = { srow(2589, 15, 250), srow(2592, 3, 500), srow(7000, 1, 100), srow(7001, 1, 100), srow(2996, 5, 1) }
  AL.OnScanComplete(scanOf(data))
  eq(#cards, 0, "scan: your own lowest listing is no undercut")
  -- someone at 240: both your auctions of it are under
  data[1] = srow(2589, 18, 240)
  AL.OnScanComplete(scanOf(data))
  eq(#cards, 2, "scan: an item under your lowest: each of your auctions of it")
  eq(cards[1] and cards[1].itemID, 2589, "scan: Linen Cloth")
  eq(cards[1] and cards[1].detail, ("Someone lists it at %s, %s under yours"):format(U.Coins(240), U.Coins(60)),
    "scan: the farthest under first, from your 300")
  eq(cards[2] and cards[2].detail, ("Someone lists it at %s, %s under yours"):format(U.Coins(240), U.Coins(10)),
    "scan: then your 250")
  AL.OnScanComplete(scanOf(data))
  eq(#cards, 2, "scan: the next scan at that price shows nothing")

  -- ## Valuable drop (AGB-377): a loot record worth DropMin or more (qty x the AH value after the cut, else vendor)
  local M, H = A.Market, A.History
  local realHeld, realVendor = M.HeldValue, H.VendorPrice
  local held = { ["4306"] = 2000, ["7910"] = 150000 }
  M.HeldValue = function(key) return held[key] end
  H.VendorPrice = function(id) return id == 12360 and 120000 or nil end
  reset()
  AL.OnLoot({ itemID = 7910, qty = 1, source = "mob", sourceName = "Stonevault Ambusher" })
  eq(#cards, 1, "drop: a 15g item gets a card at the 10g default")
  c = cards[1] or {}
  eq(c.kind, "drop", "drop: kind"); eq(c.itemID, 7910, "drop: item id for the icon"); eq(c.count, 1, "drop: count")
  eq(c.detail, ("Worth %s · from %s"):format(U.Coins(150000), "Stonevault Ambusher"), "drop: its worth and the mob")
  eq(played[1], 891, "drop: the coin sound")
  reset()
  AL.OnLoot({ itemID = 4306, qty = 20, source = "mob", sourceName = "Defias Pillager" })
  eq(#cards, 0, "drop: 20 Silk Cloth at 20s each (4g) is under 10g")
  AL.OnLoot({ itemID = 4306, qty = 50, source = "node" })
  eq(cards[1] and cards[1].detail, ("Worth %s"):format(U.Coins(100000)), "drop: a stack counts its quantity; no mob, no name")
  AL.OnLoot({ itemID = 12360, qty = 1, source = "container" })
  eq(cards[2] and cards[2].detail, ("Worth %s"):format(U.Coins(120000)), "drop: no AH value: its vendor price")
  AL.OnLoot({ itemID = 2589, qty = 1, source = "mob" })
  eq(#cards, 2, "drop: no price at all: no card")
  AL.OnLoot({ itemID = 7910, qty = 1, source = "item" })
  eq(#cards, 2, "drop: loot from an item (disenchant, prospect, an opened box) is no drop")
  reset()
  s = A.DB.Get().settings
  s.alertDropMin = 10000
  AL.OnLoot({ itemID = 4306, qty = 20 })
  eq(#cards, 1, "drop: the 1g setting lets 4g through")
  s.alertDropMin = 12345
  eq(AL.DropMin(s), AL.DROP_MIN, "drop: an amount not in the list reads as the default")
  s.alertDropMin, s.alertDrop = nil, false
  AL.OnLoot({ itemID = 7910, qty = 1 })
  eq(#cards, 1, "drop: the switch off shows no card")
  s.alertDrop = nil
  M.HeldValue, H.VendorPrice = realHeld, realVendor

  PlaySound, SOUNDKIT, GetTime, AL.Show = realPlay, realKit, realTime, realShow
  fresh(); AL.Reset()
end
