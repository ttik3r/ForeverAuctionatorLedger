-- The Ledger home's profit chart (FAL-402): a bar per bucket (an hour for a range of a day or less, else a day),
-- stacked by part (Simple: Auction house / Everything else; Detailed: one part per source), the running total on the
-- same zero axis from 0 with a faint fill to 0, round ticks, best and worst bucket markers, the end value labelled, a
-- legend row on top and a tooltip per bucket. Market keeps its own chart (UI/Chart.lua).
--
-- chart = UI.CreateProfitChart(parent)
--   chart:SetData(spec)   spec = DeskData.ProfitBuckets(...) plus colors = { [key] = { r, g, b } }, legend = { { color
--     (nil: the line), text } }, tooltip(i, GameTooltip), format(copper) -> tick text. Unchanged data does not redraw.
--   chart:Highlight(set)  set = { [key] = true }: those parts stay lit, the rest dim; nil lights every part
--   chart.onHover(i)      called with the bucket under the mouse, nil when it leaves
local A = AHLedger
local UI = A.UI
local S = UI.Skin
local C = S.C

local LEGEND_H, XL_H, TOP_PAD, DIM = 16, 14, 6, 0.22

local function newPool(create)
  local pool = { items = {}, n = 0 }
  function pool.Begin() pool.n = 0 end
  function pool.Get()
    pool.n = pool.n + 1
    local it = pool.items[pool.n]
    if not it then it = create(); pool.items[pool.n] = it end
    it:Show()
    return it
  end
  function pool.End() for i = pool.n + 1, #pool.items do pool.items[i]:Hide() end end
  return pool
end

-- Data equality: tables by content, functions ignored (rebuilt for every spec).
local function same(a, b, depth)
  if a == b then return true end
  if type(a) ~= "table" or type(b) ~= "table" then return type(a) == "function" and type(b) == "function" end
  if depth > 8 then return false end
  for k, v in pairs(a) do if not same(v, b[k], depth + 1) then return false end end
  for k in pairs(b) do if a[k] == nil then return false end end
  return true
end

