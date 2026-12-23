-- Skinned data table: dark panel, flat uppercase headers with sort arrows, rows with an
-- optional item icon, type badge, sparkline or bar per cell (ScrollBox + DataProvider).
local A = FAL
local L = A.L
local UI = A.UI
local S = UI.Skin
local C = S.C

-- Header and row heights come from the theme (Skin.Metric "headerH", Skin.RowH) and follow skin and text
-- size changes live (list:Relayout).
local PAD = 8
local MIN_FLEX = 110 -- least room for the flexible columns before the fixed ones shrink
local WHITE = "Interface\\Buttons\\WHITE8X8"

-- Room for the sort arrow beside a right-aligned title: only the column the list is sorted by shows one.
local function arrowRoom(list, col)
  return (col.align == "RIGHT" and not col.nosort and col.key == list.sortKey) and 12 or 0
end

-- Columns the player sizes, hides and orders (lists with opts.id): drag a header's right edge, right-click a header for
-- the column menu (show, hide and drag columns; Reset columns). Saved in settings.columns[id] = { w = { [col key] = px
-- at the normal text size }, hide = { [col key] = true }, order = { col keys, left to right } }. An item column always
-- shows.
local GRIP = 8
local function colKey(c, i) return c.key or tostring(i) end
local function locked(c) return c.kind == "item" end
local function colStore(list, make)
  local id = list.opts.id
  if not id or not A.DB.ready then return nil end
  local st = UI.Settings()
  if not st.columns then
    if not make then return nil end
    st.columns = {}
  end
  local s = st.columns[id]
  if not s and make then s = { w = {}, hide = {} }; st.columns[id] = s end
  return s
end

-- The column indices in display order (list.seq): the saved order's keys that still exist, then each column it does
-- not name right after the column before it in the page's order. Rebuilt when the saved order table changes.
local function columnSeq(list, saved)
  local order = saved and saved.order
  if list.seq and list.seqFrom == order then return list.seq end
  local cols, seq, at = list.columns, {}, {}
  if order then
    local byKey = {}
    for i, c in ipairs(cols) do byKey[colKey(c, i)] = i end
    for _, k in ipairs(order) do
      local i = byKey[k]
      if i and not at[i] then seq[#seq + 1] = i; at[i] = true end
    end
  end
  for i = 1, #cols do
    if not at[i] then
      local p = 0
      for n, v in ipairs(seq) do if v == i - 1 then p = n; break end end
      table.insert(seq, p + 1, i)
      at[i] = true
    end
  end
  list.seq, list.seqFrom = seq, order
  return seq
end

-- Column kinds: "text" (default), "item" (icon + quality name), "badge", "spark", "bar", "button", "edit", "choice".
-- col: key, title, weight | width, align, kind, firstAsc, nosort, drop (a fixed column that may hide when the list is
-- too narrow for every column; the highest drop goes first), shown() -> bool (false hides the column: header,
-- cells and width; call list:Reflow() after what it reads changes), text(row) -> string, short(row) -> the shorter
-- text a text cell shows when text's does not fit its width (a flexible column: "Ysmera +2" for "Ysmera, Cassiel +1"),
-- badge(row) -> kind key, values(row) -> numbers, value(row) -> 0..1 (bar), color (bar: a Skin colour name; default
-- green / orange / red by the value, for rates),
-- button: label(row) -> text (nil hides it), click(row, button), enabled(row) -> bool;
-- edit: value(row) -> text, commit(row, text) after Enter or focus loss, placeholder (a text, or a function of the row);
-- choice: a dropdown of choices = { { value, text }, ... } with choice(row) -> the picked value and pick(row, value), and
-- an edit box beside it (the edit fields above) while editShown(row) is true; the dropdown takes the whole cell otherwise.
-- A row with row.span = a column key (a divider line) draws that column's cell up to the row's end, over the cells
-- right of it. An item column with col.flush starts the text of a row with row.noIcon at the cell's left edge (the icon's
-- room is not kept), for a column that mixes item rows with plain text.
-- A row with row.childOf = another row of the list sits under it: its item cell is tabbed once, and it takes its row's
-- zebra shade (the pair reads as one), so the page keeps it right after that row.
-- A bar cell: the percentage takes the width it needs at this text size (34 px at the stock size), the bar (56 px at
-- most) what is left of the cell.
local function fitBar(cell)
  local fs = cell.fs
  local tw = math.max(34, math.ceil((fs.GetUnboundedStringWidth or fs.GetStringWidth)(fs) or 0) + 2)
  fs:SetWidth(tw)
  cell.bar:SetWidth(math.max(0, math.min(56, (cell.frame:GetWidth() or 0) - tw - 4)))
end

-- A list whose item names may be long (list:SetTall) draws its rows two text lines tall, an item name wrapping to a
-- second line instead of being cut: at least two lines of the base font and 8 px.
local function rowHeight(list)
  local h = S.RowH(list.baseH)
  if list.tall then
    local _, size = S.Fonts.base:GetFont()
    h = math.max(h, 2 * math.ceil(size or 12) + 8)
  end
  return h
end

-- The room the flexible columns keep (the item name): opts.minFlex, or opts.tallMinFlex while the rows are two lines tall.
local function flexMin(list)
  return list.tall and list.opts.tallMinFlex or list.opts.minFlex or MIN_FLEX
