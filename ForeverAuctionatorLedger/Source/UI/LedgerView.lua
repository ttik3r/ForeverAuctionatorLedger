-- The ledger shell of the standalone window: a top nav bar
-- (Ledger, Activity, Market, Goldmaking, Stats), the global range buttons, a Filters menu and a gear
-- menu, with the current page below.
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
  { key = "goldmaking", name = "goldmaking", label = "Goldmaking", make = "CreateSniperPage", pro = true },
  { key = "stats", name = "stats", label = "Stats", make = "CreateStatsPage" },
}
UI.PAGES = PAGES
UI.PAGE_ALIAS = { desk = "ledger", sniper = "goldmaking" }
-- The page key behind a saved, typed or internal page name.
function UI.PageKey(name) return UI.PAGE_ALIAS[name] or name end
-- Is the page shown in the current mode?
function UI.PageShown(key)
  key = UI.PageKey(key)
  for _, p in ipairs(PAGES) do
    if p.key == key then return not p.pro or A.Mode.Pro() end
  end
  return key == "settings"
end
-- Not a nav tab: opened by the cog button (UI.ToggleSettings).
local SETTINGS = { key = "settings", label = "Settings", make = "CreateSettingsPage" }

-- opts.onTitle(text): called with the title for the current page.
function UI.CreateLedgerView(parent, opts)
  opts = opts or {}
  S.Activate()
  local view = { dirty = true, pages = {}, tabs = {} }
  local f = CreateFrame("Frame", nil, parent)
  view.frame = f
  UI.views = UI.views or {}
  UI.views[#UI.views + 1] = view

  local ctx = {}
  function ctx.Extra() return { house = UI.state.house, ah = UI.state.ah, tagMatch = UI.TagMatcher() } end
  function ctx.Go(key, arg) view:SetPage(key, arg) end
  -- Ledger page search: open Market on the query's best match
  function ctx.Search(q)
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
    local tab = S.NavTab(nav, p.label, function() view:SetPage(p.key) end)
    view.tabs[p.key] = tab
    tabOrder[#tabOrder + 1] = tab
  end

  -- Cog: opens the Settings page; click again (or any nav tab) to leave it.
  local gear = S.Button(nav, "", 28, nil, function() UI.ToggleSettings(view) end)
  view.gear = gear
  gear.icon = gear:CreateTexture(nil, "ARTWORK")
  gear.icon:SetSize(16, 16)
  gear.icon:SetPoint("CENTER", gear, "CENTER", 0, 0)
  gear.icon:SetTexture(UI.COG) -- white cog with alpha, tinted to the theme
  gear:SetScript("OnEnter", function(self)
    gear.icon:SetVertexColor(C.text[1], C.text[2], C.text[3])
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
    GameTooltip:SetText("Settings")
    GameTooltip:AddLine("Skin, tooltips, recorder, characters and data", 0.8, 0.8, 0.8)
    GameTooltip:Show()
  end)
  gear:SetScript("OnLeave", function()
    gear.icon:SetVertexColor(C.gold[1], C.gold[2], C.gold[3])
    if GameTooltip then GameTooltip:Hide() end end)

  -- CSV export of the current page.
  local csv = S.Button(nav, "CSV", 46, nil, function() view:Export() end)
  csv:SetPoint("RIGHT", gear, "LEFT", -6, 0)
  csv:SetScript("OnEnter", function(self)
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText("Export CSV of this page")
    GameTooltip:Show()
  end)
  csv:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  view.csv = csv

  -- Goblinomics: the mode switch, left of CSV. The Settings checkbox and the AH panel switch show the same state.
  local gob = S.Check(nav, "Goblinomics", function(self) A.Mode.Set(not self:GetChecked()) end)
  gob:SetPoint("RIGHT", csv, "LEFT", -8, 0)
  gob:SetScript("OnEnter", function(self)
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText("Goblinomics mode")
    GameTooltip:AddLine("On: adds the Goldmaking page, the Bags tab and price advice in the Auction House panel, and Level up in the profession window. Off: the ledger on its own. Your records are the same either way. Also /ahl pro on|off.", 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
  end)
  gob:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  view.gob = gob

  -- Filters: character and realm in one menu.
  local filters = S.Button(nav, "Filters", 70, nil, function(self)
    UI.OpenMenu(self, function(_, root)
      local db = A.DB.Get()
      root:CreateTitle("Character")
      root:CreateRadio("All characters", function() return not UI.state.char end,
        function() UI.state.char = nil; A.Data.Changed() end)
      for _, c in ipairs(Q.Chars(db)) do
        root:CreateRadio(c, function() return UI.state.char == c end,
          function() UI.state.char = c; A.Data.Changed() end)
      end
      local tags = A.Tags.List(db)
      if #tags > 0 then
        root:CreateDivider()
        root:CreateTitle("Tag")
        root:CreateRadio("All items", function() return not UI.state.tag end,
          function() UI.state.tag = nil; A.Data.Changed() end)
        for _, t in ipairs(tags) do
          root:CreateRadio(t, function() return UI.state.tag == t end,
            function() UI.state.tag = t; A.Data.Changed() end)
        end
      end
      if Q.AHs(db).blackwater then
        root:CreateDivider()
        root:CreateTitle("Auction house")
        root:CreateRadio("All", function() return not UI.state.ah end,
          function() UI.state.ah = nil; A.Data.Changed() end)
        for _, k in ipairs({ { "faction", "Faction" }, { "blackwater", "Blackwater" } }) do
          root:CreateRadio(k[2], function() return UI.state.ah == k[1] end,
            function() UI.state.ah = k[1]; A.Data.Changed() end)
        end
      end
      local houses = Q.Houses(db)
      if #houses > 1 then
        root:CreateDivider()
        root:CreateTitle("Realm and faction")
        root:CreateRadio("All", function() return not UI.state.house end,
          function() UI.state.house = nil; A.Data.Changed() end)
        for _, h in ipairs(houses) do
          root:CreateRadio(h, function() return UI.state.house == h end,
            function() UI.state.house = h; A.Data.Changed() end)
        end
      end
    end)
  end)
  filters:SetPoint("RIGHT", gob, "LEFT", -6, 0)
  view.filters = filters

  -- Global range: one setting for every page. The buttons are a Skin.Flow on one line: a narrow nav (small window,
  -- large text) folds the ones that do not fit into the More menu, which always lists Session, Today and Since reset.
  -- fitNav sizes the bar to the room the tabs and controls leave; it runs after every layout, text size and size change.
  local rangeBar = CreateFrame("Frame", nil, nav)
  rangeBar:SetHeight(24)
  rangeBar:SetPoint("RIGHT", filters, "LEFT", -14, 0)
  local rangeFlow = S.Flow(rangeBar, { gap = 3, maxLines = 1, title = "Time range" })
  local function pickRange(r) return function() UI.SetRange(r.key); A.Data.Changed() end end
  local function rangeEntry(r)
    return { label = r.full or r.label, short = r.label, selected = function() return UI.Range() == r.key end, pick = pickRange(r) }
  end
  view.rangeButtons = {}
  local rangeItems, rangeExtra = {}, {}
  for _, r in ipairs(A.Market.RANGES) do
    if r.more then
      rangeExtra[#rangeExtra + 1] = rangeEntry(r)
    else
      local b = S.FitWidth(S.Button(rangeBar, r.label, 38, nil, pickRange(r)), 38)
      view.rangeButtons[r.key] = b
      local e = rangeEntry(r)
      e.b = b
      rangeItems[#rangeItems + 1] = e
    end
  end
  rangeFlow:Set(rangeItems)
  view.moreRange = rangeFlow.more
  local fitNav
  local foldSig = ""

  -- Re-anchor and recolour what depends on the theme's nav style. Runs once now and after each skin change.
  local function layoutNav(th)
    nav:SetHeight(S.Metric("navH"))
    local barNav = th.nav == "raised"
    nav.edge.SetShown(barNav)
    if nav.tile and not barNav then nav.tile:Hide() end
    rule:SetShown(not barNav)
    local last
    for i, tab in ipairs(tabOrder) do
      local p = PAGES[i]
      local on = view.pages[p.key] ~= nil and (not p.pro or A.Mode.Pro())
      tab:SetShown(on)
      if on then
        tab:ClearAllPoints()
        if last then tab:SetPoint("LEFT", last, "RIGHT", barNav and 3 or 2, 0)
        else tab:SetPoint("BOTTOMLEFT", nav, "BOTTOMLEFT", barNav and 6 or 0, barNav and 4 or 1) end
        last = tab
      end
    end
    gear:ClearAllPoints()
    gear:SetPoint("BOTTOMRIGHT", nav, "BOTTOMRIGHT", barNav and -6 or 0, barNav and 4 or 5)
    gear.icon:SetVertexColor(C.gold[1], C.gold[2], C.gold[3])
    fitNav()
  end
  -- The More button names the chosen range while that range is one of its entries (a folded button, Session, ...).
  local function labelMore()
    local label = "More"
    for _, list in ipairs({ rangeFlow.hidden, rangeFlow.extra }) do
      for _, e in ipairs(list) do if e.selected() then label = e.short end end
    end
    if rangeFlow.more:GetText() == label then return false end
    rangeFlow.more:SetLabel(label)
    return true
  end
  function fitNav()
    local barNav = S.theme.nav == "raised"
    local need = (barNav and 6 or 0) + 12
    for _, tab in ipairs(tabOrder) do
      if tab:IsShown() then need = need + tab:GetWidth() + (barNav and 3 or 2) end
    end
    need = need + gear:GetWidth() + (barNav and 6 or 0) + 6 + csv:GetWidth() + 8 + gob:GetWidth() + 6
      + filters:GetWidth() + 14
    local w = nav:GetWidth() or 0
    local room = w > 0 and math.max(0, w - need) or 0
    rangeBar:SetWidth(room > 0 and room or 1000)
    local o = { align = "right", extra = rangeExtra }
    local h = rangeFlow:Fit(room, o)
    if labelMore() then h = rangeFlow:Fit(room, o) end
    rangeBar:SetHeight(h)
    local sig = ""
    for _, e in ipairs(rangeFlow.hidden) do sig = sig .. e.short .. "," end
    if sig ~= foldSig then
      foldSig = sig
      if view.Refresh and f:IsShown() then view:Refresh() end
    end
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
  layoutNav(S.theme) -- tabs only for built pages that the mode shows

  function view:SetPage(key, arg)
    key = UI.PageKey(key)
    if not self.pages[key] or not UI.PageShown(key) then return end
    if key ~= "settings" then self.prev = key end
    self.page = key
    for k, page in pairs(self.pages) do page.frame:SetShown(k == key) end
    for k, tab in pairs(self.tabs) do tab:SetSelected(k == key) end
    gear:SetSelected(key == "settings")
    if opts.onTitle then
      for _, p in ipairs(built) do if p.key == key then opts.onTitle(ADDON_TITLE .. " - " .. p.label) end end
    end
    if key == "stats" and arg then self.pages.stats.section = arg end -- Stats opens on that section
    if key == "market" and arg then self.pages.market:Select(arg) else self:Refresh() end
  end

  -- Back from Settings to the page that was open before.
  function view:CloseSettings()
    self:SetPage(self.pages[self.prev] and UI.PageShown(self.prev) and self.prev or "ledger")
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
    for key, b in pairs(self.rangeButtons) do b:SetSelected(key == UI.Range()) end
    if labelMore() then fitNav() end
    self.moreRange:SetSelected(self.moreRange:GetText() ~= "More")
    if #Q.Houses(db) <= 1 then UI.state.house = nil end
    if not Q.AHs(db).blackwater then UI.state.ah = nil end
    if UI.state.tag and not A.Tags.Find(db, UI.state.tag) then UI.state.tag = nil end
    local n = (UI.state.char and 1 or 0) + (UI.state.house and 1 or 0) + (UI.state.ah and 1 or 0) + (UI.state.tag and 1 or 0)
    filters:SetText(n > 0 and ("Filters (" .. n .. ")") or "Filters")
    filters:SetSelected(n > 0)
    local pg = self.pages[self.page]
    csv:SetEnabled(pg and pg.Export and true or false)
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
  -- Mode switch: the nav, the box and the page follow. Off while on Goldmaking (or about to return to it from
  -- Settings) lands on the Ledger page.
  local function applyMode()
    gob:SetChecked(A.Mode.Pro())
    layoutNav(S.theme)
    if view.prev and not UI.PageShown(view.prev) then view.prev = "ledger" end
    if view.page and not UI.PageShown(view.page) then view:SetPage("ledger") end
  end
  A.Mode.Subscribe(applyMode)
  applyMode()
  local want = UI.PageKey(UI.Settings().defaultTab)
  view:SetPage(view.pages[want] and UI.PageShown(want) and want or "ledger")
  return view
end
