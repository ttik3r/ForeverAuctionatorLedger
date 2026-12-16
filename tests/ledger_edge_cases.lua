-- Ledger edge cases (AHL-75): the ledger bugs Forever Profiteer lists in its release notes, replayed through
-- our recorder entry points (events, hooks, mocked API returns). Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local saved = { GetInboxNumItems, GetInboxHeaderInfo, GetInboxInvoiceInfo, GetInboxItemLink, C_Mail, C_Item,
    C_AuctionHouse, C_Container, hooksecurefunc, GetTime }

  -- inbox rows: { sender, subject, money, cod, daysLeft, invoice = { GetInboxInvoiceInfo returns } }
  local inbox = {}
  function GetInboxNumItems() return #inbox end
  function GetInboxHeaderInfo(i)
    local m = inbox[i]
    return nil, nil, m.sender or "Auction House", m.subject, m.money or 0, m.cod or 0, m.daysLeft or 30, false, false
  end
  function GetInboxInvoiceInfo(i) local inv = inbox[i].invoice; if inv then return unpack(inv, 1, 12) end end
  GetInboxItemLink, C_Mail, C_Item = nil, nil, nil
  local clock = 1000
  function GetTime() return clock end
  local function won(name, seller, bid, buyout, qty)
    return { subject = "Auction won: " .. name .. (qty > 1 and (" (" .. qty .. ")") or ""),
      invoice = { "buyer", name, seller, bid, buyout, 0, 0, 0, 0, 0, qty, false } }
  end

  local function case(name, fn)
    local ok, err = pcall(fn)
    eq(ok and "ok" or tostring(err), "ok", name .. " runs")
  end

  case("1. a stackable bought across price tiers is recorded at the price paid", function()
    fresh()
    C_Item = { GetItemNameByID = function(id) return id == 2770 and "Copper Ore" or nil end }
    -- One purchase of 17 Copper Ore at a quoted 100 each; the AH fills it from three tiers, one invoice each.
    A.Purchase.RememberCommodity(2770)
    A.Events.Dispatch("COMMODITY_PURCHASE_SUCCEEDED")
    inbox = { won("Copper Ore", "Ann", 1000, 0, 10), won("Copper Ore", "Bob", 600, 0, 5), won("Copper Ore", "Cat", 300, 0, 2) }
    A.Mail.Scan(); A.Mail.Scan()
    local db = A.DB.Get()
    eq(#db.purchases, 3, "tiers: one purchase per invoice")
    local units, spent = {}, 0
    for _, p in ipairs(db.purchases) do units[p.seller] = p.unit; spent = spent + p.price end
    eq(units.Ann, 100, "tier 1 unit"); eq(units.Bob, 120, "tier 2 unit"); eq(units.Cat, 150, "tier 3 unit")
    eq(spent, 1900, "tiers: total is what was paid, not 17 x the quote")
    eq(A.Query.Totals(db, "all", nil, NOW).spent, 1900, "tiers: spent in totals")
    eq(db.purchases[1].itemID, 2770, "tiers: item id from the purchase event")
    -- A client that sends one invoice for the whole fill: its total and the average unit.
    fresh()
    inbox = { won("Copper Ore", "Ann", 1900, 0, 17) }
    A.Mail.Scan()
    eq(A.DB.Get().purchases[1].price, 1900, "one invoice: price paid"); eq(A.DB.Get().purchases[1].unit, 111, "one invoice: average unit")
  end)

  case("2. an auction won by bid is recorded at the bid", function()
    fresh()
    inbox = { won("Rune Sword", "Dan", 800, 1200, 1) }
    A.Mail.Scan()
    local p = A.DB.Get().purchases[1]
    eq(p and p.price, 800, "won by bid: price is the bid"); eq(p and p.unit, 800, "won by bid: unit")
    -- the seller's side of a bid sale: gross is the bid too
    inbox = { { subject = "Auction successful: Rune Sword", money = 760 + 30,
      invoice = { "seller", "Rune Sword", "Eve", 800, 1200, 30, 40, 0, 0, 0, 1, false } } }
    A.Mail.Scan()
    local s = A.DB.Get().sales[1]
    eq(s and s.gross, 800, "sold by bid: gross is the bid"); eq(s and s.cut, 40, "sold by bid: cut")
  end)

  case("3. two posts in quick succession keep their own deposits", function()
    fresh()
    local function loc(id) return { id = id } end
    local deposits = { [2770] = 15, [2771] = 60 }
    C_Item = {
      GetItemLink = function(l) return "|cffffffff|Hitem:" .. l.id .. "::::::::|h[Item " .. l.id .. "]|h|r" end,
      GetItemID = function(l) return l.id end,
    }
    C_AuctionHouse = {
      PostCommodity = function() end, PostItem = function() end, CancelAuction = function() end,
      CalculateCommodityDeposit = function(id, _, qty) return deposits[id] * qty end,
      CalculateItemDeposit = function(l) return l.id == 555 and 400 or 1 end,
    }
    function hooksecurefunc(owner, name, fn)
      local orig = owner[name]
      owner[name] = function(...) local r = orig(...); fn(...); return r end
    end
    A.Posting.InstallHooks()
    -- three posts before the server confirms any of them
    C_AuctionHouse.PostCommodity(loc(2770), 1, 20, 50)
    C_AuctionHouse.PostCommodity(loc(2771), 3, 2, 900)
    C_AuctionHouse.PostItem(loc(555), 2, 1, 5000, 9000)
    A.Posting.OnCreated(11); A.Posting.OnCreated(12); A.Posting.OnCreated(13)
    local by = {}
    for _, p in pairs(A.DB.Get().postings) do by[p.itemID] = p end
    eq(by[2770].deposit, 300, "first post keeps its deposit"); eq(by[2770].auctionID, 11, "first post first auction")
    eq(by[2771].deposit, 120, "second post keeps its deposit"); eq(by[2771].auctionID, 12, "second post second auction")
    eq(by[555].deposit, 400, "item post keeps its deposit"); eq(by[555].unit, 9000, "item post unit from buyout")
    -- the deposit lost on the second one's expiry is its own
    inbox = { { subject = "Auction expired: Item 2771 (2)" } }
    A.Mail.Scan()
    eq(A.DB.Get().failures[1].depositLost, 120, "expiry loses the second post's deposit")
    eq(A.DB.Get().failures[1].postingId, by[2771].id, "expiry matched the second post")
    -- PostItem's bid and buyout are per unit (the sell frame's total is quantity x buyout)
    C_AuctionHouse.PostItem(loc(556), 2, 3, 600, 700)
    C_AuctionHouse.PostItem(loc(557), 2, 2, 450, nil)
    for _, p in pairs(A.DB.Get().postings) do by[p.itemID] = p end
    eq(by[556].unit, 700, "item post of 3 keeps the unit buyout"); eq(by[556].qty, 3, "item post of 3 qty")
    eq(by[557].unit, 450, "bid-only item post keeps the unit bid")
  end)

  case("4. postage and C.O.D. paid to strangers stay mail", function()
    fresh()
    local O, OG = A.Other, A.OtherGold
    local db = A.DB.Get()
    db.gold["Alt-Realm"] = { [1] = 1 }
    local hooks = {}
    function hooksecurefunc(owner, name, fn) hooks[name] = fn end
    local noop = function() end
    local rawT, rawI, rawA, rawS = TakeInboxMoney, TakeInboxItem, AutoLootMailItem, SendMail
    TakeInboxMoney, TakeInboxItem, AutoLootMailItem, SendMail = noop, noop, noop, noop
    local sendMoney, sendCOD, sendPostage = 0, 0, 0
    local rawM, rawC, rawP = GetSendMailMoney, GetSendMailCOD, GetSendMailPrice
    function GetSendMailMoney() return sendMoney end
    function GetSendMailCOD() return sendCOD end
    function GetSendMailPrice() return sendPostage end
    OG.InstallHooks()
    sendMoney, sendCOD, sendPostage = 0, 5000, 30
    hooks.SendMail("Alt", "Bolts (C.O.D.)") -- C.O.D. mail to an own character: only the postage is paid
    clock = clock + 5
    sendMoney, sendCOD, sendPostage = 1000, 0, 30
    hooks.SendMail("Alt", "gold") -- gold to an own character, plus postage
    inbox = { { sender = "Stranger", subject = "For Alt", cod = 900, daysLeft = 20 },
      { sender = "Alt", subject = "Ore", cod = 400, daysLeft = 20 } }
    hooks.TakeInboxItem(1) -- pays a stranger's C.O.D.; the subject names an own character
    hooks.TakeInboxItem(2) -- pays an own character's C.O.D.
    local kinds = {}
    for _, r in ipairs(O.Rows(db, "all", nil, NOW)) do kinds[r.source] = r.kind end
    eq(kinds["Postage to Alt"], "mail", "postage to an own character stays mail")
    eq(kinds["COD to Stranger: For Alt"], "mail", "C.O.D. paid to a stranger stays mail")
    eq(kinds["To Alt: gold"], "transfer", "gold sent to an own character is a transfer")
    eq(kinds["COD to Alt: Ore"], "transfer", "C.O.D. paid to an own character is a transfer (both legs cancel)")
    local postage = 0
    for _, r in ipairs(db.other) do if r.source == "Postage to Alt" then postage = postage + 1 end end
    eq(postage, 2, "each postage recorded")
    local mailRow
    for _, r in ipairs(A.StatsMore.GoldFlow(db, "all", nil, NOW).rows) do if r.key == "mail" then mailRow = r end end
    eq(mailRow and mailRow.out, 30 + 30 + 900, "gold flow: postage and the stranger's C.O.D. are mail spending")
    TakeInboxMoney, TakeInboxItem, AutoLootMailItem, SendMail = rawT, rawI, rawA, rawS
    GetSendMailMoney, GetSendMailCOD, GetSendMailPrice = rawM, rawC, rawP
  end)

  case("4b. postage is the postage, never the gold sent", function()
    fresh()
    local O, OG = A.Other, A.OtherGold
    local db = A.DB.Get()
    db.gold["Aldric Stonehand-PvP"] = { [1] = 1 }
    db.gold["Brynna-Vale"] = { [1] = 1 } -- an own character keyed by its first name (the surname answered as the realm)
    local hooks = {}
    function hooksecurefunc(owner, name, fn) hooks[name] = fn end
    local rawS, rawM, rawC, rawP, rawH = SendMail, GetSendMailMoney, GetSendMailCOD, GetSendMailPrice, HasSendMailItem
    SendMail = function() end
    local money, price, items = 0, 0, 0
    function GetSendMailMoney() return money end
    function GetSendMailCOD() return 0 end
    function GetSendMailPrice() return price end
    function HasSendMailItem(i) return i <= items end
    OG.InstallHooks()
    local function send(to, subject, m, p, n)
      money, price, items = m, p, n
      hooks.SendMail(to, subject)
      clock = clock + 20
    end
    local function last(source)
      for i = #db.other, 1, -1 do if db.other[i].source == source then return db.other[i].amount end end
    end
    send("Brynna Vale", "gold", 7000, 7000, 0) -- the client's price is the gold sent
    eq(last("Postage to Brynna Vale"), -30, "a price equal to the gold sent: the standard postage")
    eq(last("To Brynna Vale: gold"), -7000, "the gold sent once")
    send("Brynna Vale", "more", 4000, 4060, 2) -- the client's price counts the gold in
    eq(last("Postage to Brynna Vale"), -60, "a price with the gold in it: the postage alone")
    send("Stranger", "tip", 10, 30, 0) -- real postage above a tiny gift
    eq(last("Postage to Stranger"), -30, "real postage above the gold sent stays")
    send("Stranger", "tip2", 5000, 5030, 0)
    eq(last("Postage to Stranger"), -30, "to a stranger: the postage alone")
    eq(last("To Stranger: tip2"), -5000, "to a stranger: the gold sent")
    local kinds = {}
    for _, r in ipairs(O.Rows(db, "all", nil, NOW)) do kinds[r.source] = r.kind end
    eq(kinds["To Brynna Vale: gold"], "transfer", "gold sent with the surname to a first-name key is a transfer")
    eq(kinds["To Stranger: tip2"], "mail", "gold sent to a stranger stays mail")
    eq(kinds["Postage to Stranger"], "mail", "postage to a stranger stays mail")
    -- a Journalator import has no attachment count: only a price above any mail's postage holds the gold
    eq(O.SendPostage(5030, 5000), 30, "no attachment count: a price with the gold in it gives the postage")
    eq(O.SendPostage(60, 50), 60, "no attachment count: a price within one mail's postage stays")
    eq(O.SendPostage(5000, 0), 5000, "no gold sent: the price is kept")
    -- One-time repair, for every save, of the lines the old recorder and Journalator imports wrote.
    local t = NOW - 1000
    local A1 = "Aldric Stonehand-PvP"
    local function rec(amount, source, at, char, extra)
      local r = { id = A.DB.NextId(), t = at or t, char = char or A1, house = "PvP-Alliance", kind = "mail", amount = amount, source = source }
      for k, v in pairs(extra or {}) do r[k] = v end
      return r
    end
    local live, fix, keep = {}, {}, {}
    local function pair(sendAmount, sendSource, postAmount, who, at, want, extra, list)
      local s, p = rec(sendAmount, sendSource, at, nil, extra), rec(postAmount, "Postage to " .. who, at, nil, extra)
      list = list or live
      list[#list + 1] = s; list[#list + 1] = p
      if want then fix[#fix + 1] = { p, want, sendSource } else keep[#keep + 1] = { p, postAmount, sendSource } end
      return s, p
    end
    -- the bug's shapes
    pair(-7000, "To Brynna Vale: gold", -7000, "Brynna Vale", t, -30)            -- the postage equal to the gold
    pair(-4000, "To Stranger", -4030, "Stranger", t + 10, -30)                  -- the gold plus 30c, no subject
    pair(-4000, "To Stranger: kit", -4090, "Stranger", t + 20, -90)             -- the gold plus 30c per attachment
    pair(-250, "To Brynna Vale: small", -250, "Brynna Vale", t + 30, -30)        -- under 3.6g, equal
    pair(-60, "To Brynna Vale: tiny", -60, "Brynna Vale", t + 40, -30)           -- equal and a multiple of 30c
    pair(-100, "To Brynna Vale: coins", -130, "Brynna Vale", t + 50, -30)        -- under 3.6g, the gold plus 30c
    pair(-8000, "To Corin Duskmane: j", -8000, "Corin Duskmane", t + 60, -30,
      { src = "journalator", key = "k1", imp = 1 })                             -- a Journalator import
    -- the postage line apart from its gold line, other records in between and a second later
    local gap = rec(-6000, "To Brynna Vale: apart", t + 70)
    live[#live + 1] = gap
    for i = 1, 6 do live[#live + 1] = rec(-5, "Vendor " .. i, t + 70, nil, { kind = "vendor" }) end
    local gapPost = rec(-6000, "Postage to Brynna Vale", t + 71)
    live[#live + 1] = gapPost
    fix[#fix + 1] = { gapPost, -30, "apart" }
    -- archived months
    local arch = {}
    pair(-9000, "To Brynna Vale: old", -9000, "Brynna Vale", t - 40 * 86400, -30, nil, arch)
    pair(-200, "To Brynna Vale: old small", -230, "Brynna Vale", t - 41 * 86400, -30, nil, arch)
    -- left as they are: real postage, items only, no pair
    pair(-5000, "To Stranger: real", -30, "Stranger", t + 100)                  -- a real 30c beside gold
    pair(-5000, "To Stranger: full", -360, "Stranger", t + 110)                 -- a real 12-attachment postage
    pair(-30, "To Stranger: 3 items", -90, "Stranger", t + 120)                 -- 30c gift, 3 attachments: could be real
    pair(-10, "To Stranger: gift", -30, "Stranger", t + 130)                    -- real postage above a tiny gift
    local itemsOnly = rec(-360, "Postage to Stranger", t + 140)                 -- items only, no gold line
    local alone = rec(-5000, "Postage to Someone", t + 500)                     -- no gold sent with it
    local otherChar = rec(-6000, "Postage to Stranger", t + 10, "Brynna-Vale")  -- another character's postage
    local far = rec(-7000, "Postage to Corin Duskmane", t + 200)                -- its gold line too far apart
    local farSend = rec(-7000, "To Corin Duskmane: far", t + 215)
    for _, r in ipairs({ itemsOnly, alone, otherChar, far, farSend }) do live[#live + 1] = r end
    db.other = live
    db.archive = { ["2026-10"] = { other = arch } }
    db.applied.sendPostage2 = nil
    A.DB.Init()
    for _, f in ipairs(fix) do eq(f[1].amount, f[2], "repair: " .. f[3]) end
    for _, k in ipairs(keep) do eq(k[1].amount, k[2], "repair leaves: " .. k[3]) end
    eq(itemsOnly.amount, -360, "repair leaves: an items-only postage")
    eq(alone.amount, -5000, "repair leaves: a postage with no gold sent beside it")
    eq(otherChar.amount, -6000, "repair leaves: another character's line")
    eq(far.amount, -7000, "repair leaves: a gold line more than a couple of seconds away")
    eq(live[1].amount, -7000, "repair: the gold sent is untouched")
    eq(A.DB.Get().applied.sendPostage2, true, "repair: marked done")
    eq(O.RepairSendPostage({ db.other, arch }), 0, "repair: a second run changes nothing")
    -- a save from before the rename: the copy to FAL_DB keeps the records as they were, and the repair runs on it
    local s1, p1 = rec(-7000, "To Brynna Vale: before", t + 300), rec(-7000, "Postage to Brynna Vale", t + 300)
    db.other[#db.other + 1] = s1; db.other[#db.other + 1] = p1
    db.applied.sendPostage2 = nil
    local meta, bak, oldDB = FAL_META, FAL_BAK, AHLEDGER_DB
    AHLEDGER_DB, FAL_DB, FAL_META, FAL_BAK = db, nil, nil, nil
    eq(A.Rename.Saves(), true, "rename: the old save is copied")
    A.DB.Init()
    local copied
    for _, r in ipairs(FAL_DB.other) do if r.source == "Postage to Brynna Vale" and r.t == t + 300 then copied = r end end
    eq(copied and copied.amount, -30, "rename: the copied save is repaired")
    eq(p1.amount, -7000, "rename: the old save stays as it was loaded")
    AHLEDGER_DB, FAL_META, FAL_BAK = oldDB, meta, bak
    SendMail, GetSendMailMoney, GetSendMailCOD, GetSendMailPrice, HasSendMailItem = rawS, rawM, rawC, rawP, rawH
  end)

  case("5. identical mails each count once", function()
    local function setup()
      fresh()
      for i = 1, 5 do
        A.Posting.Add({ itemID = 36901, link = "|cffffffff|Hitem:36901::::::::|h[Goldclover]|h|r", qty = 1, unit = 500, duration = 1, deposit = 10 })
        A.Posting.OnCreated(100 + i)
      end
      inbox = {}
      for i = 1, 5 do inbox[i] = { subject = "Auction expired: Goldclover", daysLeft = 30 } end
    end
    local function check(label)
      local db, posts = A.DB.Get(), {}
      eq(#db.failures, 5, label .. ": five expiries")
      local lost = 0
      for _, f in ipairs(db.failures) do
        lost = lost + (f.depositLost or 0)
        if f.postingId then posts[f.postingId] = true end
      end
      local n = 0; for _ in pairs(posts) do n = n + 1 end
      eq(n, 5, label .. ": each matched its own posting"); eq(lost, 50, label .. ": each deposit lost once")
    end
    setup()
    A.Mail.Scan(); A.Mail.Scan()
    check("one scan")
    for _ = 1, 5 do table.remove(inbox, 1); A.Mail.Scan() end -- taken one by one, a scan after each
    check("taken one by one")
    -- a mass opener takes all five in one burst; the inbox empties before any update event
    setup()
    local rawT = TakeInboxItem
    TakeInboxItem = function() end
    function hooksecurefunc(owner, name, fn)
      local orig = owner[name]
      owner[name] = function(...) local r = orig(...); fn(...); return r end
    end
    A.Mail.InstallHooks()
    clock = clock + 100 -- clear of any earlier burst
    A.Events.Dispatch("MAIL_SHOW")
    for i = 1, 5 do TakeInboxItem(i) end
    inbox = {}
    A.Events.Dispatch("MAIL_INBOX_UPDATE")
    check("mass opener")
    TakeInboxItem = rawT
  end)

  case("6. several vendor sales in a row stay separate", function()
    fresh()
    local OG, O = A.OtherGold, A.Other
    local money = 100000
    local rawMoney, rawInfo, rawUse = GetMoney, GetItemInfo, UseContainerItem
    function GetMoney() return money end
    local bag = {
      { link = "|cffffffff|Hitem:2589::::::::|h[Linen Cloth]|h|r", count = 5, price = 5 },
      { link = "|cffffffff|Hitem:2592::::::::|h[Wool Cloth]|h|r", count = 4, price = 10 },
      { link = "|cffffffff|Hitem:4306::::::::|h[Silk Cloth]|h|r", count = 1, price = 30 },
    }
    local byLink = {}
    for _, b in ipairs(bag) do byLink[b.link] = b end
    C_Container = { GetContainerItemInfo = function(_, slot) return { hyperlink = bag[slot].link, stackCount = bag[slot].count } end }
    function GetItemInfo(link) local b = byLink[link]; return link:match("%[(.-)%]"), nil, nil, nil, nil, nil, nil, nil, nil, nil, b and b.price end
    local hooks = {}
    function hooksecurefunc(owner, name, fn) hooks[name] = fn end
    UseContainerItem = function() end
    OG.InstallHooks()
    A.Events.Dispatch("PLAYER_LOGIN")
    A.Events.Dispatch("MERCHANT_SHOW")
    clock = clock + 10
    -- two sales before the client reports money: the first PLAYER_MONEY already holds both
    hooks.UseContainerItem(0, 1); hooks.UseContainerItem(0, 2)
    money = money + 25 + 40
    A.Events.Dispatch("PLAYER_MONEY"); A.Events.Dispatch("PLAYER_MONEY")
    clock = clock + 1
    hooks.UseContainerItem(0, 3); money = money + 30; A.Events.Dispatch("PLAYER_MONEY")
    A.Events.Dispatch("MERCHANT_CLOSED")
    local got = {}
    for _, r in ipairs(A.DB.Get().other) do got[#got + 1] = r.source .. "=" .. r.amount end
    eq(table.concat(got, ","), "Linen Cloth \195\151 5=25,Wool Cloth \195\151 4=40,Silk Cloth=30", "each sale is its own record at its own amount")
    eq(#O.Rows(A.DB.Get(), "all", nil, NOW, { vendor = true }), 3, "three vendor rows")
    GetMoney, GetItemInfo, UseContainerItem = rawMoney, rawInfo, rawUse
    OG.vendor.open, OG.vendor.closedAt = false, nil -- later tests run on an earlier clock
  end)

  case("7. loot just after a disenchant is not its yield", function()
    fresh()
    local REC, db = A.DestroyRec, A.DB.Get()
    local raw = { GetNumLootItems, GetLootSlotType, GetLootSlotLink, GetLootSlotInfo, GetLootSourceInfo, GetItemInfoInstant, GetItemInfo }
    local bags = { [555] = 1 }
    C_Container = { GetContainerNumSlots = function(b) return b == 0 and 1 or 0 end,
      GetContainerItemInfo = function() return bags[555] > 0 and { itemID = 555, stackCount = bags[555] } or nil end }
    local loot, readable = {}, true
    function GetNumLootItems() return #loot end
    function GetLootSlotType() return 1 end
    function GetLootSlotLink(i) return readable and ("|cff1eff00|Hitem:" .. loot[i][1] .. "::::::::|h[x]|h|r") or nil end
    function GetLootSlotInfo(i) return nil, nil, loot[i][2] end
    GetLootSourceInfo = nil -- a client without loot source GUIDs: the corpse looks like any loot
    function GetItemInfoInstant(n) if n == "Sword" then return 555 end end
    function GetItemInfo() return "Sword", nil, 2, 25 end
    local function disenchant()
      REC.Reset(); bags[555] = 1
      A.Events.Dispatch("UNIT_SPELLCAST_SENT", "player", "Sword", "g", 13262)
      bags[555] = 0
      A.Events.Dispatch("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 13262)
    end
    -- the disenchant's own window is recorded; a corpse looted a second later is not
    disenchant(); clock = clock + 1
    loot = { { 10940, 2 } }; A.Events.Dispatch("LOOT_OPENED")
    eq(#db.destroys, 1, "disenchant recorded")
    clock = clock + 1
    loot = { { 2589, 3 }, { 10940, 1 } }; A.Events.Dispatch("LOOT_OPENED")
    eq(#db.destroys, 1, "corpse loot after a recorded disenchant is not counted")
    eq(db.destroys[1].results[1][2], 2, "yield is the disenchant window only")
    -- the disenchant's window shows nothing readable: the corpse looted next must not stand in for it
    disenchant(); clock = clock + 1
    readable, loot = false, { { 10940, 2 } }; A.Events.Dispatch("LOOT_OPENED")
    readable = true
    clock = clock + 1
    loot = { { 2589, 3 } }; A.Events.Dispatch("LOOT_OPENED")
    eq(#db.destroys, 1, "corpse loot after an unreadable disenchant window is not counted")
    GetNumLootItems, GetLootSlotType, GetLootSlotLink, GetLootSlotInfo, GetLootSourceInfo, GetItemInfoInstant, GetItemInfo = unpack(raw, 1, 7)
    REC.Reset()
  end)

  case("8. items with no sell price are never a vendor option", function()
    fresh()
    local H, SA = A.History, A.SellAdvisor
    local rawAuc, rawGI, rawAfter = Auctionator, GetItemInfo, SA.after
    local rawCurrent, rawByKey, rawHistory = H.Current, H.PriceByKey, H.History
    C_Item = nil
    -- Auctionator's vendor price for Blinding Powder (5530) is what a merchant charges for it; the client
    -- says it sells for nothing. Linen (2589) sells for 13. 9999 is uncached, flagged hasNoValue in the bag.
    Auctionator = { API = { v1 = {
      GetAuctionPriceByItemID = function(_, id) return ({ [5530] = 20, [2589] = 5, [9999] = 8 })[id] end,
      GetVendorPriceByItemID = function(_, id) return ({ [5530] = 2500, [9999] = 100 })[id] end,
    } } }
    local sells = { [5530] = { "Blinding Powder", 0 }, [2589] = { "Linen Cloth", 13 } }
    function GetItemInfo(x)
      local id = type(x) == "number" and x or tonumber(tostring(x):match("item:(%d+)"))
      local e = sells[id]
      if e then return e[1], nil, 1, 1, 1, nil, nil, 20, nil, nil, e[2] end
    end
    H.Current = function(id) return Auctionator.API.v1.GetAuctionPriceByItemID(nil, id) end
    H.PriceByKey = function() return nil end
    H.History = function() return {} end
    eq(H.VendorPrice(5530), nil, "no sell price: no vendor price, whatever Auctionator has")
    eq(H.VendorPrice(2589), 13, "client sell price")
    eq(H.VendorPrice(9999), nil, "uncached item: unknown, never Auctionator's merchant price")
    local db = A.DB.Get()
    local v = SA.Evaluate({ itemID = 5530 }, SA.Context(db, NOW, "faction"))
    eq(v and v.best, "ah", "Blinding Powder: AH, not vendor"); eq(v and v.options.vendor, nil, "Blinding Powder: no vendor option")
    eq(v and v.runner, nil, "Blinding Powder: no vendor runner-up")
    local tip = SA.ForItem({ itemID = 5530, flags = {} }, NOW)
    eq(tip and tip.best, "ah", "tooltip verdict is not vendor")
    eq(SA.Evaluate({ itemID = 2589 }, SA.Context(db, NOW, "faction")).best, "vendor", "a sellable item still vendors")
    -- Bags tab: no vendor group entry for unsellable items
    local queue = {}
    SA.after = function(_, fn) queue[#queue + 1] = fn end
    local bag = {
      { itemID = 5530, stackCount = 20, hyperlink = "|Hitem:5530|h[Blinding Powder]|h", hasNoValue = true },
      { itemID = 2589, stackCount = 4, hyperlink = "|Hitem:2589|h[Linen Cloth]|h" },
      { itemID = 9999, stackCount = 1, hyperlink = "|Hitem:9999|h[Keepsake]|h", hasNoValue = true },
    }
    C_Container = { GetContainerNumSlots = function(b) return b == 0 and #bag or 0 end,
      GetContainerItemInfo = function(b, s) return b == 0 and bag[s] or nil end }
    SA.Scan()
    while #queue > 0 do table.remove(queue, 1)() end
    local R, where = SA.state.result, {}
    for _, g in ipairs(R and R.groups or {}) do for _, it in ipairs(g.items) do where[it.itemID] = g.action end end
    eq(where[5530], "ah", "bags: Blinding Powder grouped for the AH")
    eq(where[9999], "ah", "bags: hasNoValue item is never a vendor sale")
    eq(where[2589], "vendor", "bags: linen still sells to a vendor")
    Auctionator, GetItemInfo, SA.after = rawAuc, rawGI, rawAfter
    H.Current, H.PriceByKey, H.History = rawCurrent, rawByKey, rawHistory
  end)

  GetInboxNumItems, GetInboxHeaderInfo, GetInboxInvoiceInfo, GetInboxItemLink, C_Mail, C_Item,
    C_AuctionHouse, C_Container, hooksecurefunc, GetTime = unpack(saved, 1, 10)
  fresh()
end
