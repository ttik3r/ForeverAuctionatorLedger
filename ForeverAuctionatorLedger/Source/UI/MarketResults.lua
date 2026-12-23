-- Market page, middle pane: the items of the open watch group (or the search matches), the three chart rows
-- on top, and a sortable header with your sold units and net per item. The page state (query, group,
-- filters, sort, selection) lives in MarketView; this file builds the rows and draws them.
-- Rows are rebuilt only when something they depend on changed (res:Refresh compares a signature), never per
-- frame; selecting an item only repaints the highlight. See docs/design.md, "Market view".
local A = FAL
local L = A.L
local UI = A.UI
local S = UI.Skin
local C = S.C
local M = A.Market
local Q = A.Query
local W = A.Watch
local U = A.Util
-- Looked up per call: AuctionatorHistory.lua may load after this file.
local H = setmetatable({}, { __index = function(_, k) return A.History[k] end })

local ROW_H = 26
local SEARCH_LIMIT = 50
local SEARCH_POOL = 400 -- search candidates before the category and quick filters cut them to SEARCH_LIMIT
local NAME_REQUEST_BUDGET = 150
local NAME_MIN = 104 -- least room for the item name; columns that do not fit are left out, last priority first
local NAME_FLOOR = 80 -- the name gives up to NAME_MIN - NAME_FLOOR to keep the Price, Change and Net columns (prio 1 to 3)
local GUTTER = 12 -- the strip left of the item icon that holds the [+] / [-] of a row with other gear versions
local INDENT = 10 -- how far a version row sits in from its item
local MAX_VARIANT_ROWS = 30 -- versions listed under one item

-- Shared by the results and the detail pane.
local R = {}
UI.MarketRow = R

function R.QualityColor(item) return S.QualityColor(item.itemID, item.link) end
function R.ColoredName(item, name) return R.QualityColor(item) .. (name or item.key) .. "|r" end

function R.SignedColor(v)
  if not v or v == 0 then return nil end
  return v > 0 and "green" or "red"
end

function R.ChangeText(change)
  if not change then return S.Color("-", "dim") end
  local col = R.SignedColor(change.diff)
  if not col then return S.Color("0%", "muted") end
  return S.Color(M.PctText(change.pct), col)
end

-- Columns left to right. prio: the order they are kept in when the pane is narrow; tip: what the header's tooltip says
-- the column means; range: the header names the range on a second line under its title.
local COLS = {
  { key = "ilvl", title = L["iLvl"], w = 34, prio = 6, tip = L["Item level, or of the gear variant in a row."] },
  { key = "price", title = L["Price"], w = 62, prio = 1, tip = L["The price now, from the latest scan"] },
  { key = "normal", title = L["Market value"], w = 62, prio = 7, tip = L["Market value: the 14-day median of the daily prices, or their median since a price step"] },
  { key = "listed", title = L["Listed"], w = 40, prio = 5, tip = L["Units on the AH at the latest scan"] },
  { key = "change24", title = L["24h"], w = 46, prio = 8, tip = L["Price change against the last priced day before it"] },
  { key = "change", title = L["Change"], w = 46, prio = 2, range = true, tip = L["Price change over the range: green up, red down"] },
  { key = "sold", title = L["Sold"], w = 40, prio = 4, range = true, tip = L["Units you sold over the range"] },
  { key = "net", title = L["Net"], w = 62, prio = 3, range = true, tip = L["Sales minus the AH cut and deposits lost"] },
}
R.COLS = COLS

local function star(parent)
  local t = parent:CreateTexture(nil, "OVERLAY")
  t:SetSize(11, 11)
  local ok
  if C_Texture and C_Texture.GetAtlasInfo then
    for _, atlas in ipairs({ "auctionhouse-icon-favorite", "PetJournal-FavoritesIcon" }) do
      if C_Texture.GetAtlasInfo(atlas) then ok = pcall(t.SetAtlas, t, atlas); if ok then break end end
    end
  end
  if not ok then t:SetColorTexture(1, 0.82, 0, 1); t:SetSize(6, 6) end
  return t
end

-- Category menu: label and Enum.ItemClass id.
R.CATEGORIES = {
  { 7, L["Trade goods"] }, { 0, L["Consumables"] }, { 4, L["Armor"] }, { 2, L["Weapons"] }, { 3, L["Gems"] },
  { 9, L["Recipes"] }, { 1, L["Containers"] }, { 15, L["Miscellaneous"] },
}

-- The category tree (M.CategoryTree over R.CATEGORIES), built once: the client's subclass names do not change in a session.
local tree
function R.Tree()
  tree = tree or M.CategoryTree(R.CATEGORIES)
  return tree
end

-- "Armor" or "Armor > Cloth" for the class and subclass of a category pick.
function R.CategoryName(cat, sub)
  for _, c in ipairs(R.Tree()) do
    if c.class == cat then
      if sub ~= nil then
        for _, s in ipairs(c.subs or {}) do
          if s.sub == sub then return c.name .. " > " .. s.name end
        end
      end
      return c.name
    end
  end
end

