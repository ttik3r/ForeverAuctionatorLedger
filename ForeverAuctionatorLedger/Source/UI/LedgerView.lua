-- The shell of the standalone window, in two layouts. Ledger mode: a top nav bar (Ledger, Activity, Market, Bags,
-- Stats), the global range buttons, a Filters menu and a settings cog, with the current page below. Goblinomics mode
-- (A.Mode): the nav is one row of trading destinations (view.tradeTabs: Home, Market, Activity, Sniper, Restock, Crafts,
-- Disenchant, Vendor, Bags, Stats), with the range buttons and Filters only where the destination uses them. Switching
-- the mode on lands on Home; switching it off returns to the ledger page that was open. The Ledger page has no tab in
-- Goblinomics (Home folds its tiles in); it stays reachable through links and slash commands. Activity, Stats and Bags
-- are tabs in both modes: Bags is one page (UI/BagsColumns.lua) that both navs open, so its state is the same in either.
-- The Goblinomics switch sits at the right of the nav, or wherever opts.placeMode puts it (the window docks it as its
-- logo, and with opts.placeGear the settings cog in its title bar, in both modes).
local A = AHLedger
local UI = A.UI
local S = UI.Skin
local C = S.C
local Q = A.Query

local ADDON_TITLE = "Forever Auctionator Ledger"

-- pro: only in Goblinomics mode (A.Mode). name: what settings.defaultTab and the slash commands call the page.
-- PAGE_ALIAS: other names that open a page (/ahl desk and /ahl sniper are the old names of the Ledger and
-- Goldmaking pages).
local PAGES = {
  { key = "ledger", name = "ledger", label = "Ledger", make = "CreateLedgerPage" },
  { key = "activity", name = "activity", label = "Activity", make = "CreateActivityPage" },
  { key = "market", name = "market", label = "Market", make = "CreateMarketView" },
  { key = "bags", name = "bags", label = "Bags", make = "CreateBagsPage" },
  { key = "goldmaking", name = "goldmaking", label = "Goldmaking", make = "CreateSniperPage", pro = true },
  { key = "stats", name = "stats", label = "Stats", make = "CreateStatsPage" },
}
UI.PAGES = PAGES
UI.PAGE_ALIAS = { desk = "ledger", sniper = "goldmaking" }
-- The page key behind a saved, typed or internal page name.
function UI.PageKey(name) return UI.PAGE_ALIAS[name] or name end
-- Can the page be opened in the current mode and with its module on (A.Modules)? The ledger pages always can (in
-- Goblinomics through links and slash commands, without their tabs).
function UI.PageShown(key)
  key = UI.PageKey(key)
  for _, p in ipairs(PAGES) do
    if p.key == key then return (not p.pro or A.Mode.Pro()) and A.Modules.PageOn(key) end
  end
  return key == "settings"
end
-- Not a nav tab: opened by the cog button (UI.ToggleSettings).
local SETTINGS = { key = "settings", label = "Settings", make = "CreateSettingsPage" }

