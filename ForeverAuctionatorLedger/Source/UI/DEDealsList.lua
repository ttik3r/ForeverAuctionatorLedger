-- Sniper page, Disenchant mode (AHL-64, FAL-344): gear that makes money bought and disenchanted, by profit
-- (Ledger/DEDeals.lua). Hovering a row lists each material's chance, quantity, realistic price and chance to sell
-- and the DE value at both AHs. One click on a row: AH open, a one-item Sniper search with the DE value as the
-- maximum (the page switches to Snipe to show the hits); AH closed, the item goes on the Auctionator
-- shopping list "Ledger Disenchant". The info line counts the would-be deals there is not enough data for; the page's
-- footer (UI/ToolFooter.lua) counts the rows shown (footerStats, set by each Refresh).
local A = AHLedger
local L = A.L
local UI = A.UI
local S = UI.Skin
local U, Q, M = A.Util, A.Query, A.Market

local AH_LABEL = { faction = L["faction AH"], blackwater = L["Blackwater"] }

-- parent: the page frame; anchor: the frame the list sits under; bottom: the frame whose top edge the list ends at (the
-- page's footer).
-- Returns { list, frame, rows, footerStats, Refresh() -> info text, Export() -> csv }.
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
  local msg -- result of the last click, shown in the info line until the next refresh of the mode
  local list = UI.CreateList(parent, cols, { id = "sniper.disenchant", rowH = S.Compact("rowH"), sortKey = "profit", sortAsc = false, onSort = function() obj:Sort() end,
    onClick = function(r) obj:Click(r) end,
    onItemOpen = function(r) UI.OpenItem(r.itemID) end,
    onTooltip = function(r, tip)
      tip:AddLine(" ")
      tip:AddLine(L["Disenchant value at the %s: %s after the %.0f%% cut"]:format(AH_LABEL[r.ah] or r.ah, U.Coins(r.de, true),
        U.Cut(r.ah) * 100), 1, 0.82, 0)
      tip:AddLine(L["Value = material price x chance to sell in a day - deposit lost"],
        0.8, 0.8, 0.8, true)
      for _, m in ipairs(r.mats) do
        local name = M.NameOf(m.id)
        if not name then M.RequestName(m.id); name = L["Item %s"]:format(m.id) end
        tip:AddDoubleLine(string.format("%s: %.1f%% x %.2g", name, m.chance * 100, m.qty),
          m.price and L["%s, %d%% sell"]:format(U.Coins(m.price, true), math.floor(m.sells * 100 + 0.5)) or L["not enough data"],
          0.8, 0.8, 0.8, 0.8, 0.8, 0.8)
      end
      if (r.untrusted or 0) > 0 then
        tip:AddLine(L["%s material(s) without price data good enough to trust count as nothing"]:format(r.untrusted), 1, 0.5, 0.25, true)
      end
      if r.deFaction and r.deBW then
        tip:AddLine(L["Materials sold at the faction AH: %s; at Blackwater: %s"]:format(U.Coins(r.deFaction, true), U.Coins(r.deBW, true)),
          0.8, 0.8, 0.8, true)
      end
      tip:AddLine(r.source == "measured" and L["Yield measured from your %d disenchants of this quality and level"]:format(r.n)
        or L["Yield is an estimate from Classic's disenchanting table"], 0.6, 0.6, 0.6, true)
      tip:AddLine(L["Click: put it on the Auctionator shopping list \"%s\""]:format(DD.LIST_NAME), 0.5, 0.8, 1, true)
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
      A.Print(L["%s added to the Auctionator shopping list \"%s\" (max %s)"]:format(r.itemName, DD.LIST_NAME, U.CoinsShort(r.de)))
      msg = S.Color(L["Added %s to the shopping list \"%s\", up to %s."]:format(r.itemName, DD.LIST_NAME, U.CoinsShort(r.de)), "green")
    else
      msg = S.Color(L["Not added: %s"]:format(tostring(why)), "orange")
    end
    if self.onMessage then self.onMessage(msg) end
  end

  -- Recomputes the rows (DD.Compute reuses them while nothing they depend on changed); returns the info line.
  function obj:Refresh()
    local rows, st = DD.Compute({})
    self.rows, self.stats, self.infoVersion = rows, st, DD.InfoVersion()
    self:Sort()
    self.footerStats = not st.pending and UI.ToolFooterStats(self.rows, "profit") or nil
    list:SetEmptyText(st.pending and PENDING or st.failed and DD.FAILED or (st.loading or 0) > 0 and L["Loading item info (%d left)..."]:format(st.loading) or EMPTY .. minHint())
    local ah = (U.AH() or "faction")
    local text = L["Gear worth more disenchanted at the %s.\nProfit = materials after the %.0f%% cut x chance to sell - deposit lost - price\nMaterials from your own disenchants once you have %d of that quality and level (else Classic's table).\n%d deals. Click: %s."]:format(
      AH_LABEL[ah] or ah, U.Cut(ah) * 100, A.Destroy.MIN_CASTS, st.rows, L["add to a shopping list"])
    local min = A.Market.MinDealProfit()
    if min > 0 then text = text .. "\n" .. L["Deals under %s profit are hidden (Settings > Goblinomics)."]:format(U.CoinsShort(min)) end
    local short = L["Gear that makes money disenchanted, after the %.0f%% cut. Click: %s."]:format(U.Cut(ah) * 100,
      L["add to a shopping list"])
    local noData = (st.stale or 0) + (st.thin or 0)
    if noData > 0 then
      text = text .. "\n" .. L["Not enough data for %d more: %d seen over a day ago, %d with shaky material prices. Scan the AH."]:format(
        noData, st.stale, st.thin)
      short = short .. " " .. L["Not enough data for %d more (scan the AH)."]:format(noData)
    end
    if (st.loading or 0) > 0 then
      local more = (st.loading == 1 and L["%d more item is loading."] or L["%d more items are loading."]):format(st.loading)
      text, short = text .. "\n" .. more, short .. " " .. more
    end
    if st.pending then text, short = text .. "\n" .. PENDING, short .. " " .. PENDING end
    if st.failed then
      local note = #rows > 0 and DD.STALE or DD.FAILED
      text, short = text .. "\n" .. note, short .. " " .. note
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
        string.format("%.1f", r.margin * 100), r.source == "measured" and ("measured " .. r.n) or "estimate", r.age or "" }
    end
    return Q.CSV({ "Item", "Item level", "AH price", "DE value", "DE value faction", "DE value Blackwater", "Profit", "Margin %",
      "Yield", "Price age days" }, lines)
  end

  return obj
end
