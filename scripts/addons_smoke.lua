-- Headless run of the ledger next to the real Auctionator: lua5.1 scripts/addons_smoke.lua  (from the repo root)
-- Needs playground/addons/Auctionator (scripts/link-addons.sh links your installed copy); without it, prints a note and
-- exits 0. Boots the playground with Auctionator, opens the Auction House and drives both add-ons through the mock's
-- hit-test/click path: Auctionator's tabs, the ledger's AH panel tabs, a panel row searching Auctionator's Shopping tab,
-- a background Crafts list push leaving that search alone until the AH closes, shopping lists written through
-- Auctionator's API, the old "AHLedger Crafts" list deleted, a Selling tab bag click reaching the post hint, and a price scan.
-- Fails (exit 1) on any Lua error, ledger error message or failed check.
-- Then, when saves exist ($FAL_SAVES, else playground/data/real), boots once more on them (in a child run, --real) and
-- reports only counts: it never prints anything taken from the saves.
local say = function(s) io.write(s, "\n") end
io.stdout:setvbuf("no")
__read = function(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a"); f:close(); return s
end
local realRun = false
for _, a in ipairs(arg or {}) do if a == "--real" then realRun = true end end

local toc = io.open("playground/addons/Auctionator/Auctionator.toc", "rb")
if not toc then
  say("addons_smoke: playground/addons/Auctionator is missing (scripts/link-addons.sh links it); skipped")
  os.exit(0)
end
toc:close()

dofile("playground/wow/load.lua")
local PG = PG
local failures = {}
local function fail(msg) failures[#failures + 1] = msg; say("FAIL: " .. msg) end
local function check(cond, msg) if not cond then fail(msg) end return cond end
local function checkNoErrors(stage)
  for _, e in ipairs(PG.errors) do
    if not e.reported then
      e.reported = true
      fail(stage .. ": Lua error: " .. (realRun and "(not shown: may hold save data)" or (e.msg .. "\n" .. e.tb)))
    end
  end
  PG.chatSeen = PG.chatSeen or {}
  for _, line in ipairs(PG.chat) do
    local l = line:lower()
    if not PG.chatSeen[line] and (l:find("error") or l:find("could not") or l:find("failed")) then
      PG.chatSeen[line] = true
      fail(stage .. ": addon message" .. (realRun and "" or (": " .. line)))
    end
  end
end
local function tickSeconds(n) for _ = 1, math.floor(n * 20 + 0.5) do PG.tick(0.05) end end
local function click(f, what)
  if not check(f ~= nil, "missing control: " .. what) then return end
  if not check(f:IsVisible() and f:GetCenter() ~= nil, what .. " is not on screen") then return end
  local got = PG.clickFrame(f)
  check(got == f, string.format("click on %s landed on %s", what, got and (got._ctype .. "#" .. got._seq) or "nothing"))
end
-- Drawn text under a frame: visible FontStrings (and button/edit box texts) with a rect and something in them.
local function textsUnder(f)
  local out = {}
  local function walk(x)
    for _, r in ipairs(x._regions or {}) do
      if r._cname == "FontString" and r:IsVisible() then
        local t = r:GetText()
        local _, _, w = r:GetRect()
        if t and t ~= "" and w and w > 0 then out[#out + 1] = t end
      end
    end
    for _, c in ipairs(x._children or {}) do if c:IsVisible() then walk(c) end end
  end
  if f:IsVisible() then walk(f) end
  return out
end
local function hasText(list, s)
  for _, t in ipairs(list) do if t:find(s, 1, true) then return true end end
  return false
end
local function inside(f, outer, tol)
  local l, b, w, h = f:GetRect()
  local L, B, W, H = outer:GetRect()
  return l and L and l >= L - tol and b >= B - tol and l + w <= L + W + tol and b + h <= B + H + tol
end

-- ## boot
local t0 = os.clock()
if realRun then
  local dir = os.getenv("FAL_SAVES") or "playground/data/real"
  PG.realDir = dir:gsub("/*$", "") .. "/"
  PG.boot({ real = true, addons = { "Auctionator" } })
else
  PG.boot({ seed = 1, addons = { "Auctionator" } })
end
local bootT = os.clock() - t0
local where = realRun and "real data" or "generated data"
check(PG.withAddon.Auctionator and PG.loaded.Auctionator, "Auctionator did not load")
check(not (realRun and PG.realError), "real data not loaded")
checkNoErrors("boot")
local A = AHLedger
local api = Auctionator and Auctionator.API and Auctionator.API.v1
check(A and A.UI and api, "ledger or Auctionator API missing")
if not (A and A.UI and api) then os.exit(1) end

-- ## prices: what Auctionator answers is its saved price database
local realm = AUCTIONATOR_PRICE_DATABASE and AUCTIONATOR_PRICE_DATABASE[GetRealmName() .. " " .. UnitFactionGroup("player")]
local priced, matched = 0, 0
if check(type(realm) == "table", "no Auctionator price database for the realm") then
  for k, e in pairs(realm) do
    local id = type(k) == "string" and tonumber(k:match("^%d+$"))
    if id and type(e) == "table" and type(e.m) == "number" then
      priced = priced + 1
      if api.GetAuctionPriceByItemID("addons_smoke", id) == e.m then matched = matched + 1 end
    end
  end
  check(priced > 0 and matched == priced, string.format("Auctionator price by item id: %d of %d match the database", matched, priced))
end

-- ## the Auction House: Auctionator's tabs
local scanPasses = A.Prices and A.Prices.state and A.Prices.state.passes or 0
PG.setMode("ah"); tickSeconds(1.5)
checkNoErrors("open the AH")
local ah = AuctionHouseFrame
check(ah and ah:IsShown(), "AuctionHouseFrame not shown")
check(#ah.Tabs >= 3, "Blizzard AH tabs missing")
local TABS = { { "Shopping", "AuctionatorShoppingFrame" }, { "Selling", "AuctionatorSellingFrame" },
  { "Cancelling", "AuctionatorCancellingFrame" }, { "Auctionator", "AuctionatorConfigFrame" } }
local tabTexts = {}
for _, d in ipairs(TABS) do
  local tab, frame = _G["AuctionatorTabs_" .. d[1]], _G[d[2]]
  if check(tab and frame, "Auctionator " .. d[1] .. " tab missing") then
    click(tab, "Auctionator " .. d[1] .. " tab"); tickSeconds(1)
    checkNoErrors(d[1] .. " tab")
    check(frame:IsVisible(), d[1] .. " tab did not show its frame")
    check(inside(frame, ah, 2), d[1] .. " frame is not inside the AH frame")
    local t = textsUnder(frame)
    tabTexts[d[1]] = #t
    check(#t >= 3, d[1] .. " frame draws only " .. #t .. " texts")
    for _, o in ipairs(TABS) do
      if o ~= d and _G[o[2]] then check(not _G[o[2]]:IsVisible(), d[1] .. " tab left the " .. o[1] .. " frame shown") end
    end
  end
end
-- Blizzard's own tabs take the frame back from Auctionator's
click(ah.Tabs[1], "AH Buy tab"); tickSeconds(0.5)
check(ah.BrowseResultsFrame:IsVisible() and not AuctionatorShoppingFrame:IsVisible(), "Buy tab did not hide Auctionator's frame")
checkNoErrors("Buy tab")

-- ## the ledger panel and its tabs
local panel = A.UI.AHPanelFrame()
if check(panel and panel:IsShown(), "ledger AH panel not shown") then
  local al, _, aw = ah:GetRect()
  local pl = panel:GetRect()
  check(pl >= al + aw and pl - (al + aw) <= 8, "ledger AH panel is not docked to the right of the AH frame")
  -- each mode shows its own tabs: Ledger mode Bags (with its module), Recent and Undercut; Goblinomics adds each
  -- Goldmaking tool whose module is on, and Mass buy with the Sniper module. The saves keep either mode, so both are
  -- opened, switched by the panel's Goblinomics box, and the run goes on in Goblinomics for the tool tabs below.
  local function wanted(pro)
    local keys = {}
    if A.Modules.On("bags") then keys[#keys + 1] = "bags" end
    keys[#keys + 1] = "recent"
    keys[#keys + 1] = "undercut"
    for _, m in ipairs(pro and A.UI.GOLD_MODES or {}) do if A.Modules.ToolOn(m[1]) then keys[#keys + 1] = m[1] end end
    if pro and A.Modules.On("sniper") then keys[#keys + 1] = "massbuy" end
    return table.concat(keys, ",")
  end
  local function openTabs(mode)
    local keys = {}
    for i, b in ipairs(panel.tabs) do
      if b:IsShown() then
        local what = "ledger panel " .. mode .. " tab " .. (b.text or i)
        click(b, what); tickSeconds(0.3)
        checkNoErrors(what)
        if b.key == "massbuy" then check(panel.mass.frame:IsVisible() and panel.mass.startBtn:IsVisible(), what .. ": the Mass buy form is not shown")
        else check(#panel.events > 0 or panel.empty:IsShown(), what .. ": neither rows nor the empty text") end
        keys[#keys + 1] = b.key
      end
    end
    local got, want = table.concat(keys, ","), wanted(A.Mode.Pro())
    check(got == want, "ledger panel " .. mode .. " shows tabs " .. got .. ", wanted " .. want)
  end
  local function modeName() return A.Mode.Pro() and "Goblinomics" or "Ledger mode" end
  local function switch()
    local pro = A.Mode.Pro()
    click(panel.gob, "ledger panel Goblinomics box"); tickSeconds(0.3)
    checkNoErrors("ledger panel Goblinomics box")
    check(A.Mode.Pro() ~= pro and panel.gob:GetChecked() == A.Mode.Pro(), "the Goblinomics box did not switch the mode")
  end
  openTabs(modeName())
  switch()
  openTabs(modeName())
  if not A.Mode.Pro() then switch() end
  check(A.Mode.Pro(), "ledger panel did not end in Goblinomics")
end

-- ## a panel row searches Auctionator's Shopping tab; the results arrive
-- (the first panel tab with a row that searches: real saves can have an empty Recent tab, and a row whose item is in
-- the bags may put it up for sale instead, as Undercut and an expired Recent row do)
local win = A.UI.GetWindow()
local shop = AuctionatorShoppingFrame
local function itemRow()
  for _, r in ipairs(panel.rows) do -- not under Bags' own list
    if r:IsVisible() and r.e and r.e.itemID and not A.History.InBags(r.e.itemID) then return r end
  end
end
local function resultsHave(name)
  local dp = shop.DataProvider
  for i = 1, dp and dp:GetCount() or 0 do
    local e = dp:GetEntryAt(i)
    if e and e.itemKey and C_Item.GetItemNameByID(e.itemKey.itemID) == name then return true end
  end
  return false
end
local rowTab, searched
if panel then
  for _, b in ipairs(panel.tabs) do
    if b:IsShown() and not rowTab then
      click(b, "ledger panel tab " .. tostring(b.text)); tickSeconds(0.3)
      if itemRow() then rowTab = b end
    end
  end
  local row = itemRow()
  if check(row, "no ledger panel row that searches") then
    if win then win:Hide() end
    local name = A.UI.RecordItemName(row.e)
    click(row, "ledger panel row"); tickSeconds(3)
    checkNoErrors("panel row search")
    check(shop:IsVisible(), "row click did not switch to the Shopping tab")
    check(shop.DataProvider and shop.DataProvider:GetCount() > 0, "Shopping search found nothing")
    if check(resultsHave(name), "Shopping results lack the clicked item") then searched = name end
    check(realRun or hasText(textsUnder(shop), name), "Shopping results do not draw the item")
    check(not (win and win:IsShown()), "row click opened the ledger window")
  end
end

-- ## a background Targets list push (a data change, 2 s later) while the AH is open leaves that search alone:
-- a new list would make Auctionator open and search it, so the push waits for the AH to close (checked at the end)
local T, H = A.Targets, A.History

-- ## a search typed into Auctionator's Shopping box lands in its recent searches: the ledger reads them (History.RecentSearches),
-- and the item pick's last-search button takes the item of the newest one that names an item (ItemPick.LastSearch)
if searched and shop.SearchOptions and shop.SearchOptions.SearchString and shop.SearchOptions.SearchButton then
  shop.SearchOptions.SearchString:SetText(searched)
  click(shop.SearchOptions.SearchButton, "Auctionator Shopping Search button"); tickSeconds(3)
  checkNoErrors("Auctionator search box")
  check(H.RecentSearches()[1] == searched, "Auctionator's recent searches do not start with the search just made")
  local id, term = A.ItemPick.LastSearch()
  check(id and term == searched and C_Item.GetItemNameByID(id) == searched, "ItemPick.LastSearch did not give the item just searched")
end
local craftsWaits = false
local function listNamed(n)
  for _, l in ipairs(AUCTIONATOR_SHOPPING_LISTS or {}) do if l.name == n then return l end end
end
if searched then
  -- (Auctionator's API has no list delete: its list manager drops it, as its Delete button does)
  if listNamed(T.LIST_NAME) then Auctionator.Shopping.ListManager:Delete(T.LIST_NAME) end
  -- the push writes only items whose names the client has; the playground has no item data for items the save does
  -- not name (a real save's raid rows, say), and in game their loading pushes again (Targets' waitName)
  local named = 0
  for _, g in ipairs(T.Compute(A.DB.Get(), time()).buy) do if A.Market.NameOf(g.itemID) then named = named + 1 end end
  if not A.Modules.AnyOn("crafts", "sniper") or named == 0 then
    say("  note: Targets push check skipped: Crafts and Sniper off or nothing short with a known name")
  else
    local lc, shown = shop.ListsContainer, shop.ListsContainer:GetExpandedList() -- the row search's temporary list
    T.state.lastSig = nil
    A.Data.Changed(); tickSeconds(T.DEBOUNCE + 1)
    checkNoErrors("background Targets push")
    check(not listNamed(T.LIST_NAME), "background Targets push created its list while the AH was open")
    check(T.state.last and T.state.last.err == H.WAIT_AH, "background Targets push did not wait for the AH to close")
    check(lc:GetExpandedList() == shown, "background Targets push opened another list on the Shopping tab")
    check(resultsHave(searched), "background Targets push replaced the Shopping search")
    craftsWaits = true
  end
end

-- ## shopping lists through Auctionator's API: shift-click, a tool tab's list button
if panel then
  if rowTab then click(rowTab, "ledger panel tab " .. tostring(rowTab.text)); tickSeconds(0.3) end
  local row = itemRow()
  if row then
    PG.setMods(true)
    click(row, "ledger panel row, shift"); tickSeconds(0.3)
    PG.setMods()
    checkNoErrors("shift-click")
    local l = listNamed("(FAL) AH panel")
    check(l and #l.items >= 1, "shift-click did not put the item on the (FAL) AH panel Auctionator List")
  end
  -- the first tool tab whose list button writes a list ("nothing to put" moves on to the next tab)
  local byKey, listed, nothing = {}, nil, 0
  for _, b in ipairs(panel.tabs) do if b.key then byKey[b.key] = b end end
  local oldPrint = A.Print
  for _, m in ipairs(A.UI.GOLD_MODES or {}) do
    local b = byKey[m[1]]
    if b and b:IsShown() and not listed then
      click(b, "ledger panel " .. m[2] .. " tab"); tickSeconds(0.3)
      if panel.listBtn:IsShown() and panel.listBtn:IsEnabled() then
        local L, said = panel.listBtn.listName, {}
        A.Print = function(...) said[#said + 1] = table.concat({ ... }, " "); return oldPrint(...) end
        click(panel.listBtn, "ledger panel " .. m[2] .. " Shopping list"); tickSeconds(0.3)
        A.Print = oldPrint
        checkNoErrors(m[2] .. " list button")
        local l = listNamed(L)
        if l and #l.items >= 1 then listed = L
        elseif table.concat(said, "\n"):find("nothing to put", 1, true) then nothing = nothing + 1
        else check(false, m[2] .. " list button did not write the " .. tostring(L) .. " shopping list") end
      end
    end
  end
  check(listed or (realRun and nothing > 0), "no ledger panel tool tab could write a shopping list")
  -- the lists show in Auctionator's Shopping tab: rows of its list view, drawn when on screen
  click(AuctionatorTabs_Shopping, "Auctionator Shopping tab"); tickSeconds(0.5)
  local lc = shop.ListsContainer
  local function inView(n)
    return n == nil or lc.ScrollBox:FindElementDataIndexByPredicate(function(d) return d.list and d.list:GetName() == n end) ~= nil
  end
  local t = textsUnder(shop)
  check(inView("(FAL) AH panel") and inView(listed), "Shopping tab's list view lacks the ledger's Auctionator Lists")
  check(realRun or (hasText(t, "(FAL) AH panel") and (not listed or hasText(t, listed))), "Shopping tab does not draw the ledger's Auctionator Lists")
  check(lc and lc:IsVisible(), "Shopping lists container not shown")
  -- a list under an earlier name moves to its "(FAL) ..." name through Auctionator's list manager, entries kept, and the
  -- "(FAL) ..." lists sort first in Auctionator's own list order
  do
    local H = A.History
    local old, new = "Ledger Vendor", A.ListNames.VENDOR
    if listNamed(new) then Auctionator.Shopping.ListManager:Delete(new) end
    Auctionator.API.v1.CreateShoppingList("fal-smoke", old, { "Hand picked", "Second" })
    local ok, why = H.RenameShoppingList(old, new)
    check(ok, "renaming an old list failed: " .. tostring(why))
    local moved, gone = listNamed(new), listNamed(old)
    check(moved and #moved.items == 2 and not gone, "the old list did not move to " .. new .. " with its entries")
    check(AUCTIONATOR_SHOPPING_LISTS and AUCTIONATOR_SHOPPING_LISTS[1] and AUCTIONATOR_SHOPPING_LISTS[1].name:sub(1, 6) == "(FAL) ",
      "a (FAL) list is not first in Auctionator's list of lists")
  end
  -- the same list twice (Auctionator's list manager allows it; its API then replaces only the first): Tidy leaves one
  -- with every entry, and the Vendor action, twice, keeps it one
  do
    local H, ListManager = A.History, Auctionator.Shopping.ListManager
    local function named(n)
      local c = 0
      for _, l in ipairs(AUCTIONATOR_SHOPPING_LISTS or {}) do if l.name == n then c = c + 1 end end
      return c
    end
    local v = A.ListNames.VENDOR
    while named(v) > 0 do ListManager:Delete(v) end
    for _, item in ipairs({ "Cloth", "Wool" }) do
      ListManager:Create(v)
      ListManager:GetByName(v):AppendItems({ item })
    end
    check(named(v) == 2, "the real list manager did not make two lists of one name")
    local tidy, why = H.DedupeShoppingList(v)
    check(tidy, "merging failed: " .. tostring(why))
    check(named(v) == 1, "Tidy did not leave one " .. v)
    check(#(listNamed(v) or { items = {} }).items == 2, "the merged " .. v .. " lost an entry")
    for _ = 1, 2 do H.AddToShoppingList(v, { searchString = "Linen", isExact = true }) end
    check(named(v) == 1 and #listNamed(v).items == 3, "the Vendor action twice did not keep one " .. v .. " with three entries")
  end
  checkNoErrors("Shopping lists")
  click(rowTab or panel.tabs[1], "ledger panel tab")
end

-- ## a Selling tab bag click reaches the ledger's post hint. A save names only some of the bag items; Auctionator's
-- bag view waits for every item's info, as it would for an uncached item, so real data may show none.
click(AuctionatorTabs_Selling, "Auctionator Selling tab"); tickSeconds(1)
do
  local item
  local function walk(x)
    for _, c in ipairs(x._children or {}) do
      if item then return end
      -- the first button a click reaches: the bag view's order varies and its scroll view clips the lower rows
      if c:IsVisible() and rawget(c, "itemInfo") and rawget(c, "clickEventName") and c:GetCenter() and PG.hit(c:GetCenter()) == c then
        item = c; return
      end
      walk(c)
    end
  end
  walk(AuctionatorSellingFrame)
  local bag, unnamed = 0, 0
  for b = 0, NUM_BAG_SLOTS or 4 do
    for s = 1, C_Container.GetContainerNumSlots(b) do
      local c = C_Container.GetContainerItemInfo(b, s)
      if c then bag = bag + 1; if not C_Item.GetItemInfo(c.hyperlink) then unnamed = unnamed + 1 end end
    end
  end
  if not item and realRun and unnamed > 0 then
    say(string.format("addons_smoke: Selling bag click skipped: %d of %d bag items have no item info in the save", unnamed, bag))
  elseif check(item, "Selling tab shows no bag items") then
    click(item, "Selling tab bag item"); tickSeconds(1)
    checkNoErrors("Selling bag click")
    check(panel and panel.hint:IsShown() and panel.hint:GetText():find("Post at", 1, true), "Selling bag click did not show the ledger's post hint")
  end
end

-- ## the panel's Bags tab: with the AH open a row click puts the item up for sale on Auctionator's Selling tab
-- (History.SellItem: Selling tab, bag cache, BagItemClicked), selected there and in the panel's post hint
if panel then
  click(AuctionatorTabs_Shopping, "Auctionator Shopping tab"); tickSeconds(0.5)
  local bagsTab
  for _, b in ipairs(panel.tabs) do if b.key == "bags" and b:IsShown() then bagsTab = b end end
  if check(bagsTab, "ledger panel has no Bags tab") then
    click(bagsTab, "ledger panel Bags tab"); tickSeconds(0.5)
    local row
    for _, r in ipairs(panel.bags.rows) do
      local it = r:IsVisible() and r.e and r.e.it
      if not row and it and it.itemID and C_Item.GetItemInfo(it.itemID) and PG.hit(r:GetCenter()) == r then row = r end
    end
    if not row and realRun then
      say("addons_smoke: Bags tab sell click skipped: no reachable Bags row with item info in the save")
    elseif check(row, "ledger panel Bags tab shows no item row") then
      local id, said, oldPrint = row.e.it.itemID, {}, A.Print
      A.Print = function(...) said[#said + 1] = table.concat({ ... }, " "); return oldPrint(...) end
      click(row, "ledger panel Bags row"); tickSeconds(1.5)
      A.Print = oldPrint
      checkNoErrors("Bags row sell click")
      check(#said == 0, "Bags row click printed" .. (realRun and "" or (": " .. table.concat(said, " | "))))
      check(AuctionatorSellingFrame:IsVisible(), "Bags row click did not open the Selling tab")
      local sale = AuctionatorSellingFrame.SaleItemFrame.itemInfo
      check(sale and sale.itemID == id, "Bags row click did not select the item in the Selling tab")
      check(panel.hint:IsShown() and panel.hint:GetText():find("Post at", 1, true), "Bags row click did not show the ledger's post hint")
    end
  end
end

-- ## a shift-click on an Auctionator result row (its own InsertLink, which calls ChatFrameUtil.InsertLink, not the old
-- ChatEdit_InsertLink) fills the focused Mass buy Item box with an item the player does not own
do
  local pro = A.Mode.Pro()
  A.Mode.Set(true); tickSeconds(0.3)
  local tab
  for _, b in ipairs(panel.tabs) do if b.key == "massbuy" and b:IsShown() then tab = b end end
  if check(tab ~= nil, "no Mass buy tab in Goblinomics") then
    click(tab, "ledger panel Mass buy tab"); tickSeconds(0.3)
    local m = panel.mass
    click(m.itemBox, "Mass buy item box")
    local link = "|cffffffff|Hitem:6289::::::::|h[Longjaw Mud Snapper]|h|r"
    check(Auctionator.Utilities and Auctionator.Utilities.InsertLink, "Auctionator has no Utilities.InsertLink")
    Auctionator.Utilities.InsertLink(link)
    checkNoErrors("Auctionator row link")
    check(m.itemBox:GetText() == "Longjaw Mud Snapper", "a link from Auctionator's InsertLink did not fill the Mass buy Item box: " .. tostring(m.itemBox:GetText()))
    m.itemBox:SetText(""); m.itemBox:ClearFocus()
    click(panel.tabs[1], "ledger panel tab")
  end
  A.Mode.Set(pro); tickSeconds(0.3)
end

-- ## a price scan reaches the ledger's database update callback
PG.data.fireScan(); tickSeconds(3)
checkNoErrors("scan")
check(A.Prices and A.Prices.state.passes > scanPasses, "Auctionator scan did not run the ledger's price recorder")

-- ## the Targets push that waited lands once the AH closes
if craftsWaits then
  PG.setMode("standalone"); tickSeconds(T.DEBOUNCE + 1)
  checkNoErrors("Targets push after the AH closed")
  local l = listNamed(T.LIST_NAME)
  check(l and #l.items >= 1, "Targets push did not land after the AH closed")
end

-- ## the old "AHLedger Crafts" list is deleted through Auctionator's list manager (its API has no list delete), once
do
  local ok = pcall(Auctionator.API.v1.CreateShoppingList, "ForeverAuctionatorLedger", T.OLD_LIST, { '"Linen Cloth"' })
  if check(ok and listNamed(T.OLD_LIST), "could not make the old list to test its removal") then
    T.state.oldGone, T.state.lastSig = nil, nil
    local said, oldPrint = {}, A.Print
    A.Print = function(...) said[#said + 1] = table.concat({ ... }, " "); return oldPrint(...) end
    T.Refresh(true)
    A.Print = oldPrint
    checkNoErrors("old list removal")
    check(not listNamed(T.OLD_LIST), "the old " .. T.OLD_LIST .. " list was not deleted")
    check(T.state.oldGone == true and #said == 0, "removing the old list was not quiet and final")
  end
end

-- ## Lua 5.4: the browser runs wasmoon (Lua 5.4); a 5.1 run reruns this file under a 5.4 interpreter ($LUA54, lua5.4,
-- or lua when it is 5.4).
local lua54
if not realRun and _VERSION == "Lua 5.1" then
  for _, cand in ipairs({ os.getenv("LUA54") or false, "lua5.4", "lua" }) do
    if cand and not lua54 then
      local h = io.popen(cand .. " -v 2>&1")
      local v = h and h:read("*a") or ""
      if h then h:close() end
      if v:find("^Lua 5%.4") then lua54 = cand end
    end
  end
end

say(string.format("addons_smoke (%s): boot %.2f s; %d prices; tab texts Shopping %d, Selling %d, Cancelling %d, Auctionator %d; %d warnings",
  where, bootT, priced, tabTexts.Shopping or 0, tabTexts.Selling or 0, tabTexts.Cancelling or 0, tabTexts.Auctionator or 0,
  #PG.warnOrder))
if not realRun then for _, w in ipairs(PG.warnOrder) do say("  warning: " .. w) end end
check(bootT < 3, string.format("boot took %.2f s", bootT))
if realRun then os.exit(#failures > 0 and 1 or 0) end

local function child(cmd)
  local ok = os.execute(cmd)
  return ok == true or ok == 0
end
local self = arg and arg[0] or "scripts/addons_smoke.lua"
if _VERSION == "Lua 5.1" then
  if lua54 then check(child(lua54 .. " " .. self), "the run under " .. lua54 .. " (Lua 5.4) failed")
  else say("addons_smoke: no Lua 5.4 interpreter ($LUA54, lua5.4 or lua); the 5.4 run skipped") end
  local dir = os.getenv("FAL_SAVES") or "playground/data/real"
  if PG.real and PG.real.available(dir) then
    check(child((arg[-1] or "lua5.1") .. " " .. self .. " --real"), "the real-data run failed")
  else
    say("addons_smoke: no saves (" .. (os.getenv("FAL_SAVES") and "$FAL_SAVES" or "playground/data/real") .. "); the real-data run skipped")
  end
end
if #failures > 0 then say(#failures .. " failure(s)"); os.exit(1) end
say("addons_smoke: all checks passed")
