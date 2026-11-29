-- Sortable scrolling list: header buttons + ScrollBox/DataProvider rows.
local A = AHLedger
local UI = A.UI

local ROW_H = 20
local HEADER_H = 20
local PAD = 6

local function relayout(list, row)
  if not row.cells then return end
  for i, fs in ipairs(row.cells) do
    fs:ClearAllPoints()
    fs:SetPoint("LEFT", row, "LEFT", list.x[i] or 0, 0)
    fs:SetWidth(math.max(0, (list.w[i] or 0) - PAD))
  end
end

local function initRow(list, row, data)
  if not row.cells then
    row.cells = {}
    for i, col in ipairs(list.columns) do
      local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      fs:SetJustifyH(col.align or "LEFT")
      fs:SetWordWrap(false)
      row.cells[i] = fs
    end
    row:SetScript("OnEnter", function(self)
      local d = self.data
      if d and d.link and GameTooltip then
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if not pcall(GameTooltip.SetHyperlink, GameTooltip, d.link) then GameTooltip:Hide() end
      end
    end)
    row:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    row:SetScript("OnClick", function(self)
      if self.data and self.data.link and IsModifiedClick and IsModifiedClick("CHATLINK") then
        pcall(ChatEdit_InsertLink, self.data.link)
      end
    end)
  end
  row.data = data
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
  local width = list.frame:GetWidth()
  if not width or width <= 0 then return end
  local total = 0
  for _, c in ipairs(list.columns) do total = total + c.weight end
  local x = 0
  for i, c in ipairs(list.columns) do
    local w = math.floor(width * c.weight / total)
    list.x[i], list.w[i] = x, w
    local b = list.headers[i]
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", list.frame, "TOPLEFT", x, 0)
    b:SetSize(w, HEADER_H)
    x = x + w
  end
  list.scrollBox:ForEachFrame(function(row) relayout(list, row) end)
end

-- columns: { {key=, title=, weight=, align=, text=function(row)} ... }
-- opts.onSort(key, asc) is called after a header click.
function UI.CreateList(parent, columns, opts)
  local list = { columns = columns, x = {}, w = {}, headers = {}, sortKey = "t", sortAsc = false }
  local f = CreateFrame("Frame", nil, parent)
  list.frame = f

  for i, col in ipairs(columns) do
    local b = CreateFrame("Button", nil, f)
    b.col = col
    b:SetNormalFontObject(GameFontNormalSmall or GameFontNormal)
    b:SetText(col.title)
    local fs = b:GetFontString()
    fs:SetJustifyH(col.align or "LEFT")
    fs:ClearAllPoints()
    fs:SetPoint("LEFT", b, "LEFT", 2, 0)
    fs:SetPoint("RIGHT", b, "RIGHT", -14, 0)
    b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    local arrow = b:CreateTexture(nil, "OVERLAY")
    arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
    arrow:SetSize(9, 8)
    arrow:SetPoint("RIGHT", b, "RIGHT", -3, 0)
    arrow:Hide()
    b.arrow = arrow
    b:SetScript("OnClick", function()
      if list.sortKey == col.key then
        list.sortAsc = not list.sortAsc
      else
        list.sortKey = col.key
        list.sortAsc = col.firstAsc == true
      end
      updateArrows(list)
      if opts and opts.onSort then opts.onSort(list.sortKey, list.sortAsc) end
    end)
    list.headers[i] = b
  end

  local scrollBox = CreateFrame("Frame", nil, f, "WowScrollBoxList")
  local scrollBar = CreateFrame("EventFrame", nil, f, "MinimalScrollBar")
  scrollBox:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -HEADER_H - 2)
  scrollBox:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 0)
  scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 4, 0)
  scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 4, 0)
  local view = CreateScrollBoxListLinearView()
  view:SetElementExtent(ROW_H)
  view:SetElementInitializer("AHLedgerRowTemplate", function(row, data) initRow(list, row, data) end)
  ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)
  list.scrollBox = scrollBox

  local empty = f:CreateFontString(nil, "OVERLAY", "GameFontDisableLarge")
  empty:SetPoint("CENTER", scrollBox, "CENTER")
  empty:SetText("No records for this filter")
  empty:Hide()
  list.empty = empty

  f:SetScript("OnSizeChanged", function() layoutColumns(list) end)
  updateArrows(list)

  function list:SetRows(rows)
    self.empty:SetShown(#rows == 0)
    self.scrollBox:SetDataProvider(CreateDataProvider(rows),
      ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition or nil)
    layoutColumns(self)
  end
  return list
end
