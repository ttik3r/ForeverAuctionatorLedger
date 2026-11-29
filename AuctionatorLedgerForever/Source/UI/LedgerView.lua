-- The ledger view: filter row, results list, inner Summary tabs, footer line and
-- Export button, plus the outer tabs. One factory, used by the Auctionator tab
-- and the standalone window. Structure and look follow Journalator (MIT).
local A = AHLedger
local UI = A.UI
local Q = A.Query
local U = A.Util

local ADDON_TITLE = "Auctionator Ledger Forever"

local function dateText(t) return t and date("%Y-%m-%d %H:%M:%S", t) or "" end
local function elapsed(r) return r.t and U.Elapsed(time() - r.t) or "" end

-- Item name coloured by quality: the colour code is taken from the item link
-- (always present, no async item info needed); no link -> white.
local function itemText(r)
  local color = r.link and r.link:match("^(|c%x%x%x%x%x%x%x%x)")
  return (color or "|cffffffff") .. (r.itemName or "?") .. "|r"
end
local function nameRaw(r) return r.itemName end
local function qty(r) return tostring(r.qty) end
local function qtyOf(k) return function(r) return tostring(r[k] or 0) end end
local function green(k) return function(r) return r[k] and U.Colored(r[k], "green") or "" end end
local function red(k) return function(r) return r[k] and U.Colored(r[k], "red") or "" end end
local function raw(k) return function(r) return r[k] end end
local function grey(s) return "|cff8c8c8c" .. s .. "|r" end
local function signed(k)
  return function(r)
    local v = r[k]
    if v == nil then return "" end
    return U.Colored(v, v < 0 and "red" or "green", true)
  end
end
local function pct(r) return r.saleRate and string.format("%.0f%%", r.saleRate * 100) or "" end
local function pctRaw(r) return r.saleRate and string.format("%.1f", r.saleRate * 100) or "" end
local function plainText(k) return function(r) return r[k] end end

