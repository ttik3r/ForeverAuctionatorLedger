-- Side panel docked to the right edge of the Auction House window: today's net, open postings and
-- the latest activity. Its own frame on UIParent, anchored to the AH frame (the AH frame is only
-- read and hooked, never written to). Built from Blizzard's ButtonFrameTemplate like the AH window (flat skin panel when the template is missing).
-- Closed with its X: a Ledger tab at the right end of the AH window's tab row (or /agb panel),
-- brings it back; switched off with the Auction House panel module (its card in Settings > Selling).
-- The header over the tabs is the AH summary only, as label/value rows (Today: the net and the sales; Listed: the
-- open auctions and how many end within 2h); nothing in it follows an item. An Undercut tab (read-only list of your
-- auctions against the current lowest price, with time left; data Ledger/PanelHints.lua) and a Recent tab sit beside
-- the others. A Bags tab (both modes,
-- with the Bags module) lists the bag sell advisor (Ledger/SellAdvisor.lua: each bag item grouped by its best way to
-- sell, AH, vendor or disenchant, with totals; built in batches, rebuilt debounced on bag changes while shown; the
-- list itself is UI/BagsList.lua; the window's Bags page, UI/BagsColumns.lua, draws the same data as columns).
-- Goblinomics mode adds a tab per Goldmaking tool (UI.GOLD_MODES, each with its module on): Plan, Sniper,
-- Crafts, Disenchant and Vendor list the rows of the window's Goldmaking page (UI.sniperPage, built hidden when
-- needed), with a button that puts them on the tool's Auctionator shopping list (Sniper and Plan also get Scan). With the
-- Sniper module on, it also adds Mass buy (UI/MassBuyPane.lua): an item, a quantity and a price range, bought one press
-- per purchase step through the Sniper (Ledger/MassBuy.lua).
-- The tabs are icon tabs down the panel's right edge (spellbook-style, named on hover), Bags first and selected when
-- the panel first opens; the header over the list names the selected one. A smaller ribbon by the X (with the Shopping
-- list module) swaps the list for the Ledger's shopping list (Ledger/Shopping.lua) and back (AGB-411): its rows search the
-- item, right-click is the item menu (take it off there), Search on AH and Clear under them; quantities are set in the
-- Shopping list window.
-- Row clicks: search the item on the AH (Auctionator's Shopping tab; a craft searches its materials; an expired or
-- cancelled posting or an Undercut auction with the item in the bags goes to Auctionator's Selling tab instead, Alt-click
-- searches), shift-click puts it on the tab's shopping list, ctrl-click opens it in the window (Market). The Bags tab's
-- click puts the item up for sale (UI/BagsList.lua). The panel is for buying, selling and shopping lists; the window is
-- always the secondary action.
local A = AGB
local UI = A.UI
local S = UI.Skin
local C = S.C
local Q, U = A.Query, A.Util

local PANEL_W, GAP = 250, 0
local MAX_ROWS, ROW_H = 30, 34
local BTN_H = 22
local LIST_NAME = UI.AH_LIST_NAME -- Auctionator list of the Recent and Undercut rows shift-clicked

-- Blizzard-style colours, fixed so the panel reads like the Auction House whatever the addon skin.
local KIND = {
  sold = { A.L["Sold"], "|cff40ff40" }, bought = { A.L["Bought"], "|cff69ccf0" }, posted = { A.L["Posted"], "|cffffd100" },
  expired = { A.L["Expired"], "|cff9d9d9d" }, cancelled = { A.L["Cancelled"], "|cffff6060" },
}
local GREEN, RED, GREY, WHITE = "|cff40ff40", "|cffff4040", "|cff9d9d9d", "|cffffffff"
local YELLOW, ORANGE, PURPLE = "|cffffd100", "|cffff8040", "|cffa335ee"

local panel, failed
local dismissed, hooked = false, false
local tab = "bags" -- "bags" | "recent" | "undercut" | "shopping" | a Goldmaking tool key (UI.GOLD_MODES: "plan", "snipe", ...)
local back -- the tab the Ledger Shopping list replaced: its ribbon brings it back
local TOOLS -- Goldmaking tool tabs by key, below

local function ahFrame() return type(AuctionHouseFrame) == "table" and AuctionHouseFrame or nil end

local function fs(parent, font, justify)
  local t = parent:CreateFontString(nil, "OVERLAY", font)
  if justify then t:SetJustifyH(justify) end
  return t
end

-- Frame in the AH's own template (gold-trimmed, parchment inset, title bar, close button); the
-- addon's flat panel when the client has no such template. Returns frame, content inset.
local function newFrame()
  local ok, f = pcall(CreateFrame, "Frame", nil, UIParent, "ButtonFrameTemplate")
  if ok and f then
    if ButtonFrameTemplate_HidePortrait then pcall(ButtonFrameTemplate_HidePortrait, f) end
    if f.SetTitle then f:SetTitle("Ledger") end
    local inset = f.Inset
    if inset then
      inset:ClearAllPoints()
      inset:SetPoint("TOPLEFT", f, "TOPLEFT", 4, -26)
      inset:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -6, 28)
    else
      inset = f
    end
    if f.CloseButton then
      f.CloseButton:SetScript("OnClick", function() dismissed = true; UI.UpdateAHPanel() end)
    end
    return f, inset
  end
  f = S.Panel(UIParent, { title = A.L["Ledger"], tex = true })
  local inset = CreateFrame("Frame", nil, f)
  inset:SetPoint("TOPLEFT", f, "TOPLEFT", 4, -26)
  inset:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -4, 30)
  local okc, close = pcall(CreateFrame, "Button", nil, f, "UIPanelCloseButton")
  -- the AH helper panel keeps its fixed Classic look (Fixed Blizzard Rule): 22 x 20 whatever the skin, only when the stock close button is missing
  if not okc then close = S.Button(f, "x", 22, 20) end
  close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -2)
  close:SetScript("OnClick", function() dismissed = true; UI.UpdateAHPanel() end)
  f.CloseButton = close
  return f, inset
end

-- "Open Ledger": a tab hanging under the panel in the row of the AH's own tabs (Buy, Sell, Auctionator...),
-- in the AH tab template; a plain button inside the panel's bottom edge when no tab template exists.
local TAB_W = PANEL_W - 12
local function newOpenTab(f)
  for _, tpl in ipairs({ "AuctionHouseFrameDisplayModeTabTemplate", "PanelTabButtonTemplate" }) do
    local ok, t = pcall(CreateFrame, "Button", nil, f, tpl)
    if ok and t then
      t.isTab = true
      t:SetText(A.L["Open Ledger"])
      local function size(self)
        if PanelTemplates_TabResize then pcall(PanelTemplates_TabResize, self, 0, TAB_W) else self:SetWidth(TAB_W) end
        if PanelTemplates_DeselectTab then pcall(PanelTemplates_DeselectTab, self) end
      end
      t:SetScript("OnClick", function() UI.Toggle() end)
      t:HookScript("OnShow", size)
      size(t)
      return t
    end
  end
  local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  b:SetHeight(BTN_H)
  b:SetText(A.L["Open Ledger"])
  b:SetScript("OnClick", function() UI.Toggle() end)
  return b
end

-- Tab tops line up with the AH's first tab (its offset under the AH frame), else just under the panel.
local function placeOpenTab(f, ah)
  local t = f.open
  t:ClearAllPoints()
  if not t.isTab then
    t:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 6, 4)
    t:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -6, 4)
    return
  end
  local dy = 1
  local first = ah and ((ah.Tabs and ah.Tabs[1]) or _G[(ah.GetName and ah:GetName() or "") .. "Tab1"])
  if first and first.GetTop and first:GetTop() and ah:GetBottom() then
    dy = (first:GetTop() * first:GetEffectiveScale() - ah:GetBottom() * ah:GetEffectiveScale()) / t:GetEffectiveScale()
  end
  t:SetPoint("TOP", f, "BOTTOM", 0, dy)
end

local function pickTab(key)
  tab = key
  if key == "bags" then A.SellAdvisor.Scan() end
  UI.RefreshAHPanel()
end

