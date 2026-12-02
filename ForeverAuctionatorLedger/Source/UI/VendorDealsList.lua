-- Sniper page, Vendor mode (AHL-74): items the AH sells under the price a vendor pays (profit = vendor price
-- - AH price), and armor and weapons priced up to a margin over that vendor price (loss = AH price - vendor
-- price, the cost of using the item and then selling it to a vendor). Ledger/VendorDeals.lua has the rules.
-- One click on a row: AH open, a one-item Sniper search with VendorDeals.Max as the maximum (the page switches
-- to Snipe to show the hits); AH closed, the item goes on the Auctionator shopping list "Ledger Vendor".
local A = AHLedger
local UI = A.UI
local S = UI.Skin
local U, Q = A.Util, A.Query

-- parent: the page frame; anchor: the frame the list sits under; onSearch(): called after a click started
-- a search. Returns { list, frame, rows, Refresh() -> info text, Export() -> csv }.
function UI.CreateVendorDealsList(parent, anchor, onSearch)
  local VD = A.VendorDeals
  local obj = { rows = {} }
  local function money(v) return v and v > 0 and U.CoinsShort(v) or S.Color("-", "dim") end
  local function ageText(r)
    if r.age == nil then return S.Color("-", "dim") end
    local t = r.age < 1 and "today" or string.format("%dd", r.age)
    return r.stale and S.Color(t .. " !", "orange") or t
  end
  local function kindText(r)
    return r.kind == "under" and S.Color("under vendor", "green") or S.Color("use, then vendor", "orange")
  end
  local cols = {
    { key = "itemName", title = "Item", weight = 30, firstAsc = true, kind = "item" },
    { key = "price", title = "AH price", width = 84, align = "RIGHT", text = function(r) return money(r.price) end },
    { key = "vendor", title = "Vendor", width = 84, align = "RIGHT", text = function(r) return money(r.vendor) end },
    { key = "profit", title = "Profit", width = 84, align = "RIGHT", text = function(r) return S.Signed(r.profit) end },
    { key = "margin", title = "Margin", width = 60, align = "RIGHT",
      text = function(r) return S.Color(string.format("%+.0f%%", r.margin * 100), r.profit >= 0 and "green" or "red") end },
    { key = "kind", title = "Kind", width = 120, text = kindText },
    { key = "age", title = "Price age", width = 64, align = "RIGHT", text = ageText },
  }
  local msg -- result of the last click, shown in the info line until the next refresh of the mode
  local list = UI.CreateList(parent, cols, { sortKey = "profit", sortAsc = false, onSort = function() obj:Sort() end,
    onClick = function(r) obj:Click(r) end,
    onTooltip = function(r, tip)
      tip:AddLine(" ")
      tip:AddLine(string.format("Vendor pays %s for it", U.Coins(r.vendor, true)), 1, 0.82, 0)
      if r.kind == "under" then
        tip:AddLine(string.format("Bought at %s, sold to a vendor: %s profit per unit, no AH cut",
          U.Coins(r.price, true), U.Coins(r.profit, true)), 0.8, 0.8, 0.8, true)
      else
        tip:AddLine(string.format("Within %.0f%% of the vendor price: using it then selling loses %s per unit",
          VD.Margin() * 100, U.Coins(-r.profit, true)), 0.8, 0.8, 0.8, true)
      end
      if r.stale then
        tip:AddLine(string.format("Stale: the item price is older than %d days", A.Sniper.MaxAgeDays()), 1, 0.5, 0.25, true)
      end
      tip:AddLine(A.Sniper.Ready() and "Click: search the Auction House for it (listings up to " .. (r.kind == "under" and "the vendor price" or "the price shown") .. ")"
        or ("Click: put it on the Auctionator shopping list \"" .. VD.LIST_NAME .. "\""), 0.5, 0.8, 1, true)
    end,
    emptyText = "No vendor deals: Auctionator needs prices for the items (scan or search them); vendor prices come from the client once it loads each item" })
  list.frame:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -6)
  list.frame:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
  list.frame:Hide()
  obj.list, obj.frame = list, list.frame

  function obj:Sort()
    Q.Sort(self.rows, list.sortKey, list.sortAsc)
    list:SetRows(self.rows)
  end

  function obj:Click(r)
    local kind, why = VD.Act(r)
    if kind == "search" then
      msg = nil
      if onSearch then onSearch(r) end
      return
    end
    if kind == "list" then
      A.Print(string.format("%s added to the Auctionator shopping list \"%s\" (max %s)", r.itemName, VD.LIST_NAME, U.CoinsShort(VD.Max(r))))
      msg = S.Color(string.format("Added %s to the shopping list \"%s\", up to %s.", r.itemName, VD.LIST_NAME, U.CoinsShort(VD.Max(r))), "green")
    else
      msg = S.Color((A.Sniper.Ready() and "Not searched: " or "Not added: ") .. tostring(why), "orange")
    end
    if self.onMessage then self.onMessage(msg) end
  end

  -- Recomputes the rows (VD.Compute reuses them while nothing they depend on changed); returns the info line.
  function obj:Refresh()
    local rows, st = VD.Compute({})
    self.rows, self.stats, self.infoVersion = rows, st, VD.InfoVersion()
    self:Sort()
    local text = string.format("Items the AH sells under the vendor price (profit = vendor price - AH price, no AH cut), and armor or weapons up to %.0f%% over it (use, then vendor: the loss). %d under the vendor, %d to use then vendor. Click: %s.",
      VD.Margin() * 100, st.under, st.use, A.Sniper.Ready() and "search the AH" or "add to a shopping list")
    if (st.loading or 0) > 0 then text = text .. string.format(" %d more %s loading.", st.loading, st.loading == 1 and "item is" or "items are") end
    if msg then text = text .. "\n" .. msg; msg = nil end
    return text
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
        local text = obj:Refresh()
        if obj.onMessage then obj.onMessage(text) end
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
      lines[#lines + 1] = { r.itemName, r.ilvl or "", r.price, r.vendor, r.profit, string.format("%.1f", r.margin * 100),
        r.kind == "under" and "under vendor" or "use then vendor", r.age or "", r.stale and "stale" or "" }
    end
    return Q.CSV({ "Item", "Item level", "AH price", "Vendor price", "Profit", "Margin %", "Kind", "Price age days", "Stale" }, lines)
  end

  return obj
end