-- Goblinomics' trading row, in order: Home, Market, Activity, then the other Goldmaking tools, then Bags and Stats
-- (UI.GOLD_MODES: key, label). key is what view.tradeTabs is keyed by (the tool's mode key, or the page name for Market,
-- Activity, Bags and Stats); page is the nav page it opens; mod is the module that must be on (A.Modules) for the tab to
-- show. The Ledger page has no tab here: Home carries its tiles.
local function tradeDestinations()
  local list = {}
  for _, m in ipairs(UI.GOLD_MODES or {}) do
    list[#list + 1] = { key = m[1], label = m[2], page = "goldmaking", mode = m[1], mod = A.Modules.ForTool(m[1]) }
    if m[1] == "plan" then
      list[#list + 1] = { key = "market", label = "Market", page = "market", mod = A.Modules.ForPage("market") }
      list[#list + 1] = { key = "activity", label = "Activity", page = "activity" }
    end
  end
  list[#list + 1] = { key = "bags", label = "Bags", page = "bags", mod = A.Modules.ForPage("bags") }
  list[#list + 1] = { key = "stats", label = "Stats", page = "stats", mod = A.Modules.ForPage("stats") }
  return list
end
-- Which of the nav's global controls a trading destination uses (Ledger mode always shows both).
local USES_RANGE = { plan = true, restock = true, market = true, activity = true, stats = true }
local USES_FILTERS = { plan = true, restock = true, crafts = true, market = true, activity = true, stats = true }

-- opts.onTitle(text): called with the title for the current page. opts.placeMode(check): takes the Goblinomics
-- switch out of the nav and places it (re-parenting is up to the caller). opts.placeGear(gear): the caller docks the
-- cog in its title bar; the view parents it to its parent. Without it the cog stays at the right of the nav.
function UI.CreateLedgerView(parent, opts)
  opts = opts or {}
  S.Activate()
  local view = { dirty = true, pages = {}, tabs = {}, tradeTabs = {} }
  local f = CreateFrame("Frame", nil, parent)
  view.frame = f
  UI.views = UI.views or {}
  UI.views[#UI.views + 1] = view

  local ctx = {}
  function ctx.Extra() return { house = UI.state.house, ah = UI.state.ah, tagMatch = UI.TagMatcher() } end
  function ctx.Go(key, arg) view:SetPage(key, arg) end
  -- A Goldmaking page chose another tool itself (a Home row opening Sniper): the trading row follows.
  function ctx.ToolChanged() view:SyncChrome() end
  -- Ledger page search: open Market on the query's best match
  function ctx.Search(q)
    if not A.Modules.On("market") then return A.Modules.Tell("market") end
    view:SetPage("market")
    if view.pages.market and view.pages.market.OpenSearch then view.pages.market:OpenSearch(q) end
  end

  -- ## Nav bar --------------------------------------------------------------
  S.Backdrop(f)
  S.SkinRoot(f)
  -- "raised" nav: buttons in an inset bar; "underline": flat tabs over a gold rule. The bar's panel,
  -- rule and tab anchors are switched by layoutNav (build time and every skin change).
  local nav = S.Panel(f, { bg = C.navBg, tex = true })
  nav:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  nav:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
  local rule = S.Divider(nav, C.gold, 0.28)
  rule:SetPoint("BOTTOMLEFT", nav, "BOTTOMLEFT", 0, 0)
  rule:SetPoint("BOTTOMRIGHT", nav, "BOTTOMRIGHT", 0, 0)

  local tabOrder = {}
  for _, p in ipairs(PAGES) do
    if not p.pro then
      local tab = S.NavTab(nav, p.label, function() view:SetPage(p.key) end)
      view.tabs[p.key] = tab
      tabOrder[#tabOrder + 1] = { key = p.key, tab = tab }
    end
  end

  -- Goblinomics: one row of trading destinations takes the place of those tabs and folds into More when it runs out
  -- of room (Skin.Flow). Its host covers the nav; fitNav lays the row out and layoutNav shows it only in that mode.
  local tradeBar = CreateFrame("Frame", nil, nav)
  tradeBar:SetAllPoints(nav)
  local tradeFlow = S.Flow(tradeBar, { gap = 3, maxLines = 1 })
  view.tradeFlow = tradeFlow
  local trade, tradeItems = tradeDestinations(), {}
  for _, d in ipairs(trade) do
    local tab = S.NavTab(tradeBar, d.label, function() view:SetTrade(d.key) end)
    view.tradeTabs[d.key] = tab
    tradeItems[#tradeItems + 1] = { b = tab, label = d.label, page = d.page, mod = d.mod, selected = function() return view.trade == d.key end,
      pick = function() view:SetTrade(d.key) end }
  end
  tradeFlow:Set(tradeItems)

  -- Cog: opens the Settings page; click again (or any nav tab) to leave it. Icon only, no button chrome: the
  -- window docks it in its title bar (left of close) in both modes.
  local gear = CreateFrame("Button", nil, nav)
  gear:SetSize(20, 20)
  gear:SetScript("OnClick", function() UI.ToggleSettings(view) end)
  view.gear = gear
  gear.icon = gear:CreateTexture(nil, "ARTWORK")
  gear.icon:SetSize(16, 16)
  gear.icon:SetPoint("CENTER", gear, "CENTER", 0, 0)
  gear.icon:SetTexture(UI.COG) -- white cog with alpha, tinted: gold, brighter on hover and while Settings is open
  function gear:Restyle()
    local c = (self.hover or self.selected) and C.text or C.gold
    self.icon:SetVertexColor(c[1], c[2], c[3])
  end
  function gear:SetSelected(sel) self.selected = sel and true or false; self:Restyle() end
  gear:SetScript("OnEnter", function(self) self.hover = true; self:Restyle() end)
  gear:SetScript("OnLeave", function(self) self.hover = false; self:Restyle() end)

  -- Goblinomics: the mode switch, the goblin head in a ring (Skin.GoblinSwitch), always in colour; the ring is lit
  -- while the mode is on. The standalone window docks it as its logo (the portrait medallion, or the circle in the flat
  -- title bar); a view without a window keeps it in the nav. The Settings checkbox and the AH panel switch show the same
  -- state.
  local gob = S.GoblinSwitch(nav, 26)
  gob:SetScript("OnClick", function() A.Mode.Set(not A.Mode.Pro()) end)
  gob:SetScript("OnEnter", function(self)
    self.hover = true; self:Restyle()
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText("Goblinomics")
    GameTooltip:AddLine("On: opens the trading workspace on Home, with the tools and pages that are on in Settings > Modules in one row, adds price advice and the Bags tab in the Auction House panel. Off: the ledger on its own, on the page you left. Your records are the same either way. Click to switch. Also /ahl pro on|off.", 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
  end)
  gob:SetScript("OnLeave", function(self)
    self.hover = false; self:Restyle()
    if GameTooltip then GameTooltip:Hide() end
  end)
  view.gob = gob
  local gobInNav = not opts.placeMode
  if not gobInNav then opts.placeMode(gob) end
  -- With a window that docks the gear (opts.placeGear) it lives in the window's title bar in both modes.
  local dockGear = opts.placeGear ~= nil and not gobInNav
  if dockGear then gear:SetParent(parent); opts.placeGear(gear) end

  -- Gold held (the character picked in Filters, else the account) from the wallet snapshots, docked left of the cog
  -- in the window's title bar. Click: its chart in Market.
  local gold = CreateFrame("Button", nil, gear:GetParent())
  gold:SetHeight(20)
  gold.text = S.Text(gold, S.FONT_SMALL, "RIGHT", C.text)
  gold.text:SetPoint("RIGHT", gold, "RIGHT", 0, 0)
  gold:SetScript("OnClick", function() view:SetPage("market", A.Market.WALLET_KEY) end)
  gold:SetScript("OnEnter", function(self)
    self.text:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
    GameTooltip:SetText(UI.state.char or "All characters")
    GameTooltip:AddLine("Click: your gold over time", 0.8, 0.8, 0.8)
    GameTooltip:Show()
  end)
  gold:SetScript("OnLeave", function(self)
    self.text:SetTextColor(C.text[1], C.text[2], C.text[3])
    if GameTooltip then GameTooltip:Hide() end
  end)
  gold:Hide()
  view.gold = gold
  if dockGear and opts.placeGold then opts.placeGold(gold) end
  local function refreshGold(db, now)
    local ws = A.Wallet.Series(db, UI.state.char, now - 86400, now)
    local v = ws[#ws] and ws[#ws].value
    gold.text:SetTextColor(C.text[1], C.text[2], C.text[3])
    gold.text:SetText(v and A.Util.CoinsShort(v) or "")
    local fs = gold.text
    gold:SetWidth(math.ceil((fs.GetUnboundedStringWidth or fs.GetStringWidth)(fs) or 0) + 2)
    gold:SetShown(dockGear and v ~= nil and A.Modules.On("market"))
  end

  -- Filters: character, tag, auction house and realm in one menu, the sections split by dividers.
  local filters = S.Button(nav, "Filters", 70, nil, function(self)
    UI.OpenMenu(self, function(_, root)
      local db = A.DB.Get()
      root:CreateRadio("All characters", function() return not UI.state.char end,
        function() UI.state.char = nil; A.Data.Changed() end)
      for _, c in ipairs(Q.Chars(db)) do
        root:CreateRadio(c, function() return UI.state.char == c end,
          function() UI.state.char = c; A.Data.Changed() end)
      end
      local tags = A.Tags.List(db)
      if #tags > 0 then
        root:CreateDivider()
        root:CreateRadio("All items", function() return not UI.state.tag end,
          function() UI.state.tag = nil; A.Data.Changed() end)
        for _, t in ipairs(tags) do
          root:CreateRadio(t, function() return UI.state.tag == t end,
            function() UI.state.tag = t; A.Data.Changed() end)
        end
      end
      if Q.AHs(db).blackwater then
        root:CreateDivider()
        root:CreateRadio("All auction houses", function() return not UI.state.ah end,
          function() UI.state.ah = nil; A.Data.Changed() end)
        for _, k in ipairs({ { "faction", "Faction" }, { "blackwater", "Blackwater" } }) do
          root:CreateRadio(k[2], function() return UI.state.ah == k[1] end,
            function() UI.state.ah = k[1]; A.Data.Changed() end)
        end
      end
      local houses = Q.Houses(db)
      if #houses > 1 then
        root:CreateDivider()
        root:CreateRadio("All realms", function() return not UI.state.house end,
          function() UI.state.house = nil; A.Data.Changed() end)
        for _, h in ipairs(houses) do
          root:CreateRadio(h, function() return UI.state.house == h end,
            function() UI.state.house = h; A.Data.Changed() end)
        end
      end
    end)
  end)
  view.filters = filters

  -- Ledger mode: the global range buttons fold into More when the nav runs out of room.
  local rangeBar = CreateFrame("Frame", nil, nav)
  rangeBar:SetHeight(24)
  local rangeFlow = S.Flow(rangeBar, { gap = 3, maxLines = 1 })
  local function pickRange(r) return function() UI.SetRange(r.key); A.Data.Changed() end end
  local function rangeEntry(r, i)
    return { label = r.full or r.label, order = i, selected = function() return UI.Range() == r.key end, pick = pickRange(r) }
  end
  view.rangeButtons = {}
  local rangeItems, rangeExtra = {}, {}
  for i, r in ipairs(A.Market.RANGES) do
    if r.more then
      rangeExtra[#rangeExtra + 1] = rangeEntry(r, i)
    else
      local b = S.FitWidth(S.Button(rangeBar, r.label, 38, nil, pickRange(r)), 38)
      view.rangeButtons[r.key] = b
      local e = rangeEntry(r, i)
      e.b = b
      rangeItems[#rangeItems + 1] = e
    end
  end
  rangeFlow:Set(rangeItems)
  view.moreRange = rangeFlow.more
  local RANGE_DROP_GAP = 4 -- the dropdown sits right beside Filters: the two read as one pair of controls
  -- Goblinomics: one dropdown named after the current range lists every range. It is as wide as the longest name, so a
  -- pick never reflows the nav.
  local function rangeLabel(key)
    for _, r in ipairs(A.Market.RANGES) do if r.key == key then return r.label end end
  end
  local rangeDrop = S.Button(nav, "", 54, nil, function(self)
    UI.OpenMenu(self, function(_, root)
      for _, r in ipairs(A.Market.RANGES) do
        root:CreateRadio(r.full or r.label, function() return UI.Range() == r.key end, pickRange(r))
      end
    end)
  end)
  local function fitRangeDrop()
    local fs, cur, w = rangeDrop.fs, rangeDrop:GetText(), 0
    for _, r in ipairs(A.Market.RANGES) do
      fs:SetText(r.label)
      w = math.max(w, fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth() or 0)
    end
    rangeDrop:SetText(cur)
    rangeDrop:SetWidth(math.ceil(w) + 16)
  end
  S.OnTextSize(fitRangeDrop)
  fitRangeDrop()
  rangeDrop:Hide()
  view.rangeDrop = rangeDrop
  local fitNav
  local function gearDocked() return dockGear end

  -- The range control and Filters the current destination uses. Ledger mode shows both except on Bags.
  local function usesControls()
    if not A.Mode.Pro() then -- Bags has neither a range nor a filter
      local reports = view.page ~= "bags"
      return reports, reports
    end
    if view.trade then return USES_RANGE[view.trade] or false, USES_FILTERS[view.trade] or false end
    local reports = view.page ~= "settings" -- ledger pages opened by a link; Settings uses neither
    return reports, reports
  end

  -- Gear, Goblinomics switch (the two only while they are in the nav), Filters and the range control hang off the nav's
  -- right edge, each left of the one before; what the destination does not use is hidden.
  local function arrangeRight(barNav)
    local showRange, showFilters = usesControls()
    local edge
    if not gearDocked() then -- docked, the window anchors it
      gear:ClearAllPoints()
      gear:SetPoint("BOTTOMRIGHT", nav, "BOTTOMRIGHT", barNav and -6 or 0, barNav and 4 or 5)
      edge = gear
    end
    if gobInNav then
      gob:ClearAllPoints()
      gob:SetPoint("RIGHT", edge, "LEFT", -8, 0)
      edge = gob
    end
    filters:SetShown(showFilters)
    filters:ClearAllPoints()
    if edge then filters:SetPoint("RIGHT", edge, "LEFT", -6, 0)
    else filters:SetPoint("BOTTOMRIGHT", nav, "BOTTOMRIGHT", barNav and -6 or 0, barNav and 4 or 5) end
    local pro = A.Mode.Pro()
    rangeBar:SetShown(showRange and not pro)
    rangeDrop:SetShown(showRange and pro)
    local range = pro and rangeDrop or rangeBar
    range:ClearAllPoints()
    if showFilters then range:SetPoint("RIGHT", filters, "LEFT", pro and -RANGE_DROP_GAP or -14, 0) -- the dropdown pairs with Filters
    elseif edge then range:SetPoint("RIGHT", edge, "LEFT", -6, 0)
    else range:SetPoint("BOTTOMRIGHT", nav, "BOTTOMRIGHT", barNav and -6 or 0, barNav and 4 or 5) end
  end

  -- Re-anchor and recolour what depends on the theme's nav style and the mode. Runs once now, after each skin change
  -- and on every mode switch. view.navInset: room kept free left of the first tab (the window's portrait medallion
  -- overlaps the nav).
  local function layoutNav(th)
    nav:SetHeight(S.Metric("navH"))
    local barNav = th.nav == "raised"
    nav.edge.SetShown(barNav)
    if nav.tile and not barNav then nav.tile:Hide() end
    rule:SetShown(not barNav)
    local pro = A.Mode.Pro()
    local x, y = (barNav and 6 or 0) + (view.navInset or 0), barNav and 4 or 1
    local last
    for _, e in ipairs(tabOrder) do
      local on = not pro and view.pages[e.key] ~= nil and UI.PageShown(e.key)
      e.tab:SetShown(on)
      if on then
        e.tab:ClearAllPoints()
        if last then e.tab:SetPoint("LEFT", last, "RIGHT", barNav and 3 or 2, 0)
        else e.tab:SetPoint("BOTTOMLEFT", nav, "BOTTOMLEFT", x, y) end
        last = e.tab
      end
    end
    tradeBar:SetShown(pro)
    tradeFlow.gap = barNav and 3 or 2
    gear:Restyle()
    arrangeRight(barNav)
    fitNav()
  end
  function fitNav()
    local barNav = S.theme.nav == "raised"
    local w = nav:GetWidth() or 0
    if not A.Mode.Pro() then
      local need = (barNav and 6 or 0) + (view.navInset or 0) + 12
      for _, e in ipairs(tabOrder) do
        if e.tab:IsShown() then need = need + e.tab:GetWidth() + (barNav and 3 or 2) end
      end
      need = need + (gearDocked() and 0 or gear:GetWidth() + (barNav and 6 or 0) + 6) + (gobInNav and gob:GetWidth() + 8 or 0)
        + filters:GetWidth() + 14
      local room = w > 0 and math.max(0, w - need) or 0
      rangeBar:SetWidth(room > 0 and room or 1000)
      rangeBar:SetHeight(rangeFlow:Fit(room, { align = "right", extra = rangeExtra }))
      return
    end
    -- Goblinomics: the trading row takes the width the controls on its right leave.
    local right = (barNav and 6 or 0) + 6 + (gearDocked() and 0 or gear:GetWidth()) + (gobInNav and gob:GetWidth() + 8 or 0)
    if filters:IsShown() then right = right + filters:GetWidth() + 6 end
    if rangeDrop:IsShown() then right = right + rangeDrop:GetWidth() + RANGE_DROP_GAP end
    local full = 0
    for _, it in ipairs(tradeFlow.items) do full = full + it.b:GetWidth() + tradeFlow.gap end
    full = math.max(0, full - tradeFlow.gap)
    local avail = w > 0 and w - (barNav and 6 or 0) - (view.navInset or 0) - 12 - right or 0
    local tabsW = avail > 0 and math.min(full + 1, math.max(1, avail)) or nil
    local rowH = tradeFlow.more:GetHeight()
    for _, it in ipairs(tradeFlow.items) do rowH = math.max(rowH, it.b:GetHeight()) end
    -- the row sits on the nav's bottom edge like the tabs
    tradeFlow:Fit(tabsW or 0, { x = (barNav and 6 or 0) + (view.navInset or 0), y = math.max(0, nav:GetHeight() - (barNav and 4 or 1) - rowH) })
  end
  function view:SetNavInset(px)
    if self.navInset == px then return end
    self.navInset = px
    layoutNav(S.theme)
  end
  S.OnTextSize(function() fitNav() end)
  nav:HookScript("OnSizeChanged", function() fitNav() end)
  layoutNav(S.theme)

  -- ## Pages ----------------------------------------------------------------
  local body = CreateFrame("Frame", nil, f)
  local function placeBody()
    body:ClearAllPoints()
    body:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -(S.Metric("navH") + S.Metric("navGap")))
    body:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  end
  placeBody()
  local built = { unpack(PAGES) }
  built[#built + 1] = SETTINGS
  for _, p in ipairs(built) do
    local ok, page = pcall(UI[p.make], body, ctx)
    if ok and page then
      page.frame:SetAllPoints(body)
      page.frame:Hide()
      view.pages[p.key] = page
    else
      UI.LogOnce("page-" .. p.key, "the " .. p.label .. " page could not be built: " .. tostring(page))
    end
  end
  view.market = view.pages.market
  -- The trading row: destinations whose page was built and whose module is on. Flow only shows the items it is given.
  local function syncTrade()
    local shown = {}
    for _, it in ipairs(tradeItems) do
      if view.pages[it.page] and (not it.mod or A.Modules.On(it.mod)) then shown[#shown + 1] = it else it.b:Hide() end
    end
    tradeFlow:Set(shown)
  end
  syncTrade()
  layoutNav(S.theme) -- tabs only for built pages that the mode and the modules show

  -- The page a view opens on in Ledger mode: settings.defaultTab, else the Ledger page.
  local function defaultPage()
    local want = UI.PageKey(UI.Settings().defaultTab)
    return view.pages[want] and UI.PageShown(want) and want or "ledger"
  end

  local function titleFor(key)
    if view.trade then
      for _, d in ipairs(trade) do if d.key == view.trade then return ADDON_TITLE .. " - " .. d.label end end
    end
    for _, p in ipairs(built) do if p.key == key then return ADDON_TITLE .. " - " .. p.label end end
  end

  -- What the destination decides outside the page: the trading row's selection, the nav controls it uses, the title.
  function view:SyncChrome()
    self.trade = nil
    if A.Mode.Pro() then
      if self.page == "goldmaking" and self.pages.goldmaking then self.trade = UI.GoldMode(self.pages.goldmaking)
      elseif self.tradeTabs[self.page] then self.trade = self.page end -- Market, Activity, Stats
    end
    for k, tab in pairs(self.tradeTabs) do tab:SetSelected(k == self.trade) end
    arrangeRight(S.theme.nav == "raised")
    fitNav()
    local title = opts.onTitle and self.page and titleFor(self.page)
    if title then opts.onTitle(title) end
  end

  function view:SetPage(key, arg)
    key = UI.PageKey(key)
    local mod = A.Modules.ForPage(key)
    if mod and not A.Modules.On(mod) then return A.Modules.Tell(mod) end -- one chat line, the window stays where it is
    if not self.pages[key] or not UI.PageShown(key) then return end
    if key ~= "settings" then
      self.prev = key
      if not A.Mode.Pro() then self.accounting = key end -- where leaving Goblinomics goes back to
    end
    self.page = key
    for k, page in pairs(self.pages) do page.frame:SetShown(k == key) end
    for k, tab in pairs(self.tabs) do tab:SetSelected(k == key) end
    gear:SetSelected(key == "settings")
    self:SyncChrome()
    if key == "stats" and arg then self.pages.stats.section = arg end -- Stats opens on that section
    if key == "bags" and arg then self.pages.bags:Focus(arg) end -- Bags scrolls that item to the top of its column
    if key == "market" and arg then self.pages.market:Select(arg) else self:Refresh() end
  end

  -- A trading destination (a view.tradeTabs key): a Goldmaking tool or Market. The tool is the page's own pick, so
  -- another view keeps its own.
  function view:SetTrade(key)
    for _, d in ipairs(trade) do
      if d.key == key and d.mod and not A.Modules.On(d.mod) then return A.Modules.Tell(d.mod) end
      if d.key == key and UI.PageShown(d.page) and self.pages[d.page] then
        if d.mode then
          self.pages[d.page].focus = nil
          self.pages[d.page]:Pick(d.mode)
        end
        return self:SetPage(d.page)
      end
    end
  end

  -- Back from Settings to the page that was open before.
  function view:CloseSettings()
    local back = self.pages[self.prev] and UI.PageShown(self.prev) and self.prev
    self:SetPage(back or (A.Mode.Pro() and "goldmaking") or self.accounting or defaultPage())
  end

  function view:Export()
    local page = self.pages[self.page]
    if not (page and page.Export) then return end
    local csv = page:Export()
    if csv then UI.ShowExport(csv) end
  end

  function view:Refresh()
    if not f:IsShown() then self.dirty = true; return end
    self.dirty = false
    if not A.DB.ready then return end
    local db = A.DB.Get()
    local range = UI.Range()
    local button = self.rangeButtons[range]
    for key, b in pairs(self.rangeButtons) do b:SetSelected(key == range) end
    self.moreRange:SetSelected(not button or not button:IsShown())
    rangeDrop:SetText((rangeLabel(range)))
    if #Q.Houses(db) <= 1 then UI.state.house = nil end
    if not Q.AHs(db).blackwater then UI.state.ah = nil end
    if UI.state.tag and not A.Tags.Find(db, UI.state.tag) then UI.state.tag = nil end
    local n = (UI.state.char and 1 or 0) + (UI.state.house and 1 or 0) + (UI.state.ah and 1 or 0) + (UI.state.tag and 1 or 0)
    filters:SetText(n > 0 and ("Filters (" .. n .. ")") or "Filters")
    filters:SetSelected(n > 0)
    refreshGold(db, time())
    local page = self.pages[self.page]
    if page then
      local ok, err = pcall(page.Refresh, page)
      if not ok then UI.LogOnce("refresh-" .. tostring(self.page), "the " .. tostring(self.page) .. " page failed to refresh: " .. tostring(err)) end
    end
  end

  S.OnSkin(function(th)
    layoutNav(th)
    placeBody()
    view:Refresh() -- pages recolour their rows and text; a hidden view does it when shown
  end)
  f:SetScript("OnShow", function() view:Refresh() end)
  A.Data.Subscribe(function() view:Refresh() end)
  -- Mode switch: the nav, the box and the page follow. On lands on Home whatever tool was open last (a switch saves
  -- Home as the last tool chosen; a view built with the mode on does not touch the saved one, which another view may
  -- be using). Off goes back to the ledger page that was open; Activity, Stats and Bags, tabs in both modes, stay.
  -- Notifications that do not change the mode do nothing.
  local function applyMode()
    local pro = A.Mode.Pro()
    gob:SetChecked(pro)
    if pro == view.pro then return end
    local switched = view.pro ~= nil
    view.pro = pro
    layoutNav(S.theme)
    local sp = view.pages.goldmaking
    if pro then
      if sp then
        sp:Pick("plan", not switched)
        view:SetPage("goldmaking")
      end
    elseif view.page == "goldmaking" or view.page == "market" then
      local back = view.accounting
      view:SetPage(back and view.pages[back] and UI.PageShown(back) and back or defaultPage())
    elseif view.prev and not UI.PageShown(view.prev) then
      view.prev = nil -- Settings: its back button goes to the ledger page
    end
    view:SyncChrome()
  end
  A.Mode.Subscribe(applyMode)
  applyMode()
  -- A module switched: the tabs follow at once; a page that is now off hands over to the default page (Home in
  -- Goblinomics). A tool that is now off is the Goldmaking page's own business (UI.GoldMode).
  A.Modules.Subscribe(function()
    syncTrade()
    layoutNav(S.theme)
    if view.page and view.page ~= "settings" and not UI.PageShown(view.page) then
      view:SetPage(A.Mode.Pro() and "goldmaking" or defaultPage())
    end
    if view.prev and not UI.PageShown(view.prev) then view.prev = nil end
    if view.accounting and not UI.PageShown(view.accounting) then view.accounting = nil end
    view:SyncChrome()
  end)
  if not view.page then view:SetPage(defaultPage()) end
  return view
end
