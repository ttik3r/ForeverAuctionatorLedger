-- Journalator-style results list: dark inset, header row with thin separators and
-- sort arrows, striped 24px rows with hover highlight (ScrollBox + DataProvider).
-- Layout idea after Journalator (MIT, TSM-style results listing).
local A = AHLedger
local UI = A.UI

local ROW_H = 24
local HEADER_H = 22
local PAD = 8

local function relayout(list, row)
  if not row.cells then return end
  for i, fs in ipairs(row.cells) do
    fs:ClearAllPoints()
    fs:SetPoint("LEFT", row, "LEFT", list.x[i] or 0, 0)
    fs:SetWidth(math.max(0, (list.w[i] or 0) - PAD))
  end
end

local function showTooltip(list, row)
  local d = row.data
  if not d or not d.itemName or not GameTooltip then return end
  GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
  local shown = d.link and pcall(GameTooltip.SetHyperlink, GameTooltip, d.link)
  if not shown then GameTooltip:SetText(d.itemName) end
  if list.opts and list.opts.onTooltip then list.opts.onTooltip(d, GameTooltip) end
  GameTooltip:Show()
end

local function initRow(list, row, data)
  if not row.cells then
    row.cells = {}
    row.stripe = row:CreateTexture(nil, "BACKGROUND")
    row.stripe:SetAllPoints()
    row.stripe:SetColorTexture(1, 1, 1, 0.05)
    row:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
    local hl = row:GetHighlightTexture()
    if hl then hl:SetVertexColor(1, 1, 1, 0.12) end
    for i, col in ipairs(list.columns) do
      local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
      fs:SetJustifyH(col.align or "LEFT")
      fs:SetWordWrap(false)
      row.cells[i] = fs
    end
    row:SetScript("OnEnter", function(self) showTooltip(list, self) end)
    row:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    row:SetScript("OnClick", function(self)
      if self.data and self.data.link and IsModifiedClick and IsModifiedClick("CHATLINK") then
        pcall(ChatEdit_InsertLink, self.data.link)
      end
    end)
  end
  row.data = data
  row.stripe:SetShown((data._i or 0) % 2 == 1)
  relayout(list, row)
  for i, col in ipairs(list.columns) do row.cells[i]:SetText(col.text(data) or "") end
end

local function updateArrows(list)
  for _, b in ipairs(list.headers) do
    local sorted = b.col.key == list.sortKey
    b.arrow:SetShown(sorted)
    if sorted then
      b.arrow:SetTexCoord(0, 0.5625, list.sortAsc and 0 or 1, list.sortAsc and 1 or 0)
    end
  end
end

local function layoutColumns(list)
  local width = list.content:GetWidth()
  if not width or width <= 0 then return end
  local total = 0
  for _, c in ipairs(list.columns) do total = total + c.weight end
  local x = 0
  for i, c in ipairs(list.columns) do
    local w = math.floor(width * c.weight / total)
    list.x[i], list.w[i] = x, w
    local b = list.headers[i]
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", list.content, "TOPLEFT", x, 0)
    b:SetSize(w, HEADER_H)
    x = x + w
  end
  list.scrollBox:ForEachFrame(function(row) relayout(list, row) end)
end