-- col: key, title, weight, align, text(row) -> display, raw(row) -> CSV value.
local COLUMNS = {
  sales = {
    { key = "itemName", title = "Name", weight = 22, firstAsc = true, text = itemText, raw = nameRaw },
    { key = "gross", title = "In", weight = 12, align = "RIGHT", text = green("gross"), raw = raw("gross") },
    { key = "cut", title = "AH cut", weight = 11, align = "RIGHT", text = red("cut"), raw = raw("cut") },
    { key = "net", title = "Net", weight = 12, align = "RIGHT", text = green("net"), raw = raw("net") },
    { key = "unit", title = "Unit Price", weight = 12, align = "RIGHT", text = green("unit"), raw = raw("unit") },
    { key = "buyer", title = "Buyer", weight = 12, firstAsc = true,
      text = function(r) return r.buyer or grey("Multiple Buyers") end, raw = raw("buyer") },
    { key = "qty", title = "Quantity", weight = 8, align = "RIGHT", text = qty, raw = raw("qty") },
    { key = "t", title = "Time Elapsed", weight = 11, align = "RIGHT", text = elapsed, raw = function(r) return dateText(r.t) end },
  },
  purchases = {
    { key = "itemName", title = "Name", weight = 22, firstAsc = true, text = itemText, raw = nameRaw },
    { key = "total", title = "Out", weight = 13, align = "RIGHT", text = red("total"), raw = raw("total") },
    { key = "unit", title = "Unit Price", weight = 13, align = "RIGHT", text = red("unit"), raw = raw("unit") },
    { key = "seller", title = "Seller", weight = 13, firstAsc = true, text = plainText("seller"), raw = raw("seller") },
    { key = "qty", title = "Quantity", weight = 8, align = "RIGHT", text = qty, raw = raw("qty") },
    { key = "char", title = "Char", weight = 14, firstAsc = true, text = plainText("char"), raw = raw("char") },
    { key = "t", title = "Time Elapsed", weight = 12, align = "RIGHT", text = elapsed, raw = function(r) return dateText(r.t) end },
  },
  postings = {
    { key = "itemName", title = "Name", weight = 24, firstAsc = true, text = itemText, raw = nameRaw },
    { key = "unit", title = "Unit Price", weight = 14, align = "RIGHT", text = green("unit"), raw = raw("unit") },
    { key = "qty", title = "Quantity", weight = 8, align = "RIGHT", text = qty, raw = raw("qty") },
    { key = "deposit", title = "Deposit", weight = 13, align = "RIGHT", text = red("deposit"), raw = raw("deposit") },
    { key = "state", title = "State", weight = 11, firstAsc = true,
      text = function(r) return (r.state or ""):gsub("^%l", string.upper) end, raw = raw("state") },
    { key = "char", title = "Char", weight = 14, firstAsc = true, text = plainText("char"), raw = raw("char") },
    { key = "t", title = "Time Elapsed", weight = 13, align = "RIGHT", text = elapsed, raw = function(r) return dateText(r.t) end },
  },
  failures = {
    { key = "itemName", title = "Name", weight = 26, firstAsc = true, text = itemText, raw = nameRaw },
    { key = "kind", title = "Kind", weight = 11, firstAsc = true,
      text = function(r) return r.kind == "expired" and "Expired" or r.kind == "cancelled" and "Cancelled" or r.kind end,
      raw = raw("kind") },
    { key = "depositLost", title = "Out (deposit lost)", weight = 16, align = "RIGHT",
      text = function(r) return r.depositLost and U.Colored(r.depositLost, "red") or grey("?") end, raw = raw("depositLost") },
    { key = "qty", title = "Quantity", weight = 9, align = "RIGHT", text = qty, raw = raw("qty") },
    { key = "char", title = "Char", weight = 16, firstAsc = true, text = plainText("char"), raw = raw("char") },
    { key = "t", title = "Time Elapsed", weight = 14, align = "RIGHT", text = elapsed, raw = function(r) return dateText(r.t) end },
  },
  items = {
    { key = "itemName", title = "Item", weight = 20, firstAsc = true, text = itemText, raw = nameRaw },
    { key = "soldQty", title = "Sold", weight = 6, align = "RIGHT", text = qtyOf("soldQty"), raw = raw("soldQty") },
    { key = "avgPrice", title = "Avg price", weight = 11, align = "RIGHT", text = green("avgPrice"), raw = raw("avgPrice") },
    { key = "gross", title = "Gross", weight = 11, align = "RIGHT", text = green("gross"), raw = raw("gross") },
    { key = "cut", title = "Cut", weight = 9, align = "RIGHT", text = red("cut"), raw = raw("cut") },
    { key = "depositLost", title = "Deposits lost", weight = 10, align = "RIGHT", text = red("depositLost"), raw = raw("depositLost") },
    { key = "net", title = "Net", weight = 11, align = "RIGHT", text = signed("net"), raw = raw("net") },
    { key = "saleRate", title = "Sale rate", weight = 8, align = "RIGHT", text = pct, raw = pctRaw },
    { key = "boughtQty", title = "Bought", weight = 7, align = "RIGHT", text = qtyOf("boughtQty"), raw = raw("boughtQty") },
    { key = "avgBuy", title = "Avg buy", weight = 10, align = "RIGHT", text = red("avgBuy"), raw = raw("avgBuy") },
  },
  summary = {
    { key = "name", title = "Name", weight = 50, nosort = true,
      text = function(r) return r.muted and grey(r.name) or r.name end, raw = raw("name") },
    { key = "inn", title = "In", weight = 25, align = "RIGHT", nosort = true,
      text = function(r) return r.inn and U.Colored(r.inn, "green", true) or "" end, raw = raw("inn") },
    { key = "out", title = "Out", weight = 25, align = "RIGHT", nosort = true,
      text = function(r) return r.out and U.Colored(r.out, r.muted and "muted" or "red", true) or "" end, raw = raw("out") },
  },
}

local TABS = {
  { key = "market", label = "Market" },
  { key = "summary", label = "Summary" },
  { key = "sales", label = "Sales" },
  { key = "purchases", label = "Purchases" },
  { key = "postings", label = "Posting" },
  { key = "failures", label = "Failed" },
  { key = "items", label = "Items" },
}
UI.TABS = TABS
local SUBTABS = {
  { key = "type", label = "By Type" },
  { key = "char", label = "By Character" },
  { key = "day", label = "By Day" },
  { key = "month", label = "By Month" },
}

local function rowTooltip(d, tip)
  if d.t then tip:AddLine(dateText(d.t), 0.8, 0.8, 0.8) end
  if d.char and d.char ~= "" then tip:AddLine("Character: " .. d.char, 0.8, 0.8, 0.8) end
end

local function makeResetButton(parent)
  local ok, b = pcall(CreateFrame, "Button", nil, parent, "UIPanelCloseButtonNoScripts")
  if ok and b then b:SetSize(22, 22)
  else
    b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(22, 22); b:SetText("x")
  end
  return b
end

