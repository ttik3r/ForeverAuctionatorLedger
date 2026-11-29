-- Stats page: KPI row, then Money, Listings, Losses, Records, By weekday, By hour and By
-- character panels in a two-column grid inside a scroll frame. Numbers come from Stats.Compute.
local A = AHLedger
local UI = A.UI
local S = UI.Skin
local C = S.C
local U = A.Util
-- Looked up per call so the module is not captured at load.
local ST = setmetatable({}, { __index = function(_, k) return A.Stats[k] end })

local KPI_H = 70
local GAP = 6
local PAD = 10
local HEAD = 28
local ROW = 18
local BAR_ROW = 24
local ITEM_ROW = 20
local MAX_CHAR_ROWS = 12
local CHART_H = 64

local function tint(text, name) return S.Color(text, name) end
local function out(v) return v and v > 0 and tint(U.CoinsShort(v), "red") or tint("0", "dim") end
local function inn(v) return v and v > 0 and tint(U.CoinsShort(v), "green") or tint("0", "dim") end
local function dash() return tint("-", "dim") end
local function plural(n, one, many) return n .. " " .. (n == 1 and one or many) end

local function duration(sec)
  if not sec then return dash() end
  if sec < 90 then return sec .. "s" end
  if sec < 5400 then return string.format("%d min", math.floor(sec / 60 + 0.5)) end
  if sec < 129600 then return string.format("%.1f h", sec / 3600) end
  return string.format("%.1f days", sec / 86400)
end

