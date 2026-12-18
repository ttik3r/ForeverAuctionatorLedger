-- Stats page: master-detail. A list of sections on the left (icon, name, headline number), the
-- selected section in depth on the right: Overview (grid), Gold flow (money, waterfall), Postings, Failed postings, Records,
-- Characters; the extra ones (incl. When to post) live in StatsExtra.lua. The list is grouped under small header rows. Numbers come from Stats.Compute; headlines and the waterfall from Stats.Headline /
-- Stats.Waterfall. The selected section is remembered in settings.statsSection. "By item" is the wide
-- per-item table: while it is open the section list shrinks to an icon rail so the table gets the room.
local A = FAL
local UI = A.UI
local S = UI.Skin
local C = S.C
local U = A.Util
local Q, M = A.Query, A.Market
-- Looked up per call so the module is not captured at load.
local ST = setmetatable({}, { __index = function(_, k) return A.Stats[k] end })

local LEFT_W = 230
local RAIL_W = 58 -- section list width while By item is open
local SPARK_DAYS = 30
local LIST_ROW = 36
local GAP = 6
local PAD = 12
local ROW = 20
local MAX_CHAR_ROWS = 12
local MIN_LIST_ROW = 20
local HEADER_ROW = 18 -- group header row in the section list
local MIN_LIST_ROWS = 5 -- rows a section's list shows at least; the section scrolls instead of giving it less
local WHITE = "Interface\\Buttons\\WHITE8X8"

local function tint(text, name) return S.Color(text, name) end
local function out(v) return v and v > 0 and tint(U.CoinsShort(v), "red") or tint("0", "dim") end
local function inn(v) return v and v > 0 and tint(U.CoinsShort(v), "green") or tint("0", "dim") end
local function dash() return tint("-", "dim") end
local function plural(n, one, many) return n .. " " .. (n == 1 and one or many) end

local function duration(sec)
  if not sec then return dash() end
  if sec < 90 then return A.L["%ss"]:format(sec) end
  if sec < 5400 then return A.L["%d min"]:format(math.floor(sec / 60 + 0.5)) end
  if sec < 129600 then return A.L["%.1fh"]:format(sec / 3600) end
  return A.L["%.1fd"]:format(sec / 86400)
end

-- What each section's list figure is: the second line of its tooltip (a section's own text, see ExtraHead, wins).
local HEAD_GLOSS = {
  overview = A.L["AH net in this range"],
  records = A.L["Your biggest single sale"],
  money = A.L["Net gold in this range, all sources"],
  fees = A.L["Fees paid: AH cut, lost deposits and cancel fees"],
  losses = A.L["Deposits lost on failed postings"],
  results = A.L["Gold per week the top suggested change would save, or the value of the aged stock"],
  listings = A.L["Sale rate: the share of resolved units that sold"],
  tts = A.L["Median time from posting to sale"],
  items = A.L["Items traded in this range"],
  tags = A.L["Tags you made"],
  capital = A.L["Value of the stock you hold, after the AH cut"],
  chars = A.L["Net worth now of the characters listed"],
  buyers = A.L["Different players who bought from you"],
  flips = A.L["Profit of the flips in this range"],
  crafts = A.L["Profit per hour of crafting"],
  blackwater = A.L["Median price premium on Blackwater"],
  phases = A.L["Price change of the watched item that moved most around your marker: median close, the week after against the week before"],
}

local function rateColor(rate) return rate and (rate >= 0.5 and "green" or rate >= 0.25 and "orange" or "red") or "gold" end

-- Horizontal span bar: track plus a fill from fraction a to z. bar:Set(a, z, colourName)
local function span(parent, h)
  local b = CreateFrame("Frame", nil, parent)
  b:SetHeight(h)
  b.track = b:CreateTexture(nil, "BACKGROUND")
  b.track:SetAllPoints()
  S.SetColor(b.track, C.text, 0.07)
  b.fill = b:CreateTexture(nil, "ARTWORK")
  b.a, b.z = 0, 0
  local function apply()
    local w = b:GetWidth()
    -- no width yet (or squeezed to none): no fill; OnSizeChanged draws it once the bar has room
    if not w or w <= 0 then return b.fill:Hide() end
    local x1, x2 = w * b.a, w * b.z
    b.fill:ClearAllPoints()
    b.fill:SetPoint("TOPLEFT", b, "TOPLEFT", x1, 0)
    b.fill:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", x1, 0)
    b.fill:SetWidth(math.max(1, x2 - x1))
    b.fill:SetShown(x2 > x1)
  end
  b:SetScript("OnSizeChanged", apply)
  function b:Set(a, z, colorName)
    self.a, self.z = math.max(0, math.min(1, a)), math.max(0, math.min(1, z))
    S.SetColor(self.fill, C[colorName] or C.green)
    apply()
  end
  return b
end

local function separator(row)
  local l = row:CreateTexture(nil, "BACKGROUND")
  l:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
  l:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
  l:SetHeight(1)
  S.SetColor(l, C.rowline)
  return l
end

-- Section heading (S.Heading, no rule) at y in parent.
local function subheading(parent, text, x, y)
  local fs = S.Heading(parent, text, "section", { rule = false })
  fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x or 0, -(y or 0))
  return fs
end

-- Wrapped text across section `s` in a frame as tall as the text plus `gap`: at the top of `s`, under the frame
-- `under`, or at the foot of `s` (under = "foot", the gap above the text). Anchor what follows (or what ends above
-- a foot) to the frame, so a text that wraps to more lines (narrow window, big text) pushes it instead of
-- covering it. block:SetText(t); an empty block is 1 px.
local function textBlock(s, font, under, gap)
  local b = CreateFrame("Frame", nil, s)
  if under == "foot" then
    b:SetPoint("BOTTOMLEFT", s, "BOTTOMLEFT", 0, 0)
    b:SetPoint("BOTTOMRIGHT", s, "BOTTOMRIGHT", 0, 0)
  else
    b:SetPoint("TOPLEFT", under or s, under and "BOTTOMLEFT" or "TOPLEFT", 0, 0)
    b:SetPoint("TOPRIGHT", under or s, under and "BOTTOMRIGHT" or "TOPRIGHT", 0, 0)
  end
  b:SetHeight(1)
  local fs = S.Text(b, font or S.FONT_DISABLE_SMALL, "LEFT")
  fs:SetWordWrap(true)
  fs:SetPoint("TOPLEFT", b, "TOPLEFT", 2, under == "foot" and -gap or 0)
  fs:SetPoint("RIGHT", b, "RIGHT", -2, 0)
  b.text = fs
  local function fit()
    local t = fs:GetText()
    b:SetHeight(t and t ~= "" and math.ceil(fs:GetStringHeight() or 0) + gap or 1)
  end
  b:SetScript("OnSizeChanged", fit)
  S.OnTextSize(fit)
  function b:SetText(t) fs:SetText(t); fit() end
  return b
end

-- A row of small text at least `base` tall: the theme's height, and never under the text's line plus 4 px.
local function rowFor(base)
  local _, size = S.Fonts.small:GetFont()
  return math.max(S.RowH(base, S.Fonts.small), math.ceil((size or 10) * 1.2) + 4)
end

-- Label / value rows with separators inside `parent` from y. defs { key, label, indent }. The label ends 8 px before
-- its value and wraps when both do not fit on one line (a narrow pane, a big text size): its row grows.
-- Returns rows by key, the height used, and fit(newY), which places the rows again (after new values, a new width or
-- text size; from newY when given) and returns the new height used.
local function kvRows(parent, defs, y)
  local rows, order = {}, {}
  for _, d in ipairs(defs) do
    local r = CreateFrame("Frame", nil, parent)
    separator(r)
    r.value = S.Text(r, S.FONT_SMALL, "RIGHT")
    r.value:SetPoint("RIGHT", r, "RIGHT", -2, 0)
    r.value:SetWordWrap(false)
    r.label = S.Text(r, S.FONT_SMALL, "LEFT", d.indent and C.dim or C.muted)
    r.label:SetPoint("LEFT", r, "LEFT", 2 + (d.indent or 0), 0)
    r.label:SetPoint("RIGHT", r.value, "LEFT", -8, 0)
    r.label:SetWordWrap(true)
    r.label:SetText(d.label)
    rows[d.key] = r
    order[#order + 1] = r
  end
  local function fit(newY)
    if type(newY) == "number" then y = newY end
    local yy = y
    for _, r in ipairs(order) do
      local h = math.max(rowFor(ROW), math.ceil(r.label:GetStringHeight() or 0) + 6)
      r:SetHeight(h)
      r:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -yy)
      r:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, -yy)
      yy = yy + h
    end
    return yy
  end
  parent:HookScript("OnSizeChanged", fit)
  S.OnTextSize(fit)
  return rows, fit(), fit
end

