-- Goldmaking page (UI.CreateSniperPage), six tools in this order: Plan, Sniper, Crafts, Disenchant,
-- Vendor, Crates. The workspace's top row (UI/LedgerView.lua) picks the tool; page.mode is the view's pick and
-- settings.goldTab the last one chosen.
--   * Sniper (the default tab): three views on top (settings.sniperView): Recommended, the deals found in Auctionator's
--     prices for every item (Ledger/SniperPicks.lua), My list, the snipe list editor, and Flips, the items cheaper on one
--     auction house than they resell for on the other, faction AH and Blackwater both ways (Ledger/Blackwater.lua Flips;
--     read from the prices of earlier scans, nothing is bought from it). Below them the listings
--     scan (Ledger/Sniper.lua): one press of Scan (the AH panel's Sniper tab or the key binding) searches one item at the
--     Auction House, My list first, then the top recommendations; listings priced at or below the threshold
--     (a share of market value, or a fixed maximum) appear in the results table with a Buy button
--     (a second press confirms the quoted price, after the listing was searched again). Results are
--     ranked by profit x sell chance within a budget (Ledger/SellChance.lua). The Scan and Buy next key
--     bindings and the mouse wheel over the results (up buys or confirms the top listing, down skips it)
--     do the same as the buttons. Nothing runs on a timer: every search and every purchase starts from
--     a click, key press or wheel tick, one purchase each. Each hit carries a trust score (Ledger/Trust.lua,
--     reasons in the detail pane a click on a row opens: UI/SniperDetail.lua, also for Recommended and Flips rows); low-trust hits are hidden and kept off the buy list unless "Show risky" (toolbar) is on
--     (settings.sniperShowRisky). The (?) carries the scan's summary and messages; on Recommended
--     the toolbar opens with Min profit and Max price (settings.sniperMinProfit / sniperMaxPrice). Above the
--     results, the deals you bought through the Sniper and how
--     they resold, per trust level of the hit (Ledger/Outcomes.lua calibration; top items on hover);
--   * Crafts: cached recipes by profit (Ledger/Crafting.lua) and a shopping list of the missing
--     materials. Temporary here: it moves to the profession window later;
--   * Plan (the plan tool, key "plan"): what to do with an amount of gold (UI/PlanView.lua, Ledger/Plan.lua): buys from
--     the last Sniper scan, crafts and gear to disenchant ranked by return and filled within the amount.
--     Read-only: the detail panel's button goes to the Sniper hit, the craft row or the Disenchant row.
--   * Disenchant: gear by profit if disenchanted (Ledger/DEDeals.lua, UI/DEDealsList.lua); a row click
--     searches the item (AH open, as a one-item Snipe scan) or puts it on a shopping list (AH closed).
--   * Vendor: items under the vendor price and armor or weapons up to a margin over it (Ledger/VendorDeals.lua,
--     UI/VendorDealsList.lua); a row click searches or lists it, the button lists every under-vendor row.
--     A second section, Craft for vendor (VendorDeals.CraftCompute): recipes that pay off at a vendor, a
--     row click lists that recipe's materials with their break-even prices, the button the top recipes'. Min profit and
--     Max price boxes beside the section chips (settings.vendorMinProfit, vendorMaxPrice) filter both sections.
--   * Crates (WoW: Forever): Waylaid Crates by gold per Merchant's Favor and Craftsman's Writs by gold per reputation
--     (Ledger/Favor.lua, UI/CratesList.lua); a row click lists its fill or items, the button the ones you hold.
-- Prices are compared with the market value (Market.FairPrice / ComputeValue), never with your own averages.
local A = AGB
local L = A.L
local UI = A.UI
local S = UI.Skin
local C = S.C
local Q, U, M = A.Query, A.Util, A.Market
local H = setmetatable({}, { __index = function(_, k) return A.History[k] end })

local BAR_H = 30
-- The sub-tabs, in order: key, label. "snipe" is the Sniper tab (saved as goldTab "sniper"). The workspace's trading row
-- (UI/LedgerView.lua) draws one button per entry; this page has no selector of its own.
local MODES = { { "plan", L["Plan"] }, { "snipe", L["Sniper"] }, { "crafts", L["Crafts"] }, { "de", L["Disenchant"] },
  { "vendor", L["Vendor"] }, { "crates", L["Crates"] } }
UI.GOLD_MODES = MODES
local EDITOR_H = 158 -- before the first layout; ArrangeSnipe then sizes it from TOP_SHARE
local TOP_SHARE = 0.75 -- of the Snipe page's height for the view bar and the Recommended list or My list editor
local CALIB_H = 14
local PCT_CHOICES = { 0.5, 0.55, 0.6, 0.65, 0.7, 0.75, 0.8, 0.85, 0.9, 0.95 }
UI.SNIPER_PCT_CHOICES = PCT_CHOICES

local function trim(t) return ((t or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

-- The sub-mode a Goldmaking page shows: the page's own pick (page.mode, set by its view), else the saved
-- settings.goldTab ("sniper" is the Snipe mode; the others keep their names). Without a page, the saved one. A tool
-- whose module is off (A.Modules) is nil: the view shows the Ledger page instead, and the saved pick is kept for when
-- it is switched on.
function UI.GoldMode(page)
  local m = page and page.mode or UI.Settings().goldTab
  m = (m == "crafts" or m == "plan" or m == "de" or m == "vendor" or m == "crates") and m or "snipe"
  return A.Modules.ToolOn(m) and m or nil
end

-- A confirmation is tied to the quote the player sees. Only this dialog's Buy button approves it.
local ASK_POPUP = "AGB_SNIPER_BUY"
local askShown -- the info the window shows now

-- The warning a purchase of more than about 3 days of the item's sales carries (Sniper.BuyWarning): a note only, the
-- quantity is never changed and nothing is blocked. nil without days.
function UI.BuyDaysText(days)
  return days and L["That's about %d days of sales."]:format(days) or nil
end

local function askText(info)
  local name = U.ReadableString(info.link, "Sniper item link") or M.NameOf(info.itemID) or L["Item %s"]:format(info.itemID)
  local text = L["Buy %d × %s for %s total?"]:format(info.qty, name, U.Coins(info.totalPrice, true))
  local why
  if info.reason == "price" then
    why = L["The new price is above your Buy at price. The scan showed %s total."]:format(U.Coins(info.wasTotal, true))
  elseif info.reason == "rise" then
    why = L["The scan showed %s total."]:format(U.Coins(info.wasTotal, true))
  elseif info.reason == "above" then
    why = L["This exceeds your confirmation limit of %s."]:format(U.Coins(info.above, true))
  end
  if why then text = text .. "\n\n" .. why end
  if info.days then text = text .. "\n\n" .. UI.BuyDaysText(info.days) end
  return text
end

local function hideAsk()
  if not askShown then return end
  askShown = nil
  if StaticPopup_Hide then StaticPopup_Hide(ASK_POPUP) end
end

local ASK_UNAVAILABLE = L["Not bought: the confirmation window is not available."]
local function showAsk(info)
  if askShown == info then return true end
  hideAsk()
  if StaticPopup_Show and StaticPopupDialogs and StaticPopupDialogs[ASK_POPUP]
      and StaticPopup_Show(ASK_POPUP, askText(info), nil, info) then
    askShown = info
    return true
  end
  A.Sniper.CancelPurchase()
  A.Print(ASK_UNAVAILABLE)
  return false
end
UI.SniperAsk = showAsk -- Mass buy's confirm asks in the same window (UI/MassBuyPane.lua)

local function confirmAsked(info)
  if askShown ~= info then return end
  askShown = nil
  local page = UI.sniperPage
  if page and A.DB.ready then page:ConfirmAsked(info); return end
  local ok, why, latest = A.Sniper.Confirm(info)
  if why == "ask" then showAsk(latest); return end
  if not ok and latest ~= "wallet" then A.Print(L["Not bought: %s"]:format(A.Sniper.ReasonText(why))) end
end

if StaticPopupDialogs then
  StaticPopupDialogs[ASK_POPUP] = {
    text = "%s",
    button1 = L["Buy"],
    button2 = L["Cancel"],
    OnAccept = function(_, info) if info then confirmAsked(info) end end,
    OnCancel = function(_, info, reason)
      if info and info == askShown and reason ~= "override" then
        askShown = nil
        A.Sniper.CancelPurchase(true)
      end
    end,
    OnHide = function() askShown = nil end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }
end

-- The window does not outlive its quote; a quote above the deal price opens it at once (nothing is paid by that).
A.Sniper.OnUpdate(function(kind)
  if kind == "closed" or kind == "start" then hideAsk(); return end
  if kind ~= "purchase" then return end
  local info = A.Sniper.AskInfo()
  if info == askShown then return end
  if info and (askShown or info.reason == "price") then showAsk(info)
  else hideAsk() end
end)

function UI.CreateSniperPage(parent, ctx)
  local page = { rows = {} }
  local Sn = A.Sniper
  local f = CreateFrame("Frame", nil, parent)
  page.frame = f

  -- Toolbar (AGB-486): controls only, at most two rows, no description line. Row 1 ends with the tool's main action
  -- (Create shopping list: Crafts, Vendor, Crates) and the (?), whose tooltip holds what the tool does (page.infoSpec,
  -- a S.Tip:Help spec) and the live status (spec.status: sentences such as "3 need a scan"). The trading destinations are the
  -- workspace's top row, not repeated here. Sizes come from the compact tokens (Skin.Compact).
  local bar = CreateFrame("Frame", nil, f)
  bar:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  bar:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
  bar:SetHeight(S.Compact("barH"))
  local create = S.FitWidth(S.ActionButton(bar, L["To Auctionator List"], 150, "compact", function() page:CreateList() end), 150) -- primary action
  create:SetPoint("TOPRIGHT", bar, "TOPRIGHT", 0, 0)
  page.createButton = create
  local help = S.FitWidth(S.Button(bar, "(?)", 26, "compact", function() end), 26)
  help:HookScript("OnEnter", function(self)
    if not page.infoSpec then return end
    local tip = S.Tip(self, "ANCHOR_BOTTOMLEFT")
    if tip then tip:Help(page.infoSpec):Show() end
  end)
  help:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  page.helpButton = help
  page.bar = bar

  -- Crafts only: the minimum profit per craft (Crafting.MinProfit). Recipes under it leave the list, its shopping
  -- list, the Plan page. The label shows the minimum the list uses (Crafting.Floor): the minimum deal profit when higher.
  local minProfit = S.FitWidth(S.Button(bar, "", 90, "compact", function(self)
    UI.OpenMenu(self, function(_, root)
      for _, v in ipairs(A.Crafting.MIN_PROFITS) do
        root:CreateRadio(v > 0 and L["%s or more"]:format(U.CoinsShort(v)) or L["Any (losses too)"],
          function() return A.Crafting.MinProfit(UI.Settings()) == v end,
          function() UI.Settings().craftMinProfit = v > 0 and v or nil; A.Data.Changed() end)
      end
    end)
  end), 90)
  minProfit:Hide()
  page.minProfitButton = minProfit
  -- Crafts only (Recipe sources module): Known recipes only, on unless settings.craftUnlearned: off also lists the recipes
  -- none of your characters knows (Crafting.Rows' unlearned), with their recipe price and payback.
  local knownBtn = S.FitWidth(S.Button(bar, L["Known recipes only"], 90, "compact", function()
    local s = UI.Settings()
    s.craftUnlearned = not s.craftUnlearned or nil
    page:Refresh()
  end), 90)
  knownBtn:Hide()
  page.knownButton = knownBtn

  -- Crafts only (Recipe sources module): Can learn opens the recipes your characters can learn (UI/CanLearnList.lua).
  local learnBtn = S.FitWidth(S.Button(bar, L["Can learn"], 90, "compact", function()
    page.learnOpen = not page.learnOpen
    if page.learnOpen then page.cdOpen = nil end
    page:Refresh()
  end), 90)
  learnBtn:Hide()
  page.learnButton = learnBtn
  -- Crafts only (Profession cooldown alerts module): Transmutes opens every cooldown recipe's profit per craft and per day,
  -- and your characters' timers (UI/CooldownsList.lua).
  local cdBtn = S.FitWidth(S.Button(bar, L["Transmutes"], 90, "compact", function()
    page.cdOpen = not page.cdOpen
    if page.cdOpen then page.learnOpen = nil end
    page:Refresh()
  end), 90)
  cdBtn:Hide()
  page.cooldownsButton = cdBtn
  -- Snipe only: Show low-trust lists the low-trust deals, hits and flips too (settings.sniperShowRisky); they are left
  -- out by default. The label is the action the click does (Show low-trust, then Hide low-trust; a plain
  -- button, not a lit chip, so it never reads as a state), and the tooltip spells out the state.
  local riskyBtn = S.FitWidth(S.Button(bar, L["Show low-trust"], 90, "compact", function()
    local s = UI.Settings()
    s.sniperShowRisky = not A.Trust.ShowRisky(s) or nil
    page:RefreshSnipe()
  end), 90)
  riskyBtn:Hide()
  page.riskyButton = riskyBtn
  riskyBtn:HookScript("OnEnter", function(self)
    local tip = S.Tip(self, "ANCHOR_BOTTOM")
    if not tip then return end
    local on = A.Trust.ShowRisky(UI.Settings())
    tip:Title(L["Low-trust deals"])
    tip:Line(on and L["Low-trust deals are listed now"] or L["Low-trust deals are hidden now"], "white", true)
    tip:Hint("click", on and L["hide them"] or L["list them too"])
    tip:Show()
  end)
  riskyBtn:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  -- Snipe, Recommended view only: Min profit (settings.sniperMinProfit, SniperPicks.MinProfit: profit per unit after the
  -- AH cut; empty = the default, 0 = any profit) and Max price (settings.sniperMaxPrice, SniperPicks.MaxPrice: price now
  -- per unit; empty = no limit) open the bar on the left. The list follows them as you type (UI.MoneyBox live). An
  -- amount over SniperPicks' 1e12 bound is saved as the bound (past it MinProfit would fall back to the default).
  local Picks = A.SniperPicks
  local function saveFilter(key)
    return function(v)
      UI.Settings()[key] = v and (v > 0 or key == "sniperMinProfit") and math.min(v, 1e12) or nil
      page:RefreshSnipe()
    end
  end
  local minLabel = S.Label(bar, L["Min profit"])
  local minBox = UI.MoneyBox(bar, L["empty = %s"]:format(U.PlainMoney(Picks.DEFAULT_MIN_PROFIT)), saveFilter("sniperMinProfit"), true)
  local maxLabel = S.Label(bar, L["Max price"])
  local maxBox = UI.MoneyBox(bar, L["empty = %s"]:format(L["no limit"]), saveFilter("sniperMaxPrice"), true)
  page.minProfitBox, page.maxPriceBox = minBox, maxBox
  local filters = { minLabel, minBox, maxLabel, maxBox }
  for _, w in ipairs(filters) do w:Hide() end
  -- Disenchant only (Disenchant helper module): opens the Disenchant helper (UI/DEHelper.lua), as the Bags page's
  -- Disenchant button does.
  local helperBtn = S.FitWidth(S.Button(bar, L["Disenchant helper"], 90, "compact", function() UI.OpenDisenchant() end), 90)
  helperBtn:Hide()
  page.deHelperButton = helperBtn
  -- The rows (AGB-486), at most two. Row 1: the Min profit and Max price boxes (Sniper), then the buttons the mode shows, as
  -- many as leave room for the (?) and the main action, which end the row at the right; the buttons that do not fit go on
  -- row 2, from the left. A row with nothing in it takes no height.
  page.chipModules = {} -- mode -> the list that has section chips (set where it is created)
  function page:ArrangeBar()
    if self.arranging then return end
    self.arranging = true
    local filtersOn = minBox:IsShown()
    local hh, ch = help:GetHeight(), create:GetHeight()
    local h = math.max(help:IsShown() and hh or 0, create:IsShown() and ch or 0, filtersOn and minBox:GetHeight() or 0)
    local buttons = { helperBtn, minProfit, knownBtn, learnBtn, cdBtn, riskyBtn }
    for _, b in ipairs(buttons) do if b:IsShown() then h = math.max(h, b:GetHeight()) end end
    create:ClearAllPoints()
    create:SetPoint("TOPRIGHT", bar, "TOPRIGHT", 0, -math.floor((h - ch) / 2))
    local reserve = create:IsShown() and (create:GetWidth() + 6) or 0
    help:ClearAllPoints()
    help:SetPoint("TOPRIGHT", bar, "TOPRIGHT", -reserve, -math.floor((h - hh) / 2))
    local right = reserve + (help:IsShown() and (help:GetWidth() + 6) or 0)
    local left = 0
    if filtersOn then
      UI.FitMoneyBox(minBox, 70)
      UI.FitMoneyBox(maxBox, 70)
      local y = -math.floor(h / 2)
      left = 8 -- the page edge is the window's border: keep the text off it
      minLabel:ClearAllPoints()
      minLabel:SetPoint("LEFT", bar, "TOPLEFT", left, y)
      minBox:ClearAllPoints()
      minBox:SetPoint("LEFT", minLabel, "RIGHT", 8, 0)
      maxLabel:ClearAllPoints()
      maxLabel:SetPoint("LEFT", minBox, "RIGHT", 12, 0)
      maxBox:ClearAllPoints()
      maxBox:SetPoint("LEFT", maxLabel, "RIGHT", 8, 0)
      left = left + minLabel:GetUnboundedStringWidth() + 8 + minBox:GetWidth() + 12 + maxLabel:GetUnboundedStringWidth() + 8
        + maxBox:GetWidth() + 12
    end
    local width = bar:GetWidth() or 0
    local x, row2H = left, nil
    local on1 = filtersOn or right > 0
    for _, b in ipairs(buttons) do
      b:ClearAllPoints()
      if b:IsShown() then
        if not row2H and on1 and width > 0 and x + b:GetWidth() > width - right then x, row2H = 0, 0 end
        if row2H then
          b:SetPoint("TOPLEFT", bar, "TOPLEFT", x, -(h + 4))
          row2H = math.max(row2H, b:GetHeight())
        else
          on1 = true
          b:SetPoint("TOPLEFT", bar, "TOPLEFT", x, -math.floor((h - b:GetHeight()) / 2))
        end
        x = x + b:GetWidth() + 6
      end
    end
    -- Vendor and Crates have their own chips (their sections) on top of the list: when they fit left of the (?) and the main
    -- action they take row 1 with them, else they stay a row under it.
    for key, mod in pairs(self.chipModules) do
      local w, merged = 0, false
      if UI.GoldMode(self) == key then
        for _, c in pairs(mod.chips) do if c:IsShown() then w = w + c:GetWidth() + 6 end end
        merged = width > 0 and w + right <= width
      end
      mod.frame:SetPoint("TOPLEFT", bar, merged and "TOPLEFT" or "BOTTOMLEFT", 0, merged and 0 or -S.Compact("gap"))
    end
    local bh = row2H and (h + 4 + row2H) or h
    if math.abs((bar:GetHeight() or 0) - bh) > 0.5 then bar:SetHeight(bh) end
    self.arranging = false
  end

  -- What the (?) says, as plain text: the help spec with its status sentences (spec.status).
  function page:HelpText() return S.HelpPlain(self.infoSpec) end
  -- text: a help spec (S.Tip:Help) for a tool, or a message (a string); the spec's status is the live
  -- sentences the (?) draws under the title. The (?) shows while there is help.
  function page:SetInfo(text)
    text = text or ""
    local spec = type(text) == "table" and text or nil
    self.infoSpec = spec or (text ~= "" and { intro = text } or nil)
    self.infoFull = S.HelpPlain(self.infoSpec)
    help:SetTint((spec and spec.status and #spec.status > 0) and "gold" or nil, "muted")
    help:SetShown(self.infoSpec ~= nil)
    self:ArrangeBar()
  end
  bar:SetScript("OnSizeChanged", function() page:ArrangeBar() end)
  S.OnRelayout(function() page:ArrangeBar() end)
  page:ArrangeBar()

  -- The footer under the list of Sniper results, Crafts, Disenchant and Vendor (UI/ToolFooter.lua): the counts of the
  -- rows this refresh built and the age of Auctionator's last scan. The four lists end at its top edge; Refresh hides it
  -- for the other views and each list's refresh sets it.
  local footer = UI.CreateToolFooter(f)
  page.footer = footer

  local function money(v) return v and v > 0 and U.CoinsShort(v) or S.Color("-", "dim") end
  local function perDay(r)
    return r.perDay and string.format(r.perDay < 10 and "%.1f" or "%.0f", r.perDay) or S.Color("-", "dim")
  end

  -- Crafts: one row per cached recipe with a known price for its materials and product; with Known recipes only off, also
  -- one per recipe no character knows (Known by says Unlearned, Recipe and Pays back are theirs).
  local function pct(v) return v and string.format("%+.0f%%", v * 100) or S.Color("-", "dim") end
  local function unlearnedOn() return UI.Settings().craftUnlearned == true and A.Modules.On("recipes") end
  local TRUST_COLOR = { ok = "green", warn = "orange", bad = "red", unknown = "dim" }
  local function craftTrust(r)
    local t = r.trust
    if not t then return S.Color("-", "dim") end
    local lv = A.Trust.LEVELS[t.level]
    return S.Color(lv.label .. " " .. t.score, lv.color)
  end
  local ccols = {
    { key = "itemName", title = L["Product"], weight = 30, firstAsc = true, kind = "item" },
    { key = "who", title = L["Known by"], width = 92, firstAsc = true,
      text = function(r) return r.unlearned and S.Color(L["Unlearned"], "dim") or r.who or S.Color("-", "dim") end },
    { key = "recipePrice", title = L["Recipe"], width = 80, align = "RIGHT", drop = 3, shown = unlearnedOn,
      text = function(r) return r.unlearned and money(r.recipePrice) or S.Color("-", "dim") end },
    { key = "payback", title = L["Pays back"], width = 76, align = "RIGHT", drop = 2, shown = unlearnedOn,
      text = function(r)
        return r.payback and (r.payback == 1 and L["%s craft"] or L["%s crafts"]):format(r.payback) or S.Color("-", "dim")
      end },
    { key = "cost", title = L["Materials"], width = 88, align = "RIGHT", text = function(r) return money(r.cost) end },
    { key = "sell", title = L["Expected"], width = 88, align = "RIGHT", text = function(r) return money(r.sell) end },
    { key = "profit", title = L["Profit"], width = 88, align = "RIGHT", text = function(r) return S.Signed(r.profit) end },
    { key = "margin", title = L["Margin"], width = 60, align = "RIGHT",
      text = function(r) return r.margin and S.Color(pct(r.margin), r.profit >= 0 and "green" or "red") or pct(nil) end },
    { key = "trustScore", title = L["Trust"], width = 78, align = "RIGHT", drop = 1, text = craftTrust },
    { key = "canCraft", title = L["Make"], width = 56, align = "RIGHT",
      text = function(r)
        if r.unlearned then return S.Color("-", "dim") end -- no character can craft it
        return r.canCraft > 0 and S.Color(tostring(r.canCraft), "gold") or S.Color("0", "dim")
      end },
    { key = "saleRate", title = L["Sale rate"], width = 60, align = "RIGHT",
      text = function(r) return r.saleRate and string.format("%.0f%%", r.saleRate * 100) or S.Color("-", "dim") end },
    { key = "perDay", title = L["/day"], width = 50, align = "RIGHT", text = perDay },
  }
  local clist = UI.CreateList(f, ccols, { id = "sniper.crafts", rowH = S.Compact("rowH"), sortKey = "profit", sortAsc = false, onSort = function() page:Refresh() end,
    isSelected = function(d) return page.focus ~= nil and page.focus(d) == true end,
    onClick = function(d) page:OpenCraft(d) end,
    onTooltip = function(d, tip)
      tip = S.TipOn(tip)
      local names = A.Crafting.NamedSources(d.sources)
      tip:Gap()
      if d.unlearned then
        local lw = d.learn
        tip:Heading(L["Unlearned"])
        if d.recipePrice then tip:Money(L["Recipe price"], d.recipePrice)
        else tip:Warn(L["Recipe price unknown: not on the AH and no vendor price seen"], true) end
        if d.payback then tip:Data(L["Pays back"], (d.payback == 1 and L["%s craft"] or L["%s crafts"]):format(d.payback)) end
        if lw.ah then tip:Money(L["On the AH"], lw.ah) end
        if lw.favorGold then tip:Money(L["%d Favor at the cheapest crate fill"]:format(lw.favor), lw.favorGold) end
        local where, classic = A.RecipeSources.WhereText(lw.row)
        tip:Line(where .. (classic and (" " .. L["(Classic data: not checked in Forever)"]) or ""), nil, true)
        if lw.can then
          tip:Line(L["%s %d. Can learn: %s"]:format(lw.row.prof, lw.row.skill, A.RecipeSources.Names(lw.can, nil, 99)), nil, true)
        elseif lw.row.prof and lw.row.skill then
          tip:Line(L["Needs %s %s"]:format(lw.row.prof, lw.row.skill), nil, true)
        end
        tip:Gap()
      elseif d.knownBy and #d.knownBy > 0 then
        tip:Line(L["Known by"] .. ": " .. A.RecipeSources.Names(d.knownBy, nil, 99), nil, true)
      end
      if d.recipe.p then tip:Data(L["Profession"], d.recipe.p) end
      tip:Data(L["Materials"], tostring(#d.recipe.r))
      tip:Data(L["Makes per craft"], tostring(d.recipe.q))
      local t = d.trust
      if t then
        local lv = A.Trust.LEVELS[t.level]
        tip:Data(L["Trust"], S.Color(lv.label .. " " .. t.score .. "/100", lv.color))
        for _, c in ipairs(t.checks) do
          local pts = c.points ~= 0 and string.format("%+d  ", c.points) or ""
          tip:Line(S.Color(pts .. c.text, TRUST_COLOR[c.status] or "muted"), "white", true)
        end
      end
      if #names > 0 then tip:Foot(L["Prices from %s"]:format(table.concat(names, ", "))) end
      if d.chance then tip:Foot(L["%d%% sell chance in a day; the deposit is lost when it does not"]:format(math.floor(d.chance * 100 + 0.5))) end
    end,
    emptyText = L["No recipes cached yet: open each profession window once"] })
  clist.frame:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -S.Compact("gap"))
  clist.frame:SetPoint("BOTTOMRIGHT", footer.frame, "TOPRIGHT", 0, 0)
  clist.frame:Hide()
  page.clist = clist
  -- A craft row opens its cost/profit detail over the list (UI/CraftDetail.lua); page.craftRecipe is the open one.
  local cdetail = UI.CreateCraftDetail(f, bar, function() page:CloseCraft() end, UI.PeekItem)
  page.craftDetail = cdetail
  local learn = UI.CreateCanLearnList(f, bar)
  learn.onMessage = function(text) page:SetInfo(text) end
  page.learn = learn
  local cooldowns = UI.CreateCooldownsList(f, bar)
  cooldowns.onMessage = function(text) page:SetInfo(text) end
  page.cooldowns = cooldowns
  local de = UI.CreateDEDealsList(f, bar, footer.frame)
  de.onMessage = function(text) page:SetInfo(text); footer:Set(de.footerStats) end
  page.de = de
  local vd = UI.CreateVendorDealsList(f, bar, footer.frame)
  page.chipModules.vendor = vd
  vd.onMessage = function(text) page:SetInfo(text); footer:Set(vd.footerStats) end
  vd.onSection = function() page:Refresh() end
  page.vd = vd
  local cr = UI.CreateCratesList(f, bar)
  page.chipModules.crates = cr
  cr.onMessage = function(text) page:SetInfo(text) end
  cr.onSection = function() page:Refresh() end
  page.cr = cr

  -- ## Snipe mode ---------------------------------------------------------------
  local sn = CreateFrame("Frame", nil, f)
  sn:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -S.Compact("gap"))
  sn:SetPoint("BOTTOMRIGHT", footer.frame, "TOPRIGHT", 0, 0)
  page.snipe = sn

  local function nameOf(id) return M.NameOf(id) or (L["Item %s"]:format(id)) end
  local function linkOf(id)
    if not (C_Item and C_Item.GetItemInfo) then return nil end
    local ok, _, link = pcall(C_Item.GetItemInfo, id)
    return ok and type(link) == "string" and link or nil
  end
  local function say(fs, text, color)
    fs._t, fs._c, fs.stale = text, color, nil
    fs:SetText(text and S.Color(text, color or "muted") or "")
  end

  -- The three views share the top of the page: Recommended (the default), My list and Flips. The calibration line and
  -- the results below are the same for all.
  local function curView()
    local v = UI.Settings().sniperView
    return (v == "list" or v == "flips") and v or "picks"
  end
  local function listView() return curView() == "list" end
  local viewBar = CreateFrame("Frame", nil, sn)
  viewBar:SetPoint("TOPLEFT", sn, "TOPLEFT", 0, 0)
  viewBar:SetPoint("TOPRIGHT", sn, "TOPRIGHT", 0, 0)
  viewBar:SetHeight(26)
  local picksChip = S.FitWidth(S.Button(viewBar, L["Deals"], 130, "compact", function() page:SetView("picks") end), 130)
  local listChip = S.FitWidth(S.Button(viewBar, L["My list"], 90, "compact", function() page:SetView("list") end), 90)
  local flipsChip = S.FitWidth(S.Button(viewBar, L["Flips"], 90, "compact", function() page:SetView("flips") end), 90)
  picksChip:SetPoint("LEFT", viewBar, "LEFT", 0, 0)
  listChip:SetPoint("LEFT", picksChip, "RIGHT", 6, 0)
  flipsChip:SetPoint("LEFT", listChip, "RIGHT", 6, 0)
  page.picksChip, page.listChip, page.flipsChip = picksChip, listChip, flipsChip
  -- Opens Settings at Recommended: the limits there (min listed per day, searches per scan) shape the picks.
  local picksSettings = UI.SettingsLink(viewBar, L["Deal limits"], "market", "sniper")
  picksSettings:SetPoint("RIGHT", viewBar, "RIGHT", 0, 0)
  page.picksSettings = picksSettings
  picksSettings:HookScript("OnEnter", function(self)
    local tip = S.Tip(self, "ANCHOR_BOTTOM")
    if tip then tip:Help({ title = L["Deal limits"], intro = L["Min listed per day and deals searched per scan."], foot = L["Opens Settings > Prices and deals > Deals and the Sniper"] }):Show() end
  end)
  picksSettings:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  local slot = CreateFrame("Frame", nil, sn) -- the view's area: My list's add row and editor, or the Recommended list
  slot:SetPoint("TOPLEFT", viewBar, "BOTTOMLEFT", 0, -6)
  slot:SetPoint("TOPRIGHT", viewBar, "BOTTOMRIGHT", 0, -6)
  slot:SetHeight(26 + 6 + EDITOR_H)

  -- Add row: item box (name, id or shift-clicked link), Add, and the two seeds (each reads "Undo add" after it adds).
  local addBar = CreateFrame("Frame", nil, sn)
  addBar:SetPoint("TOPLEFT", slot, "TOPLEFT", 0, 0)
  addBar:SetPoint("TOPRIGHT", slot, "TOPRIGHT", 0, 0)
  addBar:SetHeight(26)
  local pickedID, settingText -- item id behind a shift-clicked link, valid while the box still shows its name
  local itemBox = S.SearchBox(addBar, L["Item name, id or shift-click an item"], function()
    if not settingText then pickedID = nil end
  end, 0) -- no debounce: Add reads pickedID, which has to follow the last keystroke
  itemBox:SetWidth(270)
  itemBox:SetPoint("LEFT", addBar, "LEFT", 0, 0)
  itemBox.edit:SetMaxLetters(200)
  page.itemBox = itemBox
  local addMsg = S.Text(addBar, S.FONT_SMALL, "LEFT", C.muted)

  local function takeItem(id, link) -- a shift-click on an item while the box has focus, or a pick from the suggestions
    settingText = true
    itemBox:SetText((link and U.NameFromLink(link)) or A.Market.NameOf(id) or tostring(id))
    settingText = false
    pickedID = id
  end
  UI.ItemBox(itemBox.edit, takeItem)
  UI.ItemSuggest(itemBox.edit, takeItem)
  -- The item of Auctionator's last search, one click, inside the box's right edge.
  local lastBtn = UI.LastSearchButton(itemBox, takeItem, 22)
  lastBtn:SetPoint("RIGHT", itemBox, "RIGHT", -2, 0)
  itemBox.edit:SetPoint("BOTTOMRIGHT", itemBox, "BOTTOMRIGHT", -26, 0)
  page.lastSearchButton = lastBtn

  -- Item id for what the box holds: the shift-clicked item while its name is still there, else UI.ItemIDFromText.
  local function resolve(text)
    if pickedID and trim(text) ~= "" then return pickedID end
    return UI.ItemIDFromText(text)
  end

  local function inList(id)
    for _, e in ipairs(Sn.List()) do if e.itemID == id then return true end end
    return false
  end

  -- After a bulk add, the button that did it reads "Undo add" until the next add message: a click takes back
  -- exactly the items that click put on the list. It keeps the button's width, so the row never reflows.
  local armed, undoIDs -- the bulk-add button showing Undo, and the ids it added
  local function note(text, color, btn, added)
    say(addMsg, text, color)
    if armed then armed:SetLabel(armed.addLabel) end
    armed, undoIDs = nil, nil
    if btn and added and #added > 0 then armed, undoIDs = btn, added; btn:SetLabel(L["Undo add"]) end
  end

  function page:AddItem()
    local id, why = resolve(itemBox:GetText())
    if not id then note(why, "orange"); return end
    if inList(id) then note(L["%s is already on My list."]:format(nameOf(id)), "orange"); return end
    local ok, err, reason = Sn.Add(id)
    if not ok then
      if reason == "ignored" then A.Print(err) end
      note(L["Could not add: %s"]:format(tostring(err)), "red")
      return
    end
    M.RequestName(id)
    settingText, pickedID = true, nil
    itemBox:SetText("")
    settingText = false
    note(L["Added %s."]:format(nameOf(id)), "green")
    self:RefreshSnipe()
  end

  local function addMany(btn, ids, what)
    local added, already, ignored = {}, 0, nil
    for _, id in ipairs(ids) do
      if inList(id) then already = already + 1
      else
        local ok, err, reason = Sn.Add(id)
        if ok then added[#added + 1] = id; M.RequestName(id)
        elseif reason == "ignored" then ignored = err end
      end
    end
    if ignored then A.Print(ignored) end
    local n = #added
    if #ids == 0 then note(L["Nothing %s."]:format(what), "orange")
    else note(L["Added %d new %s (%d already on My list)."]:format(n, n == 1 and L["item"] or L["items"], already), n > 0 and "green" or "muted", btn, added) end
    page:RefreshSnipe()
  end

  function page:UndoAdd()
    if not undoIDs then return end
    local n = 0
    for _, id in ipairs(undoIDs) do if Sn.Remove(id) then n = n + 1 end end
    note(L["Removed the %d %s just added."]:format(n, n == 1 and L["item"] or L["items"]), "muted")
    self:RefreshSnipe()
  end
  -- A bulk-add button: adds what ids() returns, or undoes its last add while it reads "Undo add".
  local function bulkButton(label, w, ids, what)
    local b
    b = S.FitWidth(S.Button(addBar, label, w, "compact", function()
      if armed == b then page:UndoAdd() else addMany(b, ids(), what) end
    end), w)
    b.addLabel = label
    return b
  end

  local addBtn = S.FitWidth(S.Button(addBar, L["Add"], 50, "compact", function() page:AddItem() end), 50)
  addBtn:SetPoint("LEFT", itemBox, "RIGHT", 6, 0)
  -- Enter adds what the box holds, unless it just picked a suggestion: that fills the box and waits for the next Enter.
  itemBox.edit:HookScript("OnEnterPressed", function(self) if not self.suggest.enterPicked then page:AddItem() end end)
  local wlBtn = bulkButton(L["Add Watchlist"], 100, function() return Sn.FromWatchlist() end, L["on the Watchlist"])
  wlBtn:SetPoint("LEFT", addBtn, "RIGHT", 6, 0)
  addMsg:SetPoint("LEFT", wlBtn, "RIGHT", 12, 0)
  addMsg:SetPoint("RIGHT", addBar, "RIGHT", 0, 0)
  page.addButton, page.watchlistButton = addBtn, wlBtn

  -- Snipe list editor.
  local function money(v) return v and v > 0 and U.CoinsShort(v) or S.Color("-", "dim") end
  local function goldText(copper)
    local g = copper / 10000
    return (string.format("%.4f", g):gsub("0+$", ""):gsub("%.$", ""))
  end
  local function threshText(e)
    if e.mode == "max" then return L["Max %s"]:format(U.CoinsShort(e.max)) end
    return L["%.0f%% of value"]:format(e.pct * 100)
  end
  local function openPct(e, owner)
    UI.OpenMenu(owner, function(_, root)
      for _, p in ipairs(PCT_CHOICES) do
        root:CreateRadio(string.format("%.0f%%", p * 100),
          function() return e.mode ~= "max" and math.abs((e.pct or 0) - p) < 0.001 end,
          function() Sn.Set(e.itemID, { mode = "pct", pct = p }); page:RefreshSnipe() end)
      end
    end)
  end
  local function commitMax(e, text)
    text = trim(text):gsub(",", ".")
    if text == "" then
      Sn.Set(e.itemID, { mode = "pct" })
    else
      local g = tonumber(text)
      local copper = g and math.floor(g * 10000 + 0.5)
      local ok, err = false, L["type the maximum price in gold, e.g. 1.5"]
      if copper and copper >= 1 then ok, err = Sn.Set(e.itemID, { mode = "max", max = copper }) end
      if not ok then note(L["Max price not set: %s"]:format(tostring(err)), "red") end
    end
    page:RefreshSnipe()
  end
  local ecols = {
    { key = "itemName", title = L["My list"], weight = 30, firstAsc = true, kind = "item" },
    { key = "buyAt", title = L["Buy at"], width = 112, nosort = true, kind = "button",
      label = threshText, click = openPct },
    { key = "maxG", title = L["Max (gold)"], width = 84, nosort = true, kind = "edit", placeholder = L["gold"],
      value = function(e) return e.mode == "max" and goldText(e.max) or "" end, commit = commitMax },
    { key = "value", title = L["Market value"], width = 110, align = "RIGHT", text = function(e) return money(e.value) end },
    { key = "thr", title = L["Buys up to"], width = 100, align = "RIGHT",
      text = function(e) return e.thr and S.Color(U.CoinsShort(e.thr), "gold") or S.Color(L["no value"], "dim") end },
    { key = "remove", title = "", width = 76, nosort = true, kind = "button",
      label = function() return L["Remove"] end,
      click = function(e) Sn.Remove(e.itemID); page:RefreshSnipe() end },
  }
  local elist = UI.CreateList(sn, ecols, { id = "sniper.extras", sortKey = "itemName", sortAsc = true, rowH = S.Compact("rowH"),
    onSort = function() page:RefreshSnipe() end,
    onClick = function(d) UI.PeekItem(d.itemID) end,
    onTooltip = function(d, tip)
      tip = S.TipOn(tip)
      tip:Gap()
      if d.value then
        tip:Money(L["Market value"], d.value)
        tip:Data(L["Buys up to"], d.thr and U.Coins(d.thr, true) or "-")
        tip:Data(L["Rule"], threshText(d))
        tip:Foot(L["Market value is the 14-day median, or the median since a price step."])
      else
        tip:Warn(L["No market value yet: the scan skips it unless it has a fixed maximum."], true)
      end
    end,
    emptyText = L["My list is empty.\nType or shift-click an item into the box above, or add your Watchlist."] })
  elist.frame:SetPoint("TOPLEFT", addBar, "BOTTOMLEFT", 0, -6)
  elist.frame:SetPoint("TOPRIGHT", addBar, "BOTTOMRIGHT", 0, -6)
  elist.frame:SetHeight(EDITOR_H)
  page.elist = elist

  -- The trust of a row (Deals, scan results, Flips): "Low 23" in its level's colour; the same words as the Deals you bought
  -- line and the detail pane.
  local function trustText(h)
    local t = h.trust
    if not t then return S.Color("-", "dim") end
    local lv = A.Trust.LEVELS[t.level]
    return S.Color(lv.label .. " " .. t.score, lv.color)
  end
  -- The trust level on a tooltip: one row; the checks are in the detail pane a click opens (trustHint, last).
  local function trustLine(tip, t)
    local lv = A.Trust.LEVELS[t.level]
    tip:Data(L["Trust"], S.Color(lv.label .. " " .. t.score .. "/100", lv.color))
  end
  local function trustHint(tip) tip:Hint("click", L["see each trust check"]) end

  -- Recommended: SniperPicks rows, best first. Click shows the item.
  local function tagsText(r)
    local t = {}
    if r.flips and r.flips > 0 and r.flipROI then
      t[#t + 1] = S.Color(L["flipped %d, %+.0f%%"]:format(r.flips, r.flipROI * 100), r.flipROI > 0 and "green" or "orange")
    end
    if inList(r.itemID) then t[#t + 1] = S.Color(L["on My list"], "gold") end
    return #t > 0 and table.concat(t, ", ") or S.Color("-", "dim")
  end
  local pcols = {
    { key = "itemName", title = L["Item"], weight = 26, firstAsc = true, kind = "item" },
    { key = "current", title = L["Price now"], width = 84, align = "RIGHT", firstAsc = true, text = function(r) return money(r.current) end },
    { key = "value", title = L["Market value"], width = 84, drop = 4, align = "RIGHT", text = function(r) return money(r.value) end },
    { key = "pct", title = L["% of value"], width = 72, align = "RIGHT", firstAsc = true,
      text = function(r) return S.Color(string.format("%.0f%%", r.pct * 100), "green") end },
    { key = "profit", title = L["Profit / unit"], width = 84, align = "RIGHT", text = function(r) return S.Signed(r.profit) end },
    { key = "trustScore", title = L["Trust"], width = 66, drop = 3, align = "RIGHT", text = trustText },
    { key = "margin", title = L["Margin"], width = 62, drop = 6, align = "RIGHT",
      text = function(r) return S.Color(string.format("%+.0f%%", r.margin * 100), "green") end },
    { key = "volume", title = L["Listed / day"], width = 76, drop = 5, align = "RIGHT", text = function(r) return string.format("%.0f", r.volume) end },
    { key = "age", title = L["Age"], width = 60, drop = 7, align = "RIGHT", nosort = true, text = function() return L["today"] end }, -- every pick was seen today
    { key = "tags", title = "", weight = 18, nosort = true, text = tagsText },
  }
  local plist = UI.CreateList(sn, pcols, { id = "sniper.pending", sortKey = "score", sortAsc = false, rowH = S.Compact("rowH"), minFlex = 330,
    dropAnySize = true,
    isSelected = function(r) return page:IsSelected("pick", r) end,
    onSort = function() page:RefreshSnipe() end,
    onClick = function(r) page:Select("pick", r) end,
    onTooltip = function(r, tip)
      tip = S.TipOn(tip)
      tip:Gap()
      tip:Money(L["Price now"], r.current)
      tip:Money(L["Market value"], r.value)
      tip:Data(L["Of market value"], string.format("%.0f%%", r.pct * 100))
      tip:Money(L["Profit per unit"], r.profit, true)
      tip:Data(L["Listed / day"], string.format("%.0f", r.volume))
      tip:Data(L["Held"], tostring(r.held))
      if r.flips and r.flips > 0 and r.flipROI then
        tip:Data(L["Your flips"], L["%d, average ROI %+.0f%%"]:format(r.flips, r.flipROI * 100))
        if r.score > r.profit then tip:Good(L["They rank it higher"]) end
      end
      if r.trust then trustLine(tip, r.trust) end
      tip:Foot(L["Market value is the %d-day median; profit is net of the %.0f%% AH cut."]:format(r.days, Sn.Cut() * 100))
      tip:Foot(L["The listing may be gone. Scan checks it live."])
      if r.trust then trustHint(tip) end
    end,
    emptyText = "" })
  plist.frame:SetPoint("TOPLEFT", slot, "TOPLEFT", 0, 0)
  plist.frame:SetPoint("BOTTOMRIGHT", slot, "BOTTOMRIGHT", 0, 0)
  page.plist = plist

  -- Why nothing is recommended, as the empty list's line and reason: a quip (S.Quip), then the counts of what each rule
  -- left out (SniperPicks st), the largest first, and what to change. `waiting`: a Min profit just raised hid every row
  -- before the walk at the new minimum is done.
  local function picksEmpty(st, waiting)
    if st.pending or waiting then return L["Looking through Auctionator's prices for deals..."] end
    if st.seen == 0 then
      return L["No Auctionator prices yet. Run a scan in Auctionator and the deals it finds show here."]
    end
    local s = UI.Settings()
    local parts = {}
    local function add(n, text, a) if n > 0 then parts[#parts + 1] = { n = n, i = #parts, text = text:format(n, a) } end end
    add(st.noPrice, L["%d without a price"])
    add(st.stale, L["%d not seen today (run an Auctionator scan)"])
    add(st.noHistory, L["%d with under %s days of prices"], Picks.MIN_DAYS)
    add(st.volatile, L["%d with prices too unsteady to trust"])
    add(st.lowVolume, L["%d under %s listed per day"], Picks.MinVolume(s))
    add(st.notCheap, L["%d above %s%% of the market value"], string.format("%.0f", Sn.DefaultPct() * 100))
    add(st.flooded, L["%d cheap only because far more are listed than usual"])
    add(st.settled, L["%d already as cheap yesterday (the price fell and stayed)"])
    add(st.unscanned, L["%d cheap today, but the day before was not scanned (the price may have fallen then and stayed)"])
    add(st.lowProfit, L["%d under %s profit per unit"], U.CoinsShort(Picks.MinProfit(s)))
    table.sort(parts, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.i < b.i end)
    local counts = {}
    for i, p in ipairs(parts) do counts[i] = p.text end
    local lines = { L["Looked at %d items, none a deal: %s"]:format(st.seen, table.concat(counts, " \194\183 ")),
      L["Lower Min profit, change Deal limits, or change \"Default buy price\" in Settings > Prices and deals > Deals and the Sniper."] }
    if st.lowProfit > 0 then lines[#lines + 1] = L["Current min profit: %s"]:format(U.CoinsShort(Picks.MinProfit(s))) end
    if st.notCheap > 0 then
      lines[#lines + 1] = L["Current Default buy price: %s%% of the market value"]:format(string.format("%.0f", Sn.DefaultPct() * 100))
    end
    return S.Quip(), table.concat(lines, "\n")
  end

  function page:SetView(which)
    UI.Settings().sniperView = (which == "list" or which == "flips") and which or nil
    self:RefreshSnipe()
  end

  -- The last scan or purchase message (say(scanMsg, ...)); the (?) shows it (page:SnipeInfo).
  local scanMsg = { SetText = function() page:SnipeInfo() end }
  page.scanMsg = scanMsg

  -- Calibration: what happened to the Sniper deals you bought, per trust level of the hit. Shows whether
  -- the trust score works; hovering a level lists its top items.
  local DOT = " \194\183 "
  local calib = CreateFrame("Frame", nil, sn)
  calib:SetPoint("TOPLEFT", elist.frame, "BOTTOMLEFT", 0, -6)
  calib:SetPoint("TOPRIGHT", elist.frame, "BOTTOMRIGHT", 0, -6)
  calib:SetHeight(CALIB_H)
  page.calib = calib
  local calibHead = S.Text(calib, S.FONT_SMALL, "LEFT", C.muted)
  calibHead:SetPoint("LEFT", calib, "LEFT", 10, 0)
  page.calibHead = calibHead
  local function share(v) return v and string.format("%.0f%%", v * 100) or "-" end
  local function vs(v) return v and string.format("%+.0f%%", v * 100) or "-" end
  local function outcome(g)
    local parts = { L["%d bought, %d resold"]:format(g.bought, g.sold) }
    if g.stuck > 0 then parts[#parts + 1] = L["%s stuck"]:format(g.stuck) end
    if g.pending > 0 then parts[#parts + 1] = L["%s too recent"]:format(g.pending) end
    return table.concat(parts, ", ")
  end
  local calibCells = {}
  page.calibCells = calibCells
  for _, lv in ipairs(A.Outcomes.LEVELS) do
    local b = CreateFrame("Button", nil, calib)
    b:SetHeight(CALIB_H)
    b:SetPoint("LEFT", calibHead, "RIGHT", 14, 0)
    b.fs = S.Text(b, S.FONT_SMALL, "LEFT")
    b.fs:SetPoint("LEFT", b, "LEFT", 0, 0)
    b.level = lv
    b:SetScript("OnEnter", function(self)
      local cal = page.calibration
      if not cal then return end
      local g, info = cal.levels[lv], A.Trust.LEVELS[lv]
      local tip = S.Tip(self, "ANCHOR_BOTTOM")
      if not tip then return end
      tip:Title(L["%s trust deals you bought"]:format(info.label))
      tip:Gap()
      tip:Data(L["Deals"], tostring(g.lots))
      tip:Line(outcome(g), nil, true)
      tip:Data(L["Resold"], share(g.share))
      if g.expected > 0 then
        tip:Gap()
        tip:Money(L["Realised"], math.floor(g.realised + 0.5))
        tip:Money(L["Expected"], math.floor(g.expected + 0.5))
        tip:Data(L["Versus expected"], vs(g.vs))
      end
      if #(g.top or {}) > 0 then tip:Heading(L["Items"]) end
      for _, it in ipairs(g.top or {}) do
        tip:Data(it.name or tostring(it.key), outcome(it) .. (it.vs and (DOT .. L["%s vs expected"]:format(vs(it.vs))) or ""))
      end
      tip:Foot(L["Resold counts the units old enough to judge (%dd)."]:format(A.Outcomes.STUCK_DAYS))
      tip:Show()
    end)
    b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    calibCells[#calibCells + 1] = b
  end

  -- The line shortens to fit the width: the full summary, then a short summary, then cells without the
  -- realised vs expected share, then the empty levels dropped and the last levels dropped until it fits.
  local function layoutCalibration(cal, tier, room)
    local d = cal.deals
    if tier == 1 then
      calibHead:SetText(L["Deals you bought: %d%sresold %s%srealised vs expected %s"]:format(d.lots, DOT, share(d.share), DOT, vs(d.vs)))
    else
      calibHead:SetText(L["Deals %d%sresold %s%s%s vs expected"]:format(d.lots, DOT, share(d.share), DOT, vs(d.vs)))
    end
    local used, prev = calibHead:GetStringWidth(), calibHead
    for _, b in ipairs(calibCells) do b:Hide() end
    for _, b in ipairs(calibCells) do
      local g, info = cal.levels[b.level], A.Trust.LEVELS[b.level]
      if tier < 4 or g.lots > 0 then
        local tail = tier >= 3 and string.format(" %d%s%s", g.lots, DOT, share(g.share))
          or string.format(" %d%s%s%s%s", g.lots, DOT, share(g.share), DOT, vs(g.vs))
        b.fs:SetText(S.Color(info.label, info.color) .. S.Color(tail, "muted"))
        local w = b.fs:GetStringWidth() + 4
        used = used + 14 + w
        if tier == 4 and used > room then break end
        b:SetWidth(w)
        b:ClearAllPoints()
        b:SetPoint("LEFT", prev, "RIGHT", 14, 0)
        b:Show()
        prev = b
      end
    end
    return used <= room
  end

  function page:FitCalibration()
    local cal = self.calibration
    if not cal or cal.deals.lots == 0 then return end
    local room = (calib:GetWidth() or 0) - 20
    if room <= 0 then layoutCalibration(cal, 1, math.huge) return end
    for tier = 1, 3 do
      if layoutCalibration(cal, tier, room) then return end
    end
    layoutCalibration(cal, 4, room)
  end
  calib:SetScript("OnSizeChanged", function() page:FitCalibration() end)
  S.OnRelayout(function() page:FitCalibration() end)

  function page:RefreshCalibration()
    local cal = A.Outcomes.Calibration(A.DB.Get(), time())
    self.calibration = cal
    if cal.deals.lots == 0 then
      calibHead:SetText(L["Deals you bought: none yet. Sniper buys are followed to their resale here, by trust level."])
      for _, b in ipairs(calibCells) do b:Hide() end
      return
    end
    self:FitCalibration()
  end

  -- Results table.
  local buying   -- the hit behind the pending commodity purchase
  local function pendingFor(h)
    local p = Sn.Pending()
    if not (p and buying and h.itemID == p.itemID) then return nil end
    if buying.auctionID ~= h.auctionID then return nil end
    return p
  end
  local function buyLabel(h)
    local p = pendingFor(h)
    if not p then return L["Buy"] end
    if p.status == "confirm" then return L["Confirm %d\195\151 @ %s"]:format(p.qty, U.Coins(p.unitPrice, true)) end
    if p.status == "refused" then return p.offer and L["New price: %s"]:format(U.Coins(p.unitPrice, true)) or L["Not bought"] end
    if p.status == "sent" then return L["Sent..."] end
    return p.kind == "item" and L["Checking..."] or L["Getting price..."]
  end
  local function buyEnabled(h)
    local p = Sn.Pending()
    if not p then return Sn.Ready() end
    local mine = pendingFor(h)
    return mine ~= nil and (mine.status == "confirm" or (mine.status == "refused" and mine.offer == true))
  end
  function page:BuyClick(h)
    local p = pendingFor(h)
    if p then
      if p.status == "confirm" or (p.status == "refused" and p.offer) then
        local ok, why, info = Sn.Confirm()
        if why == "ask" then self:Ask(info)
        elseif ok then say(scanMsg, L["Purchase sent, waiting for the AH..."], "muted")
        else say(scanMsg, L["Not bought: %s"]:format(Sn.ReasonText(why)), "red") end
        self:RefreshScan()
      end
      return
    end
    local ok, why = Sn.Buy(h, h.units and h.units > 0 and h.units or h.qty)
    if not ok then
      say(scanMsg, L["Not bought: %s"]:format(Sn.ReasonText(why)), "red")
    elseif h.commodity then
      buying = h
      say(scanMsg, L["Getting the current price for %s units..."]:format(h.qty), "muted")
    else
      buying = h
      say(scanMsg, L["Checking the listing again before the bid..."], "muted")
    end
    self:RefreshScan()
  end

  -- The dialog's Buy button is the only press that approves an ask.
  function page:Ask(info)
    if showAsk(info) then say(scanMsg, L["Press Buy in the window to pay."], "gold")
    else say(scanMsg, ASK_UNAVAILABLE, "red") end
  end

  function page:ConfirmAsked(approval)
    local ok, why, info = Sn.Confirm(approval)
    if why == "ask" then self:Ask(info)
    elseif ok then say(scanMsg, L["Purchase sent, waiting for the AH..."], "muted")
    else say(scanMsg, L["Not bought: %s"]:format(Sn.ReasonText(why)), "red") end
    self:RefreshScan()
  end

  -- Buy next (key binding or wheel up): starts the top listing's purchase, the next press confirms it.
  function page:BuyNext()
    local before = Sn.Pending()
    local top = (not before) and Sn.Queue()[1] or nil
    local ok, why, info = Sn.BuyPress()
    if why == "ask" then self:Ask(info)
    elseif not ok then
      say(scanMsg, L["Not bought: %s"]:format(Sn.ReasonText(why)), "red")
    elseif before and before.status == "confirm" then
      say(scanMsg, L["Purchase sent, waiting for the AH..."], "muted")
    elseif top then
      buying = top
      say(scanMsg, top.commodity and (L["Getting the current price for %s units..."]:format(top.units or top.qty))
        or L["Checking the listing again before the bid..."], "muted")
    end
    self:RefreshScan()
  end

  -- Wheel over the results: up = Buy next, its confirm only after Sniper.WHEEL_PAUSE with no tick (the bar on
  -- the Confirm button fills over it); down only scrolls. Returns true when the tick was a buy action.
  function page:Wheel(delta)
    if UI.Settings().sniperWheel ~= true then return false end
    if not Sn.Ready() or delta <= 0 then Sn.WheelPress(delta); return false end
    local before = Sn.Pending()
    local top = (not before) and Sn.Queue()[1] or nil
    local ok, why, info = Sn.WheelPress(delta)
    if why == "ask" then self:Ask(info)
    elseif not ok then
      say(scanMsg, before and before.status == "confirm" and Sn.Pending() and Sn.Pending().status == "confirm"
        and L["Pause on the wheel until the bar fills, then tick again to buy."] or (L["Not bought: %s"]:format(Sn.ReasonText(why))), "orange")
    elseif before and before.status == "confirm" then
      say(scanMsg, L["Purchase sent, waiting for the AH..."], "muted")
    elseif top then
      buying = top
      say(scanMsg, top.commodity and (L["Getting the current price for %s units..."]:format(top.units or top.qty))
        or L["Checking the listing again before the bid..."], "muted")
    end
    self:RefreshScan()
    return true
  end

  local function pctText(h)
    local good = h.unitPrice <= h.threshold
    return S.Color(string.format("%.0f%%", h.pctOfValue * 100), good and "green" or "orange")
  end
  local rcols = {
    { key = "rank", title = L["#"], width = 30, align = "RIGHT", firstAsc = true,
      text = function(h) return h.inBudget and S.Color(tostring(h.rank), "gold") or S.Color("-", "dim") end },
    { key = "itemName", title = L["Item"], weight = 26, firstAsc = true, kind = "item" },
    { key = "unitPrice", title = L["Unit price"], width = 78, align = "RIGHT", firstAsc = true,
      text = function(h) return U.CoinsShort(h.unitPrice) end },
    { key = "pctOfValue", title = L["% of value"], width = 78, drop = 3, align = "RIGHT", firstAsc = true, text = pctText },
    { key = "trustScore", title = L["Trust"], width = 78, drop = 2, align = "RIGHT", text = trustText },
    { key = "qty", title = L["Qty"], width = 44, drop = 4, align = "RIGHT", text = function(h) return tostring(h.qty) end },
    { key = "estProfitUnit", title = L["Profit / unit"], width = 84, align = "RIGHT", text = function(h) return S.Signed(h.estProfitUnit) end },
    { key = "margin", title = L["Margin"], width = 62, drop = 7, align = "RIGHT",
      text = function(h) return S.Color(string.format("%+.0f%%", h.margin * 100), h.margin >= 0 and "green" or "red") end },
    { key = "ageSec", title = L["Age"], width = 66, drop = 8, align = "RIGHT", firstAsc = true,
      text = function(h) return h.ageSec and U.Ago(h.ageSec) or S.Color("-", "dim") end },
    { key = "estProfit", title = L["Profit total"], width = 84, drop = 5, align = "RIGHT", text = function(h) return S.Signed(h.estProfit) end },
    { key = "chance", title = L["Sells"], width = 96, drop = 6, align = "RIGHT",
      sortValue = function(h) return not h.noData and h.chance or nil end, -- a no-data row has no chance to sort by
      text = function(h)
        if h.noData then return S.Color(A.SellChance.NO_DATA, "muted") end
        local c = h.confidence == "high" and "green" or (h.confidence == "medium" and "muted" or "orange")
        return string.format("%.0f%% ", (h.chance or 0) * 100) .. S.Color(U.ConfText(h.confidence or ""), c)
      end },
    { key = "buy", title = "", width = 150, nosort = true, kind = "button",
      label = buyLabel, enabled = buyEnabled, click = function(h) page:BuyClick(h) end,
      fill = function(h) -- the wheel pause on the armed purchase's Confirm
        local p = pendingFor(h)
        if not (p and p.status == "confirm") or UI.Settings().sniperWheel ~= true then return nil end
        return Sn.WheelProgress()
      end },
    { key = "cancel", title = "", width = 66, nosort = true, kind = "button",
      label = function(h) local p = pendingFor(h); return p and p.status ~= "sent" and L["Cancel"] or nil end,
      click = function()
        Sn.CancelPurchase(askShown ~= nil); buying = nil
        say(scanMsg, L["Purchase cancelled."], "muted")
        page:RefreshScan()
      end },
  }
  local rlist = UI.CreateList(sn, rcols, { id = "sniper.ranks", sortKey = "rank", sortAsc = true, rowH = S.Compact("rowH"),
    dropAnySize = true,
    isSelected = function(h) return page:IsSelected("hit", h) or (page.focus ~= nil and page.focus(h) == true) end,
    onSort = function() page:RefreshScan() end,
    onClick = function(h) page:Select("hit", h) end,
    onTooltip = function(h, tip)
      tip = S.TipOn(tip)
      tip:Gap()
      if not h.inBudget then tip:Warn(L["Outside the budget or no net profit: not on the buy list."], true) end
      tip:Money(L["Market value"], h.value)
      tip:Money(L["You pay each"], h.unitPrice)
      tip:Data(L["Of market value"], string.format("%.0f%%", h.pctOfValue * 100))
      tip:Money(L["Net each"], h.value - math.floor(h.value * (h.cut or A.Sniper.Cut())))
      tip:Data(L["Quantity"], tostring(h.qty))
      tip:Money(L["Profit"], h.estProfit, true)
      if h.noData then
        tip:Gap()
        tip:Warn(L["No usable sell chance yet"])
        tip:Money(L["Rank score"], math.floor(h.score or 0))
      elseif h.chance then
        tip:Gap()
        tip:Data(L["Sell chance in %dh"]:format(h.horizon), string.format("%.0f%%", h.chance * 100))
        tip:Data(L["Confidence"], U.ConfText(h.confidence))
        tip:Money(L["Rank score"], math.floor(h.score or 0))
        tip:Line(L["Rank = profit per unit x sell chance"], "calc")
      end
      if h.trust then trustLine(tip, h.trust) end
      if h.flipN and h.flipN > 0 and h.flipROI then
        tip:Data(L["Your flips"], L["%d, average ROI %+.0f%%"]:format(h.flipN, h.flipROI * 100))
      end
      tip:Foot(L["Net is the market value after the %.0f%% AH cut."]:format((h.cut or A.Sniper.Cut()) * 100))
      if h.noData then tip:Foot(L["Ranked after the listings with data; the score comes from the average sell chance of everything you posted."]) end
      if h.confText and h.confText ~= "" then tip:Foot(h.confText) end
      tip:Foot(h.commodity and L["Commodity: Buy quotes the price, a second press confirms it."]
        or L["Single auction: Buy searches it again, a second press pays the buyout."])
      if h.trust then trustHint(tip) end
    end,
    emptyText = "" })
  rlist.frame:SetPoint("TOPLEFT", calib, "BOTTOMLEFT", 0, -2)
  rlist.frame:SetPoint("BOTTOMRIGHT", sn, "BOTTOMRIGHT", 0, 0)
  page.rlist = rlist

  -- Flips (AGB-450): every item cheaper on one AH than it resells for on the other, both ways, from the prices of earlier
  -- scans at each (Blackwater.Flips). Low-trust rows are left out unless Show risky is on, and counted. Nothing here
  -- buys: to buy one, open the buy-side AH and scan there.
  local ahName = A.SniperDetail.AHName
  local function listedText(r)
    local age = r.age and U.Ago(r.age) or L["today"]
    return r.listed and (string.format("%d", r.listed) .. DOT .. age) or age
  end
  local fcols = {
    { key = "itemName", title = L["Item"], weight = 26, firstAsc = true, kind = "item" },
    { key = "typeText", title = L["Type"], width = 132, drop = 1, firstAsc = true, text = function(r) return r.typeText end },
    { key = "listed", title = L["Listed"], width = 104, drop = 3, align = "RIGHT", text = listedText },
    { key = "buy", title = L["Buy"], width = 72, align = "RIGHT", firstAsc = true, text = function(r) return U.CoinsShort(math.floor(r.buy + 0.5)) end },
    { key = "afterCut", title = L["Net"], width = 84, drop = 2, align = "RIGHT", text = function(r) return U.CoinsShort(math.floor(r.afterCut + 0.5)) end },
    { key = "profit", title = L["Profit"], width = 76, align = "RIGHT", text = function(r) return S.Signed(math.floor(r.profit + 0.5)) end },
    { key = "roi", title = L["Margin"], width = 62, align = "RIGHT", text = function(r) return S.Color(string.format("%+.0f%%", r.roi * 100), "green") end },
    { key = "trustScore", title = L["Trust"], width = 78, align = "RIGHT", text = trustText },
  }
  local flist = UI.CreateList(sn, fcols, { id = "sniper.flips", sortKey = "profit", sortAsc = false, rowH = S.Compact("rowH"),
    dropAnySize = true,
    isSelected = function(r) return page:IsSelected("flip", r) end,
    onSort = function() page:RefreshSnipe() end,
    onClick = function(r) page:Select("flip", r) end,
    onTooltip = function(r, tip)
      tip = S.TipOn(tip)
      tip:Gap()
      tip:Data(L["Type"], r.typeText)
      tip:Money(L["Buy"], math.floor(r.buy + 0.5))
      tip:Money(L["Sell"], math.floor(r.sell + 0.5))
      tip:Money(L["Net"], math.floor(r.afterCut + 0.5))
      tip:Money(L["Profit"], math.floor(r.profit + 0.5), true)
      tip:Data(L["Margin"], string.format("%+.0f%%", r.roi * 100), r.roi >= 0 and "green" or "red")
      if r.trust then trustLine(tip, r.trust) end
      tip:Foot(L["Buy and sell are market values; net is after the %.0f%% AH cut."]:format(r.cut * 100))
      tip:Foot(L["To buy it, open the %s and scan there: this price is from an earlier scan."]:format(ahName(r.buyAH)))
      if r.trust then trustHint(tip) end
    end,
    emptyText = "" })
  -- Flips has its own footer under its list: the view's area sits above the results, whose footer is the page's.
  local flipFooter = UI.CreateToolFooter(slot)
  page.flipFooter = flipFooter
  flist.frame:SetPoint("TOPLEFT", slot, "TOPLEFT", 0, 0)
  flist.frame:SetPoint("BOTTOMRIGHT", flipFooter.frame, "TOPRIGHT", 0, 0)
  flist.frame:Hide()
  page.flist = flist

  -- The rows of Blackwater.Flips, kept while nothing they read moved: the trade records, the price data, the minimum
  -- deal profit, and an hour of the clock (trust reads the age of the price). Computing them reads trust for every
  -- profitable row; a price's age shown is worked out per refresh from the time on the row.
  local flipMemo
  function page:FlipData()
    local db, now = A.DB.Get(), time()
    local key = table.concat({ A.Data.tradeVersion, A.History and A.History.Stamp() or 0, tostring(db.settings.dealMinProfit),
      math.floor(now / 3600) }, "|")
    if not (flipMemo and flipMemo.db == db and flipMemo.key == key) then
      flipMemo = { db = db, key = key, data = A.Blackwater.Flips(db, now) }
    end
    return flipMemo.data
  end

  -- The rows to show: the low-trust ones left out unless Show risky is on, names and texts for the shown rows only,
  -- sorted by the header. Returns the rows, the number hidden and the items compared.
  function page:FlipRows()
    local data = self:FlipData()
    local rows, hidden = A.Trust.Filter(data.rows, A.Trust.ShowRisky(UI.Settings()))
    if rows == data.rows then -- sorted in place: never the cached list
      rows = {}
      for i, r in ipairs(data.rows) do rows[i] = r end
    end
    local now = time()
    local home, bw = ahName("faction"), ahName("blackwater")
    local types = { toBW = home .. " -> " .. bw, toHome = bw .. " -> " .. home }
    for _, r in ipairs(rows) do
      if r.itemID then
        r.itemName = M.NameOf(r.itemID)
        if not r.itemName then M.RequestName(r.itemID); r.itemName = L["Item %s"]:format(r.itemID) end
      else
        r.itemName = r.name
      end
      r.typeText = types[r.dir]
      r.age = r.priceAt and math.max(0, now - r.priceAt) or nil
      r.trustScore = r.trust and r.trust.score or -1
    end
    return Q.Sort(rows, flist.sortKey, flist.sortAsc), hidden, data.count
  end

  -- The detail pane (AGB-451): a click on a scan listing, a Recommended deal or a Flips row selects it and the pane on the
  -- right says why it is there (Ledger/SniperDetail.lua). It narrows the lists, which drop their optional columns for
  -- it. Clicking the selected row, the x or leaving the view closes it; Market graph opens the item peek. One
  -- selection at a time: { kind = "hit" | "pick" | "flip", itemID, auctionID (hit), key and dir (flip) }.
  local detail = UI.CreateSniperDetail(sn, {
    onClose = function() page:Select() end,
    onItem = function(itemID) UI.PeekItem(itemID) end })
  page.detail = detail
  local PANE_GAP = 6
  local function sameRow(sel, r)
    if sel.itemID ~= r.itemID then return false end
    if sel.kind == "hit" then return sel.auctionID == r.auctionID end
    if sel.kind == "flip" then return sel.key == r.key and sel.dir == r.dir end
    return true
  end
  local function selected(sel)
    local list = sel.kind == "hit" and page.hits or sel.kind == "pick" and page.picks or page.flips
    for _, r in ipairs(list or {}) do if sameRow(sel, r) then return r end end
  end
  function page:IsSelected(kind, r) return self.sel ~= nil and self.sel.kind == kind and sameRow(self.sel, r) end

  -- Select a row (the same row again, or no row: close the pane); force keeps it open.
  function page:Select(kind, r, force)
    local was = self.sel
    self.focus = nil -- the highlight a Plan jump left gives way to the player's own selection
    if r and not (force or not self:IsSelected(kind, r)) then r = nil end
    self.sel = r and { kind = kind, itemID = r.itemID, auctionID = r.auctionID, key = r.key, dir = r.dir } or nil
    if was or self.sel then
      self:RefreshDetail()
      rlist:RefreshSelection(); plist:RefreshSelection(); flist:RefreshSelection()
    end
  end

  -- Where the pane sits and how much room the lists give it. A Recommended or Flips row's pane runs the page's height
  -- under the view chips and narrows both lists (the Recommended or Flips list in the top area, the results below). A
  -- scan listing's pane sits beside the results alone, from under the calibration strip down: the top area (My list's
  -- add row and editor, whose columns cannot give way) keeps its width. Width: at most 42% of the page and 280 px
  -- grown with the text size.
  function page:ArrangePane()
    local W = sn:GetWidth() or 0
    local sel = self.sel
    local on = sel ~= nil and detail.frame:IsShown() and W > 0
    local dx, topDX, full = 0, 0, false
    if on then
      local k = math.max(1, math.ceil(select(2, S.Fonts.normal:GetFont()) or 12) / 12)
      local pw = math.min(math.floor(W * 0.42), math.ceil(280 * k))
      dx = pw + PANE_GAP
      full = sel.kind ~= "hit"
      topDX = full and dx or 0
      detail.frame:ClearAllPoints()
      if full then detail.frame:SetPoint("TOPRIGHT", viewBar, "BOTTOMRIGHT", 0, -6)
      else detail.frame:SetPoint("TOPRIGHT", calib, "BOTTOMRIGHT", 0, -2) end
      detail.frame:SetPoint("BOTTOMRIGHT", sn, "BOTTOMRIGHT", 0, 0)
      detail.frame:SetWidth(pw)
    end
    if dx == self.paneDX and topDX == self.paneTopDX then return end
    self.paneDX, self.paneTopDX = dx, topDX
    slot:ClearAllPoints()
    slot:SetPoint("TOPLEFT", viewBar, "BOTTOMLEFT", 0, -6)
    slot:SetPoint("TOPRIGHT", viewBar, "BOTTOMRIGHT", -topDX, -6)
    rlist.frame:ClearAllPoints()
    rlist.frame:SetPoint("TOPLEFT", calib, "BOTTOMLEFT", 0, -2)
    rlist.frame:SetPoint("BOTTOMRIGHT", sn, "BOTTOMRIGHT", -dx, 0)
  end

  -- Show, refresh or close the pane for the selection: the row is found again in its list (a listing that was bought,
  -- a deal that left Recommended or a view that is not showing closes it). Called after each list refresh.
  function page:RefreshDetail()
    local sel, row = self.sel, nil
    if sel then
      local v = curView()
      if (sel.kind == "pick" and v ~= "picks") or (sel.kind == "flip" and v ~= "flips") then sel = nil
      else row = selected(sel) end
    end
    if not row then
      self.sel = nil
      if detail.frame:IsShown() then
        detail:Hide()
        self:ArrangePane()
      end
      return
    end
    local now = time()
    local stamp = row == self.detailRow and math.floor(now / 30) == self.detailBucket
    if stamp and detail.frame:IsShown() then return end
    self.detailRow, self.detailBucket = row, math.floor(now / 30)
    detail.frame:Show() -- ArrangePane reads it; Show lays the lines out
    self:ArrangePane()
    detail:Show(A.SniperDetail.Build(sel.kind, row, now), row.itemName)
  end

  -- Snipe mode fits its height and width: the item box gives up width (down to 140 px) so the add message
  -- keeps 160 px; the view bar and the editor (or the Recommended list in its place) take TOP_SHARE of the
  -- height, giving up rows (down to two) so the results keep their header and three rows.
  function page:ArrangeSnipe()
    local W, Hgt = sn:GetWidth() or 0, sn:GetHeight() or 0
    if W <= 0 or Hgt <= 0 then return end
    local btns = addBtn:GetWidth() + wlBtn:GetWidth() + 12
    itemBox:SetWidth(math.max(140, math.min(270, W - btns - 12 - 160)))
    local top = 26 + 6 + 26 + 6
    local others = top + 6 + CALIB_H + 2
    local resultsMin = rlist.headerH + 3 * rlist.rowH + 8
    local editorMin = elist.headerH + 2 * elist.rowH + 8
    local h = math.max(editorMin, math.min(math.floor(Hgt * TOP_SHARE) - top, Hgt - others - resultsMin))
    elist.frame:SetHeight(h)
    slot:SetHeight(26 + 6 + h)
    self:ArrangePane()
  end
  sn:SetScript("OnSizeChanged", function() page:ArrangeSnipe() end)
  S.OnRelayout(function() page:ArrangeSnipe() end)

  -- Wheel over the results: with wheel buying on (settings.sniperWheel, default off) an up tick is one
  -- purchase action and does not scroll; a down tick (or any tick with it off) scrolls the list. Never both.
  for _, w in ipairs({ rlist.frame, rlist.scrollBox }) do
    if w then
      local scroll = w.GetScript and w:GetScript("OnMouseWheel")
      w:EnableMouseWheel(true)
      w:SetScript("OnMouseWheel", function(self, delta)
        if not page:Wheel(delta) and scroll then scroll(self, delta) end
      end)
    end
  end

  -- One press = one Step (the scan starts on the first press). Called from AGB_SnipeScan: the Scan key binding
  -- and the AH panel's Scan button.
  function page:ScanClick()
    if not Sn.Status().running then buying = nil end
    local ok, why = Sn.ScanPress()
    if ok then say(scanMsg, nil)
    elseif why == "done" then say(scanMsg, L["Scan finished."], "muted")
    elseif why == "throttled" then say(scanMsg, L["The AH is busy, click again in a moment."], "orange")
    elseif why == "waiting for results" then say(scanMsg, L["Still waiting for the last search, click again in a moment."], "orange")
    elseif why == "nothing to scan" then say(scanMsg, L["Nothing to scan: no deals or eligible My list items."], "orange")
    else say(scanMsg, Sn.ReasonText(why), "red") end
    scanMsg.stale = why == "throttled" or why == "waiting for results" -- past once the AH answers (OnUpdate)
    self:RefreshScan()
  end

  function page:RefreshScan()
    if not A.DB.ready then return end
    local st = Sn.Status()
    if not Sn.Pending() then buying = nil end
    local list2 = Sn.BuyList()
    local hits, hidden, small = list2.rows, list2.hidden or 0, list2.small or 0
    local smallText = small > 0 and L["%d under Min profit %s hidden"]:format(small, U.CoinsShort(list2.minProfit)) or nil
    local showRisky = A.Trust.ShowRisky(UI.Settings())
    riskyBtn:SetLabel(showRisky and L["Hide low-trust"] or L["Show low-trust"])
    local clock = time()
    for _, h in ipairs(hits) do
      h.itemName = nameOf(h.itemID)
      h.margin = h.unitPrice > 0 and h.estProfitUnit / h.unitPrice or 0
      h.ageSec = h.seenAt and math.max(0, clock - h.seenAt) or nil
    end
    local sortValue
    for _, c in ipairs(rcols) do if c.key == rlist.sortKey then sortValue = c.sortValue end end
    Q.Sort(hits, rlist.sortKey, rlist.sortAsc, sortValue)
    self.hits, self.hiddenRisky = hits, hidden
    rlist:SetRows(hits)
    if sn:IsShown() then -- an engine event redraws this list in any view: the footer is the shown view's
      local counts = UI.ToolFooterStats(hits, "estProfit")
      counts.risky = hidden
      footer:Set(counts)
    end
    if st.total > 0 then
      -- the listing count and the hidden low-trust count are the footer's
      self.scanLine = L["%d of %d items searched%s"]:format(st.scanned + st.failed, st.total,
        st.recommended > 0 and L[" (%d from My list, %d deals)"]:format(st.watched, st.recommended) or "")
        .. (smallText and (", " .. smallText) or "")
        .. (st.skipped > 0 and (", " .. L["%s skipped (no market value)"]:format(st.skipped)) or "")
        .. (st.stale > 0 and (", " .. L["%s skipped (price older than %sd)"]:format(st.stale, Sn.MaxAgeDays())) or "")
        .. (st.failed > 0 and (", " .. L["%s failed"]:format(st.failed)) or "")
        .. (list2.picked > 0 and L[". Buy list: %d within budget, cost %s, expected profit %s."]:format(list2.picked,
          U.CoinsShort(list2.spent), U.CoinsShort(math.floor(list2.expected))) or "")
    else
      self.scanLine = nil
    end
    self:SnipeInfo()
    local empty
    if not st.open then empty = L["Open the AH to scan."]
    elseif st.total == 0 and #Sn.List() + #(Picks.Compute()) == 0 then empty = L["Nothing to scan: no deals or eligible My list items."]
    elseif st.total == 0 then empty = L["Press Scan on the AH panel's Sniper tab, or the Scan key.\nOne item per press."]
    elseif st.done then
      empty = hidden > 0 and (hidden == 1 and L["%s low-trust listing hidden. Click Show low-trust to see them."] or L["%s low-trust listings hidden. Click Show low-trust to see them."]):format(hidden)
        or smallText and (L["No listings meet your Buy at prices or Min profit: %s (Min profit in Settings > Prices and deals)."]:format(smallText)
          .. "\n" .. L["Current min profit: %s"]:format(U.CoinsShort(list2.minProfit)))
        or L["No listings at or below your Buy at prices. Scan again from the AH panel."]
    else empty = L["No listings under your Buy at prices yet. Keep pressing Scan."] end
    rlist:SetEmptyText(empty)
    rlist.empty:SetShown(#hits == 0)
    self:RefreshDetail()
  end

  -- The (?) in Snipe mode: what the tool does, then the live status: the last message (a refusal, an error, a quote, the
  -- progress), the flips' item count and the scan's summary.
  local function snipeHelp(status)
    return {
      title = L["Sniper"],
      status = status,
      intro = L["Deals from Auctionator's prices: at or under your share of the Market value, posted often, profitable, and you hold few."],
      sections = {
        { heading = L["How it is ranked"], rows = {
          { formula = L["Rank = profit x sell chance"] },
          L["Within your budget."],
          L["Sale values are net of the AH cut; costs are what you pay."],
        } },
        { heading = L["Scanning"], rows = {
          { term = L["Scan"], text = L["AH panel or its key: searches My list, then the top deals, one item per press."] },
          { term = L["Wheel up"], text = L["over the results: buys."] },
          { term = L["Wheel down"], text = L["over the results: skips."] },
        } },
        { heading = L["Filters and settings"], rows = {
          { term = L["Min profit"], text = L["profit per unit (empty: %s)."]:format(U.CoinsShort(Picks.DEFAULT_MIN_PROFIT)) },
          { term = L["Max price"], text = L["price now per unit (empty: no limit)."] },
          L["Both narrow Deals as you type."],
          { term = L["Trust"], text = L["read for each deal; Show low-trust lists the low-trust ones too."] },
        } },
        { heading = L["Clicks"], rows = {
          { key = "right", text = L["open the item menu"] },
        } },
      },
    }
  end
  local function flipsHelp(status)
    return {
      title = L["Flips"],
      status = status,
      intro = L["Items cheaper on one AH than they resell for on the other, both ways."],
      sections = {
        { heading = L["Where the prices come from"], rows = {
          L["Market value is the 14-day median of your scans at each AH."],
          L["Sale values are net of the selling AH's cut; costs are what you pay."],
          { term = L["Trust"], text = L["read on the selling AH's data; Show low-trust lists the low-trust ones too."] },
        } },
        { heading = L["To buy one"], rows = {
          L["Open the buy-side AH named under Type and scan there."],
        } },
      },
      foot = L["Nothing is bought from this list."],
    }
  end
  function page:SnipeInfo()
    if UI.GoldMode(self) ~= "snipe" then return end
    local flips = self.flipLine
    local status = {}
    for _, v in ipairs({ scanMsg._t or "", flips or "", self.scanLine or "" }) do if v ~= "" then status[#status + 1] = v end end
    self:SetInfo(flips and flipsHelp(status) or snipeHelp(status))
  end

  function page:EditorRows()
    local rows = {}
    for _, e in ipairs(Sn.List()) do
      e.itemName = nameOf(e.itemID)
      e.link = linkOf(e.itemID)
      e.value = M.FairPrice(e.itemID)
      e.thr = Sn.Threshold(e.itemID)
      rows[#rows + 1] = e
    end
    return Q.Sort(rows, elist.sortKey, elist.sortAsc)
  end

  -- Recommended rows: a copy of SniperPicks.Shown at the Max price (rows above it go before Compute's limit, so cheap
  -- deals ranked low still show), each with its trust, sorted by the header. Shown leaves the low-trust ones out unless
  -- Show low-trust is on (settings.sniperShowRisky), the one rule of the list, the chime and the cards. Rows under a Min
  -- profit raised since the last walk go at once (the walk at the new minimum follows); a lowered one brings its rows when
  -- that walk is done. Also returns the rows waiting on that walk and how many low-trust deals were left out.
  function page:PickRows()
    local s = UI.Settings()
    local maxP = Picks.MaxPrice(s)
    local all, st, hidden = Picks.Shown(maxP and { maxPrice = maxP } or nil)
    local minP = Picks.MinProfit(s)
    local rows, waiting = {}, 0
    for _, r in ipairs(all) do
      if r.profit < minP then waiting = waiting + 1
      else
        r.trustScore = r.trust and r.trust.score or -1
        r.itemName = M.NameOf(r.itemID)
        if not r.itemName then M.RequestName(r.itemID); r.itemName = L["Item %s"]:format(r.itemID) end
        r.link = linkOf(r.itemID)
        r.margin = r.current > 0 and r.profit / r.current or 0
        rows[#rows + 1] = r
      end
    end
    return Q.Sort(rows, plist.sortKey, plist.sortAsc), st, waiting, hidden
  end

  -- Min profit and Max price show on Recommended alone; a box you are typing in keeps its text. True when the saved
  -- text changed (the box fits it: page:ArrangeBar).
  local function fillBox(box, v)
    local was = box.shown
    box.shown = v and U.PlainMoney(v) or ""
    if not box.edit:HasFocus() then box.edit:SetText(box.shown) end
    return box.shown ~= was
  end

  function page:RefreshSnipe()
    if not A.DB.ready then return end
    local v = curView()
    local lv, fv = v == "list", v == "flips"
    addBar:SetShown(lv)
    elist.frame:SetShown(lv)
    plist.frame:SetShown(v == "picks")
    flist.frame:SetShown(fv)
    picksChip:SetSelected(v == "picks")
    listChip:SetSelected(lv)
    flipsChip:SetSelected(fv)
    picksSettings:SetShown(v == "picks")
    local s = UI.Settings()
    local changed = fillBox(minBox, s.sniperMinProfit and Picks.MinProfit(s))
    changed = fillBox(maxBox, Picks.MaxPrice(s)) or changed
    local filtersOn = v == "picks"
    if minBox:IsShown() ~= filtersOn then
      for _, w in ipairs(filters) do w:SetShown(filtersOn) end
      changed = true
    end
    if changed then self:ArrangeBar() end
    local rows = self:EditorRows()
    self.entries = rows
    local picks, st, waiting, hiddenDeals = self:PickRows()
    self.picks, self.hiddenDeals = picks, hiddenDeals
    picksChip:SetLabel(L["Deals (%d)"]:format(#picks))
    listChip:SetLabel(L["My list (%d)"]:format(#rows))
    picksChip.fit(); listChip.fit()
    if fv then
      local flips, hidden, compared = self:FlipRows()
      self.flips, self.flipsHidden = flips, hidden
      flipsChip:SetLabel(L["Flips (%d)"]:format(#flips))
      flist:SetRows(flips)
      flist:SetEmptyText(hidden > 0 and L["Low-trust flips hidden: %d. Click Show low-trust to see them."]:format(hidden)
        or L["No flips: no item is cheaper on one AH than it resells for on the other.\nScan at your faction AH and at Blackwater: each needs prices."])
      flist.empty:SetShown(#flips == 0)
      self.flipLine = L["%d items compared"]:format(compared)
      -- profit is per unit here, so no total: the rows shown and the low-trust ones left out
      local counts = UI.ToolFooterStats(flips, "profit")
      counts.profit, counts.risky = 0, hidden
      flipFooter:Set(counts)
    else
      self.flips, self.flipsHidden, self.flipLine = nil, nil, nil
      flipsChip:SetLabel(L["Flips"])
      flipFooter:Hide()
    end
    flipsChip.fit()
    self:SnipeInfo()
    if lv then elist:SetRows(rows) elseif not fv then
      plist:SetRows(picks)
      -- nothing listed for the Max price and/or the low-trust ones left out: say each, with its count
      local over = st.over > 0 and #picks == 0 and waiting == 0
      local risky = hiddenDeals > 0 and #picks == 0 and waiting == 0 and not st.pending
      if over or risky then
        local lines = {}
        if over then
          lines[#lines + 1] = L["No deals at or under your Max price: %d hidden."]:format(st.over) .. "\n"
            .. L["Current Max price: %s"]:format(U.CoinsShort(Picks.MaxPrice(s)))
        end
        if risky then lines[#lines + 1] = L["Low-trust deals hidden: %d. Click Show low-trust to see them."]:format(hiddenDeals) end
        plist:SetEmptyText(table.concat(lines, "\n"))
      else
        plist:SetEmptyText(picksEmpty(st, waiting > 0))
      end
      plist.empty:SetShown(#picks == 0)
    end
    self:RefreshCalibration()
    self:RefreshScan()
  end

  S.OnSkin(function() say(scanMsg, scanMsg._t, scanMsg._c); say(addMsg, addMsg._t, addMsg._c) end) -- colour codes live in the text

  -- Engine events (search results, purchases, AH open/close).
  local hadPending
  Sn.OnUpdate(function(kind)
    if kind == "purchase" then
      local p = Sn.Pending()
      if p and p.status == "refused" and p.offer then
        say(scanMsg, L["The new price is %s total. Review it before buying."]:format(U.Coins(p.totalPrice, true))
          .. (p.days and " " .. UI.BuyDaysText(p.days) or ""), "orange")
      elseif p and p.status == "refused" then say(scanMsg, L["Not bought: %s"]:format(Sn.ReasonText(p.why)), "red")
      elseif p and p.status == "confirm" then
        local action = askShown and L["Press Buy in the window to pay."] or L["Click Confirm to continue."]
        say(scanMsg, L["Price quoted: %d units for %s. %s"]:format(p.qty, U.Coins(p.totalPrice, true), action)
          .. (p.days and " " .. UI.BuyDaysText(p.days) or ""), p.days and "orange" or "gold")
      elseif not p and hadPending then say(scanMsg, L["Purchase failed or cancelled, nothing bought."], "orange") end
      hadPending = p ~= nil
    elseif kind == "sentTimeout" then
      hadPending = false
      say(scanMsg, L["No answer to the purchase yet: it may still go through. Check your mail."], "orange")
    elseif kind == "lateFailed" then
      say(scanMsg, L["The earlier purchase failed, nothing bought."], "orange")
    elseif kind == "rejected" then
      local r = Sn.LastReject()
      say(scanMsg, L["Not bought: %s %s. Scan again to refresh the listings."]:format(nameOf(r and r.itemID or 0), r and r.reason or L["changed"]), "orange")
    elseif kind == "bought" then
      hadPending = false
      say(scanMsg, L["Bought. Scan again to refresh the listings."], "green")
    elseif kind == "closed" then
      say(scanMsg, L["The AH closed: scan stopped."], "orange")
    elseif kind == "done" then
      if f:IsVisible() and flist.frame:IsShown() then page:RefreshSnipe() end -- a scan moves the prices the flips read
      local n = #(Sn.Shown(Sn.Hits()))
      say(scanMsg, L["Scan finished: %d %s."]:format(n, n == 1 and L["listing"] or L["listings"]), "muted")
    elseif (kind == "progress" or kind == "hits" or kind == "throttle") and scanMsg.stale then
      say(scanMsg, nil) -- the AH answered: "still waiting" or "busy" is past
    end
    -- a closed window does no work (the Ledger view refreshes the page on open); a search sent (progress) takes its
    -- item's Recommended deal out of the plan (Sniper.Searched)
    if f:IsVisible() then page:RefreshScan() end
    if f:IsVisible() and page.plan:IsShown() then page:RefreshPlan() end
  end)
  Picks.Subscribe(function() if sn:IsVisible() then page:RefreshSnipe() end end) -- a finished walk: the new picks
  -- Item names arrive in bursts while browsing: refresh once, 0.5 s after the first one the list waits for. Only
  -- while the Snipe views are up: RefreshSnipe brings back the Min profit and Max price boxes, which sit over the
  -- chips of the Vendor and Crates lists (the page's Refresh decides them for the other tools).
  local infoPending
  local function onItemInfo()
    if not M.waiting or infoPending or not sn:IsVisible() then return end
    infoPending = true
    local function go()
      infoPending = false
      if not (M.waiting and sn:IsVisible()) then return end
      M.waiting = false
      page:RefreshSnipe()
    end
    if C_Timer and C_Timer.After then C_Timer.After(0.5, go) else go() end
  end
  A.Events.Register("GET_ITEM_INFO_RECEIVED", onItemInfo)
  A.Events.Register("ITEM_DATA_LOAD_RESULT", onItemInfo)

  -- ## Plan mode (AHL-81, AHL-105) --------------------------
  -- The Plan page itself is UI/PlanView.lua; this page feeds it the craft rows, the Sniper's buy list and
  -- opens the tool of the selected action.
  local P = A.Plan
  local planView = UI.CreatePlanView(f, ctx, {
    crafts = function() return page:PlanCrafts() end,
    buys = function(hours) return Sn.BuyList({ budget = math.huge, hours = hours }).rows end,
    picks = function() return (A.SniperPicks.Shown()) end,
    searched = function() return Sn.Searched() end,
    de = function() return (A.DEDeals.Compute({ plan = true })) end,
    vendor = function() return (A.VendorDeals.Compute({})) end,
    scanned = function() return #Sn.Hits() > 0 end,
    go = function(a) page:PlanGo(a) end,
    openSniper = function() page:SetMode("snipe") end })
  planView.frame:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0) -- the toolbar is hidden on Plan: its two rows are the header
  planView.frame:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  page.planView, page.plan = planView, planView.frame

  -- The selected action's tool: the Sniper hit, the Recommended row (a deal not checked live: Scan searches the top
  -- recommendations), the Flips row, the craft row, the Cooldowns list, the Disenchant row, the Vendor row or the Crates
  -- list (nothing is bought, crafted or posted from here, and the current scan stays).
  function page:PlanGo(a)
    local t = a and a.target
    if not t then return end
    if t.kind == "hit" then
      self:SetMode("snipe")
      local function match(h) return h.itemID == t.itemID and (t.auctionID == nil or h.auctionID == t.auctionID) end
      local found
      for _, h in ipairs(self.hits or {}) do
        if match(h) then found = h; break end
      end
      if found then self:Select("hit", found, true) -- the row is selected, with its pane
      else self.focus = match; rlist:RefreshSelection() end
      rlist:ScrollTo(match)
    elseif t.kind == "pick" then
      self:SetMode("snipe")
      self:SetView("picks")
      for _, r in ipairs(self.picks or {}) do
        if r.itemID == t.itemID then self:Select("pick", r, true); break end
      end
      self.plist:ScrollTo(function(r) return r.itemID == t.itemID end)
    elseif t.kind == "flip" then
      self:SetMode("snipe")
      self:SetView("flips")
      flist:ScrollTo(function(r) return r.key == t.key and r.dir == t.dir end)
    elseif t.kind == "craft" then
      self:SetMode("crafts")
      self.focus = function(r) return r.recipeID == t.recipeID end
      clist:RefreshSelection()
      clist:ScrollTo(self.focus)
    elseif t.kind == "de" then
      self:SetMode("de")
      de.list:ScrollTo(function(r) return r.key == t.key end)
    elseif t.kind == "vendor" then
      local s = UI.Settings()
      -- the deals section, with the page's own filters off: the row the plan names may be under Min profit or over Max price
      s.vendorView, s.vendorMinProfit, s.vendorMaxPrice = nil, nil, nil
      self:SetMode("vendor")
      vd.list:ScrollTo(function(r) return r.key == t.key end)
    elseif t.kind == "cooldown" then
      self.learnOpen, self.cdOpen = nil, true -- the Transmutes list of Crafts, at My timers
      UI.Settings().transmutesView = "timers"
      self:SetMode("crafts")
      cooldowns.lists.timers:ScrollTo(function(r) return r.char == t.char and r.name == t.name end)
    elseif t.kind == "crate" then
      UI.Settings().cratesView = nil -- the crates section, where the row is
      self:SetMode("crates")
      cr.list:ScrollTo(function(r) return r.crateID == t.itemID end)
    elseif t.kind == "bags" then
      ctx.Go("bags", t.itemID)
    end
  end

  -- the Plan's (?), naming the limits of the last plan's amount (P.Limits, AGB-687)
  planView:SetHelp(function(res)
    local lim = res and res.limits or P.Limits(nil)
    return {
      title = L["Plan"],
      intro = L["Buys, crafts, cooldowns, crates, disenchants and vendor deals."],
      sections = {
        { heading = L["How it is ranked"], rows = {
          L["Best net per trade first, until your amount is used."],
          { formula = L["Net = sell chance x (profit + cost) - cost - (1 - sell chance) x deposit x reposts - trade cost"] },
          { formula = L["Return = net / cost"] },
          L["Sale values are net of the AH cut; costs are what you pay."],
          L["What you hold that a vendor pays more for comes first: the gold it frees is added to your amount."],
        } },
        { heading = L["Filters and settings"], rows = {
          { term = L["Invest"], text = L["the gold to plan (empty: all you hold)."] },
          { term = L["Time"], text = L["Quick: 2 days, up to 7 for slow sellers. Week: 7 days."] },
          { term = L["Left out"], text = L["under Min profit, under %s%% return or costing under %s."]:format(math.floor(P.MIN_RETURN * 100 + 0.5), U.CoinsShort(lim.minCost)) },
          { term = L["Small amounts"], text = L["under %s the trade cost (%s), the minimum cost (%s) and the default Min profit (%s) shrink with the amount."]:format(
            U.CoinsShort(P.BANKROLL), U.CoinsShort(P.TRADE_COST), U.CoinsShort(P.MIN_COST), U.CoinsShort(P.DEFAULT_MIN_PROFIT)) },
        } },
        { heading = L["Clicks"], rows = {
          { key = "click", text = L["show why a row is in the plan; click again to clear it"] },
        } },
      },
      foot = L["Suggestions only: you do every buy and craft."],
    }
  end)

  function page:RefreshPlan() planView:Refresh() end

  local function mode() return UI.GoldMode(page) end
  -- a finished deal walk (DEDeals.Subscribe, name "de" or "vendor"): the list that shows it, and the Plan, which reads both
  A.DEDeals.Subscribe(function(name)
    if not f:IsVisible() then return end
    local m = mode()
    if m == "plan" or m == name then page:Refresh() end
  end)

  -- Choose the tool this page shows, without drawing it: the page's own pick (each view keeps its own) and the saved
  -- settings.goldTab, the last one chosen. nosave: a view landing on Plan by itself keeps the saved one.
  function page:Pick(m, nosave)
    self.mode = m
    if not nosave then UI.Settings().goldTab = m == "snipe" and "sniper" or m end
  end

  function page:SetMode(m)
    self:Pick(m)
    ctx.ToolChanged() -- the view's trading row, controls and title follow
    self:Refresh()
  end

  local function heldOfID(id)
    if not (C_Item and C_Item.GetItemCount) then return 0 end
    local ok, n = pcall(C_Item.GetItemCount, id, true)
    return ok and n or 0
  end

  local craftChains = A.Crafting.Chains

  -- Crafts rows at or above the minimum profit per craft (Crafting.Floor), sorted; then the count of every recipe that
  -- makes money and of the recipes there is not enough data for (Crafting.Rows). page:CraftRows is the recipes a
  -- character knows: what the AH panel, the Ledger tiles and the shopping list read. page:CraftListRows is what the
  -- Crafts list shows: those rows, and with Known recipes only off the rows of the recipes no character knows
  -- (Unlearned) among them, never anywhere else. page:PlanCrafts is every priced known recipe's row (Crafting.Rows'
  -- st.priced), for Plan to weigh at its own horizon. Each row carries the trust of its product (Crafting.AssessRows),
  -- asked once per product until the data moves or the hour turns.
  -- The rows and the counts are kept while nothing they read moved: data version, Auctionator / candle stamp,
  -- character and scope, the minimum, the sort, Known recipes only, the inventory stamp (units held move with it) and
  -- 10 s of the clock as a backstop. Opening or closing a craft, the Ledger tiles and the export reuse them.
  local craftMemo
  local trustMemo = {}
  local function craftData()
    local db, now = A.DB.Get(), time()
    local extra = ctx.Extra()
    local min, deal = A.Crafting.Floor(UI.Settings())
    local lost = unlearnedOn()
    local key = table.concat({ A.Data.version, A.History and A.History.Stamp() or 0, A.Inventory.Stamp(), db.nextId or 0, tostring(UI.state.char),
      tostring(extra.realm), tostring(extra.ah), tostring(extra.faction), tostring(extra.search), tostring(extra.tagMatch),
      tostring(min), tostring(deal), tostring(lost), tostring(clist.sortKey), tostring(clist.sortAsc), math.floor(now / 10) }, "|")
    if craftMemo and craftMemo.db == db and craftMemo.key == key then return craftMemo end
    local items = Q.Items(db, "all", UI.state.char, now, extra, "net", false)
    local markets = { db = db, now = now }
    local RS, unlearned = A.RecipeSources, nil
    if lost then
      local favor = RS.FavorRate(db)
      unlearned = { list = RS.Unlearned(db), offer = function(row) return RS.Offer(row, A.History and A.History.HomePrice, favor) end }
    end
    local all, st = A.Crafting.Rows(db, (craftChains(db)), items, heldOfID, function(id) return M.NameOf(id) end,
      function(id, ah) return A.DEDeals.ItemMarket(id, ah, markets) end, min, unlearned)
    local rows = A.Crafting.AtLeast(all, min)
    -- the AH panel, the Ledger tiles and the shopping list read the known rows, which have no use for trust: it is
    -- asked only when the Crafts list asks for its rows (craftData.list)
    local byTrust = clist.sortKey == "trustScore"
    Q.Sort(rows, byTrust and "profit" or clist.sortKey, byTrust and false or clist.sortAsc)
    craftMemo = { db = db, key = key, rows = rows, total = #all, noData = st.noData, priced = st.priced, more = st.unlearned,
      now = now, min = min, lost = lost }
    return craftMemo
  end
  -- The Crafts list's rows: the known rows and, with Known recipes only off, the unlearned ones, each with the trust of
  -- its product (Crafting.AssessRows, once per product and AH until the data version, the price history or the hour moves).
  local function craftList(d)
    if d.list then return d end
    local now = d.now
    local trustKey = A.Data.version .. "|" .. (A.History and A.History.Stamp() or 0) .. "|" .. math.floor(now / 3600)
    if trustMemo.key ~= trustKey then trustMemo = { key = trustKey } end
    local function trustOf(id, ah) return A.Trust.Context(id, now, nil, ah) end
    local list, listTotal = d.rows, d.total
    if d.lost then
      list = {}
      for _, r in ipairs(d.rows) do list[#list + 1] = r end
      for _, r in ipairs(A.Crafting.AtLeast(d.more, d.min)) do list[#list + 1] = r end
      listTotal = listTotal + #d.more
    end
    A.Crafting.AssessRows(list, trustOf, trustMemo)
    if list == d.rows then list = {}; for i, r in ipairs(d.rows) do list[i] = r end end
    Q.Sort(list, clist.sortKey, clist.sortAsc)
    d.list, d.listTotal = list, listTotal
    return d
  end
  function page:CraftRows()
    local d = craftData()
    return d.rows, d.total, d.noData
  end
  function page:CraftListRows()
    local d = craftList(craftData())
    return d.list, d.listTotal, d.noData
  end
  function page:PlanCrafts()
    return craftData().priced
  end

  -- Unlearned recipes' products come from the static data, which has no names: the client's name when it has one, else
  -- the first NAME_ASKS rows lacking one ask the server, once per item (a row reads "Item <id>" until the answer). An
  -- answer for one of the asked items redraws the list REFRESH_DELAY later (a burst of answers is one redraw), which
  -- asks the next batch; items that never answer bring no event, so the redraws stop with the answers.
  local NAME_ASKS, waitNames = 60, {}
  page.REFRESH_DELAY = 0.5
  function page:FillCraftNames()
    local budget = NAME_ASKS
    for _, r in ipairs(self.rows) do
      if r.unlearned and not r.named then
        local n = M.NameOf(r.itemID)
        if n then
          r.itemName, r.named = n, true
        elseif budget > 0 and not waitNames[r.itemID] then
          budget = budget - 1
          waitNames[r.itemID] = true
          M.RequestName(r.itemID)
        end
      end
    end
  end
  local namesPending = false
  local function onItemData(_, itemID)
    if not waitNames[itemID] then return end
    waitNames[itemID] = nil
    if namesPending or not f:IsVisible() then return end
    namesPending = true
    local function go()
      namesPending = false
      if f:IsVisible() and mode() == "crafts" then page:Refresh() end
    end
    if C_Timer and C_Timer.After then C_Timer.After(page.REFRESH_DELAY, go) else go() end
  end
  A.Events.Register("GET_ITEM_INFO_RECEIVED", onItemData)
  A.Events.Register("ITEM_DATA_LOAD_RESULT", onItemData)

  -- The Breakdown of a Crafts row: the same prices, cut and deal math as the row's profit (Crafting.Rows), plus units
  -- held and your crafting pace.
  function page:CraftBreakdown(row)
    local db, now = A.DB.Get(), time()
    local markets = { db = db, now = now }
    return A.Crafting.Breakdown(row.recipe, (craftChains(db)), row.cutRatio, nil, { heldOf = heldOfID, parts = function() return A.Crafting.Parts(row.recipeID) end,
      unitsPerHour = A.CraftLoop.UnitsPerHour(db, row.itemID, now),
      market = function(id) return A.DEDeals.ItemMarket(id, row.ah, markets) end })
  end

  function page:OpenCraft(row)
    self.craftRecipe = row.recipeID
    self:Refresh()
  end

  function page:CloseCraft()
    self.craftRecipe = nil
    self:Refresh()
  end

  function page:CraftInfo()
    local n = A.Crafting.Count(A.DB.Get())
    local min, deal = A.Crafting.Floor(UI.Settings())
    local filters = {}
    local status = {}
    if min ~= 0 then
      local at = U.CoinsShort(min)
      filters[#filters + 1] = L["Recipes under %s profit per craft are hidden (%s)."]:format(at,
        deal and L["Min profit in Settings > Prices and deals"] or L["Min profit"])
    end
    if unlearnedOn() then
      filters[#filters + 1] = L["Known recipes only is off: recipes none of your characters knows are listed too (Unlearned), with the recipe's price and the crafts that pay it back."]
    end
    if (self.craftNoData or 0) > 0 then
      status[1] = L["%d need a scan"]:format(self.craftNoData)
    end
    local spec = {
      title = L["Crafts"],
      status = status,
      intro = L["%d recipes (%s)."]:format(n, L["open each profession window to add more"]),
      sections = {
        { heading = L["How it is ranked"], rows = {
          { formula = L["Profit = sale x sell chance - deposit - materials"] },
          L["Sale values are net of the AH cut; costs are what you pay."],
        } },
        { heading = L["Filters and settings"], rows = filters },
        { heading = L["Auctionator List"], rows = {
          L["The Auctionator List asks for %d crafts of the top recipes."]:format(A.Crafting.Batch(UI.Settings())),
        } },
        { heading = L["Clicks"], rows = {
          { key = "right", text = L["open the item menu"] },
        } },
      },
    }
    return spec
  end

  function page:Refresh()
    if not A.DB.ready then return end
    local m = mode()
    local crafts = m == "crafts"
    if not (crafts and A.Modules.On("recipes")) then self.learnOpen = nil end
    if not (crafts and A.Modules.On("cooldowns")) then self.cdOpen = nil end
    local lo = self.learnOpen and true or false
    local co = self.cdOpen and true or false
    sn:SetShown(m == "snipe")
    footer:Hide()
    if not crafts then self.craftRecipe = nil; clist.frame:Hide(); cdetail:Hide() end
    learn.frame:SetShown(lo)
    cooldowns.frame:SetShown(co)
    de.frame:SetShown(m == "de")
    vd.frame:SetShown(m == "vendor")
    cr.frame:SetShown(m == "crates")
    create:SetShown(m ~= "snipe" and m ~= "plan" and m ~= "de" and not lo and not co)
    minProfit:SetShown(crafts and not lo and not co)
    knownBtn:SetShown(crafts and not lo and not co and A.Modules.On("recipes"))
    knownBtn:SetSelected(not unlearnedOn())
    learnBtn:SetShown(crafts and A.Modules.On("recipes"))
    learnBtn:SetSelected(lo)
    cdBtn:SetShown(crafts and A.Modules.On("cooldowns"))
    cdBtn:SetSelected(co)
    helperBtn:SetShown(m == "de" and A.Modules.On("disenchant"))
    riskyBtn:SetShown(m == "snipe")
    for _, w in ipairs(filters) do w:SetShown(m == "snipe" and curView() == "picks") end
    self.plan:SetShown(m == "plan")
    bar:SetShown(m ~= "plan")
    self:ArrangeBar()
    if not m then return end -- the tool's module is off: the view shows the Ledger page instead
    if m == "snipe" then
      -- the (?) comes from RefreshScan (page:SnipeInfo)
      self:RefreshSnipe()
      return
    end
    if m == "plan" then return self:RefreshPlan() end
    if m == "de" then
      self:SetInfo(de:Refresh())
      footer:Set(de.footerStats)
      return
    end
    if m == "vendor" then
      self:SetInfo(vd:Refresh())
      create:SetEnabled(#vd:Specs() > 0 and H.CanCreateShoppingList())
      footer:Set(vd.footerStats)
      return
    end
    if m == "crates" then
      self:SetInfo(cr:Refresh())
      create:SetEnabled(#cr:Specs() > 0 and H.CanCreateShoppingList())
      return
    end
    if crafts and lo then
      clist.frame:Hide(); cdetail:Hide()
      self:SetInfo(learn:Refresh())
      return
    end
    if crafts and co then
      clist.frame:Hide(); cdetail:Hide()
      self:SetInfo(cooldowns:Refresh())
      return
    end
    if crafts then
      self.rows, self.craftTotal, self.craftNoData = self:CraftListRows()
      if self.craftCols ~= unlearnedOn() then self.craftCols = unlearnedOn(); clist:Reflow() end
      self:FillCraftNames()
      local min, deal = A.Crafting.Floor(UI.Settings())
      minProfit:SetLabel(L["Min profit: %s"]:format(min > 0 and U.CoinsShort(min) or L["any"]) .. (deal and L[" (all deals)"] or ""))
      minProfit:SetSelected(min > 0)
      -- recipes that make money under Min profit: say so, not that nothing makes money
      local under = (self.craftTotal or 0) > 0 and min > 0
      clist:SetEmptyText(A.Crafting.Count(A.DB.Get()) == 0 and L["No recipes cached yet: open each profession window once"]
        or (under and L["%d recipes make money, none %s+ per craft. Lower %s to see them."]:format(self.craftTotal, U.CoinsShort(min),
          deal and L["Min profit in Settings > Prices and deals"] or L["Min profit"])
        or L["No cached recipe makes money at today's prices"])
        .. (min > 0 and "\n" .. L["Current min profit: %s"]:format(U.CoinsShort(min)) or ""))
      clist:SetRows(self.rows)
      local open
      for _, r in ipairs(self.rows) do if r.recipeID == self.craftRecipe then open = r end end
      if self.craftRecipe and not open then self.craftRecipe = nil end -- no longer priced or under the minimum: back to the list
      clist.frame:SetShown(not open)
      if open then cdetail:Show(open, self:CraftBreakdown(open)) else cdetail:Hide() end
      self:SetInfo(self:CraftInfo())
      if not open then footer:Set(UI.ToolFooterStats(self.rows, "profit", self.craftTotal)) end
      local missing = A.Crafting.Missing(self.rows, A.Crafting.Batch(UI.Settings()), heldOfID)
      create:SetEnabled(#missing > 0 and H.CanCreateShoppingList())
      return
    end
  end

  function page:CreateCraftList()
    local missing = A.Crafting.Missing(self.rows, A.Crafting.Batch(UI.Settings()), heldOfID)
    local specs, skipped = A.Crafting.ShoppingSpecs(missing, function(id) return M.NameOf(id) end)
    if #specs == 0 then
      A.Print(skipped > 0 and L["Material names are not loaded yet, try again in a moment."] or L["Nothing to buy."])
      return
    end
    local n, err = H.CreateShoppingList(A.Crafting.LIST_NAME, specs)
    if n then
      A.Print(L["Auctionator List \"%s\": %d materials%s"]:format(A.Crafting.LIST_NAME, n,
        skipped > 0 and (", " .. L["%s skipped (name not loaded)"]:format(skipped)) or ""))
    else
      A.Print(L["Could not create the Auctionator List: %s"]:format(tostring(err)))
    end
  end

  function page:PutList(name, specs)
    if #specs == 0 then return end
    local n, err, st = H.UpdateShoppingList(name, specs)
    if n then
      local extra = st and st.skipped > 0 and L[" (%d more items did not fit; delete the list in Auctionator and try again)"]:format(st.skipped) or ""
      A.Print(L["Auctionator List \"%s\": %d items%s"]:format(name, n, extra))
    else
      A.Print(L["Could not create the Auctionator List: %s"]:format(tostring(err)))
    end
  end

  function page:CreateList()
    if mode() == "snipe" then return end
    if mode() == "crafts" then return self:CreateCraftList() end
    if mode() == "vendor" then return self:PutList(vd:ListName(), vd:Specs()) end
    if mode() == "crates" then return self:PutList(cr:ListName(), cr:Specs()) end
  end

  function page:Export()
    if not A.DB.ready then return end
    local lines = {}
    if mode() == "snipe" then
      for _, h in ipairs(Sn.Hits()) do
        lines[#lines + 1] = { nameOf(h.itemID), h.unitPrice, h.pctOfValue and string.format("%.1f", h.pctOfValue * 100) or "", h.qty, h.estProfitUnit, h.estProfit,
          h.trust and (h.trust.level:gsub("^%l", string.upper)) or "", h.trust and h.trust.score or "" }
      end
      return Q.CSV({ "Item", "Unit price", "% of value", "Qty", "Profit per unit", "Profit total", "Trust", "Trust score" }, lines)
    end
    if mode() == "plan" then
      self.planView:Refresh()
      for _, a in ipairs(self.planView.rows) do
        if not a.divider then
          local why = (a.whyEn or a.why):gsub("|TInterface\\MoneyFrame\\UI%-(%a)%a*Icon[^|]*|t", function(u) return u:lower() end)
          lines[#lines + 1] = { a.step or "", a.labelEn or P.KIND_NAME[a.kind], a.itemName, a.qty, a.gold, math.floor(a.net + 0.5),
            a.ret and string.format("%.0f", a.ret * 100) or "", string.format("%.0f", a.chance * 100), a.confidence,
            a.blocked and P.BLOCKED_NAME[a.blocked] or "", why }
        end
      end
      return Q.CSV({ "Step", "Action", "Item", "Qty", "Cost", "Profit", "Return %", "Sells %", "Confidence", "Left out", "Why" }, lines)
    end
    if mode() == "de" then return de:Export() end
    if mode() == "vendor" then return vd:Export() end
    if mode() == "crates" then return cr:Export() end
    if mode() == "crafts" then
      for _, c in ipairs(self:CraftListRows()) do
        lines[#lines + 1] = { c.itemName, c.unlearned and "Unlearned" or table.concat(c.knownBy or {}, ", "), c.recipePrice or "", c.payback or "",
          c.cost, c.sell, c.profit, c.margin and string.format("%.1f", c.margin * 100) or "",
          c.trust and (c.trust.level:gsub("^%l", string.upper)) or "", c.trust and c.trust.score or "",
          c.canCraft, c.saleRate and string.format("%.1f", c.saleRate * 100) or "", c.perDay and string.format("%.2f", c.perDay) or "" }
      end
      return Q.CSV({ "Product", "Known by", "Recipe price", "Pays back (crafts)", "Materials", "Expected (after cut and deposit)", "Profit", "Margin %",
        "Trust", "Trust score", "Can make", "Sale rate %", "Per day" }, lines)
    end
  end

  UI.sniperPage = page
  return page
end

-- Key binding targets (Bindings.xml). They drive the Sniper page when it exists (messages and results
-- stay in sync) and the engine alone before the window was ever built; chat gets the outcome when the page
-- is hidden. One press = one search or one purchase action.
local function keyPress(method, engine)
  local page = UI.sniperPage
  if page and A.DB.ready then
    page[method](page)
    if not page.frame:IsShown() and page.scanMsg._t then
      -- chat gets the outcome; muted progress lines only with debug messages on
      if (page.scanMsg._c or "muted") ~= "muted" then A.Print(page.scanMsg._t) else A.Debug(page.scanMsg._t) end
    end
    return
  end
  local ok, why, info = engine()
  if why == "ask" then
    showAsk(info)
  elseif not ok and info ~= "wallet" then A.Print(A.Sniper.ReasonText(why)) end
end
-- Ledger mode hides Goldmaking and the Sniper module off removes the tool, so its keys do nothing there. Bindings.xml
-- cannot drop a binding, so the keys stay bound and are silent.
function AGB_SnipeScan() if A.Mode.Pro() and A.Modules.On("sniper") then keyPress("ScanClick", function() return A.Sniper.ScanPress() end) end end
function AGB_SnipeBuy() if A.Mode.Pro() and A.Modules.On("sniper") then keyPress("BuyNext", function() return A.Sniper.BuyPress() end) end end
