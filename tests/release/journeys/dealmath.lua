local SWORD = 15210 -- Raider Shortsword: plain gear with an Auctionator price of its own in the playground world
local GR, BEAR_PRICE = "gr:" .. SWORD .. ":7", 250000

-- Forever's suffix rule: the name after the base name picks the suffix's index.
local function suffixLink(suffix, bonus)
  return ("|cff1eff00|Hitem:%d::::::::::::1:%d|h[%s %s]|h|r"):format(SWORD, bonus, C_Item.GetItemNameByID(SWORD), suffix)
end

-- Auctionator has scanned the Bear version of the sword; nobody listed an Owl one.
local function auctionatorKnowsBear(P)
  P.game("Auctionator scans the Bear version of the sword", function()
    local adb, U = Auctionator.Database, Auctionator.Utilities
    local price, history = adb.GetPrice, adb.GetPriceHistory
    local day = math.floor((time() - Auctionator.Constants.SCAN_DAY_0) / 86400)
    adb.db[GR] = { m = BEAR_PRICE, h = {}, l = {} }
    function adb:GetPrice(k) if k == GR then return BEAR_PRICE end return price(self, k) end
    function adb:GetPriceHistory(k)
      if k ~= GR then return history(self, k) end
      local out = {}
      for d = day, day - 13, -1 do out[#out + 1] = { rawDay = d, minSeen = BEAR_PRICE, maxSeen = BEAR_PRICE, available = 2 } end
      return out
    end
    local index = { ["of the Bear"] = 7, ["of the Owl"] = 4 }
    local function keys(l)
      local id = C_Item.GetItemIDForItemInfo(l)
      local base, label = C_Item.GetItemNameByID(id), l:match("|h%[(.-)%]|h")
      local i = base and label and index[label:sub(#base + 2)]
      return i and { "gr:" .. id .. ":" .. i, tostring(id) } or { tostring(id) }
    end
    U.DBKeyFromLink = function(l, cb) cb(keys(l)) end
    P.A.History.Bump()
  end)
end

-- The player's own row in the Simple Ledger page's Net worth panel: its frame (row data d: char, items, value).
-- Goblinomics opens the Ledger page in Detailed, whose Wealth panel has no items split, so pick Simple.
local function worthRow(P)
  P.open("ledger")
  P.click(P.view().pages.ledger.layoutButtons.simple)
  local me = P.A.Util.Char()
  for _, c in ipairs(P.all({ kind = "Button" })) do
    local d = c.f.d
    if d and d.char == me and d.items then return c.f end
  end
end

-- The sword's row in Stats > Capital's item list, after opening the section afresh.
local function capitalRow(P)
  P.open("stats")
  local page = P.view().pages.stats
  P.click(page.rows.capital)
  local cs = page.sections.capital
  for _, r in ipairs(cs.rows or {}) do if r.itemID == SWORD then return r, cs end end
  return nil, cs
end

return {
  {
    name = "dealmath-suffix-stock",
    title = "Gear held in the bags counts at its suffix's own price in net worth and Stats > Capital, never at another's",
    covers = { "fal-358-suffix-stock", "fal-539-suffix-items" },
    features = { "Stats", "What gets counted" },
    boot = { pro = true },
    run = function(P)
      local A = P.A
      local plain = P.Ids.plain
      local BEAR, OWL = suffixLink("of the Bear", 12722), suffixLink("of the Owl", 12691)
      local function cut(v) return v - math.floor(v * A.Util.Cut("faction")) end
      auctionatorKnowsBear(P)

      P.step("a plain sword joins the bags: net worth is read")
      P.wait(1000) -- the add-on values what you hold at most every ten minutes; its login valuation is long past
      P.bagAdd(SWORD, 1)
      P.wait(1)
      local row = worthRow(P)
      if not P.expect(row, "the Ledger page has the player's own Net worth row") then return end
      local base = row.d.items
      local plainNet = A.Market.HeldValue(tostring(SWORD), time())
      P.expect(plainNet and plainNet > 0 and plainNet < BEAR_PRICE / 10, "a plain sword is worth a few silver, not the Bear's price")

      P.step("a Bear sword joins the bags: net worth rises by the Bear's price, after the cut")
      P.wait(610)
      P.bagAdd(SWORD, 1, BEAR)
      P.wait(1)
      row = worthRow(P)
      local withBear = row and row.d.items or 0
      P.eq(withBear - base, cut(BEAR_PRICE), "the Bear sword adds what Bear swords sell for after the cut (not the plain sword's price)")
      local tip = P.hover(row)
      P.expect(tip and tip:find(plain(A.Util.Coins(withBear, true)), 1, true), "the Net worth row's tooltip shows the new items value", tip)
      P.unhover()
      P.look("net worth with a Bear sword")

      P.step("Stats > Capital values each sword at its own price")
      local r, cs = capitalRow(P)
      if not P.expect(r, "Stats > Capital lists the sword") then return end
      P.eq(r.held, 3, "Capital counts the three swords held")
      P.eq(r.value, 2 * plainNet + cut(BEAR_PRICE), "Capital values the plain swords at the plain price and the Bear at its own")
      P.expect(r.marketValue == nil or r.marketValue > BEAR_PRICE, "Capital's market value includes the Bear's full price")
      local shown = false
      cs.itemList.scrollBox:ForEachFrame(function(f)
        if not (f:IsVisible() and f.data and f.data.itemID == SWORD) then return end
        for i, col in ipairs(cs.itemList.columns) do
          if col.key == "value" and plain(f.cells[i].fs:GetText() or ""):find(plain(A.Util.CoinsUnit(r.value)), 1, true) then shown = true end
        end
      end)
      if not shown then
        cs.itemList:ScrollTo(function(d) return d.itemID == SWORD end)
        P.wait(0.2)
        cs.itemList.scrollBox:ForEachFrame(function(f)
          if not (f:IsVisible() and f.data and f.data.itemID == SWORD) then return end
          for i, col in ipairs(cs.itemList.columns) do
            if col.key == "value" and plain(f.cells[i].fs:GetText() or ""):find(plain(A.Util.CoinsUnit(r.value)), 1, true) then shown = true end
          end
        end)
      end
      P.expect(shown, "the sword's Value cell shows " .. plain(A.Util.CoinsUnit(r.value)))
      P.look("Stats > Capital with a Bear sword")

      P.step("an Owl sword nobody priced joins the bags: it has no price, never the plain sword's or the Bear's")
      P.wait(610)
      P.bagAdd(SWORD, 1, OWL)
      P.wait(1)
      row = worthRow(P)
      P.eq((row and row.d.items or 0) - withBear, 0, "the Owl sword adds nothing to net worth")
      r = capitalRow(P)
      P.eq(r and r.held, 4, "Capital counts the Owl sword held")
      P.eq(r and r.value, nil, "and leaves the sword unpriced rather than price the Owl from another version")
    end,
  },
  {
    name = "dealmath-suffix-trade",
    title = "Suffix gear looted counts at its suffix's price in gold per hour, never at another's, and suffix gear bought is valued at it in Flips",
    covers = { "fal-358-suffix-stock", "fal-539-suffix-items" },
    features = { "Activity", "Stats" },
    boot = { pro = true },
    run = function(P)
      local A = P.A
      local BEAR, OWL = suffixLink("of the Bear", 12722), suffixLink("of the Owl", 12691)
      auctionatorKnowsBear(P)

      P.step("open the play sessions in Activity > Other")
      P.open("activity")
      local pg = P.view().pages.activity
      P.click(pg.viewButtons.other)
      P.click(pg.other.toggle)
      local function session()
        for _, c in ipairs(P.all({ within = pg.other.sessions.frame })) do
          if c.f.data and c.f.data.open then return c.f.data end
        end
      end
      local before = session()
      if not P.expect(before, "the current play session is listed") then return end

      P.step("loot a Bear sword: the session counts the Bear's price")
      local function loot(link)
        P.game("the client shows one loot slot with the sword", function()
          GetNumLootItems = function() return 1 end
          GetLootSlotType = function() return 1 end
          GetLootSlotLink = function() return link end
          GetLootSlotInfo = function() return nil, C_Item.GetItemNameByID(SWORD), 1 end
        end)
        P.event("LOOT_READY")
        P.event("LOOT_SLOT_CLEARED", 1)
        P.event("LOOT_CLOSED")
        P.wait(1)
        P.click(pg.other.toggle)
        P.click(pg.other.toggle) -- reopen Sessions to read the fresh record
      end
      loot(BEAR)
      local afterBear = session()
      P.eq((afterBear and afterBear.itemValue or 0) - before.itemValue, BEAR_PRICE, "a looted Bear sword adds the Bear price to the session's items")
      P.expect(afterBear and afterBear.gph and afterBear.gph > before.gph, "looting the Bear sword raises gold per hour")
      P.look("session with a looted Bear sword")

      P.step("loot an Owl sword nobody priced: the session counts no price for it, not the plain sword's")
      local plainPrice = A.Sessions.DefaultPrice(SWORD)
      P.expect(plainPrice and plainPrice > 0 and plainPrice < BEAR_PRICE / 10, "a plain sword has a price of a few silver")
      loot(OWL)
      local afterOwl = session()
      P.eq((afterOwl and afterOwl.itemValue or 0) - afterBear.itemValue, 0, "a looted Owl sword adds nothing to the session's items")

      P.step("buy a Bear sword at the Auction House for 10g")
      local PAID = 100000
      P.game("the letters carry the Bear sword", function()
        local real = GetInboxItemLink
        GetInboxItemLink = function(i, j) local m = P.mail.list()[i]; if m and m.items[j] and m.items[j][1] == SWORD then return BEAR end; return real(i, j) end
      end)
      P.ahBought(SWORD, 1, PAID)
      P.mail.open()
      P.wait(0.2)
      for _, letter in ipairs(P.mail.list()) do P.click({ text = letter.subject, within = InboxFrame }) end
      P.wait(0.2)
      P.mail.close()
      local db = A.DB.Get()
      P.eq(#db.purchases > 0 and db.purchases[#db.purchases].itemID, SWORD, "the purchase is recorded")

      P.step("Stats > Flips holds the Bear sword at the Bear's price")
      P.open("stats")
      local page = P.view().pages.stats
      P.click(page.rows.flips)
      P.see("Open positions", "Flips lists the bought sword as an open position")
      local lot
      for _, o in ipairs(A.Flips.Compute(db, "all", nil, time()).open) do if o.itemID == SWORD then lot = o end end
      P.eq(lot and lot.priceKey, GR, "the open lot is priced at the Bear's own key")
      P.expect(lot and lot.unrealised and lot.unrealised > 0, "the Bear sword bought for 10g is worth more than it cost: an unrealised profit, not a loss")
      P.look("Stats > Flips with a Bear sword")
    end,
  },
  {
    name = "dealmath-own-sell-rate",
    title = "Disenchant and Crafts weigh your own sell rate by how often you posted: a few unsold postings barely move a chance to sell, many make it yours",
    covers = { "fal-359-own-sell-rate" },
    features = { "Goblinomics tools" },
    boot = { pro = true },
    run = function(P)
      local A = P.A
      -- Raider Shortsword disenchants into Strange Dust and Lesser Astral Essence; the generated character crafts Elixir of the Mongoose
      local ESSENCE, DUST, MONGOOSE = 10998, 10940, 13452
      local function oneLine(s) return (s:gsub("%s+", " ")) end
      local function rowOf(list, pred)
        for _, c in ipairs(P.all({ kind = "Button", within = list.frame })) do
          if c.f.data and pred(c.f.data) then return c.f end
        end
      end
      -- the chance to sell (percent) the Raider Shortsword's Disenchant tooltip gives each material, by material name
      local function materials()
        P.open("crafts")
        P.open("de")
        P.wait(3) -- the walk over Auctionator's prices runs over a few frames
        local row = rowOf(P.view().pages.goldmaking.de.list, function(d) return d.itemID == SWORD end)
        if not row then return nil end
        local tip = oneLine(P.hover(row) or "")
        P.unhover()
        return {
          dust = tonumber(tip:match("Strange Dust: [^,]*, (%d+)%% sell")),
          essence = tonumber(tip:match("Lesser Astral Essence: [^,]*, (%d+)%% sell")),
          tip = tip,
        }
      end
      -- the chance to sell within a day (percent) a craft's detail gives
      local function craftChance()
        P.open("de")
        P.open("crafts")
        local row = rowOf(P.view().pages.goldmaking.clist, function(d) return d.itemID == MONGOOSE end)
        if not row then return nil end
        P.click(row)
        local pct = tonumber(oneLine(P.text()):match("(%d+)%% sell chance in a day"))
        P.click("< Crafts")
        return pct
      end
      -- earlier sessions: n postings of 20 that each ran their 24 hours with nothing sold
      local function postedUnsold(id, name, n)
        P.game(n .. " postings of " .. name .. " that ran out without a sale are in the saved records", function()
          local db, U = A.DB.Get(), A.Util
          for i = 1, n do
            local t = time() - math.floor((2 + i * 0.4) * 86400)
            local pid = A.DB.NextId()
            db.postings[pid] = { id = pid, t = t, house = U.House(), char = U.Char(), itemID = id, itemName = name,
              link = C_Item.GetItemInfo(id), qty = 20, unit = 1900, duration = 3, deposit = 100, state = "expired", remaining = 0,
              ah = "faction", mkt = 1900 }
            db.failures[#db.failures + 1] = { id = A.DB.NextId(), t = t + 86400, house = U.House(), char = U.Char(), itemID = id,
              itemName = name, qty = 20, kind = "expired", depositLost = 100, postingId = pid, ah = "faction" }
          end
          A.Data.Changed()
        end)
      end

      P.step("without postings of yours, every material sells within a day on the market's chance")
      local before = materials()
      if not P.expect(before, "Raider Shortsword is a Disenchant deal") then return end
      P.expect(before.dust and before.dust >= 90, "Strange Dust sells at the market's chance", before.tip)
      P.expect(before.essence and before.essence >= 90, "Lesser Astral Essence sells at the market's chance", before.tip)
      local craftBefore = craftChance()
      P.expect(craftBefore and craftBefore >= 90, "the Elixir of the Mongoose craft sells at the market's chance (" .. tostring(craftBefore) .. "%)")
      P.look("Disenchant deals without postings of yours")

      P.step("two postings of Lesser Astral Essence and of the Elixir ran out, and Strange Dust was posted twenty times without a sale")
      postedUnsold(ESSENCE, "Lesser Astral Essence", 2)
      postedUnsold(MONGOOSE, "Elixir of the Mongoose", 2)
      postedUnsold(DUST, "Strange Dust", 20)
      P.game("Auctionator finishes a scan", function()
        for _, cb in ipairs(P.PG.data.dbCallbacks) do cb() end
      end)
      P.wait(65) -- the lists read the records again after a minute
      local after = materials()
      if not P.expect(after, "Raider Shortsword is still a Disenchant deal: two unsold postings do not hide it") then return end
      P.expect(after.essence and after.essence >= 50, "two unsold postings do not cap Lesser Astral Essence low (" .. tostring(after.essence) .. "% sell)", after.tip)
      P.expect(after.essence and after.essence < before.essence, "but they do pull it down a little (" .. tostring(after.essence) .. "% sell)", after.tip)
      P.expect(after.dust and after.dust <= 35, "twenty unsold postings of Strange Dust keep it low (" .. tostring(after.dust) .. "% sell)", after.tip)
      P.expect(after.dust and after.essence and after.dust < after.essence, "Strange Dust sells less likely than the essence, posted far more often")
      P.look("Disenchant deals with postings of yours")

      P.step("a craft the player posted twice without a sale is still listed and still likely to sell")
      local craftAfter = craftChance()
      if not P.expect(craftAfter, "the Elixir of the Mongoose craft is still listed, with its chance to sell") then return end
      P.expect(craftAfter >= 50, "two unsold postings do not cap the craft's chance low (" .. craftAfter .. "%)")
      P.expect(craftAfter < craftBefore, "but they do pull it down a little (" .. craftAfter .. "%, was " .. craftBefore .. "%)")
      P.look("Crafts with postings of yours")
    end,
  },
  {
    name = "dealmath-posting-list-frames",
    title = "After a sale or posting with the Auction House open, the Ledger panel and the deal tabs keep up on a big ledger, a build at a time",
    covers = { "fal-363-posting-list-frames" },
    features = { "Selling", "Goblinomics tools" },
    boot = { pro = true },
    run = function(P)
      local A = P.A
      local Q, PG = A.Query, P.PG
      local RUNECLOTH = 14047
      local function oneLine(s) return (s:gsub("%s+", " ")) end
      local function onAH(panel) return tonumber(oneLine(P.Ids.plain(panel.onAH:GetText() or "")):match("^(%d+) on the AH")) end

      P.step("a long-time player's ledger is big, and its older postings come in out of time order")
      P.game("the saved records hold 20000 sold postings of the last years, the ids not in the order of their times", function()
        local db, U = A.DB.Get(), A.Util
        local now, seed = time(), 12345
        local function rnd() seed = (seed * 1103515245 + 12345) % 2147483648; return seed / 2147483648 end
        for _ = 1, 20000 do
          local pid, item = A.DB.NextId(), 2000 + math.floor(rnd() * 400)
          local t = now - math.floor(rnd() * 900 * 86400)
          db.postings[pid] = { id = pid, t = t, house = U.House(), char = U.Char(), itemID = item, itemName = "Item " .. item, qty = 5,
            unit = 1000, duration = 2, deposit = 10, state = "sold", remaining = 0, ah = "faction" }
          db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = t + 3600, house = U.House(), char = U.Char(), itemID = item,
            itemName = "Item " .. item, qty = 5, gross = 5000, cut = 250, depositBack = 10, postingId = pid, ah = "faction" }
        end
        A.Data.Changed()
      end)
      P.ah(true)
      P.wait(5)
      local panel = A.UI.AHPanelFrame()
      if not P.expect(panel and panel:IsShown(), "the Ledger panel is on the Auction House window") then return end
      local listed = onAH(panel)
      P.expect(listed, "the panel says how many auctions the player has on the AH", panel.onAH:GetText())
      P.look("Ledger panel on the Auction House with a big ledger", { panel })

      P.step("the player posts Runecloth; the game draws a frame at a time")
      local shownIn, builtIn, frame = {}, {}, 0
      local realTick, realAfter, realMemo = PG.tick, C_Timer.After, A.Data.TradeMemo
      P.game("a timer set for now runs on the next frame, as the game's do", function()
        C_Timer.After = function(sec, fn) return realAfter(sec <= 0 and 0.001 or sec, fn) end
        PG.tick = function(dt)
          frame = frame + 1
          realTick(dt)
          shownIn[frame] = onAH(panel)
        end
        -- the frames in which the list of postings with an outcome (the one the panel's numbers read) is built
        A.Data.TradeMemo = function(db, key, build)
          if type(key) ~= "string" or not key:find("^pl.n$") then return realMemo(db, key, build) end
          return realMemo(db, key, function(...) builtIn[#builtIn + 1] = frame; return build(...) end)
        end
      end)
      local auctionID = P.ahPost(RUNECLOTH, 4, 30000, { deposit = 150 })
      P.wait(3)
      PG.tick, C_Timer.After, A.Data.TradeMemo = realTick, realAfter, realMemo
      if not P.expect(auctionID, "the post went out") then return end
      local drawn, built
      for i = 1, frame do
        if shownIn[i] == (listed or 0) + 1 then drawn = i; break end
      end
      if not P.expect(drawn, "the panel counts the new auction (" .. tostring((listed or 0) + 1) .. " on the AH) within a few seconds") then return end
      for _, b in ipairs(builtIn) do if b <= drawn then built = b end end
      P.expect(built, "the panel's posting list was built before it drew")
      P.expect(built and drawn > built, "the panel draws a frame after the one that built its posting list, not in the same frame (list built in frame "
        .. tostring(built) .. ", panel drawn in frame " .. tostring(drawn) .. ")")
      local list, sorted = Q.PostingList(A.DB.Get()), true
      for i = 2, #list do
        local a, b = list[i - 1], list[i]
        if a.t > b.t or (a.t == b.t and a.id > b.id) then sorted = false; break end
      end
      P.expect(sorted and #list > 20000, "the posting list holds every posting in the order of its time, the old ones too (" .. #list .. " postings)")
      P.look("Ledger panel after posting Runecloth", { panel })

      P.step("a run of postings: the panel keeps up with each one")
      for i = 1, 3 do
        local before = onAH(panel)
        P.ahPost(RUNECLOTH, 2, 31000 + i * 100, { deposit = 80 })
        P.wait(3)
        P.eq(onAH(panel), (before or 0) + 1, "the panel counts posting number " .. i .. " of the run")
      end

      P.step("the deal tabs are read after the records")
      P.open("de")
      P.wait(3)
      local n = tonumber(oneLine(P.text()):match("(%d+) shown"))
      P.expect(n and n > 0, "the Disenchant footer counts the deals (\"N shown\") after the records")
      P.eq(#P.view().pages.goldmaking.de.rows, n, "the Disenchant list holds a row for each deal")
    end,
  },
}
