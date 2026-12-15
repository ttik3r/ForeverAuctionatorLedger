-- The Services helper (FAL-284, pages FAL-523; UI/Helpers.lua hosts it in the Services tab and its own window): a row
-- of pages, Overview, one per service the picked character can offer (Services.Pages) and Disenchanting (UI/HelpersDisenchant.lua,
-- shown while its module is on). A page shows the tips other
-- players gave for that service in the range (Services.Summary), and its price list with what to charge
-- (Services.PriceList), which Post to Trade sends as one message per press. Overview sums every service, one row each.
local A = AHLedger
local L = A.L
local UI = A.UI
local S = UI.Skin
local U = A.Util

local ROW_H = 20
local SIDE_W = 720 -- the least width (at the normal text size) for the two halves side by side

-- Per page: the price list's first column, whether it has Mats now, and what its empty list says.
local NAME_TITLE = { enchant = L["Enchant"], conjure = L["Item"], portal = L["Portal"], summon = L["Service"],
  lockpick = L["Lockbox"] }
local HAS_MATS = { enchant = true, portal = true }
local NO_PRICES = {
  enchant = L["No enchants known yet: open your Enchanting window once."],
  conjure = L["Learn a conjure spell to price its food and water."],
  portal = L["Learn a portal spell to price it."],
  summon = L["Learn Ritual of Summoning to price it."],
  lockpick = L["Learn Pick Lock to price lockboxes."],
}

local function money(v) return (v and v > 0) and U.CoinsShort(math.floor(v + 0.5)) or S.Color("-", "dim") end
local function emptyFilters() return { range = true } end