-- Side tab: a square icon tab hanging off the panel's right edge, in the spellbook's skill line tab art; the hover
-- names it. TAB_INFO: icon and what the tab lists (the hover and the header over the list).
local SIDE_TAB, SIDE_GAP, SIDE_TOP, SHOP_TAB = 32, 6, 36, 20
local TAB_INFO = {
  recent = { "Interface\\Icons\\INV_Misc_PocketWatch_01", A.L["Sales, buys, postings"] },
  undercut = { "Interface\\Icons\\Misc_ArrowDown", A.L["Open postings"] },
  bags = { "Interface\\Icons\\INV_Misc_Bag_08", A.L["Sell advice"] },
  plan = { "Interface\\Icons\\INV_Scroll_03", A.L["Buys and crafts"] },
  snipe = { "Interface\\Icons\\Ability_Hunter_SniperShot", A.L["Below market value"] },
  crafts = { "Interface\\Icons\\Trade_BlackSmithing", A.L["Crafts that pay"] },
  de = { "Interface\\Icons\\Spell_Holy_RemoveCurse", A.L["Gear worth more disenchanted"] },
  vendor = { "Interface\\Icons\\INV_Misc_Coin_01", A.L["AH items a vendor pays more for"] },
  crates = { "Interface\\Icons\\INV_Crate_01", A.L["Cheapest fill per Favor"] },
  massbuy = { "Interface\\Icons\\INV_Misc_Bag_10_Blue" }, -- no description: the pane writes the run's state on that line
  shopping = { "Interface\\Minimap\\Tracking\\Auctioneer", A.L["Show the Ledger Shopping List in this panel; click again to go back"] },
  gob = { UI.GOBLIN },
}
-- size: the tab's side, SIDE_TAB unless given; the art scales with it.
local function newSideTab(f, key, text, size)
  size = size or SIDE_TAB
  local info = TAB_INFO[key] or {}
  local b = CreateFrame("Button", nil, f)
  b:SetSize(size, size)
  local bg = b:CreateTexture(nil, "BACKGROUND")
  bg:SetTexture("Interface\\SpellBook\\SpellBook-SkillLineTab")
  bg:SetSize(2 * size, 2 * size)
  bg:SetPoint("TOPLEFT", b, "TOPLEFT", -3 * size / SIDE_TAB, 11 * size / SIDE_TAB)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetAllPoints(b)
  b.icon:SetTexture(info[1] or "Interface\\Icons\\INV_Misc_QuestionMark")
  b.sel = b:CreateTexture(nil, "OVERLAY")
  b.sel:SetTexture("Interface\\Buttons\\CheckButtonHilight")
  b.sel:SetBlendMode("ADD")
  b.sel:SetAllPoints(b)
  b.sel:Hide()
  b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
  b.key, b.text, b.desc = key, text, info[2]
  b:SetScript("OnClick", function(self) pickTab(self.key) end)
  b:SetScript("OnEnter", function(self)
    local tip = S.Tip(self, "ANCHOR_RIGHT")
    if not tip then return end
    tip:Title(self.text)
    if self.desc then tip:Line(self.desc, "white", true) end
    tip:Show()
  end)
  b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  return b
end

local nameOf = UI.RecordItemName
local function listOf() return (TOOLS[tab] and TOOLS[tab].list) or LIST_NAME end

-- Shift-click: the row's shopping list entries (a craft: its missing materials) onto the tab's list.
local function addToList(e)
  local H = A.History
  if not H.CanCreateShoppingList() then return A.Print(A.L["Auctionator Lists are not available"]) end
  local name = nameOf(e)
  -- Recent and Undercut rows go on by name; a tool row only with its own entry (max price, quantity)
  local specs = e.specs or { e.spec or (not TOOLS[tab] and name and { searchString = name, isExact = true }) or nil }
  if #specs == 0 then return A.Print(A.L["Nothing to add"]) end
  local list, n, err = listOf(), 0, nil
  for _, spec in ipairs(specs) do
    local ok, why = H.AddToShoppingList(list, spec)
    if ok then n = n + 1 else err = why end
  end
  if n == 0 then return A.Print(A.L["Auctionator List not saved: %s"]:format(tostring(err))) end
  A.Print(A.L["Added %s to \"%s\""]:format(
    e.specs and A.L["%d materials of %s"]:format(n, name or "?") or (name or "?"), list))
end

