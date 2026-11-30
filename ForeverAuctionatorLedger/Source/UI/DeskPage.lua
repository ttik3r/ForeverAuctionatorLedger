-- Desk page: four KPI tiles, profit curve with daily net bars, top movers from the
-- watchlist and the last events. See docs/design.md, "UI v2: Trading desk".
local A = AHLedger
local UI = A.UI
local S = UI.Skin
local C = S.C
local Q, M, U = A.Query, A.Market, A.Util
-- Looked up per call: AuctionatorHistory.lua loads before this file but may be replaced in tests.
local H = setmetatable({}, { __index = function(_, k) return A.History[k] end })

local KPI_H = 74
local RECENT_ROWS, RECENT_ROW_H = 8, 17
local DESK_EVENTS = 100 -- newest events the recent list scrolls through
local RECENT_H = 30 + RECENT_ROWS * RECENT_ROW_H + 4
local MOVER_ROWS, MOVER_ROW_H = 8, 26
local WORTH_W, WORTH_ROW_H, WORTH_STALE = 180, 20, 7 * 86400

local RANGE_NAME = { session = "this session", today = "today", ["7d"] = "7 days", ["30d"] = "30 days",
  ["90d"] = "90 days", reset = "since weekly reset", all = "all time" }
UI.RANGE_NAME = RANGE_NAME

