-- Items page: per-item profit and loss with a 30-day price sparkline, sale-rate bar and net.
-- Sortable headers; a click opens the item in Market.
local A = AHLedger
local UI = A.UI
local S = UI.Skin
local C = S.C
local Q, M, U = A.Query, A.Market, A.Util
local H = setmetatable({}, { __index = function(_, k) return A.History[k] end })

local SPARK_DAYS = 30

function UI.CreateItemsPage(parent, ctx)
  local page = { search = "", sparks = {} }
  local f = CreateFrame("Frame", nil, parent)
  page.frame = f

  local bar = CreateFrame("Frame", nil, f)
  bar:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  bar:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
  bar:SetHeight(24)
  local search = S.SearchBox(bar, "Search items", function(t)
    if t ~= page.search then page.search = t; page:Refresh() end
  end)
  search:SetPoint("LEFT", bar, "LEFT", 0, 0)
  search:SetWidth(220)
  page.searchBox = search
  local count = S.Text(bar, S.FONT, "RIGHT", C.muted)
  count:SetPoint("RIGHT", bar, "RIGHT", -2, 0)

  local function price(r) return r and r > 0 and U.CoinsShort(r) or S.Color("-", "dim") end
  local cols = {
    { key = "itemName", title = "Item", weight = 30, firstAsc = true, kind = "item" },
    { key = "spark", title = "30d price", width = 112, nosort = true, kind = "spark",
      values = function(r) return page:SparkValues(r) end },
    { key = "soldQty", title = "Sold", width = 56, align = "RIGHT", text = function(r) return tostring(r.soldQty) end },
    { key = "avgPrice", title = "Avg sell", width = 100, align = "RIGHT", text = function(r) return price(r.avgPrice) end },
    { key = "avgBuy", title = "Avg buy", width = 100, align = "RIGHT", text = function(r) return price(r.avgBuy) end },
    { key = "saleRate", title = "Sale rate", width = 124, kind = "bar", value = function(r) return r.saleRate end },
    { key = "depositLost", title = "Deposits lost", width = 100, align = "RIGHT",
      text = function(r) return r.depositLost > 0 and S.Color(U.CoinsShort(r.depositLost), "red") or S.Color("0", "dim") end },
    { key = "net", title = "Net", width = 112, align = "RIGHT", text = function(r) return S.Signed(r.net) end },
  }
  local list = UI.CreateList(f, cols, { sortKey = "net", sortAsc = false, onSort = function() page:Refresh() end,
    onClick = function(d) ctx.Go("market", d.itemID and tostring(d.itemID) or ("n:" .. d.itemName)) end,
    emptyText = "No items traded in this range" })
  list.frame:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -6)
  list.frame:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  page.list = list

  -- Last 30 days of Auctionator lows for the sparkline, cached until the next refresh.
  function page:SparkValues(r)
    if not r.itemID then return nil end
    local key = tostring(r.itemID)
    local v = self.sparks[key]
    if v == nil then
      v = {}
      local cut = time() - SPARK_DAYS * 86400
      for _, h in ipairs(H.History(key)) do if h.t >= cut then v[#v + 1] = h.low end end
      self.sparks[key] = v
    end
    return v
  end

  function page:Rows()
    local db, now = A.DB.Get(), time()
    local extra = ctx.Extra()
    extra.search = self.search
    local rows = Q.Items(db, UI.Range(), UI.state.char, now, extra, list.sortKey, list.sortAsc)
    local nameToID = {}
    for _, it in ipairs(select(2, M.OurItems(db, now))) do
      if it.itemID and it.name then nameToID[it.name] = it.itemID end
    end
    for _, r in ipairs(rows) do r.itemID = r.itemID or nameToID[r.itemName] end
    return rows
  end

  function page:Refresh()
    if not A.DB.ready then return end
    self.sparks = {}
    local rows = self:Rows()
    list:SetRows(rows)
    count:SetText(#rows .. (#rows == 1 and " item" or " items"))
  end

  function page:Export()
    if not A.DB.ready then return end
    local lines = {}
    for _, r in ipairs(self:Rows()) do
      lines[#lines + 1] = { r.itemName, r.soldQty, r.avgPrice, r.avgBuy,
        r.saleRate and string.format("%.1f", r.saleRate * 100) or "", r.depositLost, r.net }
    end
    return Q.CSV({ "Item", "Sold", "Avg sell", "Avg buy", "Sale rate %", "Deposits lost", "Net" }, lines)
  end

  return page
end
