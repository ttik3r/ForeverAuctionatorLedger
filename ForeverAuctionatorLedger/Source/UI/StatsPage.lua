-- Stats page: group tabs across the top (Overview, Money, Selling, Items, More, and Trading in Goblinomics
-- mode), the selected group's reports listed down the left (icon, name, headline number), the selected report
-- in depth on the right: Overview (grid), Money (waterfall), Listings, Losses, Records, Characters; the extra
-- ones (incl. Timing) live in StatsExtra.lua. Numbers come from Stats.Compute; headlines and the waterfall from
-- Stats.Headline / Stats.Waterfall. The open group and report are remembered in settings.statsGroup and
-- settings.statsSection. The tabs fold into one menu button when they do not fit the width. "By item" is the
-- wide per-item table: while it is open the report list shrinks to an icon rail so the table gets the room.
local A = AHLedger
local UI = A.UI
local S = UI.Skin
local C = S.C
local U = A.Util
local Q, M = A.Query, A.Market
-- Looked up per call so the module is not captured at load.
local ST = setmetatable({}, { __index = function(_, k) return A.Stats[k] end })

local LEFT_W = 230
local RAIL_W = 58 -- report list width while By item is open
local SPARK_DAYS = 30
local LIST_ROW = 36
local GAP = 6
local PAD = 12
local ROW = 20
local MAX_CHAR_ROWS = 12
local MIN_LIST_ROW = 20
local TAB_H = 26 -- group tab bar (Skin.RowH scales it in a compact theme)
local WHITE = "Interface\\Buttons\\WHITE8X8"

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
    if not w or w <= 0 then w = 200 end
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

-- Sub-heading (accent colour) at y in parent.
local function subheading(parent, text, x, y)
  local fs = S.Text(parent, S.FONT_NORMAL, "LEFT", C.accent)
  fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x or 0, -(y or 0))
  fs:SetText(text)
  return fs
end

-- Label / value rows with separators inside `parent` from y. defs { key, label, indent }.
-- Returns rows by key and the height used.
local function kvRows(parent, defs, y)
  local rows = {}
  for _, d in ipairs(defs) do
    local r = CreateFrame("Frame", nil, parent)
    r:SetHeight(ROW)
    r:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -y)
    r:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, -y)
    separator(r)
    r.label = S.Text(r, S.FONT_SMALL, "LEFT", d.indent and C.dim or C.muted)
    r.label:SetPoint("LEFT", r, "LEFT", 2 + (d.indent or 0), 0)
    r.label:SetText(d.label)
    r.value = S.Text(r, S.FONT_SMALL, "RIGHT")
    r.value:SetPoint("RIGHT", r, "RIGHT", -2, 0)
    rows[d.key] = r
    y = y + ROW
  end
  return rows, y
end