end

-- A text cell's text: col.text, or col.short when that does not fit the cell (measured again on each relayout).
local function setText(cell, col, data)
  cell.fs:SetText(col.text(data) or "")
  if not col.short then return end
  local w = cell.fs:GetWidth() or 0
  if w > 0 and (cell.fs:GetUnboundedStringWidth() or 0) > w then cell.fs:SetText(col.short(data) or "") end
end

local function relayout(list, row)
  if not row.cells then return end
  local h = list.rowH
  local spanI, endX -- the spanning cell's column, and the right edge of the rightmost column shown
  if row.data and row.data.span then
    endX = 0
    for i, col in ipairs(list.columns) do
      if not list.off[i] then
        endX = math.max(endX, (list.x[i] or 0) + (list.w[i] or 0))
        if col.key == row.data.span then spanI = i end
      end
    end
  end
  local spanX = spanI and (list.x[spanI] or 0)
  for i, col in ipairs(list.columns) do
    local x, w = list.x[i] or 0, math.max(0, (list.w[i] or 0) - PAD)
    if i == spanI then w = math.max(0, endX - x - PAD) end
    local cell = row.cells[i]
    cell.frame:SetShown(not list.off[i] and not (spanX and x > spanX))
    cell.frame:ClearAllPoints()
    cell.frame:SetPoint("LEFT", row, "LEFT", x + (col.align == "RIGHT" and 0 or PAD / 2), 0)
    cell.frame:SetSize(math.max(0, w - (col.align == "RIGHT" and 0 or PAD / 2)), h)
    if col.short and row.data then setText(cell, col, row.data) end
    if cell.icon then
      local icon = (list.tall and S.RowH(list.baseH) or h) - 8 -- two lines tall, the icon stays the size of a one-line row's
      cell.icon:SetSize(icon, icon)
      -- a row with row.childOf (the row it belongs to) is tabbed once: its icon starts one icon width in
      local tab = row.data and row.data.childOf and icon or 0
      if cell.tab ~= tab then
        cell.tab = tab
        cell.icon:ClearAllPoints()
        cell.icon:SetPoint("LEFT", cell.frame, "LEFT", tab, 0)
      end
      cell.fs:SetWordWrap(list.tall == true)
      cell.fs:SetMaxLines(list.tall and 2 or 0)
    end
    if cell.bar then fitBar(cell) end
    if cell.spark then cell.spark:SetHeight(h - 10) end
    if cell.btn then cell.btn:SetHeight(math.min(S.theme.btnH, h - 2)) end
    if cell.edit then cell.edit:SetHeight(math.min(cell.edit._skinH or 24, h - 2)) end
    if cell.dd then cell.dd.frame:SetHeight(math.min(S.theme.btnH, h - 2)) end
  end
end

-- A cell's edit box commits its text after Enter or when it loses focus, unless it is as it was shown.
local function hookEdit(cell, row, col)
  local function commit()
    local text = cell.edit:GetText()
    if row.data and text ~= cell.shown and col.commit then
      cell.shown = text
      col.commit(row.data, text)
    end
  end
  cell.edit.edit:HookScript("OnEnterPressed", function(e) commit(); e:ClearFocus() end)
  cell.edit.edit:HookScript("OnEditFocusLost", commit)
end

-- The least room an edit box beside a choice's dropdown keeps (a "12g 50s" amount at the normal text size); a longer
-- amount, or a larger text, gets the room its text needs (the box's and the edit's insets on both sides included).
local CHOICE_EDIT_W = 58