-- columns: { {key=, title=, weight=, align=, nosort=, firstAsc=, text=function(row)} ... }
-- opts: onSort(key, asc) after a header click; onTooltip(row, tooltip); sortKey, sortAsc;
-- emptyText.
function UI.CreateList(parent, columns, opts)
  opts = opts or {}
  local list = { columns = columns, opts = opts, x = {}, w = {}, headers = {},
    sortKey = opts.sortKey or "t", sortAsc = opts.sortAsc == true }
  local f = CreateFrame("Frame", nil, parent)
  list.frame = f

  -- Dark inset behind header and rows
  local okInset, inset = pcall(CreateFrame, "Frame", nil, f, "InsetFrameTemplate")
  if okInset and inset then
    inset:SetAllPoints(f)
  else
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(); bg:SetColorTexture(0, 0, 0, 0.45)
  end

  -- Content area inside the inset (leaves room for the scroll bar)
  local content = CreateFrame("Frame", nil, f)
  content:SetPoint("TOPLEFT", f, "TOPLEFT", 4, -4)
  content:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -22, 4)
  list.content = content

  local headerBg = content:CreateTexture(nil, "BACKGROUND")
  headerBg:SetPoint("TOPLEFT"); headerBg:SetPoint("TOPRIGHT"); headerBg:SetHeight(HEADER_H)
  headerBg:SetColorTexture(1, 1, 1, 0.08)
  local line = content:CreateTexture(nil, "ARTWORK")
  line:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -HEADER_H)
  line:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, -HEADER_H)
  line:SetHeight(1); line:SetColorTexture(1, 1, 1, 0.2)

  for i, col in ipairs(columns) do
    local b = CreateFrame("Button", nil, content)
    b.col = col
    b:SetNormalFontObject(GameFontNormal)
    b:SetText(col.title)
    local fs = b:GetFontString()
    fs:SetJustifyH(col.align or "LEFT")
    fs:ClearAllPoints()
    fs:SetPoint("LEFT", b, "LEFT", PAD, 0)
    fs:SetPoint("RIGHT", b, "RIGHT", -PAD - 10, 0)
    if not col.nosort then
      b:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
      local hl = b:GetHighlightTexture()
      if hl then hl:SetVertexColor(1, 1, 1, 0.12) end
    end
    if i > 1 then
      local sep = b:CreateTexture(nil, "OVERLAY")
      sep:SetColorTexture(1, 1, 1, 0.2)
      sep:SetWidth(1)
      sep:SetPoint("TOPLEFT", b, "TOPLEFT", 0, -3)
      sep:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 0, 3)
    end
    local arrow = b:CreateTexture(nil, "OVERLAY")
    arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
    arrow:SetSize(9, 8)
    arrow:SetPoint("RIGHT", b, "RIGHT", -4, 0)
    arrow:Hide()
    b.arrow = arrow
    b:SetScript("OnClick", function()
      if col.nosort then return end
      if list.sortKey == col.key then
        list.sortAsc = not list.sortAsc
      else
        list.sortKey = col.key
        list.sortAsc = col.firstAsc == true
      end
      updateArrows(list)
      if opts.onSort then opts.onSort(list.sortKey, list.sortAsc) end
    end)
    list.headers[i] = b
  end

  local scrollBox = CreateFrame("Frame", nil, content, "WowScrollBoxList")
  local scrollBar = CreateFrame("EventFrame", nil, f, "MinimalScrollBar")
  scrollBox:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -HEADER_H - 1)
  scrollBox:SetPoint("BOTTOMRIGHT", content, "BOTTOMRIGHT", 0, 0)
  scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 6, -2)
  scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 6, 2)
  local view = CreateScrollBoxListLinearView()
  view:SetElementExtent(ROW_H)
  view:SetElementInitializer("AHLedgerRowTemplate", function(row, data) initRow(list, row, data) end)
  ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)
  list.scrollBox = scrollBox

  local empty = f:CreateFontString(nil, "OVERLAY", "GameFontDisableLarge")
  empty:SetPoint("CENTER", scrollBox, "CENTER")
  empty:SetText(opts.emptyText or "No records for this filter")
  empty:Hide()
  list.empty = empty

  content:SetScript("OnSizeChanged", function() layoutColumns(list) end)
  updateArrows(list)

  function list:SetRows(rows)
    for i, r in ipairs(rows) do r._i = i end
    self.rows = rows
    self.empty:SetShown(#rows == 0)
    self.scrollBox:SetDataProvider(CreateDataProvider(rows),
      ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition or nil)
    layoutColumns(self)
  end
  return list
end
