-- The shell of the standalone window, in two layouts. Ledger mode: a top nav bar (Ledger, Activity, Farming, Market,
-- Crates, Helpers, Bags, Stats), the global range buttons, a Filters menu and a settings cog, with the current page
-- below. Goblinomics mode (A.Mode): the nav is one row of trading destinations (view.tradeTabs: Ledger, Activity,
-- Market, Plan, Sniper, Crafts, Disenchant, Vendor, Crates, Bags, Stats), with the range buttons and Filters
-- only where the destination uses them. Switching the mode on lands on the Ledger page (with its From your tools
-- card); switching it off returns to the ledger page that was open. A goldmaking tool whose module is off shows the
-- Ledger page. Farming and Helpers are Ledger-mode tabs only (the Goblinomics row has no room for Helpers at the
-- default 960 px); in Goblinomics they open without one. Activity, Stats and Bags are tabs in both modes: Bags is one
-- page (UI/BagsColumns.lua) that both navs open, so its state is the same in either.
-- The Goblinomics switch sits at the right of the nav, or wherever opts.placeMode puts it (the window docks it as its
-- logo, and with opts.placeGear the settings cog in its title bar, in both modes).
local A = FAL
local L = A.L
local UI = A.UI
local S = UI.Skin
local C = S.C
local Q = A.Query

local ADDON_TITLE = "Forever Auctionator Ledger"

-- modes: the modes where the page is a nav tab ({ ledger = true, gob = true }). Ledger mode lists its tabs from here;
-- Goblinomics draws its trading row (tradeDestinations) from the same flags, with the Goldmaking page standing for its
-- tools. A page that is no tab in the mode still opens through links and slash commands (UI.PageShown), without a tab.
-- name: what settings.defaultTab and the slash commands call the page.
-- PAGE_ALIAS: other names that open a page (/fal desk and /fal sniper are the old names of the Ledger and
-- Goldmaking pages).
local PAGES = {
  { key = "ledger", name = "ledger", label = L["Ledger"], make = "CreateLedgerPage", modes = { ledger = true, gob = true } },
  { key = "activity", name = "activity", label = L["Activity"], make = "CreateActivityPage", modes = { ledger = true, gob = true } },
  { key = "farming", name = "farming", label = L["Farming"], make = "CreateFarmingPage", modes = { ledger = true } },
  { key = "market", name = "market", label = L["Market"], make = "CreateMarketView", modes = { ledger = true, gob = true } },
  { key = "helpers", name = "helpers", label = L["Services"], make = "CreateHelpersPage", modes = { ledger = true } },
  { key = "levelup", name = "levelup", label = L["Level up"], make = "CreateLevelUpPage", modes = { ledger = true } },
  { key = "bags", name = "bags", label = L["Bags"], make = "CreateBagsPage", modes = { ledger = true, gob = true } },
  { key = "goldmaking", name = "goldmaking", label = "Goblinomics", make = "CreateSniperPage", modes = { gob = true } },
  { key = "stats", name = "stats", label = L["Stats"], make = "CreateStatsPage", modes = { ledger = true, gob = true } },
}
UI.PAGES = PAGES
UI.PAGE_ALIAS = { desk = "ledger", sniper = "goldmaking" }
-- The page key behind a saved, typed or internal page name.
function UI.PageKey(name) return UI.PAGE_ALIAS[name] or name end
-- The Goldmaking tools that are Ledger-mode tabs too (after Market), with the same page and state as in Goblinomics.
local LEDGER_TOOLS = { crates = true }
function UI.LedgerTool(m) return m ~= nil and LEDGER_TOOLS[m] == true end
-- Can the page be opened in the current mode and with its module on (A.Modules)? A page that is a Ledger-mode tab can
-- always (in Goblinomics through links and slash commands, without a tab); a Goblinomics-only page needs the mode,
-- except the Goldmaking page in Ledger mode while one of its Ledger-mode tools (LEDGER_TOOLS) is on: the view then
-- opens it on that tool only.
function UI.PageShown(key)
  key = UI.PageKey(key)
  for _, p in ipairs(PAGES) do
    if p.key == key then
      if not (p.modes.ledger or A.Mode.Pro()) then
        if key ~= "goldmaking" then return false end
        local any = false
        for m in pairs(LEDGER_TOOLS) do any = any or A.Modules.ToolOn(m) end
        if not any then return false end
      end
      return A.Modules.PageOn(key)
    end
  end
  return key == "settings" or key == "setup" or key == "help"
end
-- Is the page a nav tab in the current mode (and can it be opened)? Settings, Help and Setup are no tabs.
function UI.PageTab(key)
  key = UI.PageKey(key)
  for _, p in ipairs(PAGES) do
    if p.key == key then return p.modes[A.Mode.Pro() and "gob" or "ledger"] == true and A.Modules.PageOn(key) end
  end
  return false