-- Sets a choice cell up for its row: the dropdown with the picked choice, and the edit box beside it, or alone.
-- Returns the room (px, padding included) the cell needs.
local function placeChoice(cell, col, data)
  local dd = cell.dd
  dd.Update()
  local b = dd.frame
  local fs = b.fs
  local full = math.ceil((fs.GetUnboundedStringWidth or fs.GetStringWidth)(fs) or 0) + 2 * b.padSide
  local edit = col.editShown(data)
  b:ClearAllPoints()
  b:SetPoint("LEFT", cell.frame, "LEFT", 0, 0)
  cell.edit:SetShown(edit)
  if edit then
    local room = CHOICE_EDIT_W
    local shown = cell.shown or ""
    if shown == "" then shown = cell.edit.edit.placeholder:GetText() or "" end -- the example an empty box shows
    if shown ~= "" then
      local m = cell.measure
      if not m then m = S.Text(cell.frame, S.FONT); m:Hide(); cell.measure = m end
      m:SetText(shown)
      room = math.max(room, math.ceil((m.GetUnboundedStringWidth or m.GetStringWidth)(m) or 0) + 30)
    end
    b:SetWidth(full)
    cell.edit:ClearAllPoints()
    cell.edit:SetPoint("LEFT", b, "RIGHT", 4, 0)
    cell.edit:SetPoint("RIGHT", cell.frame, "RIGHT", -2, 0)
    return full + 4 + room + 2
  end
  b:SetPoint("RIGHT", cell.frame, "RIGHT", -2, 0)
  return full + 2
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
    -- a row button: the theme height, never taller than its row
    cell.btn = S.Button(f, "", 60, math.min(S.theme.btnH, list.rowH - 2), function(b)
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
    hookEdit(cell, row, col)
  elseif kind == "choice" then
    cell.dd = S.Dropdown(f, { width = 56, items = function() return col.choices end,
      get = function() return row.data and col.choice(row.data) end,
      set = function(v) if row.data then col.pick(row.data, v) end end })
    cell.edit = S.SearchBox(f, "")
    hookEdit(cell, row, col)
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
    if col.flush then
      local flush = data.noIcon == true
      if cell.flush ~= flush then
        cell.flush = flush
        cell.fs:ClearAllPoints()
        if flush then cell.fs:SetPoint("LEFT", cell.frame, "LEFT", 0, 0) else cell.fs:SetPoint("LEFT", cell.icon, "RIGHT", 7, 0) end
        cell.fs:SetPoint("RIGHT", cell.frame, "RIGHT", 0, 0)
      end
    end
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
  elseif kind == "choice" then
    cell.shown = col.value(data) or ""
    cell.edit:SetText(cell.shown)
    local hint = col.placeholder
    cell.edit.edit.placeholder:SetText(type(hint) == "function" and hint(data) or hint or "")
    cell.need = placeChoice(cell, col, data)
  elseif kind == "bar" then
    local v = col.value(data)
    cell.bar:SetShown(v ~= nil)
    if v then cell.bar:SetValue(v, col.color) end
    cell.fs:SetText(v and string.format("%.0f%%", v * 100) or (col.empty and col.empty(data)) or S.Color("-", "dim"))
    fitBar(cell)
  else
    setText(cell, col, data)
  end
end

local function showTooltip(list, row)
  local d = row.data
  if not d or not GameTooltip then return end
  local custom = list.opts.onTooltip
  if not d.itemName and not custom then return end
  local tip = S.Tip(row, "ANCHOR_RIGHT")
  if d.itemName then
    local shown = d.link and A.Tooltip.OwnRow(GameTooltip.SetHyperlink, GameTooltip, d.link)
    if not shown then tip:Title(d.itemName) end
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

-- A fixed column notes the widest value its drawn rows show (list.fit, column width incl. padding), so its value does
-- not truncate while there is room. SetRows starts afresh (a text size change runs one), so the widths follow the
-- current rows and text size, not their history; a row drawn later (scrolled into view, or a list filled while it had
-- no room on screen) adds its values and lays the columns out again when a width grew. True when the width grew.
local function noteWidth(list, i, col, fs, pad)
  local tw = (fs.GetUnboundedStringWidth or fs.GetStringWidth)(fs) or 0
  if tw <= 0 then return false end
  local need = math.ceil(tw) + (pad or (col.align == "RIGHT" and PAD + 2 or PAD + PAD / 2)) + 1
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
      -- a right-click on an item row opens the shared item menu (UI.AddItemEntries); a list with a menu of its own
      -- (ownMenu) builds it from the same entries in its onClick
      if button == "RightButton" and not o.ownMenu and type(d.itemID) == "number" then
        if GameTooltip then GameTooltip:Hide() end
        return UI.OpenItemMenu(self, d.itemID, type(d.itemName) == "string" and d.itemName or nil,
          o.menuExtra and function(root) o.menuExtra(root, d) end or nil)
      end
      -- an item box with focus (Mass buy, the Sniper's Add box) takes a shift-clicked item before the row acts
      if button ~= "RightButton" and (UI.TakeItemClick(d.link) or UI.TakeItemClick(d.itemID)) then return end
      if o.onSelect and button ~= "RightButton" then
        -- Ctrl-click toggles the row; Shift-click extends from the last toggled row once there is one
        if IsControlKeyDown and IsControlKeyDown() then return o.onSelect(d, "toggle") end
        if IsShiftKeyDown and IsShiftKeyDown() and o.canRange and o.canRange() then return o.onSelect(d, "range") end
      end
      if d.link and chatBoxActive() and IsModifiedClick and IsModifiedClick("CHATLINK") then
        pcall((ChatFrameUtil and ChatFrameUtil.InsertLink) or ChatEdit_InsertLink, d.link)
      elseif button ~= "RightButton" and UI.SearchItemClick(d.link or d.itemID, d.itemName) then
        return -- Shift-click with the AH open: the item on Auctionator's Shopping tab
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
  local grew = false
  for i, col in ipairs(list.columns) do
    local cell = row.cells[i]
    fillCell(cell, col, data)
    if col.width and (col.kind or "text") == "text" then grew = noteWidth(list, i, col, cell.fs) or grew
    elseif col.width and col.kind == "button" and cell.btn:IsShown() then
      -- the label (a Sniper Confirm names the units and the exact price) plus the button's 12 px text margins and
      -- the cell's 2 px inset
      grew = noteWidth(list, i, col, cell.btn.fs, 26) or grew
    elseif col.width and col.kind == "choice" then
      -- the dropdown's label (and the edit box beside it) plus the cell's padding
      local need = math.ceil(cell.need + PAD + PAD / 2) + 1
      if need > (list.fit[i] or 0) then
        list.fit[i] = need
        grew = need > (list.w[i] or 0) or grew
      end
    end
  end
  if grew and not list.filling then list:Reflow() end
end

local function updateArrows(list)
  for _, b in ipairs(list.headers) do
    local sorted = b.col.key == list.sortKey and not b.col.nosort
    b.arrow:SetShown(sorted)
    b.fs:SetPoint("RIGHT", b, "RIGHT", -(PAD / 2) - arrowRoom(list, b.col), 0)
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
-- to 70% of its width); above the normal text size (at any size with opts.dropAnySize), the needed width with the
-- columns that have col.drop hidden (highest first, never the sorted column); the needed width with the flexible
-- columns down to half their room; something between that and the least width (the header pieces: values truncate;
-- col.minWidth px, grown with the text, for a column whose header is no measure of its content, such as an untitled
-- button); the least widths scaled down.
local function sumOn(list, t)
  local n = 0
  for i = 1, #list.columns do
    if not list.off[i] and t[i] then n = n + t[i] end
  end
  return n
end

local function layoutColumns(list)
  local width = list.content:GetWidth()
  if not width or width <= 0 then
    -- No room yet (built hidden, rect not resolved): the client sends OnSizeChanged only on a size change, so a list
    -- shown at the size it already reported never hears of it (FAL-124: a blank feed with no headers). Try again each
    -- frame it is on screen until it has a width.
    list.waitWidth = list.waitWidth or function(content)
      if (content:GetWidth() or 0) > 0 then content:SetScript("OnUpdate", nil); layoutColumns(list) end
    end
    list.content:SetScript("OnUpdate", list.waitWidth)
    return
  end
  local sc, grown = textScale(), (S.textOffset or 0) > 0
  local cols, pref, need, least, wOf, cw = list.columns, list.pref, list.need, list.least, list.wOf, list.cw
  local saved = colStore(list)
  local sw, sh = saved and saved.w, saved and saved.hide
  local flex = false
  for i, c in ipairs(cols) do
    pref[i], need[i], least[i], wOf[i] = nil, nil, nil, nil
    local k = colKey(c, i)
    list.off[i] = (c.shown ~= nil and not c.shown()) or (sh ~= nil and sh[k] == true and not locked(c))
    local uw = sw and sw[k]
    cw[i] = uw or c.width -- a dragged width makes a flexible column fixed
    if not list.off[i] then
      if uw then
        -- the width the player dragged (grown with the text), never below the header's pieces
        local _, part = headerNeed(list, list.headers[i])
        local base = math.max(part, math.floor(uw * sc + 0.5))
        pref[i], need[i], least[i] = base, base, part
      elseif c.width then
        local word, part = headerNeed(list, list.headers[i])
        if c.minWidth then
          local m = math.floor(c.minWidth * sc + 0.5)
          word, part = math.max(word, m), math.max(part, m)
        end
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
  local minFlex = flex and math.floor(flexMin(list) * sc + 0.5) or 0
  local room = width - minFlex
  -- above the normal text size (any size with opts.dropAnySize), hide the droppable columns (highest col.drop first,
  -- never the one the list is sorted by) while even the least widths do not fit
  local dropping = grown or list.opts.dropAnySize
  while dropping and sumOn(list, need) > room do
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
  for i, c in ipairs(cols) do if not list.off[i] and not cw[i] then weights = weights + (c.weight or 1) end end
  local free = math.max(0, width - sumOn(list, wOf))
  -- a flexible column keeps room for its header's widest word before the others share what is left; a floor taken
  -- shrinks the others' shares, so look again until none is short
  local floorOf = list.floorOf
  for i = 1, #cols do floorOf[i] = nil end
  local short = true
  while short do
    short = false
    for i, c in ipairs(cols) do
      if not list.off[i] and not cw[i] and not floorOf[i] then
        local share = free * (c.weight or 1) / math.max(1, weights)
        local word = headerNeed(list, list.headers[i])
        if share < word then
          floorOf[i] = word
          free, weights, short = math.max(0, free - word), weights - (c.weight or 1), true
        end
      end
    end
  end
  -- with no flexible column showing (every one dragged or hidden), the last column takes the room left over
  local seq = columnSeq(list, saved)
  local lastOn = 0
  for _, i in ipairs(seq) do if not list.off[i] then lastOn = i end end
  local x = 0
  for _, i in ipairs(seq) do
    local c = cols[i]
    local w = cw[i] and wOf[i] or floorOf[i] or math.floor(free * (c.weight or 1) / math.max(1, weights))
    if list.off[i] then w = 0 elseif i == lastOn and weights == 0 then w = w + free end
    list.x[i], list.w[i] = x, w
    local b = list.headers[i]
    b:SetShown(not list.off[i])
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", list.content, "TOPLEFT", x, 0)
    b:SetSize(w, list.headerH)
    if not list.off[i] then fitHeader(list, b, w) end
    if b.grip then b.grip:SetShown(not list.off[i] and i ~= lastOn) end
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

-- Back to the list's own sort (opts.sortKey / sortAsc): after the sorted column is hidden, and on Reset columns.
local function resetSort(list)
  list.sortKey, list.sortAsc = list.opts.sortKey or "t", list.opts.sortAsc == true
  updateArrows(list)
  if list.opts.onSort then list.opts.onSort(list.sortKey, list.sortAsc) end
end

local function cursorX(list) return (GetCursorPosition()) / list.content:GetEffectiveScale() end

local function stopDrag(list)
  local d = list.drag
  if not d then return end
  list.drag = nil
  d.grip:SetScript("OnUpdate", nil)
  d.grip.line:Hide()
end

-- Dragging the edge right of column i moves the border between it and the next shown column j: a fixed column i
-- takes the width; a flexible i next to a fixed j gives it to j, so the flexible columns keep filling the list; two
-- flexible columns: i becomes fixed at the width dragged.
local function startDrag(list, i, grip)
  local j, past
  for _, k in ipairs(columnSeq(list, colStore(list))) do
    if past and not list.off[k] then j = k; break end
    if k == i then past = true end
  end
  local s = j and colStore(list, true)
  if not s then return end
  local t, sign = i, 1
  if not list.cw[i] and list.cw[j] then t, sign = j, -1 end
  local _, part = headerNeed(list, list.headers[t])
  local d = { grip = grip, sign = sign, x0 = cursorX(list), w0 = list.w[t], min = part, key = colKey(list.columns[t], t) }
  list.drag = d
  grip.line:Show()
  grip:SetScript("OnUpdate", function()
    if not IsMouseButtonDown("LeftButton") then return stopDrag(list) end
    local w = math.max(d.min, d.w0 + d.sign * (cursorX(list) - d.x0))
    local base = math.floor(w / textScale() + 0.5)
    if s.w[d.key] ~= base then s.w[d.key] = base; layoutColumns(list) end
  end)
end

-- Right-click on a header: the column menu, a row per column the player can arrange (titled, not hidden by the page
-- itself) in the list's order, then Reset columns. A row's box shows or hides its column (an item column always
-- shows: its box stays ticked, dimmed); the grip at its right (three bars) drags the column to another place, and the
-- list follows while it moves. The last column showing stays; hiding the sorted column sorts the list its own way.
-- Escape (out of combat: UI.SetKeyboard), a click outside the menu or the list hiding closes it.
local pop
local MENU_GRIP = 22 -- width of a row's drag grip

-- Move menu entry `from` to place `to`: the menu's columns trade places in the list's order, the columns it does not
-- show keep theirs.
local function moveEntry(list, entries, from, to)
  local s = colStore(list, true)
  if not s then return end
  table.insert(entries, to, table.remove(entries, from))
  local listed, order, n = {}, {}, 0
  for _, k in ipairs(entries) do listed[k] = true end
  for _, k in ipairs(columnSeq(list, s)) do
    if listed[k] then n = n + 1; k = entries[n] end
    order[#order + 1] = colKey(list.columns[k], k)
  end
  s.order = order
  layoutColumns(list)
end

local function paintGrip(r, lit)
  local c = lit and C.gold or C.muted
  for _, t in ipairs(r.bars) do S.SetColor(t, c, lit and 1 or 0.8) end
end

local function paintRow(r)
  local list, i = pop.list, r.col
  local c, s = list.columns[i], colStore(list)
  local on = locked(c) or not (s and s.hide[colKey(c, i)])
  S.SetColor(r.box.bg, C.field)
  r.tick:SetShown(on)
  S.SetColor(r.tick, C.gold, locked(c) and 0.45 or 1)
  local t = (on and not locked(c)) and C.text or C.muted
  r.fs:SetTextColor(t[1], t[2], t[3])
  local dragged = pop.drag ~= nil and pop.drag.col == i
  S.SetColor(r.drag, C.gold, 0.18)
  r.drag:SetShown(dragged)
  paintGrip(r, dragged)
end

-- Row k shows menu entry k.
local function placeRows()
  for k, r in ipairs(pop.rows) do
    local i = pop.entries[k]
    r:SetShown(i ~= nil)
    if i then
      r.col = i
      r:SetText(pop.list.columns[i].title)
      paintRow(r)
    end
  end
end

local function stopMove()
  if not pop.drag then return end
  pop.drag = nil
  placeRows()
end

-- While a grip is held: the entry goes to the row under the cursor.
local function moveStep()
  local d = pop.drag
  if not IsMouseButtonDown("LeftButton") then return stopMove() end
  local top = pop.rows[1]:GetTop()
  if not top then return end
  local _, cy = GetCursorPosition()
  cy = cy / pop:GetEffectiveScale()
  local to = math.max(1, math.min(#pop.entries, math.floor((top - cy) / pop.rh) + 1))
  if to ~= d.at then
    moveEntry(pop.list, pop.entries, d.at, to)
    d.at = to
    placeRows()
  end
end

local function newRow(k)
  local r = CreateFrame("Button", nil, pop)
  r._ahlOwnText = true
  r:RegisterForClicks("LeftButtonUp")
  r:SetHighlightTexture(WHITE, "ADD")
  local hl = r:GetHighlightTexture()
  if hl then hl:SetVertexColor(1, 1, 1, 0.06) end
  r.drag = r:CreateTexture(nil, "BACKGROUND")
  r.drag:SetAllPoints()
  r.drag:Hide()
  r.box = CreateFrame("Frame", nil, r)
  r.box:SetSize(14, 14)
  r.box:SetPoint("LEFT", r, "LEFT", 10, 0)
  r.box.bg = r.box:CreateTexture(nil, "BACKGROUND")
  r.box.bg:SetAllPoints()
  S.Border(r.box, C.fieldEdge)
  r.tick = r.box:CreateTexture(nil, "ARTWORK")
  r.tick:SetPoint("TOPLEFT", r.box, "TOPLEFT", 3, -3)
  r.tick:SetPoint("BOTTOMRIGHT", r.box, "BOTTOMRIGHT", -3, 3)
  r.fs = S.ButtonText(r, S.Fonts.base, "")
  r.fs:ClearAllPoints()
  r.fs:SetPoint("LEFT", r.box, "RIGHT", 6, 0)
  r.fs:SetJustifyH("LEFT")
  local g = CreateFrame("Frame", nil, r)
  g:SetPoint("TOPRIGHT", r, "TOPRIGHT", -4, 0)
  g:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -4, 0)
  g:SetWidth(MENU_GRIP)
  g:EnableMouse(true)
  r.grip, r.bars = g, {}
  for n = 1, 3 do
    local t = g:CreateTexture(nil, "ARTWORK")
    t:SetSize(10, 2)
    t:SetPoint("CENTER", g, "CENTER", 0, (2 - n) * 4)
    r.bars[n] = t
  end
  g:SetScript("OnEnter", function() paintGrip(r, true) end)
  g:SetScript("OnLeave", function() if not pop.drag then paintGrip(r, false) end end)
  g:SetScript("OnMouseDown", function(_, button)
    if button ~= "LeftButton" then return end
    pop.drag = { col = r.col, at = k }
    placeRows()
  end)
  g:SetScript("OnMouseUp", stopMove)
  r:SetScript("OnClick", function()
    pop.list:ToggleColumn(r.col)
    placeRows()
  end)
  return r
end

local function buildMenu()
  pop = CreateFrame("Frame", "FALColumnMenu", UIParent)
  pop:SetFrameStrata("FULLSCREEN_DIALOG")
  pop:SetFrameLevel(10)
  pop:SetClampedToScreen(true)
  pop:EnableMouse(true)
  pop:Hide()
  pop.panel = S.Panel(pop, { bg = C.dialog, tex = true })
  pop.panel:SetAllPoints(pop)
  pop.panel:SetFrameLevel(pop:GetFrameLevel() - 1)
  pop.title = S.Label(pop, L["Columns"])
  pop.title:SetPoint("TOPLEFT", pop, "TOPLEFT", 10, -8)
  pop.rows = {}
  pop.line = S.Divider(pop)
  pop.reset = CreateFrame("Button", nil, pop)
  pop.reset:RegisterForClicks("LeftButtonUp")
  pop.reset:SetHighlightTexture(WHITE, "ADD")
  local hl = pop.reset:GetHighlightTexture()
  if hl then hl:SetVertexColor(1, 1, 1, 0.06) end
  pop.reset.fs = S.ButtonText(pop.reset, S.Fonts.base, L["Reset columns"])
  pop.reset.fs:ClearAllPoints()
  pop.reset.fs:SetPoint("LEFT", pop.reset, "LEFT", 10, 0)
  pop.reset:SetScript("OnClick", function()
    local list = pop.list
    pop:Hide()
    list:ResetColumns()
  end)
  pop:SetScript("OnShow", function(self)
    self:RegisterEvent("GLOBAL_MOUSE_DOWN")
    UI.SetKeyboard(self, true)
  end)
  pop:SetScript("OnHide", function(self)
    self:UnregisterEvent("GLOBAL_MOUSE_DOWN")
    UI.SetKeyboard(self, false)
    self.drag, self.list = nil, nil
  end)
  pop:SetScript("OnEvent", function(self) if not self:IsMouseOver() then self:Hide() end end)
  pop:SetScript("OnUpdate", function(self)
    if not (self.list and self.list.frame:IsVisible()) then return self:Hide() end
    if self.drag then moveStep() end
  end)
  pop:SetScript("OnKeyDown", function(self, key)
    local esc = key == "ESCAPE"
    if UI.SetPropagate(self, not esc) and esc then self:Hide() end
  end)
  S.OnRelayout(function() pop:Hide() end) -- its sizes are taken once per open
end

local function textWidth(fs) return math.ceil((fs.GetUnboundedStringWidth or fs.GetStringWidth)(fs) or 0) end

-- Opens the menu for list at the cursor.
local function columnMenu(list)
  if not pop then buildMenu() end
  pop:Hide()
  local entries = {}
  for _, i in ipairs(columnSeq(list, colStore(list))) do
    local c = list.columns[i]
    if c.title and c.title ~= "" and (c.shown == nil or c.shown()) then entries[#entries + 1] = i end
  end
  pop.list, pop.entries, pop.drag = list, entries, nil
  local rh = S.theme.btnH or 22
  pop.rh = rh
  local top = 8 + math.ceil(pop.title:GetStringHeight() or 12) + 6
  local w = math.max(150, textWidth(pop.title) + 20, textWidth(pop.reset.fs) + 20)
  for k, i in ipairs(entries) do
    local r = pop.rows[k] or newRow(k)
    pop.rows[k] = r
    r:SetText(list.columns[i].title)
    w = math.max(w, 10 + 14 + 6 + textWidth(r.fs) + 12 + MENU_GRIP + 4)
  end
  for k, r in ipairs(pop.rows) do
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", pop, "TOPLEFT", 0, -top - (k - 1) * rh)
    r:SetSize(w, rh)
  end
  local y = top + #entries * rh + 5
  pop.line:ClearAllPoints()
  pop.line:SetPoint("TOPLEFT", pop, "TOPLEFT", 8, -y)
  pop.line:SetPoint("TOPRIGHT", pop, "TOPLEFT", w - 8, -y)
  pop.reset:ClearAllPoints()
  pop.reset:SetPoint("TOPLEFT", pop, "TOPLEFT", 0, -y - 4)
  pop.reset:SetSize(w, rh)
  local t = C.text
  pop.reset.fs:SetTextColor(t[1], t[2], t[3])
  pop:SetSize(w, y + 4 + rh + 6)
  local x, cy = GetCursorPosition()
  local sc = UIParent:GetEffectiveScale()
  pop:ClearAllPoints()
  pop:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / sc + 2, cy / sc - 2)
  placeRows()
  pop:Show()
end

-- The click of an item row that only shows the item (FAL-480): the item peek, the Market helper drawer. A right-click
-- opens the item menu (the list's default).
function UI.PeekRow(d)
  if d.itemID then UI.PeekItem(d.itemID) end
end

-- The click of an item row of a tool whose rows go on a shopping list (Disenchant, Vendor, Crates): a click peeks at the
-- item, Shift-click runs act(row data), the list's old click (with the AH open the list searches the item instead,
-- UI.SearchItemClick). Shift-click never opens the Market page.
function UI.ActionRowClick(act)
  return function(d)
    if IsShiftKeyDown and IsShiftKeyDown() then return act(d) end
    UI.PeekRow(d)
  end
end

-- opts: id (a stable name, e.g. "activity.feed": the player can size, hide and order its columns, saved under it);
-- onSort(key, asc) after a header click; onClick(row, button, rowFrame); onSelect(row, "toggle"|"range") on
-- Ctrl-click / Shift-click (after canRange() says a range start exists) with isSelected(row) for the highlight; onTooltip(row, tooltip); ownMenu: onClick opens the row's right-click menu itself (every other
-- list opens the shared item menu, UI.OpenItemMenu, on a right-click of a row with an itemID; menuExtra(root, row) adds
-- entries of the list's own after the shared ones);
-- sortKey, sortAsc; emptyText; emptyHint() supplies the empty text's reason line or nil; emptyAction = { text, run } is the
-- empty state's button (clear what the reason names, "Show all"), shown only while emptyHint() gives a reason;
-- rowH (default 28; the theme may scale it, Skin.RowH); minFlex (MIN_FLEX); tallMinFlex (minFlex while list:SetTall(true)
-- holds the rows two lines tall); dropAnySize:
-- col.drop columns hide at every text size, not only above the normal one (a list whose fixed columns can outgrow it).
-- col.tip: what the column's figure means, a tooltip on its header.
function UI.CreateList(parent, columns, opts)
  opts = opts or {}
  local list = { columns = columns, opts = opts, x = {}, w = {}, off = {}, fit = {}, headers = {}, baseH = opts.rowH or 28,
    pref = {}, need = {}, least = {}, wOf = {}, floorOf = {}, cw = {}, -- layoutColumns' scratch, reused
    sortKey = opts.sortKey or "t", sortAsc = opts.sortAsc == true }
  list.rowH, list.headerH = rowHeight(list), S.Metric("headerH")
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
    b.fs:SetJustifyH(col.align or "LEFT")
    b.fs:SetWordWrap(true)
    b.fs:SetMaxLines(2)
    b.fs:ClearAllPoints()
    b.fs:SetPoint("LEFT", b, "LEFT", PAD / 2, 0)
    b.fs:SetTextColor(C.muted[1], C.muted[2], C.muted[3])
    if col.tip then
      b:SetScript("OnEnter", function(self)
        local tip = S.Tip(self, "ANCHOR_TOP")
        if tip then tip:Title(col.title or ""):Line(col.tip, "white", true):Show() end
      end)
      b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    end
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
    if opts.id then b:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    b:SetScript("OnClick", function(self, button)
      if button == "RightButton" then return columnMenu(list) end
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
  -- Grips on the header borders (opts.id lists): above the headers, half over each side of the border.
  if opts.id then
    for i, b in ipairs(list.headers) do
      local g = CreateFrame("Frame", nil, content)
      g:SetPoint("TOPLEFT", b, "TOPRIGHT", -GRIP / 2, 0)
      g:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", GRIP / 2, 0)
      g:SetFrameLevel(b:GetFrameLevel() + 2)
      g:EnableMouse(true)
      g.line = g:CreateTexture(nil, "OVERLAY")
      g.line:SetWidth(1)
      g.line:SetPoint("TOP", g, "TOP", 0, -3)
      g.line:SetPoint("BOTTOM", g, "BOTTOM", 0, 3)
      S.SetColor(g.line, C.gold, 0.7)
      g.line:Hide()
      g:SetScript("OnEnter", function() g.line:Show() end)
      g:SetScript("OnLeave", function() if not list.drag then g.line:Hide() end end)
      g:SetScript("OnMouseDown", function(_, button) if button == "LeftButton" then startDrag(list, i, g) end end)
      g:SetScript("OnMouseUp", function() stopDrag(list) end)
      g:Hide()
      b.grip = g
    end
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
  view:SetElementInitializer("FALRowTemplate", function(row, data) initRow(list, row, data) end)
  ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)
  list.scrollBox = scrollBox

  local empty = S.Empty(f, scrollBox) -- centred in the rows' area; a long message wraps inside it instead of running past the list's edges
  list.emptyBase = opts.emptyText or L["No records for this filter"]
  empty:SetText(list.emptyBase)
  list.empty = empty

  content:SetScript("OnSizeChanged", function() layoutColumns(list) end)
  updateArrows(list)

  function list:SetSort(key, asc) self.sortKey, self.sortAsc = key, asc == true; updateArrows(self); layoutColumns(self) end
  -- Hide or show column i (the column menu); the last column showing stays, an item column never hides.
  function list:ToggleColumn(i)
    local c, s = self.columns[i], colStore(self, true)
    if not s or locked(c) then return end
    local k = colKey(c, i)
    if s.hide[k] then
      s.hide[k] = nil
    else
      local on = 0
      for j = 1, #self.columns do if not self.off[j] then on = on + 1 end end
      if on <= 1 then return end
      s.hide[k] = true
      if c.key == self.sortKey then resetSort(self) end
    end
    layoutColumns(self)
  end
  -- Every column back to the page's widths, order and shown, the list back to its own sort.
  function list:ResetColumns()
    local st = self.opts.id and A.DB.ready and UI.Settings()
    if st and st.columns then st.columns[self.opts.id] = nil end
    resetSort(self)
    layoutColumns(self)
  end
  -- Repaint the selection highlight of the visible rows (opts.isSelected(row) -> bool).
  function list:RefreshSelection()
    self.scrollBox:ForEachFrame(function(row)
      if row.sel then row.sel:SetShown(row.data ~= nil and self.opts.isSelected ~= nil and self.opts.isSelected(row.data) == true) end
    end)
  end
  -- Lay the columns out again (a column's shown() answer changed).
  function list:Reflow() layoutColumns(self) end
  -- The frame width that shows the columns on at their needed width (layoutColumns: header pieces, the widest value
  -- the rows on screen showed) next to opts.minFlex px for the flexible ones, for a page that can give the list room.
  -- Above the normal text size (any size with opts.dropAnySize) only the columns without col.drop count: the list
  -- hides those rather than ask for room.
  function list:NeedWidth()
    local grown, n, flex = (S.textOffset or 0) > 0 or self.opts.dropAnySize, 0, false
    for i, c in ipairs(self.columns) do
      if not self.off[i] and not (grown and c.drop) then
        if self.need[i] then n = n + self.need[i] else flex = true end
      end
    end
    local minFlex = flex and math.floor(flexMin(self) * textScale() + 0.5) or 0
    return n + minFlex + math.max(0, (self.frame:GetWidth() or 0) - (self.content:GetWidth() or 0))
  end
  -- The empty state: the base line, under it the page's reason (SetEmptyText) and the one from opts.emptyHint() (what
  -- hides the rows, UI.FilterHint), and with a hint the button of opts.emptyAction.
  function list:ShowEmptyText()
    local hint = self.opts.emptyHint and self.opts.emptyHint()
    local act = hint and self.opts.emptyAction
    local reason = self.emptyReason
    if hint then reason = reason and (reason .. "\n" .. hint) or hint end
    self.empty:SetText(self.emptyBase, reason)
    self.empty:SetAction(act and act.text, act and act.run)
  end
  -- t: the line; reason: the smaller line under it (why the list is empty, what to change), or nil.
  function list:SetEmptyText(t, reason) self.emptyBase, self.emptyReason = t, reason; self:ShowEmptyText() end
  -- Row and header heights and column widths for the current theme and text size; rows already shown are redrawn.
  function list:Relayout()
    local rowH, headerH = rowHeight(self), S.Metric("headerH")
    updateArrows(self)
    if rowH ~= self.rowH or headerH ~= self.headerH then
      self.rowH, self.headerH = rowH, headerH
      view:SetElementExtent(rowH)
      self.placeHeader()
    end
    if self.rows then self:SetRows(self.rows) else layoutColumns(self) end
  end
  S.OnRelayout(function() list:Relayout() end)
  -- Two text lines per row (an item name wraps) or one; call before SetRows, which draws the rows at the new height.
  function list:SetTall(tall)
    tall = tall == true
    if tall == self.tall then return end
    self.tall = tall
    self.rowH = rowHeight(self)
    view:SetElementExtent(self.rowH)
  end
  -- The frame height that shows n whole rows, or, with no rows, the whole empty state (glyph, text, button) when that
  -- is taller. The content sits 3 px inside the top and bottom.
  function list:Need(n)
    local body = n * self.rowH
    if #(self.rows or {}) == 0 and self.empty:IsShown() then body = math.max(body, math.ceil(self.empty:GetHeight() or 0) + 8) end
    return self.headerH + body + 6
  end
  function list:SetRows(rows)
    local n = 0
    for _, r in ipairs(rows) do
      if not r.childOf then n = n + 1 end
      r._i = n
    end
    self.rows = rows
    if #rows == 0 then self:ShowEmptyText() end
    self.empty:SetShown(#rows == 0)
    for i in pairs(self.fit) do self.fit[i] = nil end
    self.filling = true -- the rows on screen note their widths; one layout after
    self.scrollBox:SetDataProvider(CreateDataProvider(rows),
      ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition or nil)
    self.filling = false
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
