-- Goldmaking page (UI.CreateSniperPage), seven tools in this order: Home, Sniper, Restock, Crafts, Disenchant,
-- Vendor, Bags. The workspace's top row (UI/LedgerView.lua) picks the tool; page.mode is the view's pick and
-- settings.goldTab the last one chosen.
--   * Sniper (the default tab): the snipe list editor plus the listings scan (Ledger/Sniper.lua). One click on the
--     Scan button searches one item at the Auction House; listings priced at or below the threshold
--     (a share of market value, or a fixed maximum) appear in the results table with a Buy button
--     (a second press confirms the quoted price, after the listing was searched again). Results are
--     ranked by profit x sell chance within a budget (Ledger/SellChance.lua). The Scan and Buy next key
--     bindings and the mouse wheel over the results (up buys or confirms the top listing, down skips it)
--     do the same as the buttons. Nothing runs on a timer: every search and every purchase starts from
--     a click, key press or wheel tick, one purchase each. Each hit carries a trust score (Ledger/Trust.lua,
--     reasons on hover); low-trust hits are hidden and kept off the buy list unless "Show risky" is on
--     (settings.sniperShowRisky). Below the scan panel, the deals you bought through the Sniper and how
--     they resold, per trust level of the hit (Ledger/Outcomes.lua calibration; top items on hover);
--   * Restock: items you sell well that are short of the stock level and priced at or below a
--     share of their market value (Ledger/Restock.lua), as an Auctionator shopping list;
--   * Crafts: cached recipes by profit (Ledger/Crafting.lua) and a shopping list of the missing
--     materials. Temporary here: it moves to the profession window later;
--   * Home (the plan tool, key "plan"): the Ledger's money tiles (Today, This week, Net, On the AH) above the Daily
--     plan (Ledger/Plan.lua), your next actions ranked by expected net per minute within the gold, bag slots and
--     minutes you have; recent activity fills the inspector until an action is selected. Read-only: a row click goes
--     to the Sniper hit, the AH panel's Bags tab, the craft row or the item's Market page.
--   * Disenchant: gear by profit if disenchanted (Ledger/DEDeals.lua, UI/DEDealsList.lua); a row click
--     searches the item (AH open, as a one-item Snipe scan) or puts it on a shopping list (AH closed).
--   * Vendor: items under the vendor price and armor or weapons up to a margin over it (Ledger/VendorDeals.lua,
--     UI/VendorDealsList.lua); a row click searches or lists it, the button lists every under-vendor row.
--     A second section, Craft for vendor (VendorDeals.CraftCompute): recipes that pay off at a vendor, a
--     row click lists that recipe's materials with their break-even prices, the button the top recipes'.
--   * Bags: the bag sell advisor's list (UI/BagsList.lua, shared with the Auction House panel's Bags tab).
-- Prices are compared with the market value (Market.FairPrice / ComputeValue), never with your own averages.
local A = AHLedger
local UI = A.UI
local S = UI.Skin
local C = S.C
local Q, U, R, M = A.Query, A.Util, A.Restock, A.Market
local H = setmetatable({}, { __index = function(_, k) return A.History[k] end })

local BAR_H = 30
local INFO_MIN = 320 -- least width for the help text beside the buttons; narrower, it goes below them
-- The sub-tabs, in order: key, label. "snipe" is the Sniper tab (saved as goldTab "sniper"). The workspace's trading row
-- (UI/LedgerView.lua) draws one button per entry; this page has no selector of its own.
local MODES = { { "plan", "Home" }, { "snipe", "Sniper" }, { "restock", "Restock" }, { "crafts", "Crafts" }, { "de", "Disenchant" },
  { "vendor", "Vendor" }, { "bags", "Bags" } }
UI.GOLD_MODES = MODES
local EDITOR_H = 158
local SCAN_H = 52
local CALIB_H = 20
local PCT_CHOICES = { 0.5, 0.55, 0.6, 0.65, 0.7, 0.75, 0.8, 0.85, 0.9, 0.95 }
UI.SNIPER_PCT_CHOICES = PCT_CHOICES