end
-- Not nav tabs: Settings is opened by the cog button (UI.ToggleSettings), Help by the ? beside it (UI.ToggleHelp,
-- UI/HelpPage.lua), Setup by UI.OpenSetup (UI/SetupPage.lua).
-- While Setup shows, the nav, cog, ? and gold readout are hidden: its own row of steps takes the nav's place.
local SETTINGS = { key = "settings", label = L["Settings"], make = "CreateSettingsPage" }
local HELP = { key = "help", label = L["Help"], make = "CreateHelpPage" }
local SETUP = { key = "setup", label = L["Setup"], make = "CreateSetupPage", full = true }

-- Goblinomics' trading row, in order: Ledger, Activity, Market, Plan, then the other Goldmaking tools, then Bags and
-- Stats (UI.GOLD_MODES: key, label). A page joins it only with modes.gob. key is what view.tradeTabs is keyed by (the
-- tool's mode key, or the page name for Ledger, Activity, Market, Bags and Stats); page is the nav page it opens; mod
-- is the module that must be on (A.Modules) for the tab to show. Tabs are saved and looked up by key, never by place.
local function tradeDestinations()
  local gob = {}
  for _, p in ipairs(PAGES) do if p.modes.gob then gob[p.key] = true end end
  local list = {}
  local function page(key, label)
    if gob[key] then list[#list + 1] = { key = key, label = label, page = key, mod = A.Modules.ForPage(key) } end
  end
  page("ledger", L["Ledger"])
  page("activity", L["Activity"])
  page("market", L["Market"])
  for _, m in ipairs(UI.GOLD_MODES or {}) do
    list[#list + 1] = { key = m[1], label = m[2], page = "goldmaking", mode = m[1], mod = A.Modules.ForTool(m[1]) }
  end
  page("bags", L["Bags"])
  page("stats", L["Stats"])
  return list
end
-- Which of the nav's global controls a trading destination uses (Ledger mode always shows both on its pages).
local USES_RANGE = { ledger = true, plan = true, market = true, activity = true, stats = true }
local USES_FILTERS = { ledger = true, plan = true, crafts = true, market = true, activity = true, stats = true }

-- Seconds a data change may wait before the visible page rebuilds (see view:Refresh below).
UI.DATA_REFRESH = 0.5

-- opts.onTitle(text): called with the title for the current page. opts.placeMode(check): takes the Goblinomics
-- switch out of the nav and places it (re-parenting is up to the caller). opts.placeGear(gear): the caller docks the
-- cog in its title bar; the view parents it to its parent. Without it the cog stays at the right of the nav.
-- opts.onPage(key): called after every page switch.
function UI.CreateLedgerView(parent, opts)
  opts = opts or {}
  S.Activate()
  local view = { dirty = true, pages = {}, tabs = {}, tradeTabs = {} }
  local has = function() return false end -- has(key): the page can be built; replaced when the pages are defined below
  local f = CreateFrame("Frame", nil, parent)
  view.frame = f
  UI.views = UI.views or {}
  UI.views[#UI.views + 1] = view

  local ctx = {}
  function ctx.Extra() return UI.Extra() end
  -- Settings' Done button: back to the page that was open before.
  function ctx.CloseSettings() view:CloseSettings() end
  function ctx.Go(key, arg) view:SetPage(key, arg) end
  function ctx.Current() return view.page end
  -- A Goldmaking page chose another tool itself: the trading row follows.
  function ctx.ToolChanged() view:SyncChrome() end
  -- The Ledger page's tools card opens a Goldmaking tool (a view.tradeTabs key).
  function ctx.Trade(key) view:SetTrade(key) end
  -- A page of this view, built now when nobody has opened it yet (the Ledger page's card reads the Goldmaking page's
  -- cached rows).
  function ctx.Page(key) return view.pages[key] end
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
  view.nav = nav
  nav:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  nav:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
  local rule = S.Divider(nav, C.gold, 0.28)
  rule:SetPoint("BOTTOMLEFT", nav, "BOTTOMLEFT", 0, 0)
  rule:SetPoint("BOTTOMRIGHT", nav, "BOTTOMRIGHT", 0, 0)

  -- Ledger mode: its pages (modes.ledger) and the Goldmaking tools it shares (LEDGER_TOOLS, after Market), one row that
  -- folds into More when it runs out of room (Skin.Flow), like the Goblinomics row below. view.tabs is keyed by page
  -- key, or by the tool's mode key for a tool (page "goldmaking"); mod is the module that must be on.
  local ledgerBar = CreateFrame("Frame", nil, nav)
  ledgerBar:SetAllPoints(nav)
  local ledgerFlow = S.Flow(ledgerBar, { gap = 3, maxLines = 1 })
  view.ledgerFlow = ledgerFlow
  local tabOrder = {}
  local function ledgerTab(key, label, page, mode, mod)
    local e = { key = key, label = label, page = page, mode = mode, mod = mod }
    e.open = function() if mode then view:SetTrade(key) else view:SetPage(key) end end
    e.tab = S.NavTab(ledgerBar, label, e.open)
    view.tabs[key] = e.tab
    tabOrder[#tabOrder + 1] = e
  end
  for _, p in ipairs(PAGES) do
    if p.modes.ledger then ledgerTab(p.key, p.label, p.key, nil, A.Modules.ForPage(p.key)) end
    if p.key == "market" then
      for _, m in ipairs(UI.GOLD_MODES or {}) do
        if LEDGER_TOOLS[m[1]] then ledgerTab(m[1], m[2], "goldmaking", m[1], A.Modules.ForTool(m[1])) end
      end
    end
  end
  local ledgerItems = {}
  for _, e in ipairs(tabOrder) do
    ledgerItems[#ledgerItems + 1] = { b = e.tab, label = e.label, entry = e, pick = e.open,
      selected = function() return (view.trade or view.page) == e.key end } -- SyncChrome sets view.trade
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
  gear.icon:SetSize(12, 12) -- no bigger than the ? and the gold amount beside it; the button keeps a 20 px target
  gear.icon:SetPoint("CENTER", gear, "CENTER", 0, 0)
  gear.icon:SetTexture(UI.COG) -- white cog with alpha, tinted: gold, brighter on hover and while Settings is open
  function gear:Restyle()
    local c = (self.hover or self.selected) and C.text or C.gold
    self.icon:SetVertexColor(c[1], c[2], c[3])
  end
  function gear:SetSelected(sel) self.selected = sel and true or false; self:Restyle() end
  gear:SetScript("OnEnter", function(self) self.hover = true; self:Restyle() end)
  gear:SetScript("OnLeave", function(self) self.hover = false; self:Restyle() end)

  -- Help: a ? beside the cog, opens the Help page; click again (or any nav tab) to leave it. Docked with the cog.
  local help = CreateFrame("Button", nil, nav)
  help:SetSize(20, 20)
  help:SetScript("OnClick", function() UI.ToggleHelp(view) end)
  view.helpBtn = help
  help.text = S.Text(help, S.FONT_NORMAL, "CENTER", C.gold)
  help.text:SetPoint("CENTER", help, "CENTER", 0, 0)
  help.text:SetText("?")
  function help:Restyle()
    local c = (self.hover or self.selected) and C.text or C.gold
    self.text:SetTextColor(c[1], c[2], c[3])
  end
  function help:SetSelected(sel) self.selected = sel and true or false; self:Restyle() end
  help:SetScript("OnEnter", function(self)
    self.hover = true; self:Restyle()
    if not GameTooltip then return end
    S.Tip(self, "ANCHOR_BOTTOMLEFT"):Title(L["Help and what's new"]):Show()
  end)
  help:SetScript("OnLeave", function(self)
    self.hover = false; self:Restyle()
    if GameTooltip then GameTooltip:Hide() end
  end)

  -- Goblinomics: the mode switch, the goblin head in a ring (Skin.GoblinSwitch), always in colour; the ring is lit
  -- while the mode is on. The standalone window docks it as its logo (the portrait medallion, or the circle in the flat
  -- title bar); a view without a window keeps it in the nav. The Settings checkbox and the AH panel switch show the same
  -- state.
  local gob = S.GoblinSwitch(nav, 26)
  gob:SetScript("OnClick", function() A.Mode.Set(not A.Mode.Pro()) end)
  gob:SetScript("OnEnter", function(self)
    self.hover = true; self:Restyle()
    local tip = S.Tip(self, "ANCHOR_BOTTOM")
    if not tip then return end
    tip:Title("Goblinomics")
    tip:Line(L["Adds the Goblinomics tools, and tool tabs on the AH panel.\nYour records stay the same."], nil, true)
    tip:Hint("click", L["switch, or /fal pro on|off"]):Show()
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
  if dockGear then gear:SetParent(parent); help:SetParent(parent); opts.placeGear(gear, help) end

  -- Net worth (the character picked in Filters, else the account; the Ledger page's Net worth TOTAL: cash, items and
  -- auctions after the AH cut, gold in the mailbox), docked left of the cog in the window's title bar. Click: the
  -- Ledger page's chart on Net worth.
  local gold = CreateFrame("Button", nil, gear:GetParent())
  gold:SetHeight(20)
  gold.text = S.Text(gold, S.FONT_SMALL, "RIGHT", C.text)
  gold.text:SetPoint("RIGHT", gold, "RIGHT", 0, 0)
  gold:SetScript("OnClick", function() view:SetPage("ledger", "worth") end)
  gold:SetScript("OnEnter", function(self)
    self.text:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
    local w = self.worth
    if not w then return end
    local tip = S.Tip(self, "ANCHOR_BOTTOMLEFT")
    if not tip then return end
    tip:Title(UI.state.char or L["All characters"])
    tip:Data(L["Net worth"], A.Util.Coins(w.value, true))
    tip:Data(L["Cash"], A.Util.Coins(w.gold, true))
    tip:Data(L["Items and postings"], A.Util.Coins(w.items, true))
    if w.mail > 0 then tip:Data(L["Gold in the mailbox"], A.Util.Coins(w.mail, true)) end
    tip:Hint("click", L["your net worth over time"]):Show()
  end)
  gold:SetScript("OnLeave", function(self)
    self.text:SetTextColor(C.text[1], C.text[2], C.text[3])
    if GameTooltip then GameTooltip:Hide() end
  end)
  gold:Hide()
  view.gold = gold
  if dockGear and opts.placeGold then opts.placeGold(gold) end
  local function refreshGold(db, now)
    local w -- summed as the Ledger page's Net worth TOTAL: same characters, same realm
    for _, d in ipairs(A.Wallet.PerChar(db, UI.state.char, now, UI.Extra().realm)) do
      w = w or { value = 0, gold = 0, items = 0, mail = 0 }
      w.value, w.gold, w.items, w.mail = w.value + d.value, w.gold + d.gold, w.items + d.items, w.mail + (d.mail or 0)
    end
    gold.worth = w
    gold.text:SetTextColor(C.text[1], C.text[2], C.text[3])
    gold.text:SetText(w and A.Util.CoinsShort(w.value) or "")
    local fs = gold.text
    gold:SetWidth(math.ceil((fs.GetUnboundedStringWidth or fs.GetStringWidth)(fs) or 0) + 2)
    gold:SetShown(dockGear and w ~= nil and view.page ~= "setup")
  end

  -- Filters: character and auction house in one menu, the sections split by a divider. Only the current realm's
  -- characters are listed (every page shows the realm, or ruleset, you are logged in to), and only the auction
  -- houses within reach: the factions' own AHs (just the picked character's) and Blackwater.
  local AH_LABEL = UI.AH_LABEL
  local filters = S.Button(nav, L["Filters"], 70, nil, function(self)
    UI.OpenMenu(self, function(_, root)
      local db, realm = A.DB.Get(), A.Util.Ruleset()
      root:CreateTitle(L["Character"])
      root:CreateRadio(L["All characters"], function() return not UI.state.char end,
        function() UI.state.char = nil; UI.ChangedNow() end)
      for _, c in ipairs(Q.Chars(db, realm)) do
        root:CreateRadio(c, function() return UI.state.char == c end,
          function() UI.state.char = c; UI.ChangedNow() end)
      end
      root:CreateDivider()
      root:CreateTitle(L["Auction house"])
      root:CreateRadio(L["All available"], function() return not UI.state.ah end,
        function() UI.state.ah = nil; UI.ChangedNow() end)
      for _, k in ipairs(Q.AuctionHouses(db, realm, UI.state.char)) do
        root:CreateRadio(AH_LABEL[k], function() return UI.state.ah == k end,
          function() UI.state.ah = k; UI.ChangedNow() end)
      end
    end)
  end)
  -- As wide as its label, which grows to "Filters (2)" with both picked and with the text size.
  S.FitWidth(filters, 70)
  view.filters = filters
  -- As wide as its longest label ("Filters (2)"), so the count is never cut off and a filter pick never reflows the nav.
  -- Measured again on the next frame and on show, as S.FitWidth does: the game can report a label short before its
  -- font is ready.
  local function fitFilters()
    local fs, cur, w = filters.fs, filters:GetText(), 0
    for _, text in ipairs({ L["Filters"], L["Filters (%s)"]:format(2) }) do
      fs:SetText(text)
      w = math.max(w, fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth() or 0)
    end
    filters:SetText(cur)
    filters:SetWidth(math.max(70, math.ceil(w) + 16))
  end
  local function refitFilters()
    fitFilters()
    if C_Timer and C_Timer.After then C_Timer.After(0, fitFilters) end
  end
  S.OnTextSize(refitFilters)
  filters:HookScript("OnShow", fitFilters)
  refitFilters()

  -- The global range: one dropdown named after the current range lists every range, in both modes. It is as wide as
  -- the longest name, so a pick never reflows the nav.
  local function pickRange(r) return function() UI.SetRange(r.key); UI.ChangedNow() end end
  local RANGE_DROP_GAP = 4 -- the dropdown sits right beside Filters: the two read as one pair of controls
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

  -- Shopping list, a button in the theme's style (the frame, height, hover and pressed look of Filters and the range)
  -- at the right end of the nav row in both modes, opens or closes the Shopping list window (UI/ShoppingList.lua, also
  -- /fal shopping). Shown while the shopping module is on. It carries the auctioneer's coin stack, the client's
  -- minimap tracking icon, drawn on the button's own face; an icon, not a label: the Goblinomics row keeps every tab
  -- at the default width.
  local SHOP_W, SHOP_GAP = 28, 3 -- at the default width the Goblinomics row keeps about 24 px to spare on pages with Filters
  local shop = S.Button(nav, "", SHOP_W, nil, function()
    local w = UI.ShoppingFrame and UI.ShoppingFrame()
    if w and w:IsShown() then UI.CloseShopping() else UI.OpenShopping() end
  end)
  shop.icon = shop:CreateTexture(nil, "OVERLAY")
  shop.icon:SetTexture("Interface\\Minimap\\Tracking\\Auctioneer")
  -- the icon follows the theme's button height and sinks with the button while it is pressed
  local function placeShopIcon()
    local s = math.max(10, (shop:GetHeight() or 22) - 6)
    local d = shop.down and shop.mode ~= "flat" and 1 or 0
    shop.icon:SetSize(s, s)
    shop.icon:ClearAllPoints()
    shop.icon:SetPoint("CENTER", shop, "CENTER", d, -d)
  end
  shop:HookScript("OnSizeChanged", placeShopIcon)
  shop:HookScript("OnMouseDown", placeShopIcon)
  shop:HookScript("OnMouseUp", placeShopIcon)
  placeShopIcon()
  shop:SetScript("OnEnter", function(self)
    local tip = S.Tip(self, "ANCHOR_BOTTOMLEFT")
    if tip then
      local db = A.DB.ready and A.DB.Get()
      local n = db and A.Shopping.Count(db) or 0
      local total = db and A.Shopping.TotalQty(db) or 0
      tip:Title(L["Ledger Shopping List"]):Line(n == 0 and L["The list is empty"] or n == 1 and L["1 item on the list"] or L["%d items on the list"]:format(n), "white")
      if total ~= n then tip:Line(L["%d to buy in all"]:format(total), "white") end
      tip:Hint("click", L["open it, or /fal shopping"]):Show()
    end
  end)
  shop:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  shop:Hide()
  view.shopBtn = shop
  -- The quantity to buy in all (99+ above 99; the tooltip has the exact numbers), at the button's corner; it pops when an
  -- item is added while the button is shown.
  -- The data hub tells us about every list change (Shopping's changed()); counting is O(1).
  shop.badge = S.CountBadge(shop)
  local function shopCount()
    return A.DB.ready and A.Shopping.TotalQty(A.DB.Get()) or 0
  end
  local function shopItems()
    return A.DB.ready and A.Shopping.Count(A.DB.Get()) or 0
  end
  local items = shopItems()
  local function syncShopBadge()
    local n, was = shopItems(), items
    items = n
    shop.badge:SetCount(shopCount())
    if n > was and shop:IsVisible() then shop.badge:Pop() end
  end
  A.Data.Subscribe(syncShopBadge)
  local fitNav
  local function gearDocked() return dockGear end

  -- The range control and Filters the current destination uses. Ledger mode shows both except on Bags; its tools
  -- (Crates) use what they use in Goblinomics.
  local function usesControls()
    if view.trade then return USES_RANGE[view.trade] or false, USES_FILTERS[view.trade] or false end
    if not A.Mode.Pro() then -- Bags and Level up have neither a range nor a filter
      local reports = view.page ~= "bags" and view.page ~= "help" and view.page ~= "levelup"
      return reports, reports
    end
    local reports = view.page ~= "settings" and view.page ~= "help" -- ledger pages opened by a link; Settings and Help use neither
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
      help:ClearAllPoints()
      help:SetPoint("RIGHT", gear, "LEFT", -2, 0)
      edge = help
    end
    if gobInNav then
      gob:ClearAllPoints()
      gob:SetPoint("RIGHT", edge, "LEFT", -8, 0)
      edge = gob
    end
    local showShop = A.Modules.On("shopping") and view.page ~= "setup"
    shop:SetShown(showShop)
    shop.badge:SetCount(shopCount())
    if showShop then
      shop:ClearAllPoints()
      if edge then shop:SetPoint("RIGHT", edge, "LEFT", -SHOP_GAP, 0)
      else shop:SetPoint("BOTTOMRIGHT", nav, "BOTTOMRIGHT", barNav and -6 or 0, barNav and 4 or 5) end
      edge = shop
    end
    filters:SetShown(showFilters)
    filters:ClearAllPoints()
    if edge then filters:SetPoint("RIGHT", edge, "LEFT", edge == shop and -SHOP_GAP or -6, 0)
    else filters:SetPoint("BOTTOMRIGHT", nav, "BOTTOMRIGHT", barNav and -6 or 0, barNav and 4 or 5) end
    rangeDrop:SetShown(showRange)
    rangeDrop:ClearAllPoints()
    if showFilters then rangeDrop:SetPoint("RIGHT", filters, "LEFT", -RANGE_DROP_GAP, 0)
    elseif edge then rangeDrop:SetPoint("RIGHT", edge, "LEFT", edge == shop and -SHOP_GAP or -6, 0)
    else rangeDrop:SetPoint("BOTTOMRIGHT", nav, "BOTTOMRIGHT", barNav and -6 or 0, barNav and 4 or 5) end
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
    local shown = {}
    for _, it in ipairs(ledgerItems) do
      local e = it.entry
      local on = not pro and has(e.page) and (not e.mod or A.Modules.On(e.mod)) and (e.mode ~= nil or UI.PageShown(e.key))
      if on then shown[#shown + 1] = it else e.tab:Hide() end
    end
    ledgerFlow:Set(shown)
    ledgerBar:SetShown(not pro)
    ledgerFlow.gap = barNav and 3 or 2
    tradeBar:SetShown(pro)
    tradeFlow.gap = barNav and 3 or 2
    gear:Restyle()
    arrangeRight(barNav)
    fitNav()
  end
  -- Either mode's row takes the width the controls on its right leave, and folds what does not fit into More.
  function fitNav()
    local flow = A.Mode.Pro() and tradeFlow or ledgerFlow
    local barNav = S.theme.nav == "raised"
    local w = nav:GetWidth() or 0
    local right = (barNav and 6 or 0) + 6 + (gearDocked() and 0 or gear:GetWidth() + help:GetWidth() + 2) + (gobInNav and gob:GetWidth() + 8 or 0)
    -- with the Shopping list button the row keeps 8 px from it instead of 12 (FAL-365: every tab still fits at 960)
    local margin = 12
    if shop:IsShown() then right = right + shop:GetWidth() + SHOP_GAP; margin = 8 end
    if filters:IsShown() then right = right + filters:GetWidth() + 6 end
    if rangeDrop:IsShown() then right = right + rangeDrop:GetWidth() + RANGE_DROP_GAP end
    local full = 0
    for _, it in ipairs(flow.items) do full = full + it.b:GetWidth() + flow.gap end
    full = math.max(0, full - flow.gap)
    local avail = w > 0 and w - (barNav and 6 or 0) - (view.navInset or 0) - margin - right or 0
    local tabsW = avail > 0 and math.min(full + 1, math.max(1, avail)) or nil
    local rowH = flow.more:GetHeight()
    for _, it in ipairs(flow.items) do rowH = math.max(rowH, it.b:GetHeight()) end
    -- the row sits on the nav's bottom edge
    flow:Fit(tabsW or 0, { x = (barNav and 6 or 0) + (view.navInset or 0), y = math.max(0, nav:GetHeight() - (barNav and 4 or 1) - rowH) })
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
  -- The pages' side inset grows with the view past PAD_FROM (0 up to it, pagePad from 32 px wider): the pages are laid
  -- out edge to edge for the default window (a 948 px view) and smaller ones; a wider one gives them room off the border.
  local PAD_FROM = 960
  local bodyPad
  local function placeBody(force)
    local pad = math.max(0, math.min(S.Metric("pagePad") or 0, math.floor(((f:GetWidth() or 0) - PAD_FROM) / 4)))
    if pad == bodyPad and not force then return end
    bodyPad = pad
    body:ClearAllPoints()
    body:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -(S.Metric("navH") + S.Metric("navGap")))
    body:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -pad, 0)
  end
  placeBody(true)
  f:HookScript("OnSizeChanged", function() placeBody() end)
  local built = { unpack(PAGES) }
  built[#built + 1] = SETTINGS
  built[#built + 1] = HELP
  built[#built + 1] = SETUP
  -- A page is built when it is first asked for (its first SetPage, or code that reaches into it: view.pages[key]), not
  -- with the window: most sessions open one or two of them. A page that cannot be built is logged once and stays absent.
  local defs, failed, building = {}, {}, {}
  local syncTrade -- defined below the page list; a page that fails to build takes its tab away
  for _, p in ipairs(built) do defs[p.key] = p end
  has = function(key) return defs[key] ~= nil and not failed[key] end
  setmetatable(view.pages, { __index = function(pages, key)
    local p = defs[key]
    if not p or failed[key] or building[key] then return nil end
    building[key] = true
    local ok, page = pcall(UI[p.make], body, ctx)
    building[key] = nil
    if ok and page then
      page.frame:SetAllPoints(p.full and f or body) -- Setup covers the nav row too
      page.frame:Hide()
      rawset(pages, key, page)
      return page
    end
    failed[key] = true
    UI.LogOnce("page-" .. key, "the " .. p.label .. " page could not be built: " .. tostring(page))
    if syncTrade then syncTrade(); layoutNav(S.theme) end
  end })
  function view:HasPage(key) return has(key) end
  -- The trading row: destinations whose page was built and whose module is on. Flow only shows the items it is given.
  syncTrade = function()
    local shown = {}
    for _, it in ipairs(tradeItems) do
      if has(it.page) and (not it.mod or A.Modules.On(it.mod)) then shown[#shown + 1] = it else it.b:Hide() end
    end
    tradeFlow:Set(shown)
  end
  syncTrade()
  layoutNav(S.theme) -- tabs only for pages that the mode and the modules show

  -- The page a view opens on: settings.defaultTab when it is a tab in the current mode, else the Ledger page.
  local function defaultPage()
    local want = UI.PageKey(UI.Settings().defaultTab)
    return has(want) and UI.PageTab(want) and want or "ledger"
  end

  local function titleFor(key)
    if view.trade then
      for _, d in ipairs(trade) do if d.key == view.trade then return ADDON_TITLE .. " - " .. d.label end end
    end
    for _, p in ipairs(built) do if p.key == key then return ADDON_TITLE .. " - " .. p.label end end
  end

  -- What the destination decides outside the page: the tab row's selection, the nav controls it uses, the title.
  -- view.trade is the Goldmaking tool shown (both modes) or, in Goblinomics, the trading page.
  function view:SyncChrome()
    self.trade = nil
    if self.page == "goldmaking" and rawget(self.pages, "goldmaking") then self.trade = UI.GoldMode(self.pages.goldmaking)
    elseif A.Mode.Pro() and self.tradeTabs[self.page] then self.trade = self.page end -- Ledger, Activity, Market, Bags, Stats
    for k, tab in pairs(self.tradeTabs) do tab:SetSelected(k == self.trade) end
    local sel = self.trade or self.page
    for k, tab in pairs(self.tabs) do tab:SetSelected(k == sel) end
    local setup = self.page == "setup"
    nav:SetShown(not setup)
    gear:SetShown(not setup)
    help:SetShown(not setup)
    if setup then gold:Hide() end
    arrangeRight(S.theme.nav == "raised")
    fitNav()
    local title = opts.onTitle and self.page and titleFor(self.page)
    if title then opts.onTitle(title) end
  end

  function view:SetPage(key, arg)
    key = UI.PageKey(key)
    local mod = A.Modules.ForPage(key)
    if mod and not A.Modules.On(mod) then return A.Modules.Tell(mod) end -- one chat line, the window stays where it is
    if not has(key) or not UI.PageShown(key) then return end
    -- a goldmaking tool whose module is off: the Ledger page stands in (the tool stays picked for when it is back on)
    if key == "goldmaking" and A.Mode.Pro() and not UI.GoldMode(self.pages.goldmaking) then
      key = "ledger"
    end
    -- Ledger mode opens the Goldmaking page on its Ledger-mode tools only (Crates)
    if key == "goldmaking" and not A.Mode.Pro() and not UI.LedgerTool(UI.GoldMode(self.pages.goldmaking)) then return end
    if not self.pages[key] then return end -- builds the page on its first visit
    if key ~= "settings" and key ~= "setup" and key ~= "help" then
      self.prev = key
      if not A.Mode.Pro() then self.accounting = key end -- where leaving Goblinomics goes back to
    end
    self.page = key
    if opts.onPage then opts.onPage(key) end
    if key == "bags" then self.pages.bags:Open(arg) end -- nil shows all ways; a way or item ID opens its list
    local open = {} -- the built pages, collected first: nothing below may build one while the table is walked
    for k, page in pairs(self.pages) do open[k] = page end
    for k, page in pairs(open) do page.frame:SetShown(k == key) end
    gear:SetSelected(key == "settings")
    help:SetSelected(key == "help")
    self:SyncChrome()
    if key == "stats" and arg then self.pages.stats.pendingSection = arg end -- Stats opens on that section
    if key == "ledger" and arg then self.pages.ledger:ShowChart(arg) end -- the Ledger page's chart: "gold" | "profit"
    if key == "market" and arg then self.pages.market:Select(arg) else self:Refresh() end
  end

  -- A trading destination (a view.tradeTabs key): a Goldmaking tool or Market. The tool is the page's own pick, so
  -- another view keeps its own.
  function view:SetTrade(key)
    for _, d in ipairs(trade) do
      if d.key == key and d.mod and not A.Modules.On(d.mod) then return A.Modules.Tell(d.mod) end
      if d.key == key and UI.PageShown(d.page) and has(d.page) then
        if d.mode then
          self.pages[d.page].focus = nil
          self.pages[d.page]:Pick(d.mode)
        end
        return self:SetPage(d.page)
      end
    end
  end

  -- Back from Settings (or Help) to the page that was open before.
  function view:CloseSettings()
    local back = self.prev and has(self.prev) and UI.PageShown(self.prev) and self.prev
    self:SetPage(back or (A.Mode.Pro() and "ledger") or self.accounting or defaultPage())
  end

  -- The page whose table Export writes (the one before Settings or Help while they are open) and its tab label.
  function view:ExportPage()
    local key = (self.page == "settings" or self.page == "help") and self.prev or self.page
    local page = self.pages[key]
    if not (page and page.Export) then return end
    for _, p in ipairs(PAGES) do if p.key == key then return page, p.label end end
    return page, key
  end

  function view:Export()
    local page = self:ExportPage()
    if not page then return end
    local csv = page:Export()
    if csv then UI.ShowExport(csv) end
  end

  -- Data changes (a loot, a sale, a posting, a mail) can come every frame; the page rebuilds for them at most every
  -- UI.DATA_REFRESH seconds, and the last change always shows (view.dirty marks a change nobody has shown yet, so the
  -- trailing refresh runs only if no refresh came in between). Showing the window, a page, a filter, the skin and
  -- UI.ChangedNow (range, character and AH picks) refresh at once. (tests/ui_smoke.lua sets the interval to 0, so a
  -- test sees a change at the next frame.)
  local refreshedAt, pending, seenNow = -math.huge, false, UI.nowStamp
  function view:Refresh()
    if not f:IsVisible() then self.dirty = true; return end -- a closed window does no work; OnShow refreshes it
    self.dirty = false
    refreshedAt = GetTime()
    if not A.DB.ready then return end
    local db = A.DB.Get()
    local range = UI.Range()
    rangeDrop:SetText((rangeLabel(range)))
    if UI.state.ah then -- an auction house the picked character cannot reach is dropped
      local reach = false
      for _, k in ipairs(Q.AuctionHouses(db, A.Util.Ruleset(), UI.state.char)) do reach = reach or k == UI.state.ah end
      if not reach then UI.state.ah = nil end
    end
    local n = (UI.state.char and 1 or 0) + (UI.state.ah and 1 or 0)
    filters:SetText(n > 0 and L["Filters (%s)"]:format(n) or L["Filters"])
    local filtersW = filters:GetWidth()
    filters.fit()
    if filters:GetWidth() ~= filtersW then fitNav() end -- the Goblinomics trading row takes what is left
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
    placeBody(true)
    view:Refresh() -- pages recolour their rows and text; a hidden view does it when shown
  end)
  f:SetScript("OnShow", function() view:Refresh() end)
  local function changed()
    local now = seenNow ~= UI.nowStamp -- a pick that changes what the page shows: no waiting
    seenNow = UI.nowStamp
    if not f:IsVisible() then view.dirty = true; return end
    if now then view:Refresh(); return end
    view.dirty = true
    if pending then return end
    local wait = refreshedAt + UI.DATA_REFRESH - GetTime()
    if wait <= 0 or not (C_Timer and C_Timer.After) then view:Refresh(); return end
    pending = true
    C_Timer.After(wait, function()
      pending = false
      if view.dirty then view:Refresh() end
    end)
  end
  A.Data.Subscribe(changed)
  -- Pages also read prices (History.Stamp: an Auctionator scan, the recorder's candles) and the market day
  -- (Market.DayOf: 7d changes, confidence); neither changes a record, so both refresh the shown page like a data change.
  A.History.OnBump(changed)
  local function atNextDay()
    local M, now = A.Market, time()
    local day0 = M.Day0()
    C_Timer.After(M.DayStart(M.DayOf(now, day0) + 1, day0) - now + 1, function() changed(); atNextDay() end)
  end
  if C_Timer and C_Timer.After then atNextDay() end
  -- Mode switch: the nav, the box and the page follow. The page stays when it is a tab in the new mode too (Ledger,
  -- Activity, Bags, Stats, Market, Crates) or no tab at all (Settings, Help); a page that is no tab in the new mode (Plan
  -- and the other tools going to Ledger mode) goes to the Ledger page. Notifications that do not change the mode do nothing.
  local function tabHere(key) -- the Goldmaking page is a Ledger-mode tab while it shows a Ledger-mode tool
    if key == "goldmaking" and not A.Mode.Pro() then return UI.LedgerTool(UI.GoldMode(rawget(view.pages, "goldmaking"))) end
    return UI.PageTab(key)
  end
  local function applyMode()
    local pro = A.Mode.Pro()
    gob:SetChecked(pro)
    if pro == view.pro then return end
    view.pro = pro
    layoutNav(S.theme)
    local p = view.page
    if view.accounting and not tabHere(view.accounting) then view.accounting = nil end
    if p and p ~= "settings" and p ~= "help" and p ~= "setup" and not tabHere(p) then
      view:SetPage("ledger") -- no tab in this mode: the Ledger page
    else
      if view.prev and not tabHere(view.prev) then view.prev = nil end -- Settings: its back button goes to the ledger page
      if view.page then view:Refresh() end -- the page stays: the mode's default range and the Ledger tools card follow
    end
    view:SyncChrome()
  end
  A.Mode.Subscribe(applyMode)
  applyMode()
  -- A module switched: the tabs follow at once; a page that is now off hands over to the Ledger page in Goblinomics
  -- (the default page in Ledger mode); so does a Goldmaking tool that is now off (SetPage).
  A.Modules.Subscribe(function()
    syncTrade()
    layoutNav(S.theme)
    if view.page and view.page ~= "settings" and not UI.PageShown(view.page) then
      view:SetPage(A.Mode.Pro() and "ledger" or defaultPage())
    elseif view.page == "goldmaking" and A.Mode.Pro() and not UI.GoldMode(view.pages.goldmaking) then
      view:SetPage("goldmaking")
    end
    if view.prev and not UI.PageShown(view.prev) then view.prev = nil end
    if view.accounting and not UI.PageShown(view.accounting) then view.accounting = nil end
    view:SyncChrome()
  end)
  if not view.page then view:SetPage(defaultPage()) end
  return view
end