-- opts.hostFrame: standalone window; outer tabs hang below it.
-- Without it (Auctionator tab) the outer tabs sit at the bottom of the view.
-- opts.onTitle(text): called with the title for the current tab.
function UI.CreateLedgerView(parent, opts)
  opts = opts or {}
  local embedded = not opts.hostFrame
  local view = { dirty = true, tab = "market", subtab = "type" }
  local f = CreateFrame("Frame", nil, parent)
  view.frame = f

  local base = embedded and 30 or 0   -- room for outer tabs inside the frame

  local function extra() return { search = UI.state.search, house = UI.state.house } end

  -- Filter row: search, time range, characters, house (+ red reset buttons)
  local okSearch, search = pcall(CreateFrame, "EditBox", nil, f, "SearchBoxTemplate")
  if not okSearch then search = CreateFrame("EditBox", nil, f, "InputBoxTemplate") end
  search:SetSize(180, 22)
  search:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -5)
  search:SetAutoFocus(false)
  search:SetMaxLetters(64)
  if search.Instructions then search.Instructions:SetText("Search") end
  search:HookScript("OnTextChanged", function(self)
    local t = self:GetText() or ""
    if t ~= (UI.state.search or "") then UI.state.search = t; A.Data.Changed() end
  end)
  view.search = search

  local rangeDD = UI.CreateDropdown(f, {
    width = 130,
    items = function()
      local out = {}
      for _, r in ipairs(Q.RANGES) do out[#out + 1] = { value = r.key, text = r.label } end
      return out
    end,
    get = UI.Range,
    set = function(v) UI.SetRange(v); A.Data.Changed() end,
  })
  rangeDD.frame:SetPoint("LEFT", search, "RIGHT", 10, 0)

  local charDD = UI.CreateDropdown(f, {
    width = 160,
    items = function()
      local out = { { value = false, text = "All characters" } }
      for _, c in ipairs(Q.Chars(A.DB.Get())) do out[#out + 1] = { value = c, text = c } end
      return out
    end,
    get = function() return UI.state.char or false end,
    set = function(v) UI.state.char = v or nil; A.Data.Changed() end,
  })
  charDD.frame:SetPoint("LEFT", rangeDD.frame, "RIGHT", 6, 0)
  local charReset = makeResetButton(f)
  charReset:SetPoint("LEFT", charDD.frame, "RIGHT", 2, 0)
  charReset:SetScript("OnClick", function() UI.state.char = nil; A.Data.Changed() end)

  local houseDD = UI.CreateDropdown(f, {
    width = 160,
    items = function()
      local out = { { value = false, text = "All factions" } }
      for _, h in ipairs(Q.Houses(A.DB.Get())) do out[#out + 1] = { value = h, text = h } end
      return out
    end,
    get = function() return UI.state.house or false end,
    set = function(v) UI.state.house = v or nil; A.Data.Changed() end,
  })
  houseDD.frame:SetPoint("LEFT", charReset, "RIGHT", 6, 0)
  local houseReset = makeResetButton(f)
  houseReset:SetPoint("LEFT", houseDD.frame, "RIGHT", 2, 0)
  houseReset:SetScript("OnClick", function() UI.state.house = nil; A.Data.Changed() end)
  view.rangeDD, view.charDD, view.houseDD = rangeDD, charDD, houseDD

  -- Footer: summary line left, Export button right
  local footer = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  footer:SetPoint("LEFT", f, "BOTTOMLEFT", 14, base + 15)
  footer:SetJustifyH("LEFT")
  footer:SetWordWrap(false)
  footer:SetMaxLines(1)
  view.footer = footer

  local okExport, export = pcall(CreateFrame, "Button", nil, f, "UIPanelDynamicResizeButtonTemplate")
  if not okExport then export = CreateFrame("Button", nil, f, "UIPanelButtonTemplate"); export:SetSize(130, 22) end
  export:SetText("Export Results")
  if export.FitToText then export:FitToText() end
  export:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -8, base + 4)
  export:SetScript("OnClick", function() view:Export() end)

  -- Import Journalator history (disabled with a tooltip while Journalator is not loaded)
  local okImp, imp = pcall(CreateFrame, "Button", nil, f, "UIPanelDynamicResizeButtonTemplate")
  if not okImp then imp = CreateFrame("Button", nil, f, "UIPanelButtonTemplate"); imp:SetSize(170, 22) end
  imp:SetText("Import Journalator history")
  if imp.FitToText then imp:FitToText() end
  imp:SetPoint("RIGHT", export, "LEFT", -6, 0)
  imp:SetScript("OnClick", function() A.JImport.Run() end)
  imp:SetScript("OnEnter", function(self)
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    local ok, why = A.JImport.Available()
    GameTooltip:SetText("Import Journalator history")
    GameTooltip:AddLine(ok and "Adds your Journalator sales, purchases, postings and failures. Safe to run again."
      or why, 1, ok and 1 or 0.3, ok and 1 or 0.3, true)
    GameTooltip:Show()
  end)
  imp:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  view.importButton = imp
  footer:SetPoint("RIGHT", imp, "LEFT", -8, 0)

  -- Lists
  view.lists = {}
  local function anchorList(list)
    list.frame:ClearAllPoints()
    list.frame:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -34)
    list.frame:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -8, base + (view.tab == "summary" and 62 or 30))
  end
  for kind, cols in pairs(COLUMNS) do
    local list = UI.CreateList(f, cols, {
      sortKey = kind == "items" and "net" or "t", sortAsc = false,
      onSort = function() view:Refresh() end, onTooltip = rowTooltip,
    })
    list.frame:Hide()
    view.lists[kind] = list
  end

  -- Inner tabs (Summary only), hanging below the list
  view.subTabs = UI.CreateTabs(f, SUBTABS, function(b)
    b:SetPoint("TOPLEFT", view.lists.summary.frame, "BOTTOMLEFT", 8, 2)
  end, function(key) view.subtab = key; view:Refresh(); view.subTabs.Select(key) end)

  -- Outer tabs
  if embedded then
    view.tabs = UI.CreateTabs(f, TABS, function(b) b:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 8, 0) end,
      function(key) view:SetTab(key) end)
  else
    view.tabs = UI.CreateTabs(opts.hostFrame, TABS, function(b)
      b:SetPoint("TOPLEFT", opts.hostFrame, "BOTTOMLEFT", 11, 2)
    end, function(key) view:SetTab(key) end)
  end

  -- Market tab: its own view replaces every ledger widget.
  local market = UI.CreateMarketView(f, {})
  market.frame:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -6)
  market.frame:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -8, base + 6)
  view.market = market
  local ledgerWidgets = { search, rangeDD.frame, charDD.frame, charReset, houseDD.frame, houseReset,
    footer, export, imp }

  function view:SetTab(key)
    self.tab = key
    self.tabs.Select(key)
    local isMarket = key == "market"
    market.frame:SetShown(isMarket)
    for _, w in ipairs(ledgerWidgets) do w:SetShown(not isMarket) end
    for k, l in pairs(self.lists) do l.frame:SetShown(k == key) end
    for _, l in pairs(self.lists) do anchorList(l) end
    self.subTabs.SetShown(key == "summary")
    if key == "summary" then self.subTabs.Select(self.subtab) end
    if opts.onTitle then
      for _, t in ipairs(TABS) do if t.key == key then opts.onTitle(ADDON_TITLE .. " - " .. t.label) end end
    end
    self:Refresh()
  end

  -- Rows for the current tab, honouring filters and sort.
  function view:Rows(db, now)
    local range, char, ex = UI.Range(), UI.state.char, extra()
    if self.tab == "summary" then
      if self.subtab == "type" then return (Q.SummaryByType(db, range, char, now, ex)) end
      return Q.Breakdown(db, range, char, now, ex, self.subtab)
    elseif self.tab == "items" then
      local l = self.lists.items
      return Q.Items(db, range, char, now, ex, l.sortKey, l.sortAsc)
    end
    local l = self.lists[self.tab]
    return Q.Rows(self.tab, db, range, char, l.sortKey, l.sortAsc, now, ex)
  end

  -- "You gained X, with Y incoming and Z outgoing." over the current filters.
  function view:FooterText(db, now)
    local T = Q.Totals(db, UI.Range(), UI.state.char, now, extra())
    local net = T.net
    return string.format("You %s %s, with %s incoming and %s outgoing.",
      net < 0 and "lost" or "gained",
      U.Colored(math.abs(net), net < 0 and "red" or "green", true),
      U.Colored(T.inflow, "green", true), U.Colored(T.outflow, "red", true))
  end

  function view:Export()
    if not A.DB.ready then return end
    local cols = COLUMNS[self.tab]
    local headers, lines = {}, {}
    for i, c in ipairs(cols) do headers[i] = c.title end
    for _, r in ipairs(self:Rows(A.DB.Get(), time())) do
      local line = {}
      for i, c in ipairs(cols) do line[i] = c.raw(r) end
      lines[#lines + 1] = line
    end
    UI.ShowExport(Q.CSV(headers, lines))
  end

  function view:Refresh()
    if not f:IsShown() then self.dirty = true; return end
    self.dirty = false
    if not A.DB.ready then return end
    if self.tab == "market" then market:Refresh(); return end
    local db, now = A.DB.Get(), time()
    if search:GetText() ~= (UI.state.search or "") then search:SetText(UI.state.search or "") end
    rangeDD.Update(); charDD.Update(); houseDD.Update()
    local multiHouse = #Q.Houses(db) > 1
    houseDD.frame:SetShown(multiHouse); houseReset:SetShown(multiHouse)
    if not multiHouse then UI.state.house = nil end
    imp:SetEnabled((A.JImport.Available()) and not A.JImport.running)
    self.lists[self.tab]:SetRows(self:Rows(db, now))
    self.footer:SetText(self:FooterText(db, now))
  end

  f:SetScript("OnShow", function() view:Refresh() end)
  A.Data.Subscribe(function() view:Refresh() end)
  local want = UI.Settings().defaultTab
  for _, t in ipairs(TABS) do if t.key == want then view:SetTab(want); return view end end
  view:SetTab("market")
  return view
end