-- The (?) of each page: what counts as that service, then how its price list works.
local COUNTS = {
  enchant = { term = L["Enchant"], text = L["in the trade window"] },
  cast = { term = L["Portal, summon, Pick Lock"], text = L["cast within a minute of the trade"] },
  conjure = { term = L["Conjured food and water"], text = L["handed over in the trade"] },
}
local ROWS = {
  conjure = L["Each conjured food or water you can make."],
  portal = L["Each portal you know."],
  summon = L["Ritual of Summoning, when you know it."],
  lockpick = L["Each lockbox your Lockpicking skill opens."],
}
local function helpSpec(page)
  local Sv = A.Services
  local spec = { title = page == "overview" and L["Services"] or Sv.PageLabel(page),
    intro = L["A tip is the gold a player gave you in a trade tied to a service."] }
  local counts = { L["Trades with your own characters never count."] }
  if page == "overview" then
    counts = { COUNTS.enchant, COUNTS.cast, COUNTS.conjure, counts[1] }
    spec.sections = { { heading = L["What counts as a service"], rows = counts } }
    spec.foot = L["Click a service to open its page."]
    return spec
  end
  table.insert(counts, 1, COUNTS[page] or COUNTS.cast)
  local prices
  if page == "enchant" then
    prices = {
      { formula = L["Charge = mats now + your tip"] },
      { term = L["Mats now"], text = L["at today's prices"] },
      { term = L["Your tip"], text = L["leave it empty to use your average tip for that enchant"] },
    }
  else
    prices = { ROWS[page] }
    if HAS_MATS[page] then
      prices[#prices + 1] = { formula = L["Charge = mats now + your tip"] }
      prices[#prices + 1] = { term = L["Mats now"], text = L["a Rune of Portals at today's price"] }
    else
      prices[#prices + 1] = { formula = L["Charge = your tip"] }
    end
    prices[#prices + 1] = { term = L["Your tip"], text = L["leave it empty to use your average tip for that row"] }
  end
  spec.sections = { { heading = L["What counts as a service"], rows = counts }, { heading = L["Price list"], rows = prices } }
  spec.foot = page == "enchant" and L["Post to Trade sends the ticked enchants: one message per press."]
    or L["Post to Trade sends the ticked rows: one message per press."]
  return spec
end

function UI.CreateServicesHelper(parent)
  local Sv = A.Services
  local f = CreateFrame("Frame", nil, parent)
  -- page: the page shown; want: the page picked here (shown when the picked character offers it, else Overview)
  local obj = { frame = f, pageTabs = {}, prices = {}, pages = { "overview" }, page = "overview" }
  local cfg = UI.Settings()
  if cfg.helpersTab then -- the old Helpers tab's switch: Disenchanting is a page of this row now
    if cfg.helpersTab == "disenchanting" then cfg.servicesPage = "disenchanting" end
    cfg.helpersTab = nil
  end
  obj.want = cfg.servicesPage or "overview"
  obj.helpSpec = helpSpec("overview")
  local gap = 2 * S.Compact("gap")

  -- the row of pages; a dropdown of the pages when the row is too narrow for them all
  local pageBar = CreateFrame("Frame", nil, f)
  pageBar:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  pageBar:SetPoint("RIGHT", f, "RIGHT", 0, 0)
  obj.barInset = 0 -- room the tab keeps at the right of the row for its buttons (SetBarInset)
  pageBar:SetHeight(S.Compact("barH"))
  local function pageLabel(key)
    return key == "overview" and L["Overview"] or key == "disenchanting" and L["Disenchanting"] or Sv.PageLabel(key)
  end
  local function pageTab(key)
    local b = obj.pageTabs[key]
    if b then return b end
    b = S.FitWidth(S.Button(pageBar, pageLabel(key), 80, "compact", function() obj:SetPage(key) end), 80)
    obj.pageTabs[key] = b
    return b
  end
  local pageDrop = S.Dropdown(pageBar, { width = 80, fit = true,
    items = function()
      local out = {}
      for i, key in ipairs(obj.pages) do out[i] = { value = key, text = pageLabel(key) } end
      return out
    end,
    get = function() return obj.page end,
    set = function(key) obj:SetPage(key) end })
  pageDrop.frame:SetPoint("TOPLEFT", pageBar, "TOPLEFT", 0, 0)
  obj.pageDrop = pageDrop
  local function placePages()
    local w = pageBar:GetWidth()
    if not w or w <= 0 then return end
    local need = 0
    for i, key in ipairs(obj.pages) do need = need + pageTab(key):GetWidth() + (i > 1 and 6 or 0) end
    local row = need <= w
    local x = 0
    for _, key in ipairs(obj.pages) do
      local b = pageTab(key)
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", pageBar, "TOPLEFT", x, 0)
      b:SetShown(row)
      x = x + b:GetWidth() + 6
    end
    pageDrop.Update()
    pageDrop.frame:SetShown(not row)
  end
  pageBar:SetScript("OnSizeChanged", placePages)

  -- three tiles in a row, or two and one when a row of three cannot show them whole (a narrow window, large text);
  -- the tiles of a row share its width, so a short last row has no gap. When two rows would leave the lists too little
  -- room (a short window too), Best customer gives its place to them.
  local tileBox = CreateFrame("Frame", nil, f)
  tileBox:SetPoint("TOPLEFT", pageBar, "BOTTOMLEFT", 0, -gap)
  tileBox:SetPoint("RIGHT", f, "RIGHT", 0, 0)
  tileBox:SetHeight(S.KpiHeight("dense"))
  local tiles = {}
  for i = 1, 3 do tiles[i] = S.Kpi(tileBox); tiles[i]:SetStyle("dense") end
  local function placeTiles()
    local w = tileBox:GetWidth()
    if not w or w <= 0 then return end
    local need = 0
    for _, t in ipairs(tiles) do need = math.max(need, t:MinWidth()) end
    local per = (3 * need + 2 * gap <= w) and 3 or 2
    local th = S.KpiHeight("dense")
    local _, size = S.Fonts.base:GetFont()
    size = size or 12
    local scale = size / math.max(1, size - (S.textOffset or 0))
    local room = (f:GetHeight() or 0) - pageBar:GetHeight() - 2 * th - 3 * gap -- for the lists, under two rows
    local count = (per < 3 and room < 160 * scale) and 2 or 3
    for i, t in ipairs(tiles) do
      t:SetShown(i <= count)
      if i <= count then
        local r, c = math.floor((i - 1) / per), (i - 1) % per
        local n = math.min(per, count - r * per) -- tiles in this row
        local tw = math.floor((w - (n - 1) * gap) / n)
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", tileBox, "TOPLEFT", c * (tw + gap), -r * (th + gap))
        t:SetSize(c == n - 1 and w - c * (tw + gap) or tw, th)
      end
    end
    local rows = math.ceil(count / per)
    tileBox:SetHeight(rows * th + (rows - 1) * gap)
  end
  tileBox:SetScript("OnSizeChanged", placeTiles)
  tileBox.Relayout = placeTiles -- tile:Set asks its parent for room for the new text
  obj.tiles = tiles

  -- tips on the left, the page's price list on the right, or one over the other when too narrow for both; Overview
  -- has no price list: its tips take the whole width, and when too short for a feed as well, its Service list alone
  local body = CreateFrame("Frame", nil, f)
  body:SetPoint("TOPLEFT", tileBox, "BOTTOMLEFT", 0, -gap)
  body:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  local left, right = CreateFrame("Frame", nil, body), CreateFrame("Frame", nil, body)
  -- the Disenchanting page: the Disenchanting helper under the row, made the first time the page shows
  local deBox, de
  local function disenchanting()
    if de then return de end
    deBox = CreateFrame("Frame", nil, f)
    deBox:SetPoint("TOPLEFT", pageBar, "BOTTOMLEFT", 0, -gap)
    deBox:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    de = UI.CreateDisenchantingHelper(deBox)
    obj.disenchanting = de
    de.frame:SetAllPoints(deBox)
    deBox:HookScript("OnSizeChanged", function() de:Layout() end)
    de:Layout()
    return de
  end
  local services, feed
  local function placeLists()
    local w, h = body:GetWidth(), body:GetHeight()
    if not w or w <= 0 or not h or h <= 0 then return end
    local _, size = S.Fonts.base:GetFont()
    size = size or 12
    local scale = size / math.max(1, size - (S.textOffset or 0)) -- the lists' columns grow with the text
    left:ClearAllPoints(); right:ClearAllPoints()
    left:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
    right:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)
    local overview = obj.page == "overview"
    -- too narrow for both halves: one over the other, and the Service list gives its room to the feed
    local side = overview or w >= SIDE_W * scale
    if overview then
      left:SetSize(w, h)
    elseif side then
      local lw = math.floor((w - gap) * 0.5)
      left:SetSize(lw, h); right:SetSize(w - lw - gap, h)
    elseif h >= 220 * scale then
      local lh = math.floor((h - gap) * 0.35)
      left:SetSize(w, lh); right:SetSize(w, h - lh - gap)
    else -- too short for a feed as well: the price list alone, the tiles still sum the tips
      right:SetSize(w, h)
    end
    left:SetShown(side or h >= 220 * scale)
    right:SetShown(not overview)
    if services then
      local lone = overview and h < 220 * scale
      services.frame:SetShown(side)
      services.frame:SetHeight(lone and h or math.floor((h - gap) * 0.4))
      feed.frame:SetShown(not lone)
      feed.frame:ClearAllPoints()
      if side then feed.frame:SetPoint("TOPLEFT", services.frame, "BOTTOMLEFT", 0, -gap)
      else feed.frame:SetPoint("TOPLEFT", left, "TOPLEFT", 0, 0) end
      feed.frame:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", 0, 0)
    end
  end
  body:SetScript("OnSizeChanged", placeLists)

  local function sortList(list)
    A.Query.Sort(list.rows or {}, list.sortKey, list.sortAsc)
    list:SetRows(list.rows or {})
  end
  local function opts(id, sortKey, empty, asc)
    local o = { id = id, rowH = ROW_H, sortKey = sortKey, sortAsc = asc or false, emptyText = empty }
    o.onSort = function() sortList(o.list) end
    return o
  end

  -- on Overview a row is a page: a click opens it
  local so = opts("helpers.services.kinds", "tips", L["No tips in this range."])
  so.emptyHint = function() return UI.FilterHint(emptyFilters()) end
  so.emptyAction = UI.ShowAllAction(emptyFilters)
  so.onClick = function(d, button)
    if obj.page == "overview" and button ~= "RightButton" and Sv.PageLabel(d.id) then obj:SetPage(d.id) end
  end
  services = UI.CreateList(left, {
    { key = "label", title = L["Service"], weight = 40, firstAsc = true, text = function(d) return d.label end },
    { key = "times", title = L["Times"], width = 46, align = "RIGHT", text = function(d) return tostring(d.times) end },
    { key = "tips", title = L["Tips earned"], width = 66, align = "RIGHT", text = function(d) return money(d.tips) end },
  }, so)
  so.list = services
  services.frame:SetPoint("TOPLEFT", left, "TOPLEFT", 0, 0)
  services.frame:SetPoint("TOPRIGHT", left, "TOPRIGHT", 0, 0)

  local fo = opts("helpers.services.feed", "t", L["No tips in this range."])
  feed = UI.CreateList(left, {
    { key = "t", title = L["When"], width = 56, drop = 1, text = function(d) return U.Ago(time() - d.t) end },
    { key = "from", title = L["From"], weight = 25, firstAsc = true, text = function(d) return d.from end },
    { key = "what", title = L["For"], weight = 35, firstAsc = true, text = function(d) return d.what end },
    { key = "tip", title = L["Tip"], width = 60, align = "RIGHT", text = function(d) return money(d.tip) end },
  }, fo)
  fo.list = feed

  local function postText() return Sv.PostText(obj.priceRows or {}, Sv.Ticked(), nil, obj.page) end
  local post = S.FitWidth(S.Button(right, L["Post to Trade"], 110, "compact", function()
    Sv.PostToTrade(postText())
  end), 110)
  post:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", 0, 0)
  post:HookScript("OnEnter", function(self)
    local tip = S.Tip(self, "ANCHOR_TOPLEFT")
    if not tip then return end
    tip:Title(L["Post to Trade"])
    local text, why = postText()
    tip:Line(text or why, nil, true)
    tip:Line(L["One message per press."], "dim", true)
    tip:Show()
  end)
  post:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  obj.postButton = post

  -- A page's price list, made the first time the page shows. Lockboxes keep the skill order (row.order).
  local function priceList(page)
    if obj.prices[page] then return obj.prices[page] end
    local lock = page == "lockpick"
    local po = opts(page == "enchant" and "helpers.services.enchants" or "helpers.services." .. page,
      lock and "order" or "name", NO_PRICES[page], true)
    local cols = {
      { key = "post", title = "", width = 30, minWidth = 30, kind = "button", nosort = true,
        label = function(d) return Sv.Ticked()[d.key] and "[x]" or "[ ]" end,
        click = function(d) Sv.SetTicked(d.key, not Sv.Ticked()[d.key]); sortList(obj.prices[page]) end },
      { key = "name", title = NAME_TITLE[page], weight = 40, firstAsc = true, text = function(d) return d.name end },
    }
    if HAS_MATS[page] then
      cols[#cols + 1] = { key = "mats", title = L["Mats now"], width = 66, align = "RIGHT", drop = 1,
        text = function(d) return money(d.mats) end }
    end
    cols[#cols + 1] = { key = "tip", title = L["Your tip"], width = 100, nosort = true, kind = "edit", placeholder = L["gold"],
      value = function(d) return d.tip and U.PlainMoney(d.tip) or "" end,
      commit = function(d, text) Sv.SetTip(d.key, A.Cost.ParseMoney(text)); obj:Refresh() end }
    cols[#cols + 1] = { key = "charge", title = L["Charge"], width = 70, align = "RIGHT", text = function(d) return money(d.charge) end }
    local list = UI.CreateList(right, cols, po)
    po.list = list
    list.frame:SetPoint("TOPLEFT", right, "TOPLEFT", 0, 0)
    list.frame:SetPoint("BOTTOMRIGHT", post, "TOPRIGHT", 0, gap)
    list.frame:SetPoint("LEFT", right, "LEFT", 0, 0)
    obj.prices[page] = list
    return list
  end
  obj.services, obj.feed = services, feed

  -- The tab's buttons share this row: keep w pixels at its right free of the tabs.
  function obj:SetBarInset(w)
    if w == self.barInset then return end
    self.barInset = w
    pageBar:ClearAllPoints()
    pageBar:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    pageBar:SetPoint("RIGHT", f, "RIGHT", -w, 0)
    placePages()
  end

  function obj:Layout()
    placePages()
    placeTiles()
    placeLists()
    if de then de:Layout() end
  end

  -- Picks a page here and keeps it for the next time the helper opens (settings.servicesPage).
  function obj:SetPage(key)
    self.want = key
    UI.Settings().servicesPage = key
    self:Refresh()
    if self.onPage then self.onPage() end
  end

  function obj:Refresh()
    if not A.DB.ready then return end
    local db, now, char = A.DB.Get(), time(), UI.state.char
    self.pages = Sv.Pages(db, char, now)
    if A.Modules.On("disenchant") then self.pages[#self.pages + 1] = "disenchanting" end
    local page = "overview"
    for _, p in ipairs(self.pages) do if p == self.want then page = p end end
    self.page, self.helpSpec, self.action = page, helpSpec(page), nil
    for key, b in pairs(self.pageTabs) do b:Hide(); b:SetSelected(key == page) end
    for _, key in ipairs(self.pages) do pageTab(key):SetSelected(key == page); pageTab(key):Show() end
    placePages()

    local onDE = page == "disenchanting"
    tileBox:SetShown(not onDE); body:SetShown(not onDE)
    if deBox then deBox:SetShown(onDE) end
    if onDE then
      local d = disenchanting()
      deBox:Show()
      self.helpSpec, self.action = d.helpSpec, d.action
      d:Refresh()
      return
    end

    local s = Sv.Summary(db, UI.Range(), char, now, page)
    self.summary = s
    tiles[1]:Set(L["Tips earned"], money(s.tips), L["%d services"]:format(s.services))
    tiles[2]:Set(L["Average tip"], money(s.avg), L["per service"])
    tiles[3]:Set(L["Best customer"], s.best and s.best.name or S.Color("-", "dim"), s.best and U.CoinsShort(s.best.tips) or "")
    local srows, frows = {}, {}
    for key, b in pairs(s.byService) do
      srows[#srows + 1] = { id = key, label = b.label, times = b.times, tips = b.tips, avg = b.tips / b.times }
    end
    for i, e in ipairs(s.feed) do frows[i] = { id = i, t = e.t, from = e.from, what = e["for"], tip = e.tip } end
    services.rows, feed.rows = srows, frows
    sortList(services); sortList(feed)

    for _, list in pairs(self.prices) do list.frame:Hide() end
    self.priceRows, self.priceList = nil, nil
    if page ~= "overview" then
      local list = priceList(page)
      local prows = Sv.PriceList(db, char, A.Crafting.Chains(db), now, page)
      for i, r in ipairs(prows) do r.id, r.order = r.key, i end
      self.priceRows, self.priceList = prows, list
      list.rows = prows
      list.frame:Show()
      sortList(list)
    end
    self.enchants = self.prices.enchant
    placeTiles()
    placeLists()
  end

  obj:Layout()
  return obj
end

UI.Helpers.Register({ key = "services", label = L["Services"],
  make = function(parent) return UI.CreateServicesHelper(parent) end,
  on = function() return true end })