-- Quality filter: the client's own names (ITEM_QUALITYn_DESC), English where it has none.
local QUALITY_FALLBACK = { [0] = "Poor", "Common", "Uncommon", "Rare", "Epic", "Legendary" }
R.QUALITIES = { 0, 1, 2, 3, 4, 5 }
function R.QualityName(q) return _G["ITEM_QUALITY" .. q .. "_DESC"] or QUALITY_FALLBACK[q] or tostring(q) end

-- Who the Usable filter asks about: the character in the game now (level and class file; nil for what the client does not say).
function R.Viewer()
  local level, class
  if UnitLevel then
    local ok, v = pcall(UnitLevel, "player")
    if ok and type(v) == "number" then level = v end
  end
  if UnitClass then
    local ok, _, file = pcall(UnitClass, "player")
    if ok and type(file) == "string" then class = file end
  end
  return { level = level, class = class }
end

local function sortValue(d, key)
  if key == "name" then return d.displayName and d.displayName:lower() or nil end
  if key == "price" then return d.price end
  if key == "change24" then return d.change24 and d.change24.pct end
  if key == "change" then return d.change and d.change.pct end
  if key == "sold" then return d.sold end
  if key == "net" then return d.net end
  if key == "ilvl" then return d.ilvl end
  if key == "normal" then return d.normal end
  if key == "listed" then return d.listed end
end

-- Stable sort of item rows by a column; rows without a value go last either way.
local function sortItems(items, key, asc)
  table.sort(items, function(a, b)
    local x, y = sortValue(a, key), sortValue(b, key)
    if x == nil or y == nil then
      if x == nil and y == nil then return a.key < b.key end
      return y == nil
    end
    if x ~= y then if asc then return x < y end return x > y end
    return a.key < b.key
  end)
end
R.SortItems = sortItems

