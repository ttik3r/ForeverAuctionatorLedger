-- Ledger page (the default page): a search box that opens Market, four totals tiles (Today, This week, the
-- range net, On the AH), the profit waterfall line and the most recent events, as many as the page has room for.
-- Numbers come from Ledger/DeskData.lua and Query.Totals; nothing is computed here.
-- See docs/design.md, "UI v2: Trading desk" and docs/plan-modes.md.
local A = AHLedger
local UI = A.UI
local S = UI.Skin
local C = S.C
local Q, M, U = A.Query, A.Market, A.Util
local DD = A.DeskData

-- Row heights are the stock ones; Skin.RowH scales them for compact themes.
local RECENT_MAX, RECENT_ROW_H = 40, 17 -- the newest events shown, as many as there is room for
local WATERFALL_H = 22
local GAP = 6

local RANGE_NAME = { session = "this session", today = "today", ["1d"] = "last 24 hours", ["7d"] = "7 days",
  ["30d"] = "30 days", ["90d"] = "90 days", reset = "since weekly reset", all = "all time" }
UI.RANGE_NAME = RANGE_NAME

function UI.CreateLedgerPage(parent, ctx)
  local page = {}
  local f = CreateFrame("Frame", nil, parent)
  page.frame = f

  -- Search: Enter or [>] opens Market with the query and selects the first match.
  local searchBox = S.SearchBox(f, "Search any item for its price and your history...")
  local goBtn = S.Button(f, ">", 28, nil, function() page:Search() end)
  searchBox.edit:SetScript("OnEnterPressed", function(self) self:ClearFocus(); page:Search() end)
  page.searchBox, page.goButton = searchBox, goBtn
  function page:Search()
    local q = searchBox:GetText()
    searchBox:SetText("")
    ctx.Search(q)
  end

  -- KPI row: Today, This week, the range net, On the AH
  local kpiRow = CreateFrame("Frame", nil, f)
  local tiles = {}
  for i = 1, 4 do tiles[i] = S.Kpi(kpiRow) end
  S.SplitH(kpiRow, tiles, { 1, 1, 1, 1 }, GAP)

  -- Profit waterfall: one line, click opens Stats > Money
  local wf = CreateFrame("Button", nil, f)
  wf.bg = wf:CreateTexture(nil, "BACKGROUND")
  wf.bg:SetAllPoints()
  S.SetColor(wf.bg, C.panel)
  wf.text = S.Text(wf, S.FONT_SMALL, "LEFT")
  wf.text:SetPoint("LEFT", wf, "LEFT", 10, 0)
  wf.text:SetPoint("RIGHT", wf, "RIGHT", -10, 0)
  wf:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
  S.SetColor(wf:GetHighlightTexture(), C.hi)
  wf:SetScript("OnClick", function() ctx.Go("stats", "money") end)
  wf:SetScript("OnEnter", function(self)
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText("Profit waterfall", 1, 0.82, 0)
    GameTooltip:AddLine("Deposits are paid minus refunded, so the line adds up to the net. Click for Stats > Money.", 0.7, 0.7, 0.7, true)
    GameTooltip:Show()
  end)
  wf:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  page.waterfall = wf

  -- Recent activity: the newest events; "All activity >" opens the Activity page
  local recent = S.Panel(f, { title = "Recent activity" })
  page.recent = recent
  local more = CreateFrame("Button", nil, recent)
  more.fs = S.ButtonText(more, S.Fonts.label, "All activity >")
  more:SetSize(more.fs:GetStringWidth() + 8, 16)
  more:SetPoint("TOPRIGHT", recent, "TOPRIGHT", -6, -6)
  more:SetScript("OnClick", function() ctx.Go("activity") end)
  more:SetScript("OnEnter", function(self) self.fs:SetTextColor(1, 1, 1) end)
  more:SetScript("OnLeave", function(self) self.fs:SetTextColor(C.gold[1], C.gold[2], C.gold[3]) end)
  more.fs:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
  page.allActivity = more

  local events, recentFit = {}, 0
  local renderRecent

  -- Rows are built on demand, up to RECENT_MAX, as the page grows.
  local rrows = {}
  page.recentRows = rrows
  local function recentRow(i)
    if rrows[i] then return rrows[i] end
    local r = CreateFrame("Button", nil, recent)
    r:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
    S.SetColor(r:GetHighlightTexture(), C.hi)
    r.ago = S.Text(r, S.FONT_SMALL, "LEFT", C.muted)
    r.ago:SetPoint("LEFT", r, "LEFT", 6, 0); r.ago:SetWidth(54)
    r.badge = S.Badge(r, 62)
    r.badge:SetPoint("LEFT", r, "LEFT", 62, 0)
    r.icon = S.Icon(r, 14)
    r.icon:SetPoint("LEFT", r, "LEFT", 134, 0)
    r.amount = S.Text(r, S.FONT_SMALL, "RIGHT")
    r.amount:SetPoint("RIGHT", r, "RIGHT", -6, 0)
    r.amount:SetWidth(120)
    r.qty = S.Text(r, S.FONT_SMALL, "RIGHT", C.muted)
    r.qty:SetPoint("RIGHT", r.amount, "LEFT", -8, 0); r.qty:SetWidth(40)
    r.name = S.Text(r, S.FONT_SMALL)
    r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
    r.name:SetPoint("RIGHT", r.qty, "LEFT", -8, 0)
    r:SetScript("OnClick", function() ctx.Go("activity") end)
    rrows[i] = r
    return r
  end
  local recentEmpty = S.Text(recent, S.FONT_DISABLE, "CENTER")
  recentEmpty:SetPoint("CENTER", recent, "CENTER", 0, -8)
  recentEmpty:SetText("No activity recorded yet")

  local function place(p, x, y, w, h)
    p:ClearAllPoints()
    p:SetPoint("TOPLEFT", f, "TOPLEFT", x, -y)
    p:SetSize(math.max(1, w), math.max(1, h))
  end
  -- Top to bottom: search, tiles, waterfall, then the recent list down to the bottom edge.
  local function arrange()
    local W, H = f:GetWidth() or 0, f:GetHeight() or 0
    if W <= 0 or H <= 0 or not A.DB.ready then return end
    local kpiH = S.KpiHeight()
    local rh = S.RowH(RECENT_ROW_H, S.Fonts.small)
    local searchH = searchBox:GetHeight() or 24
    place(goBtn, W - goBtn:GetWidth(), 0, goBtn:GetWidth(), searchH)
    place(searchBox, 0, 0, W - goBtn:GetWidth() - GAP, searchH)
    local y = searchH + GAP
    place(kpiRow, 0, y, W, kpiH)
    y = y + kpiH + GAP
    place(wf, 0, y, W, WATERFALL_H)
    y = y + WATERFALL_H + GAP
    local headH, padB = 26, 4
    local recentH = math.max(headH + rh + padB, H - y)
    place(recent, 0, y, W, recentH)
    recentFit = math.max(1, math.min(RECENT_MAX, math.floor((recentH - headH - padB) / rh)))
    for i = 1, recentFit do
      local r = recentRow(i)
      r:SetHeight(rh)
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", recent, "TOPLEFT", 4, -headH - (i - 1) * rh)
      r:SetPoint("TOPRIGHT", recent, "TOPRIGHT", -4, -headH - (i - 1) * rh)
      r.icon:SetSize(math.min(14, rh - 2), math.min(14, rh - 2))
    end
    more.fs:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
    more:SetSize(more.fs:GetStringWidth() + 8, 16)
    renderRecent()
  end
  f:SetScript("OnSizeChanged", arrange)
  S.OnRelayout(arrange)

  function page:Refresh()
    local db, now = A.DB.Get(), time()
    local range, char, extra = UI.Range(), UI.state.char, ctx.Extra()
    local rname = RANGE_NAME[range]
    local TL = DD.Tiles(db, range, char, now, extra)
    local L = Q.OpenListings(db, now, char, extra)

    -- KPI tiles: Today, This week and the range, each with the change against the period before
    local function vsPrev(ch, label)
      if ch.prev == nil then return S.Color("all recorded time", "muted") end
      if ch.diff == 0 then return S.Color("same as " .. label, "muted") end
      return S.Signed(ch.diff) .. (ch.pct and S.Color(" (" .. S.Pct(ch.pct, 0) .. ")", "muted") or "") .. S.Color(" vs " .. label, "muted")
    end
    local function tone(ch) return ch.net >= 0 and "green" or "red" end
    tiles[1]:Set("Today", S.Signed(TL.today.net), vsPrev(TL.today, "yesterday"), tone(TL.today))
    tiles[2]:Set("This week", S.Signed(TL.week.net), vsPrev(TL.week, "prev week"), tone(TL.week))
    tiles[3]:Set("Net (" .. range .. ")", S.Signed(TL.range.net),
      vsPrev(TL.range, (range == "session" or range == "today" or range == "reset") and "before" or ("prev " .. range)), tone(TL.range))
    local soon = L.soon > 0 and S.Color(string.format("%d expire within 2h", L.soon), "orange")
      or S.Color("none expire within 2h", "muted")
    tiles[4]:Set("On the AH", U.CoinsShort(L.gold),
      string.format("%d %s, %s", L.count, L.count == 1 and "posting" or "postings", soon), "gold")

    -- Waterfall for the range
    local W = DD.Waterfall(Q.Totals(db, range, char, now, extra))
    wf.text:SetText(S.Color(rname:gsub("^%l", string.upper) .. ":  ", "muted") .. DD.WaterfallText(W, function(v) return U.CoinsShort(v) end)
      :gsub("Net (.*)$", function(v) return "Net " .. S.Color(v, W.net >= 0 and "green" or "red") end))

    -- Recent activity (newest first): the most the list can hold, so a taller page needs no new query
    events = Q.Activity(db, "all", char, now, extra, RECENT_MAX)
    recentEmpty:SetShown(#events == 0)
    more:SetShown(#events > 0)
    renderRecent(now)
  end

  function renderRecent(now)
    now = now or time()
    for i, r in ipairs(rrows) do
      local e = i <= recentFit and events[i] or nil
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
