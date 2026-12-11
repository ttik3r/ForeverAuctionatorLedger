-- Sniper page, Vendor mode (AHL-74, FAL-344): items the AH sells under the price a vendor pays (profit = vendor price
-- - AH price), and with settings.vendorGear armor and weapons priced up to a margin over that vendor price (loss = AH
-- price - vendor price, the cost of using the item and then selling it to a vendor), from listings Auctionator saw
-- within a day. Ledger/VendorDeals.lua has the rules; the info line counts the older listings.
-- One click on a row: AH open, a one-item Sniper search with VendorDeals.Max as the maximum (the page switches
-- to Snipe to show the hits); AH closed, the item goes on the Auctionator shopping list "Ledger Vendor".
-- A second section, Craft for vendor (AHL-67): recipes whose product a vendor pays more for than the
-- materials cost on the AH, with the materials to buy and the most to pay for each. A click puts that
-- recipe's materials on the shopping list "Ledger Craft Vendor". settings.vendorView picks the section.
local A = AHLedger
local L = A.L
local UI = A.UI
local S = UI.Skin
local U, Q = A.Util, A.Query

-- parent: the page frame; anchor: the frame the list sits under.
-- Returns { list, craftList, frame, rows (the under-vendor rows), craftRows, Craft() (is the Craft
-- section up), Refresh() -> info text, Export() -> csv, Specs() and ListName() (what the page's Create
-- shopping list button puts) }.
local EMPTY = L["No vendor deals: Auctionator needs prices for the items (scan or search them); vendor prices come from the client once it loads each item"]
local PENDING = L["Looking through Auctionator's prices for deals..."] -- the first walk runs (DEDeals.SharedRows)
-- The second line of an empty list: the Min profit per deal that may be hiding its rows (none when it is off).
local function minHint()
  local min = A.Market.MinDealProfit()
  return min > 0 and "\n" .. L["Current min profit: %s"]:format(U.CoinsShort(min)) or ""
end

local CRAFT_EMPTY = L["No craft pays off at a vendor: recipes are cached when a profession window opens, and the materials need Auctionator prices"]

