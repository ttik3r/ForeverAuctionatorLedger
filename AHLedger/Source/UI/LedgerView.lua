-- The ledger view: sub-tabs, filters, summary and lists. One factory, used by
-- the Auctionator tab and the standalone window.
local A = AHLedger
local UI = A.UI
local Q = A.Query

local M = A.Util.Money
local function dateText(t) return t and date("%Y-%m-%d %H:%M", t) or "" end
local function itemText(r) return r.link or r.itemName end
local function qty(r) return tostring(r.qty) end
local function money(k) return function(r) return r[k] and M(r[k]) or "?" end end

local COLUMNS = {
  sales = {
    { key = "t", title = "Date", weight = 13, text = function(r) return dateText(r.t) end },
    { key = "itemName", title = "Item", weight = 22, firstAsc = true, text = itemText },
    { key = "qty", title = "Qty", weight = 5, align = "RIGHT", text = qty },
    { key = "unit", title = "Price each", weight = 12, align = "RIGHT", text = money("unit") },
    { key = "gross", title = "Gross", weight = 12, align = "RIGHT", text = money("gross") },
    { key = "cut", title = "Cut", weight = 11, align = "RIGHT", text = money("cut") },
    { key = "net", title = "Net", weight = 12, align = "RIGHT", text = money("net") },
    { key = "char", title = "Char", weight = 13, firstAsc = true, text = function(r) return r.char end },
  },
  purchases = {
    { key = "t", title = "Date", weight = 13, text = function(r) return dateText(r.t) end },
    { key = "itemName", title = "Item", weight = 22, firstAsc = true, text = itemText },
    { key = "qty", title = "Qty", weight = 5, align = "RIGHT", text = qty },
    { key = "unit", title = "Price each", weight = 13, align = "RIGHT", text = money("unit") },
    { key = "total", title = "Total", weight = 13, align = "RIGHT", text = money("total") },
    { key = "seller", title = "Seller", weight = 15, firstAsc = true, text = function(r) return r.seller end },
    { key = "char", title = "Char", weight = 14, firstAsc = true, text = function(r) return r.char end },
  },
  failures = {
    { key = "t", title = "Date", weight = 14, text = function(r) return dateText(r.t) end },
    { key = "itemName", title = "Item", weight = 26, firstAsc = true, text = itemText },
    { key = "qty", title = "Qty", weight = 6, align = "RIGHT", text = qty },
    { key = "kind", title = "Kind", weight = 12, firstAsc = true,
      text = function(r) return r.kind == "expired" and "Expired" or r.kind == "cancelled" and "Cancelled" or r.kind end },
    { key = "depositLost", title = "Deposit lost", weight = 16, align = "RIGHT", text = money("depositLost") },
    { key = "char", title = "Char", weight = 16, firstAsc = true, text = function(r) return r.char end },
  },
}

local TABS = {
  { key = "summary", label = "Summary" },
  { key = "sales", label = "Sales" },
  { key = "purchases", label = "Purchases" },
  { key = "failures", label = "Failed" },
}

-- Summary rows: label, value formatter. Left column money, right column counts.
local function pct(x) return x and string.format("%.0f%%", x * 100) or "n/a" end
local SUMMARY_LEFT = {
  { "Gross sales", function(T) return M(T.gross) end },
  { "AH cut", function(T) return M(T.cut) end },
  { "Net from sales (gross - cut)", function(T) return M(T.netSales) end },
  { "Deposits refunded", function(T) return M(T.depositBack) end },
  { "Deposits lost (failures)", function(T) return M(T.depositLost) end },
  { "Purchases spent", function(T) return M(T.spent) end },
  { "Net cash", function(T) return A.Util.SignedMoney(T.netCash) end, true },
}
local SUMMARY_RIGHT = {
  { "Sold", function(T) return string.format("%d items (%d sales)", T.soldQty, T.soldCount) end },
  { "Expired", function(T) return string.format("%d items (%d auctions)", T.expiredQty, T.expiredCount) end },
  { "Cancelled", function(T) return string.format("%d items (%d auctions)", T.cancelledQty, T.cancelledCount) end },
  { "Sale rate", function(T) return pct(T.saleRate) end },
  { "Purchases", function(T) return string.format("%d", T.purchaseCount) end },
}

