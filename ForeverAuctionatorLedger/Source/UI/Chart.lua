-- Trading-terminal chart drawn with Blizzard regions only: a price panel (line or
-- candles, grid, Y money labels, buy/sell markers), a bars panel beneath (stacked
-- volume or signed daily net), X date labels and per-day hover columns.
-- Regions come from pools and are reused on every redraw.
--
-- chart:SetData(spec), spec fields (all optional):
--   xmin, xmax      day numbers spanned (columns and X labels)
--   points          array { day = ... } one entry per hoverable day
--   message         text shown instead of the price panel
--   note            grey text in a strip above the panels (the chart shows something other than what was asked for)
--   formatX(day)    -> label; tooltip(point, tip) fills GameTooltip
--   price = { mode = "line"|"candles", ymin, ymax, ticks = {...}, format(v),
--             pts = { {day, lo, hi, up, open, close, val} }  -- open/close: real candle; val: line price, markers = { {day, y, kind = "buy"|"sell"} },
--             base            -- line mode: the value the faint fill under the line runs to (default: the axis bottom)
--             band = { {day, lo, hi} }              -- shaded band (Bollinger)
--             lines = { { key = "blue"|"orange"|..., pts = { {day, v} } } }  -- indicator lines (colour token of the skin)
--             refs = { { label, v, key = colour token } } }  -- dashed horizontal lines with a tag on the right axis
--             vlines = { { day, label } }            -- dashed vertical phase markers with a label at the top (hover text: spec.tooltip)
--   bars  = { title = text in a strip above the bars, mode = "stack"|"signed"|"split"|"supply", ymin, ymax, labels = {top, bottom},
--             pts = { {day, a, b, line, up} } }   -- stack: a solid, b muted, line 0..1; supply: a bar, coloured by up (green) / down (red)
--             -- split: two signed parts stacked away from zero, a green / red by sign, b blue
local A = FAL
local L = A.L
local UI = A.UI
local C = {}
A.Chart = C

local LM, RM, TM, XL_H, GAP = 10, 70, 8, 18, 10 -- RM holds the right-hand value axis and reference tags (at least; a wider tag widens it)
local SK = UI.Skin.C
local GOLD, GREEN, RED, BLUE = SK.gold, SK.green, SK.red, SK.blue
local LINE, AREA, GRID = SK.line, SK.area, SK.grid
local MUTED = SK.muted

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

-- Vertical positions for tags that are placed at ys (in any order): none closer than gap to the one above.
-- The lowest tag stays above hi; the others move up for it. Returns the new ys in the order given.
local function spreadTags(ys, gap, hi)
  local order = {}
  for i = 1, #ys do order[i] = i end
  table.sort(order, function(a, b) if ys[a] ~= ys[b] then return ys[a] < ys[b] end return a < b end)
  local out = {}
  for i, k in ipairs(order) do
    out[k] = i > 1 and math.max(ys[k], out[order[i - 1]] + gap) or ys[k]
  end
  for i = #order, 1, -1 do
    local k = order[i]
    local limit = i == #order and hi or out[order[i + 1]] - gap
    if out[k] > limit then out[k] = limit end
  end
  return out
end

