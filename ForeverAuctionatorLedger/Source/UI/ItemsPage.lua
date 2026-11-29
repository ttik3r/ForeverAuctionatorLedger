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
  local function cost(r)
    if not r.avgCost then return S.Color("-", "dim") end
    local t = U.CoinsShort(r.avgCost)
    return r.costSource == "purchases" and t or S.Color(t .. "*", "gold")
  end
  local function profit(r) return r.profit and S.Signed(r.profit) or S.Color("-", "dim") end
  local function profitPct(r)
    if not r.profitPct then return S.Color("-", "dim") end
    return S.Color(string.format("%+.0f%%", r.profitPct), r.profit >= 0 and "green" or "red")
  end
  local cols = {
    { key = "itemName", title = "Item", weight = 30, firstAsc = true, kind = "item" },
    { key = "spark", title = "30d price", width = 92, nosort = true, kind = "spark",
      values = function(r) return page:SparkValues(r) end },
    { key = "soldQty", title = "Sold", width = 48, align = "RIGHT", text = function(r) return tostring(r.soldQty) end },
    { key = "perDay", title = "/day", width = 50, align = "RIGHT",
      text = function(r) return r.perDay and string.format(r.perDay < 10 and "%.1f" or "%.0f", r.perDay) or S.Color("-", "dim") end },
    { key = "avgPrice", title = "Avg sell", width = 76, align = "RIGHT", text = function(r) return price(r.avgPrice) end },
    { key = "avgCost", title = "Avg cost", width = 76, align = "RIGHT", text = cost },
    { key = "saleRate", title = "Sale rate", width = 96, kind = "bar", value = function(r) return r.saleRate end },
    { key = "depositLost", title = "Deposits lost", width = 84, align = "RIGHT",
      text = function(r) return r.depositLost > 0 and S.Color(U.CoinsShort(r.depositLost), "red") or S.Color("0", "dim") end },
    { key = "net", title = "Net", width = 80, align = "RIGHT", text = function(r) return S.Signed(r.net) end },
    { key = "profit", title = "Profit", width = 80, align = "RIGHT", text = profit },
    { key = "profitPct", title = "Profit %", width = 66, align = "RIGHT", text = profitPct },
  }
  local function openMarket(d) ctx.Go("market", d.itemID and tostring(d.itemID) or ("n:" .. d.itemName)) end
  local list = UI.CreateList(f, cols, { sortKey = "net", sortAsc = false, onSort = function() page:Refresh() end,
    onItemOpen = openMarket,
    onClick = function(d, button)
      if button == "RightButton" then return page:OpenMenu(d) end
      ctx.Go("market", d.itemID and tostring(d.itemID) or ("n:" .. d.itemName))
    end,
    onTooltip = function(d, tip)
      if d.avgCost then
        tip:AddLine(" ")
        tip:AddLine("Cost basis " .. U.CoinsShort(d.avgCost) .. " (" .. A.Cost.SOURCE_LABEL[d.costSource] .. ")", 1, 1, 1)
      end
      local h = A.ItemStats.Hint(A.DB.Get(), { itemID = d.itemID, name = d.itemName }, time())
      local text = A.Tooltip.HintText(h)
      if text then tip:AddLine(" "); tip:AddLine(text, 1, 1, 1, true) end
      local tags = A.Tags.TagsOf(A.DB.Get(), { itemID = d.itemID, itemName = d.itemName, link = d.link })
      if #tags > 0 then tip:AddLine("Tags: " .. table.concat(tags, ", "), 0.7, 0.85, 1) end
      tip:AddLine("Right-click: cost and tags", 0.6, 0.6, 0.6)
    end,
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

  -- Right-click menu: manual cost and the item's tags.
  function page:OpenMenu(d)
    UI.OpenMenu(UIParent, function(_, root)
      root:CreateTitle(d.itemName)
      root:CreateButton("Set cost per unit...", function() page:PromptCost(d) end)
      root:CreateDivider()
      root:CreateTitle("Tags")
      local db = A.DB.Get()
      local item = { itemID = d.itemID, itemName = d.itemName, link = d.link }
      for _, tag in ipairs(A.Tags.List(db)) do
        root:CreateCheckbox(tag, function() return A.Tags.Has(db, tag, item) end, function()
          A.Tags.Set(db, tag, item, not A.Tags.Has(db, tag, item))
          A.Data.Changed()
        end)
      end
      root:CreateButton("New tag...", function()
        if StaticPopup_Show then StaticPopup_Show("AHLEDGER_NEW_TAG", nil, nil, item) end
      end)
    end)
  end

  -- Ask for a manual cost per unit (empty clears it).
  function page:PromptCost(d)
    if not StaticPopup_Show then return end
    StaticPopup_Show("AHLEDGER_SET_COST", d.itemName, nil, { itemID = d.itemID, name = d.itemName })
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
      lines[#lines + 1] = { r.itemName, r.soldQty, r.perDay and string.format("%.2f", r.perDay) or "", r.avgPrice, r.avgBuy, r.avgCost,
        r.saleRate and string.format("%.1f", r.saleRate * 100) or "", r.depositLost, r.net, r.profit,
        r.profitPct and string.format("%.1f", r.profitPct) or "" }
    end
    return Q.CSV({ "Item", "Sold", "Per day", "Avg sell", "Avg buy", "Avg cost", "Sale rate %", "Deposits lost", "Net", "Profit", "Profit %" }, lines)
  end

  return page
end
