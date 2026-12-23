-- Sniper page, Disenchant mode (AHL-64, FAL-344): gear that makes money bought and disenchanted, by profit
-- (Ledger/DEDeals.lua). Hovering a row lists each material's chance, quantity, realistic price and chance to sell
-- and the DE value at both AHs. A click on a row peeks at the item (the market helper drawer, UI.PeekItem); Shift-click
-- puts the item on the Auctionator list "(FAL) Disenchant" (FAL-480), with the AH open or closed. The info line counts the would-be deals there is not enough data for; the page's
-- footer (UI/ToolFooter.lua) counts the rows shown (footerStats, set by each Refresh).
local A = FAL
local L = A.L
local UI = A.UI
local S = UI.Skin
local U, Q, M = A.Util, A.Query, A.Market

local AH_LABEL = { faction = L["faction AH"], blackwater = L["Blackwater"] }

-- parent: the page frame; anchor: the frame the list sits under; bottom: the frame whose top edge the list ends at (the
-- page's footer).
-- Returns { list, frame, rows, footerStats, Refresh() -> help spec, bar line, Export() -> csv }.
local EMPTY = L["No gear makes money disenchanted.\nScan the AH so Auctionator has fresh prices."]
-- The extra line of an empty list: the Min profit per deal that may be hiding its rows (none when it is off).
local function minHint()
  local min = A.Market.MinDealProfit()
  return min > 0 and "\n" .. L["Current min profit: %s"]:format(U.CoinsShort(min)) or ""
end
local PENDING = L["Looking through Auctionator's prices for deals..."] -- the first walk runs (DEDeals.SharedRows)

function UI.CreateDEDealsList(parent, anchor, bottom)
  local DD = A.DEDeals
  local obj = { rows = {} }
  local function money(v) return v and v > 0 and U.CoinsShort(v) or S.Color("-", "dim") end
  local function pct(v) return v and string.format("%+.0f%%", v * 100) or S.Color("-", "dim") end
  local function ageText(r)
    if r.age == nil then return S.Color("-", "dim") end
    return r.age < 1 and L["today"] or L["%dd"]:format(r.age)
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
  local list = UI.CreateList(parent, cols, { id = "sniper.disenchant", rowH = S.Compact("rowH"), sortKey = "profit", sortAsc = false, onSort = function() obj:Sort() end,
    onClick = UI.ActionRowClick(function(r) obj:Click(r) end),
    onTooltip = function(r, tip)
      tip = S.TipOn(tip)
      tip:Line(" ")
      tip:Line(L["Disenchant value at the %s: %s net"]:format(AH_LABEL[r.ah] or r.ah, U.Coins(r.de, true)), "gold")
      tip:Line(L["Value = material price x sell chance in a day - deposit lost"], nil, true)
      for _, m in ipairs(r.mats) do
        local name = M.NameOf(m.id)
        if not name then M.RequestName(m.id); name = L["Item %s"]:format(m.id) end
        local via = m.via and (M.NameOf(m.via) or L["Item %s"]:format(m.via)) -- an essence sold as its other size (FAL-560)
        tip:Data(string.format("%s: %.1f%% x %.2g", name, m.chance * 100, m.qty),
          m.price and (via and L["%s, %d%% sell, sold as %s"]:format(U.Coins(m.price, true), math.floor(m.sells * 100 + 0.5), via)
            or L["%s, %d%% sell"]:format(U.Coins(m.price, true), math.floor(m.sells * 100 + 0.5))) or L["not enough data"])
      end
      if (r.untrusted or 0) > 0 then
        tip:Warn(L["%s material(s) without price data good enough to trust count as nothing"]:format(r.untrusted), true)
      end
      if r.deFaction and r.deBW then
        tip:Line(L["Materials sold at the faction AH: %s; at Blackwater: %s"]:format(U.Coins(r.deFaction, true), U.Coins(r.deBW, true)), nil, true)
      end
      tip:Line(r.source == "measured" and L["Yield measured from your %d disenchants of this quality and level"]:format(r.n)
        or L["Yield is an estimate from Classic's disenchanting table"], "dim", true)
      tip:Hint("right", L["Ledger Shopping List, Watchlist, keep or ignore"])
      tip:Hint("shift", UI.ShiftHint(L["put it on the Auctionator List \"%s\""]:format(DD.LIST_NAME)))
    end,
    emptyText = EMPTY })
  list.frame:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -S.Compact("gap"))
  list.frame:SetPoint("BOTTOMRIGHT", bottom, "TOPRIGHT", 0, 0)
  list.frame:Hide()
  obj.list, obj.frame = list, list.frame

  function obj:Sort()
    Q.Sort(self.rows, list.sortKey, list.sortAsc)
    list:SetRows(self.rows)
  end

  function obj:Click(r)
    local kind, why = DD.Act(r)
    if kind == "list" then
      A.Print(L["Added %s to \"%s\""]:format(r.itemName, DD.LIST_NAME))
    else
      A.Print(L["Not added: %s"]:format(tostring(why)))
    end
  end

  -- Recomputes the rows (DD.Compute reuses them while nothing they depend on changed); returns the info line.
  function obj:Refresh()
    local rows, st = DD.Compute({})
    self.rows, self.stats, self.infoVersion = rows, st, DD.InfoVersion()
    self:Sort()
    self.footerStats = not st.pending and UI.ToolFooterStats(self.rows, "profit", st.rows) or nil
    list:SetEmptyText(st.selfFound and DD.SELF_FOUND or st.pending and PENDING or st.failed and DD.FAILED or (st.loading or 0) > 0 and L["Loading item info (%d left)..."]:format(st.loading) or EMPTY .. minHint())
    local ah = (U.AH() or "faction")
    local filters, status = {}, {}
    local min = A.Market.MinDealProfit()
    if min > 0 then filters[1] = L["Deals under %s profit are hidden (Min profit in Settings > Prices and deals)."]:format(U.CoinsShort(min)) end
    local noData = (st.stale or 0) + (st.thin or 0)
    if noData > 0 then
      status[#status + 1] = L["%d no data: %d old, %d shaky"]:format(
        noData, st.stale, st.thin)
    end
    if (st.loading or 0) > 0 then
      status[#status + 1] = L["Loading %d…"]:format(st.loading)
    end
    if st.pending then status[#status + 1] = PENDING end
    if st.failed then
      local note = #rows > 0 and DD.STALE or DD.FAILED
      status[#status + 1] = note
    end
    local spec = {
      title = L["Disenchant"],
      status = status,
      intro = L["Gear worth more disenchanted at the %s. %d deals."]:format(AH_LABEL[ah] or ah, st.rows),
      sections = {
        { heading = L["How it is ranked"], rows = {
          { formula = L["Profit = materials x sell chance - deposit - price"] },
          L["Materials from your own disenchants once you have %d of that quality and level (else Classic's table)."]:format(A.Destroy.MIN_CASTS),
          L["Sale values are net of the %.0f%% AH cut; costs are what you pay."]:format(U.Cut(ah) * 100),
        } },
        { heading = L["Filters and settings"], rows = filters },
        { heading = L["Clicks"], rows = {
          { key = "shift", text = L["add to the Ledger Shopping List"] },
          { key = "right", text = L["open the item menu"] },
        } },
      },
    }
    return spec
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
        if obj.onMessage then obj.onMessage(obj:Refresh()) end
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
        string.format("%.1f", r.margin * 100), r.source == "measured" and ("measured " .. r.n) or "estimate", r.age or "" }
    end
    return Q.CSV({ "Item", "Item level", "AH price", "DE value", "DE value faction", "DE value Blackwater", "Profit", "Margin %",
      "Yield", "Price age days" }, lines)
  end

  return obj
end
