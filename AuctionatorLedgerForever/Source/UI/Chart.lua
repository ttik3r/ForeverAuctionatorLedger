-- Trading-terminal chart drawn with Blizzard regions only: a price panel (line or
-- candles, grid, Y money labels, buy/sell markers), a bars panel beneath (stacked
-- volume or signed daily net), X date labels and per-day hover columns.
-- Regions come from pools and are reused on every redraw.
--
-- chart:SetData(spec), spec fields (all optional):
--   xmin, xmax      day numbers spanned (columns and X labels)
--   points          array { day = ... } one entry per hoverable day
--   message         text shown instead of the price panel
--   formatX(day)    -> label; tooltip(point, tip) fills GameTooltip
--   price = { mode = "line"|"candles", ymin, ymax, ticks = {...}, format(v),
--             pts = { {day, lo, hi, up, open, close, val} }  -- open/close: real candle; val: line price, markers = { {day, y, kind = "buy"|"sell"} } }
--   bars  = { mode = "stack"|"signed", ymin, ymax, labels = {top, bottom},
--             pts = { {day, a, b, line} } }   -- stack: a solid, b muted, line 0..1
local A = AHLedger
local UI = A.UI
local C = {}
A.Chart = C

local LM, RM, TM, XL_H, GAP = 66, 10, 8, 18, 10
local GOLD = { 1, 0.82, 0 }                 -- NORMAL_FONT_COLOR
local GREEN = { 0.1, 1, 0.1 }               -- GREEN_FONT_COLOR
local RED = { 1, 0.1, 0.1 }                 -- RED_FONT_COLOR
local MUTED = { 0.55, 0.55, 0.55 }

local function color(c, fallback)
  return c and c.r and { c.r, c.g, c.b } or fallback
end
GOLD = color(NORMAL_FONT_COLOR, GOLD)
GREEN = color(GREEN_FONT_COLOR, GREEN)
RED = color(RED_FONT_COLOR, RED)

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
  function pool.End()
    for i = pool.n + 1, #pool.items do pool.items[i]:Hide() end
  end
  return pool
end

