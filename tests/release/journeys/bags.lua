local LINEN, SWORD, BAG, CHEAPER_BAG = 2589, 15210, 14046, 4041

-- The lightweight playground omits the bag-tooltip methods from its standalone boot.
local function tooltips()
  GameTooltip.SetBagItem = function(tip, bag, slot)
    local item = C_Container.GetContainerItemInfo(bag, slot)
    if item then tip:SetHyperlink(item.hyperlink) end
  end
  GameTooltip.IsForbidden = function() return false end
end

local function open(P)
  tooltips()
  P.open("bags")
  P.wait(1)
  P.see("best way per item")
  return P.view().pages.bags.columns
end

local function row(cols, id)
  for _, col in ipairs(cols.cols) do
    for _, r in ipairs(col.rows) do
      if r:IsVisible() and r.e and r.e.it and r.e.it.itemID == id then return r, col end
    end
  end
end

local function total(P)
  return P.A.SellAdvisor.state.result.total
end

local function keptCount(P, id)
  local group = P.A.SellAdvisor.KeepGroup(P.A.SellAdvisor.state.result)
  local n = 0
  for _, it in ipairs(group and group.items or {}) do if it.itemID == id then n = n + it.count end end
  return n
end

local function tooltipHas(P, text, why)
  local tip = P.tooltip() or ""
  P.expect(tip:find(text, 1, true), why or ("the tooltip shows " .. text), tip)
end

local function tooltipNot(P, text, why)
  local tip = P.tooltip() or ""
  P.expect(not tip:find(text, 1, true), why or ("the tooltip does not show " .. text), tip)
end

-- A Ledger row is its grey label at the left and its value at the right, two spaces apart in the tooltip text.
local function tooltipRow(P, label, value, why)
  local tip = " " .. (P.tooltip() or "") .. " "
  P.expect(tip:find(" " .. label .. "  " .. value .. " ", 1, true), why or ("the tooltip row " .. label .. " is " .. value), tip)
end

-- The toolkit mock paints the base tooltip but doesn't dispatch TooltipDataProcessor post calls.
local post
local function hoverItem(P, target, id, data)
  if not post then
    local processor, enums = TooltipDataProcessor, Enum
    TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) post = fn end, AddLinePreCall = function() end }
    Enum = { TooltipDataType = { Item = 0 } }
    P.A.Tooltip.Install()
    TooltipDataProcessor, Enum = processor, enums
  end
  local tip = GameTooltip
  P.PG.fire(tip, "OnTooltipCleared")
  P.unhover()
  P.hover(target)
  data = data or {}
  data.id, data.hyperlink = id, data.hyperlink or select(2, C_Item.GetItemInfo(id)) -- a given link: that version's tooltip
  P.game("game populates the item tooltip", function()
    post(tip, data) -- registers the add-on's OnTooltipCleared hook
    P.PG.fire(tip, "OnTooltipCleared")
    tip.GetItem = function() return C_Item.GetItemNameByID(id), data.hyperlink end
    tip.RefreshData = function()
      P.PG.fire(tip, "OnTooltipCleared")
      tip:SetHyperlink(data.hyperlink)
      P.A.Tooltip.Process(tip, data)
    end
    -- The standalone mock doesn't drive GameTooltip's OnUpdate. Run the queued item work now.
    P.A.Tooltip.Process(tip, data)
  end)
end

