-- Headless UI smoke test: lua5.1 tests/ui_smoke.lua  (run from the repo root)
-- Loads the WoW UI mock, dummy data and the addon (in .toc order), then drives the UI
-- through the mock's real hit-test/click path. Fails on any Lua error or addon error message.
local say = print
__read = function(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a"); f:close(); return s
end
dofile("playground/wow/load.lua")
local PG = PG
local failures = {}
local function fail(msg) failures[#failures + 1] = msg; say("FAIL: " .. msg) end
local function check(cond, msg) if not cond then fail(msg) end end

PG.boot({ seed = 1 })
local A = AHLedger
check(A and A.UI and A.UI.GetWindow, "addon namespace/UI not loaded")

local function textOf(f) return f.GetText and f:GetText() or nil end
-- All visible frames whose Text/FontString equals text (buttons) in draw order.
local function findButton(text)
  for _, e in ipairs(PG.frameOrder()) do
    local f = e.f
    if f._cname == "Button" and f._fs and f._fs:GetText() == text then return f end
  end
end
local function visibleTexts()
  local t = {}
  for _, p in ipairs(PG.drawList()) do if p.k == "t" then t[#t + 1] = p.s end end
  return table.concat(t, "")
end
local function click(f, what)
  check(f, "missing control: " .. what)
  if not f then return end
  local got = PG.clickFrame(f)
  check(got == f, string.format("click on %s landed on %s", what, got and (got._ctype .. "#" .. got._seq) or "nothing"))
end
local function checkNoErrors(stage)
  for _, e in ipairs(PG.errors) do
    if not e.reported then e.reported = true; fail(stage .. ": Lua error: " .. e.msg .. "\n" .. e.tb) end
  end
  for _, line in ipairs(PG.chat) do
    if not PG.chatSeen then PG.chatSeen = {} end
    if not PG.chatSeen[line] and (line:lower():find("error") or line:lower():find("could not") or line:lower():find("failed")) then
      PG.chatSeen[line] = true
      fail(stage .. ": addon message: " .. line)
    end
  end
end
local function tickSeconds(n) for _ = 1, n * 4 do PG.tick(0.25) end end

checkNoErrors("load")
local win = A.UI.GetWindow()
check(win and win:IsShown(), "standalone window did not open")
tickSeconds(1)
local text = visibleTexts()
check(text:find("Auctionator Ledger Forever", 1, true), "window title not drawn")
check(#PG.drawList() > 100, "draw list suspiciously small: " .. #PG.drawList())

-- helpers for the nav / menus
local view = win.view
check(view and view.pages and view.pages.desk and view.pages.market, "ledger view pages missing")
local function visible(f) return f.IsVisible and f:IsVisible() end
local function visibleButton(text)
  for _, e in ipairs(PG.frameOrder()) do
    local f = e.f
    if f._cname == "Button" and f._fs and f._fs:GetText() == text and visible(f) then return f end
  end
end
local function openMenu(opener, what)
  click(opener, what)
  check(PG.menu and PG.menu:IsShown(), what .. ": menu did not open")
  local entries = {}
  if PG.menu then
    for _, r in ipairs(PG.menu._rows) do if r:IsShown() then entries[#entries + 1] = r end end
  end
  return entries
end
local function menuEntry(entries, text)
  for _, r in ipairs(entries) do if r.txt:GetText() == text then return r end end
end
local function visibleSearch()
  for _, e in ipairs(PG.frameOrder()) do
    local f = e.f
    if f._cname == "EditBox" and f.placeholder and f.placeholder:GetText() == "Search items" and visible(f) then return f end
  end
end
local function goTo(label, key)
  click(visibleButton(label), "nav " .. label)
  tickSeconds(0.5)
  checkNoErrors("page " .. label)
  check(view.page == key, "nav " .. label .. " did not open page " .. key .. " (page=" .. tostring(view.page) .. ")")
  check(view.pages[key].frame:IsShown(), "page frame " .. key .. " hidden")
end

-- Desk (default page)
check(view.page == "desk", "default page should be desk, got " .. tostring(view.page))
local t = visibleTexts()
for _, label in ipairs({ "NET (30D)", "SOLD", "SALE RATE", "ON THE AH", "PROFIT CURVE", "TOP MOVERS", "RECENT ACTIVITY", "View all" }) do
  check(t:find(label, 1, true), "desk is missing the label " .. label)
end
local lines = 0
for _, p in ipairs(PG.drawList()) do if p.k == "l" then lines = lines + 1 end end
check(lines > 20, "desk chart and sparklines drew too few lines: " .. lines)
checkNoErrors("desk open")

-- every nav page, in order
for _, p in ipairs({ { "Market", "market" }, { "Activity", "activity" }, { "Items", "items" }, { "Deals", "deals" }, { "Stats", "stats" }, { "Desk", "desk" } }) do
  goTo(p[1], p[2])
end

-- Stats page: KPI labels, panels, scrolling
goTo("Stats", "stats")
local function statsChecks(where)
  local sp = view.pages.stats
  local st = visibleTexts()
  for _, label in ipairs({ "NET (", "DEPOSITS LOST", "AH CUT PAID", "CANCELLED", "MONEY", "LISTINGS", "LOSSES", "RECORDS", "BY WEEKDAY", "BY HOUR", "BY CHARACTER" }) do
    check(st:find(label, 1, true), where .. " stats page is missing the label " .. label)
  end
  check(sp.stats and sp.stats.money and not sp.stats.empty, where .. " stats page computed nothing from the dummy data")
  local range = sp.scroll:GetVerticalScrollRange()
  check(range > 0, where .. " stats page should scroll (range " .. tostring(range) .. ")")
  local x, y = sp.scroll:GetCenter()
  PG.wheel(x, PG.SH - y, -5)
  check(sp.scroll:GetVerticalScroll() > 0, where .. " mouse wheel did not scroll the stats page")
  PG.wheel(x, PG.SH - y, 20)
  check(sp.scroll:GetVerticalScroll() == 0, where .. " mouse wheel did not scroll the stats page back up")
  PG.wheel(x, PG.SH - y, -30)
  check(sp.scroll:GetVerticalScroll() == range, where .. " stats page should stop at the bottom")
  tickSeconds(0.3); checkNoErrors(where .. " stats scroll")
  sp.scroll:SetVerticalScroll(0)
end
statsChecks("standalone")
for _, r in ipairs({ "7d", "All", "30d" }) do click(visibleButton(r), "stats range " .. r); tickSeconds(0.3); checkNoErrors("stats range " .. r) end
check(view.pages.stats.Export and #view.pages.stats:Export() > 100, "stats export is empty")
goTo("Desk", "desk")

-- global range buttons: one setting for every page
for _, r in ipairs({ "7d", "90d", "All", "30d" }) do
  click(visibleButton(r), "range " .. r)
  local want = r == "All" and "all" or r
  check(A.UI.Range() == want, "range button " .. r .. " did not set the global range")
  tickSeconds(0.25); checkNoErrors("range " .. r)
end
check(A.DB.Get().settings.marketRange == nil, "marketRange setting should not exist")

-- Desk: top mover click opens Market with that item, recent activity click opens Activity
-- Topmost visible list row whose data passes pred (pooled rows below the fold are not clickable).
local function rowWhere(pred)
  local found, best
  for _, e in ipairs(PG.frameOrder()) do
    local f = e.f
    if f._pgData and pred(f._pgData) and f._parent and f._parent._cname == "ScrollBox" and visible(f) then
      local _, y = f:GetCenter()
      if not best or y > best then found, best = f, y end
    end
  end
  return found
end
local mover
for _, e in ipairs(PG.frameOrder()) do
  local f = e.f
  if f._cname == "Button" and f.key and f.spark and visible(f) then mover = f; break end
end
check(mover, "no visible top mover row on the desk")
if mover then
  local key = mover.key
  click(mover, "top mover row")
  tickSeconds(0.5); checkNoErrors("mover click")
  check(view.page == "market", "mover click did not open Market")
  check(view.pages.market.sel == key, "mover click did not select " .. tostring(key))
end
goTo("Desk", "desk")
local recentRow
for _, e in ipairs(PG.frameOrder()) do
  local f = e.f
  if f._cname == "Button" and f.badge and f.ago and visible(f) then recentRow = f; break end
end
check(recentRow, "no visible recent activity row")
if recentRow then click(recentRow, "recent activity row"); check(view.page == "activity", "recent row did not open Activity") end

-- Market: select, line/candles, gold, search
goTo("Market", "market")
local mv = view.pages.market
local itemRow = rowWhere(function(d) return d.kind == "item" end)
check(itemRow, "no item row in the watchlist")
if itemRow then
  local key = itemRow._pgData.key
  click(itemRow, "market item row")
  check(mv.sel == key, "item row click did not select " .. tostring(key) .. " (sel=" .. tostring(mv.sel) .. ")")
  tickSeconds(0.5); checkNoErrors("select item")
  PG.mouseMove(itemRow:GetCenter())
end
check(not visibleButton("30d") or true, "n/a")
click(visibleButton("Line"), "Line button")
check(visibleButton("Candles"), "mode did not switch to Candles")
tickSeconds(0.5); checkNoErrors("candles")
click(visibleButton("Candles"), "Candles button")
check(visibleButton("Line"), "mode did not switch back to Line")
local gold = rowWhere(function(d) return d.kind == "gold" end)
click(gold, "Your AH gold row")
check(mv.sel == A.Market.GOLD_KEY, "gold row did not select __gold")
tickSeconds(0.5); checkNoErrors("gold")
click(itemRow, "market item row (again)")
local search = visibleSearch()
check(search, "market search box not found")
if search then
  click(search, "market search box")
  check(PG.focus == search, "clicking the search box did not focus it")
  for ch in ("linen"):gmatch(".") do PG.char(ch) end
  tickSeconds(0.5)
  check(mv.query == "linen", "typing did not reach the market search (query=" .. tostring(mv.query) .. ")")
  check(visibleTexts():find("SEARCH RESULTS", 1, true), "no 'Search results' header after typing")
  check(visibleTexts():find("Linen Cloth", 1, true), "Linen Cloth missing from search results")
  PG.key("Backspace"); PG.key("Escape")
  checkNoErrors("search")
end

-- Activity: chips, search, group by
goTo("Activity", "activity")
local ap = view.pages.activity
local function feedCount() return #(ap:Events()) end
local all = feedCount()
check(all > 10, "activity feed should have many events, has " .. all)
check(visibleTexts():find("events", 1, true), "activity footer not drawn")
click(visibleButton("Sold"), "Sold chip")
check(ap.kinds.sold == false and feedCount() < all, "Sold chip did not filter the feed")
click(visibleButton("Sold"), "Sold chip again")
check(feedCount() == all, "Sold chip did not restore the feed")
for _, k in ipairs({ "Bought", "Posted", "Expired", "Cancelled" }) do
  click(visibleButton(k), k .. " chip"); click(visibleButton(k), k .. " chip again")
end
checkNoErrors("chips")
local asearch = visibleSearch()
check(asearch, "activity search not found")
if asearch then
  click(asearch, "activity search")
  for ch in ("silk"):gmatch(".") do PG.char(ch) end
  tickSeconds(0.3)
  local n = feedCount()
  check(n > 0 and n < all, "activity search did not narrow the feed: " .. n)
  for ch in ("silk"):gmatch(".") do PG.key("Backspace") end
  PG.key("Escape")
  tickSeconds(0.3)
  check(feedCount() == all, "clearing the search did not restore the feed")
end
for _, g in ipairs({ { "Type", "type" }, { "Character", "char" }, { "Day", "day" }, { "Month", "month" }, { "None", "none" } }) do
  local entries = openMenu(visibleButton("Group by: " .. (ap.group == "none" and "None" or ({ type = "Type", char = "Character", day = "Day", month = "Month" })[ap.group])), "group by menu")
  click(menuEntry(entries, g[1]), "group by " .. g[1])
  tickSeconds(0.3); checkNoErrors("group " .. g[2])
  check(ap.group == g[2], "group by " .. g[1] .. " not applied")
  if g[2] ~= "none" then
    check(ap.groups.frame:IsShown() and not ap.feed.frame:IsShown(), "grouped list not shown for " .. g[2])
    check(#ap.groups.rows > 0, "no group rows for " .. g[2])
    check(visibleTexts():find("EVENTS", 1, true), "group header missing for " .. g[2])
  else
    check(ap.feed.frame:IsShown(), "feed not shown for none")
  end
end
-- sort a feed column
click(visibleButton("QTY"), "Qty header")
check(ap.feed.sortKey == "qty", "header click did not sort by qty")
tickSeconds(0.3); checkNoErrors("sort")
-- an activity row opens Market
local arow = rowWhere(function(d) return d.itemName ~= nil end)
check(arow, "no activity row")
if arow then click(arow, "activity row"); check(view.page == "market", "activity row click did not open Market") end

-- Items: sortable headers, row click
goTo("Items", "items")
local ip = view.pages.items
check(#ip.list.rows > 3, "items table has too few rows")
click(visibleButton("SOLD"), "Sold header")
check(ip.list.sortKey == "soldQty", "items header click did not sort by soldQty")
click(visibleButton("SOLD"), "Sold header again")
check(ip.list.sortAsc == true, "second header click did not flip the sort")
tickSeconds(0.3); checkNoErrors("items sort")
local irow = rowWhere(function(d) return d.itemName ~= nil end)
check(irow, "no items row")
if irow then click(irow, "items row"); check(view.page == "market", "items row click did not open Market") end

-- Deals: candidates and the shopping list button
goTo("Deals", "deals")
local dp = view.pages.deals
check(#dp.rows > 0, "deals page has no candidates with the dummy data")
local create = visibleButton("Create shopping list")
check(create and create:IsEnabled(), "Create shopping list should be enabled")
if create then
  click(create, "Create shopping list")
  local list = PG.data.shoppingLists["Ledger Flips"]
  check(list and #list == #dp.rows, "shopping list not created with one entry per candidate")
  check(list and list[1] and list[1]:find(dp.rows[1].itemName, 1, true), "search string does not carry the item name")
  tickSeconds(0.3); checkNoErrors("shopping list")
end
local drow = rowWhere(function(d) return d.target ~= nil end)
if drow then click(drow, "deals row"); check(view.page == "market", "deals row click did not open Market") end

-- Filters menu
goTo("Desk", "desk")
local entries = openMenu(view.filters, "filters menu")
local charEntry
for _, r in ipairs(entries) do if (r.txt:GetText() or ""):find("%-") then charEntry = r; break end end
check(charEntry, "filters menu lists no characters")
if charEntry then
  local name = charEntry.txt:GetText()
  click(charEntry, "filters character")
  check(A.UI.state.char == name, "filters menu did not set the character")
  tickSeconds(0.3); checkNoErrors("filter")
  check(view.filters:GetText() == "Filters (1)", "Filters button should show the active count")
  entries = openMenu(view.filters, "filters menu again")
  click(menuEntry(entries, "All characters"), "filters all characters")
  check(A.UI.state.char == nil, "All characters did not clear the filter")
end

-- gear menu: export, import, settings
for _, p in ipairs({ { "Desk", "desk" }, { "Activity", "activity" }, { "Items", "items" }, { "Deals", "deals" }, { "Stats", "stats" }, { "Market", "market" } }) do
  goTo(p[1], p[2])
  entries = openMenu(view.gear, "gear menu")
  local ex = menuEntry(entries, "Export CSV: " .. p[1])
  check(ex, "gear menu has no Export CSV for " .. p[1])
  if ex then
    click(ex, "export " .. p[1])
    check(AHLedgerExportFrame and AHLedgerExportFrame:IsShown(), "export box did not open for " .. p[1])
    local csv = AHLedgerExportFrame and AHLedgerExportFrame.edit:GetText() or ""
    check(#csv > 20 and csv:find(",") and csv:find("\n"), "export for " .. p[1] .. " is empty")
    AHLedgerExportFrame:Hide()
  end
end
entries = openMenu(view.gear, "gear menu (import)")
check(menuEntry(entries, "Import Journalator history (not available)") or menuEntry(entries, "Import Journalator history"), "gear menu has no import entry")
click(menuEntry(entries, "Settings"), "gear Settings")
tickSeconds(0.3); checkNoErrors("settings")
goTo("Desk", "desk")

-- slash commands, scan, timers, minimap button
win:ClearAllPoints(); win:SetPoint("CENTER", -60, -20) -- clear of the mock minimap
PG.slash("/ahl stats"); PG.slash("/ahl prices"); PG.slash("/ahl dump 3")
PG.data.fireScan()
tickSeconds(2)
checkNoErrors("scan + slash")
local mm = AHLedgerMinimapButton
check(mm and mm:IsShown(), "minimap button missing")
if mm then click(mm, "minimap button"); check(not win:IsShown(), "minimap click should toggle the window off"); click(mm, "minimap button"); check(win:IsShown(), "minimap click should toggle the window on") end

-- Escape closes the window
PG.key("Escape"); check(not win:IsShown(), "Escape did not close the window")

-- Auction House tab mode: same pages
PG.setMode("ah")
tickSeconds(1)
local ah = AuctionHouseFrame
check(ah and ah:IsShown(), "AuctionHouseFrame not shown")
check(ah and ah.AHLedgerTabFrame and ah.AHLedgerTabFrame:IsShown(), "Ledger tab frame not shown in AH mode")
local tabView = ah and ah.AHLedgerTabFrame and ah.AHLedgerTabFrame.view
check(tabView, "Ledger tab view not created (OnLoad failed?)")
checkNoErrors("ah mode")
if tabView then
  view = tabView
  for _, p in ipairs({ { "Market", "market" }, { "Activity", "activity" }, { "Items", "items" }, { "Deals", "deals" }, { "Stats", "stats" }, { "Desk", "desk" } }) do
    goTo(p[1], p[2])
    -- every page must stay inside the AH frame
    local l, b, w, h = view.frame:GetRect()
    local al, ab, aw, ah2 = ah:GetRect()
    check(l >= al and b >= ab and l + w <= al + aw and b + h <= ab + ah2, "ledger view leaves the AH frame on " .. p[2])
  end
  goTo("Stats", "stats")
  statsChecks("AH")
  click(visibleButton("7d"), "AH range 7d")
  check(A.UI.Range() == "7d", "AH range button did not set the shared range")
  click(visibleButton("30d"), "AH range 30d")
  goTo("Activity", "activity")
  local entries2 = openMenu(visibleButton("Group by: None"), "AH group by")
  click(menuEntry(entries2, "Day"), "AH group by Day")
  checkNoErrors("ah group")
  entries2 = openMenu(view.gear, "AH gear")
  click(menuEntry(entries2, "Export CSV: Activity"), "AH export")
  check(AHLedgerExportFrame:IsShown(), "AH export box did not open")
  AHLedgerExportFrame:Hide()
  goTo("Desk", "desk")
end
click(visibleButton("Buy"), "AH Buy tab")
click(visibleButton("Ledger"), "AH Ledger tab")
check(ah.AHLedgerTabFrame:IsShown(), "Ledger tab did not reopen")
PG.setMode("standalone")
check(win:IsShown() and not ah:IsShown(), "switching back to standalone failed")
checkNoErrors("end")

-- skins: switch the theme and render a full ledger view plus window chrome for each
do
  local S = A.UI.Skin
  local before = #PG.drawList()
  for _, name in ipairs(A.DB.SKIN_KEYS) do
    S.Apply(name)
    check(S.theme.name == name, "Apply(" .. name .. ") did not switch the theme")
    check(S.C.gold[1] == A.UI.Themes[name].c.gold[1], name .. ": colour tokens not copied")
    local host = CreateFrame("Frame", nil, UIParent)
    host:SetSize(900, 520); host:SetPoint("CENTER")
    local v = A.UI.CreateLedgerView(host, {})
    v.frame:SetAllPoints(host)
    local w = CreateFrame("Frame", "AHLSkinTest" .. name, UIParent, "ButtonFrameTemplate")
    S.DecorateWindow(w)
    if w.plaque then w.plaque:SetText("Skin test") end
    tickSeconds(1)
    for _, p in ipairs({ "desk", "market", "activity", "items", "deals", "stats" }) do
      v:SetPage(p); tickSeconds(0.3)
      check(#PG.drawList() > 100, name .. ": " .. p .. " drew too little")
      checkNoErrors("skin " .. name .. " " .. p)
    end
    check((name == "midnight") == (w.plaque == nil), name .. ": title plaque presence is wrong")
    host:Hide(); w:Hide()
  end
  S.Apply("stone")
end

-- report
say("")
say(string.format("draw list: %d primitives, %d frames", #PG.drawList(), #PG.frames))
local json = PG.json(PG.drawList())
check(#json > 1000, "draw list JSON too short")
if #PG.warnOrder == 0 then say("missing-API warnings: none")
else
  say("missing-API warnings (" .. #PG.warnOrder .. "):")
  for _, k in ipairs(PG.warnOrder) do say("  " .. k .. "  x" .. PG.warnings[k]) end
end
if #failures > 0 then
  say(string.format("\n%d failure(s)", #failures))
  os.exit(1)
end
say("ui_smoke: OK")
