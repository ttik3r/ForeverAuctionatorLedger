-- The Ledger home's Detailed panels and the Goblinomics ribbon (FAL-402), used by UI/LedgerPage.lua:
--   UI.LedgerWealth(parent, ctx)  Wealth: per character a trend of the running net of its records over the range, its
--     net worth and Δ (recorded net + held stock change), the Total row and the Stock line, then the held stock block
--     at the Bags change window (change, now vs then, top losers and gainers, the rest, the items without an old
--     price) with a "Bags > Stash" link.
--   UI.LedgerFlow(parent, ctx)  Where gold came from, Detailed: diverging bars (out left, in right) by size of net, the
--     smallest sources under 1g folded only when the rows do not fit, Other open into its sources (its own Net faded
--     while open), the footer Recorded · Gold on hand · Not explained. Linked to the profit chart: a row lights its bar
--     parts, a bar shows that bucket's sources.
--   UI.LedgerRibbon(parent, ctx)  From your tools on one line (ToolsCard.Lines), each part opening its tool.
-- Numbers come from Ledger/DeskData.lua.
local A = FAL
local UI = A.UI
local S = UI.Skin
local C = S.C
local U = A.Util
local DD = A.DeskData
local L = A.L
local SP = S.Space

local WHITE = "Interface\\Buttons\\WHITE8X8"
-- the narrowest category bar behind a label, and how far the label's text starts into it (past its 2 px edge)
local CAT_MIN, CAT_PAD = 4, 6

local function tipOff() if GameTooltip then GameTooltip:Hide() end end
local function rowH() return S.PanelRowH() end
local function textW(fs) return math.ceil((fs.GetUnboundedStringWidth or fs.GetStringWidth)(fs) or 0) end
local function button(parent)
  local b = CreateFrame("Button", nil, parent)
  b:SetHighlightTexture(WHITE, "ADD")
  S.SetColor(b:GetHighlightTexture(), C.hi)
  b:SetScript("OnLeave", tipOff)
  return b
end
-- A text link in the panel's label font ("Bags > Stash").
local function link(parent, text, onClick)
  local b = CreateFrame("Button", nil, parent)
  b.fs = S.ButtonText(b, S.Fonts.label, text)
  b.fs:SetTextColor(C.accent[1], C.accent[2], C.accent[3])
  b:SetSize(textW(b.fs) + 8, 16)
  b:SetScript("OnClick", onClick)
  b:SetScript("OnEnter", function(self) self.fs:SetTextColor(C.num[1], C.num[2], C.num[3]) end)
  b:SetScript("OnLeave", function(self) self.fs:SetTextColor(C.accent[1], C.accent[2], C.accent[3]) end)
  return b
end
local function money(v) return S.Signed(v, U.CoinsUnit) end
local WINDOW_NAME = { [1] = L["24 hours"], [3] = L["3 days"], [7] = L["7 days"] }
local WINDOW_SHORT = { [1] = L["24h"], [3] = L["72h"], [7] = L["7d"] }

-- Capital tied up (the Stock line here, the Stock tile on the Ledger page): R is the Capital summary.
function UI.CapitalTip(owner, R)
  local tip = S.Tip(owner, "ANCHOR_RIGHT")
  if not tip then return end
  tip:Title(L["Capital tied up"])
  tip:Money(L["Value after AH cut"], R.value)
  tip:Money(L["At cost"], R.cost)
  tip:Money(L["Unrealised P/L"], R.unrealised, true)
  if R.underwater > 0 then tip:Data(L["Underwater"], L["%s items, %s at risk"]:format(R.underwater, U.CoinsShort(R.atRisk)), "red") end
  if R.uncounted > 0 then
    tip:Foot((R.uncounted == 1 and L["%s item not counted: no price or no known cost."] or L["%s items not counted: no price or no known cost."]):format(R.uncounted))
  end
  tip:Foot(L["Days to turn: held units over your own sale rate, weighted by gold."])
  if A.Mode.Pro() and A.Modules.On("stats") then tip:Hint("click", L["open Stats > Capital"]) end
  tip:Show()
end

-- Gold on hand (the footer here, the foot of Where gold came from on the Ledger page): d has since, held, unexplained, inMail.
function UI.GoldOnHandTip(owner, d)
  local tip = S.Tip(owner, "ANCHOR_LEFT")
  if not tip then return end
  tip:Title(L["Gold on hand"])
  tip:Money(L["Change since %s"]:format(U.DateText(d.since, "%H:%M")), d.held, true)
  tip:Money(L["Recorded, transfers included"], d.held - d.unexplained, true)
  tip:Money(L["Not explained"], d.unexplained, true)
  if d.inMail then tip:Money(L["In the mail"], d.inMail) end
  tip:Foot(L["Gold with no record, like mail taken before the addon loaded or a character played without it."])
  tip:Line(L["Counts from the start of the UTC day the range starts in; a character first seen later counts from the day after its first reading."], "dim", true)
  tip:Show()
