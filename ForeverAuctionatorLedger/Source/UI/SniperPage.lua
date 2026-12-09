-- Goldmaking page (UI.CreateSniperPage), six tools in this order: Plan, Sniper, Crafts, Disenchant,
-- Vendor, Crates. The workspace's top row (UI/LedgerView.lua) picks the tool; page.mode is the view's pick and
-- settings.goldTab the last one chosen.
--   * Sniper (the default tab): two views on top (settings.sniperView): Recommended, the deals found in Auctionator's
--     prices for every item (Ledger/SniperPicks.lua), and My list, the snipe list editor. Below them the listings
--     scan (Ledger/Sniper.lua): one press of Scan (the AH panel's Sniper tab or the key binding) searches one item at the
--     Auction House, My list first, then the top recommendations; listings priced at or below the threshold
--     (a share of market value, or a fixed maximum) appear in the results table with a Buy button
--     (a second press confirms the quoted price, after the listing was searched again). Results are
--     ranked by profit x sell chance within a budget (Ledger/SellChance.lua). The Scan and Buy next key
--     bindings and the mouse wheel over the results (up buys or confirms the top listing, down skips it)
--     do the same as the buttons. Nothing runs on a timer: every search and every purchase starts from
--     a click, key press or wheel tick, one purchase each. Each hit carries a trust score (Ledger/Trust.lua,
--     reasons on hover); low-trust hits are hidden and kept off the buy list unless "Show risky" (toolbar) is on
--     (settings.sniperShowRisky). The toolbar's info line carries the scan's summary and messages. Above the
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
--     row click lists that recipe's materials with their break-even prices, the button the top recipes'.
--   * Crates (WoW: Forever): Waylaid Crates by gold per Merchant's Favor and Craftsman's Writs by gold per reputation
--     (Ledger/Favor.lua, UI/CratesList.lua); a row click lists its fill or items, the button the ones you hold.
--   Sniper and Crafts share the bar button Targets (n): the keep-N table of Ledger/Targets.lua (UI/TargetsPanel.lua)
--   over the tool; a craft's detail sets its own target (Keep).
-- Prices are compared with the market value (Market.FairPrice / ComputeValue), never with your own averages.
local A = AHLedger
local UI = A.UI
local S = UI.Skin
local C = S.C
local Q, U, M = A.Query, A.Util, A.Market
local H = setmetatable({}, { __index = function(_, k) return A.History[k] end })

local BAR_H = 30
local INFO_MIN = 320 -- least width for the help text beside the buttons; narrower, it goes below them
-- The sub-tabs, in order: key, label. "snipe" is the Sniper tab (saved as goldTab "sniper"). The workspace's trading row
-- (UI/LedgerView.lua) draws one button per entry; this page has no selector of its own.
local MODES = { { "plan", "Plan" }, { "snipe", "Sniper" }, { "crafts", "Crafts" }, { "de", "Disenchant" },
  { "vendor", "Vendor" }, { "crates", "Crates" } }
UI.GOLD_MODES = MODES
local EDITOR_H = 158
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

function UI.CreateSniperPage(parent, ctx)
  local page = { rows = {} }
  local Sn = A.Sniper
  local f = CreateFrame("Frame", nil, parent)
  page.frame = f

  -- Toolbar: one line saying what the tool is (the (?) beside it holds the full text) and, on the right, Create shopping
  -- list (Crafts, Vendor). The trading destinations are the workspace's top row, not repeated here. Sizes
  -- come from the compact tokens (Skin.Compact).
  local bar = CreateFrame("Frame", nil, f)
  bar:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  bar:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
  bar:SetHeight(S.Compact("barH"))
  local BTN_H = S.Compact("btnH")
  local create = S.FitWidth(S.ActionButton(bar, "Create shopping list", 150, BTN_H, function() page:CreateList() end), 150) -- primary action
  create:SetPoint("TOPRIGHT", bar, "TOPRIGHT", 0, 0)
  page.createButton = create
  local info = S.Text(bar, S.FONT_SMALL, "LEFT", C.muted)
  info:SetWordWrap(false)
  info:SetMaxLines(1)
  page.info = info
  local help = S.FitWidth(S.Button(bar, "(?)", 26, BTN_H - 4, function() end), 26)
  help:HookScript("OnEnter", function(self)
    if not (GameTooltip and page.infoFull and page.infoFull ~= "") then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
    GameTooltip:SetText(page.infoFull, 0.9, 0.9, 0.9, 1, true)
    GameTooltip:Show()
  end)
  help:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  page.helpButton = help

  -- Crafts only: the minimum profit per craft (Crafting.MinProfit). Recipes under it leave the list, its shopping
  -- list, the Plan page. The label shows the minimum the list uses (Crafting.Floor): the minimum deal profit when higher.
  local minProfit = S.FitWidth(S.Button(bar, "", 90, BTN_H - 4, function(self)
    UI.OpenMenu(self, function(_, root)
      for _, v in ipairs(A.Crafting.MIN_PROFITS) do
        root:CreateRadio(v > 0 and (U.CoinsShort(v) .. " or more") or "Any (losses too)",
          function() return A.Crafting.MinProfit(UI.Settings()) == v end,
          function() UI.Settings().craftMinProfit = v > 0 and v or nil; A.Data.Changed() end)
      end
    end)
  end), 90)
  minProfit:Hide()
  page.minProfitButton = minProfit

  -- Crafts and Snipe: Targets (n) opens the keep-N table (UI/TargetsPanel.lua) over the tool; n = its rows.
  local targetsBtn = S.FitWidth(S.Button(bar, "Targets", 90, BTN_H - 4, function()
    page.targetsOpen = not page.targetsOpen
    if page.targetsOpen then page.learnOpen = nil end
    page:Refresh()
  end), 90)
  targetsBtn:Hide()
  page.targetsButton = targetsBtn
  -- Crafts only (Recipe sources module): Can learn opens the recipes your characters can learn (UI/CanLearnList.lua).
  local learnBtn = S.FitWidth(S.Button(bar, "Can learn", 90, BTN_H - 4, function()
    page.learnOpen = not page.learnOpen
    if page.learnOpen then page.targetsOpen = nil end
    page:Refresh()
  end), 90)
  learnBtn:Hide()
  page.learnButton = learnBtn
  -- Snipe only: Show risky lists the low-trust hits too (settings.sniperShowRisky).
  local riskyBtn = S.FitWidth(S.Button(bar, "Show risky", 90, BTN_H - 4, function()
    local s = UI.Settings()
    s.sniperShowRisky = not A.Trust.ShowRisky(s) or nil
    page:RefreshScan()
  end), 90)
  riskyBtn:Hide()
  page.riskyButton = riskyBtn
  page.INFO_MIN = 120 -- px the bar's info line keeps before buttons wrap to a second row

  function page:ArrangeBar()
    if self.arranging then return end
    self.arranging = true
    local reserve = create:IsShown() and (create:GetWidth() + 8) or 0
    local ih = math.max(math.ceil(select(2, S.Fonts.small:GetFont()) or 11) + 3, help:GetHeight())
    local h = math.max(ih, create:IsShown() and create:GetHeight() or 0)
    local top = -math.floor((h - ih) / 2) -- the info line and the (?) sit centred beside the button
    help:ClearAllPoints()
    help:SetPoint("TOPRIGHT", bar, "TOPRIGHT", -reserve, top)
    info:ClearAllPoints()
    info:SetPoint("TOPLEFT", bar, "TOPLEFT", 8, top) -- the page edge is the window's border: keep the text off it
    -- from the right: Create, (?), Min profit, Targets, Can learn, Show risky; the info line takes what is left, at
    -- least INFO_MIN wide. A button that would squeeze it below that goes on a second row under the first,
    -- right-aligned, and the buttons after it follow there.
    local edge, infoEdge, row2H = help, nil, nil
    local width = bar:GetWidth() or 0
    local used = reserve + (help:IsShown() and help:GetWidth() or 0)
    for _, b in ipairs({ minProfit, targetsBtn, learnBtn, riskyBtn }) do
      b:ClearAllPoints()
      if b:IsShown() then
        if not row2H and width > 0 and used + 6 + b:GetWidth() > width - 8 - self.INFO_MIN then
          infoEdge, row2H = edge, 0
          b:SetPoint("TOPRIGHT", bar, "TOPRIGHT", -reserve, -h - 4)
        elseif edge:IsShown() then b:SetPoint("TOPRIGHT", edge, "TOPLEFT", -6, 0)
        else b:SetPoint("TOPRIGHT", bar, "TOPRIGHT", -reserve, top) end
        if row2H then row2H = math.max(row2H, b:GetHeight()) end
        used = used + 6 + b:GetWidth()
        edge = b
      end
    end
    info:SetPoint("TOPRIGHT", infoEdge or edge, "TOPLEFT", -6, 0)
    info:SetHeight(ih)
    local bh = row2H and (h + 4 + row2H) or h
    if math.abs((bar:GetHeight() or 0) - bh) > 0.5 then bar:SetHeight(bh) end
    self.arranging = false
  end

  -- One line for the bar: `short` when the caller has one, else the status line of a multi-line text, else the first
  -- sentence. The full text goes to the (?) tooltip.
  local function oneLine(text)
    if text:find("\n", 1, true) then return text:match("([^\n]*)$") end
    local first = text:match("^(.-%.)%s") or text
    if first:find("|c", 1, true) and not first:find("|r", 1, true) then first = first .. "|r" end
    return first
  end
  function page:SetInfo(text, short)
    text = text or ""
    self.infoFull = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    local line = short or oneLine(text)
    info:SetText(line)
    self:ArrangeBar()
    -- one line: the last sentences go until it fits (the (?) holds them all)
    local cut = false
    while info:GetUnboundedStringWidth() > (info:GetWidth() or 0) and line:find("%.%s+[^.]-%.$") do
      line, cut = line:gsub("%s+[^.]-%.$", ""), true
      info:SetText(line)
    end
    help:SetShown(text ~= "" and (cut or short ~= nil or oneLine(text) ~= text))
  end
  bar:SetScript("OnSizeChanged", function() page:ArrangeBar() end)
  S.OnRelayout(function() page:ArrangeBar() end)
  page:ArrangeBar()

  local function money(v) return v and v > 0 and U.CoinsShort(v) or S.Color("-", "dim") end
  local function perDay(r)
    return r.perDay and string.format(r.perDay < 10 and "%.1f" or "%.0f", r.perDay) or S.Color("-", "dim")
  end

  -- Crafts: one row per cached recipe with a known price for its materials and product.
  local function pct(v) return v and string.format("%+.0f%%", v * 100) or S.Color("-", "dim") end
  local ccols = {
    { key = "itemName", title = "Product", weight = 30, firstAsc = true, kind = "item" },
    { key = "cost", title = "Materials", width = 88, align = "RIGHT", text = function(r) return money(r.cost) end },
    { key = "sell", title = "Sells for", width = 88, align = "RIGHT", text = function(r) return money(r.sell) end },
    { key = "profit", title = "Profit", width = 88, align = "RIGHT", text = function(r) return S.Signed(r.profit) end },
    { key = "margin", title = "Margin", width = 60, align = "RIGHT",
      text = function(r) return r.margin and S.Color(pct(r.margin), r.profit >= 0 and "green" or "red") or pct(nil) end },
    { key = "canCraft", title = "Make", width = 56, align = "RIGHT",
      text = function(r) return r.canCraft > 0 and S.Color(tostring(r.canCraft), "gold") or S.Color("0", "dim") end },
    { key = "saleRate", title = "Sale rate", width = 100, kind = "bar", value = function(r) return r.saleRate end },
    { key = "perDay", title = "/day", width = 50, align = "RIGHT", text = perDay },
  }
  local clist = UI.CreateList(f, ccols, { id = "sniper.crafts", rowH = S.Compact("rowH"), sortKey = "profit", sortAsc = false, onSort = function() page:Refresh() end,
    isSelected = function(d) return page.focus ~= nil and page.focus(d) == true end,
    onClick = function(d) page:OpenCraft(d) end,
    onItemOpen = function(d) ctx.Go("market", tostring(d.itemID)) end,
    onTooltip = function(d, tip)
      local names = {}
      for _, src in ipairs(d.sources or {}) do names[#names + 1] = A.Crafting.SOURCE_LABEL[src] or src end
      tip:AddLine(" ")
      tip:AddLine((d.recipe.p and (d.recipe.p .. ": ") or "") .. #d.recipe.r .. " materials, " .. d.recipe.q .. " per craft", 0.8, 0.8, 0.8)
      if #names > 0 then tip:AddLine("Prices from " .. table.concat(names, ", "), 0.6, 0.6, 0.6) end
    end,
    emptyText = "No recipes cached yet: open each profession window once" })
  clist.frame:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -S.Compact("gap"))
  clist.frame:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  clist.frame:Hide()
  page.clist = clist
  -- A craft row opens its cost/profit detail over the list (UI/CraftDetail.lua); page.craftRecipe is the open one.
  local cdetail = UI.CreateCraftDetail(f, bar, function() page:CloseCraft() end, function(id) ctx.Go("market", tostring(id)) end)
  page.craftDetail = cdetail
  local targets = UI.CreateTargetsPanel(f, bar, function() page.targetsOpen = nil; page:Refresh() end,
    function() page:Refresh() end)
  page.targets = targets
  local learn = UI.CreateCanLearnList(f, bar, function(id) ctx.Go("market", tostring(id)) end)
  learn.onMessage = function(text, short) page:SetInfo(text, short) end
  page.learn = learn
  local de = UI.CreateDEDealsList(f, bar, function() page:SetMode("snipe") end)
  de.onMessage = function(text, short) page:SetInfo(text, short) end
  page.de = de
  local vd = UI.CreateVendorDealsList(f, bar, function() page:SetMode("snipe") end)
  vd.onMessage = function(text, short) page:SetInfo(text, short) end
  vd.onSection = function() page:Refresh() end
  page.vd = vd
  local cr = UI.CreateCratesList(f, bar)
  cr.onMessage = function(text, short) page:SetInfo(text, short) end
  cr.onSection = function() page:Refresh() end
  page.cr = cr

  -- ## Snipe mode ---------------------------------------------------------------
  local sn = CreateFrame("Frame", nil, f)
  sn:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -S.Compact("gap"))
  sn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  page.snipe = sn

  local function nameOf(id) return M.NameOf(id) or ("Item " .. id) end
  local function linkOf(id)
    if not (C_Item and C_Item.GetItemInfo) then return nil end
    local ok, _, link = pcall(C_Item.GetItemInfo, id)
    return ok and type(link) == "string" and link or nil
  end
  local function say(fs, text, color)
    fs._t, fs._c, fs.stale = text, color, nil
    fs:SetText(text and S.Color(text, color or "muted") or "")
  end

  -- The two views share the top of the page: Recommended (the default) and My list. The calibration line and the
  -- results below are the same for both.
  local Picks = A.SniperPicks
  local function listView() return UI.Settings().sniperView == "list" end
  local viewBar = CreateFrame("Frame", nil, sn)
  viewBar:SetPoint("TOPLEFT", sn, "TOPLEFT", 0, 0)
  viewBar:SetPoint("TOPRIGHT", sn, "TOPRIGHT", 0, 0)
  viewBar:SetHeight(26)
  local picksChip = S.FitWidth(S.Button(viewBar, "Recommended", 130, 24, function() page:SetView("picks") end), 130)
  local listChip = S.FitWidth(S.Button(viewBar, "My list", 90, 24, function() page:SetView("list") end), 90)
  picksChip:SetPoint("LEFT", viewBar, "LEFT", 0, 0)
  listChip:SetPoint("LEFT", picksChip, "RIGHT", 6, 0)
  page.picksChip, page.listChip = picksChip, listChip
  local picksSettings = UI.SettingsLink(viewBar, "Recommended settings", "goblinomics", "picks")
  picksSettings:SetPoint("RIGHT", viewBar, "RIGHT", 0, 0)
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
  local itemBox = S.SearchBox(addBar, "Item name, id or shift-click an item", function()
    if not settingText then pickedID = nil end
  end, 0) -- no debounce: Add reads pickedID, which has to follow the last keystroke
  itemBox:SetWidth(270)
  itemBox:SetPoint("LEFT", addBar, "LEFT", 0, 0)
  itemBox.edit:SetMaxLetters(200)
  page.itemBox = itemBox
  local addMsg = S.Text(addBar, S.FONT_SMALL, "LEFT", C.muted)

  local function putLink(link)
    if type(link) ~= "string" or not itemBox.edit:HasFocus() then return end
    local id = U.ItemIDFromLink(link)
    if not id then return end
    settingText = true
    itemBox:SetText(U.NameFromLink(link) or tostring(id))
    settingText = false
    pickedID = id
  end
  if hooksecurefunc then -- a shift-click on an item while the box has focus fills it
    pcall(hooksecurefunc, "ChatEdit_InsertLink", putLink)
    pcall(hooksecurefunc, "HandleModifiedItemClick", putLink)
  end

  -- Item id for what the box holds: a link, a number, an exact client lookup, then the Market search.
  local function resolve(text)
    text = trim(text)
    if pickedID and text ~= "" then return pickedID end
    if text == "" then return nil, "Type an item name or id, or shift-click an item into the box." end
    local id = U.ItemIDFromLink(text) or tonumber(text:match("^(%d+)$")) or tonumber(text:match("^item:(%d+)"))
    if id then return id end
    if C_Item and C_Item.GetItemIDForItemInfo then
      local ok, v = pcall(C_Item.GetItemIDForItemInfo, text)
      if ok and type(v) == "number" then return v end
    end
    local db, now = A.DB.Get(), time()
    local _, ours = M.OurItems(db, now)
    local found = M.Search(text, ours, 30)
    local first
    for _, it in ipairs(found) do
      if it.itemID then
        if (it.displayName or ""):lower() == text:lower() then return it.itemID end
        first = first or it.itemID
      end
    end
    if first then return first end
    return nil, "No item called \"" .. text .. "\" is known yet. Shift-click the item into the box instead."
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
    if btn and added and #added > 0 then armed, undoIDs = btn, added; btn:SetLabel("Undo add") end
  end

  function page:AddItem()
    local id, why = resolve(itemBox:GetText())
    if not id then note(why, "orange"); return end
    if inList(id) then note(nameOf(id) .. " is already on the list.", "orange"); return end
    local ok, err = Sn.Add(id)
    if not ok then note("Could not add: " .. tostring(err), "red"); return end
    M.RequestName(id)
    settingText, pickedID = true, nil
    itemBox:SetText("")
    settingText = false
    note("Added " .. nameOf(id) .. ".", "green")
    self:RefreshSnipe()
  end

  local function addMany(btn, ids, what)
    local added = {}
    for _, id in ipairs(ids) do
      if not inList(id) and Sn.Add(id) then added[#added + 1] = id; M.RequestName(id) end
    end
    local n = #added
    if #ids == 0 then note("Nothing " .. what .. ".", "orange")
    else note(string.format("Added %d new %s (%d already on the list).", n, n == 1 and "item" or "items", #ids - n), n > 0 and "green" or "muted", btn, added) end
    page:RefreshSnipe()
  end

  function page:UndoAdd()
    if not undoIDs then return end
    local n = 0
    for _, id in ipairs(undoIDs) do if Sn.Remove(id) then n = n + 1 end end
    note(string.format("Removed the %d %s just added.", n, n == 1 and "item" or "items"), "muted")
    self:RefreshSnipe()
  end
  -- A bulk-add button: adds what ids() returns, or undoes its last add while it reads "Undo add".
  local function bulkButton(label, w, ids, what)
    local b
    b = S.FitWidth(S.Button(addBar, label, w, 24, function()
      if armed == b then page:UndoAdd() else addMany(b, ids(), what) end
    end), w)
    b.addLabel = label
    return b
  end

  local addBtn = S.FitWidth(S.Button(addBar, "Add", 50, 24, function() page:AddItem() end), 50)
  addBtn:SetPoint("LEFT", itemBox, "RIGHT", 6, 0)
  itemBox.edit:HookScript("OnEnterPressed", function() page:AddItem() end)
  local wlBtn = bulkButton("Add watchlist", 100, function() return Sn.FromWatchlist() end, "pinned on the Market page")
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
    if e.mode == "max" then return "Max " .. U.CoinsShort(e.max) end
    return string.format("%.0f%% of value", e.pct * 100)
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
      local ok, err = false, "type the maximum price in gold, e.g. 1.5"
      if copper and copper >= 1 then ok, err = Sn.Set(e.itemID, { mode = "max", max = copper }) end
      if not ok then note("Max price not set: " .. tostring(err), "red") end
    end
    page:RefreshSnipe()
  end
  local ecols = {
    { key = "itemName", title = "Snipe list", weight = 30, firstAsc = true, kind = "item" },
    { key = "buyAt", title = "Buy at", width = 112, nosort = true, kind = "button",
      label = threshText, click = openPct },
    { key = "maxG", title = "Max (gold)", width = 84, nosort = true, kind = "edit", placeholder = "gold",
      value = function(e) return e.mode == "max" and goldText(e.max) or "" end, commit = commitMax },
    { key = "value", title = "Market value", width = 110, align = "RIGHT", text = function(e) return money(e.value) end },
    { key = "thr", title = "Buys up to", width = 100, align = "RIGHT",
      text = function(e) return e.thr and S.Color(U.CoinsShort(e.thr), "gold") or S.Color("no value", "dim") end },
    { key = "remove", title = "", width = 76, nosort = true, kind = "button",
      label = function() return "Remove" end,
      click = function(e) Sn.Remove(e.itemID); page:RefreshSnipe() end },
  }
  local elist = UI.CreateList(sn, ecols, { id = "sniper.extras", sortKey = "itemName", sortAsc = true, rowH = S.Compact("rowH"),
    onSort = function() page:RefreshSnipe() end,
    onClick = function(d) UI.ShowItem(d.itemID) end,
    onItemOpen = function(d) ctx.Go("market", tostring(d.itemID)) end,
    onTooltip = function(d, tip)
      tip:AddLine(" ")
      if d.value then
        tip:AddLine(string.format("Market value %s (14-day median). %s buys listings up to %s per unit.",
          U.Coins(d.value, true), threshText(d), d.thr and U.Coins(d.thr, true) or "-"), 0.8, 0.8, 0.8, true)
      else
        tip:AddLine("No market value yet: the scan skips this item until a price history exists, unless it has a fixed maximum.", 0.8, 0.8, 0.8, true)
      end
    end,
    emptyText = "My list is empty. Type an item name or shift-click an item into the box above, or add your watchlist." })
  elist.frame:SetPoint("TOPLEFT", addBar, "BOTTOMLEFT", 0, -6)
  elist.frame:SetPoint("TOPRIGHT", addBar, "BOTTOMRIGHT", 0, -6)
  elist.frame:SetHeight(EDITOR_H)
  page.elist = elist

  -- Recommended: SniperPicks rows, best first. Click shows the item, shift-click opens it on the Market page.
  local function tagsText(r)
    local t = {}
    if r.flips and r.flips > 0 and r.flipROI then
      t[#t + 1] = S.Color(string.format("flipped %d, %+.0f%%", r.flips, r.flipROI * 100), r.flipROI > 0 and "green" or "orange")
    end
    if r.held > 0 then t[#t + 1] = S.Color("hold " .. r.held, "muted") end
    if inList(r.itemID) then t[#t + 1] = S.Color("on My list", "gold") end
    return #t > 0 and table.concat(t, ", ") or S.Color("-", "dim")
  end
  local pcols = {
    { key = "itemName", title = "Item", weight = 26, firstAsc = true, kind = "item" },
    { key = "current", title = "Price now", width = 84, align = "RIGHT", firstAsc = true, text = function(r) return money(r.current) end },
    { key = "value", title = "Usual", width = 84, align = "RIGHT", text = function(r) return money(r.value) end },
    { key = "pct", title = "% of usual", width = 72, align = "RIGHT", firstAsc = true,
      text = function(r) return S.Color(string.format("%.0f%%", r.pct * 100), "green") end },
    { key = "profit", title = "Profit / unit", width = 84, align = "RIGHT", text = function(r) return S.Signed(r.profit) end },
    { key = "volume", title = "Listed / day", width = 76, align = "RIGHT", text = function(r) return string.format("%.0f", r.volume) end },
    { key = "tags", title = "", weight = 18, nosort = true, text = tagsText },
  }
  local plist = UI.CreateList(sn, pcols, { id = "sniper.pending", sortKey = "score", sortAsc = false, rowH = S.Compact("rowH"),
    onSort = function() page:RefreshSnipe() end,
    onClick = function(r) UI.ShowItem(r.itemID) end,
    onItemOpen = function(r) ctx.Go("market", tostring(r.itemID)) end,
    onTooltip = function(r, tip)
      tip:AddLine(" ")
      tip:AddLine(string.format("Auctionator saw it today at %s, %.0f%% of its usual %s (median of %d days of prices).",
        U.Coins(r.current, true), r.pct * 100, U.Coins(r.value, true), r.days), 0.8, 0.8, 0.8, true)
      tip:AddLine(string.format("About %.0f listed per day. Sold at the usual price, after the %.0f%% AH cut: %s profit per unit.",
        r.volume, Sn.Cut() * 100, U.Coins(r.profit, true)), 0.8, 0.8, 0.8, true)
      if r.flips and r.flips > 0 and r.flipROI then
        tip:AddLine(string.format("You flipped it %d %s, average return %+.0f%%%s.", r.flips, r.flips == 1 and "time" or "times",
          r.flipROI * 100, r.score > r.profit and ": it ranks higher" or ""), 0.8, 0.8, 0.8, true)
      end
      local keep = A.Targets.SniperKeep(A.DB.Get(), r.itemID, time())
      tip:AddLine(string.format("You hold %d%s.", r.held, keep and string.format("; the buy list stops at %d", keep) or ""), 0.8, 0.8, 0.8, true)
      tip:AddLine("The listing may be gone already: Scan searches the top recommendations live, one per click.", 0.5, 0.8, 1, true)
    end,
    emptyText = "" })
  plist.frame:SetPoint("TOPLEFT", slot, "TOPLEFT", 0, 0)
  plist.frame:SetPoint("BOTTOMRIGHT", slot, "BOTTOMRIGHT", 0, 0)
  page.plist = plist

  -- Why nothing is recommended: the counts of what each rule left out (SniperPicks st).
  local function picksEmpty(st)
    if st.pending then return "Looking through Auctionator's prices for deals..." end
    if st.seen == 0 then
      return "No Auctionator prices yet. Run a scan in Auctionator and the deals it finds show here."
    end
    local s = UI.Settings()
    local parts = {}
    local function add(n, text) if n > 0 then parts[#parts + 1] = string.format(text, n) end end
    add(st.noPrice, "%d without a price")
    add(st.stale, "%d not seen today (run an Auctionator scan)")
    add(st.noHistory, "%d with under " .. Picks.MIN_DAYS .. " days of prices")
    add(st.lowVolume, "%d under " .. Picks.MinVolume(s) .. " listed per day")
    add(st.notCheap, "%d above " .. string.format("%.0f", Sn.DefaultPct() * 100) .. "%% of the usual price")
    add(st.lowProfit, "%d under " .. U.CoinsShort(Picks.MinProfit(s)) .. " profit per unit")
    add(st.held, "%d you already hold enough of (Targets)")
    return string.format("No deals right now. Looked at %d items: %s. Adjust the limits in Recommended settings or change \"Default buy price\" under Sniper.",
      st.seen, table.concat(parts, ", "))
  end

  function page:SetView(which)
    UI.Settings().sniperView = which == "list" and "list" or nil
    self:RefreshSnipe()
  end

  -- The last scan or purchase message (say(scanMsg, ...)); the toolbar's info line shows it (page:SnipeInfo).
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
    local parts = { string.format("%d bought, %d resold", g.bought, g.sold) }
    if g.stuck > 0 then parts[#parts + 1] = g.stuck .. " stuck" end
    if g.pending > 0 then parts[#parts + 1] = g.pending .. " too recent" end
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
      if not (GameTooltip and cal) then return end
      local g, info = cal.levels[lv], A.Trust.LEVELS[lv]
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
      GameTooltip:SetText(info.label .. " trust deals you bought", 1, 0.82, 0)
      GameTooltip:AddLine(string.format("%d %s: %s units. Resold %s of the units old enough to judge (%d days).", g.lots,
        g.lots == 1 and "deal" or "deals", outcome(g), share(g.share), A.Outcomes.STUCK_DAYS), 0.8, 0.8, 0.8, true)
      if g.expected > 0 then
        GameTooltip:AddLine(string.format("Realised %s vs expected %s on the resold units (%s).", U.CoinsShort(math.floor(g.realised + 0.5)),
          U.CoinsShort(math.floor(g.expected + 0.5)), vs(g.vs)), 0.8, 0.8, 0.8, true)
      end
      for _, it in ipairs(g.top or {}) do
        GameTooltip:AddLine(string.format("%s: %s%s", it.name or tostring(it.key), outcome(it), it.vs and (DOT .. vs(it.vs) .. " vs expected") or ""), 1, 1, 1, true)
      end
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    calibCells[#calibCells + 1] = b
  end

  -- The line shortens to fit the width: the full summary, then a short summary, then cells without the
  -- realised vs expected share, then the empty levels dropped and the last levels dropped until it fits.
  local function layoutCalibration(cal, tier, room)
    local d = cal.deals
    if tier == 1 then
      calibHead:SetText(string.format("Deals you bought: %d%sresold %s%srealised vs expected %s", d.lots, DOT, share(d.share), DOT, vs(d.vs)))
    else
      calibHead:SetText(string.format("Deals %d%sresold %s%s%s vs expected", d.lots, DOT, share(d.share), DOT, vs(d.vs)))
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
      calibHead:SetText("Deals you bought: none yet. Sniper buys are followed to their resale here, by trust level.")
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
    if not p then return "Buy" end
    if p.status == "confirm" then return string.format("Confirm %d\195\151 @ %s", p.qty, U.Coins(p.unitPrice, true)) end
    if p.status == "refused" then return "Price rose" end
    if p.status == "sent" then return "Sent..." end
    return p.kind == "item" and "Checking..." or "Getting price..."
  end
  local function buyEnabled(h)
    local p = Sn.Pending()
    if not p then return Sn.Ready() end
    local mine = pendingFor(h)
    return mine ~= nil and mine.status == "confirm"
  end
  function page:BuyClick(h)
    local p = pendingFor(h)
    if p then
      if p.status == "confirm" then
        local ok, why = Sn.Confirm()
        if ok then say(scanMsg, "Purchase sent, waiting for the Auction House...", "muted")
        else say(scanMsg, "Not bought: " .. tostring(why), "red") end
      end
      return
    end
    local ok, why = Sn.Buy(h, h.units and h.units > 0 and h.units or h.qty)
    if not ok then
      say(scanMsg, "Not bought: " .. tostring(why), "red")
    elseif h.commodity then
      buying = h
      say(scanMsg, "Getting the current price for " .. h.qty .. " units...", "muted")
    else
      buying = h
      say(scanMsg, "Checking the listing again before the bid...", "muted")
    end
    self:RefreshScan()
  end

  -- Buy next (key binding or wheel up): starts the top listing's purchase, the next press confirms it.
  function page:BuyNext()
    local before = Sn.Pending()
    local top = (not before) and Sn.Queue()[1] or nil
    local ok, why = Sn.BuyPress()
    if not ok then
      say(scanMsg, "Not bought: " .. tostring(why), "red")
    elseif before and before.status == "confirm" then
      say(scanMsg, "Purchase sent, waiting for the Auction House...", "muted")
    elseif top then
      buying = top
      say(scanMsg, top.commodity and ("Getting the current price for " .. (top.units or top.qty) .. " units...")
        or "Checking the listing again before the bid...", "muted")
    end
    self:RefreshScan()
  end

  -- Wheel over the results: up = Buy next, its confirm only after Sniper.WHEEL_PAUSE with no tick (the bar on
  -- the Confirm button fills over it); down only scrolls. Returns true when the tick was a buy action.
  function page:Wheel(delta)
    if UI.Settings().sniperWheel == false then return false end
    if not Sn.Ready() or delta <= 0 then Sn.WheelPress(delta); return false end
    local before = Sn.Pending()
    local top = (not before) and Sn.Queue()[1] or nil
    local ok, why = Sn.WheelPress(delta)
    if not ok then
      say(scanMsg, before and before.status == "confirm" and Sn.Pending() and Sn.Pending().status == "confirm"
        and "Pause on the wheel until the bar fills, then tick again to buy." or ("Not bought: " .. tostring(why)), "orange")
    elseif before and before.status == "confirm" then
      say(scanMsg, "Purchase sent, waiting for the Auction House...", "muted")
    elseif top then
      buying = top
      say(scanMsg, top.commodity and ("Getting the current price for " .. (top.units or top.qty) .. " units...")
        or "Checking the listing again before the bid...", "muted")
    end
    self:RefreshScan()
    return true
  end

  local function pctText(h)
    local good = h.unitPrice <= h.threshold
    return S.InexactText(S.Color(string.format("%.0f%%", h.pctOfValue * 100), good and "green" or "orange"), h.inexact)
  end
  local function trustText(h)
    local t = h.trust
    if not t then return S.Color("-", "dim") end
    local lv = A.Trust.LEVELS[t.level]
    return S.Color(lv.label .. " " .. t.score, lv.color)
  end
  local STATUS_COLOR = { ok = "green", warn = "orange", bad = "red", unknown = "dim" }
  local rcols = {
    { key = "rank", title = "#", width = 30, align = "RIGHT", firstAsc = true,
      text = function(h) return h.inBudget and S.Color(tostring(h.rank), "gold") or S.Color("-", "dim") end },
    { key = "itemName", title = "Item", weight = 26, firstAsc = true, kind = "item" },
    { key = "unitPrice", title = "Unit price", width = 78, align = "RIGHT", firstAsc = true,
      text = function(h) return U.CoinsShort(h.unitPrice) end },
    { key = "pctOfValue", title = "% of value", width = 78, align = "RIGHT", firstAsc = true, text = pctText },
    { key = "trustScore", title = "Trust", width = 78, align = "RIGHT", text = trustText },
    { key = "qty", title = "Qty", width = 44, align = "RIGHT", text = function(h) return tostring(h.qty) end },
    { key = "estProfitUnit", title = "Profit / unit", width = 84, align = "RIGHT", text = function(h) return S.Signed(h.estProfitUnit) end },
    { key = "estProfit", title = "Profit total", width = 84, align = "RIGHT", text = function(h) return S.Signed(h.estProfit) end },
    { key = "chance", title = "Sells", width = 96, align = "RIGHT",
      text = function(h)
        local c = h.confidence == "high" and "green" or (h.confidence == "medium" and "muted" or "orange")
        return string.format("%.0f%% ", (h.chance or 0) * 100) .. S.Color(h.confidence or "", c)
      end },
    { key = "buy", title = "", width = 150, nosort = true, kind = "button",
      label = buyLabel, enabled = buyEnabled, click = function(h) page:BuyClick(h) end,
      fill = function(h) -- the wheel pause on the armed purchase's Confirm
        local p = pendingFor(h)
        if not (p and p.status == "confirm") or UI.Settings().sniperWheel == false then return nil end
        return Sn.WheelProgress()
      end },
    { key = "cancel", title = "", width = 66, nosort = true, kind = "button",
      label = function(h) local p = pendingFor(h); return p and p.status ~= "sent" and "Cancel" or nil end,
      click = function()
        Sn.CancelPurchase(); buying = nil
        say(scanMsg, "Purchase cancelled.", "muted")
        page:RefreshScan()
      end },
  }
  local rlist = UI.CreateList(sn, rcols, { id = "sniper.ranks", sortKey = "rank", sortAsc = true, rowH = S.Compact("rowH"),
    isSelected = function(h) return page.focus ~= nil and page.focus(h) == true end,
    onSort = function() page:RefreshScan() end,
    onClick = function(h) UI.ShowItem(h.itemID) end,
    onItemOpen = function(h) ctx.Go("market", tostring(h.itemID)) end,
    onTooltip = function(h, tip)
      tip:AddLine(" ")
      tip:AddLine(string.format("Market value %s, you pay %s per unit (%.0f%%). After the %.0f%% AH cut: %s per unit, %s for %d.",
        U.Coins(h.value, true), U.Coins(h.unitPrice, true), h.pctOfValue * 100, (h.cut or A.Sniper.Cut()) * 100,
        U.Coins(h.value - math.floor(h.value * (h.cut or A.Sniper.Cut())), true), U.Coins(h.estProfit, true), h.qty), 0.8, 0.8, 0.8, true)
      if h.inexact then tip:AddLine(S.Color(S.INEXACT_REASON, "orange"), 1, 1, 1, true) end
      if h.chance then
        tip:AddLine(string.format("Chance to sell within %d h: %.0f%% (%s: %s). Rank = profit per unit x chance = %s.",
          h.horizon, h.chance * 100, h.confidence, h.confText or "", U.Coins(math.floor(h.score or 0), true)), 0.8, 0.8, 0.8, true)
      end
      local t = h.trust
      if t then
        local lv = A.Trust.LEVELS[t.level]
        tip:AddLine(S.Color(string.format("Trust: %s (%d/100)", lv.label, t.score), lv.color))
        for _, c in ipairs(t.checks) do
          local pts = c.points ~= 0 and string.format("%+d  ", c.points) or ""
          tip:AddLine(S.Color(pts .. c.text, STATUS_COLOR[c.status] or "muted"), 1, 1, 1, true)
        end
      end
      if h.flipN and h.flipN > 0 and h.flipROI then
        tip:AddLine(string.format("Your flips of this item: %d, average ROI %+.0f%%.", h.flipN, h.flipROI * 100), 0.8, 0.8, 0.8, true)
      end
      if h.capped then
        tip:AddLine(string.format("You hold %d and its target is %d (Targets, or the stock cap in Recommended settings): %s.",
          Picks.Held(h.itemID), A.Targets.SniperKeep(A.DB.Get(), h.itemID, time()) or 0,
          h.inBudget and string.format("only %d of these fit", h.units) or "not on the buy list"), 0.8, 0.6, 0.3, true)
      elseif not h.inBudget then tip:AddLine("Outside the budget or no profit after the cut: not on the buy list.", 0.8, 0.6, 0.3, true) end
      tip:AddLine(h.commodity and "Commodity: Buy quotes the price, a second press confirms it."
        or "Single auction: Buy searches it again, a second press pays the buyout.", 0.6, 0.6, 0.6, true)
    end,
    emptyText = "" })
  rlist.frame:SetPoint("TOPLEFT", calib, "BOTTOMLEFT", 0, -2)
  rlist.frame:SetPoint("BOTTOMRIGHT", sn, "BOTTOMRIGHT", 0, 0)
  page.rlist = rlist

  -- Snipe mode fits its height and width: the item box gives up width (down to 140 px) so the add message
  -- keeps 160 px, and the editor (and the Recommended list in its place) gives up rows (down to two) so the
  -- results keep their header and three rows.
  function page:ArrangeSnipe()
    local W, Hgt = sn:GetWidth() or 0, sn:GetHeight() or 0
    if W <= 0 or Hgt <= 0 then return end
    local btns = addBtn:GetWidth() + wlBtn:GetWidth() + 12
    itemBox:SetWidth(math.max(140, math.min(270, W - btns - 12 - 160)))
    local others = 26 + 6 + 26 + 6 + 6 + CALIB_H + 2
    local resultsMin = rlist.headerH + 3 * rlist.rowH + 8
    local editorMin = elist.headerH + 2 * elist.rowH + 8
    local h = math.max(editorMin, math.min(EDITOR_H, Hgt - others - resultsMin))
    elist.frame:SetHeight(h)
    slot:SetHeight(26 + 6 + h)
  end
  sn:SetScript("OnSizeChanged", function() page:ArrangeSnipe() end)
  S.OnRelayout(function() page:ArrangeSnipe() end)

  -- Wheel over the results: with wheel buying on (settings.sniperWheel, default on) an up tick is one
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

  -- One press = one Step (the scan starts on the first press). Called from AHLedger_SnipeScan: the Scan key binding
  -- and the AH panel's Scan button.
  function page:ScanClick()
    if not Sn.Status().running then buying = nil end
    local ok, why = Sn.ScanPress()
    if ok then say(scanMsg, nil)
    elseif why == "done" then say(scanMsg, "Scan finished.", "muted")
    elseif why == "throttled" then say(scanMsg, "The Auction House is busy, click again in a moment.", "orange")
    elseif why == "waiting for results" then say(scanMsg, "Still waiting for the last search, click again in a moment.", "orange")
    elseif why == "nothing to scan" then say(scanMsg, "Nothing to scan: no deals recommended right now and My list is empty.", "orange")
    else say(scanMsg, tostring(why), "red") end
    scanMsg.stale = why == "throttled" or why == "waiting for results" -- past once the AH answers (OnUpdate)
    self:RefreshScan()
  end

  function page:RefreshScan()
    if not A.DB.ready then return end
    local st = Sn.Status()
    if not Sn.Pending() then buying = nil end
    local list2 = Sn.BuyList()
    local hits, hidden, small = list2.rows, list2.hidden or 0, list2.small or 0
    local smallText = small > 0 and string.format("%d under %s profit hidden", small, U.CoinsShort(list2.minProfit)) or nil
    local showRisky = A.Trust.ShowRisky(UI.Settings())
    riskyBtn:SetSelected(showRisky)
    riskyBtn:SetLabel(showRisky and "Hide risky" or "Show risky")
    for _, h in ipairs(hits) do h.itemName = nameOf(h.itemID) end
    Q.Sort(hits, rlist.sortKey, rlist.sortAsc)
    self.hits, self.hiddenRisky = hits, hidden
    rlist:SetRows(hits)
    if st.total > 0 then
      self.scanLine = string.format("%d of %d items searched%s, %d %s%s%s%s", st.scanned + st.failed, st.total,
        st.recommended > 0 and string.format(" (%d from My list, %d recommended)", st.watched, st.recommended) or "", #hits,
        #hits == 1 and "listing" or "listings",
        (hidden > 0 and (", " .. hidden .. " low trust hidden") or "") .. (smallText and (", " .. smallText) or ""),
        st.skipped > 0 and (", " .. st.skipped .. " skipped (no market value)") or "",
        (st.stale > 0 and (", " .. st.stale .. " skipped (price older than " .. Sn.MaxAgeDays() .. " d)") or "")
          .. (st.failed > 0 and (", " .. st.failed .. " failed") or ""))
        .. (list2.picked > 0 and string.format(". Buy list: %d within budget, cost %s, expected profit %s.", list2.picked,
          U.CoinsShort(list2.spent), U.CoinsShort(math.floor(list2.expected))) or "")
    else
      self.scanLine = nil
    end
    self:SnipeInfo()
    local empty
    if not st.open then empty = "Open the Auction House to scan. Recommendations and My list can be looked at anywhere."
    elseif st.total == 0 and #Sn.List() + #(Picks.Compute()) == 0 then empty = "Nothing to scan: no deals recommended right now and My list is empty."
    elseif st.total == 0 then empty = "Scan on the AH panel's Sniper tab or with the Scan key: one item per press, My list first, then the recommendations."
    elseif st.done then
      empty = hidden > 0 and (hidden .. " low-trust " .. (hidden == 1 and "listing" or "listings") .. " hidden. Click Show risky to see them.")
        or smallText and ("No listings at or below your thresholds: " .. smallText .. " (Settings > Goblinomics > Min profit per deal).")
        or "No listings at or below your thresholds. Scan again from the AH panel."
    else empty = "No listings below your thresholds yet. Keep pressing Scan." end
    rlist:SetEmptyText(empty)
    rlist.empty:SetShown(#hits == 0)
  end

  -- The toolbar's info line in Snipe mode: a message that needs reading (a refusal, an error, a quote), else the
  -- scan's summary, else the last progress message, else what the tool does. The (?) holds the help and the summary.
  local SNIPE_HELP = "Recommends deals from Auctionator's prices for every item: seen today at or below your share of the usual price, listed often, worth the profit after the AH cut, and you hold few of them. Scan (on the AH panel's Sniper tab, or its key binding) searches My list first, then the top recommendations, one press per item, and ranks the listings by profit x chance to sell within your budget. Bind keys for Scan and Buy next in the key bindings; with the mouse over the results the wheel buys (up) or skips (down) the top listing."
  local SNIPE_SHORT = "Recommends deals from Auctionator's prices. Scan (AH panel) searches My list, then the top recommendations."
  function page:SnipeInfo()
    if UI.GoldMode(self) ~= "snipe" then return end
    local msg, c, line = scanMsg._t, scanMsg._c or "muted", self.scanLine
    local show = (msg and c ~= "muted" and S.Color(msg, c)) or line or (msg and S.Color(msg, c)) or SNIPE_SHORT
    self:SetInfo(SNIPE_HELP .. (line and ("\n\n" .. line) or ""), show)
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

  -- Recommended rows: a copy of SniperPicks.Compute (its memo keeps the rank order ScanIDs reads), sorted by the header.
  function page:PickRows()
    local all, st = Picks.Compute()
    local rows = {}
    for i, r in ipairs(all) do
      r.itemName = M.NameOf(r.itemID)
      if not r.itemName then M.RequestName(r.itemID); r.itemName = "Item " .. r.itemID end
      r.link = linkOf(r.itemID)
      rows[i] = r
    end
    return Q.Sort(rows, plist.sortKey, plist.sortAsc), st
  end

  function page:RefreshSnipe()
    if not A.DB.ready then return end
    local lv = listView()
    addBar:SetShown(lv)
    elist.frame:SetShown(lv)
    plist.frame:SetShown(not lv)
    picksChip:SetSelected(not lv)
    listChip:SetSelected(lv)
    picksSettings:SetShown(not lv)
    local rows = self:EditorRows()
    self.entries = rows
    local picks, st = self:PickRows()
    self.picks = picks
    picksChip:SetLabel(string.format("Recommended (%d)", st.picked))
    listChip:SetLabel(string.format("My list (%d)", #rows))
    picksChip.fit(); listChip.fit()
    if lv then elist:SetRows(rows) else
      plist:SetRows(picks)
      plist:SetEmptyText(picksEmpty(st))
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
      if p and p.status == "refused" then say(scanMsg, "Price went up, not bought.", "red")
      elseif p and p.status == "confirm" then
        say(scanMsg, string.format("Price quoted: %d units for %s. Click Confirm to buy.", p.qty, U.Coins(p.totalPrice, true)), "gold")
      elseif not p and hadPending then say(scanMsg, "Purchase failed or cancelled, nothing bought.", "orange") end
      hadPending = p ~= nil
    elseif kind == "sentTimeout" then
      hadPending = false
      say(scanMsg, "No answer to the purchase yet: it may still go through. Check your mail.", "orange")
    elseif kind == "lateFailed" then
      say(scanMsg, "The earlier purchase failed, nothing bought.", "orange")
    elseif kind == "rejected" then
      local r = Sn.LastReject()
      say(scanMsg, string.format("Not bought: %s %s. Scan again to refresh the listings.", nameOf(r and r.itemID or 0), r and r.reason or "changed"), "orange")
    elseif kind == "bought" then
      hadPending = false
      say(scanMsg, "Bought. Scan again to refresh the listings.", "green")
    elseif kind == "closed" then
      say(scanMsg, "The Auction House closed: scan stopped.", "orange")
    elseif kind == "done" then
      local n = #(Sn.Shown(Sn.Hits()))
      say(scanMsg, string.format("Scan finished: %d %s.", n, n == 1 and "listing" or "listings"), "muted")
    elseif (kind == "progress" or kind == "hits" or kind == "throttle") and scanMsg.stale then
      say(scanMsg, nil) -- the AH answered: "still waiting" or "busy" is past
    end
    -- a closed window does no work (the Ledger view refreshes the page on open); progress changes no plan input
    if f:IsVisible() then page:RefreshScan() end
    if kind ~= "progress" and f:IsVisible() and page.plan:IsShown() then page:RefreshPlan() end
  end)
  Picks.Subscribe(function() if sn:IsVisible() then page:RefreshSnipe() end end) -- a finished walk: the new picks
  -- Item names arrive in bursts while browsing: refresh once, 0.5 s after the first one the list waits for.
  local infoPending
  local function onItemInfo()
    if not M.waiting or infoPending or not f:IsVisible() then return end
    infoPending = true
    local function go()
      infoPending = false
      if not (M.waiting and f:IsVisible()) then return end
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
    crafts = function() return page:CraftRows() end,
    buys = function(hours) return Sn.BuyList({ budget = math.huge, hours = hours }).rows end,
    de = function() return (A.DEDeals.Compute({})) end,
    vendor = function() return (A.VendorDeals.Compute({})) end,
    scanned = function() return #Sn.Hits() > 0 end,
    go = function(a) page:PlanGo(a) end,
    openSniper = function() page:SetMode("snipe") end })
  planView.frame:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -S.Compact("gap"))
  planView.frame:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  page.planView, page.plan = planView, planView.frame

  -- The selected action's tool: the Sniper hit, the craft row, the Disenchant row or the Vendor row (nothing is
  -- bought, crafted or posted from here).
  function page:PlanGo(a)
    local t = a and a.target
    if not t then return end
    if t.kind == "hit" then
      self:SetMode("snipe")
      self.focus = function(h) return h.itemID == t.itemID and (t.auctionID == nil or h.auctionID == t.auctionID) end
      rlist:RefreshSelection()
      rlist:ScrollTo(self.focus)
    elseif t.kind == "craft" then
      self:SetMode("crafts")
      self.focus = function(r) return r.recipeID == t.recipeID end
      clist:RefreshSelection()
      clist:ScrollTo(self.focus)
    elseif t.kind == "de" then
      self:SetMode("de")
      de.list:ScrollTo(function(r) return r.key == t.key end)
    elseif t.kind == "vendor" then
      UI.Settings().vendorView = nil -- the deals section, where the row is
      self:SetMode("vendor")
      vd.list:ScrollTo(function(r) return r.key == t.key end)
    end
  end

  function page:RefreshPlan()
    planView:Refresh()
    self:SetInfo("What to do with an amount of gold: buys from your last Sniper scan, crafts, gear to disenchant and items a vendor pays more for, ranked by expected return (profit times the chance to sell, less the deposit lost when it does not) per gold, and filled in that order until the amount is used. Actions that return under " .. math.floor(P.MIN_RETURN * 100 + 0.5) .. "% are left out. A craft you have sold before is sized to what you sell within the horizon, less what you hold and list; one you have not sold is a craft batch. Type the amount in Invest (empty starts at your gold less the reserve; the Reserve button opens that setting) and pick Quick (2 days) or Week (7 days) for how long you give them to sell. Suggestions only: every buy and craft stays yours to do. Click a row to see why it is there; the button in the details opens its tool.",
      "Buys, crafts, disenchants and vendor deals ranked by return on the gold you invest.")
  end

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

  -- Crafts rows at or above the minimum profit per craft (Crafting.Floor), sorted; second value: every priced recipe.
  -- The rows and the total are kept while nothing they read moved: data version, Auctionator / candle stamp,
  -- character and scope, the minimum, the sort, the inventory stamp (units held move with it) and 10 s of the
  -- clock as a backstop. Opening or closing a craft, the Ledger tiles and the export reuse them.
  local craftMemo
  function page:CraftRows()
    local db, now = A.DB.Get(), time()
    local extra = ctx.Extra()
    local min, deal = A.Crafting.Floor(UI.Settings())
    local key = table.concat({ A.Data.version, A.History and A.History.Stamp() or 0, A.Inventory.Stamp(), db.nextId or 0, tostring(UI.state.char),
      tostring(extra.realm), tostring(extra.ah), tostring(extra.faction), tostring(extra.search), tostring(extra.tagMatch),
      tostring(min), tostring(deal), tostring(clist.sortKey), tostring(clist.sortAsc), math.floor(now / 10) }, "|")
    if craftMemo and craftMemo.db == db and craftMemo.key == key then return craftMemo.rows, craftMemo.total end
    local items = Q.Items(db, "all", UI.state.char, now, extra, "net", false)
    local buy, sell = craftChains(db)
    local all = A.Crafting.Rows(db, buy, items, heldOfID, function(id) return M.NameOf(id) end, sell)
    local rows = Q.Sort(A.Crafting.AtLeast(all, min), clist.sortKey, clist.sortAsc)
    craftMemo = { db = db, key = key, rows = rows, total = #all }
    return rows, #all
  end

  -- The Breakdown of a Crafts row: the same prices and cut as the row's profit, plus units held and the
  -- deposit of a 24 h posting (your own, else the formula).
  function page:CraftBreakdown(row)
    local db = A.DB.Get()
    local V = A.Verdict
    local learned = A.Data.Memo(db, "learnedDeposits", function() return V.LearnedDeposits(db.postings) end)
    local buy, sell = craftChains(db)
    return A.Crafting.Breakdown(row.recipe, buy, row.cutRatio, sell, { heldOf = heldOfID,
      unitsPerHour = A.CraftLoop.UnitsPerHour(db, row.itemID, time()),
      depositOf = function(id)
        local dep = V.Deposit(learned[id], A.History and A.History.VendorPrice(id), V.DEFAULT_DURATION)
        return dep and math.floor(dep) or nil
      end })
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
    local loaded = A.Mastercraft.Loaded()
    local where = loaded and "known recipes from Mastercraft plus any profession window you open"
      or "open each profession window to add more"
    local full = string.format("%d recipes (%s). Materials at the current price, the product at market value. The list asks for %d crafts of the top profitable recipes.",
      n, where, A.Crafting.Batch(UI.Settings()))
    if min == 0 then return full, string.format("%d recipes by profit.", n) end
    local at = U.CoinsShort(min)
    return full .. string.format(" Recipes under %s profit per craft are hidden (%s).", at,
        deal and "Settings > Goblinomics > Min profit per deal" or "Min profit"),
      string.format("%d of %d recipes make %s+ per craft.", #self.rows, self.craftTotal or #self.rows, at)
  end

  function page:Refresh()
    if not A.DB.ready then return end
    local m = mode()
    local crafts = m == "crafts"
    local hasTargets = crafts or m == "snipe"
    if not hasTargets then self.targetsOpen = nil end
    if not (crafts and A.Modules.On("recipes")) then self.learnOpen = nil end
    local tg = self.targetsOpen and true or false
    local lo = self.learnOpen and true or false
    sn:SetShown(m == "snipe" and not tg)
    if not crafts then self.craftRecipe = nil; clist.frame:Hide(); cdetail:Hide() end
    learn.frame:SetShown(lo)
    de.frame:SetShown(m == "de")
    vd.frame:SetShown(m == "vendor")
    cr.frame:SetShown(m == "crates")
    create:SetShown(m ~= "snipe" and m ~= "plan" and m ~= "de" and not lo)
    minProfit:SetShown(crafts and not lo)
    targetsBtn:SetShown(hasTargets)
    learnBtn:SetShown(crafts and A.Modules.On("recipes"))
    learnBtn:SetSelected(lo)
    riskyBtn:SetShown(m == "snipe" and not tg)
    if hasTargets then
      targetsBtn:SetLabel("Targets (" .. targets:Count() .. ")")
      targetsBtn:SetSelected(tg)
    end
    if tg then targets:Show() else targets:Hide() end
    self.plan:SetShown(m == "plan")
    self:ArrangeBar()
    if not m then return end -- the tool's module is off: the view shows the Ledger page instead
    if m == "snipe" then
      -- the info line comes from RefreshScan (page:SnipeInfo)
      self:RefreshSnipe()
      return
    end
    if m == "plan" then return self:RefreshPlan() end
    if m == "de" then
      self:SetInfo(de:Refresh())
      return
    end
    if m == "vendor" then
      self:SetInfo(vd:Refresh())
      create:SetEnabled(#vd:Specs() > 0 and H.CanCreateShoppingList())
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
    if crafts then
      self.rows, self.craftTotal = self:CraftRows()
      local min, deal = A.Crafting.Floor(UI.Settings())
      minProfit:SetLabel("Min profit: " .. (min > 0 and U.CoinsShort(min) or "any") .. (deal and " (all deals)" or ""))
      minProfit:SetSelected(min > 0)
      clist:SetRows(self.rows)
      local open
      for _, r in ipairs(self.rows) do if r.recipeID == self.craftRecipe then open = r end end
      if self.craftRecipe and not open then self.craftRecipe = nil end -- no longer priced or under the minimum: back to the list
      clist.frame:SetShown(not open and not tg)
      if open and not tg then cdetail:Show(open, self:CraftBreakdown(open)) else cdetail:Hide() end
      self:SetInfo(self:CraftInfo())
      local missing = A.Crafting.Missing(self.rows, A.Crafting.Batch(UI.Settings()), heldOfID)
      create:SetEnabled(#missing > 0 and H.CanCreateShoppingList())
      return
    end
  end

  function page:CreateCraftList()
    local missing = A.Crafting.Missing(self.rows, A.Crafting.Batch(UI.Settings()), heldOfID)
    local specs, skipped = A.Crafting.ShoppingSpecs(missing, function(id) return M.NameOf(id) end)
    if #specs == 0 then
      self:SetInfo(S.Color(skipped > 0 and "Material names are not loaded yet, try again in a moment." or "Nothing to buy.", "orange"))
      return
    end
    local n, err = H.CreateShoppingList(A.Crafting.LIST_NAME, specs)
    if n then
      A.Print(string.format("shopping list \"%s\" created in Auctionator with %d materials", A.Crafting.LIST_NAME, n))
      self:SetInfo(S.Color(string.format("Created the Auctionator shopping list \"%s\" with %d materials%s.", A.Crafting.LIST_NAME, n,
        skipped > 0 and (", " .. skipped .. " skipped (name not loaded)") or ""), "green"))
    else
      A.Print("could not create the shopping list: " .. tostring(err))
      self:SetInfo(S.Color("Could not create the shopping list: " .. tostring(err), "red"))
    end
  end

  function page:PutList(name, specs)
    if #specs == 0 then return end
    local n, err, st = H.UpdateShoppingList(name, specs)
    if n then
      local verb = (st and st.created == 0) and "Updated" or "Created"
      local extra = st and st.skipped > 0 and string.format(" (%d more items did not fit; delete the list in Auctionator and try again)", st.skipped) or ""
      A.Print(string.format("shopping list \"%s\" %s in Auctionator with %d items%s", name, verb:lower(), n, extra))
      self:SetInfo(S.Color(string.format("%s the Auctionator shopping list \"%s\" with %d items%s.", verb, name, n, extra), "green"))
    else
      A.Print("could not create the shopping list: " .. tostring(err))
      self:SetInfo(S.Color("Could not create the shopping list: " .. tostring(err), "red"))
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
          h.trust and A.Trust.LEVELS[h.trust.level].label or "", h.trust and h.trust.score or "" }
      end
      return Q.CSV({ "Item", "Unit price", "% of value", "Qty", "Profit per unit", "Profit total", "Trust", "Trust score" }, lines)
    end
    if mode() == "plan" then
      self.planView:Refresh()
      for _, a in ipairs(self.planView.rows) do
        if not a.divider then
          local why = a.why:gsub("|TInterface\\MoneyFrame\\UI%-(%a)%a*Icon[^|]*|t", function(u) return u:lower() end)
          lines[#lines + 1] = { a.step or "", P.KINDS[a.kind].label, a.itemName, a.qty, a.gold, math.floor(a.profit + 0.5),
            a.cost > 0 and string.format("%.0f", a.profit / a.cost * 100) or "", string.format("%.0f", a.chance * 100), a.confidence,
            a.blocked and P.BLOCKED[a.blocked] or "", why }
        end
      end
      return Q.CSV({ "Step", "Action", "Item", "Qty", "Cost", "Profit", "Return %", "Sells %", "Confidence", "Left out", "Why" }, lines)
    end
    if mode() == "de" then return de:Export() end
    if mode() == "vendor" then return vd:Export() end
    if mode() == "crates" then return cr:Export() end
    if mode() == "crafts" then
      for _, c in ipairs(self:CraftRows()) do
        lines[#lines + 1] = { c.itemName, c.cost, c.sell, c.profit, c.margin and string.format("%.1f", c.margin * 100) or "",
          c.canCraft, c.saleRate and string.format("%.1f", c.saleRate * 100) or "", c.perDay and string.format("%.2f", c.perDay) or "" }
      end
      return Q.CSV({ "Product", "Materials", "Sells for (after cut)", "Profit", "Margin %", "Can make", "Sale rate %", "Per day" }, lines)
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
  local ok, why = engine()
  if not ok then A.Print(tostring(why)) end
end
-- Ledger mode hides Goldmaking and the Sniper module off removes the tool, so its keys do nothing there. Bindings.xml
-- cannot drop a binding, so the keys stay bound and are silent.
function AHLedger_SnipeScan() if A.Mode.Pro() and A.Modules.On("sniper") then keyPress("ScanClick", function() return A.Sniper.ScanPress() end) end end
function AHLedger_SnipeBuy() if A.Mode.Pro() and A.Modules.On("sniper") then keyPress("BuyNext", function() return A.Sniper.BuyPress() end) end end