function UI.CreateStatsPage(parent, ctx)
  local page = {}
  local f = CreateFrame("Frame", nil, parent)
  page.frame = f

  -- ## Scroll frame with one content child ----------------------------------------
  local scroll = CreateFrame("ScrollFrame", nil, f)
  scroll:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, 0)
  scroll:EnableMouse(true)
  scroll:EnableMouseWheel(true)
  page.scroll = scroll
  local c = CreateFrame("Frame", nil, scroll)
  c:SetSize(900, 600)
  scroll:SetScrollChild(c)
  page.content = c
  scroll:SetScript("OnSizeChanged", function(_, w) if w and w > 0 then c:SetWidth(w) end end)

  local track = f:CreateTexture(nil, "ARTWORK")
  track:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, 0)
  track:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -2, 0)
  track:SetWidth(4)
  track:SetColorTexture(C.text[1], C.text[2], C.text[3], 0.06)
  local thumb = f:CreateTexture(nil, "OVERLAY")
  thumb:SetWidth(4)
  thumb:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 0.55)

  local shownOffset
  local function syncThumb()
    local range = scroll:GetVerticalScrollRange() or 0
    local h = scroll:GetHeight() or 0
    local off = scroll:GetVerticalScroll() or 0
    if range <= 0 or h <= 0 then thumb:Hide(); track:Hide(); shownOffset = off; return end
    track:Show(); thumb:Show()
    local ch = c:GetHeight() or h
    local th = math.max(24, h * h / math.max(ch, h))
    thumb:SetHeight(th)
    thumb:ClearAllPoints()
    thumb:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -(off / range) * (h - th))
    shownOffset = off
  end
  local function scrollBy(delta)
    scroll:SetVerticalScroll(math.max(0, math.min(scroll:GetVerticalScrollRange() or 0,
      (scroll:GetVerticalScroll() or 0) - delta * 36)))
    syncThumb()
  end
  scroll:SetScript("OnMouseWheel", function(_, delta) scrollBy(delta) end)
  f:SetScript("OnUpdate", function()
    if scroll:GetVerticalScroll() ~= shownOffset then syncThumb() end
  end)
  page.ScrollBy = function(_, delta) scrollBy(delta) end

  -- ## KPI row --------------------------------------------------------------------
  local kpiRow = CreateFrame("Frame", nil, c)
  kpiRow:SetPoint("TOPLEFT", c, "TOPLEFT", 0, 0)
  kpiRow:SetPoint("TOPRIGHT", c, "TOPRIGHT", 0, 0)
  kpiRow:SetHeight(KPI_H)
  local tiles = {}
  for i = 1, 4 do tiles[i] = S.Kpi(kpiRow) end
  S.SplitH(kpiRow, tiles, { 1, 1, 1, 1 }, GAP)

  local grid = CreateFrame("Frame", nil, c)
  grid:SetPoint("TOPLEFT", kpiRow, "BOTTOMLEFT", 0, -GAP)
  grid:SetPoint("TOPRIGHT", kpiRow, "BOTTOMRIGHT", 0, -GAP)
  local empty = S.Text(c, "GameFontDisable", "CENTER")
  empty:SetPoint("TOP", kpiRow, "BOTTOM", 0, -60)
  empty:SetText("Nothing recorded in this range. Try a longer range or clear the filters.")

  -- Panels of the 2-column grid: side "L" / "R" / nil (full width) at a y offset in grid.
  local function panel(title, side, y, h)
    local p = S.Panel(grid, { title = title })
    p:SetHeight(h)
    if side == "L" then
      p:SetPoint("TOPLEFT", grid, "TOPLEFT", 0, -y)
      p:SetPoint("TOPRIGHT", grid, "TOP", -GAP / 2, -y)
    elseif side == "R" then
      p:SetPoint("TOPLEFT", grid, "TOP", GAP / 2, -y)
      p:SetPoint("TOPRIGHT", grid, "TOPRIGHT", 0, -y)
    else
      p:SetPoint("TOPLEFT", grid, "TOPLEFT", 0, -y)
      p:SetPoint("TOPRIGHT", grid, "TOPRIGHT", 0, -y)
    end
    return p
  end

  -- Label / value row inside a panel at slot y (px below the title).
  local function kv(p, y, label, indent)
    local r = {}
    r.label = S.Text(p, S.FONT_SMALL, "LEFT", C.muted)
    r.label:SetPoint("TOPLEFT", p, "TOPLEFT", PAD + (indent or 0), -y)
    r.label:SetText(label)
    r.value = S.Text(p, S.FONT_SMALL, "RIGHT")
    r.value:SetPoint("TOPRIGHT", p, "TOPRIGHT", -PAD, -y)
    r.value:SetPoint("LEFT", r.label, "RIGHT", 8, 0)
    return r
  end

  local rowsY = HEAD + 2
  local TOP_A = 0

  -- ## Money --------------------------------------------------------------------
  local MONEY_H = rowsY + 12 * ROW + 14
  local money = panel("Money", "L", TOP_A, MONEY_H)
  local mrows = {}
  local mdefs = { { "gross", "Gross sales" }, { "cut", "AH cut paid" }, { "paid", "Deposits paid on posts" },
    { "back", "Deposits refunded on sales" }, { "lost", "Deposits lost" }, { "lostExp", "to expiries", 12 },
    { "lostCan", "to cancels", 12 }, { "spent", "Purchases spent" }, { "net", "Net" },
    { "avg", "Average net per active day" }, { "best", "Best day" }, { "worst", "Worst day" } }
  local my = rowsY
  for _, d in ipairs(mdefs) do
    if d[1] == "net" then
      local line = S.Divider(money, C.gold, 0.2)
      line:SetPoint("TOPLEFT", money, "TOPLEFT", PAD, -(my + 1))
      line:SetPoint("TOPRIGHT", money, "TOPRIGHT", -PAD, -(my + 1))
      my = my + 4
    end
    mrows[d[1]] = kv(money, my, d[2], d[3])
    my = my + ROW
  end
  mrows.net.label:SetTextColor(C.text[1], C.text[2], C.text[3])

  -- ## Listings -----------------------------------------------------------------
  local lst = panel("Listings", "R", TOP_A, MONEY_H)
  local lrows = {}
  local ly = rowsY
  for _, d in ipairs({ { "posts", "Postings made" }, { "units", "Units posted" }, { "sold", "Sold" },
    { "expired", "Expired" }, { "cancelled", "Cancelled" } }) do
    lrows[d[1]] = kv(lst, ly, d[2]); ly = ly + ROW
  end
  ly = ly + 4
  local bars = {}
  for _, d in ipairs({ { "sale", "Sale rate", "green" }, { "cancel", "Cancel rate", "orange" },
    { "expiry", "Expiry rate", "grey" } }) do
    local r = {}
    r.label = S.Text(lst, S.FONT_SMALL, "LEFT", C.muted)
    r.label:SetPoint("TOPLEFT", lst, "TOPLEFT", PAD, -ly)
    r.label:SetText(d[2])
    r.value = S.Text(lst, S.FONT_SMALL, "RIGHT")
    r.value:SetPoint("TOPRIGHT", lst, "TOPRIGHT", -PAD, -ly)
    r.value:SetWidth(44)
    r.bar = S.Bar(lst, 80, 7)
    r.bar:SetPoint("TOPLEFT", lst, "TOPLEFT", PAD + 84, -(ly + 3))
    r.bar:SetPoint("TOPRIGHT", lst, "TOPRIGHT", -(PAD + 52), -(ly + 3))
    r.color = d[3]
    bars[d[1]] = r
    ly = ly + BAR_ROW
  end
  ly = ly + 2
  lrows.ttl = kv(lst, ly, "Average time to sell"); ly = ly + ROW
  lrows.chg = kv(lst, ly, "Median sale price vs listing")

  -- ## Losses -------------------------------------------------------------------
  local LOSS_H = rowsY + 16 + 5 * ITEM_ROW + 8
  local REC_H = rowsY + 7 * ITEM_ROW + 8
  local ROW2_H = math.max(LOSS_H, REC_H)
  local ROW2_Y = TOP_A + MONEY_H + GAP
  local loss = panel("Losses", "L", ROW2_Y, ROW2_H)

  -- Two top-5 lists side by side: the left starts at the panel edge, the right at its centre.
  local function lossList(title, right)
    local x1 = right and "TOP" or "TOPLEFT"
    local ox = right and (PAD / 2 + 2) or PAD
    local lab = S.Label(loss, title)
    lab:SetPoint("TOPLEFT", loss, x1, ox, -rowsY)
    local list = {}
    for i = 1, 5 do
      local y = rowsY + 16 + (i - 1) * ITEM_ROW
      local r = CreateFrame("Frame", nil, loss)
      r:SetHeight(ITEM_ROW)
      r:SetPoint("TOPLEFT", loss, x1, ox, -y)
      if right then r:SetPoint("TOPRIGHT", loss, "TOPRIGHT", -PAD, -y)
      else r:SetPoint("TOPRIGHT", loss, "TOP", -(PAD / 2 + 2), -y) end
      r.icon = S.Icon(r, 14)
      r.icon:SetPoint("LEFT", r, "LEFT", 0, 0)
      r.right = S.Text(r, S.FONT_SMALL, "RIGHT")
      r.right:SetPoint("RIGHT", r, "RIGHT", 0, 0)
      r.name = S.Text(r, S.FONT_SMALL)
      r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
      r.name:SetPoint("RIGHT", r.right, "LEFT", -6, 0)
      list[i] = r
    end
    local none = S.Text(loss, "GameFontDisableSmall", "LEFT")
    none:SetPoint("TOPLEFT", loss, x1, ox, -(rowsY + 18))
    none:SetText("None")
    return list, none
  end
  local depList, depNone = lossList("Most deposits lost", false)
  local canList, canNone = lossList("Most cancelled", true)

  -- ## Records ------------------------------------------------------------------
  local rec = panel("Records", "R", ROW2_Y, ROW2_H)
  local rrows = {}
  local ry = rowsY
  for _, d in ipairs({ { "big", "Biggest single sale" }, { "sold", "Most sold item" },
    { "profit", "Most profitable item" }, { "busy", "Most active day" }, { "streak", "Longest sale streak" },
    { "items", "Distinct items traded" }, { "chars", "Characters active" } }) do
    local r = CreateFrame("Frame", nil, rec)
    r:SetHeight(ITEM_ROW)
    r:SetPoint("TOPLEFT", rec, "TOPLEFT", PAD, -ry)
    r:SetPoint("TOPRIGHT", rec, "TOPRIGHT", -PAD, -ry)
    r.label = S.Text(r, S.FONT_SMALL, "LEFT", C.muted)
    r.label:SetPoint("LEFT", r, "LEFT", 0, 0)
    r.label:SetWidth(128)
    r.label:SetText(d[2])
    r.icon = S.Icon(r, 14)
    r.icon:SetPoint("LEFT", r, "LEFT", 134, 0)
    r.right = S.Text(r, S.FONT_SMALL, "RIGHT")
    r.right:SetPoint("RIGHT", r, "RIGHT", 0, 0)
    r.name = S.Text(r, S.FONT_SMALL)
    r.name:SetPoint("RIGHT", r.right, "LEFT", -6, 0)
    rrows[d[1]] = r
    ry = ry + ITEM_ROW
  end
  local function setRecord(r, hasIcon, name, right, item)
    r.icon:SetShown(hasIcon)
    r.name:ClearAllPoints()
    if hasIcon then
      r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
    else
      r.name:SetPoint("LEFT", r, "LEFT", 134, 0)
    end
    r.name:SetPoint("RIGHT", r.right, "LEFT", -6, 0)
    if hasIcon and item then r.icon:Set(item.itemID or item.link, item.name) end
    r.name:SetText(name or dash())
    r.right:SetText(right or "")
  end

  -- ## Bar charts: weekday and hour ---------------------------------------------
  local ROW3_Y = ROW2_Y + ROW2_H + GAP
  local ROW3_H = HEAD + 18 + CHART_H + 18 + 8
  local function chart(title, side, n, labelEvery)
    local p = panel(title, side, ROW3_Y, ROW3_H)
    p.sub = S.Text(p, S.FONT_LABEL, "RIGHT", C.dim)
    p.sub:SetPoint("TOPRIGHT", p, "TOPRIGHT", -PAD, -9)
    p.sub:SetText("bar = gold sold, number = sales")
    p.slots = {}
    for i = 1, n do
      local slot = CreateFrame("Frame", nil, p)
      slot:SetHeight(CHART_H + 18)
      slot.bar = slot:CreateTexture(nil, "ARTWORK")
      slot.bar:SetPoint("BOTTOM", slot, "BOTTOM", 0, 0)
      slot.count = S.Text(slot, S.FONT_LABEL, "CENTER", C.muted)
      slot.count:SetPoint("BOTTOM", slot.bar, "TOP", 0, 2)
      slot.count:SetWidth(40)
      p.slots[i] = slot
    end
    p.labels = {}
    for i = 1, n do
      if labelEvery(i) then
        local l = S.Text(p, S.FONT_LABEL, "CENTER", C.muted)
        l:SetWidth(40)
        p.labels[i] = l
      end
    end
    p.n = n
    local function layout()
      local w = p:GetWidth()
      if not w or w <= 0 then return end
      local cw = (w - 2 * PAD) / n
      for i, slot in ipairs(p.slots) do
        slot:ClearAllPoints()
        slot:SetPoint("TOPLEFT", p, "TOPLEFT", PAD + (i - 1) * cw, -(HEAD + 12))
        slot:SetWidth(cw)
        slot.bar:SetWidth(math.max(2, math.min(34, cw - (n > 10 and 3 or 14))))
        local l = p.labels[i]
        if l then
          l:ClearAllPoints()
          l:SetPoint("TOP", slot, "BOTTOM", 0, -3)
        end
      end
    end
    p:SetScript("OnSizeChanged", layout)
    layout()
    return p
  end
  local wk = chart("By weekday", "L", 7, function() return true end)
  local hr = chart("By hour", "R", 24, function(i) return (i - 1) % 3 == 0 end)
  local noSales = S.Text(wk, "GameFontDisableSmall", "CENTER")
  noSales:SetPoint("CENTER", wk, "CENTER", 0, -6)
  noSales:SetText("No sales in this range")
  local noSales2 = S.Text(hr, "GameFontDisableSmall", "CENTER")
  noSales2:SetPoint("CENTER", hr, "CENTER", 0, -6)
  noSales2:SetText("No sales in this range")

  local function fillChart(p, buckets, none)
    local maxGold, any = 0, false
    for _, b in ipairs(buckets) do
      maxGold = math.max(maxGold, b.gold)
      if b.count > 0 then any = true end
    end
    none:SetShown(not any)
    local topIdx
    for i, b in ipairs(buckets) do if b.gold == maxGold and maxGold > 0 and not topIdx then topIdx = i end end
    for i, b in ipairs(buckets) do
      local slot = p.slots[i]
      local h = maxGold > 0 and b.gold > 0 and math.max(2, math.floor(b.gold / maxGold * CHART_H)) or 0
      slot.bar:SetHeight(math.max(h, 1))
      local col = i == topIdx and C.gold or C.green
      slot.bar:SetColorTexture(col[1], col[2], col[3], h > 0 and (i == topIdx and 0.95 or 0.55) or 0.12)
      if p.n <= 10 then
        slot.count:SetText(b.count > 0 and tostring(b.count) or "")
      else
        slot.count:SetText(i == topIdx and tostring(b.count) or "")
      end
      slot:SetShown(any or true)
      local l = p.labels[i]
      if l then l:SetText(p.n <= 10 and b.label or string.format("%02d", tonumber(b.label))) end
    end
  end

  -- ## By character ---------------------------------------------------------------
  local ROW4_Y = ROW3_Y + ROW3_H + GAP
  local charP = panel("By character", nil, ROW4_Y, 100)
  local function colHead(text, right, w)
    local l = S.Label(charP, text)
    l:SetJustifyH("RIGHT")
    l:SetPoint("TOPRIGHT", charP, "TOPRIGHT", -right, -(HEAD))
    l:SetWidth(w)
    return l
  end
  S.Label(charP, "Character"):SetPoint("TOPLEFT", charP, "TOPLEFT", PAD, -HEAD)
  colHead("Net", PAD, 100)
  colHead("Gross sales", PAD + 106, 100)
  colHead("Sale rate", PAD + 212, 120)
  local crow = {}
  for i = 1, MAX_CHAR_ROWS do
    local r = CreateFrame("Frame", nil, charP)
    r:SetHeight(ITEM_ROW)
    r:SetPoint("TOPLEFT", charP, "TOPLEFT", PAD, -(HEAD + 16 + (i - 1) * ITEM_ROW))
    r:SetPoint("TOPRIGHT", charP, "TOPRIGHT", -PAD, -(HEAD + 16 + (i - 1) * ITEM_ROW))
    r.net = S.Text(r, S.FONT_SMALL, "RIGHT"); r.net:SetPoint("RIGHT", r, "RIGHT", 0, 0); r.net:SetWidth(100)
    r.gross = S.Text(r, S.FONT_SMALL, "RIGHT"); r.gross:SetPoint("RIGHT", r, "RIGHT", -106, 0); r.gross:SetWidth(100)
    r.pct = S.Text(r, S.FONT_SMALL, "RIGHT"); r.pct:SetPoint("RIGHT", r, "RIGHT", -212, 0); r.pct:SetWidth(40)
    r.bar = S.Bar(r, 70, 6); r.bar:SetPoint("RIGHT", r.pct, "LEFT", -6, 0)
    r.name = S.Text(r, S.FONT_SMALL)
    r.name:SetPoint("LEFT", r, "LEFT", 0, 0)
    r.name:SetPoint("RIGHT", r.bar, "LEFT", -8, 0)
    crow[i] = r
  end
  local charMore = S.Text(charP, "GameFontDisableSmall", "LEFT")
  local charNone = S.Text(charP, "GameFontDisableSmall", "LEFT")
  charNone:SetText("No character activity in this range")

  -- ## Refresh ----------------------------------------------------------------
  local function rateColor(rate) return rate and (rate >= 0.5 and "green" or rate >= 0.25 and "orange" or "red") or "gold" end

  function page:Compute()
    return ST.Compute(A.DB.Get(), UI.Range(), UI.state.char, time(), ctx.Extra())
  end

  function page:Refresh()
    if not A.DB.ready then return end
    local st = self:Compute()
    self.stats = st
    local m, L, r = st.money, st.listings, st.records
    local rname = UI.RANGE_NAME and UI.RANGE_NAME[UI.Range()] or UI.Range()

    -- KPI tiles
    tiles[1]:Set("Net (" .. UI.Range() .. ")", S.Signed(m.net),
      m.avgNetPerDay and (S.Signed(m.avgNetPerDay) .. tint(" per active day", "muted")) or "no activity yet",
      m.net >= 0 and "green" or "red")
    tiles[2]:Set("Deposits lost", out(m.depositLost),
      plural(L.expiredCount, "expiry", "expiries") .. ", " .. plural(L.cancelledCount, "cancel", "cancels"), "red")
    tiles[3]:Set("AH cut paid", out(m.cut),
      m.gross > 0 and string.format("%.1f%% of gross sales", m.cut / m.gross * 100) or "no sales yet", "orange")
    tiles[4]:Set("Cancelled", tostring(L.cancelledCount),
      plural(L.cancelledQty, "unit", "units") .. (L.cancelRate and string.format(", %.0f%% of unsold", L.cancelRate * 100) or ""),
      "orange")

    grid:SetShown(not st.empty)
    empty:SetShown(st.empty)

    -- Money
    mrows.gross.value:SetText(inn(m.gross))
    mrows.cut.value:SetText(out(m.cut))
    mrows.paid.value:SetText(out(m.depositPaid))
    mrows.back.value:SetText(inn(m.depositBack))
    mrows.lost.value:SetText(out(m.depositLost))
    mrows.lostExp.value:SetText(out(m.depositLostExpired))
    mrows.lostCan.value:SetText(out(m.depositLostCancelled))
    mrows.spent.value:SetText(out(m.spent))
    mrows.net.value:SetText(S.Signed(m.net))
    mrows.avg.value:SetText(m.avgNetPerDay and S.Signed(m.avgNetPerDay) or dash())
    mrows.best.value:SetText(m.bestDay and (tint(m.bestDay.date .. "  ", "muted") .. S.Signed(m.bestDay.net)) or dash())
    mrows.worst.value:SetText(m.worstDay and (tint(m.worstDay.date .. "  ", "muted") .. S.Signed(m.worstDay.net)) or dash())

    -- Listings
    lrows.posts.value:SetText(tostring(L.posts))
    lrows.units.value:SetText(tostring(L.postUnits))
    lrows.sold.value:SetText(tint(plural(L.soldCount, "sale", "sales"), "green") .. tint("  " .. plural(L.soldQty, "unit", "units"), "muted"))
    lrows.expired.value:SetText(plural(L.expiredCount, "listing", "listings") .. tint("  " .. plural(L.expiredQty, "unit", "units"), "muted"))
    lrows.cancelled.value:SetText(plural(L.cancelledCount, "listing", "listings") .. tint("  " .. plural(L.cancelledQty, "unit", "units"), "muted"))
    local rates = { sale = L.saleRate, cancel = L.cancelRate, expiry = L.expiryRate }
    for k, b in pairs(bars) do
      local v = rates[k]
      b.bar:SetValue(v or 0, k == "sale" and rateColor(v) or b.color)
      b.value:SetText(v and string.format("%.0f%%", v * 100) or dash())
    end
    lrows.ttl.value:SetText(L.avgTimeToSell and (duration(L.avgTimeToSell) .. tint("  " .. plural(L.timedSales, "sale", "sales"), "muted")) or dash())
    lrows.chg.value:SetText(L.medianPriceChange and (S.Pct(L.medianPriceChange * 100, 1)) or dash())

    -- Losses
    local function fillLoss(list, none, data, text)
      none:SetShown(#data == 0)
      for i, row in ipairs(list) do
        local d = data[i]
        row:SetShown(d ~= nil)
        if d then
          row.icon:Set(d.itemID or d.link, d.name)
          row.name:SetText(S.ItemName(d.name, d.itemID, d.link))
          row.right:SetText(text(d))
        end
      end
    end
    fillLoss(depList, depNone, st.losses.byDeposit, function(d) return out(d.depositLost) end)
    fillLoss(canList, canNone, st.losses.byCancel, function(d)
      return tint(d.cancels .. "x", "orange") .. tint("  " .. plural(d.cancelQty, "unit", "units"), "muted")
    end)

    -- Records
    local big = r.biggestSale
    setRecord(rrows.big, big ~= nil, big and S.ItemName(big.name, big.itemID, big.link),
      big and (inn(big.gross) .. tint("  " .. big.date, "muted")), big)
    setRecord(rrows.sold, r.mostSold ~= nil, r.mostSold and S.ItemName(r.mostSold.name, r.mostSold.itemID, r.mostSold.link),
      r.mostSold and plural(r.mostSold.qty, "unit", "units"), r.mostSold)
    setRecord(rrows.profit, r.mostProfitable ~= nil, r.mostProfitable and S.ItemName(r.mostProfitable.name, r.mostProfitable.itemID, r.mostProfitable.link),
      r.mostProfitable and S.Signed(r.mostProfitable.net), r.mostProfitable)
    setRecord(rrows.busy, false, r.busiestDay and r.busiestDay.date, r.busiestDay and plural(r.busiestDay.events, "event", "events"))
    setRecord(rrows.streak, false, r.streak > 0 and plural(r.streak, "day", "days") or nil,
      r.streakEnd and tint("ending " .. r.streakEnd, "muted"))
    setRecord(rrows.items, false, tostring(r.distinctItems))
    setRecord(rrows.chars, false, tostring(r.activeChars))

    -- Charts
    fillChart(wk, st.weekday, noSales)
    fillChart(hr, st.hour, noSales2)

    -- Characters
    local n = math.min(#st.chars, MAX_CHAR_ROWS)
    charNone:SetShown(#st.chars == 0)
    charNone:ClearAllPoints()
    charNone:SetPoint("TOPLEFT", charP, "TOPLEFT", PAD, -(HEAD + 16))
    for i, row in ipairs(crow) do
      local d = st.chars[i]
      row:SetShown(i <= n)
      if d then
        row.name:SetText(d.name)
        row.gross:SetText(inn(d.gross))
        row.net:SetText(S.Signed(d.net))
        row.pct:SetText(d.saleRate and string.format("%.0f%%", d.saleRate * 100) or dash())
        row.bar:SetValue(d.saleRate or 0, rateColor(d.saleRate))
      end
    end
    local extra = #st.chars - n
    charMore:SetShown(extra > 0)
    charMore:ClearAllPoints()
    charMore:SetPoint("TOPLEFT", charP, "TOPLEFT", PAD, -(HEAD + 16 + n * ITEM_ROW + 2))
    charMore:SetText(extra > 0 and ("+" .. extra .. " more") or "")
    local rowsH = math.max(n, 1) * ITEM_ROW + (extra > 0 and 14 or 0)
    local charH = HEAD + 16 + rowsH + 10
    charP:SetHeight(charH)
    local gridH = ROW4_Y + charH
    grid:SetHeight(gridH)
    c:SetHeight(KPI_H + GAP + (st.empty and 120 or gridH) + 4)
    scroll:SetVerticalScroll(math.min(scroll:GetVerticalScroll() or 0, scroll:GetVerticalScrollRange() or 0))
    syncThumb()
  end

  function page:Export()
    if not A.DB.ready then return end
    return ST.CSV(self:Compute())
  end

  return page
end