function UI.CreateVendorDealsList(parent, anchor)
  local VD = A.VendorDeals
  local obj = { rows = {}, craftRows = {} }
  local box = CreateFrame("Frame", nil, parent)
  box:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -S.Compact("gap"))
  box:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
  box:Hide()
  local function craftOn() return UI.Settings().vendorView == "craft" and A.Modules.On("crafts") end -- the section is the Crafts module's recipes
  function obj:Craft() return craftOn() end
  local function money(v) return v and v > 0 and U.CoinsShort(v) or S.Color("-", "dim") end
  local function ageText(r)
    if r.age == nil then return S.Color("-", "dim") end
    return r.age < 1 and L["today"] or L["%dd"]:format(r.age)
  end
  local function kindText(r)
    return r.kind == "under" and S.Color(L["under vendor"], "green") or S.Color(L["use, then vendor"], "orange")
  end
  local cols = {
    { key = "itemName", title = L["Item"], weight = 30, firstAsc = true, kind = "item" },
    { key = "price", title = L["AH price"], width = 84, align = "RIGHT", text = function(r) return money(r.price) end },
    { key = "vendor", title = L["Vendor"], width = 84, align = "RIGHT", text = function(r) return money(r.vendor) end },
    { key = "profit", title = L["Profit"], width = 84, align = "RIGHT", text = function(r) return S.Signed(r.profit) end },
    { key = "margin", title = L["Margin"], width = 60, align = "RIGHT",
      text = function(r) return S.Color(string.format("%+.0f%%", r.margin * 100), r.profit >= 0 and "green" or "red") end },
    { key = "kind", title = L["Kind"], width = 120, text = kindText },
    { key = "age", title = L["Price age"], width = 64, align = "RIGHT", text = ageText },
  }
  local msg -- result of the last click, shown in the info line until the next refresh of the mode
  local list = UI.CreateList(box, cols, { id = "sniper.vendor", rowH = S.Compact("rowH"), sortKey = "profit", sortAsc = false, onSort = function() obj:Sort() end,
    onClick = function(r) obj:Click(r) end,
    onItemOpen = function(r) UI.OpenItem(r.itemID) end,
    onTooltip = function(r, tip)
      tip:AddLine(" ")
      tip:AddLine(L["Vendor pays %s for it"]:format(U.Coins(r.vendor, true)), 1, 0.82, 0)
      if r.kind == "under" then
        tip:AddLine(L["Bought at %s, sold to a vendor: %s profit per unit, no AH cut"]:format(
          U.Coins(r.price, true), U.Coins(r.profit, true)), 0.8, 0.8, 0.8, true)
      else
        tip:AddLine(L["Within %.0f%% of the vendor price: using it then selling loses %s per unit"]:format(
          VD.Margin() * 100, U.Coins(-r.profit, true)), 0.8, 0.8, 0.8, true)
      end
      tip:AddLine(L["Click: put it on the Auctionator shopping list \"%s\""]:format(VD.LIST_NAME), 0.5, 0.8, 1, true)
    end,
    emptyText = EMPTY })
  obj.list, obj.frame = list, box

  -- Craft for vendor: the product, what the materials cost, what the vendor pays, the profit and the buy list.
  local function nameOf(id) return A.Market.NameOf(id) or L["item %s"]:format(id) end
  local function buyText(r)
    local parts = {}
    for _, m in ipairs(r.materials) do
      parts[#parts + 1] = L["%d x %s (max %s)"]:format(m.qty, nameOf(m.itemID), U.CoinsShort(m.maxUnit))
    end
    return table.concat(parts, ", ")
  end
  local ccols = {
    { key = "itemName", title = L["Craft"], weight = 24, firstAsc = true, kind = "item" },
    { key = "cost", title = L["Materials"], width = 84, align = "RIGHT", text = function(r) return money(r.cost) end },
    { key = "revenue", title = L["Vendor pays"], width = 90, align = "RIGHT", text = function(r) return money(r.revenue) end },
    { key = "profit", title = L["Profit"], width = 84, align = "RIGHT", text = function(r) return S.Signed(r.profit) end },
    { key = "margin", title = L["Margin"], width = 60, align = "RIGHT",
      text = function(r) return S.Color(string.format("%+.0f%%", r.margin * 100), "green") end },
    { key = "buy", title = L["Buy, up to (each)"], weight = 40, nosort = true, text = buyText },
  }
  local clist = UI.CreateList(box, ccols, { id = "sniper.vendorCrafts", rowH = S.Compact("rowH"), sortKey = "profit", sortAsc = false, onSort = function() obj:SortCraft() end,
    onClick = function(r) obj:ClickCraft(r) end,
    onItemOpen = function(r) UI.OpenItem(r.itemID) end,
    onTooltip = function(r, tip)
      tip:AddLine(" ")
      tip:AddLine(L["%s%s: %d per craft, the vendor pays %s each (%s), no AH cut"]:format(r.profession and (r.profession .. ": ") or "",
        r.itemName, r.q, U.Coins(r.vendor, true), U.Coins(r.revenue, true)), 1, 0.82, 0, true)
      for _, m in ipairs(r.materials) do
        tip:AddLine(L["%d x %s: %s each now (%s), break-even at %s"]:format(m.qty, nameOf(m.itemID), U.Coins(m.unit, true),
          A.Crafting.SOURCE_LABEL[m.source] or m.source, U.Coins(m.maxUnit, true)), 0.8, 0.8, 0.8, true)
      end
      tip:AddLine(L["Max price: the most one unit may cost with the other materials as priced. Click: put the materials on the shopping list \"%s\""]:format(VD.CRAFT_LIST_NAME), 0.5, 0.8, 1, true)
    end,
    emptyText = CRAFT_EMPTY })
  obj.craftList = clist

  -- The section chips on top; the lists fill the rest of the box.
  local chips = {}
  local function layout()
    local h = chips.deals:GetHeight()
    for _, l in ipairs({ list, clist }) do
      l.frame:ClearAllPoints()
      l.frame:SetPoint("TOPLEFT", box, "TOPLEFT", 0, -(h + 6))
      l.frame:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", 0, 0)
    end
  end
  local function showSection()
    local craft = craftOn()
    chips.deals:SetSelected(not craft)
    chips.craft:SetShown(A.Modules.On("crafts"))
    chips.craft:SetSelected(craft)
    list.frame:SetShown(not craft)
    clist.frame:SetShown(craft)
    layout()
  end
  chips.deals = S.FitWidth(S.Button(box, L["Under the vendor price"], 150, 24, function() obj:SetSection("deals") end), 150)
  chips.craft = S.FitWidth(S.Button(box, L["Craft for vendor"], 110, 24, function() obj:SetSection("craft") end), 110)
  chips.deals:SetPoint("TOPLEFT", box, "TOPLEFT", 0, 0)
  chips.craft:SetPoint("LEFT", chips.deals, "RIGHT", 6, 0)
  obj.chips = chips
  box:SetScript("OnShow", showSection)

  function obj:SetSection(which)
    UI.Settings().vendorView = which == "craft" and "craft" or nil
    showSection()
    if self.onSection then self.onSection() end
  end

  function obj:Sort()
    Q.Sort(self.rows, list.sortKey, list.sortAsc)
    list:SetRows(self.rows)
  end

  function obj:SortCraft()
    Q.Sort(self.craftRows, clist.sortKey, clist.sortAsc)
    clist:SetRows(self.craftRows)
  end

  -- A craft row: its materials, for one Crafting batch of crafts, up to their break-even prices, onto the list.
  function obj:ClickCraft(r)
    local specs, skipped = VD.CraftSpecs({ r }, A.Crafting.Batch(UI.Settings()), function(id) return A.Market.NameOf(id) end)
    local H = A.History
    local text
    if #specs == 0 then
      text = S.Color(L["Not added: the material names are not loaded yet, try again in a moment."], "orange")
    else
      local err
      for _, spec in ipairs(specs) do
        local n, e = H.AddToShoppingList(VD.CRAFT_LIST_NAME, spec)
        if not n then err = e; break end
      end
      if err then text = S.Color(L["Not added: %s"]:format(tostring(err)), "orange")
      else
        A.Print(L["%s: %d materials added to the Auctionator shopping list \"%s\""]:format(r.itemName, #specs, VD.CRAFT_LIST_NAME))
        text = S.Color(L["Added the materials of %s (%d crafts) to the shopping list \"%s\", each up to its break-even price%s."]:format(
          r.itemName, A.Crafting.Batch(UI.Settings()), VD.CRAFT_LIST_NAME, skipped > 0 and (", " .. L["%s skipped (name not loaded)"]:format(skipped)) or ""), "green")
      end
    end
    if self.onMessage then self.onMessage(text) end
  end

  -- What the page's Create shopping list button puts, and where.
  function obj:ListName() return craftOn() and VD.CRAFT_LIST_NAME or VD.LIST_NAME end
  function obj:Specs()
    if not craftOn() then return VD.Specs(self.rows) end
    local top = {}
    for i = 1, math.min(#self.craftRows, A.Crafting.MAX_LIST) do top[i] = self.craftRows[i] end
    return (VD.CraftSpecs(top, A.Crafting.Batch(UI.Settings()), function(id) return A.Market.NameOf(id) end))
  end

  function obj:Click(r)
    local kind, why = VD.Act(r)
    if kind == "list" then
      A.Print(L["%s added to the Auctionator shopping list \"%s\" (max %s)"]:format(r.itemName, VD.LIST_NAME, U.CoinsShort(VD.Max(r))))
      msg = S.Color(L["Added %s to the shopping list \"%s\", up to %s."]:format(r.itemName, VD.LIST_NAME, U.CoinsShort(VD.Max(r))), "green")
    else
      msg = S.Color(L["Not added: %s"]:format(tostring(why)), "orange")
    end
    if self.onMessage then self.onMessage(msg) end
  end

  -- Recomputes the rows (VD.Compute reuses them while nothing they depend on changed); returns the info line.
  function obj:Refresh()
    if craftOn() then return self:RefreshCraft() end
    local rows, st = VD.Compute({})
    self.rows, self.stats, self.infoVersion = rows, st, VD.InfoVersion()
    self:Sort()
    list:SetEmptyText(st.pending and PENDING or st.failed and A.DEDeals.FAILED or (st.loading or 0) > 0 and L["Loading item info (%d left)..."]:format(st.loading) or EMPTY .. minHint())
    local text = L["Items the AH sells under the vendor price, from listings Auctionator saw within a day (profit = vendor price - AH price, no AH cut): %d deals. Click: %s."]:format(
      st.under, L["add to a shopping list"])
    local short = L["Items under the vendor price: %d deals. Click: %s."]:format(st.under, L["add to a shopping list"])
    if VD.GearOn() then
      text = text .. " " .. L["Also armor and weapons up to %.0f%% over it, to use then vendor (a loss): %d."]:format(VD.Margin() * 100, st.use)
      short = short .. " " .. L["Gear to use, then vendor: %d."]:format(st.use)
    end
    local min = A.Market.MinDealProfit()
    if min > 0 then text = text .. " " .. L["Under-vendor deals under %s profit are hidden (Settings > Goblinomics)."]:format(U.CoinsShort(min)) end
    if (st.stale or 0) > 0 then
      text = text .. " " .. L["Not enough data for %d more: their listings were last seen over a day ago (an auction lasts 24 h at most). A fresh AH scan updates them."]:format(st.stale)
      short = short .. " " .. L["Not enough data for %d more (scan the AH)."]:format(st.stale)
    end
    if (st.loading or 0) > 0 then
      local more = " " .. (st.loading == 1 and L["%d more item is loading."] or L["%d more items are loading."]):format(st.loading)
      text, short = text .. more, short .. more
    end
    if st.pending then text, short = text .. " " .. PENDING, short .. " " .. PENDING end
    if st.failed then
      local note = #rows > 0 and A.DEDeals.STALE or A.DEDeals.FAILED
      text, short = text .. " " .. note, short .. " " .. note
    end
    if msg then text = text .. "\n" .. msg; short = msg; msg = nil end
    return text, short
  end

  function obj:RefreshCraft()
    local rows, st = VD.CraftCompute({})
    self.craftRows, self.craftStats, self.infoVersion = rows, st, VD.InfoVersion()
    self:SortCraft()
    clist:SetEmptyText((st.loading or 0) > 0 and L["Loading item info (%d left)..."]:format(st.loading) or CRAFT_EMPTY .. minHint())
    local text = L["Recipes (yours and your alts', as cached) whose product a vendor pays more for than the materials cost on the AH (no AH cut on a vendor sale). %d of %d recipes pay off. Click a row: its materials, for %d crafts, up to the break-even price, on the shopping list \"%s\"."]:format(
      st.rows, st.seen, A.Crafting.Batch(UI.Settings()), VD.CRAFT_LIST_NAME)
    local min = A.Market.MinDealProfit()
    if min > 0 then text = text .. " " .. L["Recipes under %s profit per craft are hidden (Settings > Goblinomics)."]:format(U.CoinsShort(min)) end
    local short = L["%d of %d recipes pay off at a vendor. Click a row: its materials on the shopping list."]:format(st.rows, st.seen)
    if (st.noData or 0) > 0 then
      local more = " " .. L["Not enough data for %d more (scan the AH)."]:format(st.noData)
      text, short = text .. more, short .. more
    end
    if (st.loading or 0) > 0 then
      local more = " " .. (st.loading == 1 and L["%d more product is loading."] or L["%d more products are loading."]):format(st.loading)
      text, short = text .. more, short .. more
    end
    if msg then text = text .. "\n" .. msg; short = msg; msg = nil end
    return text, short
  end

  -- Items the list asked the server for arrive in bursts: one refresh REFRESH_DELAY after the first, while
  -- the list is visible and one of them was an item it waits for (VD.InfoVersion moved).
  local refreshPending = false
  local function onItemData()
    if refreshPending or not obj.frame:IsVisible() then return end
    refreshPending = true
    local function go()
      refreshPending = false
      if obj.frame:IsVisible() and VD.InfoVersion() ~= obj.infoVersion then
        local text, short = obj:Refresh()
        if obj.onMessage then obj.onMessage(text, short) end
      end
    end
    if C_Timer and C_Timer.After then C_Timer.After(obj.REFRESH_DELAY, go) else go() end
  end
  obj.REFRESH_DELAY = 0.5
  A.Events.Register("GET_ITEM_INFO_RECEIVED", onItemData)
  A.Events.Register("ITEM_DATA_LOAD_RESULT", onItemData)

  function obj:Export()
    if craftOn() then
      local out = {}
      for _, r in ipairs(self.craftRows) do
        local buy = {}
        for _, m in ipairs(r.materials) do buy[#buy + 1] = string.format("%d x %s up to %d", m.qty, nameOf(m.itemID), m.maxUnit) end
        out[#out + 1] = { r.itemName, r.profession or "", r.q, r.cost, r.revenue, r.profit, string.format("%.1f", r.margin * 100), table.concat(buy, "; ") }
      end
      return Q.CSV({ "Craft", "Profession", "Units per craft", "Materials", "Vendor pays", "Profit", "Margin %", "Buy up to (each)" }, out)
    end
    local lines = {}
    for _, r in ipairs(self.rows) do
      lines[#lines + 1] = { r.itemName, r.ilvl or "", r.price, r.vendor, r.profit, string.format("%.1f", r.margin * 100),
        r.kind == "under" and "under vendor" or "use then vendor", r.age or "" }
    end
    return Q.CSV({ "Item", "Item level", "AH price", "Vendor price", "Profit", "Margin %", "Kind", "Price age days" }, lines)
  end

  return obj
end