end

-- ## Wealth ----------------------------------------------------------------------
-- The character rows that fit show; with more characters the wheel scrolls them (FAL-639), Total and Stock stay put.
function UI.LedgerWealth(parent, ctx)
  local p = S.Panel(parent, { title = L["Wealth"] })
  local W = { panel = p, rows = {} }
  local head = CreateFrame("Frame", nil, p)
  W.head = head
  head.trend = S.Text(head, S.FONT_LABEL, "CENTER", C.muted); head.trend:SetText(L["TREND"])
  head.total = S.Text(head, S.FONT_LABEL, "RIGHT", C.muted); head.total:SetText(L["TOTAL"])
  head.delta = S.Text(head, S.FONT_LABEL, "RIGHT", C.muted)
  local function newRow()
    local r = button(p)
    r.name = S.Text(r, S.FONT_SMALL)
    r.spark = S.Sparkline(r, 60, 12)
    r.total = S.Text(r, S.FONT_SMALL, "RIGHT")
    r.delta = S.Text(r, S.FONT_SMALL, "RIGHT")
    r:SetScript("OnEnter", function(self)
      local d = self.d
      if not d then return end
      local tip = S.Tip(self, "ANCHOR_RIGHT")
      if not tip then return end
      tip:Title(self.title or d.char)
      tip:Money(L["Net worth"], d.value)
      tip:Money(L["Recorded"], d.recorded, true)
      tip:Money(L["Held stock change"] .. " (" .. WINDOW_NAME[W.deltaDays] .. ")", d.held, true)
      tip:Gap():Line(L["Δ = records + stock value change"], "calc", true)
      tip:Show()
    end)
    return r
  end
  local function row(i)
    if not W.rows[i] then W.rows[i] = newRow() end
    return W.rows[i]
  end
  local total = newRow()
  total.rule = total:CreateTexture(nil, "ARTWORK")
  total.rule:SetHeight(1)
  total.rule:SetPoint("TOPLEFT", total, "TOPLEFT", SP.xs, 0)
  total.rule:SetPoint("TOPRIGHT", total, "TOPRIGHT", -SP.xs, 0)
  S.SetColor(total.rule, C.border)
  total.title = L["Total"]
  W.total = total
  local stock = button(p)
  stock.text = S.Text(stock, S.FONT_SMALL)
  stock.text:SetPoint("LEFT", stock, "LEFT", SP.s, 0)
  stock.text:SetPoint("RIGHT", stock, "RIGHT", -SP.s, 0)
  stock.text:SetWordWrap(false)
  stock:SetScript("OnClick", function() if A.Mode.Pro() then ctx.Go("stats", "capital") end end)
  stock:SetScript("OnEnter", function(self)
    if not (GameTooltip and self.summary and self.R) then return end
    UI.CapitalTip(self, self.R)
  end)
  W.stock = stock
  -- the held stock block
  local held = CreateFrame("Frame", nil, p)
  W.held = held
  held.title = S.Heading(held, L["Held stock"], "panel")
  held.title:SetPoint("TOPLEFT", held, "TOPLEFT", SP.s, -2)
  held.link = link(held, L["Bags > Stash"], function()
    ctx.Go("bags")
    local bp = ctx.Page("bags")
    if bp and bp.columns then bp.columns:SetView("stash") end
  end)
  held.link:SetPoint("TOPRIGHT", held, "TOPRIGHT", -2, 0)
  W.stashLink = held.link
  held.line = S.Text(held, S.FONT_SMALL); held.line:SetWordWrap(false)
  held:EnableMouse(true)
  held:SetScript("OnEnter", function()
    if not GameTooltip then return end
    S.Tip(held, "ANCHOR_RIGHT"):Title((held.title:GetText() or "") .. (held.title.chip:GetText() or "")):Line(held.fullLine, "white", true)
      :Foot(held.fullFoot):Show()
  end)
  held:SetScript("OnLeave", tipOff)
  held.lose = S.Text(held, S.FONT_SMALL, "LEFT", C.red); held.lose:SetText(L["Top losers"])
  held.gain = S.Text(held, S.FONT_SMALL, "LEFT", C.green); held.gain:SetText(L["Top gainers"])
  held.items = {}
  for i = 1, 6 do
    local it = CreateFrame("Frame", nil, held)
    it.name = S.Text(it, S.FONT_SMALL); it.name:SetWordWrap(false)
    it.v = S.Text(it, S.FONT_SMALL, "RIGHT")
    it.name:SetPoint("LEFT", it, "LEFT", 0, 0)
    it.v:SetPoint("RIGHT", it, "RIGHT", 0, 0)
    it.name:SetPoint("RIGHT", it.v, "LEFT", -4, 0)
    it:EnableMouse(true)
    it.hover = it:CreateTexture(nil, "BACKGROUND") -- the row hover every Ledger panel row has
    it.hover:SetAllPoints()
    S.SetColor(it.hover, C.hi)
    it.hover:Hide()
    it:SetScript("OnEnter", function(self)
      self.hover:Show()
      if not GameTooltip then return end
      S.Tip(self, "ANCHOR_RIGHT"):Title(self.name:GetText()):Money(L["Held stock change"], self.change, true):Show()
    end)
    it:SetScript("OnLeave", function(self) self.hover:Hide(); tipOff() end)
    held.items[i] = it
  end
  held.foot = S.Text(held, S.FONT_SMALL, "LEFT", C.muted); held.foot:SetWordWrap(false)
  local data, H, window, names, fill
  W.scroll = S.RowScroller(p, function() W:Layout() end)

  local function placeRow(r, y, w, inset)
    local lh = rowH()
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", p, "TOPLEFT", SP.xs, -y)
    r:SetSize(w - 2 * SP.xs, lh)
    local dw, tw = math.ceil(w * 0.2), math.ceil(w * 0.22)
    r.delta:ClearAllPoints(); r.delta:SetPoint("RIGHT", r, "RIGHT", -SP.s, 0); r.delta:SetWidth(dw)
    r.total:ClearAllPoints(); r.total:SetPoint("RIGHT", r, "RIGHT", -SP.s - SP.xs - dw, 0); r.total:SetWidth(tw)
    local sw = math.max(0, math.min(70, w - 2 * SP.xs - 2 * SP.s - SP.l - dw - tw - 60))
    r.spark:ClearAllPoints(); r.spark:SetPoint("RIGHT", r, "RIGHT", -SP.s - 2 * SP.xs - dw - tw, 0)
    r.spark:SetSize(math.max(1, sw), math.max(6, lh - 4)); r.spark:SetShown(sw >= 20)
    r.spark:SetData(r.d and r.d.spark)
    r.name:ClearAllPoints(); r.name:SetPoint("LEFT", r, "LEFT", SP.s + (inset or 0), 0)
    r.name:SetPoint("RIGHT", r.spark, "LEFT", -SP.xs, 0)
    return lh
  end

  function W:Layout()
    local w, h = p:GetWidth() or 0, p:GetHeight() or 0
    if w <= 1 or not data then return end
    local lh = rowH()
    UI.FitRangeHeader(p.title, w - 2 * SP.m, L["Wealth"], UI.Range(), nil)
    -- the held block at the bottom: title, change, two headings, up to 3 items each side, the footer; fewer items
    -- when the characters would get no row
    local nItems = math.max(#H.losers, #H.gainers)
    local function heldH(k) return (k > 0 and 4 or 3) * lh + k * lh + 4 end
    local headY = S.HeadH()
    local fixed = headY + lh + 2 * lh + 2 * lh -- heads, Total, Stock (up to two lines)
    while nItems > 0 and h - fixed - heldH(nItems) < lh do nItems = nItems - 1 end
    local hh = heldH(nItems)
    held:ClearAllPoints()
    held:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", SP.xs, SP.xs)
    held:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -SP.xs, SP.xs)
    held:SetHeight(hh)
    held.line:ClearAllPoints(); held.line:SetPoint("TOPLEFT", held, "TOPLEFT", SP.s, -lh - 2); held.line:SetPoint("RIGHT", held, "RIGHT", -SP.s, 0)
    held.line:SetText(held.fullLine)
    if textW(held.line) > w - 2 * SP.m then held.line:SetText(held.shortLine) end
    local colW = math.floor((w - 2 * SP.xs - 2 * SP.s - SP.s - SP.xs) / 2)
    held.lose:ClearAllPoints(); held.lose:SetPoint("TOPLEFT", held, "TOPLEFT", SP.s, -2 * lh - 2)
    held.gain:ClearAllPoints(); held.gain:SetPoint("TOPLEFT", held, "TOPLEFT", SP.s + colW + SP.s + SP.xs, -2 * lh - 2)
    held.lose:SetShown(nItems > 0); held.gain:SetShown(nItems > 0)
    local other = H.other
    for i, it in ipairs(held.items) do
      local side, k = i <= 3 and 0 or 1, (i - 1) % 3 + 1
      local d = (side == 0 and H.losers or H.gainers)[k]
      it:SetShown(d ~= nil and k <= nItems)
      if d and k > nItems then other = other + d.change end
      it:ClearAllPoints()
      it:SetPoint("TOPLEFT", held, "TOPLEFT", SP.s + side * (colW + SP.s + SP.xs), -(2 + k) * lh - 2)
      it:SetSize(colW - 4, lh)
    end
    held.foot:ClearAllPoints(); held.foot:SetPoint("BOTTOMLEFT", held, "BOTTOMLEFT", SP.s, 2); held.foot:SetPoint("RIGHT", held, "RIGHT", -SP.s, 0)
    local rest = L["Other items %s"]:format(money(other))
    held.fullFoot = H.missing > 0 and (rest .. " · " .. L["%s items had no price then, left out"]:format(H.missing)) or rest
    held.foot:SetText(held.fullFoot)
    if textW(held.foot) > w - 2 * SP.m then held.foot:SetText(rest) end
    -- the characters that fit, then Total and Stock
    stock.text:SetWordWrap(false)
    local stockH = stock:IsShown() and lh + 2 or 0
    local room = h - headY - lh - lh - stockH - hh - 6
    local fit = math.max(1, math.floor(room / lh))
    local dw = math.ceil(w * 0.2)
    head:ClearAllPoints(); head:SetPoint("TOPLEFT", p, "TOPLEFT", SP.xs, -headY); head:SetSize(w - 2 * SP.xs, lh)
    head.delta:ClearAllPoints(); head.delta:SetPoint("RIGHT", head, "RIGHT", -SP.s, 0); head.delta:SetWidth(dw)
    head.total:ClearAllPoints(); head.total:SetPoint("RIGHT", head, "RIGHT", -SP.s - SP.xs - dw, 0); head.total:SetWidth(math.ceil(w * 0.22))
    head.trend:ClearAllPoints(); head.trend:SetPoint("RIGHT", head, "RIGHT", -SP.s - 2 * SP.xs - dw - math.ceil(w * 0.22), 0); head.trend:SetWidth(math.max(70, textW(head.trend)))
    head.delta:SetText(L["Δ %s"]:format(UI.ShortRangeName(UI.Range()) or ""))
    local y = headY + lh
    local shown = math.min(#data.rows, fit)
    local off = W.scroll:Set(#data.rows, shown)
    for i = 1, math.max(shown, #W.rows) do
      local d = i <= shown and data.rows[off + i] or nil
      local r = d and row(i) or W.rows[i]
      r:SetShown(d ~= nil)
      if d then
        fill(r, d, A.Inventory.ShortName(d.char, names):match("^[^%-]+") or d.char)
        placeRow(r, y, w)
        y = y + lh
      end
    end
    W.scroll:Place(headY + lh, shown * lh)
    placeRow(total, y + 2, w)
    y = y + lh + 4
    stock:ClearAllPoints()
    stock:SetPoint("TOPLEFT", p, "TOPLEFT", SP.xs, -y)
    stock:SetSize(w - 2 * SP.xs, lh)
    stock.text:SetText(stock.summary or "")
    if stock.R and textW(stock.text) > w - 2 * SP.m then stock.text:SetText(L["Stock"] .. " " .. U.CoinsUnit(stock.R.value)) end
    W.shown = shown
  end

  function fill(r, d, title)
    r.d = d
    r.name:SetText(title)
    r.total:SetText(U.CoinsCompact(d.value))
    r.delta:SetText(money(d.delta))
  end

  function W:Refresh(db, now, range, char, extra, storage, capitalLine, capitalR, buckets)
    local d = UI.Settings().bagsWindow
    window = (d == 1 or d == 3) and d or 7
    W.deltaDays = DD.HeldDays(range, now)
    data = DD.Wealth(db, range, char, now, extra, storage, W.deltaDays, buckets)
    H = DD.HeldBlock(storage, window)
    names = {}
    for _, d in ipairs(data.rows) do names[#names + 1] = d.char end
    fill(total, data.total, L["Total"])
    stock:SetShown(capitalLine ~= nil)
    stock.summary, stock.R = capitalLine, capitalR
    held.link:SetShown(A.Modules.PageOn("bags"))
    held.title.chip:SetText(" · " .. WINDOW_NAME[window])
    local pct = H.pct and S.Color(" (" .. S.Pct(H.pct, 1) .. ")", "muted") or ""
    held.shortLine = money(H.change) .. pct
    held.fullLine = held.shortLine .. "  " .. S.Color(L["%s now, %s %s ago"]:format(U.CoinsShort(H.now),
      U.CoinsShort(H.before), WINDOW_SHORT[window]), "muted")
    for i, it in ipairs(held.items) do
      local d = i <= 3 and H.losers[i] or H.gainers[i - 3]
      if d then
        it.name:SetText(S.ItemName(A.Market.NameOf(d.itemID) or ("#" .. d.itemID), d.itemID))
        it.v:SetText(money(d.change))
        it.change = d.change
      end
    end
    self:Layout()
  end
  p:SetScript("OnSizeChanged", function() W:Layout() end)
  S.OnRelayout(function() W:Layout() end) -- the first row sits S.HeadH() under the title, which follows the text size
  return W
end

-- ## Where gold came from, Detailed -----------------------------------------------------------
function UI.LedgerFlow(parent, ctx)
  local p = S.Panel(parent, { title = L["Where gold came from"] })
  local F = { panel = p, rows = {}, open = {}, offset = 0 }
  local head = CreateFrame("Frame", nil, p)
  F.head = head
  head.src = S.Text(head, S.FONT_LABEL, "LEFT", C.muted); head.src:SetText(L["SOURCE"])
  head.out = S.Text(head, S.FONT_LABEL, "LEFT", C.muted); head.out:SetText(L["← out"])
  head.inn = S.Text(head, S.FONT_LABEL, "RIGHT", C.muted); head.inn:SetText(L["in →"])
  head.net = S.Text(head, S.FONT_LABEL, "RIGHT", C.muted); head.net:SetText(L["NET"])
  local foot = CreateFrame("Frame", nil, p)
  foot:EnableMouse(true)
  foot.text = S.Text(foot, S.FONT_SMALL, "LEFT", C.muted)
  foot.text:SetPoint("TOPLEFT", foot, "TOPLEFT", SP.s, 0)
  foot.text:SetPoint("BOTTOMRIGHT", foot, "BOTTOMRIGHT", -SP.s, 0)
  foot.text:SetWordWrap(true)
  foot:SetScript("OnEnter", function(self)
    local R = self.data
    if R and R.since then UI.GoldOnHandTip(self, R) end
  end)
  foot:SetScript("OnLeave", tipOff)
  F.foot = foot
  local data, lines, fit, bucket = nil, {}, 0, nil

  -- the chart keys a line stands for
  local function keysOf(d)
    local set = {}
    if d.fold then for _, r in ipairs(d.rows) do set[r.kind or r.key] = true end
    else set[d.kind or d.key] = true end
    return set
  end
  local function row(i)
    if F.rows[i] then return F.rows[i] end
    local r = button(p)
    -- the category bar behind the label (its share of the largest in or out; a fold row has none)
    r.catBar = r:CreateTexture(nil, "BACKGROUND")
    r.catEdge = r:CreateTexture(nil, "BORDER")
    r.label = S.Text(r, S.FONT_SMALL); r.label:SetWordWrap(false)
    r.track = r:CreateTexture(nil, "BORDER"); S.SetColor(r.track, C.grid)
    r.barOut = r:CreateTexture(nil, "ARTWORK"); S.SetColor(r.barOut, C.red, 0.8)
    r.barIn = r:CreateTexture(nil, "ARTWORK"); S.SetColor(r.barIn, C.green, 0.8)
    r.net = S.Text(r, S.FONT_SMALL, "RIGHT"); r.net:SetWordWrap(false)
    r:SetScript("OnClick", function(self)
      local d = self.d
      if not d then return end
      if d.fold or d.kids then
        local key = d.fold and ("more:" .. (d.parent or "")) or d.key
        F.open[key] = not F.open[key]
        F:Fill()
      elseif A.Modules.On("stats") then ctx.Go("stats", "money") end
    end)
    r:SetScript("OnEnter", function(self)
      local d = self.d
      if not d then return end
      if F.chart then F.chart:Highlight(keysOf(d)) end
      local tip = S.Tip(self, "ANCHOR_LEFT")
      if not tip then return end
      tip:Title(self.label:GetText() or "")
      tip:Money(L["In"], d.inn)
      tip:Money(L["Out"], d.out)
      tip:Money(L["Net"], d.net, true)
      if d.fold then
        tip:Gap()
        for _, r in ipairs(d.rows) do tip:Money(r.label, r.net, true) end
      end
      if d.fold or d.kids then tip:Hint("click", L["open or close it"])
      elseif A.Modules.On("stats") then tip:Hint("click", L["open Stats > Gold flow"]) end
      tip:Show()
    end)
    r:SetScript("OnLeave", function()
      tipOff()
      if F.chart then F.chart:Highlight(nil) end
    end)
    F.rows[i] = r
    return r
  end
  p:EnableMouseWheel(true)
  p:SetScript("OnMouseWheel", function(_, delta)
    local max = math.max(0, #lines - fit)
    F.offset = math.max(0, math.min(max, F.offset - delta))
    F:Draw()
  end)

  -- The lines: the rows folded to fit, Other's sources under it when open, a fold row's sources when open.
  function F:Fill()
    if not data then return end
    lines = {}
    local top = DD.FoldSources(data.rows, fit)
    local function add(list, indent, parent)
      for _, d in ipairs(list) do
        if d.fold then d.parent = parent end
        lines[#lines + 1] = { d = d, indent = indent }
        if d.fold and F.open["more:" .. (parent or "")] then
          add(d.rows, indent + 10, parent)
        elseif d.kids and F.open[d.key] then
          add(DD.FoldSources(d.kids, math.max(1, fit - #top)), indent + 10, d.key)
        end
      end
    end
    add(top, 0, nil)
    F.lines = lines
    F.offset = math.max(0, math.min(F.offset, #lines - fit))
    self:Draw()
  end

  -- an Other or fold row open: its sources show under it
  local function opened(d)
    if d.fold then return F.open["more:" .. (d.parent or "")] end
    return d.kids and #d.kids > 0 and F.open[d.key]
  end
  local function labelOf(d)
    if d.fold then return L["+%s more under 1g"]:format(#d.rows) .. (opened(d) and " -" or " +") end
    if d.kids and #d.kids > 0 then return d.label .. S.Color(opened(d) and " -" or " +", "muted") end
    return d.label
  end
  local function bucketNet(d)
    if d.fold then
      local net
      for _, child in ipairs(d.rows) do
        local v = bucketNet(child)
        if v then net = (net or 0) + v end
      end
      return net
    end
    if d.kind then return bucket.otherSources and bucket.otherSources[d.key] end
    return bucket.parts[d.key]
  end

  function F:Draw()
    local w = p:GetWidth() or 0
    if not data or w <= 1 then return end
    local lh = rowH()
    -- the Net column as wide as its widest text, so amounts under 1g never clip
    local probe = row(1).net
    local nw = textW(head.net)
    local max = 1
    for _, e in ipairs(lines) do
      local d = e.d
      local v = d.net
      if bucket then v = bucketNet(d) end
      if v then probe:SetText(money(v)); nw = math.max(nw, textW(probe)) end
      if bucket then max = math.max(max, math.abs(v or 0)) else max = math.max(max, d.inn, d.out) end
    end
    nw = nw + 4
    local barW = math.max(0, math.min(110, math.floor((w - 2 * SP.xs - nw - 90) * 0.5)))
    local headY = S.HeadH()
    head:ClearAllPoints(); head:SetPoint("TOPLEFT", p, "TOPLEFT", SP.xs, -headY); head:SetSize(w - 2 * SP.xs, lh)
    head.src:ClearAllPoints(); head.src:SetPoint("LEFT", head, "LEFT", SP.s + CAT_PAD, 0)
    head.net:ClearAllPoints(); head.net:SetPoint("RIGHT", head, "RIGHT", -SP.s, 0)
    local cx = w - 2 * SP.xs - SP.s - nw - SP.s - barW / 2
    head.out:ClearAllPoints(); head.out:SetPoint("RIGHT", head, "LEFT", cx - 2, 0)
    head.inn:ClearAllPoints(); head.inn:SetPoint("LEFT", head, "LEFT", cx + 2, 0)
    head.out:SetShown(barW >= 40 and cx - 2 - textW(head.out) >= SP.s + CAT_PAD + 4 + textW(head.src))
    head.inn:SetShown(barW >= 40 and cx + 2 + textW(head.inn) <= w - 19 - textW(head.net))
    for i = 1, math.max(fit, #F.rows) do
      local e = lines[i + F.offset]
      local r = (i <= fit and e) and row(i) or F.rows[i]
      if r then
        r:SetShown(i <= fit and e ~= nil)
        if i <= fit and e then
          local d = e.d
          r.d = d
          r:ClearAllPoints()
          r:SetPoint("TOPLEFT", p, "TOPLEFT", SP.xs, -(headY + i * lh))
          r:SetSize(w - 2 * SP.xs, lh)
          r.net:ClearAllPoints(); r.net:SetPoint("RIGHT", r, "RIGHT", -SP.s, 0); r.net:SetWidth(nw)
          local v = d.net
          if bucket then
            v = bucketNet(d)
          end
          r.net:SetText(v and money(v) or S.Color("-", "dim"))
          r.net:SetAlpha(opened(d) and 0.25 or 1) -- open: the rows under it repeat its amount
          r:SetAlpha((bucket and not v) and 0.35 or 1)
          r.label:ClearAllPoints(); r.label:SetPoint("LEFT", r, "LEFT", SP.s + CAT_PAD + e.indent, 0)
          r.label:SetPoint("RIGHT", r, "LEFT", cx - barW / 2 - 4, 0)
          r.label:SetText(labelOf(d))
          -- the category bar: the source's share of the largest in or out (of the largest net while a chart bar is
          -- hovered), at most as wide as the label's column
          local colW = math.max(0, cx - barW / 2 - 4 - (SP.s + e.indent))
          local size = bucket and math.abs(v or 0) or math.max(d.inn, d.out)
          local cat = not d.fold and max > 0
          r.catBar:SetShown(cat); r.catEdge:SetShown(cat)
          if cat then
            local c = S.CatColor(d.kind or d.key)
            S.SetColor(r.catBar, c, 0.3)
            S.SetColor(r.catEdge, c, 1)
            local bw = math.min(colW, math.max(CAT_MIN, math.floor(size / max * colW + 0.5)))
            local bh = math.max(1, lh - 4)
            r.catBar:ClearAllPoints(); r.catBar:SetPoint("LEFT", r, "LEFT", SP.s + e.indent, 0); r.catBar:SetSize(bw, bh)
            r.catEdge:ClearAllPoints(); r.catEdge:SetPoint("LEFT", r, "LEFT", SP.s + e.indent, 0); r.catEdge:SetSize(2, bh)
          end
          local half = barW / 2
          local inn, out = d.inn, d.out
          if bucket then inn, out = math.max(0, v or 0), math.max(0, -(v or 0)) end
          r.track:SetShown(barW > 0); r.barIn:SetShown(barW > 0 and inn > 0); r.barOut:SetShown(barW > 0 and out > 0)
          r.track:ClearAllPoints(); r.track:SetPoint("LEFT", r, "LEFT", cx - half, 0); r.track:SetSize(math.max(1, barW), 6)
          r.barIn:ClearAllPoints(); r.barIn:SetPoint("LEFT", r, "LEFT", cx, 0); r.barIn:SetSize(math.max(1, inn / max * half), 6)
          r.barOut:ClearAllPoints(); r.barOut:SetPoint("RIGHT", r, "LEFT", cx, 0); r.barOut:SetSize(math.max(1, out / max * half), 6)
        end
      end
    end
  end

  function F:Layout()
    local w, h = p:GetWidth() or 0, p:GetHeight() or 0
    if w <= 1 or not data then return end
    local lh = rowH()
    UI.FitRangeHeader(p.title, w - 2 * SP.m, L["Where gold came from"], UI.Range(), L["Sources"])
    foot.text:SetWidth(w - 2 * SP.m)
    local fh = math.max(lh, math.ceil(foot.text:GetStringHeight() or lh) + 4)
    foot:ClearAllPoints()
    foot:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", SP.xs, SP.xs)
    foot:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -SP.xs, SP.xs)
    foot:SetHeight(fh)
    fit = math.max(1, math.floor((h - S.HeadH() - lh - fh - 8) / lh))
    F.fit = fit
    self:Fill()
  end

  function F:Refresh(db, now, range, char, extra)
    data = DD.FlowRows(db, range, char, now, extra)
    local R = data.sources
    foot.data = R
    local parts = { L["Recorded"] .. " " .. money(R.total.net) }
    if R.held then
      parts[2] = L["Gold on hand"] .. " " .. money(R.held) .. S.Color(" " .. L["since %s"]:format(date("%m-%d %H:%M", R.since)), "muted")
      parts[3] = L["Not explained"] .. " " .. money(R.unexplained)
      if R.inMail then parts[4] = L["In the mail"] .. " " .. U.CoinsUnit(R.inMail) end
    end
    foot.text:SetText(table.concat(parts, "  ·  ") .. S.Color("  (?)", "muted"))
    self:Layout()
  end
  -- A bar of the chart under the mouse: the list shows that bucket's sources (nil: back to the range).
  function F:ShowBucket(b)
    if bucket ~= b then bucket = b; self:Draw() end
  end
  p:SetScript("OnSizeChanged", function() F:Layout() end)
  S.OnRelayout(function() F:Layout() end)
  return F
end

-- ## From your tools, one line ---------------------------------------------------------------
local TOOL_COLOR = { todo = "gold", sniper = "blue", crafts = "blue", disenchant = "accent", vendor = "green", bags = "orange",
  market = "green", ah = "green", de = "accent" }
function UI.LedgerRibbon(parent, ctx)
  local f = CreateFrame("Frame", nil, parent)
  local R = { frame = f, items = {} }
  local list = {}
  local function open(line)
    local t = line.target
    if not t then return end
    if t.tool then ctx.Trade(t.tool) else ctx.Go(t.page, t.arg) end
  end
  local function item(i)
    if R.items[i] then return R.items[i] end
    local b = button(f)
    b.bg = b:CreateTexture(nil, "BACKGROUND"); b.bg:SetAllPoints(b); S.SetColor(b.bg, C.panel or C.bg, 0.9)
    b.edge = S.Border(b, C.border)
    b.dot = b:CreateTexture(nil, "ARTWORK"); b.dot:SetSize(6, 6); b.dot:SetPoint("LEFT", b, "LEFT", 6, 0)
    b.label = S.Text(b, S.FONT_SMALL, "LEFT", C.label); b.label:SetWordWrap(false)
    b.label:SetPoint("LEFT", b, "LEFT", 16, 0)
    b.go = S.Text(b, S.FONT_SMALL, "RIGHT", C.muted); b.go:SetText(">"); b.go:SetPoint("RIGHT", b, "RIGHT", -5, 0)
    b.value = S.Text(b, S.FONT_SMALL, "RIGHT"); b.value:SetWordWrap(false)
    b.value:SetPoint("RIGHT", b.go, "LEFT", -4, 0)
    b:SetScript("OnClick", function(self) if self.line then open(self.line) end end)
    b:SetScript("OnEnter", function(self)
      local l = self.line
      if not (l and GameTooltip) then return end
      local tip = S.Tip(self, "ANCHOR_BOTTOM"):Title(l.label)
      if l.text then tip:Line(l.text, "white", true) end
      if self.full and self.full ~= "" then tip:Line(self.full, "white", true) end
      tip:Show()
    end)
    b:SetScript("OnLeave", tipOff)
    R.items[i] = b
    return b
  end
  local function valueText(l)
    local v = l.value
    if v == nil then return l.text or "" end
    local s = type(v) == "number" and (l.signed and S.Signed(v) or U.CoinsShort(v)) or tostring(v)
    return (l.prefix and S.Color(l.prefix, "muted") or "") .. s .. (l.suffix and S.Color(l.suffix, "muted") or "")
  end
  function R:Set(lines) list = lines; self:Layout() end
  function R:Count() return #list end
  function R:Layout()
    local W = f:GetWidth() or 0
    local n, gap = #list, 4
    local iw = n > 0 and (W - gap * (n - 1)) / n or 0
    for i, b in ipairs(self.items) do b:SetShown(i <= n) end
    for i, l in ipairs(list) do
      local b = item(i)
      b.line = l
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", f, "TOPLEFT", (i - 1) * (iw + gap), 0)
      b:SetSize(math.max(1, iw), f:GetHeight() or 20)
      local c = C[TOOL_COLOR[l.key] or "gold"] or C.gold
      b.dot:SetColorTexture(c[1], c[2], c[3], 1)
      b.label:SetText(l.label)
      local value, live = valueText(l), l.target ~= nil
      b:EnableMouse(live or l.text ~= nil)
      b.go:SetShown(live)
      local room = iw - 16 - textW(b.label) - 6 - (live and 14 or 0)
      b.label:SetWidth(math.max(1, iw - (live and 30 or 16)))
      b.value:SetWidth(math.max(1, room))
      b.value:SetText(not live and l.text or value)
      if textW(b.value) + 1 > room then b.value:SetText(value) end
      b.full = value ~= l.text and value or nil
      b.value:ClearAllPoints()
      b.value:SetPoint("RIGHT", b, "RIGHT", live and -15 or -5, 0)
      b.value:SetShown(room >= textW(b.value) + 1)
    end
  end
  f:SetScript("OnSizeChanged", function() R:Layout() end)
  return R
end