-- Sell-side rows: an expired or cancelled posting on Recent, an Undercut auction. Their item is wanted back on the AH, so
-- while some of it is in the bags a click puts it up for sale (Auctionator's Selling tab) instead of searching.
local function sellsOnClick(e)
  if not e.itemID then return false end
  if not (tab == "undercut" or (tab == "recent" and (e.kind == "expired" or e.kind == "cancelled"))) then return false end
  return A.History.InBags(e.itemID)
end

-- Click: a sell-side row with the item in the bags puts it up for sale (Alt-click: search instead); every other row searches
-- the item (a craft: its materials) on the AH. Shift-click: the shopping list; Ctrl-click: the Ledger window. A click that
-- cannot do its job says why in the chat; it never opens the window.
local function rowClick(self, button)
  local e = self.e
  if not e then return end
  if button == "RightButton" then
    if e.itemID then
      if GameTooltip then GameTooltip:Hide() end
      UI.OpenItemMenu(self, e.itemID, nameOf(e))
    end
    return
  end
  if UI.TakeItemClick(e.link) or UI.TakeItemClick(e.itemID) then return end -- an item box with focus takes it
  if IsControlKeyDown and IsControlKeyDown() then
    if e.itemID then UI.OpenItem(e.itemID) else UI.OpenPage("activity") end
    return
  end
  if IsShiftKeyDown and IsShiftKeyDown() and tab ~= "shopping" then return addToList(e) end
  if not (IsAltKeyDown and IsAltKeyDown()) and sellsOnClick(e) then
    local ok, why = A.History.SellItem(e.itemID)
    if not ok then A.Print(A.L["can't put it up for sale: %s"]:format(tostring(why))) end
    return
  end
  local name = nameOf(e)
  local names = e.search or (name and { name })
  if not (names and #names > 0) then return A.Print(A.L["item name not loaded"]) end
  local ok, why = A.History.SearchExact(names)
  if not ok then A.Print(A.L["can't search the AH: %s"]:format(tostring(why))) end
end

local function rowEnter(self)
  local e = self.e
  if not e then return end
  local tip = S.Tip(self, "ANCHOR_LEFT")
  if not tip then return end
  local shown = e.link and A.Tooltip.OwnRow(GameTooltip.SetHyperlink, GameTooltip, e.link)
  if not shown then tip:Title(nameOf(e) or "?") end
  if e.note or (e.adviceLines and #e.adviceLines > 0) then tip:Gap() end
  if e.note then tip:Line(e.note, nil, true) end
  for _, line in ipairs(e.adviceLines or {}) do tip:Line(line, nil, true) end
  local search = e.search and A.L["search the AH for %s"]:format(e.what or A.L["its materials"]) or A.L["search the AH"]
  if sellsOnClick(e) then
    tip:Hint("click", A.L["put it up for sale in Auctionator"])
    tip:Hint("alt", search)
  else
    tip:Hint("click", search)
  end
  if (e.specs or e.spec or not TOOLS[tab]) and tab ~= "shopping" then
    tip:Hint("shift", A.L["add %s to the Auctionator List \"%s\""]:format(e.specs and (e.what or A.L["its missing materials"]) or A.L["it"], listOf()))
  end
  tip:Hint("ctrl", A.L["open it in the Ledger"])
  if e.itemID then tip:Hint("right", A.L["open the item menu"]) end
  tip:Show()
end

-- A row's two lines (item name and time; what it is and its amount) or, on the Undercut tab once a scan judged an
-- auction, three: the third line is the deposit a cancel loses, the advice and the Leave it up button (AGB-564).
local ICON_W = 36 -- left edge of the texts: the icon's 6 px, its 24 px and a gap of 6
local function layoutRow(r, three)
  if r.three == three then return end
  r.three = three
  r.name:ClearAllPoints()
  r.kind:ClearAllPoints()
  r.amount:ClearAllPoints()
  r.detail:ClearAllPoints()
  r.name:SetPoint("RIGHT", r.ago, "LEFT", -4, 0)
  r.kind:SetPoint("RIGHT", r.amount, "LEFT", -4, 0) -- a long second line (a craft's materials) truncates before the amount
  if three then
    r.name:SetPoint("TOPLEFT", r, "TOPLEFT", ICON_W, -3)
    r.kind:SetPoint("LEFT", r, "LEFT", ICON_W, 0)
    r.amount:SetPoint("RIGHT", r, "RIGHT", -6, 0)
    r.detail:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", ICON_W, 3)
    r.detail:SetPoint("RIGHT", r.skip, "LEFT", -4, 0)
  else
    r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 6, -1)
    r.kind:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 6, 0)
    r.amount:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -6, 3)
  end
end

-- The tooltip lines of an undercut row: the deposit a cancel loses, then what to do and why (Advise in PanelHints).
local function depositLine(r)
  if not r.depositLost then return nil end
  return (r.depositSource == "recorded" and A.L["A cancel loses the %s deposit."]
    or A.L["A cancel loses about %s of deposit (estimated)."]):format(U.CoinsShort(r.depositLost))
end

local function adviceLine(r)
  local a = r.advice
  if not a then return A.L["No advice yet: not enough sales or price data for this item."] end
  if a.action == "repost" then
    return A.L["Cancel & repost at %s: expected %s more than leaving it up, over %s of deposits."]:format(
      U.CoinsShort(a.newUnit), U.CoinsShort(math.floor(a.gain + 0.5)), U.CoinsShort(a.cost))
  end
  return A.L["Leave it up: reposting at %s is expected to earn %s more, not over %s of deposits."]:format(
    U.CoinsShort(a.newUnit), U.CoinsShort(math.max(0, math.floor(a.gain + 0.5))), U.CoinsShort(a.cost))
end

-- Leave it up: the auction stays; Cancel undercut passes over it until the next scan (a second press puts it back).
local SKIP_ICON = "Interface\\Buttons\\UI-GroupLoot-Pass-Up"
local function skipClick(self)
  local e = self:GetParent().e
  if not (e and e.skipID) then return end
  A.UndercutScan.Skip(e.skipID, not e.skipped)
  UI.RefreshAHPanel()
end

local function skipEnter(self)
  local e = self:GetParent().e
  if not (e and e.skipID) then return end
  local tip = S.Tip(self, "ANCHOR_LEFT")
  if not tip then return end
  tip:Title(e.skipped and A.L["Put it back"] or A.L["Leave it up"])
  tip:Line(A.L["Cancel undercut passes over this auction until the next scan."], "white", true)
  tip:Show()
end

-- The Scan button's label: progress while a scan runs, what holds it up, Rescan once it is done.
local function scanLabel()
  local st = A.Sniper.Status()
  if st.running then
    if st.throttled then return A.L["Throttled"] end
    if st.awaiting then return A.L["Waiting..."] end
    return A.L["Scan %d/%d"]:format(st.index, st.total)
  end
  return st.done and A.L["Rescan"] or A.L["Scan"]
end

-- The Undercut scan button's label, the same way.
local function undercutScanLabel()
  local st = A.UndercutScan.Status()
  if st.running then
    if st.throttled then return A.L["Throttled"] end
    if st.awaiting then return A.L["Waiting..."] end
    return A.L["Scan %d/%d"]:format(st.index, st.total)
  end
  return st.done and A.L["Rescan"] or A.L["Undercut scan"]
end

local function build()
  local f, inset = newFrame()
  f.inset = inset
  f:SetWidth(PANEL_W)
  f:SetFrameStrata("HIGH")
  f:EnableMouse(true)
  f:SetClampedToScreen(true)
  f:Hide()
  f.rows, f.events = {}, {}

  -- the header: two label/value rows. The labels are muted and share one column, as wide as the longer label in the
  -- player's language (UI.RefreshAHPanel sets it), so the values line up and nothing wraps.
  f.todayLabel = fs(inset, "GameFontDisableSmall", "LEFT")
  f.todayLabel:SetPoint("TOPLEFT", inset, "TOPLEFT", 8, -8)
  f.todayLabel:SetWordWrap(false)
  f.todayLabel:SetText(A.L["Today"])
  f.onAHLabel = fs(inset, "GameFontDisableSmall", "LEFT")
  f.onAHLabel:SetPoint("TOPLEFT", f.todayLabel, "BOTTOMLEFT", 0, -4)
  f.onAHLabel:SetWordWrap(false)
  f.onAHLabel:SetText(A.L["Listed"])
  f.today = fs(inset, "GameFontHighlightSmall", "LEFT")
  f.today:SetPoint("TOPLEFT", f.todayLabel, "TOPRIGHT", 8, 0)
  f.today:SetPoint("RIGHT", inset, "RIGHT", -8, 0)
  f.today:SetWordWrap(false)
  f.onAH = fs(inset, "GameFontHighlightSmall", "LEFT")
  f.onAH:SetPoint("TOPLEFT", f.onAHLabel, "TOPRIGHT", 8, 0)
  f.onAH:SetPoint("RIGHT", inset, "RIGHT", -8, 0)
  f.onAH:SetWordWrap(false)
  local rule = inset:CreateTexture(nil, "ARTWORK")
  rule:SetHeight(1)
  rule:SetColorTexture(1, 0.82, 0, 0.35)
  rule:SetPoint("TOPLEFT", f.onAHLabel, "BOTTOMLEFT", -4, -6)
  rule:SetPoint("RIGHT", inset, "RIGHT", -4, 0)
  f.rule = rule

  -- Side tabs down the panel's right edge, one per shown tab (laid out in applyMode); the header over the list names
  -- the selected one.
  f.tabs = {}
  local defs = { { "bags", A.L["Bags"] }, { "recent", A.L["Recent"] }, { "undercut", A.L["Undercut"] } }
  for _, m in ipairs(UI.GOLD_MODES or {}) do defs[#defs + 1] = m end
  defs[#defs + 1] = { "massbuy", A.L["Mass buy"] }
  for i, d in ipairs(defs) do f.tabs[i] = newSideTab(f, d[1], d[2]) end
  -- the shopping list ribbon: a smaller side tab level with the X
  f.shopTab = newSideTab(f, "shopping", A.L["Ledger Shopping List"], SHOP_TAB)
  f.shopTab:SetPoint("TOPLEFT", f, "TOPRIGHT", 0, -4)
  f.shopTab:SetScript("OnClick", function()
    if tab == "shopping" then pickTab(back or "bags") else back = tab; pickTab("shopping") end
  end)
  f:SetClampRectInsets(0, SIDE_TAB, 0, 0) -- the clamp covers the tabs too
  local sec = CreateFrame("Frame", nil, f)
  sec:SetHeight(14)
  sec:SetPoint("TOPLEFT", rule, "BOTTOMLEFT", 4, -3)
  sec:SetPoint("RIGHT", inset, "RIGHT", -8, 0)
  sec.name = fs(sec, "GameFontNormalSmall", "LEFT")
  sec.name:SetPoint("LEFT", sec, "LEFT", 0, 0)
  sec.name:SetWordWrap(false)
  sec.desc = fs(sec, "GameFontDisableSmall", "RIGHT")
  sec.desc:SetPoint("RIGHT", sec, "RIGHT", 0, 0)
  sec.desc:SetPoint("LEFT", sec.name, "RIGHT", 6, 0)
  sec.desc:SetWordWrap(false)
  f.section = sec

  -- The Goblinomics switch: the goblin logo (the main window's switch) as a side tab the Shopping list tab's size, at
  -- the bottom of the right edge. In colour while Goblinomics is on, grey in Ledger mode (no glow); the nav, Settings
  -- and /agb pro show the same state. applyMode sets it (f.gob:SetChecked).
  local gob = newSideTab(f, "gob", A.L["Goblinomics"], SHOP_TAB)
  gob:SetPoint("BOTTOMLEFT", f, "BOTTOMRIGHT", 0, 4)
  gob:SetScript("OnClick", function() A.Mode.Set(not A.Mode.Pro()) end)
  gob:SetScript("OnEnter", function(self)
    local tip = S.Tip(self, "ANCHOR_RIGHT")
    if not tip then return end
    tip:Title(self.checked and A.L["Goblinomics on"] or A.L["Goblinomics off"])
    tip:Line(A.Mode.ABOUT, "white", true)
    tip:Hint("click", A.L["switch, or /agb pro on|off"]):Show()
  end)
  function gob:SetChecked(on)
    self.checked = on and true or false
    self.icon:SetDesaturated(not self.checked)
    local v = self.checked and 1 or 0.6
    self.icon:SetVertexColor(v, v, v)
    -- a click under the mouse: the open hover follows the new mode
    if GameTooltip and GameTooltip:IsShown() and GameTooltip:GetOwner() == self then self:GetScript("OnEnter")(self) end
  end
  function gob:GetChecked() return self.checked end
  f.gob = gob

  f.open = newOpenTab(f)
  -- The tab hangs outside the frame, so the list runs down to the bottom edge.
  if f.open.isTab and inset ~= f then inset:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -6, 6) end

  f.list = CreateFrame("Frame", nil, f)
  f.list:SetPoint("TOPLEFT", sec, "BOTTOMLEFT", -4, -2)
  f.list:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -2, 2)

  for i = 1, MAX_ROWS do
    local r = CreateFrame("Button", nil, f.list)
    r:SetHeight(ROW_H)
    r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    r.icon = S.Icon(r, 24)
    r.icon:SetPoint("LEFT", r, "LEFT", 6, 0)
    r.ago = fs(r, "GameFontDisableSmall", "RIGHT")
    r.ago:SetPoint("TOPRIGHT", r, "TOPRIGHT", -6, -3)
    r.ago:SetWordWrap(false) -- as wide as its text on one line: "36m ago" never wraps onto the amount below
    r.name = fs(r, "GameFontHighlightSmall", "LEFT")
    r.name:SetWordWrap(false)
    r.kind = fs(r, "GameFontNormalSmall", "LEFT")
    r.kind:SetWordWrap(false)
    r.amount = fs(r, "GameFontHighlightSmall", "RIGHT")
    r.amount:SetWordWrap(false)
    r.detail = fs(r, "GameFontDisableSmall", "LEFT")
    r.detail:SetWordWrap(false)
    r.detail:Hide()
    r.skip = S.IconButton(r, SKIP_ICON, 14, skipClick, nil, { fixed = true })
    r.skip:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -6, 3)
    r.skip:HookScript("OnEnter", skipEnter)
    r.skip:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    r.skip:Hide()
    layoutRow(r, false)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r:SetScript("OnClick", rowClick)
    r:SetScript("OnEnter", rowEnter)
    r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    r:Hide()
    f.rows[i] = r
  end
  f.empty = fs(f.list, "GameFontDisable", "CENTER")
  f.empty:SetPoint("TOP", f.list, "TOP", 0, -24)
  f.empty:SetWidth(PANEL_W - 40)
  f.empty:SetWordWrap(true)
  f.empty:SetText(A.L["No activity recorded yet"])

  -- Goldmaking tool tabs: Scan (Sniper, Plan) and the tool's shopping list under the rows.
  local bar = CreateFrame("Frame", nil, f)
  bar:SetHeight(BTN_H)
  bar:SetPoint("BOTTOMLEFT", inset, "BOTTOMLEFT", 4, 4)
  bar:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -4, 4)
  bar:Hide()
  f.toolBar = bar
  f.listBtn = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
  f.listBtn:SetSize(110, BTN_H)
  f.listBtn:SetPoint("RIGHT", bar, "RIGHT", 0, 0)
  f.listBtn:SetText(A.L["To Auctionator List"])
  do -- the label sets the width (110 px at least), leaving Scan's 100 px and a gap of the bar
    local fs = f.listBtn:GetFontString()
    local w = fs and fs.GetStringWidth and fs:GetStringWidth() or 0
    if w > 0 then f.listBtn:SetWidth(math.min(math.max(110, math.ceil(w) + 24), (bar:GetWidth() > 0 and bar:GetWidth() or 230) - 108)) end
  end
  f.listBtn:SetScript("OnClick", function() UI.AHPanelPutList() end)
  f.listBtn:SetScript("OnEnter", function(self)
    if not (GameTooltip and self.listName) then return end
    S.Tip(self, "ANCHOR_TOP"):Title(self:GetText() or ""):Line(A.L["Put these rows on the Auctionator List \"%s\""]:format(self.listName), "white", true):Show()
  end)
  f.listBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  -- Undercut tab: Undercut scan (one AH search per press) and Cancel undercut (one confirmed auction per press).
  f.undercutScanBtn = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
  f.undercutScanBtn:SetHeight(BTN_H)
  f.undercutScanBtn:SetPoint("LEFT", bar, "LEFT", 0, 0)
  f.undercutScanBtn:SetPoint("RIGHT", bar, "CENTER", -2, 0)
  f.undercutScanBtn:SetText(A.L["Undercut scan"])
  f.undercutScanBtn:SetScript("OnClick", function(self)
    local _, why = A.UndercutScan.Press(f.undercutRows)
    -- Waiting... at once (also while a Sniper search holds this one): the answer refreshes the panel later
    self:SetText(why == "sniper" and A.L["Waiting..."] or undercutScanLabel())
  end)
  f.cancelBtn = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
  f.cancelBtn:SetHeight(BTN_H)
  f.cancelBtn:SetPoint("LEFT", bar, "CENTER", 2, 0)
  f.cancelBtn:SetPoint("RIGHT", bar, "RIGHT", 0, 0)
  f.cancelBtn:SetText(A.L["Cancel undercut"])
  f.cancelBtn:SetMotionScriptsWhileDisabled(true) -- the disabled button still says why
  f.cancelBtn:SetScript("OnClick", function() A.UndercutScan.CancelNext(f.undercutRows) end) -- "cancel" redraws the tab
  f.cancelBtn:SetScript("OnEnter", function(self)
    if not GameTooltip then return end
    local r = A.UndercutScan.CancelTarget(f.undercutRows)
    local text, lines, rows = nil, {}, nil
    if r then
      local v = A.UndercutScan.Verdict(r)
      text = self:GetText() or ""
      rows = { { A.L["Undercut by"], U.CoinsShort(v and v.under or 0) } }
      if r.depositLost then rows[2] = { A.L["Deposit lost"], U.CoinsShort(r.depositLost) } else rows.warn = A.L["Deposit lost"] end
      lines[1] = r.depositLost and adviceLine(r) or nil
      rows.name = nameOf(r) or "?"
    else
      local checked, left = false, false
      for _, row in ipairs(f.undercutRows or {}) do
        if row.checked then checked = true end
        if row.status == "undercut" and (A.UndercutScan.Skipped(row.auctionID)
          or (A.UndercutScan.SkipsLeave() and row.advice and row.advice.action == "leave")) then left = true end
      end
      text = left and A.L["Only auctions left up remain"] or checked and A.L["Nothing undercut"] or A.L["Scan first"]
    end
    local tip = S.Tip(self, "ANCHOR_TOP"):Title(text)
    if rows then
      tip:Line(rows.name, "white", true):Gap()
      for _, row in ipairs(rows) do tip:Data(row[1], row[2]) end
      if rows.warn then tip:Warn(rows.warn) end
      if #lines > 0 then tip:Gap() end
    end
    for _, line in ipairs(lines) do tip:Line(line, nil, true) end
    tip:Show()
  end)
  f.cancelBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  f.scanBtn = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
  f.scanBtn:SetSize(100, BTN_H)
  f.scanBtn:SetPoint("LEFT", bar, "LEFT", 0, 0)
  f.scanBtn:SetText(A.L["Scan"])
  f.scanBtn:SetScript("OnClick", function(self)
    if AGB_SnipeScan then AGB_SnipeScan() end
    self:SetText(scanLabel()) -- Waiting... at once: the search's answer refreshes the panel later
  end)
  -- Shopping list: Search on AH (Auctionator's search with every entry) and Clear (after its confirmation).
  f.shopClear = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
  f.shopClear:SetSize(70, BTN_H)
  f.shopClear:SetPoint("RIGHT", bar, "RIGHT", 0, 0)
  f.shopClear:SetText(A.L["Clear"])
  f.shopClear:SetScript("OnClick", function() if StaticPopup_Show then StaticPopup_Show("AGB_CLEAR_SHOPPING") end end)
  f.shopSearch = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
  f.shopSearch:SetHeight(BTN_H)
  f.shopSearch:SetPoint("LEFT", bar, "LEFT", 0, 0)
  f.shopSearch:SetPoint("RIGHT", f.shopClear, "LEFT", -4, 0)
  f.shopSearch:SetText(A.L["Search on AH"])
  f.shopSearch:SetScript("OnClick", function() UI.SearchShoppingList() end)

  -- Bags tab: the narrow bags list (UI/BagsList.lua) in the panel's Blizzard fonts; its total sits in the header.
  local bags = UI.CreateBagsList(f, { font = "GameFontHighlightSmall", dimFont = "GameFontDisableSmall", total = f.section.desc })
  bags.frame:SetAllPoints(f.list)
  bags.frame:Hide()
  f.bags = bags
  -- Mass buy tab: its order and run (UI/MassBuyPane.lua), its buttons on the bar.
  f.mass = UI.CreateMassBuyPane(f, bar, BTN_H, f.section.desc)
  f.mass.frame:SetAllPoints(f.list)
  return f
end

local function money(v)
  if not v or v == 0 then return GREY .. "0|r" end
  if v > 0 then return GREEN .. "+" .. U.CoinsShort(v) .. "|r" end
  return RED .. U.CoinsShort(v) .. "|r"
end

-- Bags (with its module), Recent and Undercut always; Goblinomics adds each Goldmaking tool whose module is on; the
-- shopping list with its module. A selected tab that goes away falls back to Bags (Recent with Bags off).
local function tabShown(key, pro)
  if key == "recent" or key == "undercut" then return true end
  if key == "bags" or key == "shopping" then return A.Modules.On(key) end
  if key == "massbuy" then return pro and A.Modules.On("sniper") end
  return pro and A.Modules.ToolOn(key)
end

-- The shown tabs stack down the right edge from under the title bar, hidden ones leave no gap.
local function applyMode(f)
  local pro = A.Mode.Pro()
  if not tabShown(tab, pro) then tab = tabShown("bags", pro) and "bags" or "recent" end
  f.shopTab:SetShown(tabShown("shopping", pro))
  f.gob:SetChecked(pro)
  local shown = {}
  for _, b in ipairs(f.tabs) do
    if tabShown(b.key, pro) then shown[#shown + 1] = b else b:Hide() end
  end
  -- The goblin tab keeps the bottom (SHOP_TAB + 4 px, then a gap); on a short panel the gaps shrink so the column fits.
  local step = SIDE_TAB + SIDE_GAP
  if #shown > 1 then
    local room = (f:GetHeight() or 0) - SIDE_TOP - SIDE_TAB - (SHOP_TAB + 4 + SIDE_GAP)
    step = math.max(SIDE_TAB, math.min(step, room / (#shown - 1)))
  end
  for n, b in ipairs(shown) do
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", f, "TOPRIGHT", 0, -SIDE_TOP - (n - 1) * step)
    b:Show()
  end
end

local function render(f)
  local mass = tab == "massbuy"
  f.list:SetShown(tab ~= "bags" and not mass)
  f.bags.frame:SetShown(tab == "bags")
  f.mass:SetShown(mass)
  local tool = TOOLS[tab]
  local undercut = tab == "undercut" and #f.events > 0 -- Undercut tab: Undercut scan and Cancel undercut under the rows
  f.undercutScanBtn:SetShown(undercut)
  f.cancelBtn:SetShown(undercut)
  if undercut then
    local scannable = false
    for _, r in ipairs(f.undercutRows or {}) do if r.ilvl then scannable = true break end end
    f.undercutScanBtn:SetText(undercutScanLabel())
    f.undercutScanBtn:SetEnabled(scannable and UI.AHOpen())
    f.cancelBtn:SetEnabled(UI.AHOpen() and A.UndercutScan.CancelTarget(f.undercutRows) ~= nil)
  end
  f.scanBtn:SetShown(false)
  local listTool = tool ~= nil and not tool.noListBtn
  f.listBtn:SetShown(listTool)
  local shop = tab == "shopping"
  f.shopSearch:SetShown(shop)
  f.shopClear:SetShown(shop)
  local bar = listTool or undercut or shop or mass
  f.toolBar:SetShown(bar)
  if f.listAbove ~= bar then -- a tool tab's rows end above its buttons
    f.listAbove = bar
    if bar then f.list:SetPoint("BOTTOMRIGHT", f.toolBar, "TOPRIGHT", 2, 2)
    else f.list:SetPoint("BOTTOMRIGHT", f.inset, "BOTTOMRIGHT", -2, 2) end
  end
  if shop then
    f.shopSearch:SetEnabled(#f.events > 0 and UI.AHOpen())
    f.shopClear:SetEnabled(#f.events > 0)
  end
  if tab == "bags" then return f.bags:Render() end
  if mass then return f.mass:Render() end
  if tool then
    local scan = (tab == "snipe" or tab == "plan") and A.Modules.On("sniper")
    f.scanBtn:SetShown(scan)
    if scan then f.scanBtn:SetText(scanLabel()) end
    f.listBtn.listName = tool.list
    f.listBtn:SetEnabled(#f.events > 0 and A.History.CanCreateShoppingList())
  end
  local now = time()
  -- two-line rows: the theme may compact them (Skin.RowH) but not below two lines of small text
  -- plus 7 px for the coin icons on the amount line, which stand taller than the text
  local _, small = GameFontNormalSmall:GetFont()
  local h = math.max(S.RowH(ROW_H), 7 + 2 * math.ceil((small or 10) * 1.2))
  -- the Undercut tab's judged auctions have a third line: the deposit a cancel loses and what to do
  local three = false
  if tab == "undercut" then
    for _, e in ipairs(f.events) do if e.detailText then three = true break end end
  end
  if three then h = h + math.ceil((small or 10) * 1.2) end
  if h ~= f.rowH then
    f.rowH = h
    for i, r in ipairs(f.rows) do
      r:SetHeight(h)
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", f.list, "TOPLEFT", 0, -(i - 1) * h)
      r:SetPoint("TOPRIGHT", f.list, "TOPRIGHT", 0, -(i - 1) * h)
      r.icon:SetSize(math.min(24, h - 4), math.min(24, h - 4))
    end
  end
  local n = math.max(0, math.min(MAX_ROWS, math.floor(((f.list:GetHeight() or 0) + 0.5) / h)))
  if (f.list:GetHeight() or 0) <= 0 then n = 8 end
  for i, r in ipairs(f.rows) do
    local e = i <= n and f.events[i] or nil
    r.e = e
    r:SetShown(e ~= nil)
    layoutRow(r, three)
    r.detail:SetShown(three and e ~= nil and e.detailText ~= nil)
    r.skip:SetShown(three and e ~= nil and e.skipID ~= nil)
    if e then
      local k = KIND[e.kind]
      local name = nameOf(e)
      if e.itemID and C_Item and C_Item.RequestLoadItemDataByID and not name then
        pcall(C_Item.RequestLoadItemDataByID, e.itemID)
      end
      r.ago:SetText(e.agoText or U.Ago(now - (e.t or now)))
      r.icon:Set(e.itemID or e.link, name)
      r.name:SetText(S.ItemName(name, e.itemID, e.link))
      -- the amount first: the second line ends where it begins
      r.amount:SetText(e.amountText or (e.amount and money(e.amount) or (GREY .. "-|r")))
      local qty = (e.qty or 1) > 1 and (GREY .. " x" .. e.qty .. "|r") or ""
      r.kind:SetText(e.kindText or ((k and (k[2] .. k[1] .. "|r") or tostring(e.kind or "")) .. qty))
      -- shorter forms of a long second line, the first that fits the row's room
      local fits = e.kindFits
      if fits then
        for _, t in ipairs(fits) do
          if r.kind:GetUnboundedStringWidth() <= (r.kind:GetWidth() or 0) then break end
          r.kind:SetText(t)
        end
      end
      if r.detail:IsShown() then
        r.detail:SetText(e.detailText)
        for _, t in ipairs(e.detailFits or {}) do
          if r.detail:GetUnboundedStringWidth() <= (r.detail:GetWidth() or 0) then break end
          r.detail:SetText(t)
        end
      end
      if r.skip:IsShown() then r.skip:SetOn(e.skipped) end
    end
  end
  f.empty:SetText(shop and A.L["Nothing on the Ledger Shopping List"]
    or tool and (f.toolPending and tool.pending or f.toolFailed and tool.failed or tool.empty)
    or tab == "undercut" and A.L["No open postings recorded"] or A.L["No activity recorded yet"])
  f.empty:SetShown(#f.events == 0)
end

local function homePrice(itemID, link)
  local H = A.History
  if not (H and H.HomePriceOf) then return nil end
  local ok, p = pcall(H.HomePriceOf, itemID, link)
  return ok and type(p) == "number" and p > 0 and p or nil
end

-- The header's values: today's net with the sales count, and the open auctions with how many end within 2h.
local SEP = " " .. GREY .. "·|r "

-- Today's value: "+4g 20s · 3 sales", "-3s · no sales" (a deposit paid), "no sales" when nothing moved; never a bare 0.
local function todayText(T)
  local none = A.L["no sales"]
  if T.soldCount == 0 then return T.net == 0 and none or money(T.net) .. SEP .. none end
  return (T.net == 0 and (GREY .. U.CoinsShort(0) .. "|r") or money(T.net)) .. SEP .. T.soldCount .. " "
    .. (T.soldCount == 1 and A.L["sale"] or A.L["sales"])
end

-- Listed's value: "7 on the AH · 2 end in 2h", "7 on the AH · none end in 2h", "nothing on the AH".
local function listedText(L)
  if L.count == 0 then return A.L["nothing on the AH"] end
  return A.L["%d on the AH"]:format(L.count) .. SEP
    .. (L.soon > 0 and (ORANGE .. A.L["%d end in 2h"]:format(L.soon) .. "|r") or (GREY .. A.L["none end in 2h"] .. "|r"))
end

-- Both values start where the longer label ends.
local function alignHeader(f)
  local w = math.max(f.todayLabel:GetStringWidth() or 0, f.onAHLabel:GetStringWidth() or 0)
  if w == f.labelW then return end
  f.labelW = w
  local inset = f.today:GetParent()
  for _, r in ipairs({ { f.today, f.todayLabel }, { f.onAH, f.onAHLabel } }) do
    r[1]:ClearAllPoints()
    r[1]:SetPoint("TOPLEFT", r[2], "TOPLEFT", w + 8, 0)
    r[1]:SetPoint("RIGHT", inset, "RIGHT", -8, 0)
  end
end

local function shortAge(s)
  return s >= 3600 and A.L["%sh"]:format(math.floor(s / 3600)) or A.L["%sm"]:format(math.max(1, math.floor(s / 60)))
end

-- The Undercut tab's rows (PanelHints.Undercuts, judged by the undercut scan); the rows themselves go to f.undercutRows
-- for the scan and cancel buttons.
local function undercutEvents(f, db, now, char)
  local out = {}
  f.undercutRows = A.PanelHints.Undercuts(db, char or U.Char(), now)
  for i, r in ipairs(f.undercutRows) do
    local e = { itemID = r.itemID, link = r.link, qty = r.qty }
    local qty = (r.qty or 1) > 1 and (GREY .. " x" .. r.qty .. "|r") or ""
    e.agoText = r.left and A.L["%s left"]:format(shortAge(r.left)) or "?"
    if r.soon then e.agoText = "|cffff8040" .. e.agoText .. "|r" end
    e.amountText = r.unit and (GREY .. U.CoinsShort(r.unit) .. "|r") or (GREY .. "-|r")
    if r.status == "undercut" then
      local by = A.L["Undercut by %s"]:format(U.CoinsShort(r.under))
      e.kindText = RED .. by .. "|r" .. GREY .. " · " .. A.L["%d ahead"]:format(r.ahead) .. "|r"
      e.kindFits = { RED .. by .. "|r", RED .. "-" .. U.CoinsShort(r.under) .. "|r" }
      -- third line: the deposit a cancel loses, then the advice (or "Left up" once the player skipped it)
      e.skipID, e.skipped = r.auctionID, A.UndercutScan.Skipped(r.auctionID)
      local tag
      if e.skipped then tag = GREY .. A.L["Left up"] .. "|r"
      elseif r.advice then
        tag = r.advice.action == "repost" and (GREEN .. A.L["Cancel & repost"] .. "|r") or (GREY .. A.L["Leave it up"] .. "|r")
      end
      local dep = r.depositLost and A.L["Deposit lost %s"]:format(U.CoinsShort(r.depositLost)) or nil
      e.detailText = dep and tag and (dep .. SEP .. tag) or dep or tag
      if dep and tag then e.detailFits = { tag } end
      e.adviceLines = {}
      for _, line in ipairs({ depositLine(r) or false, adviceLine(r) }) do
        if line then e.adviceLines[#e.adviceLines + 1] = line end
      end
    elseif r.status == "matched" then
      local m = A.L["Matched: %d more at your price"]:format(r.tied)
      e.kindText = YELLOW .. m .. "|r" .. qty
      e.kindFits = { YELLOW .. m .. "|r", YELLOW .. A.L["Matched"] .. "|r" }
    elseif r.status == "lowest" then
      e.kindText = GREEN .. A.L["Lowest"] .. "|r" .. qty
    else
      e.kindText = GREY .. A.L["Not checked"] .. "|r" .. qty
    end
    if r.checked then
      local ago = shortAge(math.max(0, now - r.checked))
      if r.status == "matched" then
        e.note = A.L["Checked %s ago: none cheaper; other sellers list %d at your price, which buyers may take first"]:format(ago, r.tied)
      else
        local v = A.UndercutScan.Verdict(r)
        e.note = A.L["Checked %s ago: %d cheaper from other sellers, cheapest %s"]:format(ago,
          r.ahead or 0, v and v.cheapest and U.CoinsShort(v.cheapest) or "-")
      end
    end
    out[i] = e
  end
  return out
end

-- The Undercut tab's header: what the scan covered and how long ago.
local function undercutDesc(f)
  local st = A.UndercutScan.Status()
  if st.running then return A.L["Scanning %d/%d"]:format(st.index, st.total) end
  local rows = f.undercutRows or {}
  if #rows == 0 then return TAB_INFO.undercut[2] end
  local k, oldest = 0, nil
  for _, r in ipairs(rows) do
    if r.checked then k = k + 1; oldest = math.min(oldest or r.checked, r.checked) end
  end
  if k == 0 then return A.L["Not checked yet"] end
  return A.L["Checked %d of %d · %s ago"]:format(k, #rows, shortAge(math.max(0, time() - oldest)))
end

local function coins(v) return v and U.CoinsShort(math.floor(v + 0.5)) or "?" end
local function qtyText(n) return (n or 1) > 1 and (GREY .. " x" .. n .. "|r") or "" end
local function itemName(id) return id and A.Market.NameOf(id) or nil end

-- The window's Goldmaking page (built hidden when needed): the source of the Crafts and Plan rows.
local function goldPage()
  if not UI.sniperPage and UI.GetWindow then UI.GetWindow() end
  return UI.sniperPage
end

local function heldOfID(id)
  if not (C_Item and C_Item.GetItemCount) then return 0 end
  local ok, n = pcall(C_Item.GetItemCount, id, true)
  return ok and n or 0
end

-- Shopping list specs of the shown rows, one per item (the first, best row wins).
local function rowSpecs(entries)
  local specs, seen = {}, {}
  for _, e in ipairs(entries) do
    for _, s in ipairs(e.specs or { e.spec }) do
      if s.searchString and not seen[s.searchString] then seen[s.searchString] = true; specs[#specs + 1] = s end
    end
  end
  return specs
end

-- Goldmaking tool tabs. rows(): the tool's rows, best first, and its st (st.pending: the empty list shows pending, not
-- empty, while the deal walk runs); entry(row): one panel row (agoText top right, kindText
-- and amountText the second line; spec or specs: its shopping list entries; search: the names a click searches,
-- default its own). list: the tool's Auctionator shopping list; listSpecs(rows): what the list button puts there
-- (default: the shown rows' specs); replace: the button replaces the list, as the Crafts page does.
TOOLS = {
  plan = {
    list = A.ListNames.PLAN, -- panel-only: the button replaces it, so it never keeps stale buys
    replace = true,
    empty = A.L["Nothing to invest in"],
    pending = A.L["Looking through Auctionator's prices for deals..."],
    rows = function()
      local page = goldPage()
      if not (page and page.planView) then return {} end
      page.planView:Refresh()
      local out = {}
      for _, a in ipairs(page.planView.rows or {}) do if not a.divider then out[#out + 1] = a end end
      return out, { pending = A.DEDeals.Pending() } -- a deal walk runs: its rows join the plan once it is done
    end,
    entry = function(a)
      local K = A.Plan.KINDS[a.kind] or { label = tostring(a.kind) }
      local e = { itemID = a.itemID, link = a.link, itemName = a.itemName, agoText = GREY .. coins(a.gold) .. "|r",
        kindText = (a.step and (WHITE .. a.step .. ".|r " .. YELLOW) or GREY) .. K.label .. "|r" .. qtyText(a.qty),
        amountText = money(math.floor((a.net or 0) + 0.5)) }
      -- funded AH buys go on the list; a craft's row searches its product, a merchant item's (bought in the world) the item
      if K.buys and not K.merchant and a.step and a.itemName then
        e.spec = { searchString = a.itemName, isExact = true, quantity = a.qty,
          maxPrice = a.gold and a.qty and a.qty > 0 and math.floor(a.gold / a.qty) or nil }
      end
      -- a click searches the item itself, not the row's text ("Mooncloth on Aldric", a crate named without "Waylaid Crate:")
      if not K.buys or K.merchant then
        local name = a.itemID and A.Market.NameOf(a.itemID)
        if name then e.search = { name } end
      end
      return e
    end,
  },
  snipe = {
    list = A.ListNames.SNIPER, -- panel-only, replaced like Plan
    replace = true,
    empty = A.L["No deals yet"],
    rows = function() return A.Sniper.BuyList().rows end,
    entry = function(h)
      local name = itemName(h.itemID)
      return { itemID = h.itemID, link = h.link, itemName = name, agoText = GREY .. coins(h.unitPrice) .. "|r",
        kindText = (h.inBudget == false and GREY or GREEN) .. A.L["Buy"] .. "|r" .. qtyText(h.qty)
          .. (h.pctOfValue and A.L["%s  %d%% of value|r"]:format(GREY, math.floor(h.pctOfValue * 100 + 0.5)) or ""),
        amountText = money(math.floor((h.estProfit or 0) + 0.5)),
        spec = name and { searchString = name, isExact = true, maxPrice = h.unitPrice, quantity = h.qty } or nil }
    end,
  },
  crafts = {
    list = A.Crafting.LIST_NAME,
    replace = true,
    empty = A.L["Open a profession window to read recipes"],
    rows = function() local page = goldPage(); return page and page:CraftRows() or {} end,
    entry = function(r)
      local Cr = A.Crafting
      local mats, parts = {}, {}
      for _, m in ipairs(r.recipe and Cr.Inputs(r) or {}) do -- what the row's cost buys: its sub-crafts' raw materials when it has them
        local name = itemName(m.itemID)
        mats[#mats + 1] = name
        parts[#parts + 1] = (name or A.L["Item %s"]:format(m.itemID)) .. ((m.qty or 1) > 1 and (" x" .. m.qty) or "")
      end
      local specs = r.recipe and Cr.ShoppingSpecs(Cr.Missing({ { profit = 1, recipe = r.recipe, sub = r.sub } }, Cr.Batch(UI.Settings()), heldOfID), itemName)
      -- the second line is what it takes: the materials (a click searches them, shift-click lists the missing ones)
      local make = (r.canCraft or 0) > 0 and (GREEN .. A.L["can make %s"]:format(r.canCraft) .. "|r" .. GREY .. " · |r") or ""
      return { itemID = r.itemID, itemName = r.itemName, agoText = GREY .. coins(r.cost) .. "|r",
        kindText = make .. GREY .. table.concat(parts, ", ") .. "|r",
        kindFits = { make .. GREY .. (parts[1] or "") .. (#parts > 1 and (" +" .. (#parts - 1)) or "") .. "|r",
          make .. GREY .. (#parts == 1 and A.L["%s material"] or A.L["%s materials"]):format(#parts) .. "|r" },
        amountText = money(math.floor((r.profit or 0) + 0.5)), search = #mats > 0 and mats or nil, specs = specs }
    end,
    listSpecs = function(rows)
      local Cr = A.Crafting
      return (Cr.ShoppingSpecs(Cr.Missing(rows, Cr.Batch(UI.Settings()), heldOfID), itemName))
    end,
  },
  de = {
    onePerItem = true, -- one row per item: the levels of a piece of gear are one search
    list = A.DEDeals.LIST_NAME,
    empty = A.L["No Disenchant deals"],
    pending = A.L["Looking through Auctionator's prices for deals..."],
    failed = A.DEDeals.FAILED,
    rows = function() return A.DEDeals.Compute({}) end,
    entry = function(r)
      return { itemID = r.itemID, link = r.link, itemName = r.itemName, agoText = GREY .. coins(r.price) .. "|r",
        kindText = PURPLE .. A.L["Disenchant"] .. "|r" .. GREY .. " " .. A.L["for %s"]:format(coins(r.de)) .. "|r",
        amountText = money(math.floor((r.profit or 0) + 0.5)), spec = A.DEDeals.Spec(r) }
    end,
  },
  vendor = {
    onePerItem = true,
    list = A.VendorDeals.LIST_NAME,
    empty = A.L["No Vendor deals"],
    pending = A.L["Looking through Auctionator's prices for deals..."],
    failed = A.DEDeals.FAILED,
    rows = function() return A.VendorDeals.Compute({}) end,
    entry = function(r)
      local under = r.kind == "under"
      return { itemID = r.itemID, link = r.link, itemName = r.itemName, agoText = GREY .. coins(r.price) .. "|r",
        kindText = under and (GREEN .. A.L["Vendor"] .. "|r" .. GREY .. " " .. A.L["pays %s"]:format(coins(r.vendor)) .. "|r") or (ORANGE .. A.L["Use, then vendor"] .. "|r"),
        amountText = money(math.floor((r.profit or 0) + 0.5)), spec = under and A.VendorDeals.Spec(r) or nil }
    end,
    listSpecs = function(rows) return A.VendorDeals.Specs(rows) end,
  },
  crates = {
    list = A.Favor.CRATE_LIST,
    noListBtn = true, -- a Shift-click on a crate row builds its list
    empty = A.L["No crates known"],
    rows = function() return A.Favor.Crates(A.DB.Get(), time()) end,
    entry = function(r)
      local F = A.Favor
      local fill = r.best and ((r.best.itemID and itemName(r.best.itemID)) or r.best.name)
      local favor = not r.favor and A.L["Favor ?"] or A.L["%s Favor"]:format((r.favorSource == "estimate" and "~" or "") .. r.favor)
      return { itemID = r.crateID, itemName = itemName(r.crateID), agoText = GREY .. favor .. "|r",
        kindText = fill and (GREEN .. A.L["Fill"] .. "|r" .. GREY .. " " .. r.best.qty .. " " .. fill .. ", " .. coins(r.fill) .. "|r")
          or (GREY .. A.L["No bundle priced"] .. "|r"),
        kindFits = fill and { GREEN .. A.L["Fill"] .. "|r" .. GREY .. " " .. r.best.qty .. " " .. fill .. "|r", GREEN .. A.L["Fill"] .. "|r" .. GREY .. " " .. coins(r.fill) .. "|r" } or nil,
        amountText = r.perFavor and (YELLOW .. F.PerText(r.perFavor) .. "|r" .. GREY .. A.L["/Favor"] .. "|r") or (GREY .. "?|r"),
        search = fill and { fill } or nil, specs = F.CrateSpecs({ r }, itemName, true, true), what = A.L["the crate and its fill"] }
    end,
  },
}

local function toolEvents(f, tool)
  local ok, rows, st = pcall(tool.rows)
  if not ok then
    UI.LogOnce("ahpanel-" .. tab, "AH panel " .. tab .. " rows: " .. tostring(rows))
    rows = {}
  end
  f.toolPending = ok and type(st) == "table" and st.pending or nil
  f.toolFailed = ok and type(st) == "table" and st.failed or nil
  local out, seen = {}, {}
  for _, row in ipairs(rows) do
    if #out >= MAX_ROWS then break end
    -- best first, so the first row of an item is its best; a click or search covers every level of it
    if not (tool.onePerItem and seen[row.itemID]) then
      seen[row.itemID] = true
      out[#out + 1] = tool.entry(row)
    end
  end
  f.toolRows = rows
  return out
end

-- The Ledger's shopping list as rows: the quantity and unit price under the name, the total on the right. Second
-- result: the list total of the known prices, nil when no entry has one.
local function shoppingEvents(db)
  local out, sum = {}, nil
  for _, it in ipairs(A.Shopping.Items(db)) do
    local qty, unit = A.Shopping.Qty(it), homePrice(it.itemID)
    if unit then sum = (sum or 0) + unit * qty end
    if #out < MAX_ROWS then
      out[#out + 1] = { itemID = it.itemID, itemName = it.name, agoText = "",
        kindText = GREY .. "x" .. qty .. "|r  " .. (unit and coins(unit) .. A.L[" each"] or (GREY .. "-|r")),
        amountText = unit and (WHITE .. coins(unit * qty) .. "|r") or (GREY .. "-|r") }
    end
  end
  return out, sum
end

-- The shown tool tab's rows onto its Auctionator shopping list (its list button).
function UI.AHPanelPutList()
  local f, tool = panel, TOOLS[tab]
  if not (f and tool) then return end
  local H = A.History
  if not H.CanCreateShoppingList() then return A.Print(A.L["Auctionator Lists are not available"]) end
  local specs = tool.listSpecs and tool.listSpecs(f.toolRows or {}) or rowSpecs(f.events)
  if #specs == 0 then return A.Print(A.L["Nothing to add"]) end
  local n, err, st
  if tool.replace then n, err = H.CreateShoppingList(tool.list, specs) else n, err, st = H.UpdateShoppingList(tool.list, specs) end
  if not n then return A.Print(A.L["Auctionator List not saved: %s"]:format(tostring(err))) end
  -- a list shared with the window is updated in place; without DeleteShoppingList what does not fit is skipped
  local left = st and st.skipped or 0
  n = n - left
  A.Print(A.L["Auctionator List \"%s\": %d items%s"]:format(tool.list, n,
    left > 0 and A.L[" (%d more did not fit; delete the list in Auctionator and try again)"]:format(left) or ""))
end

-- A refresh after a trade record finds the posting lists it reads cold: a build of about 15 ms each on a big ledger.
-- It builds them first, a step a frame (Query.ColdPostingSteps), then refreshes, so no frame pays a whole build; the
-- panel shows the last refresh's numbers until then. warming: true while that runs. A record during the steps drops
-- their work (a post is two records a few frames apart), so the steps start over on the new records, WARM_TRIES runs
-- at most; past that the refresh builds at once (noWarm), so a run of records cannot hold the panel back. A failed
-- step builds at once too, so the error shows. The first draw builds at once, so the panel never opens empty.
local WARM_TRIES = 3
local warming, noWarm, drawn = false, false, false
local function warmLists(db, now, try)
  if not (C_Timer and C_Timer.After) then return false end
  local steps = Q.ColdPostingSteps(db, tab == "recent" and { "today", "all" } or { "today" }, now)
  if #steps == 0 then return false end
  warming = true
  try = try or 1
  local i, ver = 0, A.Data.tradeVersion
  local function step()
    i = i + 1
    if ver ~= A.Data.tradeVersion then
      warming = false
      if try >= WARM_TRIES then noWarm = true
      elseif warmLists(A.DB.Get(), time(), try + 1) then return end
    elseif steps[i] then
      if pcall(steps[i]) then C_Timer.After(0, step); return end
      noWarm = true
    end
    warming = false
    UI.RefreshAHPanel()
  end
  C_Timer.After(0, step)
  return true
end

function UI.RefreshAHPanel()
  local f = panel
  if not (f and f:IsShown() and A.DB.ready) or warming then return end
  applyMode(f)
  local db, now = A.DB.Get(), time()
  if noWarm or not drawn then noWarm = false
  elseif warmLists(db, now) then return end
  drawn = true
  local char, extra = UI.state.char, UI.Extra()
  local T = Q.Totals(db, "today", char, now, extra)
  local L = Q.OpenListings(db, now, char, extra)
  alignHeader(f)
  f.today:SetText(todayText(T))
  f.onAH:SetText(listedText(L))
  for _, b in ipairs(f.tabs) do
    b.sel:SetShown(b.key == tab)
    if b.key == tab then
      f.section.name:SetText(b.text)
      f.section.desc:SetText(b.desc or "")
    end
  end
  f.shopTab.sel:SetShown(tab == "shopping")
  if tab == "undercut" then
    f.events = undercutEvents(f, db, now, char)
    f.section.desc:SetText(undercutDesc(f))
  elseif tab == "recent" then f.events = Q.Activity(db, "all", char, now, extra, MAX_ROWS)
  elseif tab == "shopping" then
    local sum
    f.events, sum = shoppingEvents(db)
    f.section.name:SetText(f.shopTab.text)
    f.section.desc:SetText(#f.events > 0 and A.L["Total: %s"]:format(sum and coins(sum) or "-") or "")
  elseif TOOLS[tab] then f.events = toolEvents(f, TOOLS[tab]) end
  render(f)
end

-- Ledger tab at the right end of the AH window's tab row, in the same tab art as the AH and Auctionator tabs (drawn
-- at the AH window's scale so it matches them), while the panel is closed with its X: shows it again.
local reopen
local function placeReopen(ah, show)
  if not show then
    if reopen then reopen:Hide() end
    return
  end
  if not reopen then
    reopen = CreateFrame("Button", nil, UIParent, "PanelTabButtonTemplate")
    reopen:SetText(A.L["Ledger"])
    PanelTemplates_TabResize(reopen, 20)
    PanelTemplates_DeselectTab(reopen)
    reopen:SetScript("OnClick", function() UI.ShowAHPanel() end)
    reopen:SetScript("OnEnter", function(self)
      if not GameTooltip then return end
      S.Tip(self, "ANCHOR_RIGHT"):Title(A.L["Show the AH panel"]):Show()
    end)
    reopen:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  end
  reopen:SetScale(ah:GetEffectiveScale() / UIParent:GetEffectiveScale())
  reopen:SetFrameStrata(ah:GetFrameStrata())
  reopen:SetFrameLevel(ah:GetFrameLevel() + 1)
  reopen:ClearAllPoints()
  reopen:SetPoint("TOP", ah.Tabs[1], "TOP")
  reopen:SetPoint("RIGHT", ah, "RIGHT", -6, 0)
  reopen:Show()
end

-- Show or hide to match the AH window, the setting and the X.
function UI.UpdateAHPanel()
  local ah = ahFrame()
  local on = ah ~= nil and ah:IsShown() and A.Modules.On("ahpanel")
  placeReopen(ah, on and dismissed)
  if not (on and not dismissed) then
    if panel then panel:Hide() end
    return
  end
  if not panel and not failed then
    local ok, res = pcall(build)
    if ok then
      panel = res
      UI.WindowFade.Watch(panel)
      panel:SetScript("OnSizeChanged", function(self) applyMode(self); render(self) end)
      panel:SetScript("OnShow", function()
        applyMode(panel)
        if tab == "bags" then A.SellAdvisor.Scan() end
        UI.RefreshAHPanel()
      end)
    else
      failed = true
      UI.LogOnce("ahpanel", "could not build the Auction House panel: " .. tostring(res))
    end
  end
  if not panel then return end
  panel:SetScale(A.Settings.Scale(UI.Settings()))
  panel:SetFrameStrata(ah:GetFrameStrata())
  panel:ClearAllPoints()
  panel:SetPoint("TOPLEFT", ah, "TOPRIGHT", GAP, 0)
  panel:SetPoint("BOTTOMLEFT", ah, "BOTTOMRIGHT", GAP, 0)
  panel:Show()
  placeOpenTab(panel, ah)
  UI.RefreshAHPanel()
end

-- Back after its X (the edge button, /agb panel). false while the AH window is closed.
function UI.ShowAHPanel()
  local ah = ahFrame()
  if not (ah and ah:IsShown()) then return false end
  dismissed = false
  UI.UpdateAHPanel()
  return panel ~= nil and panel:IsShown()
end

function UI.ApplyAHPanelScale()
  if panel then panel:SetScale(A.Settings.Scale(UI.Settings())) end
end

function UI.AHPanelFrame() return panel end
function UI.AHPanelMassBuyPane() return panel and panel.mass end

-- The menu's Mass buy: the panel on its Mass buy tab with the item (and the quantity, when given) filled in.
function UI.AHPanelMassBuy(itemID, qty)
  if not (UI.MassBuyAvailable() and UI.ShowAHPanel()) then return false end
  panel.mass:Prefill(itemID, qty)
  pickTab("massbuy")
  return true
end

local function hookFrame()
  local ah = ahFrame()
  if hooked or not ah then return end
  hooked = true
  ah:HookScript("OnShow", function() dismissed = false; UI.UpdateAHPanel() end)
  ah:HookScript("OnHide", function() UI.UpdateAHPanel() end)
end

A.OnReady(function()
  A.Mode.Subscribe(function()
    if not panel then return end
    applyMode(panel)
    UI.RefreshAHPanel()
  end)
  A.Events.Register("AUCTION_HOUSE_SHOW", function() hookFrame(); dismissed = false; UI.UpdateAHPanel() end)
  A.Events.Register("AUCTION_HOUSE_CLOSED", function() UI.UpdateAHPanel() end)
  hookFrame()
  local pending = false
  local function throttled()
    if not (panel and panel:IsShown()) or pending then return end
    pending = true -- throttle bursts of records or item data to one refresh
    local function run() pending = false; UI.RefreshAHPanel() end
    if C_Timer and C_Timer.After then C_Timer.After(0.25, run) else run() end
  end
  -- item names only matter to Recent and Undercut (and the Bags tab); the tool tabs' rows
  -- are too costly to rebuild 4 times a second. The client answers for every item it loads, so an item that is not on
  -- screen changes nothing.
  A.Events.Register("GET_ITEM_INFO_RECEIVED", function(_, itemID)
    if TOOLS[tab] then return end
    if itemID and tab ~= "bags" then
      local shown = false
      for _, e in ipairs(panel and panel.events or {}) do
        if e.itemID == itemID then shown = true break end
      end
      if not shown then return end
    end
    throttled()
  end)
  A.Data.Subscribe(throttled)
  -- a scan step ("progress") changes no plan input; the plan's deal lists are memoised (Ledger/DEDeals.lua), so a hit
  -- only adds its own items
  A.Sniper.OnUpdate(function(kind)
    if tab == "snipe" or (tab == "plan" and kind ~= "progress") then throttled()
    elseif tab == "plan" and panel and panel:IsShown() then panel.scanBtn:SetText(scanLabel()) end -- the label alone
  end)
  A.UndercutScan.OnUpdate(function() if tab == "undercut" then throttled() end end)
  -- a new own-auction snapshot (Recorder/Capture.lua stores it: a cancel, a post, a sale): the Undercut tab lists it
  A.Events.Register("OWNED_AUCTIONS_UPDATED", function() if tab == "undercut" then throttled() end end)
  -- a finished deal walk (DEDeals.Subscribe): the tab that shows it, and the Plan, which reads both
  A.DEDeals.Subscribe(function(name) if tab == name or tab == "plan" then throttled() end end)
end)

-- The module switched: the panel hides or shows at once, and its Bags tab follows Bags.
A.Modules.Subscribe(function() UI.UpdateAHPanel() end)
