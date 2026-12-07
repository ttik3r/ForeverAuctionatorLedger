-- Skinned data table: dark panel, flat uppercase headers with sort arrows, rows with an
-- optional item icon, type badge, sparkline or bar per cell (ScrollBox + DataProvider).
local A = AHLedger
local UI = A.UI
local S = UI.Skin
local C = S.C

-- Header and row heights come from the theme (Skin.Metric "headerH", Skin.RowH) and follow skin and text
-- size changes live (list:Relayout).
local PAD = 8
local MIN_FLEX = 110 -- least room for the flexible columns before the fixed ones shrink
local WHITE = "Interface\\Buttons\\WHITE8X8"

-- A header's title alignment: opts.headerAlign for every header, else its column's align.
local function headAlign(list, col) return list.opts.headerAlign or col.align or "LEFT" end

-- Room for the sort arrow beside a right-aligned or centered title: only the column the list is sorted by shows one.
local function arrowRoom(list, col)
  local a = headAlign(list, col)
  return ((a == "RIGHT" or a == "CENTER") and not col.nosort and col.key == list.sortKey) and 12 or 0
end

-- A centered title's arrow sits right after the text (the title moves left by half the arrow's room, so the pair stays
-- centered); other headers keep it at the right edge.
local function placeArrow(list, b)
  if headAlign(list, b.col) ~= "CENTER" then return end
  local room = arrowRoom(list, b.col)
  local fs = b.fs
  local tw = math.min((fs.GetWrappedWidth or fs.GetStringWidth)(fs) or 0, math.max(0, (b:GetWidth() or 0) - PAD - room))
  b.arrow:ClearAllPoints()
  b.arrow:SetPoint("LEFT", b, "CENTER", tw / 2 - room / 2 + 3, 0)
end

-- Column kinds: "text" (default), "item" (icon + quality name), "badge", "spark", "bar", "button", "edit".
-- col: key, title, weight | width, align, kind, firstAsc, nosort, drop (a fixed column that may hide when the list is
-- too narrow for every column; the highest drop goes first), shown() -> bool (false hides the column: header,
-- cells and width; call list:Reflow() after what it reads changes), text(row) -> string,
-- badge(row) -> kind key, values(row) -> numbers, value(row) -> 0..1 (bar), color (bar: a Skin colour name; default
-- green / orange / red by the value, for rates),
-- button: label(row) -> text (nil hides it), click(row, button), enabled(row) -> bool;
-- edit: value(row) -> text, commit(row, text) after Enter or focus loss, placeholder.
-- A bar cell: the percentage takes the width it needs at this text size (34 px at the stock size), the bar (56 px at
-- most) what is left of the cell.
local function fitBar(cell)
  local fs = cell.fs
  local tw = math.max(34, math.ceil((fs.GetUnboundedStringWidth or fs.GetStringWidth)(fs) or 0) + 2)
  fs:SetWidth(tw)
  cell.bar:SetWidth(math.max(0, math.min(56, (cell.frame:GetWidth() or 0) - tw - 4)))
end

local function relayout(list, row)
  if not row.cells then return end
  local h = list.rowH
  for i, col in ipairs(list.columns) do
    local x, w = list.x[i] or 0, math.max(0, (list.w[i] or 0) - PAD)
    local cell = row.cells[i]
    cell.frame:SetShown(not list.off[i])
    cell.frame:ClearAllPoints()
    cell.frame:SetPoint("LEFT", row, "LEFT", x + (col.align == "RIGHT" and 0 or PAD / 2), 0)
    cell.frame:SetSize(math.max(0, w - (col.align == "RIGHT" and 0 or PAD / 2)), h)
    if cell.icon then cell.icon:SetSize(h - 8, h - 8) end
    if cell.bar then fitBar(cell) end
    if cell.spark then cell.spark:SetHeight(h - 10) end
    if cell.btn then cell.btn:SetHeight(math.min(22, h - 2)) end
    if cell.edit then cell.edit:SetHeight(math.min(cell.edit._skinH or 24, h - 2)) end
  end
end