local function buildSummary(parent)
  local s = CreateFrame("Frame", nil, parent)
  s.values = {}
  local function column(defs, x, labelW)
    for i, d in ipairs(defs) do
      local y = -12 - (i - 1) * 26
      local l = s:CreateFontString(nil, "OVERLAY", d[3] and "GameFontNormalLarge" or "GameFontNormal")
      l:SetPoint("TOPLEFT", s, "TOPLEFT", x, y)
      l:SetText(d[1])
      local v = s:CreateFontString(nil, "OVERLAY", d[3] and "GameFontHighlightLarge" or "GameFontHighlight")
      v:SetPoint("TOPLEFT", s, "TOPLEFT", x + labelW, y)
      s.values[#s.values + 1] = { fs = v, fmt = d[2] }
    end
  end
  column(SUMMARY_LEFT, 12, 230)
  column(SUMMARY_RIGHT, 520, 80)
  function s:Update(T)
    for _, v in ipairs(self.values) do v.fs:SetText(v.fmt(T)) end
  end
  return s
end

function UI.CreateLedgerView(parent)
  local view = { dirty = true, tab = "summary" }
  local f = CreateFrame("Frame", nil, parent)
  view.frame = f

  -- Sub-tab buttons
  view.tabButtons = {}
  local prev
  for _, t in ipairs(TABS) do
    local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    b:SetSize(90, 22)
    b:SetText(t.label)
    if prev then b:SetPoint("LEFT", prev, "RIGHT", 2, 0) else b:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0) end
    b:SetScript("OnClick", function() view:SetTab(t.key) end)
    view.tabButtons[t.key] = b
    prev = b
  end

  -- Filters (right side): range and character
  local rangeDD = UI.CreateDropdown(f, {
    width = 110,
    items = function()
      local out = {}
      for _, r in ipairs(Q.RANGES) do out[#out + 1] = { value = r.key, text = r.label } end
      return out
    end,
    get = UI.Range,
    set = function(v) UI.SetRange(v); A.Data.Changed() end,
  })
  rangeDD.frame:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 2)
  local charDD = UI.CreateDropdown(f, {
    width = 150,
    items = function()
      local out = { { value = false, text = "All characters" } }
      for _, c in ipairs(Q.Chars(A.DB.Get())) do out[#out + 1] = { value = c, text = c } end
      return out
    end,
    get = function() return UI.state.char or false end,
    set = function(v) UI.state.char = v or nil; A.Data.Changed() end,
  })
  charDD.frame:SetPoint("RIGHT", rangeDD.frame, "LEFT", -4, 0)
  view.rangeDD, view.charDD = rangeDD, charDD

  local body = CreateFrame("Frame", nil, f)
  body:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -32)
  body:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)

  view.summary = buildSummary(body)
  view.summary:SetAllPoints(body)

  view.lists = {}
  for kind, cols in pairs(COLUMNS) do
    local list = UI.CreateList(body, cols, { onSort = function() view:Refresh() end })
    list.frame:SetAllPoints(body)
    list.frame:Hide()
    view.lists[kind] = list
  end

  function view:SetTab(key)
    self.tab = key
    for k, b in pairs(self.tabButtons) do
      if k == key then b:LockHighlight() else b:UnlockHighlight() end
    end
    self.summary:SetShown(key == "summary")
    for k, l in pairs(self.lists) do l.frame:SetShown(k == key) end
    self:Refresh()
  end

  function view:Refresh()
    if not f:IsShown() then self.dirty = true; return end
    self.dirty = false
    if not A.DB.ready then return end
    local db, now = A.DB.Get(), time()
    local range, char = UI.Range(), UI.state.char
    self.rangeDD.Update(); self.charDD.Update()
    if self.tab == "summary" then
      self.summary:Update(Q.Totals(db, range, char, now))
    else
      local list = self.lists[self.tab]
      list:SetRows(Q.Rows(self.tab, db, range, char, list.sortKey, list.sortAsc, now))
    end
  end

  f:SetScript("OnShow", function() view:Refresh() end)
  A.Data.Subscribe(function() view:Refresh() end)
  view:SetTab("summary")
  return view
end