function C.Create(parent, opts)
  local chart = { spec = {} }
  local f = CreateFrame("Frame", nil, parent)
  chart.frame = f

  -- Skin panel; the canvas sits above it so drawn regions stay visible.
  -- opts.flat: draw straight onto the host panel (no panel of its own).
  local panel
  if not (opts and opts.flat) then
    panel = UI.Skin.Panel(f)
    panel:SetAllPoints(f)
  end
  local canvas = CreateFrame("Frame", nil, f)
  canvas:SetAllPoints(f)
  chart.canvas = canvas
  canvas:SetFrameLevel((panel or f):GetFrameLevel() + 1)
  chart.panel = panel

  local function tex(layer, sub)
    return function() return canvas:CreateTexture(nil, layer, nil, sub) end
  end
  local grid = newPool(tex("BACKGROUND", 1))
  local bars = newPool(tex("ARTWORK", 0))
  local marks = newPool(tex("OVERLAY", 2))
  local lines = newPool(function() return canvas:CreateLine(nil, "ARTWORK", nil, 2) end)
  local labels = newPool(function()
    local fs = canvas:CreateFontString(nil, "OVERLAY", UI.Skin.FONT_LABEL)
    fs:SetTextColor(MUTED[1], MUTED[2], MUTED[3])
    fs:SetWordWrap(false) -- a label is one line: its width is made to fit (the axis margin), never wrapped onto the axis
    return fs
  end)
  local ruler = canvas:CreateFontString(nil, "OVERLAY", UI.Skin.FONT_LABEL)
  ruler:Hide()

  local hover = canvas:CreateTexture(nil, "BACKGROUND", nil, 2)
  hover:SetColorTexture(1, 1, 1, 0.06)
  hover:Hide()

  local note = canvas:CreateFontString(nil, "OVERLAY", UI.Skin.FONT_LABEL) -- spec.note
  note:SetTextColor(MUTED[1], MUTED[2], MUTED[3])
  note:SetJustifyH("LEFT")
  note:SetWordWrap(true)
  note:Hide()

  local msg = canvas:CreateFontString(nil, "OVERLAY", UI.Skin.FONT_DISABLE)
  msg:SetWordWrap(true)
  msg:Hide()

  local cols = newPool(function()
    local c = CreateFrame("Frame", nil, canvas)
    c:EnableMouse(true)
    c:SetFrameLevel(canvas:GetFrameLevel() + 5)
    c:SetScript("OnEnter", function(self)
      hover:ClearAllPoints()
      hover:SetPoint("TOPLEFT", canvas, "TOPLEFT", self.hx, -self.hy)
      hover:SetSize(self.hw, self.hh)
      hover:Show()
      local spec = chart.spec
      if self.point and spec.tooltip and GameTooltip then
        UI.Skin.Tip(self, "ANCHOR_RIGHT")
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
    t:SetColorTexture(c[1], c[2], c[3], a or 1) -- grid and bars textures are never rotated (only marks are): no reset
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
  local function label(text, x, y, justify, width, color)
    local fs = labels.Get()
    fs:SetTextColor((color or MUTED)[1], (color or MUTED)[2], (color or MUTED)[3])
    fs:ClearAllPoints()
    fs:SetWidth(width or 80)
    fs:SetJustifyH(justify)
    -- anchor by the matching edge so right-aligned labels end at x and centred ones centre on it
    local point = justify == "RIGHT" and "RIGHT" or justify == "LEFT" and "LEFT" or "CENTER"
    fs:SetPoint(point, canvas, "TOPLEFT", x, -y)
    fs:SetText(text)
  end

  -- Data equality for specs: tables by content, functions ignored (formatX / tooltip are rebuilt for every spec
  -- and close over the same data), so a refresh that changed nothing does not redraw.
  local function same(a, b, depth)
    if a == b then return true end
    if type(a) ~= "table" or type(b) ~= "table" then return type(a) == "function" and type(b) == "function" end
    if depth > 8 then return false end
    for k, v in pairs(a) do if not same(v, b[k], depth + 1) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
  end

  local drawn -- { spec, W, H } of the last Redraw

  function chart:SetData(spec)
    spec = spec or {}
    self.spec = spec -- tooltips read the newest spec either way
    if drawn and drawn.W == (f:GetWidth() or 0) and drawn.H == (f:GetHeight() or 0) and same(drawn.spec, spec, 0) then
      drawn.spec = spec
      return
    end
    self:Redraw()
  end

  -- A redraw once the frame's size settles: a resize fires OnSizeChanged for every step, each redraw touches
  -- thousands of regions, and only the last size shows. A drag steps on every frame, so the redraw waits until no
  -- step came for SETTLE seconds (FAL-331).
  local SETTLE = 0.1
  local pending, askedAt = false, 0
  local function settle()
    local wait = askedAt + SETTLE - GetTime()
    if wait > 0 then C_Timer.After(wait, settle); return end
    pending = false
    if not (drawn and drawn.spec == chart.spec and drawn.W == (f:GetWidth() or 0) and drawn.H == (f:GetHeight() or 0)) then
      chart:Redraw()
    end
  end
  function chart:RequestRedraw()
    if not (C_Timer and C_Timer.After) then self:Redraw(); return end
    askedAt = GetTime()
    if pending then return end
    pending = true
    C_Timer.After(SETTLE, settle)
  end

  function chart:Clear() self:SetData({}) end

  function chart:Redraw()
    local spec = self.spec
    grid.Begin(); bars.Begin(); marks.Begin(); lines.Begin(); labels.Begin(); cols.Begin()
    msg:Hide(); note:Hide()
    local W, H = f:GetWidth() or 0, f:GetHeight() or 0
    drawn = { spec = spec, W = W, H = H }
    if W > LM + RM + 20 and H > TM + XL_H + 40 then
      local ok, err = pcall(self.Draw, self, spec, W, H)
      if not ok then UI.LogOnce("chart", "Chart error: " .. tostring(err)) end
    end
    grid.End(); bars.End(); marks.End(); lines.End(); labels.End(); cols.End()
    hover:Hide()
  end

  function chart:Draw(spec, W, H)
    -- the right margin holds the widest tag (axis value, reference tag or bars label) and the gap before it; a chart
    -- that draws no tag there has no margin, so the plot runs to the edge (FAL-396)
    local price, b = spec.price, spec.bars
    if spec.message then price = nil end -- the message takes the price panel: its axis and tags are not drawn
    local barLabels = b and b.labels
    if barLabels then -- a scale on a pane that holds nothing says nothing
      local any = false
      for _, p in ipairs(b.pts or {}) do if (p.a or 0) ~= 0 or (p.b or 0) ~= 0 then any = true; break end end
      if not any then barLabels = nil end
    end
    local rm = 0
    local function need(text)
      ruler:SetText(text)
      rm = math.max(rm, math.ceil(ruler:GetUnboundedStringWidth() or 0) + 10)
    end
    local pf = price and price.format or tostring
    for _, tv in ipairs(price and price.ticks or {}) do need(pf(tv)) end
    for _, r in ipairs(price and price.refs or {}) do need(r.label .. " " .. pf(r.v)) end
    for _, t in ipairs(barLabels or {}) do need(t) end
    rm = rm > 0 and math.max(RM, rm) or LM
    rm = math.min(rm, math.floor(W / 3))
    local plotW = W - LM - rm
    -- a note (spec.note) takes a strip above the panels: grey text that covers no plot
    local noteH = 0
    if spec.note then
      note:ClearAllPoints()
      note:SetPoint("TOPLEFT", canvas, "TOPLEFT", LM, -TM)
      note:SetWidth(W - 2 * LM)
      note:SetText(spec.note)
      note:Show()
      noteH = math.ceil(note:GetStringHeight() or 0) + 4
    end
    local tm = TM + noteH
    local total = H - tm - XL_H
    local barsH = spec.bars and math.floor(total * 0.28) or 0
    local priceH = total - barsH - (spec.bars and GAP or 0)
    local barsTop = tm + priceH + GAP
    -- a bars title takes a strip off the top of the bars panel (the price panel keeps its height), so no bar runs
    -- under its text
    local _, tagSize = UI.Skin.Fonts.label:GetFont()
    local tagH = math.ceil((tagSize or 11) * 1.2)
    local strip = spec.bars and spec.bars.title and math.min(math.max(0, tagH + 4 - GAP), math.floor(barsH / 2)) or 0
    barsTop, barsH = barsTop + strip, barsH - strip
    local xmin, xmax = spec.xmin, spec.xmax
    local n = (xmin and xmax) and (xmax - xmin + 1) or 0
    if n < 1 then return end
    local slot = plotW / n
    local function xOf(day) return LM + (day - xmin + 0.5) * slot end

    -- Price panel
    if price then
      local range = price.ymax - price.ymin
      if range <= 0 then range = 1 end
      local function yOf(v)
        v = math.max(price.ymin, math.min(price.ymax, v))
        return tm + (price.ymax - v) / range * priceH
      end
      -- The tags on the right axis keep one text line apart; the dashed lines stay at their values.
      local refYs = {}
      for _, r in ipairs(price.refs or {}) do refYs[#refYs + 1] = yOf(r.v) end
      local _, labelSize = UI.Skin.Fonts.label:GetFont()
      local tagGap = math.ceil((labelSize or 11) * 1.2) + 2 -- a text line and a little air
      -- the bars panel's scale tags share this column: its top tag takes the spot just below the price panel
      local barTagY = barLabels and barsTop + 4
      local tagYs = spreadTags(refYs, tagGap, math.min(tm + priceH, barTagY and barTagY - tagGap or math.huge))
      local lastTickY -- a short plot keeps every other tick's label, so two never overprint
      for _, tv in ipairs(price.ticks or {}) do
        local y = yOf(tv)
        rect(grid, LM, y, plotW, 1, GRID, GRID[4])
        local clash = false -- a reference tag sits on the same spot of the right axis
        for _, ry in ipairs(tagYs) do if math.abs(ry - y) < 11 then clash = true end end
        if barTagY and math.abs(barTagY - y) < tagGap then clash = true end
        if lastTickY and math.abs(lastTickY - y) < tagGap then clash = true end
        if not clash then
          label((price.format or tostring)(tv), LM + plotW + 4, y, "LEFT", rm - 6)
          lastTickY = y
        end
      end
      local function token(key) return SK[key] or GOLD end
      -- Shaded band (Bollinger): 3 px columns between consecutive points, plus thin edge lines.
      local band = price.band or {}
      for i = 2, #band do
        local a, b = band[i - 1], band[i]
        local x1, x2 = xOf(a.day), xOf(b.day)
        local steps = math.max(1, math.floor((x2 - x1) / 3))
        for k = 0, steps - 1 do
          local t = (k + 0.5) / steps
          local top = yOf(a.hi + (b.hi - a.hi) * t)
          local bot = yOf(a.lo + (b.lo - a.lo) * t)
          rect(grid, x1 + (x2 - x1) * k / steps, top, (x2 - x1) / steps + 0.5, math.max(1, bot - top), token("blue"), 0.13)
        end
        segment(x1, yOf(a.hi), x2, yOf(b.hi), token("blue"), 1, 0.55)
        segment(x1, yOf(a.lo), x2, yOf(b.lo), token("blue"), 1, 0.55)
      end
      for _, ln in ipairs(price.lines or {}) do
        local prev
        for _, p in ipairs(ln.pts) do
          local x, y = xOf(p.day), yOf(p.v)
          if prev then segment(prev[1], prev[2], x, y, token(ln.key), 1.4, 0.9) end
          prev = { x, y }
        end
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
        local LINE = price.lineKey and SK[price.lineKey] or LINE -- e.g. green / red by verdict
        local dots = #price.pts <= 45
        for _, p in ipairs(price.pts) do
          if p.lo then
            local x, y = xOf(p.day), yOf(p.val or p.lo)
            if px then
              segment(px, py, x, y, LINE, 1.6)
              if AREA[4] and AREA[4] > 0 then -- faint fill under the line, in 3 px columns
                local steps = math.max(1, math.floor((x - px) / 3))
                for k = 0, steps - 1 do
                  local cx = px + (x - px) * k / steps
                  local cy = py + (y - py) * (k + 0.5) / steps
                  local by = price.base and yOf(price.base) or tm + priceH -- the fill runs to the baseline, else the axis bottom
                  rect(grid, cx, math.min(cy, by), (x - px) / steps + 0.5, math.abs(by - cy), AREA, AREA[4])
                end
              end
            end
            if dots then rect(bars, x - 1.5, y - 1.5, 3, 3, LINE, 1) end
            px, py = x, y
          end
        end
      end
      -- Reference lines: dashes across the plot and a coloured tag on the right axis.
      for i, r in ipairs(price.refs or {}) do
        local y, col = yOf(r.v), token(r.key)
        local x = LM
        while x < LM + plotW do
          rect(grid, x, y, math.min(6, LM + plotW - x), 1, col, 0.8)
          x = x + 10
        end
        label(r.label .. " " .. (price.format or tostring)(r.v), LM + plotW + 4, tagYs[i], "LEFT", rm - 6, col)
      end
      -- Phase markers: a dashed vertical line at the start of the day, labelled at the top. A label that would run
      -- into an earlier one drops a text line, down to the upper half of the plot; past that only the line shows
      -- (the hover text names it).
      local taken, maxRows = {}, math.max(1, math.floor(priceH / 2 / tagGap))
      for _, v in ipairs(price.vlines or {}) do
        if v.day >= xmin and v.day <= xmax then
          local x = LM + (v.day - xmin) * slot
          local y = tm
          while y < tm + priceH do
            rect(grid, x, y, 1, math.min(5, tm + priceH - y), token("orange"), 0.85)
            y = y + 9
          end
          ruler:SetText(v.label)
          local lw = math.min(math.ceil(ruler:GetUnboundedStringWidth() or 0) + 2, math.floor(plotW / 2))
          local right = x + 4 + lw > LM + plotW -- no room on the right: label to the left of the line
          local l = right and (x - 4 - lw) or (x + 4)
          for row = 1, maxRows do
            local free = true
            for _, span in ipairs(taken[row] or {}) do
              if l < span[2] + 6 and l + lw + 6 > span[1] then free = false; break end
            end
            if free then
              taken[row] = taken[row] or {}
              table.insert(taken[row], { l, l + lw })
              label(v.label, right and (x - 4) or (x + 4), tm + 8 + (row - 1) * tagGap, right and "RIGHT" or "LEFT", lw, token("orange"))
              break
            end
          end
        end
      end
      for _, m in ipairs(price.markers or {}) do
        local dx = m.kind == "buy" and -3 or 3
        diamond(xOf(m.day) + dx, yOf(m.y), 7, m.kind == "buy" and GREEN or RED)
      end
    else
      rect(grid, LM, tm, plotW, 1, GRID, GRID[4])
      rect(grid, LM, tm + priceH, plotW, 1, GRID, GRID[4])
      if spec.message then
        msg:ClearAllPoints()
        -- the whole chart width, the right-hand margin included: no price axis is drawn beside the note
        msg:SetPoint("CENTER", canvas, "TOPLEFT", W / 2, -(tm + priceH / 2))
        local full = W - 2 * LM
        msg:SetWidth(full)
        msg:SetText(spec.message)
        msg:Show()
        if (msg:GetUnboundedStringWidth() or 0) > full then
          -- it wraps: the narrowest width that keeps the line count, so the lines are even and none is a lone word
          local h, lo, hi = msg:GetStringHeight() or 0, 40, full
          for _ = 1, 8 do
            local mid = (lo + hi) / 2
            msg:SetWidth(mid)
            if (msg:GetStringHeight() or 0) > h + 0.5 then lo = mid else hi = mid end
          end
          msg:SetWidth(hi)
        end
      end
    end

    -- Bars panel
    if b then
      local range = b.ymax - b.ymin
      if range <= 0 then range = 1 end
      local function yOf(v) return barsTop + (b.ymax - v) / range * barsH end
      local zero = yOf(math.max(b.ymin, math.min(b.ymax, 0)))
      rect(grid, LM, barsTop, plotW, 1, GRID, GRID[4])
      rect(grid, LM, barsTop + barsH, plotW, 1, GRID, GRID[4])
      if barLabels then
        -- the bottom tag only when the panel holds two text lines
        label(barLabels[1], LM + plotW + 4, barsTop + 4, "LEFT", rm - 6)
        if barsH - 8 >= tagH then
          label(barLabels[2], LM + plotW + 4, barsTop + barsH - 4, "LEFT", rm - 6)
        end
      end
      if b.title then label(b.title, LM + 6, barsTop - (GAP + strip) / 2, "LEFT", 140) end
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
        elseif b.mode == "supply" then
          local a = p.a or 0
          if a > 0 then
            local y = yOf(a)
            rect(bars, x - bw / 2, y, bw, zero - y, p.up == false and RED or (p.up and GREEN or MUTED), 0.8)
          end
        elseif b.mode == "split" then
          -- the AH part from zero; the other part from where the AH part ends when both point the same way
          local a, o = p.a or 0, p.b or 0
          if a ~= 0 then
            local y = yOf(a)
            rect(bars, x - bw / 2, math.min(y, zero), bw, math.abs(y - zero), a > 0 and GREEN or RED, 0.85)
          end
          if o ~= 0 then
            local from = ((o > 0) == (a > 0)) and a or 0
            local y1, y2 = yOf(from), yOf(from + o)
            rect(bars, x - bw / 2, math.min(y1, y2), bw, math.abs(y2 - y1), BLUE, 0.85)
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
      if (b.mode == "signed" or b.mode == "split") and b.ymin < 0 and b.ymax > 0 then
        rect(grid, LM, zero, plotW, 1, GRID, math.min(1, GRID[4] * 2.5))
      end
    end

    -- X labels: 3 to 5 evenly spaced days, never more than the days there are (two days show two labels, not a repeated one)
    local k = math.max(1, math.min(5, math.floor(plotW / 90), n))
    local fx = spec.formatX or function(d) return tostring(d) end
    for i = 0, k - 1 do
      local day = k == 1 and xmin or xmin + math.floor(i * (n - 1) / (k - 1) + 0.5)
      label(fx(day), xOf(day), tm + total + 9, "CENTER", 70)
    end

    -- Hover columns, one per day with data, spanning both panels
    local byDay = {}
    for _, p in ipairs(spec.points or {}) do byDay[p.day] = p end
    local colW = math.max(2, slot)
    for _, p in ipairs(spec.points or {}) do
      local c = cols.Get()
      c:ClearAllPoints()
      c:SetPoint("TOPLEFT", canvas, "TOPLEFT", xOf(p.day) - colW / 2, -tm)
      c:SetSize(colW, total)
      c.hx, c.hy, c.hw, c.hh = xOf(p.day) - colW / 2, tm, colW, total
      c.point = byDay[p.day]
    end
  end

  -- A theme or text size change mutates the colour tokens and metrics in place: what is drawn is stale even when the
  -- data did not change.
  UI.Skin.OnRelayout(function()
    drawn = nil
    if f:IsShown() then chart:RequestRedraw() end
  end)

  f:SetScript("OnSizeChanged", function() chart:RequestRedraw() end)
  return chart
end

-- Spec for the profit curve: cumulative net cash as the line, daily net as signed bars. other (optional): Other
-- records counted in (Market.NetSeries); the bars then split each day into the AH (green / red) and the other gold
-- (blue). A range of a day or less draws one bar per hour (Market.CurveStep). Returns spec, series
-- (Market.NetSeries points).
function C.GoldSpec(db, startT, now, other)
  local M, U, S = A.Market, A.Util, UI.Skin
  local step = M.CurveStep(startT, now)
  local hourly = step < 86400
  local day0 = M.Day0()
  local series = M.NetSeries(db, startT, now, day0, other, step)
  local spec = { points = series,
    formatX = function(day) return date(hourly and "%H:00" or "%m/%d", day * step + day0) end,
    tooltip = function(p, tip)
      tip = S.TipOn(tip)
      tip:Title(date(hourly and "%Y-%m-%d %H:00" or "%Y-%m-%d", p.t))
      tip:Line(L["In: %s"]:format(U.Coins(p.inn, true)), "green")
      tip:Line(L["Out: %s"]:format(U.Coins(p.out, true)), "red")
      if other then
        tip:Line(L["AH: %s"]:format(U.SignedMoney(p.ah)))
        tip:Line(L["Other gold: %s"]:format(U.SignedMoney(p.other)))
      end
      tip:Line((hourly and L["Hour net: %s"] or L["Day net: %s"]):format(U.SignedMoney(p.net)), "white")
      tip:Line(L["Total: %s"]:format(U.SignedMoney(p.cum)), "gold")
    end }
  if #series == 0 then
    spec.message = L["No ledger records in this range"]
    return spec, series
  end
  spec.xmin, spec.xmax = series[1].day, series[#series].day
  local lo, hi, nlo, nhi
  local pp, bp = {}, {}
  for i, p in ipairs(series) do
    lo = math.min(lo or p.cum, p.cum); hi = math.max(hi or p.cum, p.cum)
    local top, bottom = p.net, p.net
    if other then
      top = math.max(p.ah, 0) + math.max(p.other, 0)
      bottom = math.min(p.ah, 0) + math.min(p.other, 0)
    end
    nlo = math.min(nlo or bottom, bottom); nhi = math.max(nhi or top, top)
    pp[i] = { day = p.day, lo = p.cum }
    bp[i] = other and { day = p.day, a = p.ah, b = p.other } or { day = p.day, a = p.net }
  end
  if #series < 2 then spec.message = hourly and L["Only one hour of records so far"] or L["Only one day of records so far"] end
  local ymin, ymax, ticks = M.Scale(math.min(lo, 0), math.max(hi, 0), 4)
  spec.price = { mode = "line", ymin = ymin, ymax = ymax, ticks = ticks, format = U.CoinsUnit, pts = pp, base = 0 }
  spec.bars = { mode = other and "split" or "signed", ymin = math.min(nlo, 0), ymax = math.max(nhi, 0), pts = bp,
    title = other and (S.Color(L["AH"], "green") .. "  " .. S.Color(L["Other"], "blue")) or nil,
    labels = { U.CoinsUnit(math.max(nhi, 0)), U.CoinsUnit(math.min(nlo, 0)) } }
  return spec, series
end

-- Spec for the wallet curve: gold held per day (line), daily change as signed bars. char nil =
-- account total (realm, when given, leaves out characters whose records are on another realm, as
-- Wallet.Chars does). worth = true: net worth (gold plus holdings value). Returns spec, series
-- (Wallet.Series / NetWorth points).
function C.WalletSpec(db, char, startT, now, worth, realm)
  local M, U, W, S = A.Market, A.Util, A.Wallet, UI.Skin
  local series = worth and W.NetWorth(db, char, startT, now, realm) or W.Series(db, char, startT, now, realm)
  local day0 = M.Day0()
  for _, p in ipairs(series) do p.day = M.DayOf(p.t, day0) end
  local spec = { points = series, formatX = function(day) return date("%m/%d", M.DayStart(day, day0)) end,
    tooltip = function(p, tip)
      tip = S.TipOn(tip)
      tip:Title(date("%Y-%m-%d", p.t))
      tip:Line((worth and L["Net worth: %s"] or L["Gold: %s"]):format(U.Coins(p.value, true)), "gold")
      if worth then
        tip:Line(L["Gold: %s"]:format(U.Coins(p.gold or 0, true)))
        tip:Line(L["Items and postings: %s"]:format(U.Coins(p.items or 0, true)))
        if (p.mail or 0) > 0 then tip:Line(L["Mailbox: %s"]:format(U.Coins(p.mail, true))) end
      end
      if p.change then
        tip:Line(L["Day change: %s"]:format(U.SignedMoney(p.change)), p.change >= 0 and "green" or "red")
      end
      if p.chars and not char then
        local names = {}
        for c in pairs(p.chars) do names[#names + 1] = c end
        table.sort(names)
        for _, c in ipairs(names) do tip:Line(c .. ": " .. U.Coins(p.chars[c], true)) end
        if p.more then tip:Line(L["+%s more"]:format(p.more) .. ": " .. U.Coins(p.moreValue, true), "dim") end
      end
    end }
  if #series == 0 then
    spec.message = L["No gold recorded yet: log in on a character to start the curve"]
    return spec, series
  end
  spec.xmin, spec.xmax = series[1].day, series[#series].day
  local lo, hi, clo, chi
  local pp, bp = {}, {}
  for i, p in ipairs(series) do
    lo = math.min(lo or p.value, p.value); hi = math.max(hi or p.value, p.value)
    local ch = p.change or 0
    clo = math.min(clo or ch, ch); chi = math.max(chi or ch, ch)
    pp[i] = { day = p.day, lo = p.value }
    bp[i] = { day = p.day, a = ch }
  end
  if #series < 2 then spec.message = L["Only one day of gold recorded so far"] end
  local ymin, ymax, ticks = M.Scale(lo, hi, 4)
  spec.price = { mode = "line", ymin = ymin, ymax = ymax, ticks = ticks, format = U.CoinsUnit, pts = pp }
  spec.bars = { mode = "signed", ymin = math.min(clo, 0), ymax = math.max(chi, 0), pts = bp,
    labels = { U.CoinsUnit(math.max(chi, 0)), U.CoinsUnit(math.min(clo, 0)) } }
  return spec, series
end