local function makeCell(list, row, col)
  local cell = { frame = CreateFrame("Frame", nil, row) }
  local f = cell.frame
  local kind = col.kind or "text"
  if kind == "item" then
    local size = list.rowH - 8
    cell.icon = S.Icon(f, size)
    cell.icon:SetPoint("LEFT", f, "LEFT", 0, 0)
    cell.fs = S.Text(f, S.FONT)
    cell.fs:SetPoint("LEFT", cell.icon, "RIGHT", 7, 0)
    cell.fs:SetPoint("RIGHT", f, "RIGHT", 0, 0)
  elseif kind == "badge" then
    cell.badge = S.Badge(f, col.badgeWidth or 64)
    cell.badge:SetPoint("LEFT", f, "LEFT", 0, 0)
  elseif kind == "spark" then
    cell.spark = S.Sparkline(f, math.max(30, (col.width or 90) - 22), list.rowH - 10)
    cell.spark:SetPoint("LEFT", f, "LEFT", 0, 0)
  elseif kind == "bar" then
    cell.bar = S.Bar(f, 56, 6)
    cell.fs = S.Text(f, S.FONT_SMALL, "RIGHT")
    cell.fs:SetPoint("RIGHT", f, "RIGHT", 0, 0)
    cell.fs:SetWidth(34)
    cell.bar:SetPoint("LEFT", f, "LEFT", 0, 0)
  elseif kind == "button" then
    cell.btn = S.Button(f, "", 60, math.min(22, list.rowH - 2), function(b)
      if row.data and col.click then col.click(row.data, b) end
    end)
    cell.btn:SetPoint("LEFT", f, "LEFT", 0, 0)
    cell.btn:SetPoint("RIGHT", f, "RIGHT", -2, 0)
    if col.fill then -- col.fill(data) -> 0..1 or nil: a bar along the button's foot, updated every frame
      cell.fillBar = S.Bar(cell.btn, 60, 3)
      cell.fillBar:SetPoint("BOTTOMLEFT", cell.btn, "BOTTOMLEFT", 2, 2)
      cell.fillBar:SetPoint("BOTTOMRIGHT", cell.btn, "BOTTOMRIGHT", -2, 2)
      cell.fillBar:Hide()
      cell.btn:SetScript("OnUpdate", function()
        local v = row.data and col.fill(row.data)
        cell.fillBar:SetShown(v ~= nil)
        if v then cell.fillBar:SetValue(v, v >= 1 and "green" or "orange") end
      end)
    end
  elseif kind == "edit" then
    cell.edit = S.SearchBox(f, col.placeholder or "")
    cell.edit:SetPoint("LEFT", f, "LEFT", 0, 0)
    cell.edit:SetPoint("RIGHT", f, "RIGHT", -2, 0)
    local function commit()
      local text = cell.edit:GetText()
      if row.data and text ~= cell.shown and col.commit then
        cell.shown = text
        col.commit(row.data, text)
      end
    end
    cell.edit.edit:HookScript("OnEnterPressed", function(e) commit(); e:ClearFocus() end)
    cell.edit.edit:HookScript("OnEditFocusLost", commit)
  else
    cell.fs = S.Text(f, S.FONT, col.align or "LEFT")
    cell.fs:SetPoint("LEFT", f, "LEFT", 0, 0)
    cell.fs:SetPoint("RIGHT", f, "RIGHT", col.align == "RIGHT" and -2 or 0, 0)
  end
  return cell
end

local function fillCell(cell, col, data)
  local kind = col.kind or "text"
  if kind == "item" then
    cell.icon:Set(data.itemID or data.link, data.itemName)
    cell.icon:SetShown(not data.noIcon)
    cell.fs:SetText(col.text and col.text(data) or S.ItemName(data.itemName, data.itemID, data.link))
  elseif kind == "badge" then
    cell.badge:SetKind(col.badge(data))
  elseif kind == "spark" then
    cell.spark:SetData(col.values(data))
  elseif kind == "button" then
    local label = col.label(data)
    cell.btn:SetShown(label ~= nil and label ~= false)
    if label then
      cell.btn:SetLabel(label)
      cell.btn:SetEnabled(col.enabled == nil or col.enabled(data) and true or false)
    end
  elseif kind == "edit" then
    cell.shown = col.value(data) or ""
    cell.edit:SetText(cell.shown)
  elseif kind == "bar" then
    local v = col.value(data)
    cell.bar:SetShown(v ~= nil)
    if v then cell.bar:SetValue(v, col.color) end
    cell.fs:SetText(v and string.format("%.0f%%", v * 100) or S.Color("-", "dim"))
    fitBar(cell)
  else
    cell.fs:SetText(col.text(data) or "")
  end