local function trim(t) return ((t or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

-- The sub-mode a Goldmaking page shows: the page's own pick (page.mode, set by its view), else the saved
-- settings.goldTab ("sniper" is the Snipe mode; the others keep their names). Without a page, the saved one.
function UI.GoldMode(page)
  local m = page and page.mode or UI.Settings().goldTab
  return (m == "restock" or m == "crafts" or m == "plan" or m == "de" or m == "vendor" or m == "bags") and m or "snipe"
end

function UI.CreateSniperPage(parent, ctx)
  local page = { rows = {} }
  local Sn = A.Sniper
  local f = CreateFrame("Frame", nil, parent)
  page.frame = f

  -- Toolbar: one line saying what the tool is (the (?) beside it holds the full text) and, on the right, Create shopping
  -- list (Restock, Crafts, Vendor). The trading destinations are the workspace's top row, not repeated here. Sizes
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
    GameTooltip:SetText("About this tab")
    GameTooltip:AddLine(page.infoFull, 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
  end)
  help:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  page.helpButton = help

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
    info:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, top)
    info:SetPoint("TOPRIGHT", help, "TOPLEFT", -6, 0)
    info:SetHeight(ih)
    if math.abs((bar:GetHeight() or 0) - h) > 0.5 then bar:SetHeight(h) end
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
    info:SetText(short or oneLine(text))
    help:SetShown(text ~= "" and (short ~= nil or oneLine(text) ~= text or info:GetStringWidth() > (info:GetWidth() or 0)))
    self:ArrangeBar()
  end
  bar:SetScript("OnSizeChanged", function() page:ArrangeBar() end)
  S.OnRelayout(function() page:ArrangeBar() end)
  page:ArrangeBar()

  local function money(v) return v and v > 0 and U.CoinsShort(v) or S.Color("-", "dim") end
  local function perDay(r)
    return r.perDay and string.format(r.perDay < 10 and "%.1f" or "%.0f", r.perDay) or S.Color("-", "dim")
  end
  local function dim(v) return v and v > 0 and tostring(v) or S.Color("-", "dim") end
  local function openMarket(d) ctx.Go("market", d.itemID and tostring(d.itemID) or ("n:" .. d.itemName)) end

  local cols = {
    { key = "itemName", title = "Item", weight = 30, firstAsc = true, kind = "item" },
    { key = "value", title = "Market value", width = 92, align = "RIGHT",
      text = function(r) return S.InexactText(money(r.value), r.inexact) end },
    { key = "current", title = "Current price", width = 84, align = "RIGHT", text = function(r) return money(r.current) end },
    { key = "vsValue", title = "vs value", width = 60, align = "RIGHT",
      text = function(r) return S.Color(string.format("%+.0f%%", (r.current / r.value - 1) * 100), "green") end },
    { key = "target", title = "Target buy", width = 84, align = "RIGHT",
      text = function(r) return S.Color(U.CoinsShort(r.target), "gold") end },
    { key = "profit", title = "Profit / unit", width = 84, align = "RIGHT", text = function(r) return S.Signed(r.profit) end },
    { key = "held", title = "Held", width = 50, align = "RIGHT", text = function(r) return r.held and tostring(r.held) or S.Color("-", "dim") end },
    { key = "listed", title = "Listed", width = 50, align = "RIGHT", text = function(r) return dim(r.listed) end },
    { key = "need", title = "Need", width = 50, align = "RIGHT",
      text = function(r) return r.need and S.Color(tostring(r.need), "gold") or S.Color("-", "dim") end },
    { key = "saleRate", title = "Sale rate", width = 100, kind = "bar", value = function(r) return r.saleRate end },
    { key = "perDay", title = "/day", width = 46, align = "RIGHT", text = perDay },
  }
  local list = UI.CreateList(f, cols, { rowH = S.Compact("rowH"), sortKey = "profit", sortAsc = false, onSort = function() page:Refresh() end,
    onClick = openMarket, onItemOpen = openMarket,
    onTooltip = function(d, tip)
      tip:AddLine(" ")
      tip:AddLine(string.format("Market value %s. After the AH cut you get %s per unit; the list buys at up to %s (%.0f%% of value).",
        U.Coins(d.value, true), U.Coins(d.afterCut, true), U.Coins(d.target, true), d.below * 100), 0.8, 0.8, 0.8, true)
      if d.inexact then tip:AddLine(S.Color(S.INEXACT_REASON, "orange"), 1, 1, 1, true) end
    end,
    emptyText = "Nothing below market value right now: items need a 50% sale rate, 3 or more sold in this range and a price history" })
  list.frame:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -S.Compact("gap"))
  list.frame:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  page.list = list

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
  local clist = UI.CreateList(f, ccols, { rowH = S.Compact("rowH"), sortKey = "profit", sortAsc = false, onSort = function() page:Refresh() end,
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
  -- Bags: the list the Auction House panel's Bags tab shows too (UI/BagsList.lua)
  local bags = UI.CreateBagsList(f, { rowH = function() return S.RowH(20, S.Fonts.small) end })
  bags.frame:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -S.Compact("gap"))
  bags.frame:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  bags.frame:Hide()
  page.bags = bags
  -- A craft row opens its cost/profit detail over the list (UI/CraftDetail.lua); page.craftRecipe is the open one.
  local cdetail = UI.CreateCraftDetail(f, bar, function() page:CloseCraft() end, function(id) ctx.Go("market", tostring(id)) end)
  page.craftDetail = cdetail
  local de = UI.CreateDEDealsList(f, bar, function() page:SetMode("snipe") end)
  de.onMessage = function(text, short) page:SetInfo(text, short) end
  page.de = de
  local vd = UI.CreateVendorDealsList(f, bar, function() page:SetMode("snipe") end)
  vd.onMessage = function(text, short) page:SetInfo(text, short) end
  vd.onSection = function() page:Refresh() end
  page.vd = vd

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
    fs._t, fs._c = text, color
    fs:SetText(text and S.Color(text, color or "muted") or "")
  end

  -- Add row: item box (name, id or shift-clicked link), Add, and the two seeds.
  local addBar = CreateFrame("Frame", nil, sn)
  addBar:SetPoint("TOPLEFT", sn, "TOPLEFT", 0, 0)
  addBar:SetPoint("TOPRIGHT", sn, "TOPRIGHT", 0, 0)
  addBar:SetHeight(26)
  local pickedID, settingText -- item id behind a shift-clicked link, valid while the box still shows its name
  local itemBox = S.SearchBox(addBar, "Item name, id or shift-click an item", function()
    if not settingText then pickedID = nil end
  end)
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
    local found = M.Search(text, ours, H.Keys(), function(it) return M.DisplayName(it, M.NameOf) end, 30)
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

  function page:AddItem()
    local id, why = resolve(itemBox:GetText())
    if not id then say(addMsg, why, "orange"); return end
    if inList(id) then say(addMsg, nameOf(id) .. " is already on the list.", "orange"); return end
    local ok, err = Sn.Add(id)
    if not ok then say(addMsg, "Could not add: " .. tostring(err), "red"); return end
    M.RequestName(id)
    settingText, pickedID = true, nil
    itemBox:SetText("")
    settingText = false
    say(addMsg, "Added " .. nameOf(id) .. ".", "green")
    self:RefreshSnipe()
  end

  local function addMany(ids, what)
    local n = 0
    for _, id in ipairs(ids) do
      if not inList(id) and Sn.Add(id) then n = n + 1; M.RequestName(id) end
    end
    if #ids == 0 then say(addMsg, "Nothing " .. what .. ".", "orange")
    else say(addMsg, string.format("Added %d new %s (%d already on the list).", n, n == 1 and "item" or "items", #ids - n), n > 0 and "green" or "muted") end
    page:RefreshSnipe()
  end

  local addBtn = S.FitWidth(S.Button(addBar, "Add", 50, 24, function() page:AddItem() end), 50)
  addBtn:SetPoint("LEFT", itemBox, "RIGHT", 6, 0)
  itemBox.edit:HookScript("OnEnterPressed", function() page:AddItem() end)
  local wlBtn = S.FitWidth(S.Button(addBar, "Add watchlist", 100, 24, function()
    addMany(Sn.FromWatchlist(), "pinned on the Market page")
  end), 100)
  wlBtn:SetPoint("LEFT", addBtn, "RIGHT", 6, 0)
  local rsBtn = S.FitWidth(S.Button(addBar, "Add restock items", 130, 24, function()
    local ids = {}
    for _, e in ipairs(Sn.RestockCandidates()) do ids[#ids + 1] = e.itemID end
    addMany(ids, "to restock: no item you sell often is missing from your stock")
  end), 130)
  rsBtn:SetPoint("LEFT", wlBtn, "RIGHT", 6, 0)
  addMsg:SetPoint("LEFT", rsBtn, "RIGHT", 12, 0)
  addMsg:SetPoint("RIGHT", addBar, "RIGHT", 0, 0)
  page.addButton, page.watchlistButton, page.restockButton = addBtn, wlBtn, rsBtn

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
      if not ok then say(addMsg, "Max price not set: " .. tostring(err), "red") end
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
  local elist = UI.CreateList(sn, ecols, { sortKey = "itemName", sortAsc = true, rowH = S.Compact("rowH"),
    onSort = function() page:RefreshSnipe() end,
    onClick = function(d) ctx.Go("market", tostring(d.itemID)) end,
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
    emptyText = "Your snipe list is empty. Type an item name or shift-click an item into the box above, or add your watchlist or restock items." })
  elist.frame:SetPoint("TOPLEFT", addBar, "BOTTOMLEFT", 0, -6)
  elist.frame:SetPoint("TOPRIGHT", addBar, "BOTTOMRIGHT", 0, -6)
  elist.frame:SetHeight(EDITOR_H)
  page.elist = elist

  -- Scan panel: the big Scan button, progress and messages.
  local scan = S.Panel(sn)
  scan:SetPoint("TOPLEFT", elist.frame, "BOTTOMLEFT", 0, -8)
  scan:SetPoint("TOPRIGHT", elist.frame, "BOTTOMRIGHT", 0, -8)
  scan:SetHeight(SCAN_H)
  page.scan = scan
  local scanBtn = S.FitWidth(S.ActionButton(scan, "Scan", 190, 32, function() page:ScanClick() end), 190)
  scanBtn:SetPoint("LEFT", scan, "LEFT", 10, 0)
  page.scanButton = scanBtn
  local riskyBtn = S.FitWidth(S.Button(scan, "Show risky", 96, 24, function()
    local s = UI.Settings()
    s.sniperShowRisky = not A.Trust.ShowRisky(s) or nil
    page:RefreshScan()
  end), 96)
  riskyBtn:SetPoint("RIGHT", scan, "RIGHT", -10, 0)
  page.riskyButton = riskyBtn
  -- one line each above and below the button's middle, truncated at the Show risky button
  local scanSummary = S.Text(scan, S.FONT_SMALL, "LEFT", C.muted)
  scanSummary:SetPoint("BOTTOMLEFT", scanBtn, "RIGHT", 14, 2)
  scanSummary:SetPoint("BOTTOMRIGHT", riskyBtn, "LEFT", -12, 2)
  page.scanSummary = scanSummary
  local scanMsg = S.Text(scan, S.FONT_SMALL, "LEFT", C.muted)
  scanMsg:SetPoint("TOPLEFT", scanBtn, "RIGHT", 14, -2)
  scanMsg:SetPoint("TOPRIGHT", riskyBtn, "LEFT", -12, -2)
  page.scanMsg = scanMsg

  -- Calibration: what happened to the Sniper deals you bought, per trust level of the hit. Shows whether
  -- the trust score works; hovering a level lists its top items.
  local DOT = " \194\183 "
  local calib = CreateFrame("Frame", nil, sn)
  calib:SetPoint("TOPLEFT", scan, "BOTTOMLEFT", 0, -4)
  calib:SetPoint("TOPRIGHT", scan, "BOTTOMRIGHT", 0, -4)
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
    if p.status == "confirm" then return string.format("Confirm %d\195\151 @ %s", p.qty, U.CoinsShort(p.unitPrice)) end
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

  -- Wheel over the results: up = Buy next, down = skip the top listing (or drop an armed purchase).
  function page:Wheel(delta)
    if UI.Settings().sniperWheel == false then return end
    if not Sn.Ready() then return end
    if delta > 0 then return self:BuyNext() end
    local ok, why = Sn.WheelPress(delta)
    if ok then say(scanMsg, "Skipped the top listing.", "muted")
    else say(scanMsg, tostring(why), "orange") end
    self:RefreshScan()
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
      label = buyLabel, enabled = buyEnabled, click = function(h) page:BuyClick(h) end },
    { key = "cancel", title = "", width = 66, nosort = true, kind = "button",
      label = function(h) return pendingFor(h) and "Cancel" or nil end,
      click = function()
        Sn.CancelPurchase(); buying = nil
        say(scanMsg, "Purchase cancelled.", "muted")
        page:RefreshScan()
      end },
  }
  local rlist = UI.CreateList(sn, rcols, { sortKey = "rank", sortAsc = true, rowH = S.Compact("rowH"),
    isSelected = function(h) return page.focus ~= nil and page.focus(h) == true end,
    onSort = function() page:RefreshScan() end,
    onClick = function(h) ctx.Go("market", tostring(h.itemID)) end,
    onItemOpen = function(h) ctx.Go("market", tostring(h.itemID)) end,
    onTooltip = function(h, tip)
      tip:AddLine(" ")
      tip:AddLine(string.format("Market value %s, you pay %s per unit (%.0f%%). After the %.0f%% AH cut: %s per unit, %s for %d.",
        U.Coins(h.value, true), U.Coins(h.unitPrice, true), h.pctOfValue * 100, (h.cut or A.Sniper.Cut()) * 100,
        U.Coins(h.value - math.floor(h.value * (h.cut or A.Sniper.Cut())), true), U.Coins(h.estProfit, true), h.qty), 0.8, 0.8, 0.8, true)
      if h.inexact then tip:AddLine(S.Color(S.INEXACT_REASON, "orange"), 1, 1, 1, true) end
      if h.chance then
        tip:AddLine(string.format("Chance to sell within %d h: %.0f%% (%s: %s). Rank = profit per unit x chance = %s.",
          A.SellChance.TARGET_HOURS, h.chance * 100, h.confidence, h.confText or "", U.Coins(math.floor(h.score or 0), true)), 0.8, 0.8, 0.8, true)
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
      if not h.inBudget then tip:AddLine("Outside the budget or no profit after the cut: not on the buy list.", 0.8, 0.6, 0.3, true) end
      tip:AddLine(h.commodity and "Commodity: Buy quotes the price, a second press confirms it."
        or "Single auction: Buy searches it again, a second press pays the buyout.", 0.6, 0.6, 0.6, true)
    end,
    emptyText = "" })
  rlist.frame:SetPoint("TOPLEFT", calib, "BOTTOMLEFT", 0, -2)
  rlist.frame:SetPoint("BOTTOMRIGHT", sn, "BOTTOMRIGHT", 0, 0)
  page.rlist = rlist

  -- Snipe mode fits its height and width: the item box gives up width (down to 140 px) so the add message
  -- keeps 160 px, the scan panel grows for two lines of a bigger text, and the editor gives up rows (down to
  -- two) so the results keep their header and three rows.
  function page:ArrangeSnipe()
    local W, Hgt = sn:GetWidth() or 0, sn:GetHeight() or 0
    if W <= 0 or Hgt <= 0 then return end
    local btns = addBtn:GetWidth() + wlBtn:GetWidth() + rsBtn:GetWidth() + 18
    itemBox:SetWidth(math.max(140, math.min(270, W - btns - 12 - 160)))
    local _, size = S.Fonts.small:GetFont()
    local scanH = math.max(SCAN_H, 2 * math.ceil((size or 10) * 1.25) + 20)
    scan:SetHeight(scanH)
    local others = 26 + 6 + 8 + scanH + 4 + CALIB_H + 2
    local resultsMin = rlist.headerH + 3 * rlist.rowH + 8
    local editorMin = elist.headerH + 2 * elist.rowH + 8
    elist.frame:SetHeight(math.max(editorMin, math.min(EDITOR_H, Hgt - others - resultsMin)))
  end
  sn:SetScript("OnSizeChanged", function() page:ArrangeSnipe() end)
  S.OnRelayout(function() page:ArrangeSnipe() end)

  -- Wheel over the results: with wheel buying on (settings.sniperWheel, default on) a tick is one
  -- purchase action and does not scroll; with it off the list scrolls as usual. Never both.
  for _, w in ipairs({ rlist.frame, rlist.scrollBox }) do
    if w then
      local scroll = w.GetScript and w:GetScript("OnMouseWheel")
      w:EnableMouseWheel(true)
      w:SetScript("OnMouseWheel", function(self, delta)
        if UI.Settings().sniperWheel ~= false then page:Wheel(delta)
        elseif scroll then scroll(self, delta) end
      end)
    end
  end

  function page:ScanState()
    local st = Sn.Status()
    local n = #Sn.List()
    if not st.open then return "Open the Auction House", false end
    if n == 0 then return "Scan", false end
    if st.running then
      if st.throttled then return "Throttled", true end
      if st.awaiting then return "Waiting...", true end
      return string.format("Scan %d/%d", st.index, st.total), true
    end
    if st.done then return "Done \226\128\148 rescan", true end
    return "Scan", true
  end

  -- One click = one Step (the scan starts on the first click). Called from the button's click only.
  function page:ScanClick()
    if not Sn.Status().running then buying = nil end
    local ok, why = Sn.ScanPress()
    if ok then say(scanMsg, nil)
    elseif why == "done" then say(scanMsg, "Scan finished.", "muted")
    elseif why == "throttled" then say(scanMsg, "The Auction House is busy, click again in a moment.", "orange")
    elseif why == "waiting for results" then say(scanMsg, "Still waiting for the last search, click again in a moment.", "orange")
    elseif why == "nothing to scan" then say(scanMsg, "Add items to the snipe list first.", "orange")
    else say(scanMsg, tostring(why), "red") end
    self:RefreshScan()
  end

  function page:RefreshScan()
    if not A.DB.ready then return end
    local label, enabled = self:ScanState()
    scanBtn:SetLabel(label)
    scanBtn:SetEnabled(enabled)
    local st = Sn.Status()
    if not Sn.Pending() then buying = nil end
    local list2 = Sn.BuyList()
    local hits, hidden = list2.rows, list2.hidden or 0
    local showRisky = A.Trust.ShowRisky(UI.Settings())
    riskyBtn:SetSelected(showRisky)
    riskyBtn:SetLabel(showRisky and "Hide risky" or "Show risky")
    for _, h in ipairs(hits) do h.itemName = nameOf(h.itemID) end
    Q.Sort(hits, rlist.sortKey, rlist.sortAsc)
    self.hits, self.hiddenRisky = hits, hidden
    rlist:SetRows(hits)
    if st.total > 0 then
      scanSummary:SetText(string.format("%d of %d items searched, %d %s%s%s%s", st.scanned + st.failed, st.total, #hits,
        #hits == 1 and "listing" or "listings",
        hidden > 0 and (", " .. hidden .. " low trust hidden") or "",
        st.skipped > 0 and (", " .. st.skipped .. " skipped (no market value)") or "",
        (st.stale > 0 and (", " .. st.stale .. " skipped (price older than " .. Sn.MaxAgeDays() .. " d)") or "")
          .. (st.failed > 0 and (", " .. st.failed .. " failed") or ""))
        .. (list2.picked > 0 and string.format(". Buy list: %d within budget, cost %s, expected profit %s.", list2.picked,
          U.CoinsShort(list2.spent), U.CoinsShort(math.floor(list2.expected))) or ""))
    else
      scanSummary:SetText("Each click searches one item on the list. Hits show below.")
    end
    local empty
    if not st.open then empty = "Open the Auction House to scan. The snipe list can be edited anywhere."
    elseif #Sn.List() == 0 then empty = "Add items to the snipe list first."
    elseif st.total == 0 then empty = "Click Scan: each click searches one item from the list."
    elseif st.done then
      empty = hidden > 0 and (hidden .. " low-trust " .. (hidden == 1 and "listing" or "listings") .. " hidden. Click Show risky to see them.")
        or "No listings at or below your thresholds. Click Scan to search again."
    else empty = "No listings below your thresholds yet. Keep clicking Scan." end
    rlist:SetEmptyText(empty)
    rlist.empty:SetShown(#hits == 0)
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

  function page:RefreshSnipe()
    if not A.DB.ready then return end
    local rows = self:EditorRows()
    self.entries = rows
    elist:SetRows(rows)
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
    elseif kind == "rejected" then
      local r = Sn.LastReject()
      say(scanMsg, string.format("Not bought: %s %s. Scan again to refresh the listings.", nameOf(r and r.itemID or 0), r and r.reason or "changed"), "orange")
    elseif kind == "bought" then
      hadPending = false
      say(scanMsg, "Bought. Scan again to refresh the listings.", "green")
    elseif kind == "closed" then
      say(scanMsg, "The Auction House closed: scan stopped.", "orange")
    elseif kind == "done" then
      say(scanMsg, string.format("Scan finished: %d %s.", #Sn.Hits(), #Sn.Hits() == 1 and "listing" or "listings"), "muted")
    end
    if f:IsShown() then page:RefreshScan() end
  end)
  A.Events.Register("GET_ITEM_INFO_RECEIVED", function() if f:IsShown() and M.waiting then M.waiting = false; page:RefreshSnipe() end end)
  A.Events.Register("ITEM_DATA_LOAD_RESULT", function() if f:IsShown() and M.waiting then M.waiting = false; page:RefreshSnipe() end end)

  -- ## Plan mode, shown as Home (AHL-81, AHL-100, AHL-101) --------------------------
  -- Four money tiles (the Ledger page's) over a three-pane dashboard: a rail on the left (gold kept in reserve and minutes to spend, saved to
  -- settings.planReserve / planMinutes, and what the plan may spend), the ranked actions in the middle (picked ones
  -- numbered in the order to do them, the rest dimmed) and an inspector on the right (the selected action, or
  -- recent activity until one is selected); the totals run along the bottom. A row click only selects (a second click
  -- clears it); the inspector's button opens the tool.
  local P = A.Plan
  local function fh(key) return math.ceil(select(2, S.Fonts[key]:GetFont()) or 12) end
  local planLayout, planWide, placeInspector -- planLayout() sets planWide (three panes) or not (strip on top, inspector below)
  local pl = CreateFrame("Frame", nil, f)
  pl:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -S.Compact("gap"))
  pl:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  pl:Hide()
  page.plan = pl
  local rail = S.Panel(pl, { role = "side" })
  local resLabel = S.Label(rail, "Gold reserve")
  local reserveBox = S.SearchBox(rail, "0g")
  local minLabel = S.Label(rail, "Minutes")
  local minutesBox = S.SearchBox(rail, tostring(P.DEFAULT_MINUTES))
  local planNote = S.Text(rail, S.FONT_SMALL, "LEFT", C.muted)
  planNote:SetWordWrap(true)
  planNote:SetJustifyV("TOP")
  page.reserveBox, page.minutesBox, page.planNote = reserveBox, minutesBox, planNote
  local insp = S.Panel(pl, { role = "side" })
  local inTitle = S.Text(insp, S.FONT_NORMAL, "LEFT", C.head)
  local inBody = S.Text(insp, S.FONT_SMALL, "LEFT", C.text)
  inBody:SetWordWrap(true)
  inBody:SetJustifyV("TOP")
  local goBtn = S.FitWidth(S.Button(insp, "Open tool", 96, nil, function() page:PlanGo(page.planAction) end), 96)
  page.planRail, page.planInspector, page.planGo, page.planTitle, page.planBody = rail, insp, goBtn, inTitle, inBody

  -- Home: the Ledger page's money tiles (Today, This week, Net, On the AH) above the hint line (see placeHome).
  local REC_MAX = 9 -- recent activity rows the inspector can show
  local homeWeights = { 1, 1, 1, 1 }
  local homeRow, homeTiles = UI.KpiRow(f, homeWeights, 4)
  homeRow:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  homeRow:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
  homeRow:Hide()
  page.homeRow, page.homeTiles = homeRow, homeTiles
  local geo = { pad = 8, head = 16, footH = 0, rh = 15 } -- inspector measures, set by planLayout
  local homeTop = 0

  local function plainMoney(c) -- "12g 5s": text ParseMoney reads back
    local g, s, cc = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = g .. "g" end
    if s > 0 then parts[#parts + 1] = s .. "s" end
    if cc > 0 then parts[#parts + 1] = cc .. "c" end
    return table.concat(parts, " ")
  end
  local function onCommit(box, apply)
    local function commit()
      local text = trim(box:GetText())
      if text == box.shown then return end
      apply(text)
      page:Refresh()
    end
    box.edit:HookScript("OnEnterPressed", function(e) commit(); e:ClearFocus() end)
    box.edit:HookScript("OnEditFocusLost", commit)
  end
  onCommit(reserveBox, function(text)
    local v = A.Cost.ParseMoney(text)
    if text ~= "" and not v then A.Print("not an amount: " .. text) end
    UI.Settings().planReserve = v and v > 0 and v or nil
  end)
  onCommit(minutesBox, function(text)
    local v = tonumber(text)
    UI.Settings().planMinutes = v and v > 0 and v or nil
  end)

  local KINDS = P.KINDS
  local pcols = {
    { key = "rank", title = "#", width = 30, align = "RIGHT", firstAsc = true,
      text = function(a) return a.step and tostring(a.step) or S.Color("-", "dim") end },
    { key = "kindOrder", title = "Action", width = 86, firstAsc = true,
      text = function(a) return S.Color(KINDS[a.kind].label, a.step and KINDS[a.kind].color or "dim") end },
    { key = "itemName", title = "Item", weight = 1, firstAsc = true, kind = "item" },
    { key = "net", title = "Net", width = 78, align = "RIGHT", text = function(a) return S.Signed(math.floor(a.net + 0.5)) end },
    { key = "gold", title = "Gold", width = 70, align = "RIGHT", text = function(a) return money(a.gold) end },
    { key = "minutes", title = "Min", width = 44, align = "RIGHT",
      text = function(a) return string.format(a.minutes < 10 and "%.1f" or "%.0f", a.minutes) end },
  }
  -- Row click: the matching place to act (nothing is bought, posted or crafted from here).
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
    elseif t.kind == "bags" and not UI.AHPanelShowBags(t.itemID) then -- AH closed: the Bags tab here
      bags:Focus(t.itemID)
      self:SetMode("bags")
    elseif t.kind ~= "bags" and t.itemID then
      ctx.Go("market", tostring(t.itemID))
    end
  end
  local plist = UI.CreateList(pl, pcols, { rowH = S.Compact("rowH"), minFlex = 40, sortKey = "rank", sortAsc = true, onSort = function() page:Refresh() end,
    isSelected = function(a) return page.planSel ~= nil and a.key == page.planSel end,
    onClick = function(a)
      page.planSel = page.planSel ~= a.key and a.key or nil -- selecting only inspects; the inspector's button opens the tool
      page.plist:RefreshSelection()
      page:RefreshInspector(page.planSel and a or nil)
    end,
    onTooltip = function(a, tip)
      tip:AddLine(" ")
      tip:AddLine(string.format("%s: %s expected, %s per minute, %s confidence.", KINDS[a.kind].label,
        U.CoinsShort(math.floor(a.net + 0.5)), U.CoinsShort(math.floor(a.perMin + 0.5)), a.confidence), 0.8, 0.8, 0.8, true)
      tip:AddLine(a.why, 0.8, 0.8, 0.8, true)
      if a.slots ~= 0 then
        tip:AddLine(a.slots < 0 and string.format("Frees %d bag %s.", -a.slots, a.slots == -1 and "slot" or "slots")
          or string.format("Needs %d free bag %s.", a.slots, a.slots == 1 and "slot" or "slots"), 0.6, 0.6, 0.6, true)
      end
      if a.blocked then tip:AddLine("Not in the plan: " .. P.BLOCKED[a.blocked] .. ".", 0.8, 0.6, 0.3, true) end
    end,
    emptyText = "Nothing to do right now: no bag items to sell, Sniper hits, restock items, profitable crafts or expiring mail" })
  page.plist = plist
  local planTotals = S.Text(pl, S.FONT_SMALL, "LEFT", C.text)
  planTotals:SetWordWrap(true)
  planTotals:SetJustifyV("TOP")
  page.planTotals = planTotals

  -- Inspector: the selected action (page.planAction), what it is worth, why, and the explicit button that opens
  -- the matching tool (PlanGo). Nothing selected: the newest activity as far as it fits, "All activity >" and a hint
  -- (the button hidden); a click on the selected row clears the selection.
  local TOOL = { hit = "Open in Sniper", craft = "Open in Crafts", bags = "Open in Bags" }

  -- Recent activity rows (time, kind and item, signed amount): buttons that open the Activity page.
  local recLink = CreateFrame("Button", nil, insp)
  recLink.fs = S.ButtonText(recLink, S.Fonts.label, "All activity >")
  recLink:SetScript("OnClick", function() ctx.Go("activity") end)
  recLink:SetScript("OnEnter", function(self) self.fs:SetTextColor(1, 1, 1) end)
  recLink:SetScript("OnLeave", function(self) self.fs:SetTextColor(C.gold[1], C.gold[2], C.gold[3]) end)
  local recRows = {}
  local function recRow(i)
    if recRows[i] then return recRows[i] end
    local r = CreateFrame("Button", nil, insp)
    r:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
    S.SetColor(r:GetHighlightTexture(), C.hi)
    r.ago = S.Text(r, S.FONT_SMALL, "LEFT", C.muted)
    r.ago:SetPoint("LEFT", r, "LEFT", 2, 0)
    r.amount = S.Text(r, S.FONT_SMALL, "RIGHT")
    r.amount:SetPoint("RIGHT", r, "RIGHT", -2, 0)
    r.name = S.Text(r, S.FONT_SMALL)
    r.name:SetPoint("LEFT", r.ago, "RIGHT", 6, 0)
    r.name:SetPoint("RIGHT", r.amount, "LEFT", -6, 0)
    r:SetScript("OnClick", function() ctx.Go("activity") end)
    recRows[i] = r
    return r
  end
  local recEmpty = S.Text(insp, S.FONT_DISABLE, "LEFT")
  recEmpty:SetText("No activity recorded yet")
  local noteMeasure = S.Text(insp, S.FONT_SMALL)
  noteMeasure:SetWordWrap(true)
  noteMeasure:Hide()
  page.recentLink, page.recentRows, page.recentEmpty = recLink, recRows, recEmpty

  -- Put the inspector's parts in place: the selected action (title, lines, button) or recent activity (title with the
  -- link, as many rows as fit below it, the hint under them). geo comes from planLayout.
  function placeInspector(recent)
    local pad, head, rh = geo.pad, geo.head, geo.rh
    local wide = planWide
    for _, r in ipairs({ inTitle, inBody, goBtn, recLink, recEmpty }) do r:ClearAllPoints() end
    recLink.fs:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
    local lh = fh("label") + 4
    recLink:SetSize(recLink.fs:GetStringWidth() + 8, lh)
    local cy = -(pad + math.floor(head / 2)) -- the head row (title, link or button) shares this centre line
    inTitle:SetPoint("LEFT", insp, "TOPLEFT", pad, cy)
    if wide then
      goBtn:SetPoint("BOTTOMLEFT", insp, "BOTTOMLEFT", pad, pad)
      goBtn:SetPoint("BOTTOMRIGHT", insp, "BOTTOMRIGHT", -pad, pad)
      if recent then inTitle:SetPoint("RIGHT", recLink, "LEFT", -6, 0)
      else inTitle:SetPoint("RIGHT", insp, "TOPRIGHT", -pad, cy) end
    else
      goBtn:SetPoint("TOPRIGHT", insp, "TOPRIGHT", -pad, -pad)
      inTitle:SetPoint("RIGHT", recent and recLink or goBtn, "LEFT", -8, 0)
    end
    recLink:SetPoint("RIGHT", insp, "TOPRIGHT", -pad, cy)
    goBtn:SetShown(not recent)
    recLink:SetShown(recent)
    local shown = 0
    if not recent then
      if wide then
        inBody:SetPoint("TOPLEFT", inTitle, "BOTTOMLEFT", 0, -8)
        inBody:SetPoint("BOTTOMRIGHT", insp, "BOTTOMRIGHT", -pad, pad + S.theme.btnH + 6)
      else
        inBody:SetPoint("TOPLEFT", insp, "TOPLEFT", pad, -(pad + head + 4))
        inBody:SetPoint("BOTTOMRIGHT", insp, "BOTTOMRIGHT", -pad, pad)
      end
      recEmpty:Hide()
    else
      local events = page.homeEvents or {}
      local w = (wide and insp:GetWidth() or pl:GetWidth() or 0) - 2 * pad
      local high = (wide and ((pl:GetHeight() or 0) - geo.footH) or geo.inspH or 0)
      local top = pad + head + (wide and 8 or 4)
      noteMeasure:SetWidth(math.max(40, w))
      noteMeasure:SetText((inBody:GetText() or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
      local noteH = math.ceil(noteMeasure:GetStringHeight() or 0)
      local room = math.floor((high - top - pad - 6 - noteH) / rh)
      shown = math.max(0, math.min(#events, REC_MAX, room))
      local now, agoW = time(), 0
      for i = 1, shown do
        local r, e = recRow(i), events[i]
        local kind = S.KINDS[e.kind]
        r.ago:SetText(U.Ago(math.max(0, now - (e.t or now))))
        r.name:SetText((kind and S.Color(kind.label, kind.color) .. " " or "") .. S.ItemName(e.itemName, e.itemID, e.link))
        r.amount:SetText(e.amount and S.Signed(e.amount) or S.Color("-", "dim"))
        agoW = math.max(agoW, r.ago:GetStringWidth() or 0)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", insp, "TOPLEFT", pad - 2, -(top + (i - 1) * rh))
        r:SetPoint("TOPRIGHT", insp, "TOPRIGHT", -(pad - 2), -(top + (i - 1) * rh))
        r:SetHeight(rh)
        r:Show()
      end
      for i = 1, shown do recRows[i].ago:SetWidth(math.ceil(agoW) + 2) end
      local used = shown
      local empty = #events == 0 and room >= 1
      recEmpty:SetShown(empty)
      if empty then
        recEmpty:SetPoint("TOPLEFT", insp, "TOPLEFT", pad, -top)
        recEmpty:SetPoint("RIGHT", insp, "RIGHT", -pad, 0)
        used = 1
      end
      inBody:SetPoint("TOPLEFT", insp, "TOPLEFT", pad, -(top + used * rh + 6))
      inBody:SetPoint("BOTTOMRIGHT", insp, "BOTTOMRIGHT", -pad, pad)
    end
    for i = shown + 1, #recRows do recRows[i]:Hide() end
  end

  function page:RefreshInspector(a)
    self.planAction = a
    if not a then
      inTitle:SetText("Recent activity")
      inBody:SetText(S.Color(#(self.rows or {}) == 0 and "Nothing in the plan to inspect." or "Select an action to see its details here.", "muted"))
      goBtn:SetLabel("Open tool")
      goBtn:SetEnabled(false)
      return placeInspector(true)
    end
    local k, t = KINDS[a.kind], a.target
    inTitle:SetText(S.Color(a.itemName, a.step and k.color or "dim"))
    local qty = a.qty and (" x" .. a.qty) or ""
    local net = string.format("Net %s (%s per min)", S.Signed(math.floor(a.net + 0.5)), U.CoinsShort(math.floor((a.perMin or 0) + 0.5)))
    local gold = a.gold and a.gold > 0 and U.CoinsShort(a.gold) or "none"
    local blocked = a.blocked and S.Color("Not in the plan: " .. P.BLOCKED[a.blocked] .. ". ", "orange") or ""
    local lines
    if planWide then
      lines = { S.Color(k.label .. qty .. (a.step and (" · step " .. a.step) or " · not in the plan"), a.step and "text" or "dim"), net,
        "Gold needed " .. gold .. (a.cash and a.cash > 0 and (", brings in " .. U.CoinsShort(a.cash)) or ""),
        string.format("Time %.1f min · bag slots %+d", a.minutes, a.slots or 0), "Confidence " .. tostring(a.confidence), "",
        blocked .. S.Color(a.why or "", "muted") }
    else
      lines = { S.Color(k.label .. qty, "text") .. " · " .. net .. " · gold " .. gold
        .. string.format(" · %.1f min · %s", a.minutes, tostring(a.confidence)), blocked .. S.Color(a.why or "", "muted") }
    end
    inBody:SetText(table.concat(lines, "\n"))
    goBtn:SetLabel(t and (TOOL[t.kind] or "Open in Market") or "No tool to open")
    goBtn:SetEnabled(t ~= nil and (t.kind == "hit" or t.kind == "craft" or t.kind == "bags" or t.itemID ~= nil))
    placeInspector(false)
  end

  -- Layout. Wide (>= PLAN_WIDE px): rail | list | inspector. Narrow: the rail is a strip on top and the inspector
  -- sits under the list with its button at the right. Everything is sized from the font heights, so it also holds
  -- at large text.
  local PLAN_WIDE = 700
  -- Home's money tiles sit above the hint line: dense, and value only while the window is narrow. The hint line (and the
  -- pane under it) moves down by the row's height; the other tools keep the bar at the top.
  local function placeHome(on)
    local w = f:GetWidth() or 0
    local style = (w > 0 and w < PLAN_WIDE) and "value" or "dense"
    for _, t in ipairs(homeTiles) do t:SetStyle(style) end
    local today = style == "value" and 1.8 or 1 -- the value-only row gives Today's silver and copper room
    if homeWeights[1] ~= today then
      homeWeights[1] = today
      homeRow:GetScript("OnSizeChanged")(homeRow)
    end
    local h = S.KpiHeight(style)
    homeRow:SetHeight(h)
    homeRow:SetShown(on)
    local top = on and (h + S.Compact("gap")) or 0
    if top ~= homeTop then
      homeTop = top
      bar:ClearAllPoints()
      bar:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -top)
      bar:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -top)
    end
  end
  -- The note under the inputs: its parts on lines (wide) or joined (narrow); the parts come from RefreshPlan.
  local function setPlanNote()
    if page.planNoteParts then planNote:SetText(table.concat(page.planNoteParts, planWide and "\n" or " · ")) end
  end
  -- Net and Gold are as wide as their widest value at the current text size; the Item column gives way first.
  local planMeasure = S.Text(pl, S.FONT)
  planMeasure:Hide()
  local planBaseW = { net = 78, gold = 70 }
  local function fitPlanColumns()
    local changed
    for _, c in ipairs(pcols) do
      local base = planBaseW[c.key]
      if base then
        local w = 0
        for _, a in ipairs(page.rows or {}) do
          planMeasure:SetText((c.text(a):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")))
          w = math.max(w, planMeasure:GetStringWidth() or 0)
        end
        planMeasure:SetText(c.title)
        w = math.max(base, math.ceil(w) + 10)
        if c.width ~= w then c.width, changed = w, true end
      end
    end
    if changed and page.rows then plist:SetRows(page.rows) end
  end
  function planLayout()
    local W = pl:GetWidth()
    if not W or W < 1 then W = f:GetWidth() or 0 end
    local gap, pad, bh = S.Compact("gap"), 8, S.theme.btnH
    local sf, nf, lf = fh("small"), fh("normal"), fh("label")
    local footH = 2 * sf + 4
    planWide = W >= PLAN_WIDE
    geo.pad, geo.rh = pad, sf + 4
    placeHome(true)
    fitPlanColumns()
    planTotals:ClearAllPoints()
    planTotals:SetPoint("BOTTOMLEFT", pl, "BOTTOMLEFT", 2, 0)
    planTotals:SetPoint("BOTTOMRIGHT", pl, "BOTTOMRIGHT", -2, 0)
    planTotals:SetHeight(2 * sf)
    for _, r in ipairs({ rail, insp, resLabel, reserveBox, minLabel, minutesBox, planNote, plist.frame }) do
      r:ClearAllPoints()
    end
    if planWide then
      local rw = math.max(150, math.min(190, math.floor(W * 0.2)))
      local iw = math.max(200, math.min(250, math.floor(W * 0.3)))
      local fw = rw - 2 * pad
      rail:SetPoint("TOPLEFT", pl, "TOPLEFT", 0, 0)
      rail:SetPoint("BOTTOMLEFT", pl, "BOTTOMLEFT", 0, footH)
      rail:SetWidth(rw)
      resLabel:SetPoint("TOPLEFT", rail, "TOPLEFT", pad, -pad)
      reserveBox:SetPoint("TOPLEFT", resLabel, "BOTTOMLEFT", 0, -3)
      reserveBox:SetWidth(fw)
      minLabel:SetPoint("TOPLEFT", reserveBox, "BOTTOMLEFT", 0, -8)
      minutesBox:SetPoint("TOPLEFT", minLabel, "BOTTOMLEFT", 0, -3)
      minutesBox:SetWidth(fw)
      planNote:SetPoint("TOPLEFT", minutesBox, "BOTTOMLEFT", 0, -10)
      planNote:SetPoint("BOTTOMRIGHT", rail, "BOTTOMRIGHT", -pad, pad)
      setPlanNote()
      insp:SetPoint("TOPRIGHT", pl, "TOPRIGHT", 0, 0)
      insp:SetPoint("BOTTOMRIGHT", pl, "BOTTOMRIGHT", 0, footH)
      insp:SetWidth(iw)
      geo.footH, geo.head, geo.inspH = footH, nf, nil
      plist.frame:SetPoint("TOPLEFT", pl, "TOPLEFT", rw + gap, 0)
      plist.frame:SetPoint("BOTTOMRIGHT", pl, "BOTTOMRIGHT", -(iw + gap), footH)
    else
      -- the note wraps at the strip's width; the strip is as tall as the wrapped note
      planNote:SetWidth(math.max(40, W - 2 * pad))
      setPlanNote()
      local noteH = planNote:GetText() and math.ceil(planNote:GetStringHeight() or 0) or 0
      noteH = math.max(noteH, 2 * sf)
      local stripH = 4 + bh + 2 + noteH + 4
      local head = math.max(nf, bh)
      -- the body holds three recent rows and the note (or the selected action's lines)
      local inspH = pad + head + 4 + 3 * (sf + 4) + 6 + math.ceil(sf * 1.2) + 1 + pad
      geo.footH, geo.head, geo.inspH = footH, head, inspH
      rail:SetPoint("TOPLEFT", pl, "TOPLEFT", 0, 0)
      rail:SetPoint("TOPRIGHT", pl, "TOPRIGHT", 0, 0)
      rail:SetHeight(stripH)
      resLabel:SetPoint("TOPLEFT", rail, "TOPLEFT", pad, -(4 + math.floor((bh - lf) / 2)))
      reserveBox:SetPoint("LEFT", resLabel, "RIGHT", 6, 0)
      reserveBox:SetWidth(90)
      minLabel:SetPoint("LEFT", reserveBox, "RIGHT", 12, 0)
      minutesBox:SetPoint("LEFT", minLabel, "RIGHT", 6, 0)
      minutesBox:SetWidth(54)
      planNote:SetPoint("TOPLEFT", rail, "TOPLEFT", pad, -(4 + bh + 2))
      planNote:SetHeight(noteH)
      insp:SetPoint("BOTTOMLEFT", pl, "BOTTOMLEFT", 0, footH)
      insp:SetPoint("BOTTOMRIGHT", pl, "BOTTOMRIGHT", 0, footH)
      insp:SetHeight(inspH)
      plist.frame:SetPoint("TOPLEFT", pl, "TOPLEFT", 0, -(stripH + gap))
      plist.frame:SetPoint("BOTTOMRIGHT", pl, "BOTTOMRIGHT", 0, footH + inspH + gap)
    end
  end
  pl:SetScript("OnSizeChanged", function() if pl:IsShown() then planLayout(); page:RefreshInspector(page.planAction) end end)
  S.OnRelayout(function() if pl:IsShown() then planLayout(); page:RefreshInspector(page.planAction) end end)

  -- Bag items of the last SellAdvisor pass, one entry per item.
  local function planBags()
    local R = A.SellAdvisor.state.result
    local out = {}
    for _, g in ipairs(R and R.groups or {}) do
      for _, it in ipairs(g.items) do
        out[#out + 1] = { itemID = it.itemID, link = it.link, count = it.count, slots = it.slots, verdict = it.verdict,
          name = M.NameOf(it.itemID) }
      end
    end
    return out
  end

  -- Every action (picked first, in plan order, then the rest); self.planResult = Plan.Refresh's result. The bag,
  -- restock and craft rows are rebuilt only after a new record, bag pass or filter change (Plan.Refresh's cache).
  function page:PlanRows()
    local db, now, s = A.DB.Get(), time(), UI.Settings()
    local okG, gold = pcall(GetMoney)
    gold = okG and type(gold) == "number" and gold or nil
    local last = A.SellAdvisor.state.result
    local res = P.Refresh(db, now, { char = U.Char(), range = UI.Range(), settings = s, gold = gold,
      bagsT = last and last.t, bags = planBags, restock = function() return self:Candidates() end,
      crafts = function() return self:CraftRows() end, buys = function(budget) return Sn.BuyList({ budget = budget }).rows end,
      key = table.concat({ tostring(UI.state.char), tostring(UI.state.house), tostring(UI.state.ah), tostring(UI.state.tag) }, "|"),
      nameOf = function(id) return M.NameOf(id) end })
    local inp = res.inputs
    local rows = {}
    for _, a in ipairs(res.steps) do rows[#rows + 1] = a end
    for _, a in ipairs(res.rest) do rows[#rows + 1] = a end
    for i, a in ipairs(rows) do
      a.rank, a.id, a.kindOrder = i, -i, KINDS[a.kind].order
      a.itemName = a.itemName or (a.itemID and (M.NameOf(a.itemID) or ("Item " .. a.itemID))) or "Mail"
      local t = a.target or {}
      a.key = table.concat({ a.kind, t.kind or "", tostring(t.itemID or a.itemID or a.itemName), tostring(t.auctionID or t.recipeID or "") }, "|")
    end
    self.planResult, self.planInputs, self.planGold = res, inp, gold
    return rows
  end

  function page:RefreshPlan()
    local SA, s = A.SellAdvisor, UI.Settings()
    local last = SA.state.result
    if not SA.state.running and (not last or (last.t or 0) < time() - 60) then SA.Scan() end
    local rows = Q.Sort(self:PlanRows(), plist.sortKey, plist.sortAsc)
    self.rows = rows
    plist:SetRows(rows)
    -- the selection follows the action (kind + target), not its position: it survives sorts and recomputes and
    -- is dropped when the action left the plan
    local sel
    for _, a in ipairs(rows) do if a.key == self.planSel then sel = a; break end end
    self.planSel = sel and sel.key or nil
    plist:RefreshSelection()
    local now, extra = time(), ctx.Extra()
    UI.SetMoneyTiles(homeTiles, A.DB.Get(), now, UI.Range(), UI.state.char, extra)
    self.homeEvents = Q.Activity(A.DB.Get(), "all", UI.state.char, now, extra, REC_MAX)
    planLayout()
    self:RefreshInspector(sel)
    local res, inp = self.planResult, self.planInputs
    reserveBox.shown = s.planReserve and plainMoney(P.Reserve(s)) or ""
    minutesBox.shown = s.planMinutes and tostring(P.Minutes(s)) or ""
    if not reserveBox.edit:HasFocus() then reserveBox:SetText(reserveBox.shown) end
    if not minutesBox.edit:HasFocus() then minutesBox:SetText(minutesBox.shown) end
    local ahm = inp.ahm
    self.planNoteParts = {
      inp.gold and string.format("Spend %s of your %s", U.CoinsShort(inp.gold), U.CoinsShort(self.planGold)) or "Gold unknown",
      inp.slots and (inp.slots .. " free bag slots") or "Bag space unknown",
      string.format("%.1f min per AH action (%s)", inp.mins.ah,
        ahm.measured and string.format("your AH time, %d actions", ahm.actions) or "default") }
    planLayout()
    local T, left = res.totals, #res.rest
    planTotals:SetText(#res.steps == 0 and S.Color("No action fits the gold, bag space and minutes you have.", "dim")
      or string.format("Plan: %d %s, expected %s, needs %s now%s, %.0f of %s min, bag slots %+d%s", #res.steps,
        #res.steps == 1 and "action" or "actions", S.Signed(math.floor(T.net + 0.5)), U.CoinsShort(T.gold),
        T.cash > 0 and (" (" .. U.CoinsShort(T.cash) .. " back)") or "", T.minutes, tostring(inp.minutes), T.slots,
        left > 0 and S.Color(string.format(" · %d left out", left), "dim") or ""))
    self:SetInfo("Where you stand today, then your next actions, best expected net per minute first, within the gold you can spend, your free bag slots and the minutes you give it. Suggestions only: every buy, post and craft stays yours to do. Click a row to inspect it (click it again to go back to recent activity); the button in the inspector opens its tool.",
      "Where you stand today, then your next actions, best net per minute first.")
  end
  A.SellAdvisor.Subscribe(function() if f:IsShown() and page.plan:IsShown() then page:RefreshPlan() end end)

  local function mode() return UI.GoldMode(page) end

  -- Choose the tool this page shows, without drawing it: the page's own pick (each view keeps its own) and the saved
  -- settings.goldTab, the last one chosen. nosave: a view landing on Home by itself keeps the saved one.
  function page:Pick(m, nosave)
    self.mode = m
    if not nosave then UI.Settings().goldTab = m == "snipe" and "sniper" or m end
    if m == "bags" then A.SellAdvisor.Scan() end
  end

  function page:SetMode(m)
    self:Pick(m)
    ctx.ToolChanged() -- the view's trading row, controls and title follow
    self:Refresh()
  end

  local function held(r)
    if not (r.itemID and C_Item and C_Item.GetItemCount) then return nil end
    local ok, n = pcall(C_Item.GetItemCount, r.itemID, true) -- bags and bank
    return ok and n or nil
  end

  local function currentOf(id) return id and H.HomePrice(id) or nil end

  function page:Candidates()
    local db, now = A.DB.Get(), time()
    local rows = Q.Items(db, UI.Range(), UI.state.char, now, ctx.Extra(), "net", false)
    local nameToID = {}
    for _, it in ipairs(select(2, M.OurItems(db, now))) do
      if it.itemID and it.name then nameToID[it.name] = it.itemID end
    end
    for _, r in ipairs(rows) do r.itemID = r.itemID or nameToID[r.itemName] end
    local cands = R.Candidates(rows, function(r) return M.FairPrice(r.itemID, now) end,
      function(r) return currentOf(r.itemID) end, { below = R.Below(UI.Settings()),
        exactOf = function(r) return H.IsExact(r.link or r.itemID) end })
    -- Units still listed on the AH count as stock: an item you just posted is not "out".
    local listed = Q.ListedQty(db, now, UI.state.char, ctx.Extra())
    local function listedOf(r) return (r.itemID and listed.byID[r.itemID]) or listed.byName[r.itemName] or 0 end
    cands = R.Short(cands, function(c) return (held(c) or 0) + listedOf(c) end, R.Level(UI.Settings()))
    for _, c in ipairs(cands) do c.listed = listedOf(c); c.held = math.max(0, c.held - c.listed) end
    return Q.Sort(cands, list.sortKey, list.sortAsc)
  end

  -- "worth 12g in 8 items" for everything we trade that is in bags or bank, at market value.
  function page:StockText()
    local db, now = A.DB.Get(), time()
    local items = select(2, M.OurItems(db, now))
    local S2 = R.StockValue(items, held, function(it) return M.FairPrice(it.itemID, now) end)
    if S2.items == 0 then return "none" end
    return string.format("worth %s in %d %s", U.CoinsShort(S2.value), S2.items, S2.items == 1 and "item" or "items")
  end

  local function heldOfID(id)
    if not (C_Item and C_Item.GetItemCount) then return 0 end
    local ok, n = pcall(C_Item.GetItemCount, id, true)
    return ok and n or 0
  end

  local craftChains = A.Crafting.Chains

  function page:CraftRows()
    local db, now = A.DB.Get(), time()
    local items = Q.Items(db, "all", UI.state.char, now, ctx.Extra(), "net", false)
    local buy, sell = craftChains(db)
    local rows = A.Crafting.Rows(db, buy, items, heldOfID, function(id) return M.NameOf(id) end, sell)
    return Q.Sort(rows, clist.sortKey, clist.sortAsc)
  end

  -- The Breakdown of a Crafts row: the same prices and cut as the row's profit, plus units held and the
  -- deposit of a 24 h posting (your own, else the formula).
  function page:CraftBreakdown(row)
    local db = A.DB.Get()
    local V = A.Verdict
    local learned = V.LearnedDeposits(db.postings)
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
    local loaded = A.Mastercraft.Loaded()
    local where = loaded and "known recipes from Mastercraft plus any profession window you open"
      or "open each profession window to add more"
    return string.format("%d recipes (%s). Materials at the current price, the product at market value. The list asks for %d crafts of the top profitable recipes.",
      n, where, A.Crafting.Batch(UI.Settings())), string.format("%d recipes by profit: materials at the current price, the product at market value.", n)
  end

  -- Break-even nudge text: held stock whose market value after the AH cut now beats its cost.
  function page:BreakEvenText()
    local db, now = A.DB.Get(), time()
    local rows, total = R.BreakEven(db, now, function(id) return (A.Cost.Basis(db, { itemID = id })) end,
      R.OpenPositions(db, now), function(id) return M.FairPrice(id, now) end, function(id) return M.NameOf(id) end)
    self.breakEven = rows
    if #rows == 0 then return nil end
    local names = {}
    for i = 1, math.min(3, #rows) do names[i] = string.format("%s x%d (+%s each)", rows[i].name, rows[i].held, U.CoinsShort(rows[i].profitUnit)) end
    return string.format("Break-even: %d held %s now sell above cost, fees included, for %s in all: %s%s.", #rows,
      #rows == 1 and "item" or "items", U.CoinsShort(total), table.concat(names, ", "), #rows > 3 and ", ..." or "")
  end

  function page:Refresh()
    if not A.DB.ready then return end
    local m = mode()
    local crafts = m == "crafts"
    sn:SetShown(m == "snipe")
    list.frame:SetShown(m == "restock")
    if not crafts then self.craftRecipe = nil; clist.frame:Hide(); cdetail:Hide() end
    de.frame:SetShown(m == "de")
    vd.frame:SetShown(m == "vendor")
    bags.frame:SetShown(m == "bags")
    create:SetShown(m ~= "snipe" and m ~= "plan" and m ~= "de" and m ~= "bags")
    pl:SetShown(m == "plan")
    if m ~= "plan" then placeHome(false) end
    if m == "snipe" then
      self:SetInfo("Searches the Auction House for each item on the list, one click or key press per item, and ranks listings at or below your price (a share of the market value or a fixed maximum) by profit x chance to sell, within your budget. Bind keys for Scan and Buy next in the key bindings; with the mouse over the results the wheel buys (up) or skips (down) the top listing.",
        "Searches the AH for each item on the list and ranks listings at or below your price by profit x chance to sell.")
      self:RefreshSnipe()
      return
    end
    if m == "plan" then return self:RefreshPlan() end
    if m == "bags" then
      self:SetInfo("Everything in your bags at the best way to sell it: the Auction House, a vendor or disenchanting, with the gold each way brings after fees. The same list as the Bags tab of the Auction House panel. Click an item to open it.",
        "Everything in your bags at its best way to sell: the AH, a vendor or disenchanting.")
      if not A.SellAdvisor.state.result then A.SellAdvisor.Request() end
      bags:Render()
      return
    end
    if m == "de" then
      self:SetInfo(de:Refresh())
      return
    end
    if m == "vendor" then
      self:SetInfo(vd:Refresh())
      create:SetEnabled(#vd:Specs() > 0 and H.CanCreateShoppingList())
      return
    end
    if crafts then
      self.rows = self:CraftRows()
      clist:SetRows(self.rows)
      local open
      for _, r in ipairs(self.rows) do if r.recipeID == self.craftRecipe then open = r end end
      if self.craftRecipe and not open then self.craftRecipe = nil end -- no longer priced: back to the list
      clist.frame:SetShown(not open)
      if open then cdetail:Show(open, self:CraftBreakdown(open)) else cdetail:Hide() end
      self:SetInfo(self:CraftInfo())
      local missing = A.Crafting.Missing(self.rows, A.Crafting.Batch(UI.Settings()), heldOfID)
      create:SetEnabled(#missing > 0 and H.CanCreateShoppingList())
      return
    end
    self.rows = self:Candidates()
    list:SetRows(self.rows)
    local below, level = R.Below(UI.Settings()) * 100, R.Level(UI.Settings())
    local be = self:BreakEvenText()
    self:SetInfo(string.format("Items you sell well, priced at or below %.0f%% of market value (14-day median), with fewer than %d on hand (bags, bank, listed). The list asks for the missing amount. Stock on hand: %s.",
      below, level, self:StockText()) .. (be and ("\n" .. be) or ""),
      be or string.format("Items you sell well at or below %.0f%% of market value, with fewer than %d on hand.", below, level))
    create:SetEnabled(#self.rows > 0 and H.CanCreateShoppingList())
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
    if #self.rows == 0 then return end
    local specs = {}
    for _, c in ipairs(self.rows) do specs[#specs + 1] = R.Spec(c) end
    return self:PutList(R.LIST_NAME, specs)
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
      for _, a in ipairs(self:PlanRows()) do
        local why = a.why:gsub("|TInterface\\MoneyFrame\\UI%-(%a)%a*Icon[^|]*|t", function(u) return u:lower() end)
        lines[#lines + 1] = { a.step or "", A.Plan.KINDS[a.kind].label, a.itemName, a.qty, math.floor(a.net + 0.5), a.gold,
          string.format("%.1f", a.minutes), a.slots, a.confidence, a.blocked and A.Plan.BLOCKED[a.blocked] or "", why }
      end
      return Q.CSV({ "Step", "Action", "Item", "Qty", "Expected net", "Gold", "Minutes", "Bag slots", "Confidence", "Left out", "Why" }, lines)
    end
    if mode() == "de" then return de:Export() end
    if mode() == "vendor" then return vd:Export() end
    if mode() == "bags" then
      local group
      for _, e in ipairs(bags:Entries()) do
        if e.g then group = e.g.label
        else lines[#lines + 1] = { group or "", UI.RecordItemName(e.it) or "", e.it.count, e.it.total } end
      end
      return Q.CSV({ "Best way", "Item", "Qty", "Total" }, lines)
    end
    if mode() == "crafts" then
      for _, c in ipairs(self:CraftRows()) do
        lines[#lines + 1] = { c.itemName, c.cost, c.sell, c.profit, c.margin and string.format("%.1f", c.margin * 100) or "",
          c.canCraft, c.saleRate and string.format("%.1f", c.saleRate * 100) or "", c.perDay and string.format("%.2f", c.perDay) or "" }
      end
      return Q.CSV({ "Product", "Materials", "Sells for", "Profit", "Margin %", "Can make", "Sale rate %", "Per day" }, lines)
    end
    for _, c in ipairs(self:Candidates()) do
      lines[#lines + 1] = { c.itemName, c.value, c.current, c.target, c.profit, c.held, c.listed, c.need,
        string.format("%.1f", c.saleRate * 100), c.perDay and string.format("%.2f", c.perDay) or "", c.soldQty }
    end
    return Q.CSV({ "Item", "Market value", "Current price", "Target buy", "Profit per unit", "Held", "Listed", "Need", "Sale rate %", "Per day", "Sold" }, lines)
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
-- Ledger mode hides Goldmaking, so its keys do nothing there.
function AHLedger_SnipeScan() if A.Mode.Pro() then keyPress("ScanClick", function() return A.Sniper.ScanPress() end) end end
function AHLedger_SnipeBuy() if A.Mode.Pro() then keyPress("BuyNext", function() return A.Sniper.BuyPress() end) end end