function UI.CreateDeskPage(parent, ctx)
  local page = {}
  local f = CreateFrame("Frame", nil, parent)
  page.frame = f

  -- KPI row
  local kpiRow = CreateFrame("Frame", nil, f)
  kpiRow:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  kpiRow:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
  kpiRow:SetHeight(KPI_H)
  local tiles = {}
  for i = 1, 4 do tiles[i] = S.Kpi(kpiRow) end
  S.SplitH(kpiRow, tiles, { 1, 1, 1, 1 }, 6)

  -- Recent activity (bottom)
  local recent = S.Panel(f, { title = "Recent activity" })
  recent:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
  recent:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  recent:SetHeight(RECENT_H)
  local more = CreateFrame("Button", nil, recent)
  more.fs = S.ButtonText(more, S.Fonts.label, "View all")
  more:SetSize(more.fs:GetStringWidth() + 8, 16)
  more:SetPoint("TOPRIGHT", recent, "TOPRIGHT", -6, -6)
  more:SetScript("OnClick", function() ctx.Go("activity") end)
  more:SetScript("OnEnter", function(self) self.fs:SetTextColor(1, 1, 1) end)
  more:SetScript("OnLeave", function(self) self.fs:SetTextColor(C.gold[1], C.gold[2], C.gold[3]) end)
  more.fs:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
  local pos = S.Text(recent, S.FONT_SMALL, "RIGHT", C.dim)
  pos:SetPoint("RIGHT", more, "LEFT", -8, 0)

  -- Mouse wheel scrolls through the events (3 rows per notch).
  local events, offset = {}, 0
  local renderRecent
  recent:EnableMouseWheel(true)
  recent:SetScript("OnMouseWheel", function(_, delta)
    local maxOff = math.max(0, #events - RECENT_ROWS)
    local o = math.max(0, math.min(maxOff, offset - delta * 3))
    if o ~= offset then offset = o; renderRecent() end
  end)

  local rrows = {}
  for i = 1, RECENT_ROWS do
    local r = CreateFrame("Button", nil, recent)
    r:SetHeight(RECENT_ROW_H)
    r:SetPoint("TOPLEFT", recent, "TOPLEFT", 4, -26 - (i - 1) * RECENT_ROW_H)
    r:SetPoint("TOPRIGHT", recent, "TOPRIGHT", -4, -26 - (i - 1) * RECENT_ROW_H)
    r:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
    r:GetHighlightTexture():SetVertexColor(C.hi[1], C.hi[2], C.hi[3], C.hi[4])
    r.ago = S.Text(r, S.FONT_SMALL, "LEFT", C.muted)
    r.ago:SetPoint("LEFT", r, "LEFT", 6, 0); r.ago:SetWidth(54)
    r.badge = S.Badge(r, 62)
    r.badge:SetPoint("LEFT", r, "LEFT", 62, 0)
    r.icon = S.Icon(r, 14)
    r.icon:SetPoint("LEFT", r, "LEFT", 134, 0)
    r.amount = S.Text(r, S.FONT_SMALL, "RIGHT")
    r.amount:SetPoint("RIGHT", r, "RIGHT", -6, 0); r.amount:SetWidth(120)
    r.qty = S.Text(r, S.FONT_SMALL, "RIGHT", C.muted)
    r.qty:SetPoint("RIGHT", r.amount, "LEFT", -8, 0); r.qty:SetWidth(40)
    r.name = S.Text(r, S.FONT_SMALL)
    r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
    r.name:SetPoint("RIGHT", r.qty, "LEFT", -8, 0)
    r:SetScript("OnClick", function() ctx.Go("activity") end)
    rrows[i] = r
  end
  local recentEmpty = S.Text(recent, S.FONT_DISABLE, "CENTER")
  recentEmpty:SetPoint("CENTER", recent, "CENTER", 0, -8)
  recentEmpty:SetText("No activity recorded yet")

  -- Middle: profit curve | top movers
  local mid = CreateFrame("Frame", nil, f)
  mid:SetPoint("TOPLEFT", kpiRow, "BOTTOMLEFT", 0, -6)
  mid:SetPoint("BOTTOMRIGHT", recent, "TOPRIGHT", 0, 6)
  local worthPanel = S.Panel(mid, { title = "Net worth" })
  worthPanel:SetPoint("TOPLEFT", mid, "TOPLEFT", 0, 0)
  worthPanel:SetPoint("BOTTOMLEFT", mid, "BOTTOMLEFT", 0, 0)
  worthPanel:SetWidth(WORTH_W)
  local rest = CreateFrame("Frame", nil, mid)
  rest:SetPoint("TOPLEFT", worthPanel, "TOPRIGHT", 6, 0)
  rest:SetPoint("BOTTOMRIGHT", mid, "BOTTOMRIGHT", 0, 0)
  local chartPanel = S.Panel(rest, { title = "Profit curve" })
  local movers = S.Panel(rest, { title = "Top movers" })
  S.SplitH(rest, { chartPanel, movers }, { 62, 38 }, 6)

  -- Net worth per character (Wallet.PerChar: the last point of the Market "Net worth" series).
  local wrows, worthData = {}, {}
  local WROWS = 12
  for i = 1, WROWS do
    local r = CreateFrame("Button", nil, worthPanel)
    r:SetHeight(WORTH_ROW_H)
    r:SetPoint("TOPLEFT", worthPanel, "TOPLEFT", 4, -26 - (i - 1) * WORTH_ROW_H)
    r:SetPoint("TOPRIGHT", worthPanel, "TOPRIGHT", -4, -26 - (i - 1) * WORTH_ROW_H)
    r:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
    r:GetHighlightTexture():SetVertexColor(C.hi[1], C.hi[2], C.hi[3], C.hi[4])
    r.val = S.Text(r, S.FONT_SMALL, "RIGHT")
    r.val:SetPoint("RIGHT", r, "RIGHT", -6, 0)
    r.name = S.Text(r, S.FONT_SMALL)
    r.name:SetPoint("LEFT", r, "LEFT", 6, 0)
    r.name:SetPoint("RIGHT", r.val, "LEFT", -6, 0)
    r:SetScript("OnClick", function(self)
      if not self.char then return end
      UI.state.char = self.char
      A.Data.Changed()
      ctx.Go("market", M.WORTH_KEY)
    end)
    r:SetScript("OnEnter", function(self)
      local d = self.d
      if not (d and GameTooltip) then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(d.char, 1, 0.82, 0)
      GameTooltip:AddDoubleLine("Net worth", U.Coins(d.value, true), 0.8, 0.8, 0.8, 1, 1, 1)
      GameTooltip:AddDoubleLine("Gold", U.Coins(d.gold, true), 0.6, 0.6, 0.6, 1, 1, 1)
      GameTooltip:AddDoubleLine("Items and auctions", U.Coins(d.items, true), 0.6, 0.6, 0.6, 1, 1, 1)
      GameTooltip:AddLine("Updated " .. U.Ago(math.max(0, time() - d.t)), 0.7, 0.7, 0.7)
      GameTooltip:AddLine("Click for the Net worth chart", 0.7, 0.7, 0.7)
      GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    wrows[i] = r
  end
  worthPanel.rule = worthPanel:CreateTexture(nil, "ARTWORK")
  worthPanel.rule:SetHeight(1)
  worthPanel.rule:SetPoint("BOTTOMLEFT", worthPanel, "BOTTOMLEFT", 8, 26)
  worthPanel.rule:SetPoint("BOTTOMRIGHT", worthPanel, "BOTTOMRIGHT", -8, 26)
  S.SetColor(worthPanel.rule, C.border)
  worthPanel.totalLabel = S.Text(worthPanel, S.FONT_SMALL, "LEFT", C.muted)
  worthPanel.totalLabel:SetPoint("BOTTOMLEFT", worthPanel, "BOTTOMLEFT", 10, 8)
  worthPanel.total = S.Text(worthPanel, S.FONT_SMALL, "RIGHT")
  worthPanel.total:SetPoint("BOTTOMRIGHT", worthPanel, "BOTTOMRIGHT", -10, 8)
  local worthEmpty = S.Text(worthPanel, S.FONT_DISABLE, "CENTER")
  worthEmpty:SetPoint("CENTER", worthPanel, "CENTER", 0, -8)
  worthEmpty:SetWidth(WORTH_W - 24)
  worthEmpty:SetHeight(32)
  worthEmpty:SetWordWrap(true)
  worthEmpty:SetText("Open your bags to record net worth")

  local function layoutWorth()
    local h = worthPanel:GetHeight() or 0
    local fit = h > 0 and math.max(1, math.floor((h - 62) / WORTH_ROW_H)) or WROWS
    local shown = math.min(#worthData, fit, WROWS)
    for i, r in ipairs(wrows) do
      local d = worthData[i]
      r:SetShown(d ~= nil and i <= shown)
    end
    local hidden = #worthData - shown
    worthPanel.totalLabel:SetText(hidden > 0 and ("TOTAL  +" .. hidden .. " more") or (#worthData > 0 and "TOTAL" or ""))
  end
  worthPanel:SetScript("OnSizeChanged", layoutWorth)

  chartPanel.total = S.Text(chartPanel, S.FONT, "RIGHT")
  chartPanel.total:SetPoint("TOPRIGHT", chartPanel, "TOPRIGHT", -10, -7)
  local chart = A.Chart.Create(chartPanel, { flat = true })
  chart.frame:SetPoint("TOPLEFT", chartPanel, "TOPLEFT", 2, -26)
  chart.frame:SetPoint("BOTTOMRIGHT", chartPanel, "BOTTOMRIGHT", -2, 2)
  page.chart = chart

  movers.sub = S.Text(movers, S.FONT_LABEL, "RIGHT", C.muted)
  movers.sub:SetPoint("TOPRIGHT", movers, "TOPRIGHT", -10, -9)
  local mrows = {}
  for i = 1, MOVER_ROWS do
    local r = CreateFrame("Button", nil, movers)
    r:SetHeight(MOVER_ROW_H)
    r:SetPoint("TOPLEFT", movers, "TOPLEFT", 4, -28 - (i - 1) * MOVER_ROW_H)
    r:SetPoint("TOPRIGHT", movers, "TOPRIGHT", -4, -28 - (i - 1) * MOVER_ROW_H)
    r:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
    r:GetHighlightTexture():SetVertexColor(C.hi[1], C.hi[2], C.hi[3], C.hi[4])
    r.icon = S.Icon(r, 18)
    r.icon:SetPoint("LEFT", r, "LEFT", 6, 0)
    r.pct = S.Text(r, S.FONT, "RIGHT")
    r.pct:SetPoint("RIGHT", r, "RIGHT", -8, 0); r.pct:SetWidth(58)
    r.spark = S.Sparkline(r, 58, 16)
    r.spark:SetPoint("RIGHT", r.pct, "LEFT", -8, 0)
    r.name = S.Text(r, S.FONT)
    r.name:SetPoint("LEFT", r.icon, "RIGHT", 7, 0)
    r.name:SetPoint("RIGHT", r.spark, "LEFT", -8, 0)
    r:SetScript("OnClick", function(self) if self.key then ctx.Go("market", self.key) end end)
    r:SetScript("OnEnter", function(self)
      if not (self.itemID and GameTooltip) then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      if not pcall(GameTooltip.SetItemByID, GameTooltip, self.itemID) then GameTooltip:SetText(self.label or "") end
      GameTooltip:AddLine("Click to open in Market", 0.7, 0.7, 0.7)
      GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    mrows[i] = r
  end
  local moversEmpty = S.Text(movers, S.FONT_DISABLE, "CENTER")
  moversEmpty:SetPoint("CENTER", movers, "CENTER", 0, -8)
  moversEmpty:SetWidth(200)
  moversEmpty:SetText("Not enough price history for your watchlist")

  local moverData = {}
  local function layoutMovers()
    local h = movers:GetHeight() or 0
    local fit = h > 0 and math.floor((h - 32) / MOVER_ROW_H) or MOVER_ROWS
    for i, r in ipairs(mrows) do
      local d = moverData[i]
      r:SetShown(d ~= nil and i <= fit)
    end
  end
  movers:SetScript("OnSizeChanged", layoutMovers)

  function page:Refresh()
    local db, now = A.DB.Get(), time()
    local range, char, extra = UI.Range(), UI.state.char, ctx.Extra()
    local rname = RANGE_NAME[range]
    local T = Q.Totals(db, range, char, now, extra)
    local ch = Q.NetChange(db, range, char, now, extra)
    local L = Q.OpenListings(db, now, char, extra)

    -- KPI tiles
    local sub
    if ch.prev == nil then sub = S.Color("all recorded time", "muted")
    elseif ch.diff == 0 then sub = S.Color("same as the previous period", "muted")
    else
      -- gold difference, not %: a small previous period makes percentages explode
      sub = S.Signed(ch.diff) .. S.Color(" vs " .. ((range == "session" or range == "today" or range == "reset") and "the period before" or ("previous " .. (range == "7d" and "7 days" or rname))), "muted")
    end
    tiles[1]:Set("Net (" .. range .. ")", S.Signed(T.net), sub, T.net >= 0 and "green" or "red")
    tiles[2]:Set("Sold", U.CoinsShort(T.gross),
      string.format("%d units in %d sales", T.soldQty, T.soldCount), "green")
    local unsold = T.expiredQty + T.cancelledQty
    local rate = T.saleRate
    tiles[3]:Set("Sale rate", rate and string.format("%.0f%%", rate * 100) or S.Color("-", "dim"),
      rate and S.Color(string.format("%d sold, %d unsold", T.soldQty, unsold), rate >= 0.5 and "green" or "orange")
        or "no postings yet", rate and (rate >= 0.5 and "green" or rate >= 0.25 and "orange" or "red") or "gold")
    local soon = L.soon > 0 and S.Color(string.format("%d expire within 2h", L.soon), "orange")
      or S.Color("none expire within 2h", "muted")
    tiles[4]:Set("On the AH", U.CoinsShort(L.gold),
      string.format("%d %s, %s", L.count, L.count == 1 and "posting" or "postings", soon), "gold")

    -- Profit curve
    local scoped = Q.Scoped(db, char, now, extra)
    local spec, series = A.Chart.GoldSpec(scoped, M.StartT(range, now), now)
    chart:SetData(spec)
    chartPanel.title:SetText(("PROFIT CURVE  -  " .. rname):upper())
    local cum = series[#series] and series[#series].cum or 0
    chartPanel.total:SetText(#series > 0 and S.Signed(cum) or "")

    -- Net worth per character
    worthData = A.Wallet.PerChar(db, char, now)
    local sum = 0
    for i, r in ipairs(wrows) do
      local d = worthData[i]
      r.d, r.char = d, d and d.char
      if d then
        local names = {}
        for _, w in ipairs(worthData) do names[#names + 1] = w.char end
        r.name:SetText(A.Inventory.ShortName(d.char, names):match("^[^%-]+") or d.char)
        r.val:SetText(U.CoinsShort(d.value))
        local stale = now - d.t > WORTH_STALE
        r:SetAlpha(stale and 0.5 or 1)
      end
    end
    for _, d in ipairs(worthData) do sum = sum + d.value end
    worthEmpty:SetShown(#worthData == 0)
    worthPanel.total:SetText(#worthData > 0 and S.Color(U.CoinsShort(sum), "gold") or "")
    layoutWorth()

    -- Top movers (watchlist, % change over the range)
    local ours = M.OurItems(db, now)
    local entries = {}
    for _, key in ipairs((M.Watchlist(UI.Settings(), db, now))) do
      entries[#entries + 1] = { key = key, item = M.Resolve(key, ours), history = H.History(key) }
    end
    moverData = M.Movers(entries, M.StartT(range, now), MOVER_ROWS)
    movers.sub:SetText("watchlist, " .. (range == "all" and "all time" or range))
    moversEmpty:SetShown(#moverData == 0)
    for i, r in ipairs(mrows) do
      local d = moverData[i]
      if d then
        local item = d.entry.item
        r.key, r.itemID, r.label = d.entry.key, item.itemID, item.displayName
        r.icon:Set(item.itemID or item.link, item.name or item.displayName)
        r.name:SetText(S.ItemName(item.displayName or d.entry.key, item.itemID, item.link))
        r.pct:SetText(S.Color(S.Pct(d.change.pct), d.change.pct >= 0 and "green" or "red"))
        r.spark:SetData(d.values)
      end
    end
    layoutMovers()

    -- Recent activity (newest first, scrollable)
    events = Q.Activity(db, "all", char, now, extra, DESK_EVENTS)
    offset = math.max(0, math.min(offset, #events - RECENT_ROWS))
    recentEmpty:SetShown(#events == 0)
    more:SetShown(#events > 0)
    renderRecent(now)
  end

  function renderRecent(now)
    now = now or time()
    for i, r in ipairs(rrows) do
      local e = events[offset + i]
      r:SetShown(e ~= nil)
      if e then
        r.ago:SetText(U.Ago(now - (e.t or now)))
        r.badge:SetKind(e.kind)
        r.icon:Set(e.itemID or e.link, e.itemName)
        r.name:SetText(S.ItemName(e.itemName, e.itemID, e.link))
        r.qty:SetText("x" .. e.qty)
        r.amount:SetText(e.amount and S.Signed(e.amount) or S.Color("-", "dim"))
      end
    end
    if #events > RECENT_ROWS then
      pos:SetText(string.format("%d-%d of %d", offset + 1, math.min(offset + RECENT_ROWS, #events), #events))
    else
      pos:SetText("")
    end
  end

  function page:Export()
    if not A.DB.ready then return end
    local db, now = A.DB.Get(), time()
    local scoped = Q.Scoped(db, UI.state.char, now, ctx.Extra())
    local lines = {}
    for _, p in ipairs(M.NetSeries(scoped, M.StartT(UI.Range(), now), now, M.Day0())) do
      lines[#lines + 1] = { date("%Y-%m-%d", p.t), p.inn, p.out, p.net, p.cum }
    end
    return Q.CSV({ "Date", "In", "Out", "Net", "Cumulative" }, lines)
  end

  return page
end
