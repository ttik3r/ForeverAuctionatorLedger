-- Vendor to AH (AGB-702): every merchant item the Ledger recorded (Ledger/MerchantItems.lua: merchants opened with the
-- Vendor tool on) whose AH net beats the merchant's price of one unit, by MerchantItems.Resale, the rule of the merchant
-- window's coins (AGB-698): where to buy it, what it costs and resells for, the profit a unit, how many the AH takes
-- and the profit of those. Goblinomics > Vendor shows it as its third section (UI/VendorDealsList.lua); it takes its
-- parent and its filters and keeps its own state, so it can move to a tab of its own. A click peeks at the item;
-- Shift-click puts it on the Auctionator list "(AGB) Vendor to AH".
local A = AGB
local L = A.L
local UI = A.UI
local S = UI.Skin
local U, Q = A.Util, A.Query

local NONE = L["No merchants recorded yet.\nOpen merchants with the Vendor tool on: their items are recorded."]
local EMPTY = L["No recorded merchant item resells at a profit on the AH."]

-- parent: the frame the list fills (the caller places list.frame). opts: { floor(settings) -> the least profit a unit
-- (copper) and true when it is the page's own Min profit, maxPrice(settings) -> the most a unit may cost or nil, hint()
-- -> the empty list's filter lines }. Returns { list, frame, rows, footerStats, Refresh() -> help spec, Specs(),
-- ListName(), Export() -> csv, Click(row); onMessage(spec) is called after a refresh the item data asked for }.
function UI.CreateMerchantResaleList(parent, opts)
  local MI, MM = A.MerchantItems, A.MerchantMarks
  local LIST_NAME = A.ListNames.VENDOR_TO_AH
  local obj = { rows = {}, LIST_NAME = LIST_NAME }
  local function money(v) return U.CoinsShort(U.Round(v)) end
  local function ageText(r)
    if r.age == nil then return S.Color("-", "dim") end
    return r.age < 1 and L["today"] or L["%dd"]:format(r.age)
  end
  local cols = {
    { key = "itemName", title = L["Item"], weight = 26, firstAsc = true, kind = "item" },
    { key = "merchantText", title = L["Sold by"], weight = 22, firstAsc = true, text = function(r) return r.merchantText end },
    { key = "unitPrice", title = L["Merchant price"], width = 84, align = "RIGHT", text = function(r) return money(r.unitPrice) end },
    { key = "sell", title = L["AH price"], width = 72, align = "RIGHT", drop = 3, text = function(r) return money(r.sell) end },
    { key = "profit", title = L["Profit"], width = 72, align = "RIGHT", text = function(r) return S.Signed(U.Round(r.profit)) end },
    { key = "margin", title = L["Margin"], width = 60, align = "RIGHT",
      text = function(r) return S.Color(string.format("%+.0f%%", r.margin * 100), "green") end },
    { key = "qty", title = L["Worth buying"], width = 84, align = "RIGHT", text = function(r) return tostring(r.qty) end },
    { key = "total", title = L["Total profit"], width = 84, align = "RIGHT", text = function(r) return S.Signed(U.Round(r.total)) end },
    { key = "demand", title = L["Sold a day"], width = 72, align = "RIGHT", drop = 2, text = function(r) return MM.UnitsText(r.demand) end },
    { key = "age", title = L["Price age"], width = 64, align = "RIGHT", drop = 1, text = ageText },
  }
  local list = UI.CreateList(parent, cols, { id = "sniper.vendorMerchant", rowH = S.Compact("rowH"), sortKey = "profit", sortAsc = false,
    onSort = function() obj:Sort() end,
    onClick = UI.ActionRowClick(function(r) obj:Click(r) end),
    onTooltip = function(r, tip)
      tip = S.TipOn(tip)
      tip:Line(" ")
      tip:Data(L["Sold by"], r.merchantText)
      MM.TipLines(tip, r, true)
      tip:Hint("shift", UI.ShiftHint(L["put it on the Auctionator List \"%s\""]:format(LIST_NAME)))
    end,
    emptyText = NONE })
  obj.list, obj.frame = list, list.frame

  function obj:Sort()
    Q.Sort(self.rows, list.sortKey, list.sortAsc)
    list:SetRows(self.rows)
  end

  local function spec(r)
    if not r.named then return nil end
    return { searchString = r.itemName, isExact = true }
  end

  function obj:ListName() return LIST_NAME end
  function obj:Specs()
    local out = {}
    for _, r in ipairs(self.rows) do out[#out + 1] = spec(r) end
    return out
  end

  function obj:Click(r)
    local sp = spec(r)
    local n, err
    if sp then n, err = A.History.AddToShoppingList(LIST_NAME, sp) else err = L["name not loaded yet"] end
    if n then A.Print(L["Added %s to \"%s\""]:format(r.itemName, LIST_NAME))
    else A.Print(L["Not added: %s"]:format(tostring(err))) end
  end

  -- Rows again from the recorded merchants and today's prices, under the filters; returns the help spec.
  function obj:Refresh()
    local s = UI.Settings()
    local min, own = opts.floor(s)
    local max = opts.maxPrice(s)
    local found, judged = MI.Resale(A.DB.Get(), time(), MI.Faction(), U.Char())
    local rows, loading = {}, 0
    for _, r in ipairs(found) do
      if r.profit >= min and (not max or r.unitPrice <= max) then
        local name = A.Market.NameOf(r.itemID)
        if not name then
          loading = loading + 1
          A.Market.RequestName(r.itemID)
        end
        r.itemName, r.named = name or L["item %s"]:format(r.itemID), name ~= nil
        r.merchantText = r.zone and L["%s (%s)"]:format(r.merchant or "?", r.zone) or (r.merchant or "?")
        r.margin, r.total = r.profit / r.unitPrice, r.profit * r.qty
        rows[#rows + 1] = r
      end
    end
    self.rows, self.loading = rows, loading
    self:Sort()
    self.footerStats = UI.ToolFooterStats(rows, "total", #found)
    list:SetEmptyText(judged == 0 and NONE or loading > 0 and L["Loading item info (%d left)..."]:format(loading) or EMPTY .. opts.hint())
    local filters, status = {}, {}
    if own then filters[#filters + 1] = L["Items under %s profit a unit are hidden (%s)."]:format(U.CoinsShort(min), L["Min profit"])
    elseif min > 0 then filters[#filters + 1] = L["Items under %s profit a unit are hidden (Min profit in Settings > Prices and deals)."]:format(U.CoinsShort(min)) end
    if max then filters[#filters + 1] = L["Items whose merchant price is over %s are hidden (%s)."]:format(U.CoinsShort(max), L["Max price"]) end
    filters[#filters + 1] = L["Left out: items for tokens or another currency, and those that need a reputation this character lacks."]
    if loading > 0 then status[#status + 1] = L["Loading %d…"]:format(loading) end
    return {
      title = L["Vendor"],
      status = status,
      intro = L["Items the merchants you opened with the Vendor tool on sell for less than the AH pays. %d of %d recorded items resell at a profit."]:format(#found, judged),
      sections = {
        { heading = L["How it is ranked"], rows = {
          { formula = L["Profit = AH price - AH cut - deposit - merchant price"] },
          L["AH price: the lower of the safe price and today's lowest. Worth buying: what the AH sells in your Plan horizon, less what you hold and list."],
        } },
        { heading = L["Filters and settings"], rows = filters },
        { heading = L["Clicks"], rows = {
          { key = "shift", text = L["put it on the Auctionator List \"%s\""]:format(LIST_NAME) },
          { key = "right", text = L["open the item menu"] },
        } },
      },
    }
  end

  -- Names the list asked for arrive in bursts: one refresh REFRESH_DELAY after the first, while the list is visible and
  -- waits for a name.
  local refreshPending = false
  local function onItemData()
    if refreshPending or (obj.loading or 0) == 0 or not list.frame:IsVisible() then return end
    refreshPending = true
    local function go()
      refreshPending = false
      if list.frame:IsVisible() and obj.onMessage then obj.onMessage(obj:Refresh()) end
    end
    if C_Timer and C_Timer.After then C_Timer.After(obj.REFRESH_DELAY, go) else go() end
  end
  obj.REFRESH_DELAY = 0.5
  A.Events.Register("GET_ITEM_INFO_RECEIVED", onItemData)
  A.Events.Register("ITEM_DATA_LOAD_RESULT", onItemData)

  function obj:Export()
    local out = {}
    for _, r in ipairs(self.rows) do
      out[#out + 1] = { r.itemName, r.merchant or "", r.zone or "", U.Round(r.unitPrice), r.sell, U.Round(r.sellNet), U.Round(r.profit),
        string.format("%.1f", r.margin * 100), r.qty, U.Round(r.total), string.format("%.1f", r.demand or 0), r.age or "" }
    end
    return Q.CSV({ "Item", "Merchant", "Zone", "Merchant price", "AH price", "AH net", "Profit", "Margin %", "Worth buying",
      "Total profit", "Sold a day", "Price age days" }, out)
  end

  return obj
end