function UI.CreateProfitChart(parent)
  local chart = { spec = {} }
  local f = CreateFrame("Frame", nil, parent)
  chart.frame = f
  local canvas = CreateFrame("Frame", nil, f)
  canvas:SetAllPoints(f)
  canvas:SetFrameLevel(f:GetFrameLevel() + 1)
  local function tex(layer, sub) return function() return canvas:CreateTexture(nil, layer, nil, sub) end end
  local grid, fills, bars = newPool(tex("BACKGROUND", 1)), newPool(tex("BORDER", 0)), newPool(tex("ARTWORK", 0))
  local marks = newPool(tex("OVERLAY", 2))
  local lines = newPool(function() return canvas:CreateLine(nil, "ARTWORK", nil, 3) end)
  local labels = newPool(function()
    local fs = canvas:CreateFontString(nil, "OVERLAY", S.FONT_LABEL)
    fs:SetWordWrap(false)
    return fs
  end)
  local ruler = canvas:CreateFontString(nil, "OVERLAY", S.FONT_LABEL)
  ruler:Hide()
  local hover = canvas:CreateTexture(nil, "BACKGROUND", nil, 2)
  hover:SetColorTexture(1, 1, 1, 0.06)
  hover:Hide()
  local empty = canvas:CreateFontString(nil, "OVERLAY", S.FONT_DISABLE)
  empty:SetPoint("CENTER", canvas, "CENTER", 0, 0)
  empty:SetText(A.L["No gold recorded in this range"])
  empty:Hide()
  chart.bars = {} -- { tex, key, i } of the last draw, for the highlight

  local active
  local function showHover(self)
    active = self
    hover:ClearAllPoints()
    hover:SetPoint("TOPLEFT", canvas, "TOPLEFT", self.hx, -self.hy)
    hover:SetSize(self.hw, self.hh)
    hover:Show()
    local spec = chart.spec
    if spec.tooltip and GameTooltip then
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:ClearLines()
      spec.tooltip(self.i, GameTooltip)
      GameTooltip:Show()
    end
    if chart.onHover then chart.onHover(self.i) end
  end
  local function clearHover()
    if not active then return end
    if GameTooltip and GameTooltip:GetOwner() == active then GameTooltip:Hide() end
    active = nil
    hover:Hide()
    if chart.onHover then chart.onHover(nil) end
  end
  f:SetScript("OnHide", clearHover)
  local cols = newPool(function()
    local c = CreateFrame("Frame", nil, canvas)
    c:EnableMouse(true)
    c:SetFrameLevel(canvas:GetFrameLevel() + 5)
    c:SetScript("OnEnter", showHover)
    c:SetScript("OnLeave", function(self) if active == self then clearHover() end end)
    return c
  end)

  local function rect(pool, x, y, w, h, c, a)
    local t = pool.Get()
    t:ClearAllPoints()
    t:SetPoint("TOPLEFT", canvas, "TOPLEFT", x, -y)
    t:SetSize(math.max(1, w), math.max(1, h))
    t:SetColorTexture(c[1], c[2], c[3], a or 1)
    return t
  end
  local function segment(x1, y1, x2, y2, c, thick)
    local l = lines.Get()
    l:SetThickness(thick)
    l:SetColorTexture(c[1], c[2], c[3], 1)
    l:SetStartPoint("TOPLEFT", canvas, x1, -y1)
    l:SetEndPoint("TOPLEFT", canvas, x2, -y2)
  end
  local function mark(x, y, size, c)
    local t = marks.Get()
    t:ClearAllPoints()
    t:SetPoint("CENTER", canvas, "TOPLEFT", x, -y)
    t:SetSize(size, size)
    t:SetColorTexture(c[1], c[2], c[3], 1)
    pcall(t.SetRotation, t, math.pi / 4)
    return t
  end
  local function label(text, x, y, justify, color)
    local fs = labels.Get()
    color = color or C.muted
    fs:SetTextColor(color[1], color[2], color[3])
    fs:SetText(text)
    fs:SetWidth(math.ceil(fs:GetUnboundedStringWidth() or 40) + 4)
    fs:SetJustifyH(justify)
    fs:ClearAllPoints()
    local point = justify == "RIGHT" and "RIGHT" or justify == "LEFT" and "LEFT" or "CENTER"
    fs:SetPoint(point, canvas, "TOPLEFT", x, -y)
    return fs
  end
  local function width(text)
    ruler:SetText(text)
    return math.ceil(ruler:GetUnboundedStringWidth() or 0)
  end

  local drawn, askedAt, pending
  local function settle()
    local wait = askedAt + 0.1 - GetTime()
    if wait > 0 then C_Timer.After(wait, settle); return end
    pending = nil
    if not (drawn and drawn.spec == chart.spec and drawn.W == f:GetWidth() and drawn.H == f:GetHeight()) then
      chart:Redraw()
    end
  end
  local function schedule()
    if not (C_Timer and C_Timer.After) then chart:Redraw(); return end
    askedAt = GetTime()
    if not pending then pending = true; C_Timer.After(0.1, settle) end
  end
  f:SetScript("OnSizeChanged", schedule)
  S.OnRelayout(function()
    drawn = nil
    if f:IsVisible() then schedule() end
  end)
  function chart:SetData(spec)
    self.spec = spec
    if drawn and same(drawn.spec, spec, 0) then drawn.spec = spec; return end
    self:Redraw()
  end

  local lit
  local function applyHighlight()
    for _, b in ipairs(chart.bars) do
      b.tex:SetAlpha((not lit or lit[b.key]) and 1 or DIM)
    end
  end
  function chart:Highlight(set) lit = set; applyHighlight() end

  function chart:Redraw()
    grid.Begin(); fills.Begin(); bars.Begin(); marks.Begin(); lines.Begin(); labels.Begin(); cols.Begin()
    chart.bars = {}
    local W, H = f:GetWidth() or 0, f:GetHeight() or 0
    drawn = { spec = self.spec, W = W, H = H }
    local ok, err = true, nil
    if W > 60 and H > LEGEND_H + XL_H + 30 then ok, err = pcall(self.Draw, self, self.spec, W, H) end
    if not ok then UI.LogOnce("profitchart", "Profit chart error: " .. tostring(err)) end
    grid.End(); fills.End(); bars.End(); marks.End(); lines.End(); labels.End(); cols.End()
    if active and active:IsVisible() and active:IsMouseOver() then showHover(active) else clearHover() end
    applyHighlight()
  end

  function chart:Draw(spec, W, H)
    local B = spec.buckets or {}
    local legendRow = S.RowH(LEGEND_H, S.Fonts.small)
    local lx, ly = 2, legendRow / 2
    for _, e in ipairs(spec.legend or {}) do
      local tw = width(e.text)
      local sw = e.plain and 0 or e.mark and 11 or 15
      if lx > 2 and lx + sw + tw > W - 2 then lx, ly = 2, ly + legendRow end
      if ly > 1.5 * legendRow then ly = ly - legendRow; break end
      if sw + tw + 4 <= W then
        if e.mark then mark(lx + 4, ly, 5, e.mark)
        elseif e.color then rect(grid, lx, ly - 4, 9, 8, e.color)
        elseif not e.plain then segment(lx, ly, lx + 12, ly, C.num, 2) end
        label(e.text, lx + sw, ly, "LEFT")
        lx = lx + sw + tw + 10
      end
    end
    empty:SetShown(#B == 0)
    if #B == 0 then return end
    local fmt = spec.format or A.Util.CoinsShort
    local ticks = spec.ticks or { spec.lo or 0, spec.hi or 1 }
    local lo, hi = spec.lo or ticks[1], spec.hi or ticks[#ticks]
    if hi <= lo then hi = lo + 1 end
    local lm = 0
    for _, tv in ipairs(ticks) do lm = math.max(lm, width(fmt(tv))) end
    lm = lm + 8
    local last = B[#B]
    local endText = fmt(last.cum)
    local rm = math.min(math.floor(W / 3), width(endText) + 10)
    local top, bottom = ly + legendRow / 2 + TOP_PAD, H - XL_H
    local plotW, plotH = W - lm - rm, bottom - top
    if plotW < 20 or plotH < 20 then return end
    local function yOf(v) return top + (hi - v) / (hi - lo) * plotH end
    local y0 = yOf(0)
    local labelGap = ruler:GetStringHeight() + 2
    local tickGap = #ticks > 1 and math.abs(yOf(ticks[2]) - yOf(ticks[1])) or labelGap
    local stride = math.max(1, math.ceil(labelGap / math.max(1, tickGap)))
    local zero = 1
    for i, tv in ipairs(ticks) do if tv == 0 then zero = i; break end end
    for i, tv in ipairs(ticks) do
      if (i - zero) % stride == 0 then
        local y = yOf(tv)
        rect(grid, lm, y, plotW, 1, tv == 0 and C.muted or C.grid, tv == 0 and 0.5 or 1)
        label(fmt(tv), lm - 4, y, "RIGHT")
      end
    end
    local n = #B
    local slot = plotW / n
    local bw = math.max(1, math.min(slot * 0.7, 26))
    local function xOf(i) return lm + (i - 0.5) * slot end
    local colors = spec.colors or {}
    local ext = {}
    for i, p in ipairs(B) do
      local up, down = 0, 0
      for _, k in ipairs(spec.keys or {}) do
        local v = p.parts and p.parts[k]
        if v and v ~= 0 then
          local from = v > 0 and up or down
          local to = from + v
          local ya, yb = yOf(math.max(from, to)), yOf(math.min(from, to))
          local t = rect(bars, xOf(i) - bw / 2, ya, bw, math.max(1, yb - ya), colors[k] or C.grey, 0.85)
          chart.bars[#chart.bars + 1] = { tex = t, key = k, i = i }
          if v > 0 then up = to else down = to end
        end
      end
      ext[i] = { up, down }
      local c = cols.Get()
      c.i, c.hx, c.hy, c.hw, c.hh = i, lm + (i - 1) * slot, top, slot, plotH
      c:ClearAllPoints()
      c:SetPoint("TOPLEFT", canvas, "TOPLEFT", c.hx, -top)
      c:SetSize(math.max(1, slot), plotH)
    end
    -- the running total: from 0 at the left edge of the first bucket, through each bucket's end, filled to 0
    local px, py = lm, y0
    local area = C.num
    for i, p in ipairs(B) do
      local x, y = xOf(i), yOf(p.cum)
      for cx = math.floor(px), math.floor(x) - 1, 3 do
        local fy = py + (y - py) * (cx - px) / math.max(1, x - px)
        local a, b = math.min(fy, y0), math.max(fy, y0)
        if b - a >= 1 then rect(fills, cx, a, 3, b - a, area, 0.08) end
      end
      segment(px, py, x, y, C.num, 2)
      px, py = x, y
    end
    mark(px, py, 6, C.num)
    local ex = px + 6
    local ey = math.max(top + 6, math.min(bottom - 6, py))
    if ex + width(endText) > W then label(endText, px - 6, ey - 10, "RIGHT", C.num) else label(endText, ex, ey, "LEFT", C.num) end
    if spec.best then mark(xOf(spec.best), math.max(top + 3, yOf(ext[spec.best][1]) - 6), 6, C.green) end
    if spec.worst then mark(xOf(spec.worst), math.min(bottom - 3, yOf(ext[spec.worst][2]) + 6), 6, C.red) end
    local hourly = (spec.step or 86400) < 86400
    local format = hourly and "%H:00" or "%m/%d"
    local lastLabel = hourly and A.L["now"] or date(format, last.t)
    local lastX = math.max(xOf(n), lm + width(lastLabel) / 2)
    local edge = lastX - width(lastLabel) / 2 - 6
    local every = math.max(1, math.ceil(n * 44 / plotW))
    local lastRight = lm - 6
    for i = 1, n - 1, every do
      local text, x = date(format, B[i].t), xOf(i)
      local half = width(text) / 2
      if x - half >= lastRight + 6 and x + half <= edge then
        label(text, x, bottom + XL_H / 2, "CENTER")
        lastRight = x + half
      end
    end
    label(lastLabel, lastX, bottom + XL_H / 2, "CENTER")
  end

  return chart
end