function UI.CreateStatsPage(parent, ctx)
  local page = { sections = {} }
  local f = CreateFrame("Frame", nil, parent)
  page.frame = f

  -- ## Top: group tabs. Buttons grow with their labels (Skin.FitWidth); when they do not fit the width they
  -- fold into one menu button, as the Sniper mode buttons do.
  local tabbar = CreateFrame("Frame", nil, f)
  tabbar:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  tabbar:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
  tabbar:SetHeight(S.RowH(TAB_H))
  page.tabs = {}
  local tabOrder = {}
  for _, g in ipairs(ST.GROUPS) do
    local b = S.FitWidth(S.Button(tabbar, g.label, 70, 24, function() page:SelectGroup(g.key) end), 70)
    b.group = g
    page.tabs[g.key] = b
    tabOrder[#tabOrder + 1] = b
  end
  local function groupShown(g) return not g.pro or A.Mode.Pro() end
  local groupMenu = S.FitWidth(S.Button(tabbar, "Group", 90, 24, function(self)
    UI.OpenMenu(self, function(_, root)
      root:CreateTitle("Stats group")
      for _, g in ipairs(ST.GROUPS) do
        if groupShown(g) then
          root:CreateRadio(g.label, function() return page.group == g.key end, function() page:SelectGroup(g.key) end)
        end
      end
    end)
  end), 90)
  groupMenu:SetPoint("LEFT", tabbar, "LEFT", 0, 0)
  groupMenu:Hide()
  page.groupMenu = groupMenu
  page.group = ST.GroupOf(ST.DEFAULT_SECTION)

  -- ## Left: the open group's reports (tone 2) ---------------------------------
  local left = S.Panel(f, { role = "side" })
  left:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
  left:SetWidth(LEFT_W)
  page.rows = {}
  page.listed = {}

  for _, d in ipairs(ST.SECTIONS) do
    local row = CreateFrame("Button", nil, left)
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
    row.name:SetPoint("RIGHT", row.head, "LEFT", -4, 0)
    row.name:SetText(d.label)
    row:SetScript("OnClick", function() page:Select(d.key) end)
    row:SetScript("OnEnter", function(self)
      if not (page.rail and GameTooltip) then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(d.label)
      local head = self.head:GetText()
      if head and head ~= "" then GameTooltip:AddLine(head, 1, 1, 1) end
      GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    row:Hide()
    page.rows[d.key] = row
    local sep = row:CreateTexture(nil, "BACKGROUND")
    sep:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 6, 0)
    sep:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -6, 0)
    sep:SetHeight(1)
    S.SetColor(sep, C.rowline)
  end

  -- Tab bar: all the tabs in a row, or the one menu button when they do not fit. Also sets the bar's height
  -- (Skin.RowH) and puts the report list below it.
  function page:ArrangeTabs()
    if self.arranging then return end
    self.arranging = true
    local barH = S.RowH(TAB_H)
    if math.abs((tabbar:GetHeight() or 0) - barH) > 0.5 then tabbar:SetHeight(barH) end
    left:ClearAllPoints()
    left:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -(barH + 4))
    left:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
    local W = tabbar:GetWidth() or 0
    if W <= 0 then W = math.huge end -- not laid out yet: the wide layout, fitted again on OnSizeChanged
    local shown, total = {}, 0
    for _, b in ipairs(tabOrder) do
      if groupShown(b.group) then shown[#shown + 1] = b; total = total + b:GetWidth() + 4 end
      b:Hide()
      b:SetHeight(math.min(24, barH))
    end
    local collapsed = total - 4 > W
    local prev
    for _, b in ipairs(shown) do
      b:ClearAllPoints()
      if prev then b:SetPoint("LEFT", prev, "RIGHT", 4, 0) else b:SetPoint("LEFT", tabbar, "LEFT", 0, 0) end
      b:SetShown(not collapsed)
      prev = b
    end
    groupMenu:SetHeight(math.min(24, barH))
    groupMenu:SetShown(collapsed)
    for g, b in pairs(self.tabs) do b:SetSelected(g == self.group) end
    for _, g in ipairs(ST.GROUPS) do if g.key == self.group then groupMenu:SetLabel("Group: " .. g.label) end end
    self.arranging = false
  end
  tabbar:SetScript("OnSizeChanged", function() page:ArrangeTabs() end)

  -- Row height follows the room: the report rows shrink (to MIN_LIST_ROW, then down to the text height + 6 when
  -- the list still overflows) so every report of the group fits.
  local function layoutRows()
    local h = left:GetHeight()
    local n = math.max(1, #page.listed)
    local rh = LIST_ROW
    if h and h > 0 then
      local floor = math.min(S.RowH(MIN_LIST_ROW), math.ceil(select(2, S.Fonts.base:GetFont()) or 12) + 6)
      rh = math.max(floor, math.min(LIST_ROW, math.floor((h - 8) / n)))
    end
    local y = 4
    for _, d in ipairs(page.listed) do
      local row = page.rows[d.key]
      row:SetHeight(rh)
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", left, "TOPLEFT", 3, -y)
      row:SetPoint("TOPRIGHT", left, "TOPRIGHT", -3, -y)
      row.icon:SetSize(math.min(26, rh - 6), math.min(26, rh - 6))
      y = y + rh
    end
  end
  left:SetScript("OnSizeChanged", layoutRows)

  -- List the open group's reports (the pro ones only in Goblinomics mode) and mark its tab.
  function page:ShowGroup()
    for _, row in pairs(self.rows) do row:Hide() end
    self.listed = ST.GroupSections(self.group, A.Mode.Pro())
    for _, d in ipairs(self.listed) do self.rows[d.key]:Show() end
    self:ArrangeTabs()
    layoutRows()
  end
  page:ShowGroup()
  S.OnRelayout(function() page:ArrangeTabs(); layoutRows() end)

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
  end

  -- ## Right: header and the selected report (tone 3) --------------------------
  local right = S.Panel(f, { role = "main" })
  right:SetPoint("TOPLEFT", left, "TOPRIGHT", GAP, 0)
  right:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)

  local title = S.Text(right, S.FONT_TITLE, "LEFT", C.head)
  title:SetPoint("TOPLEFT", right, "TOPLEFT", PAD, -12)
  local sub = S.Text(right, S.FONT, "LEFT", C.muted)
  sub:SetPoint("LEFT", title, "RIGHT", 14, 0)
  sub:SetPoint("RIGHT", right, "RIGHT", -PAD, 0)
  local rule = S.Divider(right, C.accent, 0.55)
  rule:SetPoint("TOPLEFT", right, "TOPLEFT", PAD, -34)
  rule:SetPoint("TOPRIGHT", right, "TOPRIGHT", -PAD, -34)

  local body = CreateFrame("Frame", nil, right)
  body:SetPoint("TOPLEFT", right, "TOPLEFT", PAD, -44)
  body:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -PAD, 10)

  local empty = S.Text(right, S.FONT_DISABLE, "CENTER")
  empty:SetPoint("CENTER", right, "CENTER", 0, 0)
  empty:SetText("Nothing recorded in this range. Try a longer range or clear the filters.")

  local function section(key)
    local s = CreateFrame("Frame", nil, body)
    s:SetAllPoints(body)
    s:Hide()
    page.sections[key] = s
    return s
  end

  -- Extra sections (Overview, Time to sell, Timing, Vs market, Fees, Categories, Characters, Items per day).
  local function openMarketItem(d) ctx.Go("market", d.itemID and tostring(d.itemID) or ("n:" .. (d.itemName or d.name))) end
  UI.BuildStatsExtra(page, ctx, section, { tint = tint, inn = inn, out = out, dash = dash, plural = plural, duration = duration,
    rateColor = rateColor, span = span, separator = separator, subheading = subheading, openMarket = openMarketItem })

  UI.BuildCounterparties(page, ctx, section, { subheading = subheading, plural = plural, openMarket = openMarketItem })
  UI.BuildPhases(page, ctx, section, { subheading = subheading, plural = plural, openMarket = openMarketItem })
  UI.BuildResults(page, ctx, section, { subheading = subheading, plural = plural, openMarket = openMarketItem, kvRows = kvRows })
  UI.BuildCapital(page, ctx, section, { subheading = subheading, plural = plural, openMarket = openMarketItem, kvRows = kvRows })

  -- ## Money: gold by source on top, then the AH waterfall, breakdown and days ----------
  local money = section("money")
  local GROW = 16 -- gold-by-source row
  local WROW = 16 -- waterfall row
  subheading(money, "All gold, by source", 0, 0)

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
  local grows = {}
  for i = 1, NSRC do
    local y = 20 + (i - 1) * GROW
    local r = CreateFrame("Frame", nil, money)
    r:SetHeight(GROW)
    r:SetPoint("TOPLEFT", money, "TOPLEFT", 0, -y)
    r:SetPoint("TOPRIGHT", money, "TOPRIGHT", 0, -y)
    separator(r)
    local last = i == NSRC
    r.label = S.Text(r, S.FONT_SMALL, "LEFT", last and C.text or C.muted)
    r.label:SetPoint("LEFT", r, "LEFT", 2, 0)
    r.label:SetWidth(110)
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
      r.bar:SetPoint("LEFT", r, "LEFT", 122, 0)
      r.bar:SetPoint("RIGHT", r.inn, "LEFT", -14, 0)
    end
    grows[i] = r
  end
  for i, key in ipairs({ "inn", "out", "net" }) do
    local h = S.Text(money, S.FONT_DISABLE_SMALL, "RIGHT")
    h:SetPoint("BOTTOMRIGHT", grows[1][key], "TOPRIGHT", 0, 3)
    h:SetWidth(90)
    h:SetText(({ "In", "Out", "Net" })[i])
  end

  -- Auction house block: waterfall (left) with the day figures, breakdown (right).
  local ay = 20 + NSRC * GROW + 8
  subheading(money, "Auction house: where the gold goes", 0, ay)
  local top = ay + 20
  local mleft = CreateFrame("Frame", nil, money)
  mleft:SetPoint("TOPLEFT", money, "TOPLEFT", 0, -top)
  mleft:SetPoint("TOPRIGHT", money, "TOP", -10, -top)
  mleft:SetHeight(5 * WROW + 3 * ROW + 8)
  local mright = CreateFrame("Frame", nil, money)
  mright:SetPoint("TOPLEFT", money, "TOP", 10, -top)
  mright:SetPoint("TOPRIGHT", money, "TOPRIGHT", 0, -top)
  mright:SetHeight(6 * ROW)
  local wrows = {}
  for i = 1, 5 do
    local r = CreateFrame("Frame", nil, mleft)
    r:SetHeight(WROW)
    r:SetPoint("TOPLEFT", mleft, "TOPLEFT", 0, -((i - 1) * WROW))
    r:SetPoint("TOPRIGHT", mleft, "TOPRIGHT", 0, -((i - 1) * WROW))
    separator(r)
    r.label = S.Text(r, S.FONT_SMALL, "LEFT", C.muted)
    r.label:SetPoint("LEFT", r, "LEFT", 2, 0)
    r.label:SetWidth(118)
    r.value = S.Text(r, S.FONT_SMALL, "RIGHT")
    r.value:SetPoint("RIGHT", r, "RIGHT", -2, 0)
    r.value:SetWidth(80)
    r.bar = span(r, 10)
    r.bar:SetPoint("LEFT", r, "LEFT", 124, 0)
    r.bar:SetPoint("RIGHT", r.value, "LEFT", -8, 0)
    wrows[i] = r
  end
  local mrows = kvRows(mright, { { key = "gross", label = "Gross sales" }, { key = "cut", label = "AH cut paid" },
    { key = "paid", label = "Deposits paid on posts" }, { key = "back", label = "Deposits refunded on sales" },
    { key = "lost", label = "Deposits lost" }, { key = "spent", label = "Purchases spent" } }, 0)
  local drows = kvRows(mleft, { { key = "days", label = "Active days" }, { key = "avg", label = "Average net per active day" },
    { key = "bw", label = "Best / worst day" } }, 5 * WROW + 8)

  function money.Refresh(st)
    local db, range, char, now, extra = A.DB.Get(), UI.Range(), UI.state.char, time(), ctx.Extra()
    local gf = A.StatsMore.GoldFlow(db, range, char, now, extra)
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
      r.value:SetText(s.kind == "total" and S.Signed(s.value) or (s.value >= 0 and inn(s.value) or out(-s.value)))
    end
    mrows.gross.value:SetText(inn(m.gross))
    mrows.cut.value:SetText(out(m.cut))
    mrows.paid.value:SetText(out(m.depositPaid))
    mrows.back.value:SetText(inn(m.depositBack))
    mrows.lost.value:SetText(out(m.depositLost))
    mrows.spent.value:SetText(out(m.spent))
    drows.days.value:SetText(tostring(m.activeDays))
    drows.avg.value:SetText(m.avgNetPerDay and S.Signed(m.avgNetPerDay) or dash())
    drows.bw.value:SetText((m.bestDay and (tint(m.bestDay.date .. "  ", "muted") .. S.Signed(m.bestDay.net)) or dash())
      .. tint("   /   ", "dim") .. (m.worstDay and S.Signed(m.worstDay.net) or dash()))
  end

  -- ## Listings: rate bars plus counts ----------------------------------------------
  local lst = section("listings")
  subheading(lst, "What happens to your listings", 0, 0)
  local RROW = 34
  local rbars = {}
  for i, d in ipairs({ { "sale", "Sale rate", "green" }, { "cancel", "Cancel rate", "orange" },
    { "expiry", "Expiry rate", "grey" } }) do
    local r = CreateFrame("Frame", nil, lst)
    r:SetHeight(RROW)
    r:SetPoint("TOPLEFT", lst, "TOPLEFT", 0, -(24 + (i - 1) * RROW))
    r:SetPoint("TOPRIGHT", lst, "TOPRIGHT", 0, -(24 + (i - 1) * RROW))
    separator(r)
    r.label = S.Text(r, S.FONT, "LEFT", C.muted)
    r.label:SetPoint("LEFT", r, "LEFT", 2, 0)
    r.label:SetWidth(120)
    r.label:SetText(d[2])
    r.value = S.Text(r, S.FONT_TITLE, "RIGHT")
    r.value:SetPoint("RIGHT", r, "RIGHT", -2, 0)
    r.value:SetWidth(70)
    r.bar = span(r, 14)
    r.bar:SetPoint("LEFT", r, "LEFT", 130, 0)
    r.bar:SetPoint("RIGHT", r.value, "LEFT", -12, 0)
    r.color = d[3]
    rbars[d[1]] = r
  end
  local ly = 24 + 3 * RROW + 20
  local lleft = CreateFrame("Frame", nil, lst)
  lleft:SetPoint("TOPLEFT", lst, "TOPLEFT", 0, -ly)
  lleft:SetPoint("TOPRIGHT", lst, "TOP", -10, -ly)
  lleft:SetHeight(160)
  local lright = CreateFrame("Frame", nil, lst)
  lright:SetPoint("TOPLEFT", lst, "TOP", 10, -ly)
  lright:SetPoint("TOPRIGHT", lst, "TOPRIGHT", 0, -ly)
  lright:SetHeight(160)
  subheading(lleft, "Counts", 0, 0)
  subheading(lright, "Timing and price", 0, 0)
  local lrows = kvRows(lleft, { { key = "posts", label = "Postings made" }, { key = "units", label = "Units posted" },
    { key = "sold", label = "Sold" }, { key = "expired", label = "Expired" }, { key = "cancelled", label = "Cancelled" } }, 24)
  local trows = kvRows(lright, { { key = "ttl", label = "Average time to sell" }, { key = "timed", label = "Sales with a known post time" },
    { key = "chg", label = "Median sale price vs listing" }, { key = "priced", label = "Sales compared" } }, 24)

  function lst.Refresh(st)
    local L = st.listings
    local rates = { sale = L.saleRate, cancel = L.cancelRate, expiry = L.expiryRate }
    for k, r in pairs(rbars) do
      local v = rates[k]
      r.bar:Set(0, v or 0, k == "sale" and rateColor(v) or r.color)
      r.value:SetText(v and string.format("%.0f%%", v * 100) or dash())
    end
    lrows.posts.value:SetText(tostring(L.posts))
    lrows.units.value:SetText(tostring(L.postUnits))
    lrows.sold.value:SetText(tint(plural(L.soldCount, "sale", "sales"), "green") .. tint("  " .. plural(L.soldQty, "unit", "units"), "muted"))
    lrows.expired.value:SetText(plural(L.expiredCount, "listing", "listings") .. tint("  " .. plural(L.expiredQty, "unit", "units"), "muted"))
    lrows.cancelled.value:SetText(plural(L.cancelledCount, "listing", "listings") .. tint("  " .. plural(L.cancelledQty, "unit", "units"), "muted"))
    trows.ttl.value:SetText(duration(L.avgTimeToSell))
    trows.timed.value:SetText(tostring(L.timedSales or 0))
    trows.chg.value:SetText(L.medianPriceChange and S.Pct(L.medianPriceChange * 100, 1) or dash())
    trows.priced.value:SetText(tostring(L.pricedSales or 0))
  end

  -- ## Losses: two ranked tables -----------------------------------------------------
  local loss = section("losses")
  local LROW = 36
  local function lossColumn(titleText, right)
    local col = CreateFrame("Frame", nil, loss)
    if right then
      col:SetPoint("TOPLEFT", loss, "TOP", 10, 0)
      col:SetPoint("TOPRIGHT", loss, "TOPRIGHT", 0, 0)
    else
      col:SetPoint("TOPLEFT", loss, "TOPLEFT", 0, 0)
      col:SetPoint("TOPRIGHT", loss, "TOP", -10, 0)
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
      r.value:SetWidth(96)
      r.name = S.Text(r, S.FONT_SMALL)
      r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 8, -1)
      r.name:SetPoint("RIGHT", r.value, "LEFT", -6, 0)
      r.bar = span(r, 5)
      r.bar:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 8, 1)
      r.bar:SetPoint("RIGHT", r, "RIGHT", -2, 0)
      col.rows[i] = r
    end
    col.none = S.Text(col, S.FONT_DISABLE_SMALL, "LEFT")
    col.none:SetPoint("TOPLEFT", col, "TOPLEFT", 0, -28)
    col.none:SetText("None")
    return col
  end
  local depCol = lossColumn("Most deposits lost", false)
  local canCol = lossColumn("Most cancelled", true)
  local lossSum = S.Text(loss, S.FONT, "LEFT", C.muted)
  lossSum:SetPoint("TOPLEFT", loss, "TOPLEFT", 2, -(24 + 5 * LROW + 20))
  lossSum:SetPoint("RIGHT", loss, "RIGHT", 0, 0)

  local function fillLoss(col, data, key, text, color)
    col.none:SetShown(#data == 0)
    local maxV = 0
    for _, d in ipairs(data) do maxV = math.max(maxV, d[key]) end
    for i, r in ipairs(col.rows) do
      local d = data[i]
      r:SetShown(d ~= nil)
      if d then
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
      return tint(d.cancels .. "x", "orange") .. tint("  " .. plural(d.cancelQty, "unit", "units"), "muted")
    end, "orange")
    lossSum:SetText("Deposits lost in total " .. out(m.depositLost) .. "  (expiries " .. out(m.depositLostExpired)
      .. ", cancels " .. out(m.depositLostCancelled) .. ")   " .. plural(L.expiredCount, "expiry", "expiries") .. ", "
      .. plural(L.cancelledCount, "cancel", "cancels"))
  end

  -- ## Records: cards ------------------------------------------------------------------
  local rec = section("records")
  local CARD = 40
  local icons = "Interface\\Icons\\"
  local rdefs = { { "big", "Biggest single sale", true }, { "sold", "Most sold item", true },
    { "profit", "Most profitable item", true }, { "busy", "Most active day", false, icons .. "INV_Misc_Book_09" },
    { "streak", "Longest sale streak", false, icons .. "Spell_Nature_Lightning" },
    { "items", "Distinct items traded", false, icons .. "INV_Misc_Bag_08" },
    { "chars", "Characters active", false, icons .. "INV_Misc_GroupNeedMore" } }
  local rrows = {}
  for i, d in ipairs(rdefs) do
    local r = CreateFrame("Frame", nil, rec)
    r:SetHeight(CARD)
    r:SetPoint("TOPLEFT", rec, "TOPLEFT", 0, -((i - 1) * CARD))
    r:SetPoint("TOPRIGHT", rec, "TOPRIGHT", 0, -((i - 1) * CARD))
    separator(r)
    r.icon = S.Icon(r, 30)
    r.icon:SetPoint("LEFT", r, "LEFT", 2, 0)
    r.fallback = d[4]
    r.value = S.Text(r, S.FONT_NORMAL, "RIGHT")
    r.value:SetPoint("RIGHT", r, "RIGHT", -4, 0)
    r.label = S.Text(r, S.FONT_LABEL, "LEFT", C.accent)
    r.label:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 10, -2)
    r.label:SetText(d[2])
    r.name = S.Text(r, S.FONT)
    r.name:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 10, 1)
    r.name:SetPoint("RIGHT", r.value, "LEFT", -10, 0)
    rrows[d[1]] = r
  end
  local function setRecord(r, item, name, value)
    if item then r.icon:Set(item.itemID or item.link, item.name) else r.icon:SetPath(r.fallback) end
    r.name:SetText(name or dash())
    r.value:SetText(value or "")
  end

  function rec.Refresh(st)
    local R = st.records
    local big = R.biggestSale
    setRecord(rrows.big, big, big and S.ItemName(big.name, big.itemID, big.link),
      big and (tint(big.date .. "  ", "muted") .. inn(big.gross)))
    local ms, mp = R.mostSold, R.mostProfitable
    setRecord(rrows.sold, ms, ms and S.ItemName(ms.name, ms.itemID, ms.link), ms and plural(ms.qty, "unit", "units"))
    setRecord(rrows.profit, mp, mp and S.ItemName(mp.name, mp.itemID, mp.link), mp and S.Signed(mp.net))
    setRecord(rrows.busy, nil, R.busiestDay and R.busiestDay.date, R.busiestDay and plural(R.busiestDay.events, "event", "events"))
    setRecord(rrows.streak, nil, R.streak > 0 and plural(R.streak, "day", "days") or nil,
      R.streakEnd and tint("ending " .. R.streakEnd, "muted"))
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
    s.none:SetText("No sales in this range")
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
        slot.count:SetText(n <= 10 and b.count > 0 and plural(b.count, "sale", "sales") or "")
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
  local hr = chartSection(salesBox, "Gold sold by hour of day", 24, function(i) return (i - 1) % 3 == 0 end)
  hr:SetPoint("TOPLEFT", salesBox, "TOPLEFT", 0, 0)
  hr:SetPoint("BOTTOMRIGHT", salesBox, "RIGHT", 0, 4)
  local wk = chartSection(salesBox, "Gold sold by weekday", 7, function() return true end)
  wk:SetPoint("TOPLEFT", salesBox, "LEFT", 0, -4)
  wk:SetPoint("BOTTOMRIGHT", salesBox, "BOTTOMRIGHT", 0, 0)
  function page.sections.timing.RefreshSales(st)
    wk.Fill(st.weekday, "bar = gold sold, text = sales")
    local p = ST.PeakIndex(st.hour)
    hr.Fill(st.hour, p and string.format("peak %02d:00, %s", tonumber(st.hour[p].label), plural(st.hour[p].count, "sale", "sales"))
      or "bar = gold sold")
  end

  -- ## Tags: totals per tag ---------------------------------------------------------------
  local tgs = section("tags")
  local TROW = 26
  local function tcol(text, right, w, justify)
    local l = S.Label(tgs, text, C.muted)
    l:SetJustifyH(justify or "RIGHT")
    l:SetPoint("TOPRIGHT", tgs, "TOPRIGHT", -right, -2)
    l:SetWidth(w)
  end
  S.Label(tgs, "Tag", C.muted):SetPoint("TOPLEFT", tgs, "TOPLEFT", 2, -2)
  tcol("Sale rate", 0, 60)
  tcol("Profit", 64, 96)
  tcol("Net", 164, 96)
  tcol("Gross sales", 264, 96)
  tcol("Items", 364, 44)
  local trow = {}
  for i = 1, MAX_CHAR_ROWS do
    local r = CreateFrame("Frame", nil, tgs)
    r:SetHeight(TROW)
    r:SetPoint("TOPLEFT", tgs, "TOPLEFT", 0, -(20 + (i - 1) * TROW))
    r:SetPoint("TOPRIGHT", tgs, "TOPRIGHT", 0, -(20 + (i - 1) * TROW))
    separator(r)
    r.rate = S.Text(r, S.FONT_SMALL, "RIGHT"); r.rate:SetPoint("RIGHT", r, "RIGHT", -2, 0); r.rate:SetWidth(56)
    r.profit = S.Text(r, S.FONT_SMALL, "RIGHT"); r.profit:SetPoint("RIGHT", r, "RIGHT", -64, 0); r.profit:SetWidth(96)
    r.net = S.Text(r, S.FONT_SMALL, "RIGHT"); r.net:SetPoint("RIGHT", r, "RIGHT", -164, 0); r.net:SetWidth(96)
    r.gross = S.Text(r, S.FONT_SMALL, "RIGHT"); r.gross:SetPoint("RIGHT", r, "RIGHT", -264, 0); r.gross:SetWidth(96)
    r.items = S.Text(r, S.FONT_SMALL, "RIGHT", C.muted); r.items:SetPoint("RIGHT", r, "RIGHT", -364, 0); r.items:SetWidth(44)
    r.name = S.Text(r, S.FONT_SMALL)
    r.name:SetPoint("LEFT", r, "LEFT", 2, 0)
    r.name:SetPoint("RIGHT", r.items, "LEFT", -8, 0)
    trow[i] = r
  end
  local tagNone = S.Text(tgs, S.FONT_DISABLE, "LEFT")
  tagNone:SetPoint("TOPLEFT", tgs, "TOPLEFT", 2, -26)
  tagNone:SetWidth(460)
  tagNone:SetWordWrap(true)
  tagNone:SetText("No tags yet. Right-click an item in By item to tag it, or create tags in Settings.")
  local tagNote = S.Text(tgs, S.FONT_DISABLE_SMALL, "LEFT")
  tagNote:SetWidth(460)
  tagNote:SetWordWrap(true)

  function tgs.Refresh(st)
    local n = math.min(#st.tags, MAX_CHAR_ROWS)
    tagNone:SetShown(#st.tags == 0)
    for i, row in ipairs(trow) do
      local d = st.tags[i]
      row:SetShown(i <= n)
      if d then
        row.name:SetText(d.name)
        row.items:SetText(tostring(d.items))
        row.gross:SetText(inn(d.gross))
        row.net:SetText(S.Signed(d.net))
        row.profit:SetText(d.profitItems > 0 and S.Signed(d.profit) or dash())
        row.rate:SetText(d.saleRate and string.format("%.0f%%", d.saleRate * 100) or dash())
      end
    end
    tagNote:ClearAllPoints()
    tagNote:SetPoint("TOPLEFT", tgs, "TOPLEFT", 2, -(20 + n * TROW + 8))
    tagNote:SetText(#st.tags > 0 and "Profit counts the items of the tag whose cost is known." or "")
  end

  -- ## By item: the per-item table (sorting, search, CSV, cost and tags menu) ---------------------
  local its = section("items")
  its.search = ""
  its.sparks = {}
  local ibar = CreateFrame("Frame", nil, its)
  ibar:SetPoint("TOPLEFT", its, "TOPLEFT", 0, 0)
  ibar:SetPoint("TOPRIGHT", its, "TOPRIGHT", 0, 0)
  ibar:SetHeight(24)
  local isearch = S.SearchBox(ibar, "Search items", function(t)
    if t ~= its.search then its.search = t; page:Select("items") end
  end)
  isearch:SetPoint("LEFT", ibar, "LEFT", 0, 0)
  isearch:SetWidth(220)
  page.searchBox = isearch
  local icount = S.Text(ibar, S.FONT, "RIGHT", C.muted)
  icount:SetPoint("RIGHT", ibar, "RIGHT", -2, 0)

  local function price(r) return r and r > 0 and U.CoinsShort(r) or dash() end
  local function cost(r)
    if not r.avgCost then return dash() end
    local t = U.CoinsShort(r.avgCost)
    return r.costSource == "purchases" and t or tint(t .. "*", "gold")
  end
  local function profit(r) return r.profit and S.Signed(r.profit) or dash() end
  local function profitPct(r)
    if not r.profitPct then return dash() end
    return tint(string.format("%+.0f%%", r.profitPct), r.profit >= 0 and "green" or "red")
  end
  local icols = {
    { key = "itemName", title = "Item", weight = 30, firstAsc = true, kind = "item" },
    { key = "spark", title = "30d price", width = 64, nosort = true, kind = "spark",
      values = function(r) return its.SparkValues(r) end },
    { key = "soldQty", title = "Sold", width = 40, align = "RIGHT", text = function(r) return tostring(r.soldQty) end },
    { key = "perDay", title = "/day", width = 40, align = "RIGHT",
      text = function(r) return r.perDay and string.format(r.perDay < 10 and "%.1f" or "%.0f", r.perDay) or dash() end },
    { key = "avgPrice", title = "Avg sell", width = 56, align = "RIGHT", text = function(r) return price(r.avgPrice) end },
    { key = "avgCost", title = "Avg cost", width = 62, align = "RIGHT", text = cost },
    { key = "sellChance", title = "Sell chance", width = 76, kind = "bar", value = function(r) return r.sellChance end },
    { key = "sellThrough", title = "Sell-thru", width = 50, align = "RIGHT", text = function(r)
        if not r.sellThrough then return dash() end
        local t = string.format("%.0f%%", r.sellThrough * 100)
        return r.stop and tint(t .. " !", "red") or t
      end },
    { key = "lostDepositRate", title = "Dep. lost", width = 44, align = "RIGHT",
      text = function(r) return r.lostDepositRate and string.format("%.0f%%", r.lostDepositRate * 100) or dash() end },
    { key = "depositLost", title = "Deposits lost", width = 64, align = "RIGHT",
      text = function(r) return r.depositLost > 0 and tint(U.CoinsShort(r.depositLost), "red") or tint("0", "dim") end },
    { key = "net", title = "Net", width = 68, align = "RIGHT", text = function(r) return S.Signed(r.net) end },
    { key = "profit", title = "Profit", width = 70, align = "RIGHT", text = profit },
    { key = "profitPct", title = "Profit %", width = 48, align = "RIGHT", text = profitPct },
  }
  local function openMarket(d) ctx.Go("market", d.itemID and tostring(d.itemID) or ("n:" .. d.itemName)) end
  local ilist = UI.CreateList(its, icols, { sortKey = "net", sortAsc = false, onSort = function() page:Select("items") end,
    onItemOpen = openMarket,
    onClick = function(d, button)
      if button == "RightButton" then return page:OpenItemMenu(d) end
      openMarket(d)
    end,
    onTooltip = function(d, tip)
      if d.avgCost then
        tip:AddLine(" ")
        tip:AddLine("Cost basis " .. U.CoinsShort(d.avgCost) .. " (" .. A.Cost.SOURCE_LABEL[d.costSource] .. ")", 1, 1, 1)
      end
      if d.sellChance then
        tip:AddLine(" ")
        local badge = A.Rate.Badge(d.exposure)
        tip:AddLine(string.format("Sell chance %.0f%% within %d day (%.2f units/unit-day)%s", d.sellChance * 100,
          A.Rate.HORIZON_DAYS, d.exposure.lambda, badge and (", " .. badge) or ""), 1, 1, 1, true)
      end
      if d.stop then tip:AddLine("Stop posting: " .. d.stop, 1, 0.3, 0.3, true) end
      local h = A.ItemStats.Hint(A.DB.Get(), { itemID = d.itemID, name = d.itemName }, time())
      local text = A.Tooltip.HintText(h)
      if text then tip:AddLine(" "); tip:AddLine(text, 1, 1, 1, true) end
      local tags = A.Tags.TagsOf(A.DB.Get(), { itemID = d.itemID, itemName = d.itemName, link = d.link })
      if #tags > 0 then tip:AddLine("Tags: " .. table.concat(tags, ", "), 0.7, 0.85, 1) end
      tip:AddLine("Right-click: cost and tags", 0.6, 0.6, 0.6)
    end,
    emptyText = "No items traded in this range" })
  ilist.frame:SetPoint("TOPLEFT", ibar, "BOTTOMLEFT", 0, -6)
  ilist.frame:SetPoint("BOTTOMRIGHT", its, "BOTTOMRIGHT", 0, 0)
  page.itemList = ilist

  -- Last 30 days of Auctionator lows for the sparkline, cached until the next refresh.
  function its.SparkValues(r)
    if not r.itemID then return nil end
    local key = tostring(r.itemID)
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
      root:CreateButton("Set cost per unit...", function()
        if StaticPopup_Show then StaticPopup_Show("AHLEDGER_SET_COST", d.itemName, nil, { itemID = d.itemID, name = d.itemName }) end
      end)
      root:CreateDivider()
      root:CreateTitle("Tags")
      local db = A.DB.Get()
      local item = { itemID = d.itemID, itemName = d.itemName, link = d.link }
      for _, tag in ipairs(A.Tags.List(db)) do
        root:CreateCheckbox(tag, function() return A.Tags.Has(db, tag, item) end, function()
          A.Tags.Set(db, tag, item, not A.Tags.Has(db, tag, item))
          A.Data.Changed()
        end)
      end
      root:CreateButton("New tag...", function()
        if StaticPopup_Show then StaticPopup_Show("AHLEDGER_NEW_TAG", nil, nil, item) end
      end)
    end)
  end

  function page:ItemRows()
    local db, now = A.DB.Get(), time()
    local extra = ctx.Extra()
    extra.search = its.search
    local rows = Q.Items(db, UI.Range(), UI.state.char, now, extra, ilist.sortKey, ilist.sortAsc)
    local nameToID = {}
    for _, it in ipairs(select(2, M.OurItems(db, now))) do
      if it.itemID and it.name then nameToID[it.name] = it.itemID end
    end
    for _, r in ipairs(rows) do r.itemID = r.itemID or nameToID[r.itemName] end
    return rows
  end

  function its.Refresh()
    its.sparks = {}
    local rows = page:ItemRows()
    ilist:SetRows(rows)
    its.count = #rows
    icount:SetText(#rows .. (#rows == 1 and " item" or " items"))
  end

  -- ## Selection and refresh -----------------------------------------------------------
  local function detailText(key, st)
    local m, L, R = st.money, st.listings, st.records
    if key == "money" then return plural(m.activeDays, "active day", "active days")
    elseif key == "listings" then return plural(L.posts, "posting", "postings") .. ", " .. plural(L.soldCount, "sale", "sales")
    elseif key == "losses" then return plural(L.expiredCount + L.cancelledCount, "failed listing", "failed listings")
    elseif key == "records" then return plural(R.distinctItems, "item", "items") .. " traded"
    elseif key == "chars" then return plural(#st.chars, "character", "characters")
    elseif key == "tags" then return plural(#st.tags, "tag", "tags")
    elseif key == "items" then return plural(R.distinctItems, "item", "items") .. " traded" end
    return page:ExtraDetail(key, st) or ""
  end

  local function showHeader()
    local st = page.stats
    local key = page.section
    local label = key
    for _, d in ipairs(ST.SECTIONS) do if d.key == key then label = d.label end end
    title:SetText(label)
    if not st then sub:SetText(""); return end
    local rname = UI.RANGE_NAME and UI.RANGE_NAME[UI.Range()] or UI.Range()
    local scope = UI.state.char or "all characters"
    sub:SetText(tint(rname, "accent") .. "  " .. tint(scope, "muted") .. "  " .. tint(detailText(key, st), "green"))
  end

  -- A report is reachable when the mode shows its group's list (Trading reports are Goblinomics only).
  local function reachable(key)
    for _, d in ipairs(ST.GroupSections(ST.GroupOf(key), A.Mode.Pro())) do if d.key == key then return true end end
  end

  function page:Select(key)
    key = ST.SectionKey(key)
    if not reachable(key) then key = ST.DEFAULT_SECTION end
    self.section = key
    self.group = ST.GroupOf(key)
    local settings = UI.Settings()
    settings.statsSection, settings.statsGroup = key, self.group
    self:SetRail(key == "items")
    self:ShowGroup()
    for k, row in pairs(self.rows) do
      local on = k == key
      row.sel:SetShown(on)
      row.selBar:SetShown(on)
      local c = on and C.gold or C.text
      row.name:SetTextColor(c[1], c[2], c[3])
    end
    local st = self.stats
    -- markers, raid prep, Blackwater run on prices, not the records in range; Results also shows aging stock,
    -- Capital the stock held now
    local always = key == "phases" or key == "blackwater" or key == "crafts" or key == "results" or key == "capital"
    for k, s in pairs(self.sections) do s:SetShown(k == key and (always or not (st and st.empty))) end
    empty:SetShown(st and st.empty and not always or false)
    showHeader()
    if st and (always or not st.empty) and self.sections[key].Refresh then self.sections[key].Refresh(st) end
  end

  -- A group tab: opens the group's first report.
  function page:SelectGroup(group)
    local first = ST.GroupSections(group, A.Mode.Pro())[1]
    if first and group ~= self.group then self:Select(first.key) end
  end

  -- Mode switch: re-list the tabs; an open Trading report falls back to Overview.
  A.Mode.Subscribe(function()
    if not page.section then page:ArrangeTabs()
    elseif reachable(page.section) then page:ShowGroup()
    else page:Select(ST.DEFAULT_SECTION) end
  end)

  function page:Compute()
    return ST.Compute(A.DB.Get(), UI.Range(), UI.state.char, time(), ctx.Extra())
  end

  function page:Refresh()
    if not A.DB.ready then return end
    local st = self:Compute()
    self.stats = st
    self.cache = {}
    self.overview = nil
    if not st.empty then
      local db, range, char, now, extra = A.DB.Get(), UI.Range(), UI.state.char, time(), ctx.Extra()
      self.overview = A.StatsMore.Overview(db, range, char, now, extra, st)
      self.cache.Overview = self.overview
    end
    for _, d in ipairs(ST.SECTIONS) do
      local text, color = ST.Headline(d.key, st)
      local xt, xc = self:ExtraHead(d.key)
      if xt then text, color = xt, xc end
      if st.empty and d.key ~= "blackwater" and d.key ~= "crafts" and d.key ~= "results" and d.key ~= "capital" then text, color = "-", "dim" end
      self.rows[d.key].head:SetText(tint(text, color))
    end
    local settings = UI.Settings()
    local key = page.section or settings.statsSection
    if not key and settings.statsGroup then
      local first = ST.GroupSections(settings.statsGroup, A.Mode.Pro())[1]
      key = first and first.key
    end
    self:Select(key)
  end

  function page:Export()
    if not A.DB.ready then return end
    if self.section == "items" then return ST.ItemsCSV(self:ItemRows()) end
    return ST.CSV(self:Compute())
  end

  return page
end