function UI.CreateStatsPage(parent, ctx)
  local page = { sections = {}, rows = {} }
  local f = CreateFrame("Frame", nil, parent)
  page.frame = f

  -- ## Left: section list (tone 2) --------------------------------------------
  local left = S.Panel(f, { role = "side" })
  left:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  left:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
  left:SetWidth(LEFT_W)
  -- The rows scroll when the window is too short for them at their floor height (the minimum window at the largest
  -- text size): every group header stays, the wheel brings the rest into view.
  local railScroll = CreateFrame("ScrollFrame", nil, left)
  railScroll:SetAllPoints(left)
  page.railScroll = railScroll
  local railBody = CreateFrame("Frame", nil, railScroll)
  railBody:SetSize(1, 1)
  railScroll:SetScrollChild(railBody)
  railScroll:SetScript("OnSizeChanged", function(_, w) railBody:SetWidth(w) end)
  railScroll:EnableMouseWheel(true)
  railScroll:SetScript("OnMouseWheel", function(_, d)
    railScroll:SetVerticalScroll(math.max(0, math.min(railScroll:GetVerticalScrollRange() or 0, (railScroll:GetVerticalScroll() or 0) - d * 36)))
  end)
  S.ScrollIndicator(left, railScroll, railBody, -1)

  local function choose(key) page:Select(key) end
  local entries = ST.ListEntries()
  local hdrByGroup = {}
  page.headers = {}
  for i, e in ipairs(entries) do if e.header then
    local hdr = CreateFrame("Frame", nil, railBody)
    hdr.index = i
    hdr.label = S.Label(hdr, e.header, C.label)
    hdr.label:SetPoint("BOTTOMLEFT", hdr, "BOTTOMLEFT", 8, 3)
    hdr.line = S.Divider(hdr, C.label, 0.35)
    hdr.line:SetPoint("BOTTOMLEFT", hdr, "BOTTOMLEFT", 6, 0)
    hdr.line:SetPoint("BOTTOMRIGHT", hdr, "BOTTOMRIGHT", -6, 0)
    page.headers[#page.headers + 1] = hdr
    hdrByGroup[e.header] = hdr
  end end
  -- A row's name is shown whole first; the headline sits beside it when both fit, else it is hidden and the row's
  -- tooltip carries it (the names of When to post, Buyers & sellers and the like leave no room in some locales).
  local function fitRow(row)
    if page.rail then return end
    local room = (row:GetWidth() or 0) - 42 - 8 -- icon 8 + 26 + 8 on the left, 8 on the right
    if room <= 0 then return end
    local nw = math.ceil(row.name:GetUnboundedStringWidth())
    local hw = math.ceil(row.head:GetUnboundedStringWidth())
    local both = nw + 6 + hw <= room
    row.head:SetShown(both)
    row.head:SetWidth(math.max(1, hw))
    row.name:SetWidth(both and room - hw - 6 or room)
  end
  local function fitRows() for _, row in pairs(page.rows) do fitRow(row) end end
  for i, e in ipairs(entries) do if e.section then
    local d = e.section
    local row = CreateFrame("Button", nil, railBody)
    row.index = i
    row.key = d.key
    row.sel = row:CreateTexture(nil, "BACKGROUND", nil, 1)
    row.sel:SetAllPoints()
    S.SelectFill(row.sel)
    row.sel:Hide()
    row.selBar = row:CreateTexture(nil, "ARTWORK")
    row.selBar:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
    row.selBar:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
    row.selBar:SetWidth(2)
    S.SetColor(row.selBar, C.gold)
    row.selBar:Hide()
    row:SetHighlightTexture(WHITE, "ADD")
    local hl = row:GetHighlightTexture()
    if hl then S.SetColor(hl, C.hi) end
    row.icon = S.Icon(row, 26)
    row.icon:SetPoint("LEFT", row, "LEFT", 8, 0)
    row.icon:SetPath(d.icon)
    row.head = S.Text(row, S.FONT_SMALL, "RIGHT")
    row.head:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    row.head:SetWidth(84)
    row.name = S.Text(row, S.FONT_NORMAL, "LEFT", C.text)
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
    row.name:SetWordWrap(false)
    row:HookScript("OnSizeChanged", fitRow)
    row.name:SetText(d.label)
    row:SetScript("OnClick", function() choose(d.key) end)
    row:SetScript("OnEnter", function(self)
      if not GameTooltip then return end
      local tip = S.Tip(self, "ANCHOR_RIGHT"):Title(d.label)
      local head = (page.rail or not self.head:IsShown()) and self.head:GetText() -- the figure is on the row unless the list is the rail or it moved here
      if head and head ~= "" then tip:Line(head, "white") end
      if self.headTip then tip:Line(self.headTip, "dim", true) end
      tip:Show()
    end)
    row:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    page.rows[d.key] = row
    local sep = row:CreateTexture(nil, "BACKGROUND")
    sep:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 6, 0)
    sep:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -6, 0)
    sep:SetHeight(1)
    S.SetColor(sep, C.rowline)
  end end

  -- Row height follows the room: section rows shrink (to MIN_LIST_ROW, then down to the text height + 3) so the
  -- headers and every section fit; when they still do not, the list scrolls and keeps its headers. In rail mode
  -- the headers are a thin gap with the divider only.
  local rowsPro, vis, nHead, nSec
  local function layoutRows()
    if not f:IsVisible() then page.rowsDirty = true; return end
    page.rowsDirty = false
    local pro = A.Mode.Pro()
    if rowsPro ~= pro then
      rowsPro = pro
      vis = ST.ListEntries(pro)
      nHead, nSec = 0, 0
      for _, hdr in ipairs(page.headers) do hdr:Hide() end
      for _, row in pairs(page.rows) do row:Hide() end
      for _, e in ipairs(vis) do
        if e.header then
          hdrByGroup[e.header]:Show()
          nHead = nHead + 1
        else
          page.rows[e.section.key]:Show()
          nSec = nSec + 1
        end
      end
    end
    local h = left:GetHeight()
    -- a compact theme (Skin.RowH) lowers the floors so a small window still fits every section; its group
    -- headers are just the label over the divider
    local hh, lift = HEADER_ROW, 3
    if page.rail then hh = 8
    elseif S.theme.layout and S.theme.layout.rowH then
      hh, lift = math.ceil(select(2, S.Fonts.label:GetFont()) or 10) + 3, 1
    end
    local rh, labels = LIST_ROW, not page.rail
    if h and h > 0 then
      local floor = math.min(S.RowH(MIN_LIST_ROW), math.ceil(select(2, S.Fonts.base:GetFont()) or 12) + 3)
      rh = math.max(floor, math.min(LIST_ROW, math.floor((h - 8 - nHead * hh) / nSec)))
    end
    local y = 4
    for _, e in ipairs(vis) do
      if e.header then
        local hdr = hdrByGroup[e.header]
        hdr:SetHeight(hh)
        hdr:ClearAllPoints()
        hdr:SetPoint("TOPLEFT", railBody, "TOPLEFT", 3, -y)
        hdr:SetPoint("TOPRIGHT", railBody, "TOPRIGHT", -3, -y)
        hdr.label:SetShown(labels)
        hdr.label:ClearAllPoints()
        hdr.label:SetPoint("BOTTOMLEFT", hdr, "BOTTOMLEFT", 8, lift)
        y = y + hh
      else
        local row = page.rows[e.section.key]
        row:SetHeight(rh)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", railBody, "TOPLEFT", 3, -y)
        row:SetPoint("TOPRIGHT", railBody, "TOPRIGHT", -3, -y)
        row.icon:SetSize(math.min(26, rh - 6), math.min(26, rh - 6))
        y = y + rh
      end
    end
    railBody:SetHeight(y + 4)
    local range = railScroll:GetVerticalScrollRange() or 0
    if (railScroll:GetVerticalScroll() or 0) > range then railScroll:SetVerticalScroll(range) end
  end
  -- Scroll the section list so the row of key shows whole.
  local function showRow(key)
    local row = page.rows[key]
    local top, rowTop, rowH, viewH = railBody:GetTop(), row and row:GetTop(), row and row:GetHeight(), railScroll:GetHeight()
    if not (top and rowTop and viewH and viewH > 0) then return end
    local from, cur = top - rowTop, railScroll:GetVerticalScroll() or 0
    if from < cur then railScroll:SetVerticalScroll(from)
    elseif from + rowH > cur + viewH then railScroll:SetVerticalScroll(from + rowH - viewH) end
  end
  left:SetScript("OnSizeChanged", layoutRows)
  layoutRows()
  S.OnRelayout(layoutRows)

  -- Icon rail (By item) or the full list.
  function page:SetRail(on)
    if self.rail == on then return end
    self.rail = on
    left:SetWidth(on and RAIL_W or LEFT_W)
    for _, row in pairs(self.rows) do
      row.head:SetShown(not on)
      row.name:SetShown(not on)
      row.icon:ClearAllPoints()
      row.icon:SetPoint(on and "CENTER" or "LEFT", row, on and "CENTER" or "LEFT", on and 0 or 8, 0)
    end
    layoutRows()
    fitRows()
  end

  -- ## Right: header and the selected section (tone 3) --------------------------
  local right = S.Panel(f, { role = "main" })
  right:SetPoint("TOPLEFT", left, "TOPRIGHT", GAP, 0)
  right:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)

  local title = S.Text(right, S.FONT_TITLE, "LEFT", C.head)
  title:SetPoint("TOPLEFT", right, "TOPLEFT", PAD, -12)
  local sub = S.Text(right, S.FONT, "LEFT", C.muted)
  sub:SetPoint("LEFT", title, "RIGHT", 14, 0)
  sub:SetPoint("RIGHT", right, "RIGHT", -PAD, 0)
  sub:SetWordWrap(false)
  -- what the section covers (the range, the picked auction house, or the section's own scope), the character and the
  -- count; the count goes first when they do not fit next to the title, so the filters stay named
  local subParts
  local function fitSub()
    if not subParts then return end
    local room = (right:GetWidth() or 0) - PAD - 14 - PAD - math.ceil(title:GetUnboundedStringWidth())
    for _, parts in ipairs({ { "lead", "who", "detail" }, { "lead", "who" }, { "lead" } }) do
      local t = {}
      for _, k in ipairs(parts) do t[#t + 1] = subParts[k] end
      sub:SetText(table.concat(t, "  "))
      if room <= 0 or sub:GetUnboundedStringWidth() <= room then return end
    end
  end
  right:HookScript("OnSizeChanged", fitSub)
  S.OnTextSize(fitSub)
  local rule = S.Divider(right, C.accent, 0.55)
  rule:SetPoint("TOPLEFT", right, "TOPLEFT", PAD, -38)
  rule:SetPoint("TOPRIGHT", right, "TOPRIGHT", -PAD, -38)

  local body = CreateFrame("Frame", nil, right)
  body:SetPoint("TOPLEFT", right, "TOPLEFT", PAD, -48)
  body:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -PAD, 10)

  local empty = S.Text(right, S.FONT_DISABLE, "CENTER")
  empty:SetPoint("CENTER", right, "CENTER", 0, 0)
  empty:SetText(A.L["Nothing in this range"])

  -- A section is the scroll child of its own scroll frame over the body. It is as tall as the body (a list anchored
  -- to its bottom fills the rest), taller when what it shows reaches further down (a big text size, the minimum
  -- window): then it scrolls with the wheel, with the skin's indicator. page:Select measures it after a refresh.
  -- What is anchored to the section's bottom (a list) follows its height; the rest sets it. The scan walks the
  -- regions and children as varargs, so a Select builds no tables.
  local scanFrame
  local function scanRegions(bottom, low, ...)
    for i = 1, select("#", ...) do
      local r = select(i, ...)
      local blank = r:GetObjectType() == "FontString" and (r:GetText() or "") == "" -- an empty note has no ink
      local b = r:IsShown() and not blank and r:GetBottom()
      if b and math.abs(b - bottom) > 1 and r:GetHeight() > 0 then low = math.min(low, b) end
    end
    return low
  end
  local function scanChildren(bottom, low, ...)
    for i = 1, select("#", ...) do
      local c = select(i, ...)
      if c:IsShown() then
        local b = c:GetBottom()
        if b and math.abs(b - bottom) > 1 and c:GetHeight() > 0 then low = math.min(low, b) end
        if not c.list and c:GetObjectType() ~= "ScrollFrame" then low = scanFrame(c, bottom, low) end
      end
    end
    return low
  end
  scanFrame = function(f, bottom, low)
    return scanChildren(bottom, scanRegions(bottom, low, f:GetRegions()), f:GetChildren())
  end
  local function fitSection(s)
    local sf = s.scroll
    local h = sf:GetHeight() or 0
    if h <= 0 then return end
    s:SetHeight(h)
    -- A list anchored to the section's bottom gets what is left; when that is under MIN_LIST_ROWS rows (or the
    -- rows it has, if fewer; the whole empty state with none), the section grows by the missing height and scrolls. The frame reports no less than
    -- 0 px, so a list with no room at all is measured again after the growth.
    local grow = 0
    for _ = 1, 4 do
      local short = 0
      for _, fl in ipairs(s.fill or {}) do
        local list = fl.list
        if list.frame:IsShown() then
          short = math.max(short, list:Need(math.min(MIN_LIST_ROWS, #(list.rows or {}))) - (list.frame:GetHeight() or 0))
        end
      end
      if short < 1 then break end
      grow = grow + short
      s:SetHeight(h + grow)
    end
    local top, bottom = s:GetTop(), s:GetBottom()
    if not top then return end
    local low = scanFrame(s, bottom, bottom)
    s:SetHeight(math.max(h + grow, low < bottom - 1 and math.ceil(top - low + 6) or h))
    local range = sf:GetVerticalScrollRange() or 0
    if (sf:GetVerticalScroll() or 0) > range then sf:SetVerticalScroll(range) end
  end
  -- A list anchored to the section's bottom: fitSection grows the section so it shows MIN_LIST_ROWS rows.
  local function fillList(s, list)
    s.fill = s.fill or {}
    s.fill[#s.fill + 1] = { list = list }
  end
  local function section(key)
    local sf = CreateFrame("ScrollFrame", nil, body)
    sf:SetAllPoints(body)
    sf:Hide()
    local s = CreateFrame("Frame", nil, sf)
    s:SetSize(1, 1)
    sf:SetScrollChild(s)
    s.scroll = sf
    s:Hide()
    sf:SetScript("OnSizeChanged", function(_, w) s:SetWidth(w); fitSection(s) end)
    sf:EnableMouseWheel(true)
    sf:SetScript("OnMouseWheel", function(_, d)
      sf:SetVerticalScroll(math.max(0, math.min(sf:GetVerticalScrollRange() or 0, (sf:GetVerticalScroll() or 0) - d * 36)))
    end)
    S.ScrollIndicator(sf, sf, s, PAD - 4)
    page.sections[key] = s
    return s
  end

  -- Extra sections (Overview, Selling speed, When to post, Price vs market, Fees, Categories, Characters).
  local function openMarketItem(d) UI.PeekItem(d.itemID and tostring(d.itemID) or ("n:" .. (d.itemName or d.name))) end
  UI.BuildStatsExtra(page, ctx, section, { tint = tint, inn = inn, out = out, dash = dash, plural = plural, duration = duration,
    rateColor = rateColor, span = span, separator = separator, subheading = subheading, textBlock = textBlock, openMarket = openMarketItem })

  UI.BuildCounterparties(page, ctx, section, { subheading = subheading, textBlock = textBlock, plural = plural, openMarket = openMarketItem })
  UI.BuildPhases(page, ctx, section, { subheading = subheading, textBlock = textBlock, plural = plural, openMarket = openMarketItem, fillList = fillList, minRows = MIN_LIST_ROWS })
  UI.BuildResults(page, ctx, section, { fillList = fillList, minRows = MIN_LIST_ROWS, subheading = subheading, textBlock = textBlock, plural = plural, openMarket = openMarketItem, kvRows = kvRows })
  UI.BuildCapital(page, ctx, section, { minRows = MIN_LIST_ROWS, subheading = subheading, textBlock = textBlock, plural = plural, openMarket = openMarketItem, kvRows = kvRows })

  -- ## Money: gold by source on top, then the AH waterfall, breakdown and days ----------
  local money = section("money")
  local GROW = 16 -- gold-by-source row (at the least)
  local WROW = 16 -- waterfall row
  subheading(money, A.L["All gold, by source"], 0, 0)

  -- Two-sided bar: out grows left of the centre line, in grows right. bar:Set(inFrac, outFrac)
  local function twoSided(parent, h)
    local b = CreateFrame("Frame", nil, parent)
    b:SetHeight(h)
    b.track = b:CreateTexture(nil, "BACKGROUND")
    b.track:SetAllPoints()
    S.SetColor(b.track, C.text, 0.05)
    b.mid = b:CreateTexture(nil, "BORDER")
    b.mid:SetWidth(1)
    b.mid:SetPoint("TOP", b, "TOP", 0, 0)
    b.mid:SetPoint("BOTTOM", b, "BOTTOM", 0, 0)
    S.SetColor(b.mid, C.text, 0.3)
    b.inTex = b:CreateTexture(nil, "ARTWORK")
    b.outTex = b:CreateTexture(nil, "ARTWORK")
    b.fi, b.fo = 0, 0
    local function apply()
      local w = b:GetWidth()
      if not w or w <= 0 then w = 200 end
      local half = w / 2
      for _, d in ipairs({ { b.inTex, b.fi, 1 }, { b.outTex, b.fo, -1 } }) do
        local t, f, dir = d[1], d[2], d[3]
        t:ClearAllPoints()
        local x = half + dir * math.max(1, half * f) * (f > 0 and 1 or 0)
        local x1, x2 = math.min(half, x), math.max(half, x)
        t:SetPoint("TOPLEFT", b, "TOPLEFT", x1, 0)
        t:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", x1, 0)
        t:SetWidth(math.max(1, x2 - x1))
        t:SetShown(f > 0)
      end
    end
    b:SetScript("OnSizeChanged", apply)
    function b:Set(fi, fo)
      self.fi, self.fo = math.max(0, math.min(1, fi)), math.max(0, math.min(1, fo))
      S.SetColor(self.inTex, C.green)
      S.SetColor(self.outTex, C.red)
      apply()
    end
    return b
  end

  local NSRC = 1 + #A.Other.KINDS + 1
  local NSTEP = 6 -- Stats.Waterfall steps
  local grows, heads = {}, {}
  for i = 1, NSRC do
    local r = CreateFrame("Frame", nil, money)
    separator(r)
    local last = i == NSRC
    r.label = S.Text(r, S.FONT_SMALL, "LEFT", last and C.text or C.muted)
    r.label:SetPoint("LEFT", r, "LEFT", 2, 0)
    r.label:SetWordWrap(false)
    r.net = S.Text(r, last and S.FONT or S.FONT_SMALL, "RIGHT")
    r.net:SetPoint("RIGHT", r, "RIGHT", -2, 0)
    r.net:SetWidth(90)
    r.out = S.Text(r, last and S.FONT or S.FONT_SMALL, "RIGHT")
    r.out:SetPoint("RIGHT", r.net, "LEFT", -6, 0)
    r.out:SetWidth(90)
    r.inn = S.Text(r, last and S.FONT or S.FONT_SMALL, "RIGHT")
    r.inn:SetPoint("RIGHT", r.out, "LEFT", -6, 0)
    r.inn:SetWidth(90)
    if not last then
      r.bar = twoSided(r, 10)
      r.bar:SetPoint("RIGHT", r.inn, "LEFT", -14, 0)
    end
    grows[i] = r
  end
  for i, key in ipairs({ "inn", "out", "net" }) do
    local h = S.Text(money, S.FONT_DISABLE_SMALL, "RIGHT")
    h:SetPoint("BOTTOMRIGHT", grows[1][key], "TOPRIGHT", 0, 3)
    h:SetWidth(90)
    h:SetText(({ A.L["In"], A.L["Out"], A.L["All gold net"] })[i])
    if key == "net" then
      local hover = CreateFrame("Frame", nil, money)
      hover:SetAllPoints(h)
      hover:EnableMouse(true)
      hover:SetScript("OnEnter", function(self)
        local tip = S.Tip(self, "ANCHOR_RIGHT")
        if not tip then return end
        tip:Title(A.L["All gold net"])
        tip:Line(A.L["AH net plus all other gold in and out: quests, loot, vendors, repairs, mail and trades."], "white", true)
        tip:Show()
      end)
      hover:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
      money.netHead = hover
    end
  end

  -- Auction house block: waterfall (left) with the day figures, breakdown (right).
  local ahHead = subheading(money, A.L["AH: where the gold goes"], 0, 0)
  local mleft = CreateFrame("Frame", nil, money)
  local mright = CreateFrame("Frame", nil, money)
  local wrows = {}
  for i = 1, NSTEP do
    local r = CreateFrame("Frame", nil, mleft)
    separator(r)
    r.label = S.Text(r, S.FONT_SMALL, "LEFT", C.muted)
    r.label:SetPoint("LEFT", r, "LEFT", 2, 0)
    r.label:SetWordWrap(false)
    r.value = S.Text(r, S.FONT_SMALL, "RIGHT")
    r.value:SetPoint("RIGHT", r, "RIGHT", -2, 0)
    r.value:SetWidth(80)
    r.bar = span(r, 10)
    r.bar:SetPoint("RIGHT", r.value, "LEFT", -8, 0)
    wrows[i] = r
  end
  local mrows, _, mFit = kvRows(mright, { { key = "gross", label = A.L["Gross sales"] }, { key = "cut", label = A.L["AH cut paid"] },
    { key = "paid", label = A.L["Deposits paid on postings"] }, { key = "lost", label = "   " .. A.L["of those, lost"] },
    { key = "back", label = A.L["Deposits refunded on sales"] }, { key = "fees", label = A.L["Cancel fees"] }, { key = "spent", label = A.L["Purchases"] } }, 0)
  local drows, _, dFit = kvRows(mleft, { { key = "days", label = A.L["Active days"] }, { key = "avg", label = A.L["Average AH net per active day"] },
    { key = "bw", label = A.L["Best / worst day"] } }, 0)

  -- Rows are as tall as the text needs, labels as wide as the longest one; everything below follows. The section
  -- scrolls when this is taller than the page (the minimum window, a big text size).
  local function placeMoney()
    local gh, wh = rowFor(GROW), rowFor(WROW)
    local lw = 110
    for _, r in ipairs(grows) do lw = math.max(lw, math.ceil(r.label:GetUnboundedStringWidth()) + 4) end
    for i, r in ipairs(grows) do
      local y = 20 + (i - 1) * gh
      r:SetHeight(gh)
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", money, "TOPLEFT", 0, -y)
      r:SetPoint("TOPRIGHT", money, "TOPRIGHT", 0, -y)
      r.label:SetWidth(lw)
      if r.bar then r.bar:ClearAllPoints(); r.bar:SetPoint("LEFT", r, "LEFT", lw + 12, 0); r.bar:SetPoint("RIGHT", r.inn, "LEFT", -14, 0) end
    end
    local ay = 20 + NSRC * gh + 8
    ahHead:ClearAllPoints()
    ahHead:SetPoint("TOPLEFT", money, "TOPLEFT", 0, -ay)
    local top = ay + 20
    mleft:ClearAllPoints()
    mleft:SetPoint("TOPLEFT", money, "TOPLEFT", 0, -top)
    mleft:SetPoint("TOPRIGHT", money, "TOP", -10, -top)
    mright:ClearAllPoints()
    mright:SetPoint("TOPLEFT", money, "TOP", 10, -top)
    mright:SetPoint("TOPRIGHT", money, "TOPRIGHT", 0, -top)
    local wl = 118
    for _, r in ipairs(wrows) do wl = math.max(wl, math.ceil(r.label:GetUnboundedStringWidth()) + 4) end
    for i, r in ipairs(wrows) do
      r:SetHeight(wh)
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", mleft, "TOPLEFT", 0, -((i - 1) * wh))
      r:SetPoint("TOPRIGHT", mleft, "TOPRIGHT", 0, -((i - 1) * wh))
      r.label:SetWidth(wl)
      r.bar:ClearAllPoints()
      r.bar:SetPoint("LEFT", r, "LEFT", wl + 6, 0)
      r.bar:SetPoint("RIGHT", r.value, "LEFT", -8, 0)
    end
    mleft:SetHeight(dFit(NSTEP * wh + 8))
    mright:SetHeight(mFit())
  end
  placeMoney()
  S.OnRelayout(placeMoney)

  function money.Refresh(st)
    local db, range, char, now, extra = A.DB.Get(), UI.Range(), UI.state.char, time(), ctx.Extra()
    local gf = page.cache.GoldFlow
    if not gf then gf = A.StatsMore.GoldFlow(db, range, char, now, extra); page.cache.GoldFlow = gf end
    local big = 1
    for _, r in ipairs(gf.rows) do big = math.max(big, r.inn, r.out) end
    local list = {}
    for _, r in ipairs(gf.rows) do list[#list + 1] = r end
    list[#list + 1] = gf.total
    for i, r in ipairs(list) do
      local g = grows[i]
      local active = r.inn > 0 or r.out > 0
      g.label:SetText(r.key == "total" and r.label or (active and tint(r.label, "text") or tint(r.label, "dim")))
      if r.key == "total" then g.net:SetText(S.Signed(r.net)) end
      g.inn:SetText(inn(r.inn))
      g.out:SetText(out(r.out))
      if r.key ~= "total" then g.net:SetText(active and S.Signed(r.net) or tint("0", "dim")) end
      if g.bar then g.bar:Set(r.inn / big, r.out / big) end
    end
    local m = st.money
    local steps = ST.Waterfall(m)
    local run, pts, lo, hi = 0, {}, 0, 0
    for i, s in ipairs(steps) do
      local a, z
      if s.kind == "total" then a, z = 0, s.value
      else a, z = run, run + s.value; run = z end
      pts[i] = { a, z }
      lo = math.min(lo, a, z); hi = math.max(hi, a, z)
    end
    local sp = hi - lo
    if sp <= 0 then sp = 1 end
    for i, s in ipairs(steps) do
      local r = wrows[i]
      r.label:SetText(s.label)
      local lc = s.kind == "total" and C.text or C.muted
      r.label:SetTextColor(lc[1], lc[2], lc[3])
      local a, z = pts[i][1], pts[i][2]
      local col = s.kind == "total" and (s.value >= 0 and "gold" or "red") or (s.value >= 0 and "green" or "red")
      r.bar:Set((math.min(a, z) - lo) / sp, (math.max(a, z) - lo) / sp, col)
      r.value:SetText(S.Signed(s.value))
    end
    mrows.gross.value:SetText(inn(m.gross))
    mrows.cut.value:SetText(out(m.cut))
    mrows.paid.value:SetText(out(m.depositPaid))
    mrows.back.value:SetText(inn(m.depositBack))
    mrows.lost.value:SetText(out(m.depositLost))
    mrows.fees.value:SetText(out(m.cancelFees or 0))
    mrows.spent.value:SetText(out(m.spent))
    drows.days.value:SetText(tostring(m.activeDays))
    drows.avg.value:SetText(m.avgNetPerDay and S.Signed(m.avgNetPerDay) or dash())
    drows.bw.value:SetText((m.bestDay and (tint(U.DayText(m.bestDay.date) .. "  ", "muted") .. S.Signed(m.bestDay.net)) or dash())
      .. tint("   /   ", "dim") .. (m.worstDay and (tint(U.DayText(m.worstDay.date) .. "  ", "muted") .. S.Signed(m.worstDay.net)) or dash()))
    placeMoney()
  end

  -- ## Listings: rate bars plus counts ----------------------------------------------
  local lst = section("listings")
  subheading(lst, A.L["What happens to your postings"], 0, 0)
  local RROW = 34
  local rbars = {}
  for i, d in ipairs({ { "sale", A.L["Sale rate"], "green" }, { "cancel", A.L["Cancelled / closed"], "orange" } }) do
    local r = CreateFrame("Frame", nil, lst)
    r:SetHeight(RROW)
    r:SetPoint("TOPLEFT", lst, "TOPLEFT", 0, -(24 + (i - 1) * RROW))
    r:SetPoint("TOPRIGHT", lst, "TOPRIGHT", 0, -(24 + (i - 1) * RROW))
    separator(r)
    r.label = S.Text(r, S.FONT, "LEFT", C.muted)
    r.label:SetPoint("LEFT", r, "LEFT", 2, 0)
    r.label:SetWidth(150)
    r.label:SetText(d[2])
    r.value = S.Text(r, S.FONT_TITLE, "RIGHT")
    r.value:SetPoint("RIGHT", r, "RIGHT", -2, 0)
    r.value:SetWidth(70)
    r.bar = span(r, 14)
    r.bar:SetPoint("LEFT", r, "LEFT", 160, 0)
    r.bar:SetPoint("RIGHT", r.value, "LEFT", -12, 0)
    r.color = d[3]
    rbars[d[1]] = r
  end
  local rnote = S.Text(lst, S.FONT_DISABLE_SMALL, "LEFT")
  rnote:SetPoint("TOPLEFT", lst, "TOPLEFT", 2, -(24 + 2 * RROW + 4))
  rnote:SetPoint("RIGHT", lst, "RIGHT", -2, 0)
  rnote:SetWordWrap(true)
  rnote:SetText(A.L["Sale rate = sold / (sold + expired); cancels don't count."])
  local ly = 24 + 2 * RROW + 4 + 30
  local lleft = CreateFrame("Frame", nil, lst)
  lleft:SetPoint("TOPLEFT", lst, "TOPLEFT", 0, -ly)
  lleft:SetPoint("TOPRIGHT", lst, "TOP", -10, -ly)
  lleft:SetHeight(160)
  local lright = CreateFrame("Frame", nil, lst)
  lright:SetPoint("TOPLEFT", lst, "TOP", 10, -ly)
  lright:SetPoint("TOPRIGHT", lst, "TOPRIGHT", 0, -ly)
  lright:SetHeight(160)
  subheading(lleft, A.L["Counts"], 0, 0)
  subheading(lright, A.L["Timing and price"], 0, 0)
  local lrows = kvRows(lleft, { { key = "posts", label = A.L["Postings made"] }, { key = "units", label = A.L["Units posted"] },
    { key = "sold", label = A.L["Sold"] }, { key = "expired", label = A.L["Expired"] }, { key = "cancelled", label = A.L["Cancelled"] } }, 24)
  local trows = kvRows(lright, { { key = "ttl", label = A.L["Average time to sell"] }, { key = "timed", label = A.L["Sales matched to a posting"] },
    { key = "chg", label = A.L["Sold price vs your buyout (median)"] }, { key = "priced", label = A.L["Sales compared"] } }, 24)

  function lst.Refresh(st)
    local L = st.listings
    local rates = { sale = L.saleRate, cancel = L.cancelRate }
    for k, r in pairs(rbars) do
      local v = rates[k]
      r.bar:Set(0, v or 0, k == "sale" and rateColor(v) or r.color)
      r.value:SetText(v and string.format("%.0f%%", v * 100) or dash())
    end
    lrows.posts.value:SetText(tostring(L.posts))
    lrows.units.value:SetText(tostring(L.postUnits))
    lrows.sold.value:SetText(tint(plural(L.soldCount, A.L["sale"], A.L["sales"]), "green") .. tint("  " .. plural(L.soldQty, A.L["unit"], A.L["units"]), "muted"))
    lrows.expired.value:SetText(plural(L.expiredCount, A.L["listing"], A.L["listings"]) .. tint("  " .. plural(L.expiredQty, A.L["unit"], A.L["units"]), "muted"))
    lrows.cancelled.value:SetText(plural(L.cancelledCount, A.L["listing"], A.L["listings"]) .. tint("  " .. plural(L.cancelledQty, A.L["unit"], A.L["units"]), "muted"))
    trows.ttl.value:SetText(duration(L.avgTimeToSell))
    trows.timed.value:SetText(tostring(L.timedSales or 0))
    trows.chg.value:SetText(L.medianPriceChange and S.Pct(L.medianPriceChange * 100, 1) or dash())
    trows.priced.value:SetText(tostring(L.pricedSales or 0))
  end

  -- ## Losses: two ranked tables -----------------------------------------------------
  local loss = section("losses")
  local LROW = 36
  -- the total on top, then the two tables under it
  local lossSum = textBlock(loss, S.FONT, nil, 10)
  local function lossColumn(titleText, right, valueW)
    local col = CreateFrame("Frame", nil, loss)
    if right then
      col:SetPoint("TOPLEFT", lossSum, "BOTTOM", 10, 0)
      col:SetPoint("TOPRIGHT", lossSum, "BOTTOMRIGHT", 0, 0)
    else
      col:SetPoint("TOPLEFT", lossSum, "BOTTOMLEFT", 0, 0)
      col:SetPoint("TOPRIGHT", lossSum, "BOTTOM", -10, 0)
    end
    col:SetHeight(24 + 5 * LROW)
    subheading(col, titleText, 0, 0)
    col.rows = {}
    for i = 1, 5 do
      local r = CreateFrame("Frame", nil, col)
      r:SetHeight(LROW)
      r:SetPoint("TOPLEFT", col, "TOPLEFT", 0, -(24 + (i - 1) * LROW))
      r:SetPoint("TOPRIGHT", col, "TOPRIGHT", 0, -(24 + (i - 1) * LROW))
      separator(r)
      r.rank = S.Text(r, S.FONT_SMALL, "RIGHT", C.dim)
      r.rank:SetPoint("LEFT", r, "LEFT", 0, 0)
      r.rank:SetWidth(14)
      r.rank:SetText(i .. ".")
      r.icon = S.Icon(r, 24)
      r.icon:SetPoint("LEFT", r, "LEFT", 20, 0)
      r.value = S.Text(r, S.FONT_SMALL, "RIGHT")
      r.value:SetPoint("TOPRIGHT", r, "TOPRIGHT", -2, -6)
      r.value:SetWidth(valueW)
      r.name = S.Text(r, S.FONT_SMALL)
      r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 8, -1)
      r.name:SetPoint("RIGHT", r.value, "LEFT", -6, 0)
      r.bar = span(r, 5)
      r.bar:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 8, 1)
      r.bar:SetPoint("RIGHT", r, "RIGHT", -2, 0)
      r:EnableMouse(true) -- the name may be cut: the tooltip has all of it
      r:SetScript("OnEnter", function(self)
        if not (GameTooltip and self.itemName) then return end
        S.Tip(self, "ANCHOR_RIGHT"):Title(self.itemName):Show()
      end)
      r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
      col.rows[i] = r
    end
    col.none = S.Text(col, S.FONT_DISABLE_SMALL, "LEFT")
    col.none:SetPoint("TOPLEFT", col, "TOPLEFT", 0, -28)
    col.none:SetText(A.L["None"])
    return col
  end
  local depCol = lossColumn(A.L["Most deposits lost"], false, 96)
  local canCol = lossColumn(A.L["Most cancelled"], true, 150)

  local function fillLoss(col, data, key, text, color)
    col.none:SetShown(#data == 0)
    local maxV = 0
    for _, d in ipairs(data) do maxV = math.max(maxV, d[key]) end
    for i, r in ipairs(col.rows) do
      local d = data[i]
      r:SetShown(d ~= nil)
      if d then
        r.itemName = d.name
        r.icon:Set(d.itemID or d.link, d.name)
        r.name:SetText(S.ItemName(d.name, d.itemID, d.link))
        r.value:SetText(text(d))
        r.bar:Set(0, maxV > 0 and d[key] / maxV or 0, color)
      end
    end
  end

  function loss.Refresh(st)
    local m, L = st.money, st.listings
    fillLoss(depCol, st.losses.byDeposit, "depositLost", function(d) return out(d.depositLost) end, "red")
    fillLoss(canCol, st.losses.byCancel, "cancels", function(d)
      return tint(plural(d.cancels, A.L["cancel"], A.L["cancels"]), "orange") .. tint(", " .. plural(d.cancelQty, A.L["unit"], A.L["units"]), "muted")
    end, "orange")
    lossSum:SetText(A.L["Lost in total %s: deposits %s (expiries %s, cancels %s) and cancel fees %s"]:format(
      out(m.depositLost + (m.cancelFees or 0)), out(m.depositLost), out(m.depositLostExpired), out(m.depositLostCancelled), out(m.cancelFees or 0))
      .. "\n" .. A.L["%s expired, %s cancelled"]:format(L.expiredCount, L.cancelledCount))
  end

  -- ## Records: cards ------------------------------------------------------------------
  local rec = section("records")
  local CARD = 40
  local icons = "Interface\\Icons\\"
  local rdefs = { { "big", A.L["Biggest single sale"], true }, { "sold", A.L["Most sold item"], true },
    { "profit", A.L["Most profitable item"], true }, { "busy", A.L["Most active day"], false, icons .. "INV_Misc_Book_09" },
    { "streak", A.L["Longest sale streak"], false, icons .. "Spell_Nature_Lightning" },
    { "items", A.L["Distinct items traded"], false, icons .. "INV_Misc_Bag_08" },
    { "chars", A.L["Characters active"], false, icons .. "INV_Misc_GroupNeedMore" } }
  local rrows, rorder = {}, {}
  for i, d in ipairs(rdefs) do
    local r = CreateFrame("Frame", nil, rec)
    separator(r)
    r.icon = S.Icon(r, 30)
    r.icon:SetPoint("LEFT", r, "LEFT", 2, 0)
    r.fallback = d[4]
    r.value = S.Text(r, S.FONT_NORMAL, "RIGHT")
    r.value:SetPoint("RIGHT", r, "RIGHT", -4, 0)
    r.label = S.Heading(r, d[2], "sub")
    r.label:SetPoint("TOPLEFT", r, "TOPLEFT", 44, -4)
    r.name = S.Text(r, S.FONT)
    r.name:SetPoint("TOPLEFT", r.label, "BOTTOMLEFT", 0, -1)
    r.name:SetPoint("RIGHT", r.value, "LEFT", -10, 0)
    rrows[d[1]] = r
    rorder[i] = r
  end
  -- a card holds the label line over the name line at the text size
  local function placeRecords()
    local h = CARD
    for _, r in ipairs(rorder) do
      h = math.max(h, math.ceil(r.label:GetStringHeight() or 0) + math.ceil(r.name:GetStringHeight() or 0) + 10)
    end
    for i, r in ipairs(rorder) do
      r:SetHeight(h)
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", rec, "TOPLEFT", 0, -((i - 1) * h))
      r:SetPoint("TOPRIGHT", rec, "TOPRIGHT", 0, -((i - 1) * h))
    end
  end
  placeRecords()
  S.OnTextSize(placeRecords)
  local function setRecord(r, item, name, value)
    if item then r.icon:Set(item.itemID or item.link, item.name) else r.icon:SetPath(r.fallback) end
    r.name:SetText(name or dash())
    r.value:SetText(value or "")
  end

  function rec.Refresh(st)
    local R = st.records
    local big = R.biggestSale
    setRecord(rrows.big, big, big and S.ItemName(big.name, big.itemID, big.link),
      big and (tint(U.DayText(big.date) .. "  ", "muted") .. inn(big.gross)))
    local ms, mp = R.mostSold, R.mostProfitable
    setRecord(rrows.sold, ms, ms and S.ItemName(ms.name, ms.itemID, ms.link), ms and plural(ms.qty, A.L["unit"], A.L["units"]))
    setRecord(rrows.profit, mp, mp and S.ItemName(mp.name, mp.itemID, mp.link), mp and (S.Signed(mp.value)
      .. (mp.basis == "net" and tint("  " .. A.L["net, no cost known"], "muted") or mp.estimated and tint("  " .. A.L["estimated"], "muted") or "")))
    setRecord(rrows.busy, nil, R.busiestDay and U.DayText(R.busiestDay.date), R.busiestDay and plural(R.busiestDay.events, A.L["AH action"], A.L["AH actions"]))
    setRecord(rrows.streak, nil, R.streak > 0 and plural(R.streak, A.L["day"], A.L["days"]) or nil,
      R.streakEnd and tint(A.L["ending %s"]:format(U.DayText(R.streakEnd)), "muted"))
    setRecord(rrows.items, nil, tostring(R.distinctItems))
    setRecord(rrows.chars, nil, tostring(R.activeChars))
  end

  -- ## Weekday and hour: bar charts ------------------------------------------------------
  local function chartSection(parent, headingText, n, every)
    local s = CreateFrame("Frame", nil, parent)
    subheading(s, headingText, 0, 0)
    s.hint = S.Text(s, S.FONT_LABEL, "RIGHT", C.dim)
    s.hint:SetPoint("TOPRIGHT", s, "TOPRIGHT", 0, -4)
    local area = CreateFrame("Frame", nil, s)
    area:SetPoint("TOPLEFT", s, "TOPLEFT", 0, -28)
    area:SetPoint("BOTTOMRIGHT", s, "BOTTOMRIGHT", 0, 0)
    s.area = area
    local base = S.Divider(area, C.text, 0.18)
    base:SetPoint("BOTTOMLEFT", area, "BOTTOMLEFT", 0, 36)
    base:SetPoint("BOTTOMRIGHT", area, "BOTTOMRIGHT", 0, 36)
    s.slots = {}
    for i = 1, n do
      local slot = CreateFrame("Frame", nil, area)
      slot.bar = slot:CreateTexture(nil, "ARTWORK")
      slot.bar:SetPoint("BOTTOM", slot, "BOTTOM", 0, 37)
      slot.value = S.Text(slot, S.FONT_LABEL, "CENTER", C.muted)
      slot.value:SetPoint("BOTTOM", slot.bar, "TOP", 0, 3)
      slot.value:SetWidth(60)
      slot.label = S.Text(slot, S.FONT_LABEL, "CENTER", C.muted)
      slot.label:SetPoint("BOTTOM", slot, "BOTTOM", 0, 20)
      slot.label:SetWidth(40)
      slot.count = S.Text(slot, S.FONT_LABEL, "CENTER", C.dim)
      slot.count:SetPoint("BOTTOM", slot, "BOTTOM", 0, 4)
      slot.count:SetWidth(60)
      slot.marker = slot:CreateTexture(nil, "OVERLAY")
      slot.marker:SetSize(7, 7)
      slot.marker:SetPoint("BOTTOM", slot.value, "TOP", 0, 2)
      S.SetColor(slot.marker, C.gold)
      slot.marker:Hide()
      s.slots[i] = slot
    end
    s.none = S.Text(s, S.FONT_DISABLE, "CENTER")
    s.none:SetPoint("CENTER", area, "CENTER", 0, 0)
    s.none:SetText(A.L["No sales in this range"])
    local function layout()
      local w = area:GetWidth()
      if not w or w <= 0 then return end
      local cw = w / n
      for i, slot in ipairs(s.slots) do
        slot:ClearAllPoints()
        slot:SetPoint("TOPLEFT", area, "TOPLEFT", (i - 1) * cw, 0)
        slot:SetPoint("BOTTOMLEFT", area, "BOTTOMLEFT", (i - 1) * cw, 0)
        slot:SetWidth(cw)
        slot.bar:SetWidth(math.max(3, math.min(n > 10 and 22 or 54, cw - (n > 10 and 4 or 20))))
      end
    end
    function s.Apply()
      layout()
      local buckets = s.buckets
      if not buckets then return end
      local maxGold, any = 0, false
      for _, b in ipairs(buckets) do
        maxGold = math.max(maxGold, b.gold)
        if b.count > 0 then any = true end
      end
      s.none:SetShown(not any)
      local peak = ST.PeakIndex(buckets)
      local h = area:GetHeight()
      local avail = (h and h > 0 and h or 240) - 37 - 34
      for i, b in ipairs(buckets) do
        local slot = s.slots[i]
        local bh = maxGold > 0 and b.gold > 0 and math.max(2, math.floor(b.gold / maxGold * avail)) or 0
        slot.bar:SetHeight(math.max(bh, 1))
        local col = i == peak and C.gold or C.accent
        S.SetColor(slot.bar, col, bh > 0 and (i == peak and 0.95 or 0.6) or 0.12)
        local showValue = (n <= 10 and b.gold > 0) or i == peak
        slot.value:SetText(showValue and U.CoinsShort(b.gold) or "")
        local vc = i == peak and C.gold or C.muted
        slot.value:SetTextColor(vc[1], vc[2], vc[3])
        slot.marker:SetShown(i == peak and n > 10)
        slot.label:SetText(every(i) and (n > 10 and string.format("%02d", tonumber(b.label)) or b.label) or "")
        local lc = i == peak and C.gold or C.muted
        slot.label:SetTextColor(lc[1], lc[2], lc[3])
        slot.count:SetText(n <= 10 and b.count > 0 and plural(b.count, A.L["sale"], A.L["sales"]) or "")
      end
      s.peak = peak
    end
    area:SetScript("OnSizeChanged", function() s.Apply() end)
    function s.Fill(buckets, hint)
      s.buckets = buckets
      s.hint:SetText(hint)
      s.Apply()
    end
    return s
  end
  -- Timing > "Sales by time of sale": the two charts stacked in the box StatsExtra made.
  local salesBox = page.sections.timing.salesBox
  local hr = chartSection(salesBox, A.L["Gold sold by hour of day (computer time)"], 24, function(i) return (i - 1) % 3 == 0 end)
  hr:SetPoint("TOPLEFT", salesBox, "TOPLEFT", 0, 0)
  hr:SetPoint("BOTTOMRIGHT", salesBox, "RIGHT", 0, 4)
  local wk = chartSection(salesBox, A.L["Gold sold by weekday"], 7, function() return true end)
  wk:SetPoint("TOPLEFT", salesBox, "LEFT", 0, -4)
  wk:SetPoint("BOTTOMRIGHT", salesBox, "BOTTOMRIGHT", 0, 0)
  function page.sections.timing.RefreshSales(st)
    wk.Fill(st.weekday, A.L["bar = gold sold, text = sales"])
    local p = ST.PeakIndex(st.hour)
    hr.Fill(st.hour, p and A.L["peak %02d:00, %s"]:format(tonumber(st.hour[p].label), plural(st.hour[p].count, A.L["sale"], A.L["sales"]))
      or A.L["bar = gold sold"])
  end

  -- ## Tags: totals per tag ---------------------------------------------------------------
  local tgs = section("tags")
  local tagList = UI.CreateList(tgs, {
    { key = "name", title = A.L["Tag"], weight = 1, nosort = true, text = function(r) return r.name end },
    { key = "items", drop = 3, title = A.L["Items"], width = 44, align = "RIGHT", nosort = true, text = function(r) return tostring(r.items) end },
    { key = "gross", drop = 2, title = A.L["Gross sales"], width = 96, align = "RIGHT", nosort = true, text = function(r) return inn(r.gross) end },
    { key = "net", title = A.L["AH net"], tip = A.L["AH gold in minus out: sales and deposit refunds, less the AH cut, deposits, purchases and cancel fees."],
      width = 96, align = "RIGHT", nosort = true, text = function(r) return S.Signed(r.net) end },
    { key = "profit", title = A.L["Profit"], width = 96, align = "RIGHT", nosort = true,
      text = function(r) return r.profitItems > 0 and S.Signed(r.profit) or dash() end },
    { key = "rate", drop = 1, title = A.L["Sale rate"], width = 60, align = "RIGHT", nosort = true,
      text = function(r) return r.saleRate and string.format("%.0f%%", r.saleRate * 100) or dash() end },
  }, { id = "stats.tags", sortKey = "none", rowH = 26, minFlex = 130, emptyText = "" })
  tagList.frame:SetPoint("TOPLEFT", tgs, "TOPLEFT", 0, 0)
  tagList.frame:SetPoint("TOPRIGHT", tgs, "TOPRIGHT", 0, 0)
  local tagNone = S.Text(tgs, S.FONT_DISABLE, "LEFT")
  tagNone:SetPoint("TOPLEFT", tgs, "TOPLEFT", 2, -26)
  tagNone:SetWidth(460)
  tagNone:SetWordWrap(true)
  tagNone:SetText(A.L["No tags yet. Right-click an item in By item and choose New tag, or make tags in Settings."])
  local tagLink = UI.SettingsLink(tgs, A.L["Settings > %s"]:format(A.Settings.Place("yours", "lists")), "yours", "lists")
  tagLink:SetPoint("TOPLEFT", tagNone, "BOTTOMLEFT", 0, -6)
  local tagNote = S.Text(tgs, S.FONT_DISABLE_SMALL, "LEFT")
  tagNote:SetWidth(460)
  tagNote:SetWordWrap(true)

  local function fitTags()
    local n = math.min(#(page.tagRows or {}), MAX_CHAR_ROWS)
    tagList.frame:SetHeight(tagList.headerH + math.max(1, n) * tagList.rowH + 6) -- the list's content sits 3 px inside top and bottom
    tagNote:ClearAllPoints()
    tagNote:SetPoint("TOPLEFT", tagList.frame, "BOTTOMLEFT", 2, -8)
  end
  S.OnRelayout(fitTags)

  function tgs.Refresh(st)
    local rows = {}
    for i = 1, math.min(#st.tags, MAX_CHAR_ROWS) do rows[i] = st.tags[i] end
    page.tagRows = rows
    tagNone:SetShown(#st.tags == 0)
    tagLink:SetShown(#st.tags == 0)
    tagList.frame:SetShown(#st.tags > 0)
    tagList:SetRows(rows)
    fitTags()
    tagNote:SetText(#st.tags > 0 and A.L["Profit: items with a known cost only"] or "")
  end

  -- ## By item: the per-item table (sorting, search, CSV, cost and tags menu) ---------------------
  local its = section("items")
  its.search = ""
  its.sparks = {}
  local ibar = CreateFrame("Frame", nil, its)
  ibar:SetPoint("TOPLEFT", its, "TOPLEFT", 0, 0)
  ibar:SetPoint("TOPRIGHT", its, "TOPRIGHT", 0, 0)
  ibar:SetHeight(24)
  local isearch = S.SearchBox(ibar, A.L["Search items"], function(t)
    if t ~= its.search then
      its.search = t
      -- the typing pause can end after the player left By item: the section stays, the table filters when they come back
      if page.section == "items" then page:Select("items") end
    end
  end)
  isearch:SetPoint("LEFT", ibar, "LEFT", 0, 0)
  isearch:SetWidth(220)
  page.searchBox = isearch
  local icount = S.Text(ibar, S.FONT, "RIGHT", C.muted)
  icount:SetPoint("RIGHT", ibar, "RIGHT", -2, 0)

  -- narrow cells: money in one unit (the tooltip and the Market page have it exact)
  local unit = U.CoinsUnit
  local function price(r) return r and r > 0 and unit(r) or dash() end
  local function cost(r)
    if not r.avgCost then return dash() end
    local t = unit(r.avgCost)
    return r.costSource == "purchases" and t or tint(t .. "*", "gold")
  end
  local function profit(r) return r.profit and S.Signed(r.profit, unit) or dash() end
  -- the one stop-posting flag: Results' list over the last 30 days, whatever the page range
  local function stopOf(r) return A.Results.StopOf(A.DB.Get(), { itemID = r.itemID, vk = r.vk, name = r.itemName }, time()) end
  local function profitPct(r)
    if not r.profitPct then return dash() end
    return tint(string.format("%+.0f%%", r.profitPct), r.profit >= 0 and "green" or "red")
  end
  local icols = {
    { key = "itemName", title = A.L["Item"], weight = 30, firstAsc = true, kind = "item" },
    { key = "spark", drop = 5, title = A.L["30d price"], width = 64, nosort = true, kind = "spark",
      values = function(r) return its.SparkValues(r) end },
    { key = "soldQty", title = A.L["Sold"], width = 40, align = "RIGHT", text = function(r) return tostring(r.soldQty) end },
    { key = "perDay", title = A.L["/day"], width = 40, align = "RIGHT",
      text = function(r) return r.perDay and string.format(r.perDay < 10 and "%.1f" or "%.0f", r.perDay) or dash() end },
    { key = "avgPrice", title = A.L["Avg sell"], width = 56, align = "RIGHT", text = function(r) return price(r.avgPrice) end },
    { key = "avgCost", title = A.L["Avg cost"], width = 62, align = "RIGHT", text = cost },
    { key = "sellChance", drop = 3, title = A.L["Sell chance"], width = 76, kind = "bar", value = function(r) return r.sellChance end,
      empty = function(r) return r.exposure and r.exposure.noData and S.Color(A.SellChance.NO_DATA, "muted") or nil end },
    { key = "sellThrough", drop = 2, title = A.L["Sale rate"], width = 50, align = "RIGHT", text = function(r)
        if not r.sellThrough then return dash() end
        local t = string.format("%.0f%%", r.sellThrough * 100)
        return stopOf(r) and tint(t .. " !", "red") or t
      end },
    { key = "lostDepositRate", drop = 6, title = A.L["Deposits lost %"], tip = A.L["Share of the deposits back or lost that were lost."], width = 44, align = "RIGHT",
      text = function(r) return r.lostDepositRate and string.format("%.0f%%", r.lostDepositRate * 100) or dash() end },
    { key = "depositLost", drop = 1, title = A.L["Deposits lost"], width = 64, align = "RIGHT",
      text = function(r) return r.depositLost > 0 and tint(unit(r.depositLost), "red") or tint("0", "dim") end },
    { key = "net", title = A.L["Sales net"], tip = A.L["Gross sales minus the AH cut, deposits lost and cancel fees. Purchases are not taken off."],
      width = 68, align = "RIGHT", text = function(r) return S.Signed(r.net, unit) end },
    { key = "profit", title = A.L["Profit"], width = 70, align = "RIGHT", text = profit },
    { key = "profitPct", drop = 4, title = A.L["Profit %"], width = 48, align = "RIGHT", text = profitPct },
  }
  local function openMarket(d) UI.PeekItem(d.itemID and tostring(d.itemID) or ("n:" .. d.itemName)) end
  local ilist = UI.CreateList(its, icols, { id = "stats.items", ownMenu = true, minFlex = 130, sortKey = "net", sortAsc = false, onSort = function() page:Select("items") end,
    onClick = function(d, button)
      if button == "RightButton" then return page:OpenItemMenu(d) end
      openMarket(d)
    end,
    onTooltip = function(d, tip)
      tip = S.TipOn(tip)
      if d.avgCost then
        tip:Line(" ")
        tip:Line(A.L["Cost basis %s (%s)"]:format(U.CoinsShort(d.avgCost), A.Cost.SOURCE_LABEL[d.costSource]), "white")
      end
      if d.sellChance then
        tip:Line(" ")
        tip:Line(A.L["Sell chance %.0f%% in %dh (%s)"]:format(d.sellChance * 100,
          d.exposure.horizon, d.exposure.confidence), "white", true)
        if A.Mode.Pro() then
          tip:Line(A.L["Rate: %.2f sold per unit-day"]:format(d.exposure.lambda), "dim")
        end
      elseif d.exposure and d.exposure.noData then
        tip:Line(" ")
        tip:Data(A.L["Sell chance"], A.SellChance.NO_DATA, "muted")
      end
      local stop = stopOf(d)
      if stop then tip:Line(A.L["Stop posting: %s (30d)"]:format(stop), "red", true) end
      local h = A.ItemStats.Hint(A.DB.Get(), { itemID = d.itemID, vk = d.vk, name = d.itemName }, time())
      local rows = A.Tooltip.HintText(h)
      if rows then
        tip:Line(" ")
        for _, r in ipairs(rows) do tip:Line(r.text .. "  " .. r.right, "white", true) end
      end
      local tags = A.Tags.TagsOf(A.DB.Get(), { itemID = d.itemID, itemName = d.itemName, link = d.link })
      if #tags > 0 then tip:Line(A.L["Tags: %s"]:format(table.concat(tags, ", ")), "blue") end
      tip:Hint("right", A.L["cost and tags"])
    end,
    emptyText = A.L["No items traded in this range"], emptyHint = function() return UI.FilterHint({ range = true }) end, emptyAction = UI.ShowAllAction({ range = true }) })
  local iLegend = textBlock(its, nil, "foot", 4)
  iLegend:SetText(A.L["* cost is not from your purchases (set by you or estimated).   ! stop posting: it keeps losing deposits (30 days)."])
  ilist.frame:SetPoint("TOPLEFT", ibar, "BOTTOMLEFT", 0, -6)
  ilist.frame:SetPoint("BOTTOMRIGHT", iLegend, "TOPRIGHT", 0, 0)
  page.itemList = ilist

  -- Last 30 days of Auctionator lows for the sparkline, cached until the next refresh.
  function its.SparkValues(r)
    if not r.itemID then return nil end
    local key = r.vk or tostring(r.itemID) -- a random-suffix version's own Auctionator key
    local v = its.sparks[key]
    if v == nil then
      v = {}
      local cut = time() - SPARK_DAYS * 86400
      for _, h in ipairs(A.History.History(key)) do if h.t >= cut then v[#v + 1] = h.low end end
      its.sparks[key] = v
    end
    return v
  end

  -- Right-click menu: manual cost and the item's tags.
  function page:OpenItemMenu(d)
    UI.OpenMenu(UIParent, function(_, root)
      root:CreateTitle(d.itemName)
      root:CreateButton(A.L["Set cost per unit..."], function()
        if StaticPopup_Show then StaticPopup_Show("FAL_SET_COST", d.itemName, nil, { itemID = d.itemID, vk = d.vk, name = d.itemName }) end
      end)
      root:CreateDivider()
      root:CreateTitle(A.L["Tags"])
      local db = A.DB.Get()
      local item = { itemID = d.itemID, itemName = d.itemName, link = d.link }
      for _, tag in ipairs(A.Tags.List(db)) do
        root:CreateCheckbox(tag, function() return A.Tags.Has(db, tag, item) end, function()
          A.Tags.Set(db, tag, item, not A.Tags.Has(db, tag, item))
          A.Data.Changed()
        end)
      end
      root:CreateButton(A.L["New tag..."], function()
        if StaticPopup_Show then StaticPopup_Show("FAL_NEW_TAG", nil, nil, item) end
      end)
      if d.itemID then root:CreateDivider(); UI.AddItemEntries(root, d.itemID, { name = d.itemName }) end
    end)
  end

  -- Every item of the range, unsorted, in the page cache (one Q.Items per data version and view). Search, sort and
  -- the CSV work on this list; the search is a name filter over the rows, so typing or sorting never queries again.
  local function baseItemRows()
    local c = page.cache
    if not c.ItemRows then
      local db, now = A.DB.Get(), time()
      c.ItemRows = M.FillItemIDs(db, now, Q.Items(db, UI.Range(), UI.state.char, now, ctx.Extra()))
    end
    return c.ItemRows
  end

  -- The table's rows: the search applied, in the table's sort order (a new list; the rows are shared).
  function page:ItemRows()
    local rows = {}
    local needle = its.search ~= "" and its.search:lower() or nil
    for _, r in ipairs(baseItemRows()) do
      if not needle or r.itemName:lower():find(needle, 1, true) then rows[#rows + 1] = r end
    end
    return Q.Sort(rows, ilist.sortKey, ilist.sortAsc)
  end

  function its.Refresh()
    its.sparks = {}
    local rows = page:ItemRows()
    ilist:SetRows(rows)
    its.count = #rows
    icount:SetText((#rows == 1 and A.L["%s item"] or A.L["%s items"]):format(#rows))
  end

  -- ## Selection and refresh -----------------------------------------------------------
  local function detailText(key, st)
    local m, L, R = st.money, st.listings, st.records
    if key == "money" then return plural(m.activeDays, A.L["day with activity"], A.L["days with activity"])
    elseif key == "listings" then return plural(L.posts, A.L["posting"], A.L["postings"]) .. ", " .. plural(L.soldCount, A.L["sale"], A.L["sales"])
    elseif key == "losses" then return plural(L.expiredCount + L.cancelledCount, A.L["failed posting"], A.L["failed postings"])
    elseif key == "records" then return A.L["%s traded"]:format(plural(R.distinctItems, A.L["item"], A.L["items"]))
    elseif key == "chars" then return plural(select(2, ST.Worth(UI.state.char)), A.L["character"], A.L["characters"]) -- the ones listed
    elseif key == "tags" then return plural(#st.tags, A.L["tag"], A.L["tags"])
    elseif key == "items" then return plural(R.itemRows, A.L["item"], A.L["items"]) end
    return page:ExtraDetail(key, st) or ""
  end

  local function showHeader()
    local st = page.stats
    local key = page.section
    local def = { label = key }
    for _, d in ipairs(ST.SECTIONS) do if d.key == key then def = d end end
    title:SetText(def.label)
    if not st then subParts = nil; sub:SetText(""); return end
    -- A chip for each pick the section follows; what it ignores is named by its scope text instead
    local ignores, lead = def.ignores or {}, {}
    for _, text in ipairs(def.scope or {}) do lead[#lead + 1] = tint(text, "accent") end
    if not ignores.range then lead[#lead + 1] = tint(UI.RANGE_NAME and UI.RANGE_NAME[UI.Range()] or UI.Range(), "accent") end
    local ah = UI.state.ah
    if ah and not ignores.ah then lead[#lead + 1] = tint(A.L["%s AH"]:format(UI.AH_LABEL[ah] or ah), "accent") end
    subParts = { lead = table.concat(lead, "  "), detail = tint(detailText(key, st), key == "losses" and "orange" or "green") }
    if not ignores.char then subParts.who = tint(UI.state.char or A.L["all characters"], "muted") end
    fitSub()
  end
  page.header = { title = title, sub = sub }

  -- The section list's headline for key: Stats.Headline, or the section's own (ExtraHead); "-" when there is nothing.
  local function headline(key, st)
    local text, color = ST.Headline(key, st, UI.state.char)
    local xt, xc, xtip = page:ExtraHead(key)
    if xt then text, color = xt, xc end
    page.rows[key].headTip = xtip or HEAD_GLOSS[key]
    if st.empty and not ST.Shows(key, st) then text, color = "-", "dim" end
    page.rows[key].headText = tint(text, color) -- the caller paints (Refresh once for all sections, Select)
  end

  -- The rows' colours: the selected label and headline gold. Re-run on a skin change.
  function page:PaintRows()
    for k, row in pairs(self.rows) do
      local c = k == self.section and C.gold or C.text
      row.name:SetTextColor(c[1], c[2], c[3])
      if row.headText then row.head:SetText(row.headText) end
      row.head:SetTextColor(c[1], c[2], c[3])
      fitRow(row)
    end
  end
  S.OnSkin(function() page:PaintRows() end)
  S.OnTextSize(fitRows)

  function page:Select(key)
    local view = ST.ALIAS_VIEWS[key] -- an old key opens its part of the section that took it over
    local wanted = ST.SectionKey(key)
    key = ST.SectionKey(wanted, A.Mode.Pro())
    self.section = key
    if view and key == wanted and self.sections[key].SetView then
      self.sections[key].SetView(view, true) -- Refresh below shows it
    end
    -- Overview can be shown in Ledger mode without replacing a saved trading section.
    if key == wanted then UI.Settings().statsSection = key end
    self:SetRail(key == "items")
    for k, row in pairs(self.rows) do
      local on = k == key
      row.sel:SetShown(on)
      row.selBar:SetShown(on)
    end
    local st = self.stats
    -- Without an AH record in the range, Stats.Shows picks the sections that still have numbers
    local shown = not st or ST.Shows(key, st)
    for k, s in pairs(self.sections) do
      local on = k == key and shown
      s:SetShown(on); s.scroll:SetShown(on)
    end
    empty:SetShown(not shown)
    showHeader()
    local s = self.sections[key]
    if st and shown and s.Refresh then s.Refresh(st) end
    if st then headline(key, st) end -- the section just computed what its headline shows
    self:PaintRows()
    if self.scrolledTo ~= key then -- a refresh of the same section leaves both scrolls where the player put them
      s.scroll:SetVerticalScroll(0); showRow(key); self.scrolledTo = key
    end
    fitSection(s)
  end
  S.OnRelayout(function()
    local s = page.section and page.sections[page.section]
    if s and s:IsVisible() then fitSection(s) end
  end)

  function page:Compute()
    return ST.Cached(A.DB.Get(), UI.Range(), UI.state.char, time(), ctx.Extra())
  end

  -- Only the numbers every headline needs are computed here (Stats.Compute, memoised per data version and view); the
  -- selected section computes its own on top, and keeps them in page.cache.
  function page:Refresh()
    if not A.DB.ready then return end
    if self.rowsDirty then layoutRows() end
    local st = self:Compute()
    self.stats = st
    self.cache = ST.Scratch(A.DB.Get(), UI.Range(), UI.state.char, time(), ctx.Extra())
    self.overview = nil
    for _, d in ipairs(ST.SECTIONS) do headline(d.key, st) end
    self:Select(self.pendingSection or UI.Settings().statsSection)
    self.pendingSection = nil
  end

  -- Leave a closed page alone; its next Refresh applies the new mode.
  A.Mode.Subscribe(function(pro)
    if rowsPro == pro then return end
    if not f:IsVisible() then page.rowsDirty = true; return end
    layoutRows()
    page:Select(UI.Settings().statsSection)
  end)

  function page:Export()
    if not A.DB.ready then return end
    if self.section == "items" then return ST.ItemsCSV(self:ItemRows()) end
    return ST.CSV(self:Compute())
  end

  return page
end