end

local function showTooltip(list, row)
  local d = row.data
  if not d or not GameTooltip then return end
  local custom = list.opts.onTooltip
  if not d.itemName and not custom then return end
  GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
  if d.itemName then
    local shown = d.link and pcall(GameTooltip.SetHyperlink, GameTooltip, d.link)
    if not shown then GameTooltip:SetText(d.itemName) end
  end
  if custom then custom(d, GameTooltip) end
  GameTooltip:Show()
end

-- True while a chat edit box is open (a shift-click should link the item then).
local function chatBoxActive()
  local get = (ChatFrameUtil and ChatFrameUtil.GetActiveWindow) or ChatEdit_GetActiveWindow
  if not get then return false end
  local ok, w = pcall(get)
  return ok and w ~= nil and w ~= false
end
UI.ChatBoxActive = chatBoxActive

-- A fixed column notes the widest value the rows on screen show when SetRows fills them (list.fit, column width
-- incl. padding), so its value does not truncate while there is room. Measured afresh on every SetRows (a text size
-- change runs one), never while scrolling, so the widths follow the current rows and text size, not their history.
-- A list filled while it had no room on screen (no row drawn) measures the rows it draws later instead. True when
-- the width grew.
local function noteWidth(list, i, col, fs)
  local tw = (fs.GetUnboundedStringWidth or fs.GetStringWidth)(fs) or 0
  if tw <= 0 then return false end
  local need = math.ceil(tw) + (col.align == "RIGHT" and PAD + 2 or PAD + PAD / 2) + 1
  if need <= (list.fit[i] or 0) then return false end
  list.fit[i] = need
  return need > (list.w[i] or 0)
end

local function initRow(list, row, data)
  if not row.cells then
    row.cells = {}
    row.zebra = row:CreateTexture(nil, "BACKGROUND", nil, -1)
    row.zebra:SetAllPoints()
    S.SetColor(row.zebra, C.zebra)
    row.line = row:CreateTexture(nil, "BACKGROUND")
    row.line:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
    row.line:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
    row.line:SetHeight(1)
    S.SetColor(row.line, C.rowline)
    row:SetHighlightTexture(WHITE, "ADD")
    local hl = row:GetHighlightTexture()
    if hl then S.SetColor(hl, C.hi) end
    row.sel = row:CreateTexture(nil, "BACKGROUND")
    row.sel:SetAllPoints(row)
    S.SetColor(row.sel, C.gold, 0.2)
    row.sel:Hide()
    for i, col in ipairs(list.columns) do row.cells[i] = makeCell(list, row, col) end
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnEnter", function(self) showTooltip(list, self) end)
    row:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    row:SetScript("OnClick", function(self, button)
      local d = self.data
      if not d then return end
      local o = list.opts
      if o.onSelect and button ~= "RightButton" then
        -- Ctrl-click toggles the row; Shift-click extends from the last toggled row once there is one
        -- (without it Shift-click keeps opening the item).
        if IsControlKeyDown and IsControlKeyDown() then return o.onSelect(d, "toggle") end
        if IsShiftKeyDown and IsShiftKeyDown() and o.canRange and o.canRange() then return o.onSelect(d, "range") end
      end
      if IsShiftKeyDown and IsShiftKeyDown() and d.itemName and list.opts.onItemOpen
        and not (d.link and chatBoxActive()) then
        list.opts.onItemOpen(d)
      elseif d.link and IsModifiedClick and IsModifiedClick("CHATLINK") then
        pcall(ChatEdit_InsertLink, d.link)
      elseif list.opts.onClick then
        list.opts.onClick(d, button, self)
      end
    end)
  end
  row.data = data
  row:SetHeight(list.rowH)
  row.zebra:SetShown(data._i ~= nil and data._i % 2 == 0)
  row.sel:SetShown(list.opts.isSelected ~= nil and list.opts.isSelected(data) == true)
  relayout(list, row)
  local measure, grew = list.filling or list.fitLate, false
  if list.filling then list.drawn = true end
  for i, col in ipairs(list.columns) do
    local cell = row.cells[i]
    fillCell(cell, col, data)
    if measure and col.width and (col.kind or "text") == "text" then grew = noteWidth(list, i, col, cell.fs) or grew end
  end
  if grew and not list.filling then list:Reflow() end