return {
  {
    name = "bags-targets",
    title = "Bags columns, a Targets keep, and the item peek",
    covers = { "fal-226-bag-keep" },
    features = { "Selling" },
    boot = { pro = false },
    run = function(P)
      P.step("read and collapse a bags column group")
      local cols = open(P)
      P.see("Post on the AH")
      P.see("Sell to a vendor")
      P.see("Disenchant")
      local r, col = row(cols, LINEN)
      local original = r.e.it.count
      local before = total(P)
      local cloth
      for _, candidate in ipairs(col.rows) do
        if candidate:IsVisible() and candidate.e and candidate.e.sub and candidate.e.sub.label == "Cloth" then cloth = candidate end
      end
      P.click(cloth)
      P.eq(row(cols, LINEN), nil, "closing Cloth hides Linen Cloth")
      P.click(cloth)
      P.expect(row(cols, LINEN) ~= nil, "reopening Cloth shows Linen Cloth again")

      P.step("reserve part of the stack for Targets")
      local T = P.A.Targets
      local have = T.Have(P.db(), time())[LINEN]
      local reserve = math.floor(original / 2)
      P.slash("/fal target 2589 " .. (have - original + reserve))
      P.wait(1)
      P.eq(keptCount(P, LINEN), reserve, "only the shortfall after stock elsewhere goes to Keep")
      P.eq(row(cols, LINEN).e.it.count, original - reserve, "only the surplus stays in the sell way")
      P.expect(total(P) < before, "the kept units are out of the sell total")
      P.see("kept")
      P.look("bags with part of Linen Cloth reserved")

      P.step("open the surplus item's peek and Market")
      P.click(row(cols, LINEN))
      local peek = P.window().peek
      P.eq(P.view().page, "bags", "the peek leaves Bags open")
      P.eq(peek:Key(), tostring(LINEN), "the peek is for Linen Cloth")
      P.look("bags item peek")
      P.click(peek.openButton)
      local market = P.view().pages.market
      P.eq(P.view().page, "market", "Open in Market opens the Market tab")
      P.eq(market.sel, tostring(LINEN), "Market selects Linen Cloth")
      P.eq(peek:Key(), nil, "the drawer closes")

      P.step("reserve all held units and read the tooltip verdict")
      P.slash("/fal target 2589 " .. have)
      P.type(market.searchBox.edit, "linen cloth", { enter = true })
      hoverItem(P, { text = "Linen Cloth", within = market.results.frame }, LINEN)
      tooltipHas(P, "Ledger")
      tooltipHas(P, "KEEP", "the item tooltip says KEEP when total holdings are at the target")
      P.unhover()
      cols = open(P)
      P.eq(row(cols, LINEN), nil, "none of Linen Cloth is suggested for sale")
      P.eq(keptCount(P, LINEN), original, "the whole bag stack is kept")
      P.slash("/fal target 2589 clear")
      P.wait(1)
      P.eq(keptCount(P, LINEN), 0, "clearing the target releases the stack")
      P.eq(total(P), before, "the sale total returns to its starting value")
    end,
  },
  {
    name = "bags-marks",
    title = "Keep and ignore replace each other and survive a reload",
    covers = { "fal-294-ignored-items" },
    features = { "Selling" },
    boot = { pro = false },
    phases = {
      function(P)
        P.step("mark Linen Cloth kept from Bags")
        local cols = open(P)
        local before = total(P)
        P.rightClick(row(cols, LINEN))
        P.pick("Keep this item")
        P.eq(row(cols, LINEN), nil, "the marked stack leaves the sell column")
        P.expect(keptCount(P, LINEN) > 0 and total(P) < before, "the kept stack is counted only in Keep")
        P.see("kept")
        local mark = #P.PG.chat
        P.slash("/fal kept")
        local listed
        for i = mark + 1, #P.PG.chat do
          local line = P.Ids.plain(tostring(P.PG.chat[i]))
          if line:find("kept (1):", 1, true) and line:find("Linen Cloth", 1, true) then listed = true end
        end
        P.expect(listed, "/fal kept lists the one kept item, Linen Cloth")

        P.step("replace Keep with Ignore in Market")
        P.open("market")
        local mv = P.view().pages.market
        P.rightClick({ text = "Linen Cloth", within = mv.results.frame })
        P.pick("Ignore this item")
        P.expect(P.A.IgnoredItems.Is(P.db(), LINEN), "the market row marked Linen Cloth ignored")
        P.expect(not P.A.Kept.Is(P.db(), LINEN), "Ignore removed the Keep mark")
        cols = open(P)
        P.eq(row(cols, LINEN), nil, "an ignored item does not return to the sell ways")
        P.eq(keptCount(P, LINEN), 0, "and it is no longer in the Keep group")

        P.step("replace Ignore with Keep and ignore a different stack")
        P.open("market")
        P.rightClick({ text = "Linen Cloth", within = mv.results.frame })
        P.pick("Keep this item")
        P.expect(not P.A.IgnoredItems.Is(P.db(), LINEN), "Keep removes the Ignore mark")
        cols = open(P)
        P.expect(keptCount(P, LINEN) > 0, "Linen Cloth is back in Keep")
        P.rightClick(row(cols, 14047))
        P.pick("Ignore this item")
        P.eq(row(cols, 14047), nil, "Runecloth disappears when ignored from Bags")
        P.look("bags with one kept and one ignored mark")
      end,
      function(P)
        P.step("read the kept and ignored marks after reloading")
        local cols = open(P)
        P.expect(P.A.Kept.Is(P.db(), LINEN), "Linen Cloth is still marked kept")
        P.expect(P.A.IgnoredItems.Is(P.db(), 14047), "Runecloth is still marked ignored")
        P.expect(keptCount(P, LINEN) > 0 and keptCount(P, 14047) == 0, "only the kept stack enters Keep")
        P.eq(row(cols, LINEN), nil, "the kept item stays out of sell ways")
        P.eq(row(cols, 14047), nil, "the ignored item stays out of sell ways")
        P.look("bags after reloading the marks")
        P.slash("/fal unignore 14047")
        P.wait(1)
        P.expect(row(cols, 14047) ~= nil, "Runecloth can still be unignored after a reload")
      end,
    },
  },
  {
    name = "bags-tooltips",
    title = "Read disenchant materials and the value of the stack under the cursor",
    covers = { "fal-292-tooltip-disenchant" },
    features = { "Selling" },
    boot = { pro = false },
    run = function(P)
      local A, PG = P.A, P.PG
      P.step("hover disenchantable gear without and with Shift")
      local cols = open(P)
      local sword = row(cols, SWORD)
      hoverItem(P, sword, SWORD)
      tooltipHas(P, "Raider Shortsword")
      tooltipHas(P, "Ledger")
      tooltipHas(P, "Disenchant ")
      tooltipHas(P, "(estimate)")
      tooltipHas(P, "Strange Dust", "the compact tooltip lists the disenchant materials without a key")
      tooltipNot(P, "Volatility", "the market volatility waits for Shift")
      tooltipHas(P, "Hold Shift for more", "the hint says rows wait for Shift")
      P.look("compact tooltip without Shift")
      P.press("hold Shift", PG.setMods, true, false, false)
      hoverItem(P, sword, SWORD)
      tooltipHas(P, "Strange Dust", "the materials stay with Shift held")
      tooltipHas(P, "Volatility", "Shift adds the market volatility")
      tooltipNot(P, "Hold Shift for more", "nothing waits for Shift any more")
      P.look("tooltip with Shift")

      P.step("move the lines to Alt and Ctrl")
      P.press("release Shift", PG.setMods, false, false, false)
      P.open("settings")
      local settings = P.view().pages.settings
      P.click(settings.rows.tooltips)
      local function cycle(key)
        local btn, scroll = settings.tipLines[key], settings.scroll
        local y, bottom, top = select(2, btn:GetCenter()), scroll:GetBottom(), scroll:GetTop()
        if y < bottom + 20 then
          P.press("scroll the tooltip settings down to " .. key, function()
            scroll:SetVerticalScroll(scroll:GetVerticalScroll() + bottom + 40 - y)
          end)
        elseif y > top - 20 then
          P.press("scroll the tooltip settings up to " .. key, function()
            scroll:SetVerticalScroll(math.max(0, scroll:GetVerticalScroll() - (y - top + 40)))
          end)
        end
        P.click(btn)
      end
      cycle("stack")
      cycle("stack")
      cycle("disenchant")
      cycle("disenchant")
      P.eq(A.Tooltip.Config().lines.stack, "ctrl", "Whole stack is set to Ctrl")
      P.eq(A.Tooltip.Config().lines.disenchant, "alt", "Disenchant is set to Alt")
      cols = open(P)
      sword = row(cols, SWORD)
      P.press("hold Shift", PG.setMods, true, false, false)
      hoverItem(P, sword, SWORD)
      P.expect(not (P.tooltip() or ""):find("Strange Dust", 1, true), "Shift no longer reveals the Alt line")
      P.press("hold Alt", PG.setMods, false, false, true)
      hoverItem(P, sword, SWORD)
      tooltipHas(P, "Strange Dust")

      P.step("read whole stack value with Ctrl")
      local linen = row(cols, LINEN)
      local it = linen.e.it
      local info = C_Container.GetContainerItemInfo(it.bag, it.slot)
      local loc, guid = {}, "Item-BagsJourney-Linen"
      local getLocation, getCount = C_Item.GetItemLocation, C_Item.GetStackCount
      -- Supply the hovered game's item GUID, location and count for this particular stack.
      C_Item.GetItemLocation = function(key) if key == guid then return loc end end
      C_Item.GetStackCount = function(location) if location == loc then return info.stackCount end end
      hoverItem(P, linen, LINEN, { guid = guid })
      P.expect(not (P.tooltip() or ""):find("Stack of", 1, true), "Alt does not reveal the Ctrl stack line")
      P.press("hold Ctrl", PG.setMods, false, true, false)
      hoverItem(P, linen, LINEN, { guid = guid })
      tooltipHas(P, "Stack of " .. C_Item.GetStackCount(loc))
      P.look("whole stack tooltip with Ctrl")
      C_Item.GetItemLocation, C_Item.GetStackCount = getLocation, getCount
      P.press("release Ctrl", PG.setMods, false, false, false)
      P.unhover()
    end,
  },
  {
    name = "bags-price-per-slot",
    title = "Read bag prices per slot while item data and different price windows load",
    covers = { "fal-229-bagslots-followups" },
    features = { "Selling" },
    boot = { pro = false },
    run = function(P)
      local A, PG = P.A, P.PG
      local B, H = A.BagSlots, A.History
      tooltips()
      P.step("open a bag in Market and hover it with Shift")
      P.open("market")
      local mv = P.view().pages.market
      P.type(mv.searchBox.edit, "Runecloth Bag", { enter = true })
      local bag = { text = "Runecloth Bag", within = mv.results.frame }
      local slots = { lines = { { leftText = "14 Slot Bag" } } }
      local settings = P.db().settings
      local ageOf, keys, tipInfo, priceOf = H.AuctionAge, H.Keys, C_TooltipInfo, A.Market.CurrentPrice
      local cached, requested = false, 0
      -- A cold item cache and Auctionator prices for two generated bag offers.
      C_TooltipInfo = { GetItemByID = function(id)
        if id ~= CHEAPER_BAG then return nil end
        requested = requested + 1
        if cached then return { lines = { { leftText = "12 Slot Bag" } } } end
      end }
      H.AuctionAge = function(id)
        if id == CHEAPER_BAG then return 10 end
        if id == BAG then return 1 end
        return ageOf(id)
      end
      H.Keys = function()
        local i, offers = 0, { tostring(BAG), tostring(CHEAPER_BAG) }
        return function() i = i + 1; return offers[i] end
      end
      settings.sniperMaxAgeDays = 0
      P.press("hold Shift", PG.setMods, true, false, false)
      local function inspect() hoverItem(P, bag, BAG, slots) end
      inspect()
      tooltipHas(P, "14 slots")
      tooltipHas(P, "a slot")
      tooltipHas(P, "Cheapest now", "before Mageweave Bag loads, the first bag is cheapest")

      P.step("ask about the cold item again on later passes")
      for _ = 1, B.INFO_TRIES do
        P.game("Auctionator updates its price data", H.Bump)
        P.wait(B.TTL + 1)
        inspect()
      end
      P.expect(requested > B.INFO_TRIES, "empty results do not count as completed item-data requests")
      cached = true
      P.game("the bag's item data arrives and prices update", H.Bump)
      P.wait(B.TTL + 1)
      inspect()
      tooltipHas(P, "Cheaper: Mageweave Bag", "the newly loaded cheaper bag appears without reload")
      P.look("bag tooltip with the newly loaded cheaper bag")

      local function pendingPriceWindow(desc, change, old)
        local during, clock = nil, debugprofilestop
        P.unhover()
        P.hover(bag)
        P.game(desc, function()
          change()
          local ms = 0
          debugprofilestop = function() ms = ms + B.FRAME_MS; return ms end
          PG.fire(GameTooltip, "OnTooltipCleared")
          A.Tooltip.Process(GameTooltip, slots)
          during = P.tooltip()
          debugprofilestop = clock
        end)
        P.expect(during and during:find("14 slots", 1, true) and not during:find(old, 1, true),
          "the previous context's price is absent while the new pass runs", during)
      end
      P.step("change the maximum age while a price pass is pending")
      pendingPriceWindow("a narrower price window starts", function() settings.sniperMaxAgeDays = 2 end, "Mageweave Bag")
      inspect()
      tooltipHas(P, "Cheapest now", "the older offer is excluded after the pass")

      P.step("open Blackwater while a new price pass is pending")
      local realFaction = UnitFactionGroup
      pendingPriceWindow("the Blackwater auctioneer opens", function()
        UnitFactionGroup = function(unit, ...)
          if unit == "npc" then return "Neutral" end
          return realFaction(unit, ...)
        end
        PG.fireEvent("AUCTION_HOUSE_SHOW")
      end, "Cheapest now")
      P.eq(A.Util.AH(), "blackwater", "the bag pass is now for Blackwater")
      UnitFactionGroup = realFaction
      P.event("AUCTION_HOUSE_CLOSED")

      P.step("retry a failed price pass")
      settings.sniperMaxAgeDays = 3
      P.allow("addon-error", "simulated bag price read failure")
      A.Market.CurrentPrice = function(key)
        if key == tostring(CHEAPER_BAG) then error("simulated bag price read failure") end
        return priceOf(key)
      end
      inspect()
      P.expect(not (P.tooltip() or ""):find("Cheapest now", 1, true), "a failed pass does not publish an answer")
      tooltipHas(P, "14 slots", "the tooltip is still the bag's own, with its slot count, while the price pass failed")
      A.Market.CurrentPrice = priceOf
      inspect()
      tooltipHas(P, "Cheapest now", "the next hover gets a fresh pass without reloading")
      H.AuctionAge, H.Keys, C_TooltipInfo = ageOf, keys, tipInfo
      P.unhover()
    end,
  },
  {
    name = "bags-suffix-price",
    title = "Random-suffix gear is priced for its own suffix in Bags and its tooltip",
    covers = { "fal-350-suffix-price" },
    features = { "Selling" },
    boot = { pro = false },
    run = function(P)
      local A = P.A
      local name = C_Item.GetItemNameByID(SWORD)
      local function link(suffix, bonus)
        return ("|cff1eff00|Hitem:%d::::::::::::1:%d|h[%s %s]|h|r"):format(SWORD, bonus, name, suffix)
      end
      local BEAR, OWL = link("of the Bear", 12722), link("of the Owl", 12691)
      local GR, BEAR_PRICE = "gr:" .. SWORD .. ":7", 250000
      local function rowOf(cols, want)
        for _, col in ipairs(cols.cols) do
          for _, r in ipairs(col.rows) do
            if r:IsVisible() and r.e and r.e.it and r.e.it.itemID == SWORD and want(r.e.it) then return r, col end
          end
        end
      end

      P.step("Auctionator has scanned the Bear version of the sword; nobody listed an Owl one")
      P.game("Auctionator scans the Bear version", function()
        local adb, v1, U = Auctionator.Database, Auctionator.API.v1, Auctionator.Utilities
        local price, history = adb.GetPrice, adb.GetPriceHistory
        local day = math.floor((time() - Auctionator.Constants.SCAN_DAY_0) / 86400)
        adb.db[GR] = { m = BEAR_PRICE, h = {}, l = {} }
        function adb:GetPrice(k) if k == GR then return BEAR_PRICE end return price(self, k) end
        function adb:GetPriceHistory(k)
          if k ~= GR then return history(self, k) end
          local out = {}
          for d = day, day - 4, -1 do out[#out + 1] = { rawDay = d, minSeen = BEAR_PRICE, maxSeen = BEAR_PRICE, available = 2 } end
          return out
        end
        -- Forever's suffix rule: the name after the base name picks the suffix's index
        local index = { ["of the Bear"] = 7, ["of the Owl"] = 4 }
        local function keys(l)
          local id = C_Item.GetItemIDForItemInfo(l)
          local base, label = C_Item.GetItemNameByID(id), l:match("|h%[(.-)%]|h")
          local i = base and label and index[label:sub(#base + 2)]
          return i and { "gr:" .. id .. ":" .. i, tostring(id) } or { tostring(id) }
        end
        U.DBKeyFromLink = function(l, cb) cb(keys(l)) end
        v1.IsAuctionDataExactByItemLink = function(_, l) return adb.db[keys(l)[1]] ~= nil end
        A.History.Bump()
      end)
      local cols = open(P)
      local plain = rowOf(cols, function(it) return true end)
      P.expect(plain ~= nil, "the sword is in the bags")
      local plainCount, plainPrice = plain.e.it.count, plain.e.it.verdict.options.ah and plain.e.it.verdict.options.ah.price
      P.bagAdd(SWORD, 1, BEAR); P.bagAdd(SWORD, 1, BEAR); P.bagAdd(SWORD, 1, OWL)
      P.wait(2)

      P.step("the Bear copies get a row of their own, priced at the Bear price")
      cols = open(P)
      local bear, col = rowOf(cols, function(it) return it.link == BEAR end)
      if P.expect(bear ~= nil, "a row for the Bear version") then
        P.eq(col.action, "ah", "the Bear version goes to the AH")
        P.eq(bear.e.it.count, 2, "both Bear copies in that row")
        P.eq(bear.e.it.verdict.options.ah.price, BEAR_PRICE, "priced at what Bear versions sell for")
        P.eq(bear.e.it.verdict.inexact, nil, "its own price: no not-exact mark")
        P.expect(bear.amount:GetText():find(A.Util.CoinsShort(bear.e.it.total), 1, true), "the row shows its total", bear.amount:GetText())
      end
      local rest = rowOf(cols, function(it) return it.link ~= BEAR end)
      if P.expect(rest ~= nil, "the other copies keep the sword's row") then
        P.eq(rest.e.it.count, plainCount + 1, "the Owl copy joins the plain sword's row: no Owl price")
        P.eq(rest.e.it.verdict.options.ah and rest.e.it.verdict.options.ah.price, plainPrice, "that row keeps the item's price")
        local label = (rest.name:GetText() or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
        P.eq(label, name .. " " .. A.L["x%s"]:format(rest.e.it.count), "that row is named by the plain sword, not the Owl copy")
      end
      P.look("bags with a priced suffix")

      P.step("the tooltip of the Bear copy says AH at the Bear price")
      if bear then
        hoverItem(P, bear, SWORD, { hyperlink = BEAR })
        tooltipHas(P, "Ledger")
        tooltipRow(P, "Market value", "25", "the tooltip's market value is the Bear price (25g)")
        tooltipHas(P, "Ledger  AH", "the tooltip verdict is AH")
        P.unhover()
      end
    end,
  },
}