function C.Create(parent)
  local chart = { spec = {} }
  local f = CreateFrame("Frame", nil, parent)
  chart.frame = f

  -- Dark inset like the lists; the canvas sits above it so drawn regions stay visible.
  local okInset, inset = pcall(CreateFrame, "Frame", nil, f, "InsetFrameTemplate")
  if okInset and inset then inset:SetAllPoints(f)
  else
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(); bg:SetColorTexture(0, 0, 0, 0.45)
  end
  local canvas = CreateFrame("Frame", nil, f)
  canvas:SetAllPoints(f)
  canvas:SetFrameLevel((inset and inset:GetFrameLevel() or f:GetFrameLevel()) + 1)

  local function tex(layer, sub)
    return function() return canvas:CreateTexture(nil, layer, nil, sub) end
  end
  local grid = newPool(tex("BACKGROUND", 1))
  local bars = newPool(tex("ARTWORK", 0))
  local marks = newPool(tex("OVERLAY", 2))
  local lines = newPool(function() return canvas:CreateLine(nil, "ARTWORK", nil, 2) end)
  local labels = newPool(function()
    local fs = canvas:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    fs:SetTextColor(0.8, 0.8, 0.8)
    return fs
  end)

  local hover = canvas:CreateTexture(nil, "BACKGROUND", nil, 2)
  hover:SetColorTexture(1, 1, 1, 0.06)
  hover:Hide()

  local msg = canvas:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  msg:SetWordWrap(true)
  msg:Hide()

  local cols = newPool(function()
    local c = CreateFrame("Frame", nil, canvas)
    c:EnableMouse(true)
    c:SetFrameLevel(canvas:GetFrameLevel() + 5)
    c:SetScript("OnEnter", function(self)
      hover:ClearAllPoints()
      hover:SetPoint("TOPLEFT", canvas, "TOPLEFT", self.hx, -TM)
      hover:SetSize(self.hw, self.hh)
      hover:Show()
      local spec = chart.spec
      if self.point and spec.tooltip and GameTooltip then
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:ClearLines()
        spec.tooltip(self.point, GameTooltip)
        GameTooltip:Show()
      end
    end)
    c:SetScript("OnLeave", function()
      hover:Hide()
      if GameTooltip then GameTooltip:Hide() end
    end)
    return c
  end)

  -- Helpers drawing in canvas coordinates (x right, y down from the top-left corner).
  local function rect(pool, x, y, w, h, c, a)
    local t = pool.Get()
    t:ClearAllPoints()
    t:SetPoint("TOPLEFT", canvas, "TOPLEFT", x, -y)
    t:SetSize(math.max(1, w), math.max(1, h))
    t:SetColorTexture(c[1], c[2], c[3], a or 1)
    pcall(t.SetRotation, t, 0)
    return t
  end
  local function diamond(x, y, size, c)
    local t = marks.Get()
    t:ClearAllPoints()
    t:SetPoint("CENTER", canvas, "TOPLEFT", x, -y)
    t:SetSize(size, size)
    t:SetColorTexture(c[1], c[2], c[3], 1)
    pcall(t.SetRotation, t, math.pi / 4)
  end
  local function segment(x1, y1, x2, y2, c, thick, a)
    local l = lines.Get()
    l:SetThickness(thick)
    l:SetColorTexture(c[1], c[2], c[3], a or 1)
    l:SetStartPoint("TOPLEFT", canvas, x1, -y1)
    l:SetEndPoint("TOPLEFT", canvas, x2, -y2)
  end
  local function label(text, x, y, justify, width)
    local fs = labels.Get()
    fs:ClearAllPoints()
    fs:SetWidth(width or 80)
    fs:SetJustifyH(justify)
    -- anchor by the matching edge so right-aligned labels end at x and centred ones centre on it
    local point = justify == "RIGHT" and "RIGHT" or justify == "LEFT" and "LEFT" or "CENTER"
    fs:SetPoint(point, canvas, "TOPLEFT", x, -y)
    fs:SetText(text)
  end

  function chart:SetData(spec)
    self.spec = spec or {}
    self:Redraw()
  end

  function chart:Clear() self:SetData({}) end

  function chart:Redraw()
    local spec = self.spec
    grid.Begin(); bars.Begin(); marks.Begin(); lines.Begin(); labels.Begin(); cols.Begin()
    msg:Hide()
    local W, H = f:GetWidth() or 0, f:GetHeight() or 0
    if W > LM + RM + 20 and H > TM + XL_H + 40 then
      local ok, err = pcall(self.Draw, self, spec, W, H)
      if not ok then UI.LogOnce("chart", "Chart error: " .. tostring(err)) end
    end
    grid.End(); bars.End(); marks.End(); lines.End(); labels.End(); cols.End()
    hover:Hide()
  end

  function chart:Draw(spec, W, H)
    local plotW = W - LM - RM
    local total = H - TM - XL_H
    local barsH = spec.bars and math.floor(total * 0.28) or 0
    local priceH = total - barsH - (spec.bars and GAP or 0)
    local barsTop = TM + priceH + GAP
    local xmin, xmax = spec.xmin, spec.xmax
    local n = (xmin and xmax) and (xmax - xmin + 1) or 0
    if n < 1 then return end
    local slot = plotW / n
    local function xOf(day) return LM + (day - xmin + 0.5) * slot end

    -- Price panel
    local price = spec.price
    if price and not spec.message then
      local range = price.ymax - price.ymin
      if range <= 0 then range = 1 end
      local function yOf(v)
        v = math.max(price.ymin, math.min(price.ymax, v))
        return TM + (price.ymax - v) / range * priceH
      end
      for _, tv in ipairs(price.ticks or {}) do
        local y = yOf(tv)
        rect(grid, LM, y, plotW, 1, { 1, 1, 1 }, 0.08)
        label((price.format or tostring)(tv), LM - 6, y, "RIGHT", LM - 8)
      end
      if price.mode == "candles" then
        local cw = math.max(1, math.min(12, slot * 0.6))
        for _, p in ipairs(price.pts) do
          if p.lo then
            local x = xOf(p.day)
            local top, bot = yOf(p.hi or p.lo), yOf(p.lo)
            if p.open and p.close then
              local col = p.close >= p.open and GREEN or RED
              rect(bars, x - 0.5, top, 1, math.max(1, bot - top), col, 0.9)  -- wick
              local b1, b2 = yOf(p.open), yOf(p.close)
              rect(bars, x - cw / 2, math.min(b1, b2), cw, math.max(2, math.abs(b2 - b1)), col, 0.95)  -- body
            else
              rect(bars, x - cw / 2, top, cw, math.max(2, bot - top), p.up == false and RED or p.up and GREEN or GOLD, 0.9)
            end
          end
        end
      else
        local px, py
        local dots = #price.pts <= 45
        for _, p in ipairs(price.pts) do
          if p.lo then
            local x, y = xOf(p.day), yOf(p.val or p.lo)
            if px then segment(px, py, x, y, GOLD, 1.6) end
            if dots then rect(bars, x - 1.5, y - 1.5, 3, 3, GOLD, 1) end
            px, py = x, y
          end
        end
      end
      for _, m in ipairs(price.markers or {}) do
        local dx = m.kind == "buy" and -3 or 3
        diamond(xOf(m.day) + dx, yOf(m.y), 7, m.kind == "buy" and GREEN or RED)
      end
    else
      rect(grid, LM, TM, plotW, 1, { 1, 1, 1 }, 0.08)
      rect(grid, LM, TM + priceH, plotW, 1, { 1, 1, 1 }, 0.08)
      if spec.message then
        msg:ClearAllPoints()
        msg:SetPoint("CENTER", canvas, "TOPLEFT", LM + plotW / 2, -(TM + priceH / 2))
        msg:SetWidth(math.min(plotW - 20, 360))
        msg:SetText(spec.message)
        msg:Show()
      end
    end

    -- Bars panel
    local b = spec.bars
    if b then
      local range = b.ymax - b.ymin
      if range <= 0 then range = 1 end
      local function yOf(v) return barsTop + (b.ymax - v) / range * barsH end
      local zero = yOf(math.max(b.ymin, math.min(b.ymax, 0)))
      rect(grid, LM, barsTop, plotW, 1, { 1, 1, 1 }, 0.08)
      rect(grid, LM, barsTop + barsH, plotW, 1, { 1, 1, 1 }, 0.08)
      if b.labels then
        label(b.labels[1], LM - 6, barsTop + 4, "RIGHT", LM - 8)
        label(b.labels[2], LM - 6, barsTop + barsH - 4, "RIGHT", LM - 8)
      end
      local bw = math.max(1, slot * 0.7)
      local px, py
      for _, p in ipairs(b.pts) do
        local x = xOf(p.day)
        if b.mode == "signed" then
          local v = p.a or 0
          if v ~= 0 then
            local y = yOf(v)
            rect(bars, x - bw / 2, math.min(y, zero), bw, math.abs(y - zero), v > 0 and GREEN or RED, 0.85)
          end
        else
          local a, extra = p.a or 0, p.b or 0
          if a > 0 then
            local y = yOf(a)
            rect(bars, x - bw / 2, y, bw, zero - y, GOLD, 0.9)
          end
          if extra > 0 then
            local y1, y2 = yOf(a + extra), yOf(a)
            rect(bars, x - bw / 2, y1, bw, y2 - y1, MUTED, 0.7)
          end
          if p.line then
            local y = barsTop + (1 - p.line) * barsH
            if px then segment(px, py, x, y, { 1, 1, 1 }, 1, 0.35) end
            px, py = x, y
          end
        end
      end
      if b.mode == "signed" and b.ymin < 0 and b.ymax > 0 then
        rect(grid, LM, zero, plotW, 1, { 1, 1, 1 }, 0.2)
      end
    end

    -- X labels: 3 to 5 evenly spaced days
    local k = math.max(1, math.min(5, math.floor(plotW / 90)))
    if n == 1 then k = 1 end
    local fx = spec.formatX or function(d) return tostring(d) end
    for i = 0, k - 1 do
      local day = k == 1 and xmin or xmin + math.floor(i * (n - 1) / (k - 1) + 0.5)
      label(fx(day), xOf(day), TM + total + 9, "CENTER", 70)
    end

    -- Hover columns, one per day with data, spanning both panels
    local byDay = {}
    for _, p in ipairs(spec.points or {}) do byDay[p.day] = p end
    local colW = math.max(2, slot)
    for _, p in ipairs(spec.points or {}) do
      local c = cols.Get()
      c:ClearAllPoints()
      c:SetPoint("TOPLEFT", canvas, "TOPLEFT", xOf(p.day) - colW / 2, -TM)
      c:SetSize(colW, total)
      c.hx, c.hw, c.hh = xOf(p.day) - colW / 2, colW, total
      c.point = byDay[p.day]
    end
  end

  f:SetScript("OnSizeChanged", function() chart:Redraw() end)
  return chart
end