function UI.CreateMarketResults(parent, mv)
  local res = { cols = {} }
  local panel = S.Panel(parent, { role = "side" })
  res.frame = panel
  local function settings() return UI.Settings() end
  local function range() return UI.Range() end

  -- Top strip (search box and the Filters button in the two-pane layouts; mv places them).
  local toolbar = CreateFrame("Frame", nil, panel)
  toolbar:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, -8)
  toolbar:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -8, -8)
  res.toolbar = toolbar

  -- The AH switch (FAL-550): your faction's AH or Blackwater. The whole page, list and detail, reads the one picked.
  local ahBar = CreateFrame("Frame", nil, panel)
  res.ahBar = ahBar
  local function ahButton(ah, label, tip)
    local b = S.FitWidth(S.Button(ahBar, label, 80, nil, function() mv:SetAH(ah) end), 80)
    b:HookScript("OnEnter", function(self)
      if GameTooltip then S.Tip(self, "ANCHOR_BOTTOM"):Title(label, "gold"):Line(tip, "white", true):Show() end
    end)
    b:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    return b
  end
  res.ahButtons = {
    faction = ahButton("faction", L["Faction AH"], L["Prices, cut and history of your faction's auction house, from Auctionator."]),
    blackwater = ahButton("blackwater", L["Blackwater"], L["Prices, cut and history of the Blackwater auction house, from our own scans there."]),
  }
  local ahFlow = S.Flow(ahBar, { gap = 4, wrap = true })
  ahFlow:Set({ { b = res.ahButtons.faction }, { b = res.ahButtons.blackwater } })

  -- Sort header: one button per column, same positions as the row cells.
  local hdr = CreateFrame("Frame", nil, panel)
  res.header = hdr
  hdr.buttons = {}
  -- One title per column, and for a range column the range under it in a second text of its own: a text with a line break
  -- in it that cannot wrap is cut short by the client ("TREN..."), so a header is never one text over two lines.
  local function headerButton(key, title, tip, align, ranged)
    local b = CreateFrame("Button", nil, hdr)
    b.key, b.align, b.ranged = key, align, ranged
    b.fs = S.ButtonText(b, S.Fonts.label, title:upper())
    b.fs:SetJustifyH(align)
    b.fs:SetWordWrap(false)
    if ranged then
      b.chip = b:CreateFontString(nil, "OVERLAY")
      b.chip:SetFontObject(S.Fonts.label)
      b.chip:SetJustifyH(align)
      b.chip:SetWordWrap(false)
    end
    b.arrow = b:CreateTexture(nil, "OVERLAY")
    b.arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
    b.arrow:SetSize(8, 7)
    b.arrow:SetPoint("RIGHT", b, "RIGHT", -2, 0)
    b.arrow:Hide()
    b:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
    local hl = b:GetHighlightTexture()
    if hl then hl:SetVertexColor(1, 1, 1, 0.06) end
    b:SetScript("OnClick", function() mv:Sort(key) end)
    b:SetScript("OnEnter", function(self)
      local t = S.Tip(self, "ANCHOR_BOTTOM")
      if not t then return end
      t:Title(title)
      t:Line(tip, "white", true)
      if ranged then t:Line(L["Range: %s"]:format(UI.RANGE_NAME[range()] or range())) end
      t:Show()
    end)
    b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    hdr.buttons[key] = b
    return b
  end
  -- A header's texts sit in the button's room less the sort arrow: the title alone on the line the other headers use, or the
  -- title over the range, the two together centred on it.
  local function anchorHeaderTexts(b)
    local _, size = S.Fonts.label:GetFont()
    local half = b.ranged and math.ceil((size + 1) / 2) or 0
    local right = b.align == "RIGHT" and -12 or -2
    b.fs:ClearAllPoints()
    b.fs:SetPoint("LEFT", b, "LEFT", 2, half)
    b.fs:SetPoint("RIGHT", b, "RIGHT", right, half)
    if b.chip then
      b.chip:ClearAllPoints()
      b.chip:SetPoint("LEFT", b, "LEFT", 2, -half)
      b.chip:SetPoint("RIGHT", b, "RIGHT", right, -half)
    end
  end
  headerButton("name", L["Item"], L["The item. Click a header to sort the list by it."], "LEFT")
  for _, c in ipairs(COLS) do headerButton(c.key, c.title, c.tip, "RIGHT", c.range) end
  -- Header texts are measured here: it has no anchors, so the client never cuts it to a column's room.
  local measure = hdr:CreateFontString(nil, "OVERLAY")
  measure:SetFontObject(S.Fonts.label)
  measure:SetWordWrap(false)
  measure:Hide()
  local hline = hdr:CreateTexture(nil, "ARTWORK")
  hline:SetHeight(1)
  hline:SetPoint("BOTTOMLEFT", hdr, "BOTTOMLEFT", 0, 0)
  hline:SetPoint("BOTTOMRIGHT", hdr, "BOTTOMRIGHT", 0, 0)
  S.SetColor(hline, C.gold, 0.28)

  local content = CreateFrame("Frame", nil, panel)
  res.content = content
  local scrollBox = CreateFrame("Frame", nil, content, "WowScrollBoxList")
  local scrollBar = CreateFrame("EventFrame", nil, panel, "MinimalScrollBar")
  scrollBox:SetAllPoints(content)
  scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 4, -2)
  scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 4, 2)
  res.scrollBox = scrollBox
  local view = CreateScrollBoxListLinearView()
  local rowH = S.RowH(ROW_H)
  view:SetElementExtent(rowH)

  -- ## Columns -------------------------------------------------------------------
  -- res.pos[key] = { off, w }: right offset and width of a column that is shown; the name takes what is left.
  res.pos = {}
  res.expanded, res.expandRev = {}, 0 -- row keys whose other gear versions are listed under them (this session only)
  res.pending, res.pendingIDs = 0, {} -- items a filter held back for lack of item info (the last Build): how many, and which ids
  res.nameRight = 8
  local function arrangeCols()
    for _, c in ipairs(COLS) do
      if c.range then hdr.buttons[c.key].chip:SetText(UI.ShortRangeName(range()):upper()) end
    end
    local width = content:GetWidth() or 0
    if width <= 0 then width = 300 end
    local k = 1 + math.max(0, S.textOffset or 0) * 0.08
    local avail, keep = width - NAME_MIN - 12, {}
    -- A column is as wide as its cells need, and wide enough for its header text (the title, or the range under it when that
    -- is wider) and sort arrow.
    local function colW(c)
      local natural = 0
      for _, fs in ipairs({ hdr.buttons[c.key].fs, hdr.buttons[c.key].chip or false }) do
        if fs then
          measure:SetText(fs:GetText() or "")
          natural = math.max(natural, measure:GetStringWidth())
        end
      end
      return math.max(math.ceil(c.w * k), math.ceil(natural) + 16)
    end
    for p = 1, #COLS do
      for _, c in ipairs(COLS) do
        local w = colW(c)
        if c.prio == p and w + 2 <= avail + (p <= 3 and NAME_MIN - NAME_FLOOR or 0) then keep[c.key] = true; avail = avail - w - 2 end
      end
    end
    local off = 6
    local pos = {}
    for i = #COLS, 1, -1 do
      local c = COLS[i]
      if keep[c.key] then
        local w = colW(c)
        pos[c.key] = { off = off, w = w }
        off = off + w + 2
      end
    end
    res.pos, res.nameRight = pos, off + 4
  end

  -- The normal price (d.normal), worked out for the rows that draw it or the sort that reads it: the median of ValueOf is not
  -- needed while its column is left out of a narrow list.
  local function ensureValue(d)
    if d.valued then return end
    d.valued = true
    local v = M.ValueOf(d.key, res.buildNow, res.buildDb, mv.ah)
    d.normal = v.source == "median" and v.value or nil
  end
  res.EnsureValue = ensureValue

  -- The Market value cell of a row, when its column is shown.
  local function paintValue(row, data)
    if not res.pos.normal then return end
    ensureValue(data)
    row.normal:SetText(data.normal and U.CoinsShort(data.normal) or S.Color("-", "dim"))
  end

  local function placeRow(row)
    if not row.price then return end
    if row.cellsShown and row.data then paintValue(row, row.data) end -- a window made wider shows the columns it had left out
    for _, c in ipairs(COLS) do
      local fs, p = row[c.key], res.pos[c.key]
      fs:SetShown(p ~= nil and row.cellsShown == true)
      if p then
        fs:ClearAllPoints()
        fs:SetPoint("RIGHT", row, "RIGHT", -p.off, 0)
        fs:SetWidth(p.w)
      end
    end
    row.name:ClearAllPoints()
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 7, 0)
    row.name:SetPoint("RIGHT", row, "RIGHT", -res.nameRight, 0)
  end

  local function placeHeader()
    local b = hdr.buttons.name
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", hdr, "TOPLEFT", 0, 0)
    b:SetPoint("BOTTOMRIGHT", hdr, "BOTTOMRIGHT", -res.nameRight, 0)
    anchorHeaderTexts(b)
    for _, c in ipairs(COLS) do
      local hb, p = hdr.buttons[c.key], res.pos[c.key]
      hb:SetShown(p ~= nil)
      if p then
        hb:ClearAllPoints()
        hb:SetPoint("TOPRIGHT", hdr, "TOPRIGHT", -p.off, 0)
        hb:SetPoint("BOTTOMRIGHT", hdr, "BOTTOMRIGHT", -p.off, 0)
        hb:SetWidth(p.w)
        anchorHeaderTexts(hb)
      end
    end
  end

  function res:PaintSort()
    for key, b in pairs(hdr.buttons) do
      local on = key == mv.sortKey
      b.arrow:SetShown(on)
      local col = on and C.gold or C.muted
      b.fs:SetTextColor(col[1], col[2], col[3])
      if b.chip then b.chip:SetTextColor(col[1], col[2], col[3]) end
      if on then b.arrow:SetTexCoord(0, 0.5625, mv.sortAsc and 0 or 1, mv.sortAsc and 1 or 0) end
    end
  end

  -- ## Rows ------------------------------------------------------------------------
  local function initRow(row, data)
    if not row.name then
      row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
      row.sel = row:CreateTexture(nil, "BACKGROUND", nil, 1)
      row.sel:SetAllPoints(); S.SelectFill(row.sel)
      row.selBar = row:CreateTexture(nil, "ARTWORK")
      row.selBar:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0); row.selBar:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
      row.selBar:SetWidth(2); S.SetColor(row.selBar, C.gold)
      row:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
      local hl = row:GetHighlightTexture()
      if hl then S.SetColor(hl, C.hi) end
      row.icon = S.Icon(row, 18)
      row.icon:SetPoint("LEFT", row, "LEFT", 8, 0)
      row.star = star(row)
      row.star:SetPoint("CENTER", row.icon, "TOPLEFT", 1, -1)
      row.expand = CreateFrame("Button", nil, row)
      row.expand.fs = S.Text(row.expand, S.FONT_SMALL, "CENTER", C.muted)
      row.expand.fs:SetPoint("CENTER", row.expand, "CENTER", 0, 0)
      row.expand:SetScript("OnClick", function() if row.data and row.data.nVariants then res:ToggleVariants(row.data.key) end end)
      row.expand:SetScript("OnEnter", function(self)
        local tip = S.Tip(self, "ANCHOR_RIGHT")
        if tip then tip:Title(L["Show or hide the other versions of this gear"]):Show() end
      end)
      row.expand:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
      for _, c in ipairs(COLS) do row[c.key] = S.Text(row, S.FONT_SMALL, "RIGHT") end
      row.name = S.Text(row, S.FONT_SMALL)
      row.head = S.Label(row, "")
      row.head:SetPoint("LEFT", row, "LEFT", 8, -4)
      row.head:SetPoint("RIGHT", row, "RIGHT", -6, 0)
      row.note = S.Text(row, S.FONT_SMALL, "LEFT", C.muted) -- a note row: why the list is empty
      row.note:SetPoint("LEFT", row, "LEFT", 8, 0)
      row.note:SetPoint("RIGHT", row, "RIGHT", -6, 0)
      row.note:SetWordWrap(false)
      row:SetScript("OnClick", function(self, button)
        local d = self.data
        if not d or d.kind ~= "item" then return end
        if button == "RightButton" then
          mv:RowMenu(d, self)
        elseif not (UI.TakeItemClick(d.itemID) or UI.SearchItemClick((d.vk and d.link) or d.itemID, d.displayName)) then -- an item box with focus takes a shift-click; the AH open: the Shopping tab searches it
          mv.keyIntent = true
          mv:Select(d.key)
        end
      end)
      row:SetScript("OnEnter", function(self)
        local d = self.data
        if not (d and d.kind == "item") then return end
        local tip = S.Tip(self, "ANCHOR_RIGHT")
        if not tip then return end
        local shown
        if d.vk and d.link then -- a random-suffix version: its own link, the item id's tooltip is another item's
          shown = A.Tooltip.OwnRow(GameTooltip.SetHyperlink, GameTooltip, d.link)
        elseif d.itemID then
          shown = A.Tooltip.OwnRow(GameTooltip.SetItemByID, GameTooltip, d.itemID)
        end
        if not shown then tip:Title(d.displayName or d.key) end
        if d.noBlackwater then tip:Line(L["No Blackwater prices recorded for this item yet."], "dim", true) end
        tip:Hint("right", d.pinned and L["move to a group or unwatch"] or L["pin to the watchlist"]):Show()
      end)
      row:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    end
    row.data = data
    row:SetHeight(rowH)
    row.icon:SetSize(math.min(18, rowH - 4), math.min(18, rowH - 4))
    row.icon:ClearAllPoints()
    row.icon:SetPoint("LEFT", row, "LEFT", 4 + GUTTER + (data.depth or 0) * INDENT, 0)
    local isHeader, isNote = data.kind == "header", data.kind == "note"
    row.cellsShown = not (isHeader or isNote)
    placeRow(row)
    local selected = row.cellsShown and data.key == mv.sel
    row.sel:SetShown(selected)
    row.selBar:SetShown(selected)
    row.head:SetShown(isHeader)
    row.note:SetShown(isNote)
    row.icon:SetShown(row.cellsShown)
    row.name:SetShown(row.cellsShown)
    row.star:SetShown(data.kind == "item" and data.pinned == true)
    local expandable = row.cellsShown and data.nVariants ~= nil
    row.expand:ClearAllPoints()
    row.expand:SetPoint("LEFT", row, "LEFT", 2, 0)
    row.expand:SetSize(GUTTER, rowH)
    row.expand:SetShown(expandable)
    if expandable then row.expand.fs:SetText(res.expanded[data.key] and "-" or "+") end
    if isHeader then
      row.head:SetText(data.text:upper())
    elseif isNote then
      row.note:SetText(data.text)
    else
      row.icon:Set(data.itemID or data.link, data.name or data.displayName)
      row.name:SetText(R.ColoredName(data, data.displayName))
      row.ilvl:SetText(data.ilvl and tostring(data.ilvl) or S.Color("-", "dim"))
      row.price:SetText(data.price and U.CoinsShort(data.price) or S.Color("-", "dim"))
      row.listed:SetText(data.listed and tostring(data.listed) or S.Color("-", "dim"))
      row.change24:SetText(R.ChangeText(data.change24))
      row.change:SetText(R.ChangeText(data.change))
      row.sold:SetText(data.sold and data.sold > 0 and tostring(data.sold) or S.Color("-", "dim"))
      row.net:SetText(data.net ~= nil and S.Signed(data.net) or S.Color("-", "dim"))
    end
  end
  view:SetElementInitializer("FALRowTemplate", initRow)
  ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)

  -- Where the strip, the header and the list sit: toolbarH comes from the page layout.
  function res:Arrange(toolbarH)
    toolbar:SetHeight(math.max(1, toolbarH))
    toolbar:SetShown(toolbarH > 0)
    local top = toolbarH > 0 and (toolbarH + 14) or 4
    -- the AH switch sits under the search strip, above the column headers, in both layouts
    ahBar:ClearAllPoints()
    ahBar:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, -top)
    local pw = panel:GetWidth() or 0
    ahBar:SetWidth(math.max(40, pw - 28))
    local ahH = math.max(1, ahFlow:Fit(pw > 0 and math.max(40, pw - 28) or 0))
    ahBar:SetHeight(ahH)
    top = top + ahH + 6
    local _, labelSize = S.Fonts.label:GetFont()
    local hh = S.Metric("headerH") + labelSize + 2
    hdr:ClearAllPoints()
    hdr:SetPoint("TOPLEFT", panel, "TOPLEFT", 4, -top)
    hdr:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -16, -top)
    hdr:SetHeight(hh)
    content:ClearAllPoints()
    content:SetPoint("TOPLEFT", panel, "TOPLEFT", 4, -(top + hh))
    content:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -16, 4)
    arrangeCols(); placeHeader()
    scrollBox:ForEachFrame(placeRow)
    self:PaintSort()
  end
  content:SetScript("OnSizeChanged", function()
    arrangeCols(); placeHeader()
    scrollBox:ForEachFrame(placeRow)
  end)

  S.OnRelayout(function() -- row height follows the theme and text size (Skin.RowH)
    local h = S.RowH(ROW_H)
    if h ~= rowH then
      rowH = h
      view:SetElementExtent(h)
      if res.rows then res:SetRows(res.rows) end
    end
    arrangeCols(); placeHeader()
    scrollBox:ForEachFrame(placeRow)
  end)

  function res:SetRows(rows)
    for i, r in ipairs(rows) do r._i = i end
    self.rows = rows
    scrollBox:SetDataProvider(CreateDataProvider(rows),
      ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition or nil)
  end

  -- Key of the selectable row `delta` rows from the selection, held at the first and last row; the first row
  -- when nothing in the list is selected. Nil for an empty list.
  function res:Neighbor(delta)
    local keys, at = {}, nil
    for _, r in ipairs(self.rows or {}) do
      if r.kind ~= "header" and r.key then
        keys[#keys + 1] = r.key
        if r.key == mv.sel then at = #keys end
      end
    end
    if #keys == 0 then return nil end
    return keys[at and math.max(1, math.min(#keys, at + delta)) or 1]
  end

  -- Scroll the row of key into view (no move when it is already visible).
  function res:ScrollTo(key)
    for i, r in ipairs(self.rows or {}) do
      if r.kind ~= "header" and r.key == key then
        if scrollBox.ScrollToElementDataIndex then pcall(scrollBox.ScrollToElementDataIndex, scrollBox, i) end
        return
      end
    end
  end

  -- Repaint the selection highlight only.
  function res:RefreshSelection()
    scrollBox:ForEachFrame(function(row)
      local d = row.data
      local on = d ~= nil and d.kind ~= "header" and d.key == mv.sel
      if row.sel then row.sel:SetShown(on); row.selBar:SetShown(on) end
    end)
  end

  -- ## Data --------------------------------------------------------------------------
  -- One row of an item at the AH the page reads (M.AHData): its prices, history and change are that AH's.
  local function rowFor(item, startT, pinnedSet)
    local data = M.AHData(item, mv.ah, res.buildDb, res.buildNow) -- needs the original kind (plain items use the id API)
    local hist = data.history
    local change = M.RangeChange(hist, range(), startT) -- the Trend column: the range's change (FAL-524)
    local d = item
    local p = data.price
    -- item facts of a shown row only: asks the client for an item it does not have yet
    local fact = d.itemID and M.ItemFacts(d.itemID, true)
    d.ilvl = M.RowLevel(d, fact)
    -- a shown row still waiting for its item: the view builds again when that item arrives (it is not held back, so not pending)
    if d.itemID and not (fact and fact.full) then res.pendingIDs[d.itemID] = true end
    d.kind = "item"        -- list row kind
    d.change = change
    d.change24 = M.Change24h(hist)
    d.price = p or (change and change.last) or (#hist > 0 and hist[#hist].low) or nil
    d.noBlackwater = mv.ah == "blackwater" and d.price == nil -- no Blackwater price to show: the row's tooltip says so
    d.pinned = pinnedSet[item.key] == true
    -- the latest scan's listed units, and the normal price (the market value, only with enough days behind it)
    d.listed = #hist > 0 and hist[#hist].available or nil
    return d
  end

  -- The search filters of the page as M.MatchesFilter reads them; q: the search text (Exact name needs it). A range typed
  -- the wrong way round (at least 50, at most 40) is the range between the two.
  local function filterSpec(q)
    local f = { cat = mv.cat, sub = mv.sub, quality = mv.fQuality, reqMin = mv.fReqMin, reqMax = mv.fReqMax,
      ilvlMin = mv.fIlvlMin, ilvlMax = mv.fIlvlMax }
    if f.reqMin and f.reqMax and f.reqMin > f.reqMax then f.reqMin, f.reqMax = f.reqMax, f.reqMin end
    if f.ilvlMin and f.ilvlMax and f.ilvlMin > f.ilvlMax then f.ilvlMin, f.ilvlMax = f.ilvlMax, f.ilvlMin end
    if mv.fUsable then f.usable = R.Viewer() end
    if mv.fExact and q then f.exact = q:match("^%s*(.-)%s*$"):lower() end
    return M.FilterActive(f) and f or nil
  end

  -- Filters of the filter pane: category, quality, levels, usable, exact name, owned, sold before. Returns a predicate or
  -- nil. The cheap checks come first (name, owned, sold, category). An item that passes them but whose info the client has
  -- not given yet is held back: it is counted in res.pending and its id kept in res.pendingIDs (the view builds again when
  -- that item arrives), and the client is asked for it, up to NAME_REQUEST_BUDGET items. Pet and name keys have no item to
  -- wait for.
  local function filterOf(db, now, q)
    local spec, owned, sold = filterSpec(q), mv.fOwned, mv.fSold
    if not (spec or owned or sold) then return nil end
    local soldBy = sold and A.ItemStats.SoldLostByItem(db, nil, M.ScopeAH(nil, mv.ah)) or nil
    local byName = spec and spec.exact and { exact = spec.exact } or nil
    local budget = NAME_REQUEST_BUDGET
    local function hold(itemID)
      if not itemID then return end
      res.pending = res.pending + 1
      res.pendingIDs[itemID] = true
      if budget > 0 and M.RequestName(itemID) then budget = budget - 1 end -- only a new request spends the budget
    end
    return function(item)
      local fact = spec and item.itemID and M.ItemFacts(item.itemID) or nil
      if byName and not M.MatchesFilter(item, byName, fact) then return false end
      if owned and not (item.itemID and A.ItemStats.Owned(db, item.itemID, now, item.vk)) then return false end
      if soldBy and soldBy.sold(item.itemID, item.name, item.vk) <= 0 then return false end
      if not spec then return true end
      if (spec.cat or spec.sub) and not fact then hold(item.itemID); return false end
      if M.ItemNeedsInfo(item, spec) and not (fact and fact.full) then
        -- only an item the category lets through is worth asking for
        if not ((spec.cat and fact.class ~= spec.cat) or (spec.sub and fact.sub ~= spec.sub)) then hold(item.itemID) end
        return false
      end
      return M.MatchesFilter(item, spec, fact)
    end
  end

  local function groupName(id)
    for _, g in ipairs(W.Groups(settings())) do if g.id == id then return W.GroupName(g) end end
    local eg = A.WorldEvents.WatchGroup(id) -- a game event's group (FAL-664)
    return eg and eg.name or nil
  end

  local function rangeText(lo, hi)
    if lo and hi then return lo .. "-" .. hi end
    return lo and (lo .. "+") or ("-" .. hi)
  end

  -- What hides the watchlist's rows, named for the note row under an empty list: the group, the filters and the search.
  -- The picks in the Ledger's Filters cut none of its rows.
  local function hiddenBy(group, searching, q)
    local extra = {}
    if group ~= "all" then extra[#extra + 1] = groupName(group) or L["Group"] end
    if mv.cat then extra[#extra + 1] = R.CategoryName(mv.cat, mv.sub) end
    if mv.fQuality then extra[#extra + 1] = R.QualityName(mv.fQuality) end
    if mv.fReqMin or mv.fReqMax then extra[#extra + 1] = L["Level %s"]:format(rangeText(mv.fReqMin, mv.fReqMax)) end
    if mv.fIlvlMin or mv.fIlvlMax then extra[#extra + 1] = L["iLvl %s"]:format(rangeText(mv.fIlvlMin, mv.fIlvlMax)) end
    if mv.fUsable then extra[#extra + 1] = L["Usable"] end
    if mv.fExact and searching then extra[#extra + 1] = L["Exact name"] end
    if mv.fOwned then extra[#extra + 1] = L["Owned"] end
    if mv.fSold then extra[#extra + 1] = L["Sold before"] end
    if searching then extra[#extra + 1] = '"' .. q:match("^%s*(.-)%s*$") .. '"' end
    return UI.FilterHint({ noChar = true, noAH = true, extra = extra })
  end

  -- Fills sold and net (your records in the range, for the character and filters picked) for the Sold and Net columns.
  local function history(db, item, startT, extra)
    local St = M.ItemStats(M.ItemRecords(db, item, startT, item.name, UI.state.char, extra))
    item.sold = St.soldQty > 0 and St.soldQty or nil
    item.net = St.hasTrades and St.net or nil
  end

  -- The versions of the gear of row `it` (M.VariantMap's list), nil for what has none: only armor and weapons have them.
  local function variantsOf(vmap, it)
    if not it.itemID then return nil end
    if not it.variantKind then -- a g:/gr: key is gear by its key; a plain key is when its item is armor or a weapon
      local f = M.ItemFacts(it.itemID)
      if not (f and (f.class == 2 or f.class == 4)) then return nil end
    end
    return vmap[it.itemID]
  end

  function res:Build(db, now)
    res.buildDb, res.buildNow = db, now -- what ensureValue reads the normal price with
    for ah, b in pairs(res.ahButtons) do b:SetSelected(mv.ah == ah) end
    local startT = M.StartT(range(), now)
    local ours = self.ours
    local cfg = settings()
    local group = mv:Group()
    local all = M.Watchlist(cfg, db, now)
    local pinnedSet = {}
    for _, k in ipairs(all) do pinnedSet[k] = true end
    local list, inGroup = all, nil
    if group ~= "all" then
      local eg = A.WorldEvents.WatchGroup(group) -- a game event's group (FAL-664): its items, never saved
      list = eg and eg.items or W.Items(cfg, group) or {}
      inGroup = {}
      for _, k in ipairs(list) do inGroup[tostring(k)] = true end
    end
    local q = mv.query or ""
    local searching = #q:gsub("%s", "") >= 2
    self.pending, self.pendingIDs = 0, {}
    local keep = filterOf(db, now, searching and q or nil)
    local extra = mv.Extra()

    local rows = {}

    local items = {}
    local function add(item)
      history(db, item, startT, extra)
      items[#items + 1] = item
    end
    local header, note
    self.searchFirst = nil -- the best match of this search (before the group and filters cut the list), for OpenSearch
    if searching then
      local budget = NAME_REQUEST_BUDGET
      local found = M.Search(q, self.oursList, keep and SEARCH_POOL or SEARCH_LIMIT + #list, function(it)
        if budget > 0 and M.RequestName(it.itemID) then budget = budget - 1 end
      end)
      self.searchFirst = found[1] and found[1].key
      for _, it in ipairs(found) do
        if #items >= SEARCH_LIMIT then break end
        if not inGroup or inGroup[it.key] then
          local copy = M.Resolve(it.key, ours)
          copy.displayName = it.displayName
          if not keep or keep(copy) then add(rowFor(copy, startT, pinnedSet)) end
        end
      end
      header = L["Search results"]
      -- the why goes on a note row under the header: one header line with it does not fit a small window
      if #items == 0 then
        header = inGroup and L["No matches in this group"] or L["No matches"]
        note = inGroup and L["Try All watched."] or L["Names may be loading."]
      end
    else
      for _, key in ipairs(list) do
        local item = M.Resolve(key, ours)
        if not keep or keep(item) then add(rowFor(item, startT, pinnedSet)) end
      end
      header = group == "all" and L["Watchlist"] or (groupName(group) or L["Group"])
      if #items == 0 then
        header = #list > 0 and L["Nothing matches the filters"] or (group == "all" and L["Nothing watched yet"] or L["Nothing in this group yet"])
      end
    end
    if #items == 0 and self.pending > 0 then note = L["Details loading."] end
    rows[#rows + 1] = { kind = "header", text = header }
    if note then rows[#rows + 1] = { kind = "note", text = note } end
    if #items == 0 and (searching or #list > 0) then
      local hint = hiddenBy(group, searching, q)
      if hint then rows[#rows + 1] = { kind = "note", text = hint } end
    end
    -- Blackwater (FAL-550): how many of the items have a price there, since most of a watchlist may have none yet
    if mv.ah == "blackwater" and #items > 0 then
      local priced = 0
      for _, it in ipairs(items) do if it.price then priced = priced + 1 end end
      rows[#rows + 1] = { kind = "note", text = priced == 0 and L["No Blackwater prices recorded for these items yet."]
        or L["Blackwater prices for %d of %d items"]:format(priced, #items) }
    end
    if mv.sortKey == "normal" then for _, it in ipairs(items) do ensureValue(it) end end
    if mv.sortKey then sortItems(items, mv.sortKey, mv.sortAsc) end
    -- Other versions of a piece of gear (item level and suffix versions Auctionator prices on their own): a row with some
    -- not on the list yet gets a [+]; opened, they sit right under it with their own price, normal price and units listed.
    -- Versions the list shows as rows of their own are left out; a version the filters drop is left out of an opened row.
    local vmap = M.VariantMap()
    local shown = {}
    for _, it in ipairs(items) do shown[it.key] = true end
    for _, it in ipairs(items) do
      rows[#rows + 1] = it
      local list = variantsOf(vmap, it)
      if list then
        if not self.expanded[it.key] then
          local count = 0
          for _, v in ipairs(list) do if v.key ~= it.key and not shown[v.key] then count = count + 1 end end
          it.nVariants = count > 0 and count or nil
        else
          local n, more, others = 0, 0, 0
          for _, v in ipairs(list) do
            if v.key ~= it.key and not shown[v.key] then
              others = others + 1
              if n >= MAX_VARIANT_ROWS and not keep then
                more = more + 1 -- past the cap only the count matters: no row to build
              else
                local child = M.Resolve(v.key, ours)
                if not keep or keep(child) then
                  if n >= MAX_VARIANT_ROWS then
                    more = more + 1
                  else
                    n = n + 1
                    shown[v.key] = true
                    child.depth = 1
                    history(db, child, startT, extra)
                    rows[#rows + 1] = rowFor(child, startT, pinnedSet)
                  end
                end
              end
            end
          end
          if more > 0 then rows[#rows + 1] = { kind = "note", text = L["Not listed: %s more"]:format(more) } end
          if others > 0 and n + more == 0 then -- the filters drop every version: keep the [+] to close it again, and say why
            rows[#rows + 1] = { kind = "note", text = L["All versions hidden by the filters"] }
          end
          it.nVariants = others > 0 and others or nil
          if others == 0 then self.expanded[it.key] = nil end
        end
      end
    end
    for i, r in ipairs(rows) do r._i = i end
    return rows, #items
  end

  -- Everything the rows depend on; the rows are rebuilt only when it changes (or res:Invalidate()).
  local function watchSig()
    local parts = {}
    for _, g in ipairs(W.Groups(settings())) do parts[#parts + 1] = g.id .. "=" .. table.concat(g.items, ",") end
    return table.concat(parts, ";")
  end

  local function signature()
    local st = UI.state
    return table.concat({ A.Data.version, tostring(A.History.Stamp()), range(), watchSig(), tostring(st.char), tostring(st.house), tostring(st.ah), tostring(st.tag),
      mv.query or "", mv:Group(), tostring(mv.cat), tostring(mv.sub), tostring(mv.fQuality), tostring(mv.fReqMin),
      tostring(mv.fReqMax), tostring(mv.fIlvlMin), tostring(mv.fIlvlMax), tostring(mv.fUsable), tostring(mv.fExact),
      tostring(mv.fOwned), tostring(mv.fSold), mv.fUsable and tostring(R.Viewer().level) or "", tostring(mv.sortKey), tostring(mv.sortAsc), mv.ah, rowH, res.expandRev }, "\031")
  end

  function res:Invalidate() self.sig = nil end

  -- Lists or hides the other versions of the item of row `key`.
  function res:ToggleVariants(key)
    self.expanded[key] = not self.expanded[key] or nil
    self.expandRev = self.expandRev + 1
    mv:Refresh()
  end

  -- Rebuilds when the signature changed. Returns the number of item rows.
  function res:Refresh()
    if not A.DB.ready then return end
    local sig = signature()
    if sig == self.sig and self.rows then return self.count end
    local db, now = A.DB.Get(), time()
    self.ours, self.oursList = M.OurItems(db, now - now % 60)
    local rows, n = self:Build(db, now)
    self.sig, self.count = sig, n
    self:SetRows(rows)
    mv.ours, mv.oursList = self.ours, self.oursList
    return n
  end

  return res
end
