-- Tests for FAL-510: the tooltip's sell-through ("Your postings: 7 of 9 sold"), "Dropped by", the other auction house's price
-- and the Disenchant AH choice (settings.tooltip.deAH). Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local T, IS, U, DD, H, M = A.Tooltip, A.ItemStats, A.Util, A.DEDeals, A.History, A.Market
  local F, DS = A.Farming, A.DropSources
  local function plain(s) return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
  local function flat(r) return r and plain(r.text .. "|" .. (r.right or "")) end
  local function rowsOf(S, Mk, cfg, mods, key)
    local out = {}
    for _, l in ipairs(T.BuildLines(S, Mk, cfg, mods or {}, NOW)) do
      if l.key == key then out[#out + 1] = plain(l.text .. "|" .. (l.right or "")) end
    end
    return out
  end
  local def = T.Defaults()

  -- ## Defaults: the new lines sit under their topic with the modes asked for; an old save gets them from T.Config, and the
  -- lines migration leaves them alone
  eq(def.lines.sellThrough, "off", "sell-through: off by default")
  eq(def.lines.droppedBy, "off", "dropped by: off by default")
  eq(def.lines.otherAH, "off", "the other AH: off by default")
  eq(def.lines.failed, "off", "the unsold breakdown is off by default")
  eq(def.deAH, "home", "Disenchant prices at the home AH by default")
  local order = {}
  for i, l in ipairs(T.LINES) do order[l.key] = i end
  eq(order.sellThrough ~= nil and order.sellThrough < order.sold and order.sellThrough > order.marketVolume, true, "sell-through leads your trades")
  eq(order.otherAH ~= nil and order.otherAH > order.market and order.otherAH < order.sparks, true, "the other AH sits with the market rows")
  eq(order.droppedBy ~= nil and order.droppedBy > order.owned and order.droppedBy < order.recipeWhere, true, "dropped by sits with the item's values")
  do
    local s = { tooltip = { lines = { disenchant = "shift", sold = "always" } } } -- a save from before: no linesV, none of the new keys
    A.DB.MigrateSettings(s)
    eq(s.tooltip.lines.sellThrough == nil and s.tooltip.lines.droppedBy == nil and s.tooltip.lines.otherAH == nil, true, "the migration writes none of the new lines")
    eq(s.tooltip.deAH, nil, "nor the Disenchant AH")
    local c = T.Config(s)
    eq(c.lines.sellThrough .. c.lines.droppedBy .. c.lines.otherAH .. c.deAH, "offoffoffhome", "Config fills the new lines and the AH choice")
    s.tooltip.lines.droppedBy, s.tooltip.lines.otherAH, s.tooltip.deAH = "always", "off", "best"
    A.DB.MigrateSettings(s); c = T.Config(s)
    eq(c.lines.droppedBy .. c.lines.otherAH .. c.deAH, "alwaysoffbest", "a choice stays")
    s.tooltip.deAH = "nowhere"
    eq(T.Config(s).deAH, "home", "an invalid Disenchant AH falls back to home")
  end

  -- ## Sell-through: "Your postings | 7 of 9 sold", units sold of those sold, expired and cancelled; no auctions, no row
  eq(flat(T.SellThroughText({ soldQty = 7, lostQty = 2 })), "Your postings|7 of 9 sold", "sold of sold, expired and cancelled")
  eq(flat(T.SellThroughText({ soldQty = 0, lostQty = 2 })), "Your postings|0 of 2 sold", "none sold still says so")
  eq(flat(T.SellThroughText({ soldQty = 3, lostQty = 0 })), "Your postings|3 of 3 sold", "all sold")
  eq(T.SellThroughText({ soldQty = 0, lostQty = 0 }), nil, "never posted: no row")
  do
    fresh(); local db = A.DB.Get()
    db.postings[1] = { id = 1, itemID = 700, item = "Herb", qty = 9, unit = 1000, duration = 1, deposit = 5, char = "Hero-Realm", t = NOW - 86400 }
    db.sales[1] = { id = 1, itemID = 700, itemName = "Herb", qty = 7, gross = 7000, cut = 350, postingId = 1, char = "Hero-Realm", t = NOW - 3600 }
    db.failures[1] = { id = 2, itemID = 700, itemName = "Herb", qty = 1, kind = "expired", depositLost = 5, postingId = 1, char = "Hero-Realm", t = NOW - 3000 }
    db.failures[2] = { id = 3, itemID = 700, itemName = "Herb", qty = 1, kind = "cancelled", depositLost = 0, postingId = 1, char = "Hero-Realm", t = NOW - 2000 }
    db.sales[2] = { id = 4, itemID = 700, itemName = "Herb", qty = 5, gross = 5000, cut = 250, postingId = 1, char = "Hero-Realm", t = NOW - 30 * 86400 }
    A.Data.Changed(); IS.Invalidate()
    local cfg = T.Config()
    cfg.lines.sellThrough = "always"
    local S, Mk = T.Gather({ itemID = 700, name = "Herb" }, nil, cfg, NOW)
    eq(rowsOf(S, Mk, cfg, {}, "sellThrough")[1], "Your postings|7 of 9 sold", "your records: the week's units; the old sale is outside the 7 d period")
    cfg.period = "all"; IS.Invalidate()
    S, Mk = T.Gather({ itemID = 700, name = "Herb" }, nil, cfg, NOW)
    eq(rowsOf(S, Mk, cfg, {}, "sellThrough")[1], "Your postings|12 of 14 sold", "the Period setting decides the period")
    cfg.period = "7d"; IS.Invalidate()
    S, Mk = T.Gather({ itemID = 701, name = "Never posted" }, nil, cfg, NOW)
    eq(#rowsOf(S, Mk, cfg, {}, "sellThrough"), 0, "an item you never posted: no row")
    -- the default tooltip with nothing held is the old one plus this row
    S, Mk = T.Gather({ itemID = 700, name = "Herb" }, nil, cfg, NOW)
    cfg.lines.sellThrough = "off"
    local without = T.BuildLines(S, Mk, cfg, {}, NOW)
    cfg.lines.sellThrough = "always"
    local withRow = T.BuildLines(S, Mk, cfg, {}, NOW)
    eq(#withRow, #without + 1, "the default block gains the sell-through row and nothing else")
    local i, j, extra = 1, 1, nil
    while i <= #withRow do
      if without[j] and withRow[i].key == without[j].key and withRow[i].text == without[j].text then j = j + 1
      else extra = extra and "more than one" or withRow[i].key end
      i = i + 1
    end
    eq(extra, "sellThrough", "the one row that is new")
    cfg.lines.sellThrough = "off"
    eq(#rowsOf(S, Mk, cfg, { shift = true }, "sellThrough"), 0, "Off: no row")
    cfg.lines.sellThrough = "always"
  end

  -- ## Dropped by: the top three mobs, then "+n more"; your own loot rates win over the Classic data
  local STATIC = { mobs = {
    { name = "Defias Pillager", pct = 1.2, zone = "Westfall" }, { name = "Murloc Tidehunter", pct = 0.5, zone = "Elwynn Forest" },
    { name = "Gnoll Brute", pct = 8 }, { name = "Kobold Miner", pct = 2.5, zone = "Elwynn Forest" }, { name = "Harvest Golem", pct = 0.1, zone = "Westfall" } } }
  local drops = T.DropRows(STATIC, nil)
  eq(#drops, 5, "every Classic mob is a row"); eq(drops[1].name, "Gnoll Brute", "by percent, highest first"); eq(drops[2].name, "Kobold Miner", "second")
  local lines = T.DroppedByText(drops)
  eq(#lines, 5, "the header, three mobs and the rest")
  eq(flat(lines[1]), "Dropped by|", "the header row")
  eq(flat(lines[2]), T.DE_INDENT .. "Gnoll Brute|8%", "the best mob and its percent")
  eq(plain(lines[3].text), T.DE_INDENT .. "Kobold Miner (Elwynn Forest)", "the zone follows the name")
  eq(plain(lines[3].right), "2.5%", "a fraction of a percent keeps its decimal")
  eq(plain(lines[4].right), "1.2%", "third mob")
  eq(plain(T.DroppedByText({ { name = "Rare", pct = 0.04 } })[2].right), "<0.1%", "under 0.05% is not 0%")
  eq(plain(T.DroppedByText({ { name = "Rare", pct = 0.06 } })[2].right), "0.1%", "0.06% rounds to 0.1%")
  eq(flat(lines[5]), T.DE_INDENT .. "+2 more|", "the mobs left out")
  eq(#T.DroppedByText(T.DropRows({ mobs = { STATIC.mobs[1], STATIC.mobs[2] } }, nil)), 3, "two mobs: no more row")
  eq(T.DroppedByText(T.DropRows({ mobs = {} }, nil)), nil, "a world drop with no mob: nothing")
  eq(T.DroppedByText(T.DropRows(nil, nil)), nil, "no data: nothing")
  -- your own loot: n of m kills replaces the Classic percent of that mob; a mob only you saw drop it joins
  local own = { { mob = { name = "Murloc Tidehunter", zone = "Elwynn Forest" }, n = 15, m = 20, rate = 0.75 },
    { mob = { name = "Stranger", zone = "Duskwood" }, n = 1, m = 50, rate = 0.02 } }
  drops = T.DropRows(STATIC, own)
  eq(#drops, 6, "your mob joins the list"); eq(drops[1].name, "Murloc Tidehunter", "your 75% tops the list"); eq(drops[2].name, "Gnoll Brute", "8% still tops 2%")
  local byName = {}
  for _, d in ipairs(drops) do byName[d.name] = d end
  eq(byName["Murloc Tidehunter"].pct, 75, "your 15 of 20 replaces the Classic 0.5%"); eq(byName["Murloc Tidehunter"].n, 15, "with your counts")
  eq(byName["Defias Pillager"].pct, 1.2, "other mobs keep the Classic percent")
  eq(byName["Stranger"].pct, 2, "a rate is a percent")
  eq(T.DropRows(nil, own)[1].name, "Murloc Tidehunter", "your own loot alone is enough")
  lines = T.DroppedByText(T.DropRows(nil, { own[1] }))
  eq(plain(lines[2].right), "75% (15 of 20)", "your own rows say how many kills it is from")
  -- a few kills say nothing: 1 kill with 1 drop does not outrank a real 8% source, the Classic percent stays with your count beside it
  local few = T.DropRows(STATIC, { { mob = { name = "Gnoll Brute", zone = "Elwynn Forest" }, n = 1, m = 1, rate = 1 } })
  eq(few[1].name .. few[1].pct, "Gnoll Brute8", "1 of 1 kills keeps the Classic 8%"); eq(few[1].n .. "/" .. few[1].m, "1/1", "with your count beside it")
  eq(plain(T.DroppedByText(few)[2].right), "8% (1 of 1)", "shown as the Classic percent and your count")
  local fewMob = { mob = { name = "Newcomer", zone = "Duskwood" }, n = 1, m = 1, rate = 1 }
  local mixed = T.DropRows(nil, { fewMob, own[1] })
  eq(mixed[1].name .. "|" .. mixed[2].name, "Murloc Tidehunter|Newcomer", "a mob only a few kills show sorts after the real ones")
  eq(mixed[2].pct, nil, "and has no percent"); eq(plain(T.DroppedByText(mixed)[3].right), "(1 of 1)", "only its count")
  fewMob.m = F.FEW_KILLS; fewMob.n, fewMob.rate = 4, 0.2
  eq(T.DropRows(nil, { fewMob })[1].pct, 20, "from FEW_KILLS kills on the rate counts")
  -- the data: Gather asks only while the line is on, and only for items with a source
  do
    fresh(); local db = A.DB.Get()
    local realFor, realTimer = DS.ForItem, C_Timer
    DS.ForItem = function(id) return id == 4242 and STATIC or nil end
    C_Timer = nil -- no timer: the build of your mobs runs in the call (the client's runs on the next frame)
    local cfg = T.Config()
    local EARLY = NOW - 1000 -- before the cache window of the next calls
    local S, Mk = T.Gather({ itemID = 4242, name = "Charm" }, nil, cfg, EARLY)
    eq(S.drops, nil, "off by default: nothing is looked up")
    eq(#rowsOf(S, Mk, cfg, { shift = true, alt = true, ctrl = true }, "droppedBy"), 0, "off by default: no rows")
    cfg.lines.droppedBy = "shift"
    S, Mk = T.Gather({ itemID = 4242, name = "Charm" }, nil, cfg, EARLY)
    eq(#rowsOf(S, Mk, cfg, {}, "droppedBy"), 0, "Shift: hidden with nothing held")
    local rows = rowsOf(S, Mk, cfg, { shift = true }, "droppedBy")
    eq(#rows, 5, "Shift held: the header, three mobs and the rest"); eq(rows[2], T.DE_INDENT .. "Gnoll Brute|8%", "the first mob")
    S, Mk = T.Gather({ itemID = 4243, name = "Other" }, nil, cfg, EARLY)
    eq(#rowsOf(S, Mk, cfg, { shift = true }, "droppedBy"), 0, "an item no mob drops: no rows")
    -- your loot: kills of a mob are its looted corpses
    local loot = {}
    local function kill(i, withItem)
      loot[#loot + 1] = { t = NOW - 1000 + i, char = "Hero-Realm", itemID = withItem and 4242 or 11, qty = 1, source = "mob",
        sourceName = "Gnoll Brute", guid = "C-" .. i, zone = "Elwynn Forest" }
    end
    for i = 1, 4 do kill(i, i <= 1) end -- 1 of 4 kills: too few to replace the Classic percent
    db.loot = loot; A.Data.Changed(); IS.Invalidate()
    S, Mk = T.Gather({ itemID = 4242, name = "Charm" }, nil, cfg, NOW)
    rows = rowsOf(S, Mk, cfg, { shift = true }, "droppedBy")
    eq(rows[2], T.DE_INDENT .. "Gnoll Brute (Elwynn Forest)|8% (1 of 4)", "1 of 4 kills keeps the Classic 8% with your count: " .. tostring(rows[2]))
    -- enough kills replace it; new kills inside the cache window are picked up after it
    for i = 5, 20 do kill(i, i <= 10) end
    A.Data.Changed(); IS.Invalidate()
    S, Mk = T.Gather({ itemID = 4242, name = "Charm" }, nil, cfg, NOW + 2 * F.OWN_TTL + 2)
    eq(rowsOf(S, Mk, cfg, { shift = true }, "droppedBy")[2], T.DE_INDENT .. "Gnoll Brute (Elwynn Forest)|35% (7 of 20)", "20 kills: your rate replaces the Classic 8%")
    for i = 21, 30 do kill(i, true) end
    A.Data.Changed(); IS.Invalidate()
    S, Mk = T.Gather({ itemID = 4242, name = "Charm" }, nil, cfg, NOW + 4 * F.OWN_TTL)
    eq(rowsOf(S, Mk, cfg, { shift = true }, "droppedBy")[2], T.DE_INDENT .. "Gnoll Brute (Elwynn Forest)|57% (17 of 30)", "after the cache window: the new kills count")
    DS.ForItem, C_Timer = realFor, realTimer
    db.loot = {}; A.Data.Changed(); IS.Invalidate()
  end

  -- ## The other AH: its lowest price and the 14-day median, labelled by its name; nothing without a price there
  do
    fresh(); local db = A.DB.Get()
    local save = { Current = H.Current, Neutral = H.Neutral, PriceByKey = H.PriceByKey, AH = U.AH }
    H.Current, H.Neutral, H.PriceByKey = function() return nil end, function() return false end, function() return nil end
    local today = M.DayOf(NOW)
    local function candles(set, key, from)
      set[key] = {}
      for d = today - 5, today do set[key][d] = { c = from + (d - today + 5) * 10, a = 4 } end
    end
    eq(T.OtherAHText(nil), nil, "no data: no row")
    local r = T.OtherAHText({ ah = "blackwater", price = 12000, median = 11000, age = 0 })
    eq(flat(r), "Blackwater|" .. U.CoinsShort(12000) .. " (market value " .. U.CoinsShort(11000) .. ")", "Blackwater: label, price, median")
    eq(flat(T.OtherAHText({ ah = "blackwater", price = 12000, age = 3 })), "Blackwater|" .. U.CoinsShort(12000) .. " (3d ago)", "no median: the age of the price")
    eq(flat(T.OtherAHText({ ah = "blackwater", price = 12000, median = 11000, age = 2 })), "Blackwater|" .. U.CoinsShort(12000) .. " (market value " .. U.CoinsShort(11000) .. ", 2d ago)", "median and age")
    eq(flat(T.OtherAHText({ ah = "faction", price = 900 })), "Faction AH|" .. U.CoinsShort(900), "the faction AH, a price alone")
    eq(T.OtherAHText({ ah = "blackwater" }), nil, "no price: no row")
    -- at home (no AH open): Blackwater candles
    candles(db.candlesBW, "800", 5000)
    U.AH = function() return nil end
    local cfg = T.Config()
    cfg.lines.otherAH = "shift"
    local S, Mk = T.Gather({ itemID = 800, name = "Silk" }, nil, cfg, NOW)
    eq(S.otherAH and S.otherAH.ah, "blackwater", "the faction AH is home: the other is Blackwater")
    eq(S.otherAH and S.otherAH.price, 5050, "its newest price")
    eq(S.otherAH and S.otherAH.median ~= nil, true, "its median from the candles")
    eq(#rowsOf(S, Mk, cfg, {}, "otherAH"), 0, "Shift: hidden with nothing held")
    eq(rowsOf(S, Mk, cfg, { shift = true }, "otherAH")[1]:find("^Blackwater|") ~= nil, true, "Shift held: the row")
    S = T.Gather({ itemID = 801, name = "No price there" }, nil, cfg, NOW)
    eq(S.otherAH, nil, "no price on the other AH: nothing")
    cfg.lines.otherAH = "off"
    S = T.Gather({ itemID = 800, name = "Silk" }, nil, cfg, NOW)
    eq(S.otherAH, nil, "Off: not even looked up")
    cfg.lines.otherAH = "shift"
    -- at the Blackwater AH: the other one is the faction AH
    U.AH = function() return "blackwater" end
    candles(db.candles, "802", 700)
    S = T.Gather({ itemID = 802, name = "Wool" }, nil, cfg, NOW)
    eq(S.otherAH and S.otherAH.ah, "faction", "Blackwater is home: the other is the faction AH")
    eq(S.otherAH and S.otherAH.price, 750, "the faction candle's newest price")
    eq(rowsOf(S, nil, cfg, { shift = true }, "otherAH")[1]:find("^Faction AH|") ~= nil, true, "labelled by its name")
    S = T.Gather({ itemID = 800, name = "Silk" }, nil, cfg, NOW)
    eq(S.otherAH and S.otherAH.price, nil, "Silk has only Blackwater candles: no faction price from Blackwater's side")
    H.Current, H.Neutral, H.PriceByKey, U.AH = save.Current, save.Neutral, save.PriceByKey, save.AH
  end

  -- ## The Disenchant AH: home | blackwater | best (the higher net per material)
  do
    local STRANGE, LASTRAL, SGLIM = 10940, 10998, 10978
    local saved = { GetItemInfo = GetItemInfo, Current = H.Current, Neutral = H.Neutral, PriceByKey = H.PriceByKey, NameOf = M.NameOf,
      Auctionator = Auctionator, AH = U.AH }
    function GetItemInfo() return "Mail Coif", nil, 2, 22, nil, nil, nil, nil, "INVTYPE_HEAD", nil, nil, 4, 4 end
    Auctionator = nil
    M.NameOf = function(id) return ({ [STRANGE] = "Strange Dust", [LASTRAL] = "Lesser Astral Essence", [SGLIM] = "Small Glimmering Shard" })[id] end
    local home = { [STRANGE] = 100, [LASTRAL] = 1000, [SGLIM] = 400 }
    H.Current, H.Neutral, H.PriceByKey = function(id) return home[id] end, function() return false end, function() return nil end
    U.AH = function() return nil end
    fresh(); local db = A.DB.Get(); IS.Invalidate()
    local today = M.DayOf(NOW)
    local bw = { [STRANGE] = 300, [LASTRAL] = 500 } -- no Blackwater price for the shard
    for id, p in pairs(bw) do db.candlesBW[tostring(id)] = { [today] = { c = p } } end
    local item = { itemID = 6 }
    local keepF, keepB = 1 - U.Cut("faction"), 1 - U.Cut("blackwater")
    local dust, ess, shard = 0.75 * 5, 0.15 * 1.5, 0.10 * 1
    local d = IS.Destroy(item, NOW)
    eq(d.ah, "faction", "the default prices at the home AH")
    eq(d.net, math.floor((dust * 100 + ess * 1000 + shard * 400) * keepF), "home value")
    local b = IS.Destroy(item, NOW, "blackwater")
    eq(b.ah, "blackwater", "Blackwater's own value"); eq(b.net, math.floor((dust * 300 + ess * 500) * keepB), "Blackwater: its prices and its cut; the unpriced shard adds nothing")
    local best = IS.Destroy(item, NOW, "best")
    -- dust nets 255 at Blackwater and 95 at home; essence 950 at home and 425 at Blackwater; the shard only has a home price
    eq(best.ah, "best", "best of both")
    eq(best.net, math.floor(dust * 300 * keepB + ess * 1000 * keepF + shard * 400 * keepF), "best: each material at the AH that pays more net")
    eq(best.net > d.net and best.net > b.net, true, "best beats both")
    local byId = {}
    for _, m in ipairs(best.mats) do byId[m.id] = m end
    eq(byId[STRANGE].ah .. byId[LASTRAL].ah .. byId[SGLIM].ah, "blackwaterfactionfaction", "each material says where it sells")
    eq(byId[STRANGE].price, 300, "and the price there")
    eq(rawequal(IS.Destroy(item, NOW, "best"), best) and rawequal(IS.Destroy(item, NOW), d), true, "one cache entry per AH choice")
    -- the rows: the label names the AH when it is not home, the rows use each material's own cut
    local lines = T.DisenchantLines(b)
    eq(lines[1].text:find("(estimate, Blackwater)", 1, true) ~= nil, true, "Blackwater: the label says so: " .. lines[1].text)
    best = IS.Destroy(item, NOW, "best")
    lines = T.DisenchantLines(best)
    eq(lines[1].text:find("(estimate, best AH)", 1, true) ~= nil, true, "best: the label says so: " .. lines[1].text)
    eq(lines[1].right, U.CoinsShort(best.net), "the header's value")
    local dustRow
    for _, l in ipairs(lines) do if l.text:find("Strange Dust", 1, true) then dustRow = l end end
    eq(dustRow.right, U.CoinsShort(U.Round(dust * 300 * keepB)), "a Blackwater material's row nets Blackwater's cut")
    eq(dustRow.text:find("Blackwater", 1, true) ~= nil, true, "and names where it sells")
    eq(T.DisenchantLines(IS.Destroy(item, NOW))[1].text:find("estimate)", 1, true) ~= nil, true, "home: the label is unchanged")
    -- Gather follows the setting
    local cfg = T.Config()
    cfg.deAH = "best"
    local S = T.Gather(item, nil, cfg, NOW)
    eq(S.deValue and S.deValue.ah, "best", "the tooltip follows settings.tooltip.deAH")
    cfg.deAH = "blackwater"; IS.Invalidate()
    S = T.Gather(item, nil, cfg, NOW)
    eq(S.deValue and S.deValue.ah, "blackwater", "Blackwater")
    -- no material has a price: Auctionator's own estimate is of the AH in use, so another AH gets none
    Auctionator = { API = { v1 = { GetDisenchantPriceByItemID = function() return 4000 end } } }
    H.Current = function() return nil end
    db.candlesBW = {}; IS.Invalidate()
    eq(IS.Destroy(item, NOW).source, "auctionator", "home: Auctionator's estimate")
    eq(IS.Destroy(item, NOW, "best").ah, "faction", "best: Auctionator's estimate, cut at the home AH")
    eq(IS.Destroy(item, NOW, "blackwater"), nil, "Blackwater: Auctionator's price is not Blackwater's, so no value")
    cfg.deAH = "home"; IS.Invalidate()
    S = T.Gather(item, nil, cfg, NOW)
    eq(S.deValue and S.deValue.ah, "faction", "home")
    eq(T.StackValues({ itemID = 6, stack = 5 }, NOW, {}, false).de, IS.Destroy(item, NOW).net, "the stack line prices the home AH by default")
    eq(T.StackValues({ itemID = 6, stack = 5 }, NOW, {}, false, "best").de, IS.Destroy(item, NOW, "best").net, "and follows the choice")
    GetItemInfo, H.Current, H.Neutral, H.PriceByKey, M.NameOf, Auctionator, U.AH =
      saved.GetItemInfo, saved.Current, saved.Neutral, saved.PriceByKey, saved.NameOf, saved.Auctionator, saved.AH
    IS.Invalidate()
  end
end