end

local function updateArrows(list)
  for _, b in ipairs(list.headers) do
    local sorted = b.col.key == list.sortKey and not b.col.nosort
    b.arrow:SetShown(sorted)
    b.fs:SetPoint("RIGHT", b, "RIGHT", -(PAD / 2) - arrowRoom(list, b.col), 0)
    placeArrow(list, b)
    local c = sorted and C.gold or C.muted
    b.fs:SetTextColor(c[1], c[2], c[3])
    b.arrow:SetVertexColor(C.gold[1], C.gold[2], C.gold[3])
    if sorted then
      b.arrow:SetTexCoord(0, 0.5625, list.sortAsc and 0 or 1, list.sortAsc and 1 or 0)
    end
  end
end

-- A header title wraps to at most two lines while every word fits its column (a hyphenated word that does not fit
-- breaks after its hyphen). Above the normal text size it steps down towards the normal size until it does; a word
-- still wider than the column shows on one truncated line instead of running into its neighbours. Measured again
-- only when the column width or the text size changes.
local function fitHeader(list, b, w)
  local room = w - PAD - arrowRoom(list, b.col)
  local path, size, flags = S.Fonts.label:GetFont()
  local offset = math.max(0, S.textOffset or 0)
  local key = room .. ":" .. tostring(size) .. ":" .. offset
  if b._fitKey == key then return end
  b._fitKey = key
  local title = (b.col.title or ""):upper()
  local m = list.measure
  local function fits(word) m:SetText(word); return (m:GetStringWidth() or 0) <= room end
  local function try()
    local text, wrap = {}, true
    for word in title:gmatch("%S+") do
      local piece = word
      if not fits(piece) then
        for part in piece:gmatch("[^%-]+%-?") do wrap = wrap and fits(part) end
        piece = piece:gsub("%-", "-\n")
      end
      text[#text + 1] = piece
    end
    -- greedy line count: a third line would grow the header past what its neighbours and the rows below leave
    local lines, line = 1, nil
    for word in title:gmatch("%S+") do
      local try = line and (line .. " " .. word) or word
      if line and not fits(try) then lines, line = lines + 1, word else line = try end
    end
    return wrap and lines <= 2 and (table.concat(text, " "):gsub("\n ", "\n")) or nil
  end
  local floor = math.max(8, size - offset)
  local s, text = size, nil
  m:SetFontObject(S.Fonts.label)
  text = try()
  while not text and path and s > floor do
    s = s - 1
    m:SetFont(path, s, flags or "")
    text = try()
  end
  if s == size then b.fs:SetFontObject(S.Fonts.label) else b.fs:SetFont(path, s, flags or "") end
  b.fs:SetWordWrap(text ~= nil)
  b:SetText(text or title)
end

-- The widths a header needs at the current text size: its widest word, and its widest piece once hyphenated
-- words break after the hyphen, and the title on two lines (padding and the sort arrow included).
local function headerNeed(list, b)
  local _, size = S.Fonts.label:GetFont()
  local arrow = arrowRoom(list, b.col)
  if b._needSize ~= size or b._needArrow ~= arrow then
    b._needArrow = arrow
    local m, extra = list.measure, PAD + arrow + 1
    m:SetFontObject(S.Fonts.label)
    local word, part = 0, 0
    for w in (b.col.title or ""):upper():gmatch("%S+") do
      m:SetText(w); word = math.max(word, m:GetStringWidth() or 0)
      for p in w:gmatch("[^%-]+%-?") do m:SetText(p); part = math.max(part, m:GetStringWidth() or 0) end
    end
    -- the least width puts the title on two lines: the better of the places to break it between words
    local words = {}
    for w in (b.col.title or ""):upper():gmatch("%S+") do words[#words + 1] = w end
    if #words > 2 then
      local best
      for k = 1, #words - 1 do
        m:SetText(table.concat(words, " ", 1, k)); local a = m:GetStringWidth() or 0
        m:SetText(table.concat(words, " ", k + 1)); local z = m:GetStringWidth() or 0
        best = math.min(best or math.huge, math.max(a, z))
      end
      part = math.max(part, best)
    end
    b._needSize, b._word, b._part = size, math.ceil(word + extra), math.ceil(part + extra)
  end
  return b._word, b._part
end

-- Fixed widths are for the normal text size and grow with the text (S.textOffset points over the base font).
local function textScale()
  local _, size = S.Fonts.base:GetFont()
  size = size or 12
  return size / math.max(1, size - (S.textOffset or 0))
end

-- Fixed columns get, in order of what fits next to MIN_FLEX px (opts.minFlex) for the flexible columns (the item
-- name): their preferred width (the stock width grown with the text, the whole header words, the widest value
-- shown); something between that and their needed width (header pieces, the widest value; a bar or sparkline down
-- to 70% of its width); above the normal text size, the needed width with the columns that have col.drop
-- hidden (highest first, never the sorted column); the needed width with the flexible columns down to half their
-- room; something between that and the least width (the header pieces: values truncate); the least widths scaled
-- down.
local function sumOn(list, t)
  local n = 0
  for i = 1, #list.columns do
    if not list.off[i] and t[i] then n = n + t[i] end
  end
  return n
end

local function layoutColumns(list)
  local width = list.content:GetWidth()
  if not width or width <= 0 then return end
  local sc, grown = textScale(), (S.textOffset or 0) > 0
  local cols, pref, need, least, wOf = list.columns, list.pref, list.need, list.least, list.wOf
  local flex = false
  for i, c in ipairs(cols) do
    pref[i], need[i], least[i], wOf[i] = nil, nil, nil, nil
    list.off[i] = c.shown ~= nil and not c.shown()
    if not list.off[i] then
      if c.width then
        local word, part = headerNeed(list, list.headers[i])
        local base, fit = math.floor(c.width * sc + 0.5), list.fit[i]
        pref[i] = math.max(base, word, fit or 0)
        -- a bar or a sparkline draws in less room; a text value needs its width
        least[i] = part
        need[i] = math.max(part, fit or ((c.kind == "bar" or c.kind == "spark") and math.floor(base * 0.7) or base))
      else
        flex = true
      end
    end
  end
  local minFlex = flex and math.floor((list.opts.minFlex or MIN_FLEX) * sc + 0.5) or 0
  local room = width - minFlex
  -- above the normal text size, hide the droppable columns (highest col.drop first, never the one the list is sorted
  -- by) while even the least widths do not fit
  while grown and sumOn(list, need) > room do
    local worst
    for i, c in ipairs(cols) do
      if not list.off[i] and c.drop and c.key ~= list.sortKey and (not worst or c.drop > cols[worst].drop) then worst = i end
    end
    if not worst then break end
    list.off[worst] = true
  end
  -- then the flexible columns give up to half of their least room
  local sn = sumOn(list, need)
  if sn > room then room = math.min(width - math.floor(minFlex / 2), sn) end
  local sp, sl = sumOn(list, pref), sumOn(list, least)
  for i = 1, #cols do
    local p = pref[i]
    if p and not list.off[i] then
      if sp <= room then wOf[i] = p
      elseif sn <= room then wOf[i] = need[i] + math.floor((p - need[i]) * (room - sn) / math.max(1, sp - sn))
      elseif sl <= room then wOf[i] = least[i] + math.floor((need[i] - least[i]) * (room - sl) / math.max(1, sn - sl))
      else wOf[i] = math.floor(least[i] * math.max(0, room) / sl) end
    end
  end
  local weights = 0
  for i, c in ipairs(cols) do if not list.off[i] and not c.width then weights = weights + (c.weight or 1) end end
  local free = math.max(0, width - sumOn(list, wOf))
  -- a flexible column keeps room for its header's widest word before the others share what is left; a floor taken
  -- shrinks the others' shares, so look again until none is short
  local floorOf = list.floorOf
  for i = 1, #cols do floorOf[i] = nil end
  local short = true
  while short do
    short = false
    for i, c in ipairs(cols) do
      if not list.off[i] and not c.width and not floorOf[i] then
        local share = free * (c.weight or 1) / math.max(1, weights)
        local word = headerNeed(list, list.headers[i])
        if share < word then
          floorOf[i] = word
          free, weights, short = math.max(0, free - word), weights - (c.weight or 1), true
        end
      end
    end
  end
  local x = 0
  for i, c in ipairs(cols) do
    local w = c.width and wOf[i] or floorOf[i] or math.floor(free * (c.weight or 1) / math.max(1, weights))
    if list.off[i] then w = 0 end
    list.x[i], list.w[i] = x, w
    local b = list.headers[i]
    b:SetShown(not list.off[i])
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", list.content, "TOPLEFT", x, 0)
    b:SetSize(w, list.headerH)
    if not list.off[i] then fitHeader(list, b, w); placeArrow(list, b) end
    x = x + w
  end
  -- The header grows to fit a title that wraps to two lines (a compact theme keeps 6 px of air around it);
  -- it never shrinks below the theme's height, so the normal text size keeps its look.
  local compact = S.theme.layout and S.theme.layout.headerH
  local needH = S.Metric("headerH")
  for i, b in ipairs(list.headers) do
    if not list.off[i] then needH = math.max(needH, math.ceil(b.fs:GetStringHeight() or 0) + (compact and 6 or 0)) end
  end
  if needH ~= list.headerH then
    list.headerH = needH
    for _, b in ipairs(list.headers) do b:SetHeight(needH) end
    list.placeHeader()
  end
  list.scrollBox:ForEachFrame(function(row) relayout(list, row) end)
end

-- opts: onSort(key, asc) after a header click; onClick(row, button, rowFrame); onSelect(row, "toggle"|"range") on
-- Ctrl-click / Shift-click (after canRange() says a range start exists) with isSelected(row) for the highlight; onItemOpen(row) on Shift-click of an item row
-- (without an open chat box); onTooltip(row, tooltip);
-- sortKey, sortAsc; emptyText; rowH (default 28; the theme may scale it, Skin.RowH); headerAlign ("CENTER" centers
-- every header title over its column; default: each column's align).
function UI.CreateList(parent, columns, opts)
  opts = opts or {}
  local list = { columns = columns, opts = opts, x = {}, w = {}, off = {}, fit = {}, headers = {}, baseH = opts.rowH or 28,
    pref = {}, need = {}, least = {}, wOf = {}, floorOf = {}, -- layoutColumns' scratch, reused
    sortKey = opts.sortKey or "t", sortAsc = opts.sortAsc == true }
  list.rowH, list.headerH = S.RowH(list.baseH), S.Metric("headerH")
  local f = S.Panel(parent)
  list.frame = f
  f.list = list

  local content = CreateFrame("Frame", nil, f)
  content:SetPoint("TOPLEFT", f, "TOPLEFT", 6, -3)
  content:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 3)
  list.content = content

  local line = content:CreateTexture(nil, "ARTWORK")
  line:SetHeight(1)
  S.SetColor(line, C.gold, 0.28)
  list.measure = content:CreateFontString(nil, "OVERLAY") -- header word widths (fitHeader)
  list.measure:SetFontObject(S.Fonts.label)
  list.measure:Hide()

  for i, col in ipairs(columns) do
    local b = CreateFrame("Button", nil, content)
    b.col = col
    b.fs = UI.Skin.ButtonText(b, UI.Skin.Fonts.label, (col.title or ""):upper())
    b.fs:SetJustifyH(headAlign(list, col))
    b.fs:SetWordWrap(true)
    b.fs:SetMaxLines(2)
    b.fs:ClearAllPoints()
    b.fs:SetPoint("LEFT", b, "LEFT", PAD / 2, 0)
    b.fs:SetTextColor(C.muted[1], C.muted[2], C.muted[3])
    if not col.nosort then
      b:SetHighlightTexture(WHITE, "ADD")
      local hl = b:GetHighlightTexture()
      if hl then hl:SetVertexColor(1, 1, 1, 0.06) end
    end
    local arrow = b:CreateTexture(nil, "OVERLAY")
    arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
    arrow:SetSize(8, 7)
    arrow:SetPoint("RIGHT", b, "RIGHT", -3, 0)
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
      if opts.onSort then opts.onSort(list.sortKey, list.sortAsc) else layoutColumns(list) end
    end)
    list.headers[i] = b
  end

  local scrollBox = CreateFrame("Frame", nil, content, "WowScrollBoxList")
  local scrollBar = CreateFrame("EventFrame", nil, f, "MinimalScrollBar")
  function list.placeHeader()
    line:ClearAllPoints()
    line:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -list.headerH)
    line:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, -list.headerH)
    scrollBox:ClearAllPoints()
    scrollBox:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -list.headerH - 1)
    scrollBox:SetPoint("BOTTOMRIGHT", content, "BOTTOMRIGHT", 0, 0)
  end
  list.placeHeader()
  scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 4, -2)
  scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 4, 2)
  local view = CreateScrollBoxListLinearView()
  view:SetElementExtent(list.rowH)
  view:SetElementInitializer("AHLedgerRowTemplate", function(row, data) initRow(list, row, data) end)
  ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)
  list.scrollBox = scrollBox

  local empty = S.Text(f, S.FONT_DISABLE, "CENTER")
  empty:SetPoint("LEFT", scrollBox, "LEFT", 12, 0) -- a long message wraps inside the list instead of running past its edges
  empty:SetPoint("RIGHT", scrollBox, "RIGHT", -12, 0)
  empty:SetWordWrap(true)
  empty:SetText(opts.emptyText or "No records for this filter")
  empty:Hide()
  list.empty = empty

  content:SetScript("OnSizeChanged", function() layoutColumns(list) end)
  updateArrows(list)

  function list:SetSort(key, asc) self.sortKey, self.sortAsc = key, asc == true; updateArrows(self); layoutColumns(self) end
  -- Repaint the selection highlight of the visible rows (opts.isSelected(row) -> bool).
  function list:RefreshSelection()
    self.scrollBox:ForEachFrame(function(row)
      if row.sel then row.sel:SetShown(row.data ~= nil and self.opts.isSelected ~= nil and self.opts.isSelected(row.data) == true) end
    end)
  end
  -- Lay the columns out again (a column's shown() answer changed).
  function list:Reflow() layoutColumns(self) end
  function list:SetEmptyText(t) self.empty:SetText(t) end
  -- Row and header heights and column widths for the current theme and text size; rows already shown are redrawn.
  function list:Relayout()
    local rowH, headerH = S.RowH(self.baseH), S.Metric("headerH")
    updateArrows(self)
    if rowH ~= self.rowH or headerH ~= self.headerH then
      self.rowH, self.headerH = rowH, headerH
      view:SetElementExtent(rowH)
      self.placeHeader()
    end
    if self.rows then self:SetRows(self.rows) else layoutColumns(self) end
  end
  S.OnRelayout(function() list:Relayout() end)
  function list:SetRows(rows)
    for i, r in ipairs(rows) do r._i = i end
    self.rows = rows
    self.empty:SetShown(#rows == 0)
    for i in pairs(self.fit) do self.fit[i] = nil end
    self.filling, self.drawn = true, false -- the rows on screen note their widths; one layout after
    self.scrollBox:SetDataProvider(CreateDataProvider(rows),
      ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition or nil)
    self.filling, self.fitLate = false, not self.drawn and #rows > 0
    layoutColumns(self)
  end
  -- Scroll the first row with pred(row) true into view; returns that row (nil: none).
  function list:ScrollTo(pred)
    for i, r in ipairs(self.rows or {}) do
      if pred(r) then
        local sb = self.scrollBox
        if sb.ScrollToElementDataIndex then sb:ScrollToElementDataIndex(i)
        elseif sb.SetScrollPercentage then sb:SetScrollPercentage(#self.rows > 1 and (i - 1) / (#self.rows - 1) or 0) end
        return r
      end
    end
  end
  return list
end
