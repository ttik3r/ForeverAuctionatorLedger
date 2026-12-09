-- Sniper page, Disenchant mode (AHL-64): gear Auctionator has a price for, by profit if bought and
-- disenchanted (Ledger/DEDeals.lua). Hovering a row lists each material's chance, quantity and price and the
-- DE value at both AHs. One click on a row: AH open, a one-item Sniper search with the DE value as the
-- maximum (the page switches to Snipe to show the hits); AH closed, the item goes on the Auctionator
-- shopping list "Ledger Disenchant".
local A = AHLedger
local L = A.L
local UI = A.UI
local S = UI.Skin
local U, Q, M = A.Util, A.Query, A.Market

local AH_LABEL = { faction = L["faction AH"], blackwater = L["Blackwater"] }

-- parent: the page frame; anchor: the frame the list sits under; onSearch(): called after a click started
-- a search. Returns { list, frame, rows, Refresh() -> info text, Export() -> csv }.
local EMPTY = L["No disenchantable gear with a price: Auctionator needs prices for the gear and its materials (scan or search them)"]
local PENDING = L["Looking through Auctionator's prices for deals..."] -- the first walk runs (DEDeals.SharedRows)

function UI.CreateDEDealsList(parent, anchor, onSearch)
  local DD = A.DEDeals
  local obj = { rows = {} }
  local function money(v) return v and v > 0 and U.CoinsShort(v) or S.Color("-", "dim") end
  local function pct(v) return v and string.format("%+.0f%%", v * 100) or S.Color("-", "dim") end
  local function ageText(r)
    if r.age == nil then return S.Color("-", "dim") end
    local t = r.age < 1 and L["today"] or L["%dd"]:format(r.age)
    return r.stale and S.Color(t .. " !", "orange") or t
  end
  local cols = {
    { key = "itemName", title = L["Item"], weight = 30, firstAsc = true, kind = "item" },
    { key = "price", title = L["AH price"], width = 84, align = "RIGHT", text = function(r) return money(r.price) end },
    { key = "de", title = L["DE value"], width = 84, align = "RIGHT", text = function(r) return money(r.de) end },
    { key = "profit", title = L["Profit"], width = 84, align = "RIGHT", text = function(r) return S.Signed(r.profit) end },
    { key = "margin", title = L["Margin"], width = 60, align = "RIGHT",
      text = function(r) return S.Color(pct(r.margin), r.profit >= 0 and "green" or "red") end },
    { key = "source", title = L["Yield"], width = 90,
      text = function(r) return r.source == "measured" and S.Color(DD.SourceText(r), "green") or S.Color(DD.SourceText(r), "dim") end },
    { key = "age", title = L["Price age"], width = 64, align = "RIGHT", text = ageText },
  }
  local msg -- result of the last click, shown in the info line until the next refresh of the mode
  local list = UI.CreateList(parent, cols, { id = "sniper.disenchant", rowH = S.Compact("rowH"), sortKey = "profit", sortAsc = false, onSort = function() obj:Sort() end,
    onClick = function(r) obj:Click(r) end,
    onTooltip = function(r, tip)
      tip:AddLine(" ")
      tip:AddLine(L["Disenchant value at the %s: %s after the %.0f%% cut"]:format(AH_LABEL[r.ah] or r.ah, U.Coins(r.de, true),
        U.Cut(r.ah) * 100), 1, 0.82, 0)
      for _, m in ipairs(r.mats) do
        local name = M.NameOf(m.id)
        if not name then M.RequestName(m.id); name = L["Item %s"]:format(m.id) end
        tip:AddDoubleLine(string.format("%s: %.1f%% x %.2g", name, m.chance * 100, m.qty),
          m.price and U.Coins(m.price, true) or L["no price"], 0.8, 0.8, 0.8, 0.8, 0.8, 0.8)
      end
      if r.unpriced > 0 then tip:AddLine(L["%s material(s) without a price count as nothing"]:format(r.unpriced), 1, 0.5, 0.25, true) end
      if r.deFaction and r.deBW then
        tip:AddLine(L["Materials sold at the faction AH: %s; at Blackwater: %s"]:format(U.Coins(r.deFaction, true), U.Coins(r.deBW, true)),
          0.8, 0.8, 0.8, true)
      end
      tip:AddLine(r.source == "measured" and L["Yield measured from your %d disenchants of this quality and level"]:format(r.n)
        or L["Yield is an estimate from the static table (unverified on Forever)"], 0.6, 0.6, 0.6, true)
      if r.stale then
        tip:AddLine((r.staleItem and L["Stale: the item price is older than %d days"] or L["Stale: a material price is older than %d days"]):format(
          DD.MaxAge()), 1, 0.5, 0.25, true)
      end
      tip:AddLine(A.Sniper.Ready() and L["Click: search the Auction House for it (listings up to the DE value)"]
        or L["Click: put it on the Auctionator shopping list \"%s\""]:format(DD.LIST_NAME), 0.5, 0.8, 1, true)
    end,
    emptyText = EMPTY })
  list.frame:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -S.Compact("gap"))
  list.frame:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
  list.frame:Hide()
  obj.list, obj.frame = list, list.frame

  function obj:Sort()
    Q.Sort(self.rows, list.sortKey, list.sortAsc)
    list:SetRows(self.rows)
  end

  function obj:Click(r)
    local kind, why = DD.Act(r)
    if kind == "search" then
      msg = nil
      if onSearch then onSearch(r) end
      return
    end
    if kind == "list" then
      A.Print(L["%s added to the Auctionator shopping list \"%s\" (max %s)"]:format(r.itemName, DD.LIST_NAME, U.CoinsShort(r.de)))
      msg = S.Color(L["Added %s to the shopping list \"%s\", up to %s."]:format(r.itemName, DD.LIST_NAME, U.CoinsShort(r.de)), "green")
    else
      msg = S.Color((A.Sniper.Ready() and L["Not searched: %s"] or L["Not added: %s"]):format(tostring(why)), "orange")
    end
    if self.onMessage then self.onMessage(msg) end
  end

  -- Recomputes the rows (DD.Compute reuses them while nothing they depend on changed); returns the info line.
  function obj:Refresh()
    local rows, st = DD.Compute({})
    self.rows, self.stats, self.infoVersion = rows, st, DD.InfoVersion()
    self:Sort()
    list:SetEmptyText(st.pending and PENDING or st.failed and DD.FAILED or (st.loading or 0) > 0 and L["Loading item info (%d left)..."]:format(st.loading) or EMPTY)
    local ah = (U.AH() or "faction")
    local text = L["Gear Auctionator has a price for, by profit if disenchanted: the materials at %s prices after the %.0f%% cut, from your own disenchants once there are %d of that quality and level (else an estimate), minus the AH price. %d of %d profitable. Click: %s."]:format(
      AH_LABEL[ah] or ah, U.Cut(ah) * 100, A.Destroy.MIN_CASTS, st.profitable, #rows,
      A.Sniper.Ready() and L["search the AH"] or L["add to a shopping list"])
    local min = A.Market.MinDealProfit()
    if min > 0 then text = text .. " " .. L["Deals under %s profit are hidden (Settings > Goblinomics)."]:format(U.CoinsShort(min)) end
    if (st.loading or 0) > 0 then text = text .. " " .. (st.loading == 1 and L["%d more item is loading."] or L["%d more items are loading."]):format(st.loading) end
    local short = L["Gear by profit if disenchanted, after the %.0f%% cut: %d of %d profitable. Click: %s."]:format(U.Cut(ah) * 100,
      st.profitable, #rows, A.Sniper.Ready() and L["search the AH"] or L["add to a shopping list"])
    if (st.loading or 0) > 0 then short = short .. " " .. (st.loading == 1 and L["%d more item is loading."] or L["%d more items are loading."]):format(st.loading) end
    if st.pending then text, short = text .. " " .. PENDING, short .. " " .. PENDING end
    if st.failed then
      local note = #rows > 0 and DD.STALE or DD.FAILED
      text, short = text .. " " .. note, short .. " " .. note
    end
    if msg then text = text .. "\n" .. msg; short = msg; msg = nil end
    return text, short
  end

  -- Items the list asked the server for arrive in bursts: one refresh REFRESH_DELAY after the first, while
  -- the list is visible and one of them was an item it waits for (DD.InfoVersion moved).
  local refreshPending = false
  local function onItemData()
    if refreshPending or not obj.frame:IsVisible() then return end
    refreshPending = true
    local function go()
      refreshPending = false
      if obj.frame:IsVisible() and DD.InfoVersion() ~= obj.infoVersion then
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
    local lines = {}
    for _, r in ipairs(self.rows) do
      lines[#lines + 1] = { r.itemName, r.ilvl, r.price, r.de, r.deFaction or "", r.deBW or "", r.profit,
        string.format("%.1f", r.margin * 100), r.source == "measured" and ("measured " .. r.n) or "estimate", r.age or "", r.stale and "stale" or "" }
    end
    return Q.CSV({ "Item", "Item level", "AH price", "DE value", "DE value faction", "DE value Blackwater", "Profit", "Margin %",
      "Yield", "Price age days", "Stale" }, lines)
  end

  return obj
end
