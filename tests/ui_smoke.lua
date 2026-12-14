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

-- EllesmereUI's RegisterSkin, holding the callback: the EllesmereUI block hands the facade over later, as EllesmereUI
-- does when its player turns third-party skinning on mid-session
local euiSkin = {}
EllesmereUI = { RegisterSkin = function(name, fn) euiSkin.name, euiSkin.fn = name, fn end }
PG.boot({ seed = 1 })
local A = AHLedger
A.UI.DATA_REFRESH = 0 -- the window refreshes at the next frame after a data change, not at most every 0.5 s
check(A and A.UI and A.UI.GetWindow, "addon namespace/UI not loaded")
local bootPro = A.Mode.Pro()
A.Mode.Set(false) -- cover the Ledger pages before switching to the trading workspace

-- Text without colour codes: a tooltip as the player reads it (a hint reads "Click open it in Activity").
local function plain(s) return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
local function tipText()
  local lines = {}
  for _, l in ipairs(GameTooltip._lines or {}) do lines[#lines + 1] = (l.text or "") .. " " .. (l.right or "") end
  return plain(table.concat(lines, "\n"))
end

-- Text of a FontString, Button or EditBox. Plain Frames and ScrollFrames have no GetText; the class chain is walked
-- with rawget so the playground's missing-API probe (PG.missing) is not triggered by the check.
local function hasGetText(f)
  local c = PG.classes[rawget(f, "_ctype") or rawget(f, "_cname") or ""]
  while c do
    if rawget(c, "GetText") then return true end
    local mt = getmetatable(c)
    c = mt and mt.__index
  end
  return false
end
local function textOf(f) return hasGetText(f) and f:GetText() or nil end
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
local function shiftClick(f, what)
  PG.setMods(true); click(f, what .. " (shift)"); PG.setMods()
end
-- FAL-480: a click on an item row opens the item peek on that item and leaves the page and the shopping lists alone
local function peekOpens(f, itemID, what)
  local w, page0 = A.UI.GetWindow(), A.UI.GetWindow().view.page
  if w.peek and w.peek.frame:IsShown() then w.peek:Close() end
  click(f, what .. " (peek)"); PG.tick(0.2)
  check(w.peek and w.peek.frame:IsShown() and w.peek:Key() == tostring(itemID) and w.view.page == page0,
    "a click on a " .. what .. " should peek at item " .. tostring(itemID))
  if w.peek and w.peek.frame:IsShown() then w.peek:Close() end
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
-- The DE and vendor walks run in wall-clock slices per frame, so a slow machine needs more frames: tick in small steps
-- until no page waits on a walk (bounded), then once more for the pages to repaint.
local function tickWalks()
  for _ = 1, 50 do
    if not A.DEDeals.Pending() then break end
    PG.tick(0.1)
  end
  PG.tick(0.1)
end

checkNoErrors("load")
local win = A.UI.GetWindow()
check(win and win:IsShown(), "standalone window did not open")
tickSeconds(1)
local text = visibleTexts()
check(text:find("Forever Auctionator Ledger", 1, true), "window title not drawn")
check(#PG.drawList() > 100, "draw list suspiciously small: " .. #PG.drawList())

-- helpers for the nav / menus
local view = win.view
do -- pages are built on their first visit, not with the window
  local n = 0
  for _ in pairs(view.pages) do n = n + 1 end
  check(n <= 2 and rawget(view.pages, view.page) ~= nil and rawget(view.pages, "stats") == nil and rawget(view.pages, "settings") == nil,
    "a fresh window should have built only the page it opens on (and the one the boot showed), got " .. n)
end
check(view and view.pages and view.pages.ledger and view.pages.market, "ledger view pages missing")
local function visible(f) return f and f.IsVisible and f:IsVisible() end

-- the text of the page's (?) tooltip on a real hover of dp.helpButton (FAL-486)
local function helpTipOf(dp)
  local hx, hy = dp.helpButton:GetCenter()
  PG.mouseMove(hx + 400, PG.SH - hy + 300); tickSeconds(0.05)
  PG.mouseMove(hx, PG.SH - hy); tickSeconds(0.25)
  local t = visible(GameTooltip) and tipText() or ""
  GameTooltip:Hide()
  return t
end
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
  if key == "goldmaking" then
    if not A.Mode.Pro() then click(view.gob, "enter trading workspace") end
    if label == "Goblinomics" then label = "Plan" end
  elseif key ~= "market" and A.Mode.Pro() then
    click(view.gob, "return to Ledger")
  end
  click(visibleButton(label), "nav " .. label)
  tickSeconds(0.5)
  checkNoErrors("page " .. label)
  check(view.page == key, "nav " .. label .. " did not open page " .. key .. " (page=" .. tostring(view.page) .. ")")
  check(view.pages[key].frame:IsShown(), "page frame " .. key .. " hidden")
end

-- FAL-341: at the smallest window and the normal text size, Stats > Capital's per-character list shows its money and
-- day cells whole for a character holding over a thousand gold of stock (the potion batch in playground/data/world.lua)
-- whose stock takes over 100 days to turn. Run in this process's locale below (Capital) and, through `--capital`
-- child runs from tests/ui_layout.lua, in every locale the toc loads: ruRU's day unit is the widest.
local function capitalCharsWhole(where)
  local Sk, pro = A.UI.Skin, A.Mode.Pro()
  local w0, h0 = win:GetSize()
  local page0 = view.page
  if not pro then click(view.gob, where .. ": enter trading workspace"); tickSeconds(0.3) end
  win:SetSize(840, 498); Sk.ApplyTextSize(0); tickSeconds(0.3)
  if visible(view.tradeTabs.stats) then click(view.tradeTabs.stats, where .. ": Stats tab")
  else click(menuEntry(openMenu(view.tradeFlow.more, where .. ": More"), A.L["Stats"]), where .. ": More > Stats") end -- folded
  tickSeconds(0.3)
  local sp = view.pages.stats
  click(sp.rows.capital, where .. ": Stats > Capital"); tickSeconds(0.3); checkNoErrors(where .. ": Stats > Capital")
  local list = sp.sections.capital.charList
  local big, slow = false, false
  for _, r in ipairs(list.rows or {}) do
    big = big or math.abs(r.value) >= 1000 * 10000
    slow = slow or (r.turnDays or 0) >= 100
  end
  check(big and slow, where .. ": the test needs a character with 1000g of stock and one with over 100 days to turn")
  local shown, cells = 0, { value = true, cost = true, unrealised = true, turnDays = true }
  list.scrollBox:ForEachFrame(function(row)
    if not (row:IsVisible() and row.data) then return end
    shown = shown + 1
    for i, col in ipairs(list.columns) do
      local fs = row.cells[i].fs
      if cells[col.key] and fs:IsVisible() then
        check(not PG.textLayout(fs, fs:GetWidth()).cut, string.format("%s: Capital %s cell %q is cut at 840x498 (%.0f px wide, needs %.0f)",
          where, col.key, fs:GetText() or "", fs:GetWidth(), PG.textLayout(fs).w))
      end
    end
  end)
  check(shown >= 2, where .. ": Capital shows too few characters: " .. shown)
  win:SetSize(w0, h0); tickSeconds(0.3)
  if not pro then click(view.gob, where .. ": return to Ledger"); tickSeconds(0.3) end
  if view.page ~= page0 then A.UI.OpenPage(page0); tickSeconds(0.3) end
end
if arg and arg[1] == "--capital" then
  capitalCharsWhole("Capital in " .. GetLocale())
  checkNoErrors("Capital in " .. GetLocale())
  if #failures > 0 then os.exit(1) end
  say("capital: OK")
  os.exit(0)
end

-- FAL-321: every item row opens the same menu on a right-click. Drives it with real clicks on the row f and the entries, and
-- asserts what the player sees: the entries in order, the shopping list (nothing goes to Auctionator's lists), the Market
-- watch, the search. o.ah: the Auction House is open (the search entry works, else it is greyed out); o.open: also click
-- Open in Market (the window leaves the page).
local function itemMenuRows()
  local es = {}
  if PG.menu and PG.menu:IsShown() then for _, r in ipairs(PG.menu._rows) do if r:IsShown() then es[#es + 1] = r end end end
  return es
end
local function rightClickMenu(f, what)
  if not f then fail("missing row: " .. what); return {} end
  local got = PG.clickFrame(f, 2)
  check(got == f, what .. ": right-click landed on " .. (got and (got._ctype .. "#" .. got._seq) or "nothing"))
  check(PG.menu and PG.menu:IsShown(), what .. ": the right-click did not open a menu")
  return itemMenuRows()
end
local function pickEntry(f, what, text)
  local e = menuEntry(rightClickMenu(f, what .. " (" .. text .. ")"), text)
  check(e, what .. ": the menu lacks \"" .. text .. "\"")
  if e then PG.clickFrame(e) end
  if PG.menu and PG.menu:IsShown() then PG.closeMenu() end
  return e
end
-- FAL-500: a stand-in Polestar whose guide builder is `build(kind, id)`; calls.build, calls.reg and calls.set note what
-- the Ledger asked. Set Polestar = nil to take it away.
local GUIDE_ME = "Guide me to its source (Polestar)"
local function polestarStub(build)
  local calls = {}
  Polestar = { API = { version = 1 },
    Lookup = { BuildGuide = function(kind, id) calls.build = { kind, id }; return build(kind, id) end },
    RegisterGuide = function(g) calls.reg = g; return true end,
    Engine = { SetGuide = function(id) calls.set = id; return true end } }
  return calls
end
local function chatFrom(n)
  local out = {}
  for i = n + 1, #PG.chat do out[#out + 1] = PG.chat[i]; PG.chatSeen = PG.chatSeen or {}; PG.chatSeen[PG.chat[i]] = true end
  return table.concat(out, "\n")
end
local function zoneName0(z) return (z and z ~= "") and z or "Unknown zone" end
local function checkItemMenu(f, what, itemID, o)
  o = o or {}
  o.ah = A.UI.AHOpen() -- the search entry follows the real state of the Auction House
  local name = A.Market.NameOf(itemID)
  local api = Auctionator.API.v1
  local db = A.DB.Get()
  local function watched() return A.UI.ItemWatched(itemID) end
  local function copy(v) if type(v) ~= "table" then return v end local c = {} for k, x in pairs(v) do c[k] = copy(x) end return c end
  local groups0 = copy(A.UI.Settings().watchGroups) -- pinning an item on an empty watchlist seeds the default list; leave no trace
  local w0 = watched()
  check(not A.Shopping.Has(db, itemID), what .. ": the item should start off the shopping list")
  -- the entries, in order: shopping list, Watchlist, search, Open in Market, then Keep / Ignore; no Snipe entry
  local es = rightClickMenu(f, what)
  local want = { "Add to Ledger Shopping list", w0 and "Remove from Watchlist" or "Add to Watchlist", o.ah and "Search on the AH now" or "Search on the AH now (AH closed)", "Open in Market" }
  local last = 0
  for _, w in ipairs(want) do
    local at
    for i, r in ipairs(es) do if r.txt:GetText() == w then at = i end end
    check(at, what .. ": the menu lacks \"" .. w .. "\"")
    if at then check(at > last, what .. ": \"" .. w .. "\" is out of order"); last = at end
  end
  local keepAt, ignoreAt
  for i, r in ipairs(es) do
    if r.txt:GetText() == "Keep this item" then keepAt = i elseif r.txt:GetText() == "Ignore this item" then ignoreAt = i end
  end
  check(keepAt and ignoreAt and keepAt > last and ignoreAt > keepAt, what .. ": Keep and Ignore should close the menu, after the item entries")
  check(not menuEntry(es, "Snipe it"), what .. ": the menu must not offer Snipe it")
  if not o.ah then -- greyed out: a click on it does nothing and the menu stays
    local search = menuEntry(es, want[3])
    if search then
      local sent = false
      local old = api.MultiSearchExact
      api.MultiSearchExact = function() sent = true end
      PG.clickFrame(search)
      api.MultiSearchExact = old
      check(not sent and PG.menu:IsShown(), what .. ": the greyed-out search entry must do nothing")
    end
  end
  if PG.menu and PG.menu:IsShown() then PG.closeMenu() end
  -- shopping list: add, then the entry says Remove, then remove. Nothing is written to Auctionator's lists: the list is the
  -- Ledger's own, whether the AH is open or not
  local before, created = #PG.chat, 0
  local create = api.CreateShoppingList
  api.CreateShoppingList = function(c, n, s) created = created + 1; return create(c, n, s) end
  pickEntry(f, what, "Add to Ledger Shopping list")
  api.CreateShoppingList = create
  local said = table.concat(PG.chat, "\n", before + 1)
  check(said:find("added to the Ledger Shopping list", 1, true), what .. ": no chat line for the add")
  check(A.Shopping.Has(db, itemID) and created == 0 and PG.data.shoppingLists["Ledger Shopping"] == nil,
    what .. ": Add to Ledger Shopping list must only change the Ledger's list (" .. created .. " Auctionator lists written)")
  check(menuEntry(rightClickMenu(f, what), "Remove from Ledger Shopping list") and not menuEntry(itemMenuRows(), "Add to Ledger Shopping list"), what .. ": the entry should now say Remove")
  PG.closeMenu()
  pickEntry(f, what, "Remove from Ledger Shopping list")
  check(not A.Shopping.Has(db, itemID), what .. ": Remove from Ledger Shopping list left the item on the list")
  -- Watchlist
  if not o.skipWatch then
    local on, off = "Add to Watchlist", "Remove from Watchlist"
    if w0 then on, off = off, on end
    pickEntry(f, what, on)
    check(watched() == not w0, what .. ": \"" .. on .. "\" did not change the Watchlist")
    check(menuEntry(rightClickMenu(f, what), off), what .. ": the entry should now say " .. off)
    PG.closeMenu()
    pickEntry(f, what, off)
    check(watched() == w0, what .. ": \"" .. off .. "\" did not undo it")
  end
  -- search
  if o.ah then
    local searched
    local old = api.MultiSearchExact
    api.MultiSearchExact = function(_, names) searched = names end
    pickEntry(f, what, "Search on the AH now")
    api.MultiSearchExact = old
    check(searched and searched[1] == name, what .. ": Search on the AH now did not search \"" .. tostring(name) .. "\"")
    -- without Auctionator's search the chat gives the reason alone, no Lua file and line
    api.MultiSearchExact = nil
    local n = #PG.chat
    pickEntry(f, what, "Search on the AH now")
    api.MultiSearchExact = old
    local said = table.concat(PG.chat, "\n", n + 1)
    check(said:find("can't search the AH: Auctionator search is not available", 1, true) and not said:find(".lua:", 1, true),
      what .. ": a search Auctionator cannot run should say why without a file position: " .. said)
  end
  if o.open then
    pickEntry(f, what, "Open in Market")
    tickSeconds(0.5)
    check(win:IsShown() and view.page == "market" and view.pages.market.sel == tostring(itemID), what .. ": Open in Market did not select the item on the Market page")
  end
  A.UI.Settings().watchGroups = groups0
  A.Data.Changed()
  checkNoErrors(what .. " item menu")
end

-- The Ledger nav has eight tabs, Farming after Activity, Crates and Helpers between Market and Bags; trading navigation is separate.
do
  local order, last = { "ledger", "activity", "farming", "market", "crates", "helpers", "bags", "stats" }, -1
  for _, key in ipairs(order) do
    local tab = view.tabs[key]
    check(tab, "nav tab " .. key .. " missing")
    local l = tab and tab:GetRect()
    check(l and l > last, "nav tab " .. key .. " is out of order")
    last = l or last
  end
  check(not view.tabs.items and not view.tabs.deals and not view.pages.items and not view.pages.deals, "Items and Deals pages should be gone")
end

-- FAL-285 / FAL-71: the Farming tab through clicks: the Gathering view (tiles, a place row selects, only the arrow opens
-- it, a subzone row, the detail tabs, a gather kind chip), then Mobs & Drops (a mob row, its Runs, an item of its loot, Find
-- loot with the Classic data)
do
  local savedRange = A.UI.Settings().range
  A.UI.SetRange("all"); A.UI.ChangedNow()
  goTo("Farming", "farming")
  local fp = view.pages.farming
  check(fp.view == "gathering", "Farming should open on Gathering")
  local t = visibleTexts()
  for _, s in ipairs({ "GATHERS", "VALUE GOT", "Gold per hour", "Best place", "WHERE", "Items got", "Trips", "What to gather" }) do
    check(t:find(s, 1, true), "Farming Gathering should show " .. s)
  end
  check(#fp.places.rows > 0 or (fp.places.data and #fp.places.data > 0) or rowWhere(function(d) return d.place ~= nil end),
    "the playground's loot should list gathering places")
  local zrow = rowWhere(function(d) return d.place ~= nil and not d.sub and #d.place.subs > 0 end)
  check(zrow, "a zone row with subzones")
  if zrow then
    local zone = zrow._pgData.place.zone
    click(zrow, "zone row"); tickSeconds(0.2)
    check(fp.sel and fp.sel.zone == zone and fp.sel.sub == nil, "a row click selects the zone")
    check(not fp.open[zone], "a row click does not open the zone")
    check((fp.detailTitle:GetText() or ""):find(zone, 1, true), "the detail names the selected zone")
    local arrow
    for _, e in ipairs(PG.frameOrder()) do
      local f = e.f
      if f._cname == "Button" and f._fs and f._fs:GetText() == "+" and visible(f) and f:GetParent() and f:GetParent():GetParent() == zrow then arrow = f end
    end
    click(arrow, "zone arrow"); tickSeconds(0.2)
    check(fp.open[zone] == true, "the arrow opens the zone")
    local srow = rowWhere(function(d) return d.sub == true and d.place.zone == zone end)
    check(srow, "the open zone lists its subzones")
    if srow then
      local sub = srow._pgData.place.subzone
      click(srow, "subzone row"); tickSeconds(0.2)
      check(fp.sel.sub == sub, "a subzone row selects the subzone")
      check(visibleTexts():find("ITEM", 1, true), "a subzone's figures name its item")
      do -- FAL-377: after a click, the arrow keys and Enter walk the places; Escape gives the keys back
        local function key(k) fp.frame:GetScript("OnKeyDown")(fp.frame, k); tickSeconds(0.05) end
        local function at()
          for i, r in ipairs(fp.places.rows) do
            if r.place.zone == fp.sel.zone and (r.sub and r.place.subzone or nil) == fp.sel.sub then return i end
          end
        end
        local cx, cy = fp.frame:GetCenter()
        PG.mouseMove(cx, PG.SH - cy)
        key("LEFT")
        check(fp.sel.zone == zone and fp.sel.sub == nil and fp.open[zone], "Left on a subzone selects its zone, still open")
        key("LEFT")
        check(not fp.open[zone] and fp.sel.zone == zone, "Left on an open zone closes it")
        key("RIGHT")
        check(fp.open[zone] == true, "Right opens the zone")
        key("ENTER")
        check(not fp.open[zone], "Enter closes it")
        local i = at()
        key("DOWN")
        local want = fp.places.rows[math.min(#fp.places.rows, i + 1)]
        check(fp.sel.zone == want.place.zone and at() == math.min(#fp.places.rows, i + 1), "Down selects the next place")
        key("UP")
        check(fp.sel.zone == zone, "Up steps back")
        for _ = 1, #fp.places.rows + 2 do key("UP") end
        check(at() == 1, "Up at the first place stays on it")
        key("ESCAPE"); key("DOWN")
        check(at() == 1, "after Escape the keys go to the game")
        tickSeconds(0.2)
        checkNoErrors("farming place keys")
      end
    end
    click(visibleButton("Trips"), "Trips tab"); tickSeconds(0.2)
    check(fp.detailLists.trips.frame:IsShown() and not fp.detailLists.items.frame:IsShown(), "the Trips tab shows the trips")
    click(visibleButton("What to gather"), "What to gather tab"); tickSeconds(0.2)
    check(fp.detailLists.what.frame:IsShown(), "the What to gather tab shows its list")
    do -- FAL-454: a 7d trend and a confidence on each row, the reasons in the tooltip, low confidence dimmed and not hidden
      local wl0 = fp.detailLists.what
      local idx = {}
      for i, col in ipairs(wl0.columns) do idx[col.key] = i end
      check(idx.trend and idx.conf and not wl0.off[idx.conf] and visibleTexts():upper():find("CONFIDENCE", 1, true), "What to gather has a Confidence column")
      check(wl0.off[idx.perDay] == false or wl0.off[idx.trend] == true, "7d gives way before Sold/day when the pane is narrow")
      local wide0 = { win:GetSize() }
      win:SetSize(1300, 700); tickSeconds(0.3) -- room for every column
      local up = visibleTexts():upper()
      check(not wl0.off[idx.trend] and up:find("7D", 1, true) and up:find("CONFIDENCE", 1, true), "What to gather shows its 7d and Confidence columns")
      local graded, lows = 0, 0
      for _, e in ipairs(PG.frameOrder()) do
        local d = e.f._pgData
        if d and d.itemID and d.conf and visible(e.f) and e.f._parent and e.f._parent._cname == "ScrollBox" then
          graded = graded + 1
          if d.conf == "low" then lows = lows + 1 end
        end
      end
      check(graded > 0, "What to gather grades its rows")
      local crow = rowWhere(function(d) return d.itemID ~= nil and d.conf ~= nil end)
      if crow then
        local d = crow._pgData
        check(d.conf == "high" or d.conf == "medium" or d.conf == "low", "a row's confidence is a level: " .. tostring(d.conf))
        crow:GetScript("OnEnter")(crow)
        local tip = tipText(); GameTooltip:Hide()
        check(tip:find("Confidence", 1, true) and tip:find("days have a price", 1, true) and tip:find("a day", 1, true),
          "a What to gather row's tooltip lists the reasons: " .. tip)
        local dim = A.UI.Skin.Color("x", "dim"):match("^(|c%x+)")
        local colText = {}
        for i, col in ipairs(fp.detailLists.what.columns) do colText[col.key] = crow.cells[i] and crow.cells[i].fs and crow.cells[i].fs:GetText() or nil end
        check(colText.conf and colText.conf:find(A.Util.ConfText(d.conf), 1, true), "the Confidence cell names the level: " .. tostring(colText.conf))
        check(colText.trend ~= nil, "the 7d cell shows a trend or a dash")
        check((d.conf == "low") == ((colText.item or ""):sub(1, #dim) == dim), "only a low-confidence row's name is dimmed")
      end
      -- a low-confidence row is dimmed in every cell but stays listed, the tooltip says why; a high one is not dimmed
      local wl = fp.detailLists.what
      local mk = function(id, name, conf, trend) return { itemID = id, itemName = name, price = 1000, perDay = 4, gold = 4000, trend = trend,
        conf = conf, confRank = conf == "low" and 1 or 3, info = { days = 2, sigma = 0.7, demand = 4, change = trend, checks = {} } } end
      wl:SetRows({ mk(2589, "Linen Cloth", "high", 0.05), mk(2592, "Wool Cloth", "low", -0.12) })
      tickSeconds(0.1)
      local dim = A.UI.Skin.Color("x", "dim"):match("^(|c%x+)")
      local function cellsOf(row)
        local t = {}
        for i, col in ipairs(wl.columns) do t[col.key] = row.cells[i] and row.cells[i].fs and row.cells[i].fs:GetText() or "" end
        return t
      end
      local lowRow = rowWhere(function(d) return d.conf == "low" end)
      local highRow = rowWhere(function(d) return d.conf == "high" end)
      check(lowRow and highRow, "a low and a high confidence row are both listed")
      if lowRow and highRow then
        local lo, hi = cellsOf(lowRow), cellsOf(highRow)
        for _, key in ipairs({ "item", "price", "trend", "gold" }) do
          check(lo[key]:sub(1, #dim) == dim, "a low-confidence row's " .. key .. " cell is dimmed: " .. lo[key])
        end
        check(lo.trend:find("-12%", 1, true), "the 7d cell shows the trend with its sign: " .. lo.trend)
        check(hi.trend:find("+5%", 1, true) and hi.trend:sub(1, #dim) ~= dim, "a high-confidence trend keeps its colour: " .. hi.trend)
        check(hi.item:sub(1, #dim) ~= dim and hi.price:sub(1, #dim) ~= dim, "a high-confidence row is not dimmed")
        lowRow:GetScript("OnEnter")(lowRow)
        local tip = tipText(); GameTooltip:Hide()
        check(tip:find("2 of the last 30 days have a price", 1, true) and tip:find("Volatile price", 1, true) and tip:find("dimmed", 1, true),
          "the low row's tooltip gives the reasons and says it is dimmed: " .. tip)
      end
      fp:RefreshDetail(); tickSeconds(0.1)
      -- the market reads behind 7d and Confidence are made once per item, and again after a scan (History.Stamp) or a new day
      do
        local T, realVal, reads = A.Trust, A.Trust.Valuation, 0
        T.Valuation = function(...) reads = reads + 1; return realVal(...) end
        fp:RefreshDetail(); fp:RefreshDetail()
        local first = reads
        fp:RefreshDetail()
        check(reads == first, "a repeated refresh reads nothing again: " .. first .. " -> " .. reads)
        A.History.Bump(); fp:RefreshDetail()
        check(reads > first, "a new scan makes What to gather read again: " .. first .. " -> " .. reads)
        local afterScan = reads
        fp:RefreshDetail()
        check(reads == afterScan, "and once only")
        local realTime = time
        time = function() return realTime() + 86400 end
        fp:RefreshDetail()
        check(reads > afterScan, "a new day makes it read again: " .. afterScan .. " -> " .. reads)
        time = realTime
        T.Valuation = realVal
        fp:RefreshDetail(); tickSeconds(0.1)
      end
      win:SetSize(wide0[1], wide0[2]); tickSeconds(0.3)
    end
    click(visibleButton("Items got"), "Items got tab"); tickSeconds(0.2)
  end
  -- FAL-378: at the smallest windows, every zone and subzone name shows whole in Where (the column grows to the longest
  -- one; What gives up the room), the row's tooltip names the place whole, and a detail figure (a long best source)
  -- takes a second line above the tabs instead of being cut
  do
    local Sk = A.UI.Skin
    local w0, h0 = win:GetSize()
    local function cut(fs) return fs:IsVisible() and (fs:GetText() or "") ~= "" and PG.textLayout(fs, fs:GetWidth()).cut end
    for _, size in ipairs({ { 960, 588, 0 }, { 840, 498, 2 } }) do
      local tag = string.format("Farming at %dx%d text %d", size[1], size[2], size[3])
      win:SetSize(size[1], size[2]); Sk.ApplyTextSize(size[3]); tickSeconds(0.3)
      for _, p in ipairs(fp:Data().G.places) do if #p.subs > 0 then fp.open[p.zone] = true end end
      fp:RefreshPlaces(); tickSeconds(0.3)
      local where, shown = fp.places.columns, 0
      for i, col in ipairs(where) do if col.key == "where" then where = i end end
      fp.places.scrollBox:ForEachFrame(function(row)
        if not (row:IsVisible() and row.data) then return end
        shown = shown + 1
        local fs = row.cells[where].fs
        check(not cut(fs), string.format("%s: Where %q is cut (%.0f px wide, needs %.0f)", tag, fs:GetText() or "", fs:GetWidth(), PG.textLayout(fs).w))
      end)
      check(shown > 3, tag .. ": too few place rows shown: " .. shown)
      for _, p in ipairs(fp:Data().G.places) do
        fp:Select(p.zone); tickSeconds(0.25)
        for i, s in ipairs(fp.stats) do
          check(not cut(s.value), string.format("%s: %s figure %d %q is cut", tag, p.zone, i, s.value:GetText() or ""))
        end
        local tab = fp.detailTabs.items
        local low = math.huge
        for _, s in ipairs(fp.stats) do if s.value:IsVisible() then low = math.min(low, s.value:GetBottom()) end end
        check(tab:GetTop() <= low, string.format("%s: %s: the detail tabs overlap the figures", tag, p.zone))
      end
    end
    local srow = rowWhere(function(d) return d.sub == true end)
    check(srow, "an open zone lists a subzone row")
    if srow then
      local p = srow._pgData.place
      srow:GetScript("OnEnter")(srow)
      check(visible(GameTooltip) and tipText():find(p.zone .. " \194\187 " .. p.subzone, 1, true), "a subzone row's tooltip names the zone and subzone whole")
      GameTooltip:Hide()
    end
    do -- FAL-506: Guide me there on a place row, only with Polestar's Nav API and a recorded point for the place
      local GUIDE_THERE = "Guide me there (Polestar)"
      local PP, d = A.PlacePoints, A.DB.Get()
      local zonePlace = zrow._pgData.place
      local subPlace = srow and srow._pgData.place
      local function zoneRow() return rowWhere(function(x) return x.place ~= nil and not x.sub and x.place.zone == zonePlace.zone end) end
      local function subRow() return rowWhere(function(x) return x.sub == true and x.place.zone == subPlace.zone and x.place.subzone == subPlace.subzone end) end
      local function menuOf(row, what)
        local es = rightClickMenu(row, what)
        return es
      end
      local sent
      local function nav(taken)
        Polestar = { API = { version = 1 }, Nav = { API = { version = 1, Navigate = function(...) sent = { ... }; return taken end } } }
      end
      d.placePoints = {}
      Polestar = nil
      check(not menuEntry(menuOf(zoneRow(), "zone row"), GUIDE_THERE), "no Polestar: a place row's menu has no Guide me there")
      PG.closeMenu()
      nav(true)
      check(not menuEntry(menuOf(zoneRow(), "zone row (Polestar)"), GUIDE_THERE), "no point for the place: no Guide me there")
      PG.closeMenu()
      PP.Record(d, subPlace.zone, subPlace.subzone, 1429, 0.42, 0.65, NOW)
      sent = nil
      local e = menuEntry(menuOf(subRow(), "subzone row (point)"), GUIDE_THERE)
      check(e, "a subzone with a point offers Guide me there")
      if e then PG.clickFrame(e) end
      if PG.menu and PG.menu:IsShown() then PG.closeMenu() end
      check(sent and sent[1] == "ForeverAuctionatorLedger" and sent[2] == 1429 and sent[3] == 0.42 and sent[4] == 0.65
        and sent[5] == zoneName0(subPlace.zone) .. " \194\187 " .. (subPlace.subzone ~= "" and subPlace.subzone or "No subzone"), "Guide me there sets Polestar's arrow on the point")
      sent = nil
      e = menuEntry(menuOf(zoneRow(), "zone row (a subzone's point)"), GUIDE_THERE)
      check(e, "the zone row offers it from its newest subzone's point")
      if e then PG.clickFrame(e) end
      if PG.menu and PG.menu:IsShown() then PG.closeMenu() end
      check(sent and sent[2] == 1429 and sent[5] == zoneName0(zonePlace.zone), "...titled with the zone")
      nav(false)
      local n = #PG.chat
      e = menuEntry(menuOf(zoneRow(), "zone row (refused)"), GUIDE_THERE)
      if e then PG.clickFrame(e) end
      if PG.menu and PG.menu:IsShown() then PG.closeMenu() end
      check(chatFrom(n):find("Polestar would not set its arrow", 1, true), "an arrow Polestar refuses says so in chat")
      Polestar = { API = { version = 1 }, Nav = { API = { version = 2, Navigate = function() sent = true end } } }
      check(not menuEntry(menuOf(zoneRow(), "zone row (Nav v2)"), GUIDE_THERE), "another Nav API version: no Guide me there")
      PG.closeMenu()
      Polestar, d.placePoints = nil, {}
      checkNoErrors("farming guide me there")
    end
    -- a long place name at the smallest window and the normal text size: Where shows it whole and the other columns
    -- keep their text (Each, then From, hides rather than cut: the list's dropAnySize); What, the item, abbreviates by design
    win:SetSize(840, 498); Sk.ApplyTextSize(0); tickSeconds(0.3)
    local longSub
    for _, p in ipairs(fp:Data().G.places) do
      if #p.subs > 0 then fp.open[p.zone] = true; longSub = longSub or p.subs[1] end
    end
    local was = longSub.subzone
    longSub.subzone = "The Temple of Atal'Hakkar"
    fp:RefreshPlaces(); tickSeconds(0.3)
    local rows = 0
    fp.places.scrollBox:ForEachFrame(function(row)
      if not (row:IsVisible() and row.data) then return end
      rows = rows + 1
      for i, col in ipairs(fp.places.columns) do
        local fs = col.key ~= "what" and row.cells[i] and (row.cells[i].fs or row.cells[i].btn and row.cells[i].btn.fs)
        if fs then check(not cut(fs), string.format("Farming at 840x498, long place: %s %q is cut", col.key, fs:GetText() or "")) end
      end
    end)
    check(rows > 3, "Farming at 840x498, long place: too few place rows shown: " .. rows)
    longSub.subzone = was
    fp.open = {}
    win:SetSize(w0, h0); Sk.ApplyTextSize(0); tickSeconds(0.3)
    fp:RefreshPlaces(); tickSeconds(0.25)
  end
  click(visibleButton("Mining"), "Mining chip"); tickSeconds(0.2)
  check(fp.kind == "ore", "the Mining chip picks ore")
  for _, p in ipairs(fp:Data().G.places) do check(p.kinds.ore == p.gathers, "Mining shows only ore gathers, " .. p.zone) end
  click(visibleButton("All"), "All chip"); tickSeconds(0.2)
  check(fp.kind == nil, "All shows every gather kind")
  checkNoErrors("farming gathering")

  click(visibleButton("Mobs & Drops"), "Mobs & Drops view"); tickSeconds(0.3)
  check(fp.view == "mobs" and A.DB.Get().settings.farmingView == "mobs", "the Mobs & Drops view is shown and remembered")
  t = visibleTexts()
  for _, s in ipairs({ "LOOTED", "COIN", "Gold per hour", "Best mob", "Where to farm", "Find loot", "Open world", "Loot", "Runs" }) do
    check(t:find(s, 1, true), "Mobs & Drops should show " .. s)
  end
  check(not visible(fp.kindChips.all), "the gather chips hide in Mobs & Drops")
  check(not t:find("DROP FINDER", 1, true) and not t:find("Near my level", 1, true), "the Drop finder and Near my level are gone")
  local function byName0(list, n) for _, m in ipairs(list) do if m.name == n then return m end end end
  local list0 = fp:MobList()
  check(#list0 > 1, "the playground's mob loot should list mobs")
  local totals = A.Farming.MobTotals(list0)
  check(fp.pick and fp.pick.kind == "mob" and byName0(list0, fp.pick.name), "a mob is picked at first")
  if totals.best then check(fp.pick.name == totals.best.name, "the best mob is picked at first") end
  click(fp.worldChip, "Open world chip"); tickSeconds(0.2)
  check(rowWhere(function(d) return d.mob ~= nil and d.kills ~= nil and d.mob.inst end) == nil, "Open world hides instance mobs")
  click(fp.worldChip, "Open world chip again"); tickSeconds(0.2)
  -- a mob row picks that mob: the detail names it and shows its figures
  local want
  for _, m in ipairs(list0) do if m.name ~= fp.pick.name and next(m.drops) then want = m break end end
  check(want, "a second mob with drops to pick")
  if want then
    fp.mobs:ScrollTo(function(d) return d.mob == want or d.mob.name == want.name end)
    local mrow = rowWhere(function(d) return d.mob ~= nil and d.mob.name == want.name end)
    click(mrow, "mob row"); tickSeconds(0.2)
    check(fp.pick.kind == "mob" and fp.pick.name == want.name, "a mob row picks the mob")
    check((fp.mobHead.title:GetText() or ""):find(want.name, 1, true), "the detail names the picked mob")
    check(fp.mobHead.stats[1].label:GetText() == "KILLS" and (fp.mobHead.stats[1].value:GetText() or ""):find(tostring(want.kills), 1, true),
      "the detail shows the mob's kills")
    check(fp.mobLoot.frame:IsShown() and not fp.runs.frame:IsShown() and not fp.itemDrops.frame:IsShown(), "a mob opens on its Loot tab")
    check(rowWhere(function(d) return d.itemID ~= nil and d.n ~= nil end), "the mob's loot lists its items with their rate")
    -- Runs tab
    click(visibleButton("Runs"), "Runs tab"); tickSeconds(0.2)
    check(fp.runs.frame:IsShown() and not fp.mobLoot.frame:IsShown(), "the Runs tab shows the runs")
    check(#fp.runs.rows == #want.runs and #want.runs > 0, "one row per run of the mob")
    check(rowWhere(function(d) return d.start ~= nil and d.gph ~= nil end), "a run row shows when, value and gold per hour")
    click(visibleButton("Loot"), "Loot tab"); tickSeconds(0.2)
    check(fp.mobLoot.frame:IsShown(), "the Loot tab is back")
    -- an item of its loot picks the item: who dropped it
    local irow = rowWhere(function(d) return d.itemID ~= nil and d.n ~= nil end)
    local id = irow and irow._pgData.itemID
    click(irow, "item row in the mob's loot"); tickSeconds(0.2)
    check(fp.pick.kind == "item" and fp.pick.id == id, "an item row picks the item")
    check(fp.itemDrops.frame:IsShown() and not fp.mobLoot.frame:IsShown() and not visible(fp.mobTabs.loot), "an item shows who drops it, without the mob tabs")
    local who = {}
    for _, r in ipairs(fp.itemDrops.rows) do if r.mob then who[#who + 1] = r.mob.name end end
    check(#who > 0, "the item's detail lists the mobs that dropped it")
    local seen = false
    for _, n in ipairs(who) do if n == want.name then seen = true end end
    check(seen, "the mob we came from drops it")
    check(fp.mobHead.stats[1].label:GetText() == "LOOTED" and visibleTexts():find("BEST PER KILL", 1, true), "the item's figures show")
    local drow = rowWhere(function(d) return d.mob ~= nil and d.n ~= nil and d.mob.name == want.name end)
    click(drow, "mob row in the item's detail"); tickSeconds(0.2)
    check(fp.pick.kind == "mob" and fp.pick.name == want.name and fp.mobLoot.frame:IsShown(), "a mob row of an item picks the mob")
    -- Find loot: a search keeps the looted items whose name holds it
    local name = fp.mobLoot.rows[1].itemName
    check(name, "an item name to search")
    local q = name:sub(1, 4):lower()
    fp.searchBox:SetText(q); tickSeconds(0.3)
    local nrows = 0
    for _, r in ipairs(fp.loot.rows) do
      if r.itemID then nrows = nrows + 1; check((r.itemName or ""):lower():find(q, 1, true), "Find loot lists only items matching " .. q .. ", got " .. tostring(r.itemName)) end
    end
    check(nrows > 0, "the search finds the looted item")
    fp.searchBox:SetText("zzzz-no-such-item"); tickSeconds(0.3)
    check(#fp.loot.rows == 0 and visibleTexts():find("No loot matches", 1, true), "an unknown item shows the no-match text")
    -- the Classic data lists what you never looted, under its own header
    local oldDS = A.DropSources
    local NEVER = { id = 987654, name = "Staff of Zzyzx" }
    A.DropSources = {
      Data = function() return {} end,
      Search = function(query, limit)
        local out = {}
        if NEVER.name:lower():find(query:lower(), 1, true) then out[1] = NEVER.id end
        if name:lower():find(query:lower(), 1, true) then out[#out + 1] = irow._pgData.itemID end
        return out
      end,
      Name = function(i) return i == NEVER.id and NEVER.name or nil end,
      ForItem = function(i)
        if i ~= NEVER.id then return nil end
        return { mobs = { { name = "Crystal Spine Basilisk", pct = 0.02, minLevel = 38, maxLevel = 39, zone = "Stranglethorn Vale" } },
          world = { mobs = 123, minLevel = 27, maxLevel = 37 } }
      end }
    fp.searchBox:SetText("zzyzx"); tickSeconds(0.3)
    check(visibleTexts():find("NOT LOOTED YET - CLASSIC DATA", 1, true), "a never-looted match sits under the Classic header")
    for _, r in ipairs(fp.loot.rows) do check(r.span or r.classic, "no looted item matches that name") end
    local crow = fp.loot:ScrollTo(function(d) return d.classic == true and d.itemID == NEVER.id end)
    crow = rowWhere(function(d) return d.classic == true and d.itemID == NEVER.id end)
    click(crow, "Classic item row"); tickSeconds(0.2)
    check(fp.pick.kind == "item" and fp.pick.id == NEVER.id, "the Classic row picks the item")
    check((fp.mobHead.title:GetText() or "") == NEVER.name, "the detail names the never-looted item")
    check(fp.mobHead.stats[1].value:GetText() == "never", "you never looted it")
    t = visibleTexts()
    for _, s in ipairs({ "CLASSIC DROP DATA", "Crystal Spine Basilisk", "0.02%", "Lvl 38-39", "World drop: 123 mobs, level 27-37" }) do
      check(t:find(s, 1, true), "the Classic rows should show " .. s)
    end
    local zoned = false
    for _, r in ipairs(fp.itemDrops.rows) do if r.classic and r.zone == "Stranglethorn Vale" then zoned = true end end
    check(zoned, "the Classic row carries its zone for a wide enough list")
    -- a search that matches an item you looted lists it once, with your numbers, not under the Classic header
    fp.searchBox:SetText(q); tickSeconds(0.3)
    local dup = 0
    for _, r in ipairs(fp.loot.rows) do if r.itemID == irow._pgData.itemID then dup = dup + 1 end end
    check(dup == 1, "an item you looted is listed once")
    A.DropSources = nil
    fp.searchBox:SetText("zzyzx"); tickSeconds(0.3)
    check(not visibleTexts():find("NOT LOOTED YET", 1, true), "without the Classic data the section is hidden")
    A.DropSources = oldDS
  end
  fp.searchBox:SetText(""); tickSeconds(0.2)
  do -- FAL-400: Farming names the character and its visible chip, not the AH pick
    click(menuEntry(openMenu(view.filters, "Farming filters"), "Blackwater"), "pick Blackwater for Farming")
    check(A.UI.state.ah == "blackwater", "Blackwater should be active before checking Farming hints")
    A.UI.state.char = "Nobody-Nowhere"; A.UI.ChangedNow()
    click(visibleButton("Gathering"), "Gathering view (filtered)")
    click(visibleButton("Mining"), "Mining chip (filtered)"); fp:Refresh()
    local text = fp.places.empty:GetText() or ""
    check(visible(fp.places.empty) and text:find("\nFilters: Nobody-Nowhere, Mining", 1, true)
      and not text:find("Blackwater", 1, true), "empty Gathering names its character and Mining, not Blackwater: " .. text)
    click(visibleButton("Mobs & Drops"), "Mobs & Drops view (filtered)")
    click(fp.worldChip, "Open world chip (filtered)"); fp:Refresh()
    text = fp.mobs.empty:GetText() or ""
    check(visible(fp.mobs.empty) and text:find("\nFilters: Nobody-Nowhere, Open world", 1, true)
      and not text:find("Blackwater", 1, true) and not text:find("Mining", 1, true),
      "empty Mobs & Drops names its character and Open world, not the AH or gather kind: " .. text)
    click(fp.worldChip, "clear Open world chip")
    click(visibleButton("Gathering"), "Gathering view to clear Mining")
    click(visibleButton("All"), "clear Mining chip")
    click(menuEntry(openMenu(view.filters, "Farming filters again"), "All available"), "clear Farming AH pick")
    A.UI.state.char = nil; A.UI.ChangedNow()
    click(visibleButton("Mobs & Drops"), "Mobs & Drops view (unfiltered)"); tickSeconds(0.05)
  end
  click(visibleButton("Gathering"), "Gathering view"); tickSeconds(0.2)
  check(fp.view == "gathering" and A.DB.Get().settings.farmingView == nil, "back on Gathering, the default view is not stored")
  checkNoErrors("farming mobs")
  do -- Materials (FAL-441): every material the price database knows, a kind picked, Add to Watchlist, the groups in Market
    local sset, Sk = A.DB.Get().settings, A.UI.Skin
    local function copy(v) if type(v) ~= "table" then return v end local c = {} for k, x in pairs(v) do c[k] = copy(x) end return c end
    local groups0, gview0 = copy(sset.watchGroups), sset.farmingView
    click(visibleButton("Materials"), "Materials view"); tickSeconds(0.3)
    check(fp.view == "materials" and sset.farmingView == "materials", "the Materials view is shown and remembered")
    check(visible(fp.materialsView), "the Materials list is shown")
    local all = fp.mRows
    check(all and #all > 0, "Materials lists the materials in the price database")
    local kinds = {}
    for _, r in ipairs(all or {}) do kinds[r.kind] = (kinds[r.kind] or 0) + 1 end
    check(kinds.herb and kinds.ore, "the dummy prices hold herbs and ore")
    check(visibleTexts():upper():find("PER DAY", 1, true) and visibleTexts():upper():find("VS MARKET", 1, true), "Materials shows its columns")
    do -- FAL-454: a 7d trend and a confidence on each material, the reasons in the tooltip, a sort by confidence
      local up = visibleTexts():upper()
      check(up:find("7D", 1, true) and up:find("CONFIDENCE", 1, true), "Materials shows its 7d and Confidence columns")
      local graded = 0
      for _, r in ipairs(all) do
        check(r.conf == "high" or r.conf == "medium" or r.conf == "low", "every material has a confidence level: " .. tostring(r.conf))
        check(r.confRank == (r.conf == "high" and 3 or r.conf == "medium" and 2 or 1), "and its rank")
        if r.trend ~= nil then graded = graded + 1; check(type(r.trend) == "number", "a trend is a fraction") end
      end
      check(graded > 0, "some materials have a 7-day trend in the dummy prices")
      local crow = rowWhere(function(d) return d.itemID ~= nil and d.conf ~= nil end)
      check(crow, "a material row is shown")
      if crow then
        crow:GetScript("OnEnter")(crow)
        local tip = tipText(); GameTooltip:Hide()
        check(tip:find("Confidence", 1, true) and tip:find("days have a price", 1, true), "a Materials row's tooltip lists the reasons: " .. tip)
      end
      for i, col in ipairs(fp.materials.columns) do
        if col.key == "conf" then
          click(fp.materials.headers[i], "Confidence header"); tickSeconds(0.2)
          check(fp.materials.sortKey == "conf", "the Confidence header sorts the list")
          local up_, down_ = true, true
          for k = 2, #fp.mRows do
            if fp.mRows[k].confRank > fp.mRows[k - 1].confRank then down_ = false end
            if fp.mRows[k].confRank < fp.mRows[k - 1].confRank then up_ = false end
          end
          check(up_ or down_, "the list is in order of confidence")
          for j, c2 in ipairs(fp.materials.columns) do
            if c2.key == "gold" then click(fp.materials.headers[j], "Per day header"); tickSeconds(0.2) end
          end
          check(fp.materials.sortKey == "gold", "back to the gold a day order")
        end
      end
    end
    check(fp.materialNote:GetText():find(tostring(#all) .. " items", 1, true), "the note counts the items: " .. tostring(fp.materialNote:GetText()))
    do -- FAL-480: a click on a Materials row peeks at the item
      local mrow = rowWhere(function(d) return d.itemID ~= nil and d.span == nil end)
      check(mrow, "no Materials row to click")
      if mrow then peekOpens(mrow, mrow.data.itemID, "Materials row") end
    end
    -- a kind chip only filters
    local cache0 = fp.mat
    click(visibleButton("Herbs"), "Herbs chip"); tickSeconds(0.3)
    check(fp.mkind == "herb" and #fp.mRows == kinds.herb, "the Herbs chip lists the herbs only")
    for _, r in ipairs(fp.mRows) do if r.kind ~= "herb" then fail("a " .. r.kind .. " in the herbs") end end
    check(fp.mat == cache0, "picking a kind does not rebuild the list")
    -- Add to Watchlist: one group per kind, once
    local n = #fp.mRows
    click(fp.watchButton, "Add to Watchlist"); tickSeconds(0.3)
    local gid = A.Watch.Find(sset, "Herbs")
    check(gid, "Add to Watchlist made the Herbs group")
    local items = gid and A.Watch.Items(sset, gid) or {}
    check(#items > 0 and #items <= n, "the Herbs group holds the herbs listed: " .. #items .. " of " .. n)
    check(visibleTexts():find("new in Market", 1, true), "the note says what was added")
    click(fp.watchButton, "Add to Watchlist again"); tickSeconds(0.3)
    local groupsN = #A.Watch.Groups(sset)
    check(#A.Watch.Items(sset, A.Watch.Find(sset, "Herbs")) == #items, "pressing again adds nothing")
    check(visibleTexts():find("Already watched", 1, true), "the note says it is all watched")
    click(fp.watchButton, "Add to Watchlist a third time"); tickSeconds(0.3)
    check(#A.Watch.Groups(sset) == groupsN, "no second group")
    -- the note belongs to the list it was made on: a view change clears it
    click(visibleButton("Gathering"), "Gathering view"); click(visibleButton("Materials"), "Materials view again"); tickSeconds(0.3)
    check(not visibleTexts():find("Already watched", 1, true) and fp.materialNote:GetText():find("items", 1, true), "the note counts the items again after a view change")
    -- Type sorts by the label it shows
    local labels = { herb = "Herbs", ore = "Mining", skin = "Skinning", cloth = "Cloth", fish = "Fish & meat", elemental = "Elementals" }
    fp.materials.sortKey, fp.materials.sortAsc = "kind", true; fp:RefreshMaterials()
    local prevLabel = ""
    for _, r in ipairs(fp.mRows) do
      check(labels[r.kind]:lower() >= prevLabel, "Type sorts by the shown label (" .. labels[r.kind] .. " after " .. prevLabel .. ")")
      prevLabel = labels[r.kind]:lower()
    end
    fp.materials.sortKey, fp.materials.sortAsc = "gold", false; fp:RefreshMaterials(); tickSeconds(0.2)
    -- a walk that fails is reported, and the next refresh walks again
    do
      local H, keys0, handler0 = A.History, A.History.Keys, geterrorhandler
      local reported
      geterrorhandler = function() return function(msg) reported = msg end end
      H.Keys = function() return function() error("walk boom") end end
      fp.matItems, fp.mat = nil, nil
      fp:RefreshMaterials(); tickSeconds(0.3)
      H.Keys, geterrorhandler = keys0, handler0
      check(reported and tostring(reported):find("walk boom", 1, true), "a failed walk of the price keys is reported")
      check(not fp.matBuild and not fp.matItems, "and leaves no walk running or list kept")
      fp:RefreshMaterials(); tickSeconds(0.3)
      check(fp.matItems and #fp.mRows > 0, "the next refresh walks again and lists the materials")
    end
    -- Market off: Add to Watchlist has nothing to put the items in
    A.Modules.Set("market", false); fp:Refresh(); tickSeconds(0.3)
    check(not visible(fp.watchButton) and not visibleButton("Add to Watchlist"), "Add to Watchlist is hidden while the Market module is off")
    local nGroups = #A.Watch.Groups(sset)
    fp:WatchMaterials()
    check(#A.Watch.Groups(sset) == nGroups and #A.Watch.Items(sset, gid) == #items, "and does nothing")
    A.Modules.Set("market", true); fp:Refresh(); tickSeconds(0.3)
    check(visible(fp.watchButton), "Add to Watchlist is back with Market")
    -- the group is in Market
    goTo("Market", "market")
    local mv = view.pages.market
    mv:Refresh(); tickSeconds(0.3)
    local row = rowWhere(function(d) return d.id == gid and d.name == "Herbs" and d.count == #items end)
    check(row, "the Herbs group is listed in Market with its items")
    checkNoErrors("farming materials watch")
    goTo("Farming", "farming")
    check(fp.view == "materials", "Farming reopens on Materials")
    -- layout: the window at its smallest with the largest text, every skin
    local w0, h0 = win:GetWidth(), win:GetHeight()
    click(visibleButton("All"), "All chip"); tickSeconds(0.2)
    for _, cell in ipairs({ { 960, 588, 0 }, { 840, 498, 4 } }) do
      win:SetSize(cell[1], cell[2]); Sk.ApplyTextSize(cell[3])
      for _, skin in ipairs({ "blizzard", "stone", "terminal" }) do
        Sk.SetTheme(skin); tickSeconds(0.3)
        local where = skin .. " " .. cell[1] .. "x" .. cell[2] .. " Materials"
        local fx, fy, fw, fh = fp.frame:GetLeft(), fp.frame:GetBottom(), fp.frame:GetWidth(), fp.frame:GetHeight()
        local lst = fp.materials.frame
        check(lst:GetLeft() >= fx - 0.5 and lst:GetRight() <= fx + fw + 0.5 and lst:GetBottom() >= fy - 0.5, where .. ": the list is inside the page")
        local wb, nb = fp.watchButton, fp.materialNote
        check(wb:GetRight() <= fx + fw + 0.5, where .. ": Add to Watchlist is inside the page")
        check(nb:GetRight() <= wb:GetLeft() + 0.5, where .. ": the note stays left of Add to Watchlist")
        check(nb:GetBottom() >= lst:GetTop() - 0.5, where .. ": the note runs over the list")
        local prev
        for _, k in ipairs({ "all", "herb", "ore", "skin", "cloth", "fish", "elemental" }) do
          local b = fp.materialChips[k]
          if prev and b:IsShown() and prev:IsShown() and math.abs(b:GetTop() - prev:GetTop()) < 2 then
            check(b:GetLeft() >= prev:GetRight() - 0.5, where .. ": chips overlap")
          end
          if b:IsShown() then check(b:GetRight() <= fx + fw + 0.5 and b:GetLeft() >= fx - 0.5, where .. ": a chip leaves the page") end
          prev = b
        end
        -- FAL-454: the new columns fit: every shown header is inside the list, none overlaps the next, and the
        -- Item column keeps room for a name; at the smallest window the droppable columns give way instead
        local shownH = {}
        for i, col in ipairs(fp.materials.columns) do
          if not fp.materials.off[i] then shownH[#shownH + 1] = { key = col.key, b = fp.materials.headers[i] } end
        end
        local pv
        for _, h in ipairs(shownH) do
          check(h.b:GetLeft() >= lst:GetLeft() - 0.5 and h.b:GetRight() <= lst:GetRight() + 0.5, where .. ": the " .. h.key .. " header leaves the list")
          if pv then check(h.b:GetLeft() >= pv.b:GetRight() - 0.5, where .. ": the " .. h.key .. " header overlaps " .. pv.key) end
          if h.key == "item" then check(h.b:GetWidth() >= 100, where .. ": the Item column is squeezed to " .. h.b:GetWidth()) end
          pv = h
        end
        check(shownH[1] and shownH[1].key == "item" and #shownH >= 4, where .. ": Materials keeps Item and at least three more columns")
        checkNoErrors(where)
      end
    end
    -- What to gather (FAL-454): the same on the detail tab of Gathering, at the smallest window and the largest text
    click(visibleButton("Gathering"), "Gathering for the What tab"); tickSeconds(0.3)
    click(visibleButton("What to gather"), "What to gather tab for layout"); tickSeconds(0.3)
    local wl = fp.detailLists.what
    for _, cell in ipairs({ { 960, 588, 0 }, { 840, 498, 4 } }) do
      win:SetSize(cell[1], cell[2]); Sk.ApplyTextSize(cell[3])
      for _, skin in ipairs({ "blizzard", "stone", "terminal" }) do
        Sk.SetTheme(skin); tickSeconds(0.3)
        local where = skin .. " " .. cell[1] .. "x" .. cell[2] .. " What to gather"
        local pv
        for i, col in ipairs(wl.columns) do
          if not wl.off[i] then
            local b = wl.headers[i]
            check(b:GetLeft() >= wl.frame:GetLeft() - 0.5 and b:GetRight() <= wl.frame:GetRight() + 0.5, where .. ": the " .. col.key .. " header leaves the list")
            if pv then check(b:GetLeft() >= pv:GetRight() - 0.5, where .. ": the " .. col.key .. " header overlaps the one before") end
            if col.key == "item" then check(b:GetWidth() >= 80, where .. ": the Item column is squeezed to " .. b:GetWidth()) end
            pv = b
          end
        end
        check(not wl.off[1] and not wl.off[#wl.columns - 1], where .. ": Item and Per day stay")
        checkNoErrors(where)
      end
    end
    Sk.ApplyTextSize(0); Sk.SetTheme("stone"); win:SetSize(w0, h0); tickSeconds(0.3)
    click(visibleButton("Items got"), "Items got after What layout"); tickSeconds(0.2)
    click(visibleButton("Materials"), "back to Materials"); tickSeconds(0.3)
    Sk.ApplyTextSize(0); Sk.SetTheme("stone"); win:SetSize(w0, h0); tickSeconds(0.3)
    -- clean up: no trace on the watchlist, back on Gathering
    sset.watchGroups = groups0
    fp.mkind, fp.mMsg = nil, nil
    click(visibleButton("Gathering"), "Gathering view after Materials"); tickSeconds(0.3)
    sset.farmingView = gview0
    check(fp.view == "gathering", "back on Gathering")
    A.Data.Changed(); tickSeconds(0.3)
    checkNoErrors("farming materials")
  end
  do -- new records rebuild the shown page at most every few seconds; a pick rebuilds it at once
    A.UI.ChangedNow(); tickSeconds(0.5)
    local c0 = fp.cache
    check(c0 and c0.v == A.Data.version, "a pick rebuilds the Farming data at once")
    A.Data.OtherChanged(); tickSeconds(1)
    check(fp.cache == c0, "a loot pickup does not rebuild the Farming data at once")
    tickSeconds(5)
    check(fp.cache ~= c0 and fp.cache.v == A.Data.version, "the Farming data catches up with new records within a few seconds")
    local c1 = fp.cache
    A.Data.OtherChanged(); tickSeconds(0.5)
    click(visibleButton("Mining"), "Mining chip"); tickSeconds(0.5)
    check(fp.cache ~= c1 and fp.cache.v == A.Data.version, "a gather chip rebuilds at once, new records included")
    click(visibleButton("All"), "All chip"); tickSeconds(0.5)
  end
  do -- /fal farming in Goblinomics mode opens the page with no tab and says it is a Ledger-mode tab
    local oldPrint, printed, wasPro = A.Print, {}, A.Mode.Pro()
    A.Print = function(...) printed[#printed + 1] = table.concat({ ... }, " ") end
    A.Mode.Set(false); tickSeconds(0.3)
    PG.slash("/fal farming"); tickSeconds(0.3)
    local ledgerHint = #printed
    A.Mode.Set(true); tickSeconds(0.3); printed = {}
    PG.slash("/fal farming"); tickSeconds(0.3)
    A.Print = oldPrint
    check(ledgerHint == 0, "/fal farming says nothing in Ledger mode")
    check(view.page == "farming" and visible(fp.frame), "/fal farming opens the Farming page in Goblinomics mode")
    check((printed[1] or ""):find("Ledger tab", 1, true), "/fal farming in Goblinomics mode names it a Ledger tab, got " .. tostring(printed[1]))
    A.Mode.Set(wasPro); tickSeconds(0.3)
  end
  checkNoErrors("farming refresh and slash")
  A.UI.SetRange(savedRange); A.UI.ChangedNow()
  goTo("Ledger", "ledger")
end

-- Simple Ledger home: search, three tiles, net worth | profit curve | sources, recent list to the bottom.
check(view.page == "ledger", "default page should be ledger, got " .. tostring(view.page))
local lp = view.pages.ledger
local t = visibleTexts()
for _, label in ipairs({ "Today", "On the AH", "Profit curve", "AH", "Total",
  "Net worth", "Recent activity", "All activity >", "Search items" }) do
  check(t:find(label, 1, true), "ledger is missing the label " .. label)
end
check(#lp.tiles == 3 and not t:find("This week", 1, true) and not t:find("Next move", 1, true),
  "Simple Ledger shows only its three tiles")
check(not visibleButton("v Details") and not visibleButton("^ Details"), "ledger still has a Details toggle")
do -- AHL-167: every range-dependent header names the range; the chip follows the mode default, the dropdown and the size
  local Sk = A.UI.Skin
  local w0, h0 = win:GetWidth(), win:GetHeight()
  local saved = A.UI.Settings().range
  local function chips(where, longName, short)
    local tx = visibleTexts()
    local function has(head)
      return tx:find(head .. " · " .. longName, 1, true) or tx:find(head .. " · " .. short, 1, true)
    end
    -- a panel's title and its range chip are two font strings: sentence case, the chip small and muted (FAL-460)
    local function titled(panel, ...)
      local ti = panel.title
      local shown = (ti:GetText() or "") .. (ti.chip:GetText() or "")
      for _, head in ipairs({ ... }) do
        if shown == head .. " · " .. longName or shown == head .. " · " .. short then return true end
      end
    end
    check(has("Net"), where .. ": the Net tile does not name the range")
    if lp:Layout() == "detailed" then
      check(has("Next move") or has("Next"), where .. ": the Next move tile does not name the range")
    end
    check(titled(lp.panels[2], "Profit curve", "Profit"), where .. ": the Profit curve does not name the range")
    check(titled(lp.panels[3], "Where gold came from", "Sources"), where .. ": where gold came from does not name the range")
    check(lp.panels[2].title.chip._ahlColor == Sk.C.muted and lp.panels[2].title._ahlColor == Sk.C.label,
      where .. ": a panel title is the label colour with a muted range chip")
  end
  do -- headings side by side shorten together: a later step can be forced
    local fs = { t = "" }
    function fs:SetText(t) self.t = t end
    function fs:GetStringWidth() return #self.t * 7 end
    local W = #"TOP WINNERS · 30d" * 7
    check(A.UI.FitRangeHeader(fs, W, "TOP WINNERS", "30d", "WINNERS") == 2 and fs.t == "TOP WINNERS · 30d", "FitRangeHeader: short chip when the full name is too wide")
    check(A.UI.FitRangeHeader(fs, W, "TOP WINNERS", "30d", "WINNERS", 3) == 3 and fs.t == "WINNERS · 30d", "FitRangeHeader: a forced step shortens the title too")
    check(A.UI.FitRangeHeader(fs, 999, "NET", "30d", nil, 3) == 2 and fs.t == "NET · 30d", "FitRangeHeader: without a short title the chip form is the last step")
  end
  A.UI.Settings().range = nil; view:Refresh(); tickSeconds(0.3)
  chips("Ledger default", "30 days", "30d")
  A.Mode.Set(true); tickSeconds(0.3)
  chips("Goblinomics default", "7 days", "7d")
  A.Mode.Set(false); tickSeconds(0.3)
  click(menuEntry(openMenu(view.rangeDrop, "Ledger range menu"), "90 days"), "Ledger range 90 days")
  tickSeconds(0.3); chips("Ledger picked range", "90 days", "90d")
  win:SetSize(840, 498); Sk.ApplyTextSize(4)
  for _, skin in ipairs({ "blizzard", "stone", "terminal" }) do
    Sk.SetTheme(skin); tickSeconds(0.3)
    chips(skin .. " minimum Ledger window", "90 days", "90d")
    for _, i in ipairs({ 2, 3 }) do
      local tile = lp.tiles[i]
      check(tile.label:GetStringWidth() <= tile:GetWidth() - 20 + 0.5, skin .. ": Ledger tile label is cut off")
    end
  end
  Sk.ApplyTextSize(0); Sk.SetTheme("stone"); win:SetSize(w0, h0)
  A.UI.Settings().range = saved; A.Mode.Set(false); A.Data.Changed(); tickSeconds(0.3)
end
do -- FAL-457/458: a source's colour is its skin's category colour, apart from the gain, loss, accent and AH badge
  -- colours and from the other categories; badges and the KPI accent bar follow a live skin switch
  local Sk = A.UI.Skin
  local function far(a, b) -- RGB distance on the 0-255 scale
    local dr, dg, db = (a[1] - b[1]) * 255, (a[2] - b[2]) * 255, (a[3] - b[3]) * 255
    return math.sqrt(dr * dr + dg * dg + db * db) >= 30
  end
  local function rgbIs(t, c) return t and math.abs(t[1] - c[1]) + math.abs(t[2] - c[2]) + math.abs(t[3] - c[3]) < 0.01 end
  local cats = { "catAh", "catMail", "catTrade", "catQuest", "catVendor", "catLoot", "catSpend", "catOther" }
  local keys = { "ah", "rest" }
  for _, k in ipairs(A.Other.KINDS) do keys[#keys + 1] = k.key end
  local otherBadge
  for _, skin in ipairs(A.UI.Themes.order) do
    Sk.SetTheme(skin); tickSeconds(0.3)
    local C = Sk.C
    for i, tok in ipairs(cats) do
      for _, sem in ipairs({ "green", "red", "gold", "accent", "blue", "orange", "grey" }) do
        check(C[sem] == nil or far(C[tok], C[sem]), skin .. ": " .. tok .. " is too close to " .. sem)
      end
      for j = i + 1, #cats do check(far(C[tok], C[cats[j]]), skin .. ": " .. tok .. " is too close to " .. cats[j]) end
    end
    for _, k in ipairs(keys) do
      local c = Sk.CatColor(k)
      local isCat = false
      for _, tok in ipairs(cats) do if c == C[tok] then isCat = true end end
      check(isCat, skin .. ": source " .. k .. " has no category colour")
    end
    local ahRow, outRow
    for _, r in ipairs(lp.sourceRows) do
      if r:IsShown() and r.d then
        if r.d.key == "ah" then ahRow = r end
        if not outRow and (r.d.out or 0) > 0 and not r.d.excluded then outRow = r end
      end
    end
    check(ahRow and ahRow.catBar._ahlC == C.catAh and ahRow.catEdge._ahlC == C.catAh and rgbIs(ahRow.catBar._color, C.catAh),
      skin .. ": the Auction house bar is not the AH category colour")
    check(outRow and outRow.out:GetText():find("|c" .. Sk.Hex(C.muted), 1, true),
      skin .. ": the Out column of Where gold came from is not muted")
    local ahTile
    for _, tile in ipairs(lp.tiles) do if tile._accent == "catAh" then ahTile = tile end end
    local ax = ahTile and select(4, ahTile.accent:GetPoint(1))
    check(ahTile and rgbIs(ahTile.accent._color, C.catAh) and ax == (Sk.theme.panel and Sk.theme.panel.w or 1),
      skin .. ": the On the AH tile's accent bar is not the AH colour inside the panel border")
    if not otherBadge then
      for _, r in ipairs(lp.recentRows) do
        if not otherBadge and r.badge and A.Other.KIND_NAME[r.badge._kind or ""] then otherBadge = r.badge end
      end
    end
    local kc = otherBadge and Sk.CatColor(otherBadge._kind)
    local bg, edge = otherBadge and otherBadge.bg._color, otherBadge and otherBadge.edge.c1
    if Sk.theme.badge == "outline" then -- Stone, Classic: badgeBg inside a 1 px border in the colour
      check(otherBadge and rgbIs(bg, C.badgeBg) and rgbIs(edge, kc) and (edge[4] or 1) == 1,
        skin .. ": an outlined source badge is not a border in its category colour")
    else -- Terminal, EllesmereUI: a 20% tint of the colour, no border
      check(otherBadge and rgbIs(bg, kc) and math.abs((bg[4] or 1) - 0.2) < 0.01 and edge and (edge[4] or 1) == 0,
        skin .. ": a filled source badge is not a 20% tint of its category colour")
    end
    local tr, tg, tb
    if otherBadge then tr, tg, tb = otherBadge.text:GetTextColor() end
    check(otherBadge and rgbIs({ tr, tg, tb }, kc), skin .. ": a source badge's label is not its category colour")
  end
  Sk.SetTheme("stone"); tickSeconds(0.3)
end
do -- FAL-459: a category bar behind each source's label, as wide as the source's share of the largest in or out
  local rows = {}
  for _, r in ipairs(lp.sourceRows) do
    if r:IsShown() and r.d and r.d.color and not r.d.excluded then rows[#rows + 1] = r end
  end
  check(#rows >= 2, "the sources panel shows two sources with a category bar, got " .. #rows)
  local strict
  for _, r in ipairs(rows) do
    check(r.catBar:IsShown() and r.catEdge:GetWidth() == 2, "a source row lacks its category bar and 2 px edge")
  end
  for _, a in ipairs(rows) do
    for _, b in ipairs(rows) do
      if math.max(a.d.inn, a.d.out) > math.max(b.d.inn, b.d.out) then
        check(a.catBar:GetWidth() >= b.catBar:GetWidth(), "a bigger source should not get a narrower bar: " .. a.d.label .. " vs " .. b.d.label)
        strict = strict or a.catBar:GetWidth() > b.catBar:GetWidth()
      end
    end
  end
  check(strict, "a bigger source should get a wider bar")
  check(not lp.sourceTotal.catBar:IsShown(), "the total row has no category bar")
end
check(not t:find("Open your bags to record net worth", 1, true), "ledger net worth box should list characters when data exists")
do -- net worth columns: cash, the four categories ("?" until a character has a breakdown) and the total, per character and summed
  local tx = visibleTexts()
  for _, h in ipairs({ "CASH", "MATS", "GEAR", "CONS", "OTHER" }) do check(tx:find(h, 1, true), "net worth panel lacks the column " .. h) end
  local function worthRow(char) -- the given character's row, else the first without a breakdown
    for _, e in ipairs(PG.frameOrder()) do
      local d = e.f.d
      if type(d) == "table" and d.char and d.gold and e.f.cells and visible(e.f) and (char and d.char == char or not char and not d.parts) then return e.f end
    end
  end
  local row = worthRow()
  check(row, "no net worth row")
  if row then
    local db, c = A.DB.Get(), row.d.char
    check(row.cells[2]:GetText():find(A.UI.UNKNOWN, 1, true) and not row.cells[2]:GetText():find("?", 1, true),
      "a character without a breakdown should show a dim dash under MATS")
    local newest = 0
    for d in pairs(db.worth[c] or {}) do if d > newest then newest = d end end
    db.inv[c].worth = { t = newest * 86400, mat = 6000000, gear = 3000000, cons = 0, other = 1000000 }
    A.Data.Changed(); tickSeconds(0.5)
    row = worthRow(c)
    check(row.cells[2]:GetText():find("600", 1, true) and row.cells[3]:GetText():find("300", 1, true), "net worth row lacks its MATS and GEAR values")
    check(row.cells[4]:GetText():find("-", 1, true), "an empty category should show -")
    check(not visibleTexts():find("MAIL", 1, true), "the MAIL column should wait for some mailbox gold")
    -- the MAIL column: before the total while a character has gold in the mailbox, where the panel is wide enough
    local w1, h1 = win:GetWidth(), win:GetHeight()
    A.Inventory.SetMailGold(db, c, 250000, time()); win:SetSize(1500, h1); A.Data.Changed(); tickSeconds(0.25)
    check(visibleTexts():find("MAIL", 1, true), "net worth panel lacks the column MAIL")
    row = worthRow(c)
    check(row.cells[6]:GetText():find("25", 1, true) and row.cells[7]:IsShown(), "net worth row lacks its MAIL gold: " .. tostring(row.cells[6]:GetText()))
    row:GetScript("OnEnter")(row)
    check(tipText():find("Gold in the mailbox", 1, true), "the net worth row's tooltip should name the mailbox gold")
    GameTooltip:Hide()
    A.Inventory.SetMailGold(db, c, 0, time()); win:SetSize(w1, h1); A.Data.Changed(); tickSeconds(0.25)
    check(not visibleTexts():find("MAIL", 1, true), "the MAIL column should go with the mailbox gold")
    row = worthRow(c)
    check(visibleTexts():find("Total", 1, true), "net worth panel lacks the total row")
    -- six-figure gold fits its cell, per character and in the account total; partial category sums are dimmed
    for d in pairs(db.gold[c]) do db.gold[c][d] = 1234567890 end
    A.Data.Changed(); tickSeconds(0.5)
    local total
    for _, e in ipairs(PG.frameOrder()) do
      if e.f.cells and visible(e.f) then
        if not e.f.d and e.f.cells[1]:GetText() ~= "CASH" then total = e.f end
        for j, fs in ipairs(e.f.cells) do
          if fs:IsShown() and fs:GetText() ~= "" then
            check(fs:GetStringWidth() <= fs:GetWidth() + 1, "net worth cell " .. j .. " is cut off: " .. fs:GetText())
          end
        end
      end
    end
    check(total and total.cells[1]:GetText():find("k", 1, true), "account CASH should shorten six-figure gold")
    check(total and total.cells[2]:GetText():find("^|c"), "account MATS should be dimmed while some characters lack a breakdown")
    -- a closed window does no work on a recorded event, and shows the change when it opens
    local page, calls = view.pages[view.page], 0
    local realRefresh = page.Refresh
    page.Refresh = function(...) calls = calls + 1; return realRefresh(...) end
    win:Hide()
    db.inv[c].worth.mat = 7000000
    A.Data.Changed(); tickSeconds(0.5)
    check(calls == 0, "a closed window refreshed its page on a recorded event")
    win:Show(); tickSeconds(0.1)
    row = worthRow(c)
    check(calls >= 1 and row and row.cells[2]:GetText():find("700", 1, true), "the reopened window lacks the change made while closed")
    page.Refresh = realRefresh
  end
end
do
  local lines = 0
  for _, p in ipairs(PG.drawList()) do if p.k == "l" then lines = lines + 1 end end
  check(lines > 20, "ledger chart and sparklines drew too few lines: " .. lines)
end
do -- FAL-257: the chart redraws once per settled size, and not at all for data that did not change
  A.UI.OpenPage("ledger"); tickSeconds(0.3)
  local ch = win.view.pages.ledger.chart
  local redraws, real = 0, ch.Redraw
  ch.Redraw = function(self, ...) redraws = redraws + 1; return real(self, ...) end
  local function copy(t) if type(t) ~= "table" then return t end local o = {} for k, v in pairs(t) do o[k] = copy(v) end return o end
  local spec = ch.spec
  ch:SetData(copy(spec)); ch:SetData(copy(spec))
  check(redraws == 0, "SetData with unchanged data redrew the chart (" .. redraws .. ")")
  local changed = copy(spec)
  changed.buckets[1].cum = changed.buckets[1].cum + 1
  ch:SetData(changed)
  check(redraws == 1, "SetData with new data should redraw once (" .. redraws .. ")")
  redraws = 0
  local onSize = ch.frame:GetScript("OnSizeChanged")
  local realW = ch.frame.GetWidth
  ch.frame.GetWidth = function(self) return realW(self) - 40 end -- the size the resize ended on
  for _ = 1, 5 do onSize(ch.frame) end
  check(redraws == 0, "a resize step redrew the chart before the size settled (" .. redraws .. ")")
  tickSeconds(0.3)
  check(redraws == 1, "five resize steps should redraw the chart once (" .. redraws .. ")")
  ch.frame.GetWidth = nil; tickSeconds(0.3)
  -- FAL-331: a drag of the window's resize grip steps the size on every frame; the chart redraws once, after it stops
  do
    local w0, h0 = win:GetSize()
    local set = A.DB.Get().settings
    local size0 = set.windowSize
    redraws = 0
    local gx, gy = win.grip:GetCenter()
    local sx, sy = gx, PG.SH - gy
    PG.mouseDown(sx, sy, 1); PG.tick(0.05)
    for i = 1, 5 do PG.mouseMove(sx + 12 * i, sy + 8 * i); PG.tick(0.05) end
    local during = redraws
    PG.mouseUp(sx + 60, sy + 40, 1); tickSeconds(0.3)
    check(win:GetWidth() > w0, "the grip drag did not widen the window")
    check(during == 0, "a five-frame grip drag redrew the chart before the drag stopped (" .. during .. ")")
    check(redraws == 1, "a five-frame grip drag should redraw the chart once (" .. redraws .. ")")
    win:SetSize(w0, h0); set.windowSize = size0; tickSeconds(0.3)
  end
  -- a theme switch recolours the tokens in place: a chart of unchanged data redraws, once
  do
    local host = CreateFrame("Frame", nil, UIParent)
    host:SetSize(400, 200); host:Show()
    local solo = A.Chart.Create(host)
    solo.frame:SetAllPoints(host)
    solo:SetData({ xmin = 1, xmax = 5, points = {} })
    tickSeconds(0.3)
    local n, soloReal = 0, solo.Redraw
    solo.Redraw = function(self, ...) n = n + 1; return soloReal(self, ...) end
    A.UI.Skin.SetTheme("terminal"); tickSeconds(0.3)
    check(n == 1, "a theme switch should redraw an unchanged chart once (" .. n .. ")")
    A.UI.Skin.SetTheme("stone"); tickSeconds(0.3)
    host:Hide()
  end
  ch.Redraw = real
end
do -- AHL-169: the headless text width is the browser playground's font (widths measured there at 12 px) scaled 1.08
  -- to cover Friz Quadrata, never narrower than the browser
  for text, browser in pairs({ ["ALL GOLD NET"] = 89.86, ["BIGGEST SALE"] = 83.96 }) do
    local w = PG.measure(text, 12)
    check(math.abs(w - browser * 1.08) / browser < 0.03, string.format("headless width of %q is %.1f, want the browser's %.1f x 1.08", text, w, browser))
  end
end
do -- AHL-169: at the normal text size and the smallest window the busy Stats lists hide no column, a trip to a larger
  -- text size and back gives the same columns, and a larger size never hides the column the list is sorted by
  local Sk, sp = A.UI.Skin, view.pages.stats
  local w0, h0 = win:GetSize()
  local pro = A.Mode.Pro()
  A.Mode.Set(true); A.UI.OpenPage("stats"); win:SetSize(840, 498); Sk.ApplyTextSize(0); tickSeconds(0.3)
  local function hidden(l)
    local t = {}
    for i, c in ipairs(l.columns) do if c.drop and l.off[i] then t[#t + 1] = c.title end end
    return table.concat(t, ", ")
  end
  for _, e in ipairs({ { "items", "By item", sp.itemList }, { "chars", "Characters net worth", sp.sections.chars.worthList },
      { "chars", "Characters AH", sp.sections.chars.ahList }, { "capital", "Capital characters", sp.sections.capital.charList },
      { "capital", "Capital items", sp.sections.capital.itemList } }) do
    sp:Select(e[1]); tickSeconds(0.3)
    local before = hidden(e[3])
    check(before == "", e[2] .. " hides columns at the normal text size at 840x498: " .. before)
    Sk.ApplyTextSize(2); tickSeconds(0.3)
    Sk.ApplyTextSize(0); tickSeconds(0.3)
    check(hidden(e[3]) == before, e[2] .. " columns differ after +2 and back: " .. hidden(e[3]) .. " vs " .. before)
  end
  sp:Select("items"); Sk.ApplyTextSize(4); tickSeconds(0.3)
  local il, depLost = sp.itemList, nil
  for i, c in ipairs(il.columns) do if c.key == "lostDepositRate" then depLost = i end end
  check(il.off[depLost], "the test needs Dep. lost dropped at the largest text size on 840x498")
  local key, asc = il.sortKey, il.sortAsc
  il:SetSort("lostDepositRate", false); il.opts.onSort("lostDepositRate", false); tickSeconds(0.3)
  check(not il.off[depLost], "sorting By item by Dep. lost leaves the column hidden at the largest text size")
  il:SetSort(key, asc); il.opts.onSort(key, asc)
  Sk.ApplyTextSize(0); win:SetSize(w0, h0); A.Mode.Set(pro); A.UI.OpenPage("ledger"); tickSeconds(0.3)
end
do -- the recent list reaches the page bottom and shows rows
  local _, pb = lp.frame:GetRect()
  local _, rb = lp.recent:GetRect()
  check(math.abs(rb - pb) <= 1, "the recent list should end at the page bottom")
  local shown = 0
  for _, r in ipairs(lp.recentRows) do if visible(r) then shown = shown + 1 end end
  check(shown >= 3, "the recent list shows too few rows: " .. shown)
  -- the row's tooltip names it and where a click goes
  local r1 = lp.recentRows[1]
  r1:GetScript("OnEnter")(r1)
  local tip = tipText(); r1:GetScript("OnLeave")(r1)
  check(tip:find(plain(r1.name:GetText()), 1, true) and tip:find("Click open it in Activity", 1, true), "a recent row's tooltip should name it and say a click opens Activity: " .. tip)
end
do -- FAL-426: the recent list scrolls with the wheel and its scroll bar, in Simple and Detailed; All activity > still opens Activity
  local db, n0 = A.DB.Get(), #A.DB.Get().sales
  for i = 1, 60 do
    db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = time() - 5 * i, itemName = "Scroll item " .. i, qty = 1, gross = 1000 + i,
      cut = 0, depositBack = 0, char = "Aldric-Normal", house = "Normal-Alliance" }
  end
  A.Data.Changed(); tickSeconds(0.5)
  local saved = lp:Layout()
  for _, layoutName in ipairs({ "simple", "detailed" }) do
    click(lp.layoutButtons[layoutName], layoutName .. " layout"); tickSeconds(0.3)
    local box = lp.recentBox
    local data = box:GetDataProvider()
    check(data and data:GetSize() > 40, layoutName .. ": the recent list holds too few events to scroll: " .. tostring(data and data:GetSize()))
    local function shownIndexes()
      local lo, hi = math.huge, 0
      for _, r in ipairs(lp.recentRows) do
        if visible(r) and r.e then
          for i = 1, data:GetSize() do
            if data:GetEntryAtIndex(i) == r.e then lo, hi = math.min(lo, i), math.max(hi, i) end
          end
        end
      end
      return lo, hi
    end
    do local x0, y0 = box:GetCenter(); PG.wheel(x0, PG.SH - y0, 100); tickSeconds(0.1) end -- the position is kept across layouts: back to the top
    local lo0, hi0 = shownIndexes()
    check(lo0 == 1 and hi0 < data:GetSize(), layoutName .. ": the recent list should start at the newest event (" .. lo0 .. ".." .. hi0 .. ")")
    local x, y = box:GetCenter()
    for _ = 1, 3 do PG.wheel(x, PG.SH - y, -1); tickSeconds(0.1) end
    local lo1, hi1 = shownIndexes()
    check(lo1 > lo0 and hi1 > hi0, layoutName .. ": the wheel did not scroll the recent list (" .. lo1 .. ".." .. hi1 .. ")")
    local bl, bb, bw, bh = box:GetRect()
    local bar = nil
    for _, c in ipairs({ lp.recent:GetChildren() }) do if c._cname == "ScrollBar" or c.Thumb then bar = c end end
    check(bar and visible(bar), layoutName .. ": the recent list has no visible scroll bar")
    if bar then
      local l, b, w, h = bar:GetRect()
      -- press the bar, drag the thumb down past its end
      PG.mouseDown(l + w / 2, PG.SH - (b + h - 6), 1)
      PG.mouseMove(l + w / 2, PG.SH - (b - 8)); PG.mouseUp(l + w / 2, PG.SH - (b - 8), 1); tickSeconds(0.2)
      local lo2, hi2 = shownIndexes()
      check(hi2 == data:GetSize() and lo2 > lo1, layoutName .. ": the scroll bar did not reach the oldest event (" .. lo2 .. ".." .. hi2 .. ")")
      -- a scrolled row's tooltip and click work
      local row
      for _, r in ipairs(lp.recentRows) do if visible(r) and r.e == data:GetEntryAtIndex(hi2) then row = r end end
      check(row, layoutName .. ": the oldest recent row is not on screen")
      if row then
        row:GetScript("OnEnter")(row)
        local tip = tipText(); row:GetScript("OnLeave")(row)
        check(tip:find(plain(row.name:GetText()), 1, true), layoutName .. ": a scrolled row's tooltip should name it: " .. tip)
      end
    end
    click(lp.allActivity, "All activity >"); tickSeconds(0.5)
    check(view.page == "activity", layoutName .. ": All activity > did not open Activity after scrolling")
    goTo("Ledger", "ledger")
  end
  click(lp.layoutButtons[saved], "restore layout"); tickSeconds(0.3)
  for i = #db.sales, n0 + 1, -1 do db.sales[i] = nil end
  A.Data.Changed(); tickSeconds(0.5)
end
do -- FAL-400: with a character picked that has no records, the empty recent list names the filter
  A.UI.state.char = "Nobody-Nowhere"; A.UI.ChangedNow(); view:Refresh()
  check(visibleTexts():find("Filters: Nobody-Nowhere", 1, true), "the empty recent list should name the picked character")
  A.UI.state.char = nil; A.UI.ChangedNow(); view:Refresh()
  check(not visibleTexts():find("Filters: ", 1, true), "the recent list shows rows again without the filter")
end
do -- where gold came from: the AH row first, the total under the rows
  local first = lp.sourceRows[1]
  check(visible(first) and first.d and first.d.key == "ah", "the first source row should be the AH")
  check(visible(lp.sourceTotal) and lp.sourceTotal.d and lp.sourceTotal.d.key == "total", "no total row in where gold came from")
  local last
  for _, r in ipairs(lp.sourceRows) do if visible(r) then last = r end end
  check(last and last:GetBottom() >= lp.sourceTotal:GetTop() - 1, "the source rows run into the total")
end
do -- FAL-459: after a text size and a skin change every Ledger panel's first row still sits S.HeadH() under its top
  local Sk, DD = A.UI.Skin, A.DeskData
  local layout0 = DD.Layout(A.UI.Settings(), A.Mode.Pro())
  local function under(el, panel, want, what, where)
    if not (visible(el) and visible(panel)) then return 0 end
    local d = panel:GetTop() - el:GetTop()
    check(math.abs(d - want) <= 1, where .. ": " .. what .. " sits " .. tostring(d) .. " px under its panel's top, not " .. want)
    return 1
  end
  for _, layout in ipairs({ "simple", "detailed" }) do
    click(lp.layoutButtons[layout], layout .. " layout"); tickSeconds(0.3)
    for _, step in ipairs({ { 3, "terminal" }, { 0, "stone" } }) do
      Sk.ApplyTextSize(step[1]); tickSeconds(0.1)
      Sk.SetTheme(step[2]); tickSeconds(0.3)
      local where, head = layout .. " " .. step[2] .. " +" .. step[1], Sk.HeadH()
      local n = under(lp.chartButtons.profit, lp.chartButtons.profit:GetParent(), head, "the chart's Profit button", where)
        + under(lp.sourceRows[1], lp.sourceRows[1]:GetParent(), head + Sk.PanelRowH(), "the first source row", where)
        + under(lp.wealth.head, lp.wealth.panel, head, "Wealth's head row", where)
        + under(lp.flow.head, lp.flow.panel, head, "Where gold came from's head row", where)
      check(n >= (layout == "simple" and 2 or 3), where .. ": only " .. n .. " Ledger panels to check")
    end
  end
  lp:SetLayout(layout0); tickSeconds(0.3)
  checkNoErrors("panel heads follow the text size and skin")
end
checkNoErrors("ledger open")

-- every nav page, in order
for _, p in ipairs({ { "Activity", "activity" }, { "Market", "market" }, { "Bags", "bags" }, { "Goblinomics", "goldmaking" }, { "Stats", "stats" }, { "Ledger", "ledger" } }) do
  goTo(p[1], p[2])
end

-- FAL-328: long values fit where a player reaches them through the tabs: two-unit amounts on Stats > Characters, the
-- aging-stock change on the Ledger tile, a long crate fill and the Plan's summary under a gold, at the smallest window
-- and the largest text.
do
  local SE, Sk = A.Settings, A.UI.Skin
  local st = A.UI.Settings()
  local w, h = win:GetSize()
  local textKey = st.textSize
  local function fits(fs)
    local lay = fs and visible(fs) and PG.textLayout(fs, fs:GetWidth())
    return lay and not lay.cut and lay.h <= fs:GetHeight() + 0.5 or false
  end
  local function clickTab(f, name) click(f, name); tickSeconds(0.5) end
  local function tradeTab(key, label) -- at the largest text the destinations past the window's width fold into More
    if visible(view.tradeTabs[key]) then return clickTab(view.tradeTabs[key], label) end
    click(menuEntry(openMenu(view.tradeFlow.more, "trading More menu"), label), "More > " .. label); tickSeconds(0.5)
  end
  local function cell(list, pred, key) -- the font string of column key in the drawn row whose data passes pred
    local fs
    list.scrollBox:ForEachFrame(function(row)
      if row.data and pred(row.data) and visible(row) then
        for i, c in ipairs(list.columns) do if c.key == key then fs = row.cells[i].fs end end
      end
    end)
    return fs
  end

  clickTab(view.tabs.stats, "Stats")
  clickTab(view.pages.stats.rows.chars, "Stats Characters")
  local worth = view.pages.stats.sections.chars.worthList
  local function underGold(r) return r.gear ~= nil and r.gear < 10000 and r.other < 10000 end -- silver and copper
  local gear, other = cell(worth, underGold, "gear"), cell(worth, underGold, "other")
  check(fits(gear) and fits(other), "Stats > Characters: Gear and Other should show silver and copper whole")

  local largest
  for _, t in ipairs(SE.TEXT_SIZES) do if not largest or t.offset > largest.offset then largest = t end end
  win:SetSize(840, 498)
  SE.SetTextSize(st, largest.key); Sk.ApplyTextSize(SE.TextOffset(st)); A.UI.RefreshSettings(); tickSeconds(0.3)
  -- FAL-356: a character row click; the KPI tiles' sub lines fit (one without a category breakdown says next login)
  do
    local ch, pick = view.pages.stats.sections.chars, nil
    for _, d in ipairs(worth.rows or {}) do if not pick or (pick.parts and not d.parts) then pick = d end end
    local r = pick and rowWhere(function(x) return x == pick end)
    check(r, "Stats > Characters: no character row to click")
    if r then
      click(r, "Stats > Characters row " .. tostring(pick.char)); tickSeconds(0.3)
      for i, c in ipairs(ch.kpis) do
        check(fits(c.sub), "Stats > Characters: tile " .. i .. "'s sub line '" .. tostring(c.sub:GetText()) .. "' is cut at the largest text")
      end
      A.UI.state.char = nil; A.UI.ChangedNow(); tickSeconds(0.3)
    end
  end
  -- FAL-349: a row the wheel scrolls into view sizes the columns too (the list is not re-sorted, so no SetRows runs)
  clickTab(view.tabs.stats, "Stats")
  clickTab(view.pages.stats.rows.chars, "Stats Characters")
  local function twoUnits(r) return underGold(r) and r.gear >= 100 and r.other >= 100 end -- silver and copper in both
  check(cell(worth, twoUnits, "gear") == nil, "Stats > Characters: the alt under a gold should start below the fold at 840x498")
  do -- the mouse wheel over the list, one notch per row
    local x, y = worth.scrollBox:GetCenter()
    for _ = 1, #worth.rows do PG.wheel(x, PG.SH - y, -1); tickSeconds(0.1) end
  end
  -- every column the list shows has the row's value whole; a droppable column the room cannot hold at this text size
  -- goes, as when SetRows lays the columns out
  local row
  worth.scrollBox:ForEachFrame(function(r) if r.data and twoUnits(r.data) and visible(r) then row = r end end)
  check(row, "Stats > Characters: the wheel did not bring the alt under a gold into view")
  if row then
    for i, c in ipairs(worth.columns) do
      local fs = row.cells[i].fs
      if not worth.off[i] and fs:GetText() and fs:GetText() ~= "" then
        check(fits(fs), string.format("Stats > Characters: %s scrolled into view should show whole: %q in %.0f px",
          c.key, fs:GetText(), fs:GetWidth()))
      end
    end
    local gearAt
    for i, c in ipairs(worth.columns) do if c.key == "gear" then gearAt = i end end
    check(gearAt and not worth.off[gearAt], "Stats > Characters: the Gear column should stay at 840x498")
  end
  do -- FAL-342: a Fees label too long for the row (ruRU at this size) is cut, keeps the bar its room, and shows in full on hover
    clickTab(view.pages.stats.rows.fees, "Stats Fees")
    local fees = view.pages.stats.sections.fees
    local tot = fees.rows.tot
    local text = tot.label:GetText()
    local long = text .. text .. text
    tot.label:SetText(long)
    Sk.ApplyTextSize(SE.TextOffset(st)); tickSeconds(0.3)
    for key, r in pairs(fees.rows) do
      local fill = r.bar.fill
      check(r.bar:GetWidth() >= 39 and (not visible(fill) or fill:GetRight() <= r.bar:GetRight() + 0.5) and fits(r.value),
        "Stats > Fees: the " .. key .. " bar should keep its room and its fill stay off the value at the largest text")
      check(r.label:GetRight() < r.bar:GetLeft(), "Stats > Fees: the " .. key .. " label should end before its bar")
    end
    local hx, hy = tot.label:GetCenter()
    PG.mouseMove(hx, PG.SH - hy); tickSeconds(0.25)
    check(PG.hover == tot and visible(GameTooltip) and tipText():find(long, 1, true), "Stats > Fees: hovering a cut label should show it whole")
    PG.mouseMove(1, 1); tickSeconds(0.25)
    tot.label:SetText(text); Sk.ApplyTextSize(SE.TextOffset(st)); tickSeconds(0.3)
  end
  for _, pro in ipairs({ false, true }) do
    if pro then clickTab(view.gob, "Goblinomics switch") end
    if pro then tradeTab("ledger", "Ledger") else clickTab(view.tabs.ledger, "Ledger") end
    local saved = A.DeskData.Layout(st, pro)
    click(lp.layoutButtons.detailed, "Detailed layout"); tickSeconds(0.3)
    local sub = lp.tiles[5].sub
    check(sub:GetText():find("Greater Nature Protection Potion", 1, true) and fits(sub),
      "Ledger: the change tile should show the aging-stock item whole (" .. (pro and "Goblinomics" or "Ledger") .. ")")
    click(lp.layoutButtons[saved], "restore home layout"); tickSeconds(0.3)
  end

  tradeTab("crates", "Crates")
  local cr = view.pages.goldmaking.cr
  clickTab(cr.chips.crates, "Crates view")
  local fill = cell(cr.list, function(r) return r.crateID == 248704 end, "fillName")
  check(fill and fill:GetText() == "16 Handful of Copper Bolts" and fits(fill), "Crates: the cheapest fill should fit with its count")

  tradeTab("plan", "Plan")
  tickWalks()
  -- the dummy data's cheap deals (vendor ones) make copper: under Plan's default 1g Min profit nothing would fit 97s
  local minProfit0 = st.planMinProfit
  st.planMinProfit = 0
  local plan, savedInvest = view.pages.goldmaking.planView, st.planInvest
  click(plan.box.edit, "Plan invest box")
  plan.box.edit:SetText("")
  for ch in ("97s"):gmatch(".") do PG.char(ch) end
  PG.key("Enter"); tickSeconds(0.5)
  plan.list:ScrollTo(function(a) return a.divider end); tickSeconds(0.2) -- the filter row took a line off the list
  local divider = cell(plan.list, function(a) return a.divider end, "itemName")
  check(plan.result.amount == 9700 and #plan.result.steps > 0 and fits(plan.summary) and fits(plan.note),
    "Plan: the summary under a gold should fit, its note giving way")
  check(divider and divider:GetText():find("Over budget", 1, true) and fits(divider), "Plan: the Over budget line should fit")
  st.planInvest = savedInvest
  st.planMinProfit = minProfit0

  SE.SetTextSize(st, textKey); Sk.ApplyTextSize(SE.TextOffset(st)); A.UI.RefreshSettings()
  win:SetSize(w, h)
  clickTab(view.gob, "Goblinomics switch off")
  clickTab(view.tabs.ledger, "Ledger")
  checkNoErrors("FAL-328 long values")
end

-- FAL-355: the Market detail header shows a long item name whole, on a second line when it must, at the default window
do
  local w, h = win:GetSize()
  win:SetSize(960, 588); goTo("Market", "market")
  local mp = view.pages.market
  local NAME = "Padded Gloves of Fortitude"
  click(mp.searchBox.edit, "Market search box (long name)")
  for c in ("padded gloves"):gmatch(".") do PG.char(c) end
  PG.key("Enter"); tickSeconds(0.5)
  local row = rowWhere(function(d) return d.kind == "item" and (d.displayName or d.name or ""):find(NAME, 1, true) ~= nil end)
  check(row, "Market: no " .. NAME .. " row after the search")
  if row then
    click(row, NAME .. " row"); tickSeconds(0.3)
    local fs = mp.detail.nameFS
    local lay = PG.textLayout(fs, fs:GetWidth())
    check(mp.sel == row.data.key and fs:GetText():find(NAME, 1, true) and not lay.cut and lay.h <= fs:GetHeight() + 0.5,
      "Market: the detail header should show " .. NAME .. " whole")
    local _, ny = fs:GetCenter()
    local _, py = mp.detail.priceFS:GetCenter()
    check(ny and py and py < ny - fs:GetHeight() / 2, "Market: the price should sit under the item name's lines")
  end
  click(mp.searchBox.edit, "Market search box (clear)")
  for _ = 1, 13 do PG.key("Backspace") end
  tickSeconds(0.3)
  win:SetSize(w, h); goTo("Ledger", "ledger")
  checkNoErrors("FAL-355 long item name")
end

-- FAL-475: an item Auctionator has no price for shows its vendor price in the Market detail header, "no price" without one
do
  local H = A.History
  local realHome, realHistory, realVendor = H.HomePrice, H.History, H.VendorPrice
  local w, h = win:GetSize()
  goTo("Market", "market")
  local mp = view.pages.market
  local key = "15210" -- an item with no sales of ours (an unlisted one) and, below, no Auctionator price
  H.HomePrice = function() return nil end
  H.History = function() return {} end
  H.VendorPrice = function() return 120 end
  mp:Select(key); tickSeconds(0.3)
  local shown = plain(mp.detail.priceFS:GetText())
  check(mp.sel == key and shown == "vendor " .. plain(A.Util.CoinsShort(120)),
    "Market: no Auctionator price should show the vendor price in the detail header, got " .. shown)
  H.VendorPrice = function() return nil end
  mp:Select(key); mp:Refresh(); tickSeconds(0.3)
  shown = plain(mp.detail.priceFS:GetText())
  check(shown:find("no price", 1, true), "Market: no Auctionator price and no vendor price should say no price, got " .. shown)
  H.HomePrice, H.History, H.VendorPrice = realHome, realHistory, realVendor
  win:SetSize(w, h)
  mp:Refresh(); tickSeconds(0.2)
  checkNoErrors("FAL-475 vendor price in Market")
end

-- Ledger nav: Bags sits right of Market, opens the Bags page and needs neither the range buttons nor Filters
do
  goTo("Ledger", "ledger")
  local prev = -1
  for _, label in ipairs({ "Ledger", "Activity", "Farming", "Market", "Crates", "Helpers", "Bags", "Stats" }) do
    local b = visibleButton(label)
    check(b, "Ledger nav tab " .. label .. " is missing")
    local l = b and b:GetRect()
    check(l and l > prev, "Ledger nav tab " .. label .. " is out of order")
    prev = l or prev
  end
  check(visible(view.filters) and visible(view.rangeDrop), "the Ledger page should show Filters and the range dropdown")
  click(visibleButton("Bags"), "Ledger nav Bags"); tickSeconds(0.5); checkNoErrors("ledger nav bags")
  check(view.page == "bags" and view.pages.bags.columns.frame:IsVisible() and not visible(view.pages.ledger.frame), "the Bags tab should open the Bags page")
  check(not visible(view.filters) and not visible(view.rangeDrop), "Bags has neither Filters nor a range")
  goTo("Market", "market")
  check(visible(view.filters) and visible(view.rangeDrop), "Filters and the range dropdown should come back after Bags")
  PG.slash("/fal bags"); tickSeconds(0.3)
  check(view.page == "bags" and win:IsShown(), "/fal bags did not open the Bags page")
  goTo("Ledger", "ledger")
end

-- FAL-254: a burst of data changes refreshes the visible page a few times, and the last change still shows
do
  A.UI.DATA_REFRESH = 0.5
  goTo("Ledger", "ledger"); tickSeconds(1)
  local page = view.pages.ledger
  local n, real = 0, page.Refresh
  page.Refresh = function(...) n = n + 1; return real(...) end
  for _ = 1, 50 do A.Data.Changed(); PG.tick(0.016) end
  local atEnd = n
  check(atEnd <= 3, "50 data changes in under a second refreshed the visible page " .. atEnd .. " times")
  tickSeconds(1)
  check(n > atEnd, "the last data change of a burst was never shown (" .. n .. " refreshes)")
  check(n <= 4, "a burst of data changes refreshed the page " .. n .. " times")
  local calm = n
  A.Data.Changed(); PG.tick(0.016)
  check(n == calm + 1, "a data change after a quiet moment should refresh at once (" .. (n - calm) .. ")")
  goTo("Stats", "stats"); goTo("Ledger", "ledger")
  local switched = n
  view:SetPage("stats"); view:SetPage("ledger")
  check(n > switched, "switching pages should refresh the page at once")
  -- a range pick and a character pick show at once, even while a data change waits
  local savedRange, savedChar = A.UI.Settings().range, A.UI.state.char
  for _, pick in ipairs({
    { "range", function() click(menuEntry(openMenu(view.rangeDrop, "range menu (burst)"), savedRange == "7d" and "All time" or "7 days"), "range pick in a burst") end },
    { "character", function() A.UI.ChangedNow() end },
  }) do
    tickSeconds(1)
    A.Data.Changed(); PG.tick(0.016); A.Data.Changed(); PG.tick(0.016) -- the second one waits for the trailing refresh
    local before = n
    pick[2](); PG.tick(0.016)
    check(n > before, "a " .. pick[1] .. " pick in a burst should refresh the page at once")
  end
  A.UI.Settings().range, A.UI.state.char = savedRange, savedChar
  -- showing a page while a data change waits: the trailing refresh has nothing left to show
  tickSeconds(1)
  A.Data.Changed(); PG.tick(0.016); A.Data.Changed(); PG.tick(0.016)
  view:SetPage("stats"); view:SetPage("ledger")
  local afterSwitch = n
  tickSeconds(1)
  check(n == afterSwitch, "the trailing refresh ran again after the page refreshed on its own (" .. (n - afterSwitch) .. ")")
  page.Refresh = real
  tickSeconds(1)
  A.UI.DATA_REFRESH = 0
end

-- Stats page: master-detail, click every section
goTo("Stats", "stats")
local function statsChecks(where)
  local sp = view.pages.stats
  click(sp.rows.money, where .. " stats section Money (first)"); tickSeconds(0.2)
  local st = visibleTexts()
  for _, label in ipairs(A.Stats.SECTIONS) do
    if not (label.pro and not A.Mode.Pro()) then
      check(st:find(label.label, 1, true), where .. " stats page is missing the section " .. label.label)
    end
  end
  check(sp.stats and sp.stats.money and not sp.stats.empty, where .. " stats page computed nothing from the dummy data")
  check(st:find("All gold, by source", 1, true), where .. " Money shows no gold-by-source block")
  check(st:find("AH: where the gold goes", 1, true), where .. " Money shows no retitled AH block")
  for _, lab in ipairs({ "AH", "Questing", "Looting", "Trainers", "Total" }) do
    check(st:find(lab, 1, true), where .. " Money gold-by-source is missing " .. lab)
  end
  local body = sp.sections.money:GetParent()
  local bl, bb, bw, bh = body:GetRect()
  for _, d in ipairs(A.Stats.SECTIONS) do
   if not (d.pro and not A.Mode.Pro()) then
    click(sp.rows[d.key], where .. " stats section " .. d.label)
    tickSeconds(0.3); checkNoErrors(where .. " stats " .. d.key)
    check(sp.section == d.key and A.DB.Get().settings.statsSection == d.key, where .. " stats section " .. d.key .. " not selected or saved")
    for k, f2 in pairs(sp.sections) do check(f2:IsShown() == (k == d.key), where .. " stats section " .. k .. " visibility when " .. d.key .. " selected") end
    check(#PG.drawList() > 150, where .. " stats " .. d.key .. " drew too little")
    -- everything of the section stays inside the page frame
    local fl, fb, fw, fh = sp.frame:GetRect()
    for _, e in ipairs(PG.frameOrder()) do
      local fr = e.f
      if fr:IsVisible() and fr ~= sp.frame then
        local p = fr:GetParent()
        local inList = false
        while p and p ~= sp.sections[d.key] do
          if p == sp.itemList.scrollBox then inList = true end -- scrolled rows may sit outside the page
          p = p:GetParent()
        end
        if p and not inList and fr.GetRect then
          local l, b2, w, h = fr:GetRect()
          if l and w and w > 0 and h and h > 0 then
            check(b2 >= fb - 1 and l >= fl - 1 and l + w <= fl + fw + 1, string.format("%s stats %s has a frame outside the page: frame %.0f,%.0f,%.0f,%.0f page %.0f,%.0f,%.0f,%.0f", where, d.key, l, b2, w, h, fl, fb, fw, fh))
          end
        end
      end
    end
   end
  end
  click(sp.rows.money, where .. " stats section Money")
  -- AHL-169: Money scrolls when it is taller than the page, and its last row (Best / worst day) can be reached
  local Sk = A.UI.Skin
  for _, offset in ipairs({ 0, 2 }) do
    Sk.ApplyTextSize(offset); tickSeconds(0.3)
    local sf = sp.sections.money.scroll
    sf:SetVerticalScroll(sf:GetVerticalScrollRange() or 0); tickSeconds(0.1)
    local sl, sb, sw, sh = sf:GetRect()
    local row
    for _, prim in ipairs(PG.drawList()) do
      if prim.k == "t" and prim.s:find("worst", 1, true) then row = prim end
    end
    check(row, where .. " Money (text +" .. offset .. "): no Best / worst day row once scrolled to the end")
    if row then
      check(row.y >= PG.SH - (sb + sh) and row.y <= PG.SH - sb, where .. " Money (text +" .. offset .. "): the Best / worst day row is outside the page at the end of the scroll")
    end
    sf:SetVerticalScroll(0)
  end
  Sk.ApplyTextSize(0); tickSeconds(0.2)
end
statsChecks("standalone")
do -- AHL-169: a list's fixed columns and headers grow with the text size, and a wide value gets its room
  local Sk = A.UI.Skin
  local host = CreateFrame("Frame", nil, UIParent)
  host:SetSize(520, 200)
  host:SetPoint("CENTER")
  local list = A.UI.CreateList(host, {
    { key = "name", title = "Item", weight = 1, nosort = true, text = function(r) return r.name end },
    { key = "conf", title = "Confidence", width = 40, align = "RIGHT", nosort = true, text = function(r) return r.conf end },
    { key = "gold", title = "Cost", width = 40, align = "RIGHT", nosort = true, text = function(r) return r.gold end },
  }, { rowH = 20, minFlex = 100 })
  list.frame:SetAllPoints(host)
  list:SetRows({ { name = "Linen Cloth", conf = "high", gold = "123456789" } })
  tickSeconds(0.2)
  local normal = { list.w[2], list.w[3] }
  Sk.ApplyTextSize(2); tickSeconds(0.3)
  check(list.w[2] > normal[1], "a column header's width should grow with the text size: " .. normal[1] .. " -> " .. tostring(list.w[2]))
  check(list.w[3] > normal[2], "a column's width should grow with the text size: " .. normal[2] .. " -> " .. tostring(list.w[3]))
  for i = 2, 3 do
    local b = list.headers[i]
    check(b:GetFontString():GetUnboundedStringWidth() <= list.w[i], "the header of column " .. i .. " does not fit its column at the largest text size")
  end
  Sk.ApplyTextSize(0); tickSeconds(0.1)
  host:Hide()
end
do -- AHL-172: Ledger mode is accounting only; Goblinomics lists every section
  local sp = view.pages.stats
  local trading = { "flips", "capital", "crafts", "blackwater", "phases" }
  local function listed()
    local n = 0
    for _, d in ipairs(A.Stats.SECTIONS) do if sp.rows[d.key]:IsShown() then n = n + 1 end end
    return n
  end
  check(not A.Mode.Pro(), "stats nav test starts in Ledger mode")
  check(listed() == 16, "Ledger mode Stats lists 16 sections")
  for _, k in ipairs(trading) do check(not sp.rows[k]:IsShown(), "Ledger mode hides Stats " .. k) end
  A.Mode.Set(true); A.UI.OpenPage("stats"); tickSeconds(0.3)
  check(listed() == 21, "Goblinomics lists every Stats section")
  for _, k in ipairs(trading) do check(sp.rows[k]:IsShown(), "Goblinomics shows Stats " .. k) end
  click(sp.rows.flips, "Goblinomics Stats Flips"); tickSeconds(0.2)
  check(sp.section == "flips", "Flips opens in Goblinomics")
  win:Hide()
  A.Mode.Set(false)
  check(sp.section == "flips" and listed() == 21, "changing mode with the window closed leaves Stats alone")
  A.UI.OpenPage("stats"); tickSeconds(0.3)
  check(sp.section == A.Stats.DEFAULT_SECTION, "Ledger mode on a hidden trading section shows the first section")
  check(A.DB.Get().settings.statsSection == "flips", "the stored Stats section is kept while the mode hides it")
  check(listed() == 16, "Ledger mode lists 16 sections again")
  A.Mode.Set(true); A.UI.OpenPage("stats"); tickSeconds(0.3)
  check(sp.section == "flips", "switching back to Goblinomics returns to the stored section")
  -- The trading sections below are tested in Goblinomics.
end
for _, r in ipairs({ "7 days", "All time", "30 days" }) do
  click(menuEntry(openMenu(view.rangeDrop, "stats range menu"), r), "stats range " .. r); tickSeconds(0.3); checkNoErrors("stats range " .. r)
end
tickSeconds(0.3); checkNoErrors("stats range 30 days")
check(view.pages.stats.Export and #view.pages.stats:Export() > 100, "stats export is empty")
-- Stats extra sections: overview grid jumps, every new section across ranges, and the empty case
do
  local sp = view.pages.stats
  click(sp.rows.overview, "stats Overview"); tickSeconds(0.3)
  check(sp.section == "overview" and #sp.sections.overview.cells == 22, "overview grid should have 22 cells")
  check(sp.overview and sp.overview.soldCount, "overview data missing")
  local seen = visibleTexts()
  check(seen:find("NET", 1, true) or seen:find("Net", 1, true), "overview shows no Net cell")
  check(seen:find("ALL GOLD NET", 1, true) or seen:find("All gold net", 1, true), "overview shows no All gold net cell")
  click(sp.sections.overview.cells[1], "overview cell Net"); tickSeconds(0.2)
  check(sp.section == "money", "overview Net cell should open Money")
  -- The same three Unattributed entries exercised in Activity > Other below add -61g 50s
  -- to the restricted entries' +8g 50s. Find the rendered net on the Other row.
  local drawn, otherY = PG.drawList(), nil
  for _, p in ipairs(drawn) do if p.k == "t" and p.s == "Other" then otherY = p.y end end
  local otherNet
  for _, p in ipairs(drawn) do
    if p.k == "t" and p.y == otherY and p.s == "-53" then otherNet = p.s end
  end
  check(otherNet, "Stats > Money should display the Other net of -53g")
  -- headers are not selectable; old keys open Timing
  check(#sp.headers == 4, "stats list should have 4 group headers")
  for _, h in ipairs(sp.headers) do check(h.label and h._cname ~= "Button" and not h:GetScript("OnClick"), "stats header must not be clickable") end
  click(sp.rows.money, "stats Money before alias"); sp:Select("besttimes")
  check(sp.section == "timing" and sp.sections.timing:IsShown(), "besttimes key should open Timing")
  sp:Select("weekday"); check(sp.section == "timing", "weekday key should open Timing")
  sp:Select("hour"); check(sp.section == "timing", "hour key should open Timing")
  click(visibleButton("Sales by time of sale"), "timing sales switch"); tickSeconds(0.2); checkNoErrors("timing sales mode")
  check(sp.sections.timing.salesBox:IsShown() and not sp.sections.timing.rateBox:IsShown(), "timing sales mode shows the sales charts")
  click(visibleButton("Sale rate by posting time"), "timing rate switch"); tickSeconds(0.2); checkNoErrors("timing rate mode")
  check(sp.sections.timing.rateBox:IsShown(), "timing rate mode shows the rate bars")
  local keys = { "overview", "results", "tts", "timing", "market", "fees", "categories", "chars", "flips", "capital", "crafts", "blackwater", "phases" }
  for _, r in ipairs({ "7 days", "All time", "30 days" }) do
    click(menuEntry(openMenu(view.rangeDrop, "stats extra range menu"), r), "stats extra range " .. r); tickSeconds(0.3)
    for _, k in ipairs(keys) do
      click(sp.rows[k], "stats extra " .. k .. " " .. r); tickSeconds(0.2); checkNoErrors("stats extra " .. k .. " " .. r)
      check(sp.section == k and sp.sections[k]:IsShown(), "stats section " .. k .. " not shown")
    end
  end
  do -- FAL-400: with a character picked that has no records, the empty lists name the filter and the range
    A.UI.state.char = "Nobody-Nowhere"; A.UI.ChangedNow(); tickSeconds(0.05)
    local want = "Filters: Nobody-Nowhere" .. (A.UI.Range() ~= "all" and "; Range: " .. A.UI.RANGE_NAME[A.UI.Range()] or "")
    for _, k in ipairs({ "crafts", "results" }) do
      click(sp.rows[k], "stats " .. k .. " (filtered)"); tickSeconds(0.05)
      check(visibleTexts():find(want, 1, true), "Stats " .. k .. " should name the filters in its empty lists: " .. want)
    end
    A.UI.state.char = nil; A.UI.ChangedNow(); tickSeconds(0.05)
  end
  do -- Results: the four parts
    click(sp.rows.results, "stats results"); tickSeconds(0.05); checkNoErrors("stats results")
    local t = visibleTexts()
    for _, h in ipairs({ "What to change this week", "Stop posting", "Best earners", "Drains", "Per AH hour", "Deposits lost on expiry", "Aging stock" }) do
      check(t:find(h, 1, true), "Results is missing " .. h)
    end
    local R = sp.sections.results.Data()
    check(R and R.stop and R.earners and R.drains and R.changes, "Results data has no parts")
  end
  do -- Vs market: undercut regret, shown only past the sample gate
    click(sp.rows.market, "stats vs market"); tickSeconds(0.2); checkNoErrors("stats vs market")
    local R = sp.cache and sp.cache.Regret
    check(R and R.enough, "playground data should pass the undercut regret gate")
    check((sp.sections.market.regret:GetText() or ""):find("Under market value: ", 1, true),
      "Vs market does not show the undercut regret")
    local min = A.PriceCurve.REGRET_MIN_POSTS
    A.PriceCurve.REGRET_MIN_POSTS = 1e9
    A.Data.Invalidate() -- the page keeps its numbers until the data changes
    sp:Refresh(); tickSeconds(0.2)
    check(sp.section == "market" and (sp.sections.market.regret:GetText() or "") == "", "undercut regret shown below the sample gate")
    A.PriceCurve.REGRET_MIN_POSTS = min
    A.Data.Invalidate()
  end
  do -- Capital: totals, per character, item list sorted by a header click; inside the page in the compact skin too
    click(sp.rows.capital, "stats capital"); tickSeconds(0.2); checkNoErrors("stats capital")
    local t = visibleTexts()
    for _, h in ipairs({ "Stock held", "By character", "At cost", "Market value", "Latest price", "Counted", "Unrealised P/L", "Days to turn", "Underwater", "Aging", "BREAK-EVEN", "AT RISK", "NET" }) do
      check(t:find(h, 1, true), "Capital is missing " .. h)
    end
    local cs = sp.sections.capital
    local R = cs.Data()
    check(R and R.qty > 0 and #R.rows > 0 and #R.chars > 0, "Capital found no held stock in the dummy data")
    check(cs.itemList.rows and #cs.itemList.rows == #R.rows, "Capital item list not filled")
    local daysHead
    for _, b in ipairs(cs.itemList.headers) do if b.col.key == "days" then daysHead = b end end
    click(daysHead, "capital days header"); tickSeconds(0.2); checkNoErrors("capital sort by days")
    check(cs.itemList.sortKey == "days", "Capital days header did not sort")
    local rows, ok = cs.itemList.rows, true
    for k = 2, #rows do if rows[k].days and rows[k - 1].days and rows[k].days < rows[k - 1].days then ok = false end end
    check(ok, "Capital rows not sorted by days to sell")
    local S = A.UI.Skin
    for _, skin in ipairs({ "terminal", "stone" }) do
      S.SetTheme(skin); tickSeconds(0.3); checkNoErrors("capital skin " .. skin)
      local fl, fb, fw = sp.frame:GetRect()
      for _, e in ipairs(PG.frameOrder()) do
        local fr = e.f
        local p = fr:IsVisible() and fr:GetParent()
        while p and p ~= cs do p = p:GetParent() end
        if p then
          local l, b2, w, h = fr:GetRect()
          if l and w and w > 0 and h and h > 0 then
            check(b2 >= fb - 1 and l >= fl - 1 and l + w <= fl + fw + 1, string.format("capital (%s) has a frame outside the page: %.0f,%.0f,%.0f,%.0f", skin, l, b2, w, h))
          end
        end
      end
    end
    capitalCharsWhole("Capital")
  end
  do -- Characters: net worth now (cash, items, categories) per character, then the AH in the range below it
    click(sp.rows.chars, "stats characters"); tickSeconds(0.2); checkNoErrors("stats characters")
    local t = visibleTexts()
    for _, h in ipairs({ "NET WORTH", "CASH", "ITEMS", "MATERIALS", "CONSUMABLES", "By character", "Where it came from: AH", "UNITS SOLD", "SHARE" }) do
      check(t:find(h, 1, true), "Characters is missing " .. h)
    end
    local ch = sp.sections.chars
    local pc = A.Wallet.PerChar(A.DB.Get(), A.UI.state.char, time())
    local sum = 0
    for _, d in ipairs(pc) do sum = sum + d.value end
    check(#pc > 0 and ch.worthRows and #ch.worthRows == #pc, "Characters net worth list not filled")
    check(ch.kpis[1].value:GetText():find(A.Util.CoinsShort(sum), 1, true), "Characters net worth tile is not the sum of the characters")
    check(ch.worthList.frame:GetHeight() >= ch.worthList.headerH + #pc * ch.worthList.rowH, string.format("Characters net worth list cuts off characters: %d chars, list %.0f, section %.0f",
      #pc, ch.worthList.frame:GetHeight(), ch:GetHeight() or -1))
    local _, wb = ch.worthList.frame:GetRect()
    local _, cb = ch:GetRect()
    check(wb and cb and wb - cb >= 100, "Characters net worth list leaves no room for the AH list")
  end
  do -- FAL-463: the Results Best earners list empties for a character with only quest gold; Show all brings the rows and clears the pick
    local rs, char0, range0, db = sp.sections.results, A.UI.state.char, A.UI.Range(), A.DB.Get()
    click(sp.rows.results, "stats results again"); tickSeconds(0.2)
    local n0 = #rs.earnList.rows
    check(n0 > 0, "the Best earners list needs rows for the Show all test")
    db.other[#db.other + 1] = { id = A.DB.NextId(), t = time() - 3600, char = "Quester-Nowhere", kind = "quest", amount = 123400, source = "Quest" }
    A.Data.Changed()
    A.UI.state.char = "Quester-Nowhere"; A.UI.ChangedNow(); tickSeconds(0.3)
    local e = rs.earnList.empty
    check(#rs.earnList.rows == 0 and visible(e) and e.reason:IsShown(), "the Best earners list should be empty for a character with no AH records")
    click(visibleButton("Show all"), "Show all on the empty Best earners list")
    tickSeconds(0.3); checkNoErrors("stats results show all")
    check(#rs.earnList.rows >= n0 and not visible(e) and A.UI.state.char == nil, "Show all should clear the character pick and bring the Best earners rows back")
    check(A.UI.Range() == "all", "Show all should put the range back to all time")
    table.remove(db.other); A.Data.Changed()
    A.UI.SetRange(range0); A.UI.state.char = char0; A.UI.ChangedNow(); tickSeconds(0.2)
  end
  do -- Crafts: the craft loop and per-character tables; craft stocks moved to the Targets table (AHL-177)
    click(sp.rows.crafts, "stats crafts"); tickSeconds(0.2); checkNoErrors("stats crafts")
    check(not visibleTexts():find("Craft stocks", 1, true), "Stats > Crafts still has the old craft stocks box")
  end
  do -- FAL-383: the Buyers headline follows a new character pick without the section being opened
    click(sp.rows.overview, "stats Overview before a character pick"); tickSeconds(0.2)
    local db = A.DB.Get()
    local function head() return ((sp.rows.buyers.headText or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
    local function want() return tostring(A.StatsMore.Buyers(db, A.UI.Range(), A.UI.state.char, time(), A.UI.Extra()).distinct) end
    check(head() == want(), "Stats: the Buyers headline " .. head() .. " should be the account's " .. want())
    local pick
    for _, c in ipairs(A.Query.Chars(db, A.Util.Ruleset())) do
      A.UI.state.char = c
      if want() ~= head() and want() ~= "0" then pick = c; break end
    end
    check(pick, "Stats: the playground data has no character with a buyer count of its own")
    sp:Refresh(); tickSeconds(0.2)
    check(sp.section == "overview" and head() == want(), "Stats: the Buyers headline should follow the character picked: " .. head() .. " vs " .. want())
    A.UI.state.char = nil
    sp:Refresh(); tickSeconds(0.2)
  end
  -- empty data: a character with no records
  A.UI.state.char = "Nobody-Nowhere"
  sp:Refresh(); tickSeconds(0.3); checkNoErrors("stats empty")
  for _, k in ipairs(keys) do
    click(sp.rows[k], "stats empty " .. k); tickSeconds(0.2); checkNoErrors("stats empty " .. k)
  end
  check(sp.stats.empty, "stats should be empty for an unknown character")
  do -- FAL-383: a character with gold from quests or loot but no AH record still gets Money's all-gold table
    local db = A.DB.Get()
    db.other[#db.other + 1] = { id = A.DB.NextId(), t = time() - 3600, char = "Quester-Nowhere", kind = "quest", amount = 123400, source = "Quest" }
    A.Data.Changed()
    A.UI.state.char = "Quester-Nowhere"
    sp:Refresh(); tickSeconds(0.3)
    click(sp.rows.money, "stats Money with only quest gold"); tickSeconds(0.2); checkNoErrors("stats money other gold only")
    check(sp.stats.empty and sp.sections.money:IsShown(), "Stats > Money should show the quest gold of a character without AH records")
    local t = visibleTexts()
    check(t:find("All gold, by source", 1, true) and not t:find("Nothing in this range", 1, true),
      "Stats > Money should show All gold, by source and no Nothing recorded")
    click(sp.rows.overview, "stats Overview with only quest gold"); tickSeconds(0.2); checkNoErrors("stats overview other gold only")
    check(sp.sections.overview:IsShown() and sp.overview and sp.overview.allNet == 123400, "Stats > Overview should show the All gold net of the quest gold")
    click(sp.rows.fees, "stats Fees with only quest gold"); tickSeconds(0.2)
    check(not sp.sections.fees:IsShown() and visibleTexts():find("Nothing in this range", 1, true), "Stats > Fees has no AH record to show")
    table.remove(db.other)
    A.Data.Changed()
    A.UI.state.char = "Nobody-Nowhere"
    sp:Refresh(); tickSeconds(0.3)
  end
  do -- Phases stays usable with no records: markers and their empty states; raid prep is a target set now
    click(sp.rows.phases, "stats phases (empty)"); tickSeconds(0.2); checkNoErrors("stats phases empty")
    check(sp.sections.phases:IsShown(), "Phases is hidden when the range has no records")
    local t = visibleTexts()
    check(t:find("Raids open", 1, true), "Phases does not list the raid marker the v5 migration wrote")
    check(t:find("Raid prep is a dated target set", 1, true), "Phases does not point to Targets for raid prep")
    -- markers are edited here (AHL-175): the buttons ask, the popups write
    local sset_ = A.DB.Get().settings
    local ph = sp.sections.phases
    local shown, realShow = {}, StaticPopup_Show
    StaticPopup_Show = function(which, text, _, data) shown[#shown + 1] = { which = which, text = text, data = data } end
    click(visibleButton("Add marker..."), "add a phase marker")
    check(shown[#shown] and shown[#shown].which == "AHLEDGER_ADD_MARKER", "Add marker... should open the marker popup")
    local box = { editBox = { GetText = function() return "2026-12-20 Test marker" end } }
    StaticPopupDialogs.AHLEDGER_ADD_MARKER.OnAccept(box)
    local found
    for _, m in ipairs(A.Phases.Markers(sset_)) do if m.label == "Test marker" then found = m end end
    check(found, "the marker popup should add the marker")
    check(visibleButton("Remove marker...") and visibleButton("Remove marker..."):IsEnabled(), "Remove marker... is off with a marker to remove")
    StaticPopupDialogs.AHLEDGER_REMOVE_MARKER.OnAccept(nil, found.id)
    found = nil
    for _, m in ipairs(A.Phases.Markers(sset_)) do if m.label == "Test marker" then found = m end end
    check(not found, "the remove popup should drop the marker")
    StaticPopup_Show = realShow
    -- many markers (AHL-169): the before/after list moves down under the marker list and its Compare button; the list
    -- shows a window of markers, so 25 of yours plus the event markers still leave the compare block its room
    local manyM = {}
    for i = 1, 25 do manyM[i] = A.Phases.Add(sset_, string.format("2026-10-%02d", i), "Many markers check " .. i) end
    local w0, h0 = win:GetSize()
    win:SetSize(840, 498)
    for _, offset in ipairs({ 0, 2 }) do
      A.UI.Skin.ApplyTextSize(offset); ph.Refresh(); tickSeconds(0.3)
      local cyc, head
      for _, e in ipairs(PG.frameOrder()) do local f = e.f
        if f._cname == "Button" and visible(f) and f._fs and (f._fs:GetText() or ""):find("^Compare around") then cyc = f end
      end
      for _, child in ipairs({ ph:GetChildren() }) do
        for _, r in ipairs({ child:GetRegions() }) do
          if r._cname == "FontString" and r:IsShown() and (r:GetText() or ""):upper():find("^BEFORE AND AFTER") then head = r end
        end
      end
      check(cyc and head, "Phases: no Compare button or Before and after heading with many markers at +" .. offset)
      if cyc and head then
        local _, cb = cyc:GetRect()
        local _, hb, _, hh = head:GetRect()
        check(cb >= hb + hh, string.format("Phases: the Compare button (bottom %.0f) sits over the Before and after heading (top %.0f) with %d markers at text size +%d",
          cb, hb + hh, #A.Phases.All(sset_, time()), offset))
        local vt = visibleTexts():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
        check(vt:find(": Compare around steps through them", 1, true), "Phases: a long marker list does not say how many are hidden")
        check(not vt:find("[^%d]0 earlier") and not vt:find("[^%d]0 later"), "Phases: the hidden-markers line names a side with none hidden")
      end
    end
    for _, m in ipairs(manyM) do A.Phases.Remove(sset_, m.id) end
    A.UI.Skin.ApplyTextSize(0); win:SetSize(w0, h0); ph.Refresh(); tickSeconds(0.3)
  end
  A.UI.state.char = nil
  sp:Refresh(); tickSeconds(0.3)
  click(sp.rows.overview, "stats back to Overview")
  A.Mode.Set(false); tickSeconds(0.3)
end
goTo("Ledger", "ledger")

-- global range buttons: one setting for every page
for _, r in ipairs({ { "24 hours", "1d" }, { "7 days", "7d" }, { "All time", "all" }, { "30 days", "30d" } }) do
  click(menuEntry(openMenu(view.rangeDrop, "Ledger range menu"), r[1]), "range " .. r[1])
  check(A.UI.Range() == r[2], "range " .. r[1] .. " did not set the global range")
  tickSeconds(0.25); checkNoErrors("range " .. r[2])
end
check(A.DB.Get().settings.marketRange == nil, "marketRange setting should not exist")

-- Ledger: a source row opens Stats > Money, recent activity click opens Activity
-- FAL-480: Shift-click on an item row no longer opens that item in Market (the peek's Open in Market does)
local function shiftKeepsMarketClosed(r, what)
  check(r, "no row frame for " .. what .. " (shift-click)")
  if not r then return end
  local page0 = view.page
  PG.setMods(true); click(r, what .. " (shift)"); PG.setMods(); tickSeconds(0.25); checkNoErrors(what .. " shift-click")
  check(view.page == page0 and view.page ~= "market", "shift-click on a " .. what .. " should not open Market (page " .. tostring(view.page) .. ")")
  local w = A.UI.GetWindow()
  if w and w.peek and w.peek.frame:IsShown() then w.peek:Close() end
end
do -- Stats > Characters and Stats > Capital: a character row click filters to it, and the row shows it is the one picked
  local sp = view.pages.stats
  local pro = A.Mode.Pro()
  A.Mode.Set(true); A.UI.OpenPage("stats"); tickSeconds(0.3)
  for _, e in ipairs({ { "chars", "Characters net worth", function() return sp.sections.chars.worthList end },
      { "capital", "Capital characters", function() return sp.sections.capital.charList end } }) do
    sp:Select(e[1]); tickSeconds(0.3)
    local rows = e[3]().rows or {}
    check(#rows >= 2, e[2] .. ": the test needs two character rows, not " .. #rows)
    local function frameOf(d) return rowWhere(function(x) return x == d end) end
    local r = rows[1] and frameOf(rows[1])
    if r then
      local char = rows[1].char
      click(r, e[2] .. " row"); tickSeconds(0.3)
      check(A.UI.state.char == char and visibleButton("Filters (1)"), e[2] .. ": the click should filter to " .. tostring(char))
      -- the count fits on the button at the largest text size in the smallest window
      local w0, h0 = win:GetSize()
      win:SetSize(840, 498); A.UI.Skin.ApplyTextSize(2); tickSeconds(0.3)
      local fb, fs = view.filters, view.filters.fs
      local tw = fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth()
      check(fb:GetText() == "Filters (1)" and tw + 16 <= fb:GetWidth(), e[2] .. ": \"Filters (1)\" is cut off at the largest text size (" .. tw .. " + the 16 padding in " .. fb:GetWidth() .. ")")
      A.UI.Skin.ApplyTextSize(0); win:SetSize(w0, h0); tickSeconds(0.3)
      rows = e[3]().rows or {}
      local picked, other
      for _, d in ipairs(rows) do if d.char == char then picked = frameOf(d) elseif not other then other = frameOf(d) end end
      check(picked and picked.sel and picked.sel:IsShown(), e[2] .. ": the picked character's row should show as selected")
      check(not (other and other.sel and other.sel:IsShown()), e[2] .. ": another character's row shows as selected")
    else check(false, e[2] .. ": no visible character row") end
    A.UI.state.char = nil; A.UI.ChangedNow(); tickSeconds(0.3)
  end
  A.Mode.Set(pro); A.UI.OpenPage("ledger"); tickSeconds(0.3)
end
local srcRow = view.pages.ledger.sourceRows[1]
check(srcRow and visible(srcRow), "no visible source row on the ledger")
if srcRow then
  click(srcRow, "source row")
  tickSeconds(0.5); checkNoErrors("source row click")
  check(view.page == "stats", "source row click did not open Stats")
  check(view.pages.stats.section == "money", "source row click did not open Stats > Money")
end
goTo("Ledger", "ledger")
local recentRow
for _, e in ipairs(PG.frameOrder()) do
  local f = e.f
  if f._cname == "Button" and f.badge and f.ago and visible(f) then recentRow = f; break end
end
check(recentRow, "no visible recent activity row")
if recentRow then
  click(recentRow, "recent activity row"); check(view.page == "activity", "recent row did not open Activity")
  local ap = view.pages.activity
  check(ap.view == ((recentRow.e and recentRow.e.other) and "other" or "ah"), "recent row opened the wrong Activity view")
  check((A.UI.Settings().activityView or "ah") == ap.view, "the Activity view a recent row opened is not remembered")
  ap:SetView("ah")
end
goTo("Ledger", "ledger")
do -- Next move opens Results in Detailed; Simple's Stock line links to Capital only in Goblinomics.
  click(lp.layoutButtons.detailed, "Detailed layout"); tickSeconds(0.3)
  local chg = lp.change
  check(chg and visible(chg), "no visible change tile on the ledger")
  if chg then
    click(chg, "Next move tile"); tickSeconds(0.5); checkNoErrors("change tile click")
    check(view.page == "stats" and view.pages.stats.section == "results", "change tile did not open Stats > Results")
  end
  goTo("Ledger", "ledger")
  click(lp.layoutButtons.simple, "Simple layout"); tickSeconds(0.3)
  local stock = lp.stock
  check(stock and visible(stock), "no visible stock line in the net worth box")
  if stock then
    local txt = stock.text:GetText() or ""
    check(txt:find("Stock", 1, true) and txt:find("cost", 1, true) and txt:find("to turn", 1, true), "stock line text: " .. txt)
    local pl, pb, pw, ph = stock:GetParent():GetRect()
    local l, b, w, h = stock:GetRect()
    check(l >= pl and b >= pb and l + w <= pl + pw and b + h <= pb + ph, "stock line sits outside the net worth box")
    click(stock, "ledger stock line"); tickSeconds(0.5); checkNoErrors("stock line click")
    check(view.page == "ledger", "in Ledger mode the stock line is not a link (Capital is Goblinomics only)")
    A.Mode.Set(true); tickSeconds(0.3)
    click(lp.layoutButtons.simple, "Simple in Goblinomics"); tickSeconds(0.3)
    click(stock, "ledger stock line (Goblinomics)"); tickSeconds(0.5); checkNoErrors("stock line click pro")
    check(view.page == "stats" and view.pages.stats.section == "capital", "in Goblinomics the stock line opens Stats > Capital")
    A.UI.OpenPage("ledger"); tickSeconds(0.3)
    click(lp.layoutButtons.detailed, "restore Detailed in Goblinomics"); tickSeconds(0.3)
    A.Mode.Set(false); tickSeconds(0.3); goTo("Ledger", "ledger")
  end
end
goTo("Ledger", "ledger")
click(visibleButton("All activity >"), "All activity link"); check(view.page == "activity", "All activity > did not open Activity")
goTo("Ledger", "ledger")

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
if itemRow and itemRow._pgData.itemID then -- FAL-321: the Market row's own menu keeps its group entries and gains the shared ones
  local es = rightClickMenu(itemRow, "Market row")
  check(menuEntry(es, "Pin to group") or menuEntry(es, "Move to group"), "the Market row menu lost its group entry")
  PG.closeMenu()
  checkItemMenu(itemRow, "Market row", itemRow._pgData.itemID, { skipWatch = true })
end
do -- an item whose name the client has not loaded is not put on the shopping list under its chat placeholder
  local realNameOf, n = A.Market.NameOf, #PG.chat
  A.Market.NameOf = function() return nil end
  A.UI.ToggleShoppingItem(987654)
  A.Market.NameOf = realNameOf
  local said = table.concat(PG.chat, "\n", n + 1)
  check(not A.Shopping.Has(A.DB.Get(), 987654),
    "an item with no name yet must not go on the shopping list as \"item 987654\"")
  check(said:find("item 987654: not added to the Ledger Shopping list: name not loaded yet", 1, true), "the chat should say why the item was not added: " .. said)
end
do -- FAL-482: the Ledger Shopping list button's count badge and the pop on an add, through the Market row's own menu
  local Sh, db, Sk = A.Shopping, A.DB.Get(), A.UI.Skin
  local shop = view.shopBtn
  local badge = shop.badge
  local function badgeText() return badge:IsShown() and badge.text:GetText() or nil end
  local function badgeInside(where)
    check(badge:IsShown(), where .. ": the badge should show")
    local bl, bb, bw, bh = badge:GetRect()
    local sl, sb, sw, sh = shop:GetRect()
    local nl, nb, nw, nh = view.nav:GetRect()
    local wl, wb, ww, wh = win:GetRect()
    check(bl and bl + bw <= sl + sw + 0.5 and bw >= bh, where .. ": the badge should end at the button's right edge")
    check(bb + bh <= nb + nh + 0.5 and bb + bh >= sb + sh - 0.5, where .. ": the badge should sit at the button's top edge and inside the nav")
    check(bl >= nl - 0.5 and bl + bw <= nl + nw + 0.5 and bl >= wl and bl + bw <= wl + ww and bb + bh <= wb + wh, where .. ": the badge should stay inside the window")
    local cx, cy = shop.icon:GetCenter()
    -- its bottom edge stays above the icon's middle, unless the text is taller than the button's top half and the room above
    local room = math.max(0, math.min(4, math.floor(nb + nh - (sb + sh) + 0.5)))
    if math.ceil(select(2, Sk.Fonts.small:GetFont())) <= math.floor(sh / 2) - 1 + room then
      check(bb > cy, where .. ": the badge should leave the middle of the icon clear")
    end
    check(bh >= math.ceil(select(2, Sk.Fonts.small:GetFont())), where .. ": the badge should be as tall as the small text")
  end
  Sh.Clear(db); tickSeconds(0.3)
  check(not badge:IsShown() and badge.count == 0, "an empty shopping list shows no badge")
  shop:GetScript("OnEnter")(shop)
  check(tipText():find("The list is empty", 1, true), "the Ledger Shopping list button's tooltip should say the list is empty: " .. tipText())
  shop:GetScript("OnLeave")(shop)
  check(not badge.pop:IsPlaying(), "no pop without an add")
  pickEntry(itemRow, "Market row", "Add to Ledger Shopping list"); PG.tick(0.05)
  check(badgeText() == "1", "adding an item from Market should show 1 on the badge, got " .. tostring(badgeText()))
  check(badge.pop:IsPlaying() and badge.flash:IsPlaying(), "an add should play the pop")
  badgeInside("one item")
  do -- the pop: scale 1.35 to 1 in 0.18 s about the centre; the glow 0 to 0.55 in 0.06 s, then to 0 in 0.24 s
    local sc = badge.pop:GetAnimations()
    check(sc._scaleFrom[1] == 1.35 and sc._scaleTo[1] == 1 and sc:GetDuration() == 0.18 and sc._smoothing == "OUT" and sc._origin[1] == "CENTER", "the badge pop is a 0.18 s scale from 1.35 to 1")
    local up, down = badge.flash:GetAnimations()
    check(up._toAlpha == 0.55 and up:GetDuration() == 0.06 and down._toAlpha == 0 and down:GetDuration() == 0.24 and down:GetOrder() == 2, "the glow flashes 0.55 in 0.06 s and fades in 0.24 s")
    check(badge.pop:GetLooping() == "NONE" and badge.flash:GetLooping() == "NONE", "the pop does not loop")
  end
  shop:GetScript("OnEnter")(shop)
  check(tipText():find("1 item on the list", 1, true), "the tooltip should count the list: " .. tipText())
  shop:GetScript("OnLeave")(shop)
  tickSeconds(0.5)
  check(not badge.pop:IsPlaying() and not badge.flash:IsPlaying(), "the pop is one shot")
  check(badge.glow:GetAlpha() == 0, "the glow ends transparent")
  Sh.Add(db, 900000, "Test item 0"); PG.tick(0.05)
  check(badgeText() == "2" and badge.pop:IsPlaying(), "a second add shows 2 and pops again")
  tickSeconds(0.5)
  Sh.SetQty(db, 900000, 5); PG.tick(0.05)
  check(badgeText() == "6" and not badge.pop:IsPlaying(), "a quantity edit moves the badge to the total quantity (5 + 1) without a pop, got " .. tostring(badgeText()))
  shop:GetScript("OnEnter")(shop)
  check(tipText():find("2 items on the list", 1, true) and tipText():find("6 to buy in all", 1, true), "the tooltip gives the items and the total: " .. tipText())
  shop:GetScript("OnLeave")(shop)
  -- a page switch and a re-show do not pop
  goTo("Ledger", "ledger"); tickSeconds(0.3)
  check(badgeText() == "6" and not badge.pop:IsPlaying(), "a page switch must not pop")
  badgeInside("Ledger page")
  -- removing in the Ledger Shopping list window: 1 and no pop
  click(shop, "Ledger Shopping list button"); tickSeconds(0.3)
  local sw = A.UI.ShoppingFrame()
  click(sw.rows[1].remove, "shopping row x"); tickSeconds(0.3)
  check(badgeText() == "5" and not badge.pop:IsPlaying(), "removing the first item leaves the one with five and does not pop, got " .. tostring(badgeText()))
  click(shop, "Ledger Shopping list button"); tickSeconds(0.3)
  -- 100 items read 99+
  for i = 1, 99 do Sh.Add(db, 900000 + i, "Test item " .. i) end
  tickSeconds(0.3)
  check(Sh.Count(db) == 100 and badgeText() == "99+", "100 items read 99+, got " .. tostring(badgeText()))
  Sh.SetQty(db, 900050, 9999); tickSeconds(0.3)
  check(badgeText() == "99+", "a huge total reads 99+, got " .. tostring(badgeText()))
  shop:GetScript("OnEnter")(shop)
  check(tipText():find("100 items on the list", 1, true) and tipText():find("10102 to buy in all", 1, true), "the tooltip has the exact total: " .. tipText())
  shop:GetScript("OnLeave")(shop)
  Sh.SetQty(db, 900050, 1)
  -- every skin and text size keeps it in the corner
  local w0, h0 = win:GetSize()
  for _, cell in ipairs({ { 960, 588, 0 }, { 840, 498, 4 } }) do
    win:SetSize(cell[1], cell[2]); Sk.ApplyTextSize(cell[3])
    for _, skin in ipairs(A.UI.Themes.order) do
      Sk.SetTheme(skin); tickSeconds(0.3)
      for _, page in ipairs({ { "Market", "market" }, { "Ledger", "ledger" } }) do
        goTo(page[1], page[2]); tickSeconds(0.2)
        badgeInside(skin .. " " .. cell[1] .. "x" .. cell[2] .. " text " .. cell[3] .. " " .. page[2] .. " 99+")
      end
    end
  end
  Sk.ApplyTextSize(0); Sk.SetTheme("stone"); win:SetSize(w0, h0); tickSeconds(0.3)
  for i = 0, 99 do Sh.Remove(db, 900000 + i) end
  Sh.Clear(db); tickSeconds(0.3)
  check(not badge:IsShown(), "clearing the list hides the badge")
  goTo("Market", "market")
  checkNoErrors("shopping badge")
end
if itemRow then -- AHL-167: the Market trend, summary and footer identify the same period as the dropdown.
  local Sk, key = A.UI.Skin, mv.sel
  local w0, h0 = win:GetSize()
  local saved = A.UI.Settings().range
  local function chips(where, short)
    local tx = visibleTexts()
    check(tx:find("NET PROFIT · " .. short, 1, true) or tx:find("NET · " .. short, 1, true)
      or tx:find("NET PROFIT · " .. short:gsub("d$", " days"), 1, true), where .. ": Net profit does not name the range")
    local _, rangeLines = tx:gsub(short .. ":", "")
    check(rangeLines >= 2, where .. ": item trend or range summary does not name the range")
    for _, key in ipairs({ "change", "net", "sold" }) do
      local b = mv.results.header.buttons[key]
      if key ~= "sold" or visible(b) then
        check(visible(b) and b.fs:GetText():sub(-#short - 1) == "\n" .. short,
          where .. ": Market column " .. key .. " does not show the range")
        check(b.fs:GetStringWidth() <= b:GetWidth() - 14 + 0.5 and b.fs:GetStringHeight() <= b:GetHeight(),
          where .. ": Market column " .. key .. " header is cut off")
      end
    end
  end
  A.UI.Settings().range = nil; view:Refresh(); tickSeconds(0.3)
  chips("Ledger Market default", "30d")
  A.Mode.Set(true); tickSeconds(0.3); goTo("Market", "market"); tickSeconds(0.3)
  chips("Goblinomics Market default", "7d")
  click(menuEntry(openMenu(view.rangeDrop, "Market range menu"), "90 days"), "Market range 90 days"); tickSeconds(0.3)
  win:SetSize(840, 498); Sk.ApplyTextSize(4)
  for _, skin in ipairs({ "blizzard", "stone", "terminal" }) do
    Sk.SetTheme(skin); tickSeconds(0.3)
    chips(skin .. " minimum Market window", "90d")
  end
  Sk.ApplyTextSize(0); Sk.SetTheme("stone"); win:SetSize(w0, h0)
  A.UI.Settings().range = saved; A.Mode.Set(false); tickSeconds(0.3); goTo("Market", "market"); mv:Select(key)
  tickSeconds(0.3)
end
if itemRow then -- FAL-360: a drag of the window's resize grip restacks the Market detail header, as a refresh does
  local Sk, key, det = A.UI.Skin, mv.sel, mv.detail
  local w0, h0 = win:GetSize()
  local function drag(dx, dy) -- the real grip, a few mouse steps; dy > 0 drags down
    local gx, gy = win.grip:GetCenter()
    local sx, sy = gx, PG.SH - gy
    PG.mouseDown(sx, sy, 1); PG.tick(0.05)
    for i = 1, 4 do PG.mouseMove(sx + dx * i / 4, sy + dy * i / 4); PG.tick(0.05) end
    PG.mouseUp(sx + dx, sy + dy, 1); tickSeconds(0.3)
  end
  -- every line of the header whole, inside it, and the name, price, value and range lines each under the one above
  local function headWhole(where)
    local head, col = det.head, {}
    for _, r in ipairs({ head:GetRegions() }) do
      if r.GetText and visible(r) and (r:GetText() or "") ~= "" then
        local lay = PG.textLayout(r, r:GetWidth())
        check(not lay.cut and lay.h <= r:GetHeight() + 0.5,
          where .. ": the detail header line '" .. r:GetText() .. "' is cut at width " .. math.floor(r:GetWidth()))
        check(r:GetBottom() >= head:GetBottom() - 0.5, where .. ": '" .. r:GetText() .. "' hangs below the detail header")
        if math.abs(r:GetLeft() - (head:GetLeft() + 54)) < 1 then col[#col + 1] = r end
      end
    end
    table.sort(col, function(a, b) return a:GetTop() > b:GetTop() end)
    for i = 2, #col do -- 2 px: a line box's leading may touch the next one; a line left unstacked overlaps by a whole line
      check(col[i]:GetTop() <= col[i - 1]:GetBottom() + 2,
        where .. ": '" .. col[i]:GetText() .. "' overlaps '" .. col[i - 1]:GetText() .. "' in the detail header")
    end
  end
  local set = A.DB.Get().settings
  local size0, point0 = set.windowSize, { win:GetPoint(1) }
  Sk.ApplyTextSize(4); win:SetSize(1280, 760); tickSeconds(0.3)
  -- the selected item, a long name that wraps to two lines in the narrow pane (FAL-355), and AH Gold Gains' fitted title
  for _, k in ipairs({ key, "gr:15150:2", A.Market.GOLD_KEY }) do
    mv:Select(k); tickSeconds(0.3)
    check(mv.sel == k, "Market: could not select " .. k)
    headWhole("Market " .. k .. " at 1280x760")
    drag(-440, -262)
    check(math.abs(win:GetWidth() - 840) < 1, "the grip drag did not narrow the window to 840, got " .. win:GetWidth())
    headWhole("Market " .. k .. " dragged to 840x498")
    drag(440, 262)
    headWhole("Market " .. k .. " dragged back to 1280x760")
  end
  Sk.ApplyTextSize(0); set.windowSize = size0
  win:SetSize(w0, h0); win:ClearAllPoints(); win:SetPoint(unpack(point0)); mv:Select(key); tickSeconds(0.3)
  checkNoErrors("FAL-360 detail header resize")
end
click(visibleButton("Line"), "Line button")
check(visibleButton("Candles"), "mode did not switch to Candles")
tickSeconds(0.5); checkNoErrors("candles")
click(visibleButton("Candles"), "Candles button")
check(visibleButton("Line"), "mode did not switch back to Line")
-- Indicator toggles: each click flips the saved setting and redraws without errors
for _, t in ipairs(A.Indicators.TOGGLES) do
  local b = visibleButton(t.label)
  local before = A.Indicators.Config(A.DB.Get().settings)[t.key]
  click(b, t.label .. " toggle")
  check(A.Indicators.Config(A.DB.Get().settings)[t.key] == not before, t.label .. " toggle did not flip the setting")
  check(mv.detail.toggles[t.key].selected == not before, t.label .. " toggle did not change its selected look")
  tickSeconds(0.3); checkNoErrors("indicator " .. t.key)
end
do -- Ctrl: only this line; Shift: every line; Alt: flip the others
  local oldShift, oldCtrl, oldAlt = IsShiftKeyDown, IsControlKeyDown, IsAltKeyDown
  local function ind() return A.Indicators.Config(A.DB.Get().settings) end
  local saved = {}
  for k, v in pairs(ind()) do saved[k] = v end
  IsControlKeyDown = function() return true end
  click(visibleButton("SMA 7"), "SMA ctrl")
  for _, t in ipairs(A.Indicators.TOGGLES) do check(ind()[t.key] == (t.key == "sma") and mv.detail.toggles[t.key].selected == (t.key == "sma"), "ctrl-click did not leave only SMA: " .. t.key) end
  IsControlKeyDown = function() return false end
  IsShiftKeyDown = function() return true end
  click(visibleButton("BB 20"), "BB shift")
  for _, t in ipairs(A.Indicators.TOGGLES) do check(ind()[t.key] == true, "shift-click did not turn on " .. t.key) end
  IsShiftKeyDown = function() return false end
  IsAltKeyDown = function() return true end
  click(visibleButton("Supply"), "Supply alt")
  for _, t in ipairs(A.Indicators.TOGGLES) do check(ind()[t.key] == (t.key == "supply"), "alt-click did not flip " .. t.key) end
  IsShiftKeyDown, IsControlKeyDown, IsAltKeyDown = oldShift, oldCtrl, oldAlt
  for k, v in pairs(saved) do ind()[k] = v; if mv.detail.toggles[k] then mv.detail.toggles[k]:SetSelected(v) end end
  mv.detail:Refresh()
  tickSeconds(0.3); checkNoErrors("indicator modifiers")
end
do
  local ind = A.Indicators.Config(A.DB.Get().settings)
  check(ind.bb and ind.sma and ind.ema and ind.supply and ind.ref, "indicator settings after toggling every button (all start off)")
  local spec = mv.detail.chart.spec
  check(spec.price and spec.price.lines and #spec.price.lines == 2, "SMA and EMA lines missing from the chart spec")
  check(spec.price and spec.price.refs and #spec.price.refs >= 1, "Hist / Mkt reference lines missing")
  check(spec.bars and spec.bars.mode == "supply", "supply bars missing from the chart spec")
  click(visibleButton("Hist / Mkt"), "Hist / Mkt toggle")
  check(#mv.detail.chart.spec.price.refs == 0, "reference lines should be off after the toggle")
  tickSeconds(0.3); checkNoErrors("indicator refs")
  for _, t in ipairs(A.Indicators.TOGGLES) do
    if t.key ~= "ref" then click(visibleButton(t.label), t.label .. " toggle off") end
  end
  check(mv.detail.chart.spec.bars.mode == "stack", "volume bars did not come back")
  -- band, indicator lines, reference tags and supply bars drawn from a synthetic spec
  local pp, band, ln = {}, {}, {}
  for d = 1, 30 do
    pp[d] = { day = d, lo = 100 + d, hi = 110 + d, val = 100 + d }
    band[d] = { day = d, lo = 95 + d, hi = 115 + d }
    ln[d] = { day = d, v = 102 + d }
  end
  local sup = {}
  for d = 1, 30 do sup[d] = { day = d, a = 31 - d, up = d % 2 == 0 } end -- full-height bars under the title's corner
  local before = #PG.drawList()
  mv.detail.chart:SetData({ xmin = 1, xmax = 30, points = pp, formatX = tostring,
    price = { mode = "line", ymin = 90, ymax = 150, ticks = { 100, 120, 140 }, format = tostring, pts = pp,
      band = band, lines = { { key = "orange", pts = ln } }, refs = { { label = "Hist", v = 125, key = "green" }, { label = "Mkt", v = 118, key = "gold" } } },
    bars = { mode = "supply", ymin = 0, ymax = 30, pts = sup, labels = { "30", "0" }, title = "Supply: 30" } })
  tickSeconds(0.3); checkNoErrors("chart overlays")
  check(#PG.drawList() > before, "overlays drew nothing extra")
  local ct = visibleTexts()
  check(ct:find("Hist 125", 1, true) and ct:find("Mkt 118", 1, true), "reference tags not drawn")
  check(ct:find("Supply: 30", 1, true), "supply label not drawn")
  -- the bars title sits in its own strip: no bar, grid line or fill of the chart under its text
  do
    local canvas, atoms, under = mv.detail.chart.canvas, 0, 0
    local list = PG.drawList(true)
    for _, p in ipairs(list) do
      if p.k == "t" and p.o and p.o:GetText() == "Supply: 30" then
        atoms = atoms + 1
        local l, r = p.x, p.x + PG.measure(p.s, p.sz)
        local t, b = p.y - p.sz / 2, p.y + p.sz / 2
        for _, q in ipairs(list) do
          if q.k == "r" and q.o and q.o.GetParent and q.o:GetParent() == canvas and (q.a or 1) > 0.05
            and q.x < r and q.x + q.w > l and q.y < b and q.y + q.h > t then under = under + 1 end
        end
      end
    end
    check(atoms > 0, "supply title not in the draw list")
    check(under == 0, "the bars title is drawn over " .. under .. " chart region(s)")
  end
  mv.detail:Refresh()
end
-- AH Gold Gains is no list row; the detail still draws it (links)
check(not rowWhere(function(d) return d.kind == "gold" end), "the Market list should hold no gold rows")
mv:Select(A.Market.GOLD_KEY)
tickSeconds(0.5); checkNoErrors("gold")
-- AH Gold Gains export: the chart's buckets, hours for a day or less, days beyond
do
  local savedRange = A.UI.Range()
  local db = A.DB.Get()
  db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = time() - 120, itemName = "Hourly export item", qty = 1, gross = 5000,
    cut = 0, depositBack = 0, char = "Aldric-Normal", house = "Normal-Alliance" }
  A.Data.Changed()
  for _, c in ipairs({ { "1d", "^%d+%-%d+%-%d+ %d+:00$" }, { "all", "^%d+%-%d+%-%d+$" } }) do
    A.UI.SetRange(c[1]); A.UI.ChangedNow(); tickSeconds(0.3)
    local csv = mv.detail:Export() or ""
    local rows, bad = 0, 0
    for d in csv:gmatch("\n([^,\n]*),") do
      rows = rows + 1
      if not d:find(c[2]) then bad = bad + 1 end
    end
    local now = time()
    local spec = A.Chart.GoldSpec(A.Query.Scoped(db, nil, now), A.Market.StartT(c[1], now), now)
    check(csv:find("^Date,In,Out,Net,Cumulative\n") and rows > 0 and bad == 0 and rows == #spec.points,
      "AH Gold Gains export at " .. c[1] .. " should date its rows as its chart buckets (" .. bad .. " of " .. rows
      .. " off, chart " .. #spec.points .. ")")
    check(spec.price and spec.price.base == 0, "the profit curve's fill should run to 0 at " .. c[1])
  end
  table.remove(db.sales); A.Data.Changed()
  A.UI.SetRange(savedRange); A.UI.ChangedNow(); tickSeconds(0.3)
end
-- Title bar net worth: what the account is worth (the Ledger page's Net worth TOTAL); click opens the Ledger page with
-- its chart on Net worth, not Market
local function titleWorthNow() -- the net worth now on the current realm, for Filters' character or the account
  local nw = A.Wallet.NetWorth(A.DB.Get(), A.UI.state.char, time() - 86400, time(), A.UI.Extra().realm)
  return nw[#nw].value
end
do
  check(visible(view.gold) and view.gold.text:GetText() == A.Util.CoinsShort(titleWorthNow()), "the title bar should show the net worth")
  check(view.gold:GetRight() <= view.gear:GetLeft(), "the title bar net worth should sit left of the cog")
end
do -- the tooltip splits it into cash, items and the gold waiting in the mailbox (only when there is some)
  local db = A.DB.Get()
  local c = next(db.gold)
  local function tip() view.gold:GetScript("OnEnter")(view.gold); local t = tipText(); view.gold:GetScript("OnLeave")(view.gold); return t end
  local t = tip()
  check(t:find("Net worth", 1, true) and t:find("Cash", 1, true) and t:find("Items and postings", 1, true) and not t:find("in the mailbox", 1, true) and not t:find("cut", 1, true),
    "the title bar tooltip should split the net worth, with no mailbox line without mailbox gold and no after-the-cut note: " .. t)
  local before = titleWorthNow()
  A.Inventory.SetMailGold(db, c, 123456, time()); view:Refresh()
  t = tip()
  check(t:find("Gold in the mailbox", 1, true) and t:find(A.Util.Coins(123456, true), 1, true), "the title bar tooltip should show the mailbox gold: " .. t)
  check(titleWorthNow() == before + 123456 and view.gold.text:GetText() == A.Util.CoinsShort(before + 123456),
    "the title bar number should count the mailbox gold")
  A.Inventory.SetMailGold(db, c, 0, time()); view:Refresh()
  check(not tip():find("in the mailbox", 1, true) and view.gold.text:GetText() == A.Util.CoinsShort(before),
    "an emptied mailbox should leave the tooltip line and the number")
end
click(view.gold, "title bar net worth")
tickSeconds(0.25); checkNoErrors("title bar net worth")
do
  local lp = view.pages.ledger
  local panel = lp.panels[2]
  check(view.page == "ledger" and visible(lp.frame), "the title bar net worth should open the Ledger page, got " .. tostring(view.page))
  check(lp:ChartView() == "worth" and visible(lp.goldChart.frame) and not visible(lp.chart.frame) and lp.chartButtons.worth.selected,
    "the title bar net worth should show the Ledger chart on Net worth")
  check(lp.goldChart.spec.points[#lp.goldChart.spec.points].value == titleWorthNow() and view.gold.text:GetText() == A.Util.CoinsShort(titleWorthNow()),
    "the Net worth chart's last value should be the title bar number")
  click(lp.chartButtons.gold, "Gold"); checkNoErrors("Ledger chart: Gold")
  check(lp:ChartView() == "gold" and visible(lp.goldChart.frame) and not visible(lp.chart.frame), "the Gold button should show the Gold view")
  local db, now = A.DB.Get(), time()
  local ws = A.Wallet.Series(db, nil, A.Market.StartT(A.UI.Range(), now), now, A.UI.Extra().realm)
  check(#lp.goldChart.spec.points == #ws and #ws > 0 and lp.goldChart.spec.price, "the Gold view should draw the gold held per day of the range")
  check(panel.total:GetText():find(A.Util.CoinsShort(ws[#ws].value), 1, true), "the Gold view's head should show the gold held now")
  check(visibleTexts():find("Your gold", 1, true) and not visibleTexts():find("Profit curve", 1, true), "the Gold view should name itself")
  check(lp.chartButtons.gold.selected and not lp.chartButtons.profit.selected, "the Gold button should read as picked")
  check(lp:Export():match("^[^\n]*") == "Date,Gold,Change", "the Gold view should export Date, Gold, Change")
  click(lp.chartButtons.profit, "Profit"); checkNoErrors("Ledger chart: Profit")
  check(lp:ChartView() == "profit" and visible(lp.chart.frame) and not visible(lp.goldChart.frame) and visibleTexts():find("Profit curve", 1, true),
    "the Profit button should bring the profit curve back")
  check(not lp:Export():match("^[^\n]*"):find("Gold", 1, true), "the Profit view should export its own columns")
  -- a Net worth row picks its character in Filters and shows Net worth, on the Ledger page
  local row
  for _, e in ipairs(PG.frameOrder()) do
    local d = e.f.d
    if type(d) == "table" and d.char and d.gold and e.f.cells and visible(e.f) then row = e.f; break end
  end
  local picked = row and row.char -- the list narrows to this character once picked: the row is reused
  click(row, "Net worth row")
  tickSeconds(0.25); checkNoErrors("Net worth row")
  check(picked and view.page == "ledger" and A.UI.state.char == picked, "a Net worth row should stay on the Ledger page and pick its character")
  check(lp:ChartView() == "worth" and visible(lp.goldChart.frame) and not visible(lp.chart.frame) and lp.chartButtons.worth.selected,
    "a Net worth row should show the Net worth view")
  check(picked and #lp.goldChart.spec.points == #A.Wallet.NetWorth(db, picked, A.Market.StartT(A.UI.Range(), time()), time(), A.UI.Extra().realm),
    "the Net worth view should follow the character the row picked")
  check(lp.goldChart.spec.points[#lp.goldChart.spec.points].value == A.Wallet.PerChar(db, picked, time(), A.UI.Extra().realm)[1].value,
    "the Net worth chart should end on the Net worth row's value")
  check(view.gold.text:GetText() == A.Util.CoinsShort(A.Wallet.PerChar(db, picked, time(), A.UI.Extra().realm)[1].value),
    "the title bar should show the picked character's net worth, its Net worth row's value")
  click(lp.chartButtons.profit, "Profit again")
  A.UI.state.char = nil; A.UI.ChangedNow()
  -- the Net worth button: gold plus items per day, named in the head, exported with its parts
  click(lp.chartButtons.worth, "Net worth button"); checkNoErrors("Ledger chart: Net worth")
  do
    local nw = A.Wallet.NetWorth(db, nil, A.Market.StartT(A.UI.Range(), time()), time(), A.UI.Extra().realm)
    check(lp:ChartView() == "worth" and visible(lp.goldChart.frame) and not visible(lp.chart.frame), "the Net worth button should show the Net worth view")
    check(#nw > 0 and #lp.goldChart.spec.points == #nw and lp.goldChart.spec.points[#nw].value == nw[#nw].value, "the Net worth view should draw gold plus items per day")
    check(panel.total:GetText():find(A.Util.CoinsShort(nw[#nw].value), 1, true), "the Net worth view's head should show the net worth now")
    check(panel.title:GetText():find("Net worth", 1, true) and not visibleTexts():find("Profit curve", 1, true), "the Net worth view should name itself")
    check(lp:Export():match("^[^\n]*") == "Date,Gold,Items,Mail,Net worth", "the Net worth view should export its parts and the net worth")
    local _, n = lp:Export():gsub("\n", "\n")
    check(n == #nw, "the Net worth export should hold a row per day, got " .. tostring(n))
    -- gold waiting in a mailbox is a part of it: in the last point, the head and the export
    local mc = next(db.gold)
    A.Inventory.SetMailGold(db, mc, 123456, time()); lp:Refresh()
    local nw2 = A.Wallet.NetWorth(db, nil, A.Market.StartT(A.UI.Range(), time()), time(), A.UI.Extra().realm)
    check(nw2[#nw2].mail == 123456 and nw2[#nw2].value == nw[#nw].value + 123456 and lp.goldChart.spec.points[#nw2].value == nw2[#nw2].value,
      "the Net worth view should count the mailbox gold")
    check(lp:Export():find(",123456," .. nw2[#nw2].value .. "\n?$"), "the Net worth export should write the mailbox gold")
    A.Inventory.SetMailGold(db, mc, 0, time()); lp:Refresh()
  end
  -- a character on another ruleset counts nowhere: not in the title bar gold, the Gold and Net worth charts, nor the rows
  do
    local t = time()
    local day = A.Wallet.DayOf(t)
    db.gold["Grisk-PvP"] = { [day] = 777777777 }
    db.worth = db.worth or {}; db.worth["Grisk-PvP"] = { [day] = 555555555 }
    db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = t - 60, itemName = "Other realm item", qty = 1, gross = 99999,
      cut = 0, depositBack = 0, char = "Grisk-PvP", house = "PvP-Horde", ah = "faction" }
    A.Data.Changed(); tickSeconds(0.25)
    local ws = A.Wallet.Series(db, nil, t - 86400, t, A.UI.Extra().realm)
    local nw = A.Wallet.NetWorth(db, nil, A.Market.StartT(A.UI.Range(), t), t, A.UI.Extra().realm)
    check(view.gold.text:GetText() == A.Util.CoinsShort(nw[#nw].value), "the title bar net worth should leave out a character on another ruleset")
    check(lp.goldChart.spec.points[#lp.goldChart.spec.points].value == nw[#nw].value, "the Net worth chart should leave out a character on another ruleset")
    local rows = 0
    for _, e in ipairs(PG.frameOrder()) do
      local d = e.f.d
      if type(d) == "table" and d.char and d.gold and e.f.cells and visible(e.f) then
        rows = rows + 1
        check(d.char ~= "Grisk-PvP", "a Net worth row lists a character on another ruleset")
      end
    end
    check(rows > 0, "the Net worth rows should still list characters")
    click(lp.chartButtons.gold, "Gold button")
    check(lp.goldChart.spec.points[#lp.goldChart.spec.points].value == ws[#ws].value, "the Gold chart should leave out a character on another ruleset")
    db.gold["Grisk-PvP"], db.worth["Grisk-PvP"] = nil, nil
    table.remove(db.sales); A.Data.Changed()
  end
  -- Filters pick one character: every Ledger chart view follows it, and All characters brings the rest back
  do
    local fe = openMenu(view.filters, "Filters (Ledger charts)")
    click(menuEntry(fe, "Aldric-Normal"), "filter one character")
    tickSeconds(0.25); checkNoErrors("Ledger charts one character")
    local t = time()
    check(#A.Wallet.Chars(db, A.UI.state.char) == 1, "the wallet should cover one character")
    check(#lp.goldChart.spec.points == #A.Wallet.Series(db, "Aldric-Normal", A.Market.StartT(A.UI.Range(), t), t, A.UI.Extra().realm),
      "the Gold view should follow the character Filters picked")
    click(lp.chartButtons.worth, "Net worth button, one character")
    check(#lp.goldChart.spec.points == #A.Wallet.NetWorth(db, "Aldric-Normal", A.Market.StartT(A.UI.Range(), t), t, A.UI.Extra().realm),
      "the Net worth view should follow the character Filters picked")
    fe = openMenu(view.filters, "Filters (Ledger charts again)")
    click(menuEntry(fe, "All characters"), "filter all characters")
    click(lp.chartButtons.profit, "Profit, all characters")
    tickSeconds(0.25)
  end
  -- the chart needs nothing from Market: with the module off the title bar net worth stays and still opens it
  A.Modules.Set("market", false); view:Refresh()
  check(visible(view.gold), "the title bar net worth should stay with Market off")
  click(view.gold, "title bar net worth, Market off")
  check(view.page == "ledger" and lp:ChartView() == "worth" and visible(lp.goldChart.frame), "the title bar net worth should open Ledger Net worth with Market off")
  click(lp.chartButtons.profit, "Profit, Market off")
  A.Modules.Set("market", true); view:Refresh()
end
-- Filters list characters and auction houses only
do
  local fe
  -- Filters hold characters and auction houses only, and only the current realm's characters: a record on another
  -- realm (ruleset) lists no character and counts nowhere
  local db = A.DB.Get()
  local before = A.Query.Totals(db, "all", nil, time(), A.UI.Extra()).gross
  db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = time() - 60, itemName = "Other realm item", qty = 1, gross = 99999,
    cut = 0, depositBack = 0, char = "Grisk-PvP", house = "PvP-Horde", ah = "faction" }
  A.Data.Changed(); tickSeconds(0.2)
  fe = openMenu(view.filters, "Filters (realm)")
  check(menuEntry(fe, "Aldric-Normal") and not menuEntry(fe, "Grisk-PvP"), "Filters should list only the current realm's characters")
  check(not menuEntry(fe, "All items") and not menuEntry(fe, "All realms"), "Filters should hold characters and auction houses only")
  if PG.menu then PG.menu:Hide() end
  check(A.Query.Totals(db, "all", nil, time(), A.UI.Extra()).gross == before, "a record on another realm should not count")
  table.remove(db.sales); A.Data.Changed(); tickSeconds(0.2)
end
-- time filters: one dropdown named after the range lists every range shortest first; never picked reads 30 days
do
  local sset = A.DB.Get().settings
  sset.range = nil; view:Refresh()
  check(A.UI.Range() == "30d" and view.rangeDrop:GetText() == "30d", "a range never picked should read 30d in Ledger mode")
  local entries = openMenu(view.rangeDrop, "range menu (order)")
  local got = {}
  for _, r in ipairs(entries) do got[#got + 1] = r.txt:GetText() end
  check(table.concat(got, ",") == "This session,Today,24 hours,Since weekly reset,7 days,30 days,90 days,All time",
    "range menu entries: " .. table.concat(got, ","))
  click(menuEntry(entries, "30 days"), "range 30 days")
end
for _, r in ipairs({ { "This session", "session", "Session" }, { "Today", "today", "Today" }, { "Since weekly reset", "reset", "Reset" }, { "90 days", "90d", "90d" } }) do
  click(menuEntry(openMenu(view.rangeDrop, "range menu"), r[1]), "range " .. r[1])
  check(A.UI.Range() == r[2], "range " .. r[2] .. " not set")
  check(view.rangeDrop:GetText() == r[3], "the range dropdown should read " .. r[3])
  for _, p in ipairs({ { "Ledger", "ledger" }, { "Activity", "activity" }, { "Market", "market" }, { "Goblinomics", "goldmaking" }, { "Stats", "stats" } }) do
    goTo(p[1], p[2]); checkNoErrors("range " .. r[2] .. " " .. p[2])
  end
  goTo("Market", "market")
end
click(menuEntry(openMenu(view.rangeDrop, "range menu (back)"), "30 days"), "range 30 days again")
check(A.UI.Range() == "30d", "range 30d not restored")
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
  -- typing is debounced: a burst of letters is one search after the pause; Enter and an emptied box act at once
  do
    local runs, realRefresh = 0, mv.Refresh
    mv.Refresh = function(self, ...) runs = runs + 1; return realRefresh(self, ...) end
    search:SetText("")
    tickSeconds(0.3); runs = 0
    for ch in ("copper"):gmatch(".") do PG.char(ch) end
    check(runs == 0 and mv.query == "", "typing searched per keystroke (" .. runs .. " refreshes, query=" .. tostring(mv.query) .. ")")
    tickSeconds(0.3)
    check(runs == 1 and mv.query == "copper", "a burst of letters should search once after the pause (" .. runs .. " refreshes, query=" .. tostring(mv.query) .. ")")
    PG.key("Backspace"); PG.key("Backspace")
    PG.key("Enter")
    check(mv.query == "copp", "Enter should search at once (query=" .. tostring(mv.query) .. ")")
    click(search, "market search box (again)")
    for _ = 1, 4 do PG.key("Backspace") end
    check(mv.query == "", "emptying the box should clear the search at once (query=" .. tostring(mv.query) .. ")")
    for ch in ("linen"):gmatch(".") do PG.char(ch) end
    tickSeconds(0.3)
    mv.Refresh = realRefresh
    check(mv.query == "linen", "typing did not come back to the market search (query=" .. tostring(mv.query) .. ")")
  end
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
do -- the chips, the search and the sort work on the events already built; a data change builds them again
  local Q, F = A.Query, A.Flips
  local realActivity, realFlip, builds, flips = Q.Activity, F.SaleFlip, 0, 0
  local function header(key) for _, b in ipairs(ap.feed.headers) do if b.col.key == key then return b end end end
  local seen = {}
  Q.Activity = function(...) builds = builds + 1; return realActivity(...) end
  F.SaleFlip = function(...) flips = flips + 1; return realFlip(...) end
  local ok, err = pcall(function()
    for _, pro in ipairs({ false, true }) do
      A.Mode.Set(pro); tickSeconds(0.3)
      goTo("Activity", "activity")
      ap:Refresh()
      local b0, f0, n0 = builds, flips, feedCount()
      click(visibleButton("Sold"), "Sold chip (cache)"); click(visibleButton("Sold"), "Sold chip (cache) again")
      click(header("amount"), "Amount header (cache)")
      ap.searchBox:SetText("silk"); ap.searchBox:SetText("")
      local b1, f1, n1 = builds, flips, feedCount()
      A.Data.Changed(); tickSeconds(0.3)
      ap:Refresh()
      seen[#seen + 1] = { pro = pro, builds = b1 - b0, flips = f1 - f0, same = n1 == n0, rebuilt = builds > b1 }
    end
    -- leaving the page drops the events (they are most of the page's memory); coming back builds them once
    goTo("Ledger", "ledger")
    seen.hidden = builds
    goTo("Activity", "activity")
    seen.shown = builds
    ap:Refresh(); ap.searchBox:SetText("a"); ap.searchBox:SetText("")
    seen.after = builds
  end)
  Q.Activity, F.SaleFlip = realActivity, realFlip
  check(ok, "the Activity cache test failed: " .. tostring(err))
  for _, r in ipairs(seen) do
    check(r.builds == 0 and r.flips == 0, "chips, sort and search queried the records again (pro=" .. tostring(r.pro) .. ": "
      .. r.builds .. " builds, " .. r.flips .. " flips)")
    check(r.same, "the feed changed after the chips, sort and search were undone (pro=" .. tostring(r.pro) .. ")")
    check(r.rebuilt, "a data change did not rebuild the activity events (pro=" .. tostring(r.pro) .. ")")
  end
  check(seen.shown == (seen.hidden or 0) + 1 and seen.after == seen.shown,
    "leaving Activity should drop its events and coming back should build them once (" .. tostring(seen.hidden) .. " -> "
    .. tostring(seen.shown) .. " -> " .. tostring(seen.after) .. ")")
  ap.feed:SetSort("t", false)
  A.Mode.Set(false); tickSeconds(0.3)
  goTo("Activity", "activity")
end
do -- Activity columns: right-click a header hides one (saved; hiding the sorted one sorts by When, newest first),
  -- dragging a header edge sizes one (saved), dragging a menu row's grip moves its column (saved), Reset columns puts
  -- them all back
  local feed = ap.feed
  local function head(key) for i, b in ipairs(feed.headers) do if b.col.key == key then return b, i end end end
  local function saved() local c = A.UI.Settings().columns; return c and c["activity.feed"] end
  local function pop() return _G.AHLedgerColumnMenu end
  local function columnMenu(key)
    PG.clickFrame((head(key)), 2); PG.tick(0)
    check(pop() and pop():IsShown(), "right-click on the " .. key .. " header opened no column menu")
    local entries = {}
    if pop() then
      for _, r in ipairs(pop().rows) do if r:IsShown() then entries[#entries + 1] = r end end
      entries[#entries + 1] = pop().reset
    end
    return entries
  end
  local function entry(entries, text) for _, r in ipairs(entries) do if r:GetText() == text then return r end end end
  -- a key on the open menu; returns what it passed to SetPropagateKeyboardInput (false: kept from the game, so Escape
  -- closes only the menu and not the Ledger window as well)
  local function keyDown(k)
    local p, got = pop(), nil
    p.SetPropagateKeyboardInput = function(_, v) got = v end
    p:GetScript("OnKeyDown")(p, k); PG.tick(0)
    p.SetPropagateKeyboardInput = nil
    return got
  end
  local function escape()
    check(keyDown("W") == true and pop():IsShown(), "a key other than Escape on the column menu was kept or closed it")
    check(keyDown("ESCAPE") == false, "Escape on the column menu reached the game (it would close the Ledger window too)")
  end
  local qtyH, qi = head("qty")
  local _, ui = head("unit")
  local _, ii = head("itemName")
  local entries = columnMenu("qty")
  check(entry(entries, "Qty") and entry(entries, "Reset columns"), "the column menu lacks Qty or Reset columns")
  check(not entry(entries, "Flip"), "the column menu offers the Flip column in Ledger mode")
  click(entry(entries, "Item"), "Item in the column menu")
  check(not feed.off[ii] and pop():IsShown(), "clicking Item in the column menu hid the item column or closed the menu")
  click(entry(entries, "Qty"), "Qty in the column menu")
  check(feed.off[qi] and feed.w[qi] == 0 and not qtyH:IsVisible(), "hiding Qty left the column on screen")
  check(saved() and saved().hide.qty == true, "the hidden column was not saved")
  check(pop():IsShown() and not entry(entries, "Qty").tick:IsShown(), "the column menu closed or kept Qty ticked")
  escape()
  check(not pop():IsShown(), "Escape left the column menu open")
  click((head("unit")), "UNIT header sort")
  check(feed.sortKey == "unit", "the UNIT header did not sort")
  click(entry(columnMenu("unit"), "Unit"), "Unit in the column menu")
  check(feed.off[ui] and feed.sortKey == "t" and feed.sortAsc == false, "hiding the sorted column kept its sort")
  escape()
  local amH, ai = head("amount")
  local whenH, wi = head("t")
  check(not head("char").grip:IsVisible(), "the last column has a resize grip")
  local function drag(b, dx)
    tickSeconds(0.1)
    check(b.grip and b.grip:IsVisible(), "the " .. b.col.key .. " header has no resize grip")
    local gx, gy = b.grip:GetCenter()
    PG.mouseDown(gx, PG.SH - gy, 1); PG.tick(0)
    PG.mouseMove(gx + dx, PG.SH - gy); PG.tick(0)
    PG.mouseUp(gx + dx, PG.SH - gy, 1); PG.tick(0)
    PG.mouseMove(gx + dx + 30, PG.SH - gy); PG.tick(0) -- the button is up: no more sizing
  end
  local w0 = feed.w[ai]
  drag(amH, 40)
  check(feed.w[ai] == w0 + 40, "dragging the Amount edge 40 px gave width " .. tostring(feed.w[ai]) .. ", was " .. w0)
  check(saved().w.amount ~= nil, "the dragged width was not saved")
  -- the flexible Item column next to the fixed Amount: the border moves, Amount gives way, Item stays flexible
  local w1 = feed.w[ai]
  drag(feed.headers[ii], 20)
  check(feed.w[ai] == w1 - 20 and feed.cw[ii] == nil, "dragging the Item edge did not take the room from Amount")
  feed:Reflow()
  check(feed.off[qi] and feed.w[ai] == w1 - 20, "a layout lost the saved columns")
  do -- the Amount row's grip dragged onto the first row: Amount leads the list (Flip, which the menu leaves out,
    -- keeps its place), the menu follows; the button up ends the move
    local e = columnMenu("amount")
    local am, first = entry(e, "Amount"), e[1]
    check(first and first:GetText() == "When" and am and am ~= first, "the column menu does not start with When")
    if am and first then
      local gx, gy = am.grip:GetCenter()
      local _, fy = first:GetCenter()
      check(PG.clickFrame(am.grip) == am.grip, "the Amount row's grip is not under the mouse")
      check(feed.off[qi] and feed.x[wi] == 0, "a click on the grip toggled or moved a column")
      PG.mouseDown(gx, PG.SH - gy, 1); PG.tick(0)
      PG.mouseMove(gx, PG.SH - fy); PG.tick(0)
      PG.mouseUp(gx, PG.SH - fy, 1); PG.tick(0)
      PG.mouseMove(gx, PG.SH - gy); PG.tick(0) -- the button is up: no more moving
      local o = saved().order
      check(first:GetText() == "Amount" and e[2]:GetText() == "When", "the menu rows did not follow the move")
      check(feed.x[ai] == 0 and feed.x[wi] == feed.w[ai] and whenH:IsVisible(), "Amount did not move to the front of the list")
      check(o and o[1] == "amount" and o[2] == "t" and o[7] == "flipNet" and o[8] == "char", "the column order was not saved as moved")
      check(not head("char").grip:IsVisible() and amH.grip:IsVisible(), "the resize grips did not follow the order")
      feed:Reflow()
      check(feed.x[ai] == 0, "a layout lost the column order")
    end
    PG.clickAt(2, 2)
    check(not pop():IsShown(), "a click outside left the column menu open")
  end
  click(entry(columnMenu("amount"), "Reset columns"), "Reset columns")
  check(not pop():IsShown(), "Reset columns left the column menu open")
  check(saved() == nil and not feed.off[qi] and not feed.off[ui] and feed.cw[ai] == 124, "Reset columns left a column hidden or sized")
  check(feed.x[wi] == 0 and feed.x[ai] > feed.x[ii], "Reset columns kept the column order")
  do -- a hand-written order: an unknown key is ignored, a repeat dropped, each column it does not name follows the
    -- column before it in the page's order; the headers run left to right in that order
    local st = A.UI.Settings()
    st.columns = st.columns or {}
    st.columns["activity.feed"] = { w = {}, hide = {}, order = { "char", "bogus", "amount", "amount" } }
    feed:Reflow()
    local want, got = { "t", "kind", "itemName", "qty", "unit", "char", "amount", "flipNet" }, {}
    for n, i in ipairs(feed.seq) do got[n] = feed.columns[i].key end
    check(table.concat(got, ",") == table.concat(want, ","), "the hand-written order gave " .. table.concat(got, ","))
    local lastX
    for _, i in ipairs(feed.seq) do
      if not feed.off[i] then
        check(not lastX or feed.x[i] > lastX, "the " .. feed.columns[i].key .. " header is not right of the one before it")
        lastX = feed.x[i]
      end
    end
    check(feed.off[7] and not feed.off[8] and not feed.off[6], "the hand-written order hid or showed the wrong columns")
    columnMenu("amount")
    A.UI.Skin.ApplyTextSize(A.UI.Skin.textOffset or 0)
    check(not pop():IsShown(), "a text size change left the column menu open at its old sizes")
    feed:ResetColumns()
  end
  checkNoErrors("activity columns")
end
do -- Flips are Goblinomics only: Ledger mode has no chip, no Flip column and no flip tooltip line
  -- The range is All while the feed counts are compared: on 30d a seeded sale near the edge leaves the range as the
  -- clock ticks, and a few more seconds before this block made the counts differ (FAL-436).
  local savedRange = A.UI.Range()
  A.UI.SetRange("all"); A.UI.ChangedNow()
  local all = feedCount()
  local function flipHeader()
    for _, b in ipairs(ap.feed.headers) do if b.col.key == "flipNet" then return b end end
  end
  check(not A.Mode.Pro() and not visibleButton("Flips") and not ap.flipChip:IsVisible(), "Ledger mode shows the Flips chip")
  check(flipHeader() and not flipHeader():IsVisible() and ap.feed.w[7] == 0, "Ledger mode shows the Flip column")
  for _, e in ipairs(ap:Events()) do check(e.flip == nil and e.flipNet == nil, "Ledger mode computed a flip") end
  local function tipOf(row) row:GetScript("OnEnter")(row); local t = tipText(); GameTooltip:Hide(); return t end
  local soldRow = rowWhere(function(d) return d.kind == "sold" end)
  check(soldRow and not tipOf(soldRow):find("Flip: ", 1, true), "Ledger mode tooltip has a Flip line")
  do -- FAL-493: a list row's item tooltip gets the Ledger block unless Settings > Tooltips turns it off
    local saveTDP, saveEnum = TooltipDataProcessor, Enum
    local post
    TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) post = fn end, AddLinePreCall = function() end }
    Enum = { TooltipDataType = { Item = 0 } }
    A.Tooltip.Install()
    TooltipDataProcessor, Enum = saveTDP, saveEnum
    rawset(GameTooltip, "HookScript", false) -- no deferred OnUpdate in the playground: the block goes on in the post call
    local setLink = GameTooltip.SetHyperlink
    GameTooltip.SetHyperlink = function(self, link, ...)
      local ok = setLink(self, link, ...)
      rawset(self, "GetItem", function() return nil, link end)
      if post and ok ~= false then post(self, { id = tonumber(tostring(link):match("item:(%d+)")) }) end
      return ok
    end
    local linkRow = rowWhere(function(d) return d.kind == "sold" and d.link ~= nil end)
    check(linkRow, "no sold row with an item link to hover")
    if linkRow then
      local cfg = A.Tooltip.Config()
      local function hover() linkRow:GetScript("OnEnter")(linkRow); tickSeconds(0.3)
        local t = tipText(); GameTooltip:Hide(); return t end
      cfg.listRows, cfg.lines.sold, cfg.lines.sellThrough = true, "always", "always"
      local on = hover()
      check(on:find("Ledger", 1, true), "a list row's item tooltip lacks the Ledger block with the setting on: " .. on)
      check(on:find("Your postings", 1, true) and on:find(" sold", 1, true), "a list row's item tooltip lacks the sell-through row with its line on: " .. on)
      check(not on:find("Dropped by", 1, true), "Dropped by is off by default but the tooltip shows it: " .. on)
      cfg.lines.sellThrough = "off"
      check(not hover():find("Your postings", 1, true), "Your postings stays with its line off")
      cfg.lines.sellThrough = "always"
      cfg.listRows = false
      check(not hover():find("Ledger", 1, true), "a list row's item tooltip has the Ledger block with the setting off")
      -- holding Shift re-runs the post call outside the row's call: still no block while the row's tooltip is shown
      cfg.listRows = false
      local lastLink
      local wrapped = GameTooltip.SetHyperlink
      GameTooltip.SetHyperlink = function(self, link, ...) lastLink = link; return wrapped(self, link, ...) end
      rawset(GameTooltip, "RefreshData", function(self) post(self, { id = tonumber(tostring(lastLink):match("item:(%d+)")) }) end)
      linkRow:GetScript("OnEnter")(linkRow); tickSeconds(0.3)
      A.Tooltip.OnModifier(nil, "LSHIFT")
      local held = tipText()
      GameTooltip:Hide()
      GameTooltip.SetHyperlink = wrapped
      rawset(GameTooltip, "RefreshData", nil)
      check(not held:find("Ledger", 1, true), "holding Shift over a list row brought the Ledger block back: " .. held)
      cfg.listRows = true; cfg.lines.sold = "shift"
    end
    GameTooltip.SetHyperlink = setLink
    rawset(GameTooltip, "GetItem", nil); rawset(GameTooltip, "HookScript", nil)
  end
  A.Mode.Set(true); tickSeconds(0.3); A.UI.OpenPage("activity"); tickSeconds(0.3); checkNoErrors("activity in Goblinomics")
  check(view.page == "activity" and visibleButton("Flips") and flipHeader():IsVisible() and ap.feed.w[7] > 0, "Goblinomics lacks the Flips chip or the Flip column")
  click(visibleButton("Flips"), "Flips chip")
  check(ap.flipsOnly == true and feedCount() <= all, "Flips chip did not filter the feed")
  for _, e in ipairs(ap:Events()) do check(e.kind == "sold" and e.flip, "Flips chip left a row that is not a flip") end
  tickSeconds(0.3)
  local flipRow = rowWhere(function(d) return d.flip ~= nil end)
  check(flipRow, "no flip row shown with the Flips filter on")
  check(not flipRow or tipOf(flipRow):find("Flip: ", 1, true), "Goblinomics tooltip lacks the Flip line")
  click(visibleButton("Flips"), "Flips chip again")
  check(feedCount() == all, "Flips chip did not restore the feed")
  -- leaving Goblinomics while the filter and the sort are on drops both, live
  click(visibleButton("Flips"), "Flips chip on"); click(visibleButton("FLIP"), "Flip column sort")
  check(ap.flipsOnly and ap.feed.sortKey == "flipNet", "Flips filter and sort were not set")
  A.Mode.Set(false); tickSeconds(0.3); checkNoErrors("activity back to Ledger")
  check(not ap.flipsOnly and ap.feed.sortKey == "t" and feedCount() == all, "leaving Goblinomics must clear the flips filter and sort")
  check(not visibleButton("Flips") and not flipHeader():IsVisible() and view.page == "activity", "Flips chip or column stayed after leaving Goblinomics")
  A.UI.SetRange(savedRange); A.UI.ChangedNow()
end
for _, k in ipairs({ "Bought", "Posted", "Expired", "Cancelled" }) do
  click(visibleButton(k), k .. " chip"); click(visibleButton(k), k .. " chip again")
end
do -- FAL-304: a login relinks the sale and expiry; both modes show the resulting listing count and Activity details.
  local lp = view.pages.ledger
  local query = "Relink Smoke"
  local function ledger()
    click(visibleButton("Ledger"), "Ledger tab"); tickSeconds(0.5)
    return tonumber((lp.tiles[lp:Layout() == "detailed" and 4 or 3].sub:GetText() or ""):match("(%d+) posting"))
  end
  local function activity()
    click(lp.allActivity, "All activity >"); tickSeconds(0.5)
    check(view.page == "activity", "All activity > did not open Activity")
    click(visibleSearch(), "Activity search")
    for ch in query:gmatch(".") do PG.char(ch) end
    tickSeconds(0.3)
  end
  local function clearSearch()
    click(visibleSearch(), "clear Activity search")
    for _ = 1, #query do PG.key("Backspace") end
    PG.key("Escape"); tickSeconds(0.3)
  end
  local function inspect(linked)
    local expiry = rowWhere(function(d) return d.kind == "expired" and d.itemName == query .. " Wool" end)
    local sold = rowWhere(function(d) return d.kind == "sold" and d.itemName == query .. " Cloth" end)
    check(expiry and sold, "the sale and expiry must be visible in Activity")
    if not expiry or not sold then return end
    local x, y = expiry:GetCenter()
    PG.mouseMove(2, 2); PG.mouseMove(x, PG.SH - y); tickSeconds(0.3)
    local tip = tipText()
    check((tip:find("Deposit lost " .. A.Util.Coins(8, true), 1, true) ~= nil) == linked,
      "the expiry tooltip should show its deposit only after relinking: " .. tip)
    PG.clickFrame(sold, 2); tickSeconds(0.3)
    local menu = visibleTexts()
    check((menu:find("Keep this item", 1, true) ~= nil) == linked, "only the relinked sale should have item actions")
    PG.key("Escape")
  end
  for _, pro in ipairs({ false, true }) do
    if A.Mode.Pro() ~= pro then click(view.gob, "Goblinomics toggle"); tickSeconds(0.3) end
    local n = ledger()
    check(n ~= nil, "On the AH tile must show the posting count")
    local db, char, now = A.DB.Get(), "Aldric-Normal", time()
    local postID, importID = A.DB.NextId(), A.DB.NextId()
    local saleID, failID = A.DB.NextId(), A.DB.NextId()
    db.postings[postID] = { id = postID, t = now - 10 * 3600, state = "open", itemName = query .. " Cloth", itemID = 90001,
      qty = 5, remaining = 5, unit = 100, deposit = 10, duration = 3, house = "Normal-Alliance", char = char }
    db.postings[importID] = { id = importID, t = now - 30 * 3600, state = "imported", remaining = 0, src = "journalator",
      itemName = query .. " Wool", itemID = 90002, qty = 4, unit = 30, deposit = 8, char = char, house = "Normal-Alliance" }
    table.insert(db.sales, { id = saleID, t = now - 3600, itemName = query .. " Cloth", qty = 5, gross = 500, cut = 25,
      depositBack = 10, char = char, house = "Normal-Alliance" })
    table.insert(db.failures, { id = failID, t = now - 6 * 3600, itemName = query .. " Wool", qty = 4, kind = "expired",
      char = char, house = "Normal-Alliance" })
    A.Data.Changed(); tickSeconds(0.5)
    check(n and ledger() == n + 1, "before relinking, the sale's posting is still on the AH")
    activity(); inspect(false); clearSearch()
    ledger()
    local backup, meta = AHLEDGER_BAK, AHLEDGER_META
    db.applied.relink = nil; A.DB.Init(); A.Data.Changed(); tickSeconds(0.5)
    check(n and ledger() == n, "after relinking, the sale's posting is off the AH")
    activity(); inspect(true); clearSearch()
    for _, pair in ipairs({ { db.sales, saleID }, { db.failures, failID } }) do
      for i, r in ipairs(pair[1]) do if r.id == pair[2] then table.remove(pair[1], i); break end end
    end
    db.postings[postID], db.postings[importID] = nil, nil
    AHLEDGER_BAK, AHLEDGER_META = backup, meta
    A.Data.Changed(); tickSeconds(0.3)
    checkNoErrors("relink in the UI")
  end
  goTo("Activity", "activity")
end
do -- Ctrl-click: only that type; Shift-click: every type; Alt-click: flip the others
  -- the feed again with every type on: the range moves with the playground clock, so an event at its edge can have
  -- fallen out since the count above (the smoke run's earlier steps tick the clock)
  all = feedCount()
  local oldShift, oldCtrl, oldAlt = IsShiftKeyDown, IsControlKeyDown, IsAltKeyDown
  local function mods(sh, ct, al)
    IsShiftKeyDown = function() return sh end; IsControlKeyDown = function() return ct end; IsAltKeyDown = function() return al end
  end
  mods(false, true, false)
  click(visibleButton("Sold"), "Sold chip ctrl")
  local solo = true
  for k, on in pairs(ap.kinds) do if on ~= (k == "sold") then solo = false end end
  check(solo and feedCount() < all, "ctrl-click did not show only Sold")
  mods(true, false, false)
  click(visibleButton("Bought"), "Bought chip shift")
  check(feedCount() == all, "shift-click did not bring every type back")
  mods(false, false, true)
  click(visibleButton("Posted"), "Posted chip alt")
  check(ap.kinds.posted and not ap.kinds.sold and not ap.kinds.bought, "alt-click did not flip the other types")
  click(visibleButton("Posted"), "Posted chip alt again")
  check(feedCount() == all, "alt-click twice did not flip back")
  IsShiftKeyDown, IsControlKeyDown, IsAltKeyDown = oldShift, oldCtrl, oldAlt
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
-- Other view: quests, loot, mail, trades, vendors, taxis, trainers
do
  check(ap.view == "ah", "activity page should default to the Auction House view")
  click(visibleButton("Other"), "Other view button")
  tickSeconds(0.3); checkNoErrors("other view")
  check(ap.view == "other" and ap.other.list.frame:IsShown() and not ap.feed.frame:IsShown(), "Other view not shown")
  check(A.DB.Get().settings.activityView == "other", "Other view choice not remembered")
  local n = #ap.other:Rows()
  check(n > 5, "other view should list dummy records, has " .. n)
  check(visibleTexts():find("No other", 1, true) == nil, "empty text shown with records")
  local otherChips = { "Questing", "Looting", "Trades", "Vendors", "Repairs", "Trainers", "Transfers" }
  for _, k in ipairs(otherChips) do check(visibleButton(k), "missing chip " .. k) end
  check(ap.other.chips.other and not ap.other.chips.mail and not ap.other.chips.taxi and not ap.other.chips.respec,
    "Mail, Taxis and Respecs should show under the Other chip")
  -- with Group by beside Sessions and Add entry the default width wraps the last chips; a wide window keeps one row
  local wOld, hOld = win:GetSize()
  win:SetSize(1200, hOld); tickSeconds(0.3)
  check(ap.other.flow.lines == 1, "the Other view's chips should fit one row at " .. math.floor(win:GetWidth()) .. " wide")
  win:SetSize(wOld, hOld); tickSeconds(0.3)
  click(visibleButton("Looting"), "Looting chip")
  local m = #ap.other:Rows()
  check(m < n and ap.other.kinds.loot == false, "Looting chip did not filter the other view")
  click(visibleButton("Looting"), "Looting chip again")
  check(#ap.other:Rows() == n, "Looting chip did not restore the other view")
  local oldShift, oldCtrl, oldAlt = IsShiftKeyDown, IsControlKeyDown, IsAltKeyDown
  IsControlKeyDown = function() return true end
  click(visibleButton("Trades"), "Trades chip ctrl")
  local solo = true
  for k, on in pairs(ap.other.kinds) do if on ~= (k == "trade") then solo = false end end
  check(solo and ap.other.chips.trade.selected and ap.other.chips.loot.selected == false, "ctrl-click did not select only Trades")
  click(ap.other.chips.other, "Other chip ctrl")
  local grouped, mails = true, 0
  for _, r in ipairs(ap.other:Rows()) do
    if r.kind == "mail" then mails = mails + 1 end
    if not (r.kind == "mail" or r.kind == "taxi" or r.kind == "respec" or r.kind == "other") then grouped = false end
  end
  check(grouped and mails > 0, "the Other chip should show the mail, taxi, respec and unexplained rows only")
  IsControlKeyDown = function() return false end
  IsShiftKeyDown = function() return true end
  click(visibleButton("Looting"), "Looting chip shift")
  for _, on in pairs(ap.other.kinds) do check(on, "shift-click did not bring every type back") end
  IsShiftKeyDown = function() return false end
  IsAltKeyDown = function() return true end
  ap.other.kinds.repair = false
  click(visibleButton("Trades"), "Trades chip alt")
  check(ap.other.kinds.trade and ap.other.kinds.repair and not ap.other.kinds.loot and not ap.other.kinds.quest, "alt-click did not flip the other types")
  click(visibleButton("Trades"), "Trades chip alt again")
  for k, on in pairs(ap.other.kinds) do check(on == (k ~= "repair"), "alt-click twice did not flip back " .. k) end
  IsShiftKeyDown, IsControlKeyDown, IsAltKeyDown = oldShift, oldCtrl, oldAlt
  ap.other.kinds.repair = true; ap.other.chips.repair:SetSelected(true)
  check(visibleTexts():find("events", 1, true) and visibleTexts():find("Net", 1, true), "other totals line not drawn")
  local csv = ap:Export()
  check(csv and csv:find("Time,Type,Source,Amount,Character", 1, true) == 1 and csv:find("\n", 1, true), "other CSV export empty")
  for _, k in ipairs(otherChips) do click(visibleButton(k), k .. " chip off") end
  click(ap.other.chips.other, "Other chip off")
  tickSeconds(0.3); checkNoErrors("other empty")
  check(#ap.other:Rows() == 0 and visibleTexts():find("No other activity", 1, true), "other empty state not drawn")
  check((ap.other.list.empty:GetText() or ""):find("Range: " .. A.UI.RANGE_NAME[A.UI.Range()], 1, true), "the empty Other list should name the range")
  do -- FAL-463: the empty list shows its glyph, line and reason with a Show all button; a click brings every type back
    local e, range0 = ap.other.list.empty, A.UI.Range()
    check(visible(e) and e.glyph:IsShown() and e.line:GetText() == "No other activity for this filter" and e.reason:IsShown(), "the empty Other list should show its glyph, line and reason")
    click(visibleButton("Show all"), "Show all on the empty Other list")
    tickSeconds(0.3); checkNoErrors("other show all")
    for k, on in pairs(ap.other.kinds) do check(on == true, "Show all should turn the " .. k .. " chip back on") end
    check(#ap.other:Rows() > 0 and not visible(ap.other.list.empty), "Show all should bring the Other rows back")
    check(A.UI.Range() == "all", "Show all should put the range back to all time")
    A.UI.SetRange(range0)
  end
  do -- FAL-308: money no recorder explained shows as "Unattributed" (with what was open) under the Other chip, in the totals
    local oldCtrl, oldShift = IsControlKeyDown, IsShiftKeyDown
    IsControlKeyDown = function() return true end
    click(ap.other.chips.other, "Other chip solo (Unattributed)")
    IsControlKeyDown = oldCtrl
    local amountHead
    for _, b in ipairs(ap.other.list.headers) do if b.col.key == "amount" then amountHead = b end end
    click(amountHead, "Amount header (Unattributed)")
    if ap.other.list.sortAsc ~= true then click(amountHead, "Amount header again (Unattributed)") end
    tickSeconds(0.3); checkNoErrors("unattributed rows")
    check(ap.other.list.sortKey == "amount" and ap.other.list.sortAsc == true, "the Amount header should sort the largest outflow first")
    local shown = visibleTexts()
    check(shown:find("Unattributed: Bank", 1, true), "an Unattributed row should show the facility that was open")
    check(shown:find("Unattributed: Zorvash Hellmane", 1, true), "an Unattributed row should show the NPC that was open")
    local bankRow
    ap.other.list.scrollBox:ForEachFrame(function(row)
      if row.data and row.data.source == "Unattributed: Bank" then bankRow = row end
    end)
    click(bankRow, "Unattributed Bank row")
    check(GameTooltip:IsShown() and tipText():find("Unattributed: Bank", 1, true)
      and tipText():find("Paid", 1, true), "the Bank row should show its source and payment in the tooltip")
    local bare, inn, out = 0, 0, 0
    for _, r in ipairs(ap.other:Rows()) do
      if r.source == "Unattributed" then bare = bare + 1 end
      if r.source:find("^Unattributed") then inn, out = inn + r.inn, out + r.out end
    end
    check(bare == 1 and inn == 35000 and out == 650000, "Unattributed rows should be 1 gain of 3g 50s and 65g out, not " .. inn .. "/" .. out)
    local t = A.Other.Totals(ap.other:Rows())
    check(visibleTexts():find(t.count .. " events", 1, true), "the Other footer should count the Unattributed rows")
    IsShiftKeyDown = function() return true end
    click(visibleButton("Looting"), "Looting chip shift (Unattributed)")
    IsShiftKeyDown = oldShift
    click(amountHead, "Amount header (Unattributed restore)")
    ap.other.list.sortKey, ap.other.list.sortAsc = "t", false
    tickSeconds(0.3)
  end
  do -- FAL-425: three corpse coins of one character in a few minutes show as one "Looted × 3" row, parts in its tooltip
    local fdb, me = A.DB.Get(), A.Util.Char()
    local house
    for _, r in ipairs(fdb.other) do if r.char == me then house = r.house end end
    local who, now = "Foldy-" .. (me:match("%-(.*)$") or ""), time()
    for i, mob in ipairs({ "Fold Boar", "Fold Wolf", "Fold Crab" }) do
      fdb.other[#fdb.other + 1] = { id = A.DB.NextId(), t = now - 5 + i, char = who, house = house, kind = "loot", amount = 100 * i, source = mob }
    end
    table.sort(fdb.other, function(a, b) return (a.t or 0) < (b.t or 0) end)
    A.Data.Changed(); A.UI.ChangedNow(); tickSeconds(0.3); checkNoErrors("folded loot")
    check(visibleTexts():find("Looted \195\151 3", 1, true), "the three coins should show as one Looted × 3 row")
    local frow
    ap.other.list.scrollBox:ForEachFrame(function(row)
      if row.data and row.data.char == who and row.data.n == 3 then frow = row end
    end)
    check(frow, "no folded row for the three coins")
    if frow then
      frow:GetScript("OnEnter")(frow)
      local tip = tipText(); GameTooltip:Hide()
      for _, mob in ipairs({ "Fold Boar", "Fold Wolf", "Fold Crab" }) do
        check(tip:find(mob, 1, true), "the folded row's tooltip should list " .. mob .. ": " .. tip)
      end
      check(tip:find("Received " .. A.Util.Coins(600, true), 1, true), "the folded row's tooltip should sum the coins: " .. tip)
      local oldCtrl = IsControlKeyDown
      IsControlKeyDown = function() return true end
      click(frow, "ctrl-click the folded row")
      IsControlKeyDown = oldCtrl
      tickSeconds(0.3)
      check(visibleTexts():find("3 selected", 1, true), "ctrl-clicking the folded row should select its three records")
      click(visibleButton("Clear"), "Clear the selection")
      tickSeconds(0.3)
    end
    local t = A.Other.Totals(ap.other:Rows())
    check(visibleTexts():find(t.count .. " events", 1, true), "the footer should count every record, not the folded rows")
    goTo("Ledger", "ledger")
    local seen
    for _, r in ipairs(lp.recentRows) do if visible(r) and (r.name:GetText() or "") == "Looted \195\151 3" then seen = r end end
    check(seen, "Recent activity should show the folded Looted × 3 row")
    if seen then
      seen:GetScript("OnEnter")(seen)
      local tip = tipText(); GameTooltip:Hide()
      for _, mob in ipairs({ "Fold Boar", "Fold Wolf", "Fold Crab" }) do
        check(tip:find(mob, 1, true), "the Recent folded row's tooltip should list " .. mob .. ": " .. tip)
      end
    end
    goTo("Activity", "activity")
    check(ap.view == "other", "Activity should come back on the Other view")
  end
  -- Sessions: the last play sessions with gold per hour
  local sdb = A.DB.Get()
  local sT = time() - 7200
  sdb.sessions = { { start = sT, stop = sT + 3600, char = A.Util.Char(), zones = { "Barrens" } } }
  sdb.loot = { { t = sT + 10, char = A.Util.Char(), itemID = 1, qty = 1 } }
  sdb.other[#sdb.other + 1] = { kind = "loot", amount = 12345, t = sT + 20, char = A.Util.Char() }
  click(visibleButton("Sessions"), "Sessions toggle")
  tickSeconds(0.3); checkNoErrors("sessions view")
  check(ap.other.sessionsOn and ap.other.sessions.frame:IsShown() and not ap.other.list.frame:IsShown(), "Sessions list not shown")
  check(visibleTexts():find("Barrens", 1, true) and visibleTexts():find("1 sessions", 1, true), "session row or footer not drawn")
  click(visibleButton("Sessions"), "Sessions toggle off")
  tickSeconds(0.3); checkNoErrors("sessions off")
  check(not ap.other.sessionsOn and ap.other.list.frame:IsShown() and not ap.other.sessions.frame:IsShown(), "Other list not restored")
  click(visibleButton("AH"), "Auction House view button")
  tickSeconds(0.3); checkNoErrors("back to AH")
  check(ap.view == "ah" and ap.feed.frame:IsShown() and not ap.other.list.frame:IsShown(), "AH view not restored")
  check(A.DB.Get().settings.activityView == nil, "AH view should be the default setting")
end

do -- FAL-400: an empty feed names the picked character, the search and the range
  local n0 = feedCount()
  A.UI.state.char = "Nobody-Nowhere"; ap.searchBox:SetText("zzqq"); ap:Refresh()
  local want = 'Filters: Nobody-Nowhere, "zzqq"; Range: ' .. A.UI.RANGE_NAME[A.UI.Range()]
  check(feedCount() == 0 and (ap.feed.empty:GetText() or ""):find("\n" .. want, 1, true), "the empty feed should end with a second line: " .. want .. ", got " .. tostring(ap.feed.empty:GetText()))
  click(menuEntry(openMenu(view.filters, "Activity filters"), "Blackwater"), "pick Blackwater for Activity")
  ap:Refresh()
  check((ap.feed.empty:GetText() or ""):find("Blackwater AH", 1, true), "the empty Auction House feed names the AH pick")
  click(visibleButton("Other"), "Other view (filtered)")
  local function checkOtherHint(list, what)
    local text = list.empty:GetText() or ""
    check(visible(list.empty) and text:find("\nFilters: Nobody-Nowhere; Range: ", 1, true)
      and not text:find("Blackwater", 1, true) and not text:find("zzqq", 1, true),
      what .. " names the character and range, not the AH or search: " .. text)
  end
  checkOtherHint(ap.other.list, "empty Other activity")
  click(menuEntry(openMenu(ap.groupButton, "Other group menu"), "Type"), "group Other by Type")
  checkOtherHint(ap.groups, "empty grouped Other activity")
  click(menuEntry(openMenu(ap.groupButton, "Other group menu again"), "None"), "ungroup Other activity")
  click(visibleButton("AH"), "Auction House view (filtered)")
  click(menuEntry(openMenu(view.filters, "Activity filters again"), "All available"), "clear Activity AH pick")
  A.UI.state.char = nil; ap.searchBox:SetText(""); ap:Refresh()
  check(feedCount() == n0, "without filters the feed shows its rows again")
end
do -- FAL-463: an empty feed shows a glyph, the line, the reason and a Show all button; clicking it clears what the reason names
  local n0, range0 = feedCount(), A.UI.Range()
  A.UI.state.char = "Nobody-Nowhere"; ap.searchBox:SetText("zzqq"); ap:Refresh()
  local e = ap.feed.empty
  check(feedCount() == 0 and visible(e) and e.glyph:IsShown() and e.line:GetText() == "No activity for this filter" and e.reason:IsShown(),
    "the empty feed should show its glyph, line and reason")
  click(visibleButton("Show all"), "Show all on the empty feed")
  tickSeconds(0.3); checkNoErrors("feed show all")
  check(feedCount() >= n0 and A.UI.state.char == nil and ap.searchBox:GetText() == "" and not visible(e),
    "Show all should clear the character and the search and bring the feed rows back, got " .. feedCount() .. " of " .. n0)
  check(A.UI.Range() == "all", "Show all should put the range back to all time")
  A.UI.SetRange(range0)
end
-- Activity toolbar (AHL-103): in both views the chips, the view switch, the search and the right-hand buttons stay inside
-- the toolbar and never overlap, at 960x588 and at 820x470 with text 15, Blizzard, Stone and Terminal; the list sits below it.
do
  local Sk = A.UI.Skin
  local w0, h0 = win:GetSize()
  local function toolbarH() return 2 * Sk.theme.btnH + 6 end -- two button rows, whatever the view, width, mode or text size
  local function rect(f) local l, b, w, h = f:GetRect(); return l and { l, b, l + w, b + h } end
  local function overlaps(a, b) return a[1] < b[3] - 1 and b[1] < a[3] - 1 and a[2] < b[4] - 1 and b[2] < a[4] - 1 end
  local function toolbar(where, sessions)
    local bar = rect(ap.bar)
    check(math.abs(ap.bar:GetHeight() - toolbarH()) < 0.5, where .. ": the toolbar height changed (" .. ap.bar:GetHeight() .. " vs " .. toolbarH() .. ")")
    local frames = { ap.viewButtons.ah, ap.viewButtons.other, ap.addButton }
    if ap.view == "other" then
      frames[#frames + 1] = ap.other.toggle
      for _, b in pairs(ap.other.chips) do frames[#frames + 1] = b end
      frames[#frames + 1] = ap.other.flow.more
    else
      frames[#frames + 1] = ap.searchBox; frames[#frames + 1] = ap.groupButton
      for _, b in pairs(ap.kindChips) do frames[#frames + 1] = b end
      frames[#frames + 1] = ap.flipChip; frames[#frames + 1] = ap.chipFlow.more
    end
    local shown = {}
    for _, f in ipairs(frames) do if visible(f) then shown[#shown + 1] = f end end
    check(sessions or #shown >= 5, where .. ": too few toolbar controls visible (" .. #shown .. ")")
    for i, f in ipairs(shown) do
      local r = rect(f)
      check(r and r[1] >= bar[1] - 1 and r[3] <= bar[3] + 1 and r[4] <= bar[4] + 1, where .. ": " .. tostring(textOf(f) or "a box") .. " leaves the toolbar")
      for j = i + 1, #shown do
        local r2 = rect(shown[j])
        check(not (r and r2 and overlaps(r, r2)), where .. ": " .. tostring(textOf(f) or "a box") .. " overlaps " .. tostring(textOf(shown[j]) or "a box"))
      end
    end
    local list = ap.view == "other" and ap.other.list.frame or (ap.group == "none" and ap.feed.frame or ap.groups.frame)
    local lr = rect(list)
    check(lr and lr[4] <= bar[2] + 8, where .. ": the list runs under the toolbar")
    -- every chip stays reachable: shown, or folded into More
    local items = ap.view == "other" and ap.other.flow.items or ap.chipFlow.items
    for _, it in ipairs(sessions and {} or items) do
      check(visible(it.b) or visible(ap.view == "other" and ap.other.flow.more or ap.chipFlow.more), where .. ": " .. it.label .. " is neither shown nor in More")
    end
  end
  for _, size in ipairs({ { 960, 588, 0 }, { 820, 470, 4 } }) do
    Sk.ApplyTextSize(size[3])
    for _, skin in ipairs({ "blizzard", "stone", "terminal" }) do
      Sk.SetTheme(skin); win:SetSize(size[1], size[2])
      for _, pro in ipairs({ false, true }) do
        A.Mode.Set(pro); A.UI.OpenPage("activity"); tickSeconds(0.3)
        for _, v in ipairs({ "ah", "other" }) do
          ap:SetView(v); tickSeconds(0.3); checkNoErrors("activity toolbar")
          local where = string.format("activity %s %dx%d text %d %s %s", skin, size[1], size[2], size[3], pro and "goblinomics" or "ledger", v)
          toolbar(where)
          if v == "other" then
            ap.other:SetSessions(true); tickSeconds(0.2)
            toolbar(where .. " sessions", true)
            ap.other:SetSessions(false); tickSeconds(0.2)
          end
        end
      end
    end
  end
  -- FAL-301: two fixed rows. Row 1 (view switch, search, Group by, Add entry) and the bar's height never change with
  -- the view; row 2 holds exactly the current view's chips on one line, and what does not fit folds into More (the
  -- last chips, in order), which shows selected while a folded chip is.
  Sk.ApplyTextSize(0)
  local barH, row1Y
  for _, size in ipairs({ { 960, 588 }, { 1200, 640 }, { 1560, 700 }, { 820, 470 } }) do
    for _, skin in ipairs({ "blizzard", "stone", "terminal" }) do
      Sk.SetTheme(skin); win:SetSize(size[1], size[2])
      for _, pro in ipairs({ true, false }) do
        A.Mode.Set(pro); A.UI.OpenPage("activity")
        for _, v in ipairs({ "ah", "other" }) do
          ap:SetView(v); tickSeconds(0.3)
          local where = string.format("activity %s %dx%d %s %s", skin, size[1], size[2], pro and "goblinomics" or "ledger", v)
          local bh = ap.bar:GetHeight()
          local vb = rect(ap.viewButtons.ah)
          barH = 2 * Sk.theme.btnH + 6; row1Y = row1Y or vb[4] -- two button rows of this skin
          check(math.abs(bh - barH) < 0.5, where .. ": the toolbar height changed (" .. bh .. " vs " .. barH .. ")")
          check(math.abs(rect(ap.viewButtons.ah)[4] - rect(ap.viewButtons.other)[4]) < 0.5, where .. ": view buttons are not level")
          local flow = v == "ah" and ap.chipFlow or ap.other.flow
          local gl, ar = rect(ap.groupButton), rect(ap.addButton)
          check(math.abs(gl[4] - ar[4]) < 0.5 and math.abs(vb[4] - ar[4]) < 0.5, where .. ": row 1 is not one line")
          if v == "ah" then check(math.abs(rect(ap.searchBox)[4] - vb[4]) < 3, where .. ": the search box is not on row 1") end
          local row2Top = rect(ap.bar)[4] - (1 + Sk.theme.btnH + 4)
          local nShown, firstFolded = 0, nil
          for i, it in ipairs(flow.items) do
            local shown = visible(it.b)
            if A.Mode.Pro() or it.b ~= ap.flipChip then
              if shown then
                nShown = nShown + 1
                check(not firstFolded, where .. ": " .. it.label .. " is shown after a folded chip")
                check(math.abs(rect(it.b)[4] - (row2Top - (Sk.theme.btnH - it.b:GetHeight()) / 2)) < 1.5, where .. ": " .. it.label .. " is not on row 2")
              else firstFolded = firstFolded or i end
            end
          end
          check(flow.lines == 1, where .. ": the chips use " .. flow.lines .. " lines")
          check(visible(flow.more) == (firstFolded ~= nil), where .. ": More shows exactly when a chip folds")
          if firstFolded then
            local right = rect(flow.more)[3]
            check(right <= rect(ap.bar)[3] + 1, where .. ": More leaves the toolbar")
          end
        end
      end
    end
  end
  -- Which chips fold at a width, worked out from the chips' own widths: a chip stays while it fits the bar's width, less
  -- the More button once any chip folds; the rest fold, in order. Narrowing never unfolds a chip.
  A.Mode.Set(true); A.UI.OpenPage("activity"); Sk.SetTheme("stone"); ap:SetView("ah")
  local function expectedFolded(items, W, moreW)
    local function fitCount(limit)
      local x, n = 0, 0
      for _, it in ipairs(items) do
        local nx = x + (n > 0 and 4 + (it.lead or 0) or 0) + it.b:GetWidth()
        if nx > limit then break end
        x, n = nx, n + 1
      end
      return n
    end
    local n = fitCount(W)
    if n < #items then n = fitCount(W - moreW - 4) end
    local out = {}
    for i = n + 1, #items do out[#out + 1] = items[i].label end
    return table.concat(out, ",")
  end
  local prevN, widths = 0, {}
  Sk.ApplyTextSize(4)
  for width = 1400, 400, -50 do
    win:SetSize(width, 588); tickSeconds(0.3)
    local flow, got = ap.chipFlow, {}
    for _, it in ipairs(flow.hidden) do got[#got + 1] = it.label end
    got = table.concat(got, ",")
    local want = expectedFolded(flow.items, ap.bar:GetWidth(), flow.more:GetWidth())
    check(got == want, "at " .. width .. " the folded chips are [" .. got .. "], expected [" .. want .. "]")
    check(#flow.hidden >= prevN, "narrowing to " .. width .. " unfolded a chip")
    check(math.abs(ap.bar:GetHeight() - toolbarH()) < 0.5, "at " .. width .. " the toolbar height changed (" .. ap.bar:GetHeight() .. " vs " .. toolbarH() .. ")")
    prevN = #flow.hidden
    widths[#widths + 1] = prevN
  end
  check(widths[1] == 0 and widths[#widths] > 0, "the sweep should go from every chip shown to some folded")
  -- A folded chip's state shows on More after a plain click, Ctrl-, Shift- and Alt-click on a chip that is on screen, and
  -- the real More menu lists the folded chips and toggles them, in both views.
  for _, v in ipairs({ "ah", "other" }) do
    ap:SetView(v); win:SetSize(400, 588); tickSeconds(0.3)
    local flow = v == "ah" and ap.chipFlow or ap.other.flow
    local kinds = v == "ah" and ap.kinds or ap.other.kinds
    local function moreShows(what)
      local on = false
      for _, h in ipairs(flow.hidden) do if h.selected() then on = true end end
      check(flow.more.selected == (on or false), v .. ": " .. what .. ": More " .. (flow.more.selected and "shows" or "does not show") .. " selected, folded chip is " .. (on and "on" or "off"))
    end
    check(#flow.hidden > 0 and flow.more:IsShown(), v .. ": at 400 some chips should fold into More")
    local shown
    for _, it in ipairs(flow.items) do if visible(it.b) and not shown then shown = it end end
    check(shown, v .. ": no chip on screen at 400")
    local oldShift, oldCtrl, oldAlt = IsShiftKeyDown, IsControlKeyDown, IsAltKeyDown
    local function press(sh, ct, al, what)
      IsShiftKeyDown = function() return sh end; IsControlKeyDown = function() return ct end; IsAltKeyDown = function() return al end
      click(shown.b, v .. " " .. what); tickSeconds(0.3)
      IsShiftKeyDown, IsControlKeyDown, IsAltKeyDown = oldShift, oldCtrl, oldAlt
      moreShows(what)
    end
    press(false, false, false, "plain click") -- hides the shown chip; the folded ones stay on
    check(flow.more.selected == true, v .. ": folded chips are on, More should be selected")
    press(false, true, false, "ctrl-click")   -- only this chip: every folded chip off
    check(flow.more.selected == false, v .. ": ctrl-click turned every folded chip off, More should not be selected")
    press(true, false, false, "shift-click")  -- every chip on
    check(flow.more.selected == true, v .. ": shift-click turned every chip on, More should be selected")
    press(false, false, true, "alt-click")    -- flips every other chip: the folded ones go off
    check(flow.more.selected == false, v .. ": alt-click flipped the folded chips off, More should not be selected")
    -- the real More menu
    local entries = openMenu(flow.more, v .. " More")
    for _, h in ipairs(flow.hidden) do
      check(menuEntry(entries, h.label), v .. ": the More menu does not list the folded chip " .. h.label)
    end
    local target = flow.hidden[1]
    local before = target.selected()
    local entry = menuEntry(entries, target.label)
    if entry then click(entry, v .. " More entry " .. target.label) end
    tickSeconds(0.3)
    check(target.selected() ~= before, v .. ": picking " .. target.label .. " in More did not toggle it")
    moreShows("More menu pick")
    check(flow.more.selected == target.selected() or flow.more.selected == true, v .. ": More should show selected while " .. target.label .. " is on")
    for k in pairs(kinds) do kinds[k] = true end
    for _, c in pairs(v == "ah" and ap.kindChips or ap.other.chips) do c:SetSelected(true) end
  end
  Sk.ApplyTextSize(0); win:SetSize(w0, h0)
  -- Other view: Group by works there too (same control and group list as the Auction House view); Sessions has none
  A.Mode.Set(false); win:SetSize(960, 588); ap:SetView("other"); tickSeconds(0.3)
  local oRows = ap.other:Rows()
  check(#oRows > 0, "no Other rows to group")
  check(visible(ap.groupButton) and not visible(ap.chipFlow.items[1].b), "Group by should show in the Other view")
  for _, g in ipairs({ "type", "char", "day", "month" }) do
    ap:SetGroup(g); tickSeconds(0.2); checkNoErrors("other group " .. g)
    local grows = ap.groups.rows
    check(visible(ap.groups.frame) and not visible(ap.other.list.frame) and #grows > 0, "Other grouped by " .. g .. " should show the group list")
    local inn, out, cnt = 0, 0, 0
    for _, r in ipairs(grows) do inn = inn + r.inn; out = out + r.out; cnt = cnt + r.count end
    local t = A.Other.Totals(oRows)
    check(inn == t.inn and out == t.out and cnt == t.count, "Other groups by " .. g .. " should add up to the footer totals")
    check(ap:Export() and ap:Export():find("^Group,Events,In,Out,Net\n"), "Other grouped export by " .. g)
  end
  ap.other:SetSessions(true); tickSeconds(0.2)
  check(not visible(ap.groupButton) and not visible(ap.groups.frame) and visible(ap.other.sessions.frame), "Sessions has no Group by")
  ap.other:SetSessions(false); ap:SetGroup("none"); tickSeconds(0.2)
  check(visible(ap.other.list.frame) and not visible(ap.groups.frame), "Group by None should bring the Other list back")
  Sk.ApplyTextSize(0); Sk.SetTheme("stone"); win:SetSize(w0, h0)
  A.Mode.Set(false); ap:SetView("ah"); tickSeconds(0.3)
  goTo("Activity", "activity")
end

-- Activity list: in every view, group, mode, skin and size the page is in, exactly the list its state calls for is up -
-- shown, below the toolbar, with room, its headers placed and its rows drawn. Which list that is comes from the state on
-- every layout (mode switch, resize, skin or text size change), so a transition that was cut short - the list hidden
-- behind the page's back - is repaired by the next one instead of leaving a toolbar and a footer with nothing between.
do
  local Sk = A.UI.Skin
  local w0, h0 = win:GetSize()
  local lists = { feed = ap.feed, groups = ap.groups, other = ap.other.list, sessions = ap.other.sessions }
  local titleOf = { feed = "ITEM", groups = "EVENTS", other = "SOURCE", sessions = "ZONES" }
  local function wanted()
    if ap.view == "other" and ap.other.sessionsOn then return "sessions" end
    if ap.group ~= "none" then return "groups" end
    return ap.view == "other" and "other" or "feed"
  end
  local function listUp(where)
    check(view.page == "activity", where .. ": not on the Activity page")
    local want = wanted()
    for name, l in pairs(lists) do
      check(l.frame:IsShown() == (name == want), where .. ": the " .. name .. " list is " .. (name == want and "hidden" or "shown"))
    end
    local l = lists[want]
    local _, bottom, w, h = l.frame:GetRect()
    local _, barBottom = ap.bar:GetRect()
    check(visible(l.frame) and h and h > 100 and w and w > 300 and bottom and barBottom and bottom + h <= barBottom,
      where .. ": the " .. want .. " list has no room below the toolbar (" .. tostring(h) .. " high)")
    check(l.headers[1]:GetNumPoints() > 0 and visibleTexts():find(titleOf[want], 1, true), where .. ": the " .. want .. " list draws no headers")
    check(#(l.rows or {}) > 0, where .. ": the " .. want .. " list has no rows")
    local hit = false
    l.scrollBox:ForEachFrame(function(row) hit = hit or (row:IsVisible() and row.data ~= nil) end)
    check(hit, where .. ": the " .. want .. " list draws no rows")
  end
  for _, skin in ipairs({ "stone", "terminal" }) do
    Sk.SetTheme(skin)
    for _, w in ipairs({ 960, 780, 700 }) do
      win:SetSize(w, 588)
      local at = string.format("activity %s %d wide", skin, w)
      -- Goblinomics Activity (the chips may wrap onto a second line) -> Ledger with Activity shown
      A.Mode.Set(true); A.UI.OpenPage("activity"); ap:SetView("ah"); ap:SetGroup("none"); tickSeconds(0.3)
      listUp(at .. " goblinomics")
      A.Mode.Set(false); tickSeconds(0.3); checkNoErrors(at .. " to ledger")
      listUp(at .. " goblinomics -> ledger")
      -- Goblinomics Activity -> Other -> Auction House -> mode switch
      A.Mode.Set(true); A.UI.OpenPage("activity"); tickSeconds(0.3)
      ap:SetView("other"); tickSeconds(0.3); listUp(at .. " other")
      ap:SetView("ah"); tickSeconds(0.3); listUp(at .. " other -> ah")
      A.Mode.Set(false); tickSeconds(0.3); checkNoErrors(at .. " ah to ledger")
      listUp(at .. " other -> ah -> ledger")
      -- a mode switch on another tab, then Activity
      A.UI.OpenPage("ledger"); A.Mode.Set(true); tickSeconds(0.3); A.Mode.Set(false); tickSeconds(0.3)
      A.UI.OpenPage("activity"); tickSeconds(0.3); checkNoErrors(at .. " via ledger")
      listUp(at .. " via ledger")
      A.Mode.Set(true); A.UI.OpenPage("stats"); tickSeconds(0.3); A.Mode.Set(false); tickSeconds(0.3)
      A.UI.OpenPage("activity"); tickSeconds(0.3); listUp(at .. " via stats")
      -- the list hidden behind the page's back (a cut-short transition): a mode switch, a resize and a skin change each repair it
      for _, repair in ipairs({
        { "mode switch", function() A.Mode.Set(not A.Mode.Pro()); tickSeconds(0.3); A.UI.OpenPage("activity") end },
        { "resize", function() win:SetSize(w + 40, 588) end },
        { "skin change", function() Sk.SetTheme(skin == "stone" and "terminal" or "stone") end },
      }) do
        ap.feed.frame:Hide(); ap.groups.frame:Show()
        repair[2](); tickSeconds(0.3); checkNoErrors(at .. " " .. repair[1])
        listUp(at .. " after a " .. repair[1])
        win:SetSize(w, 588); Sk.SetTheme(skin); A.Mode.Set(false); A.UI.OpenPage("activity"); tickSeconds(0.3)
      end
    end
  end
  Sk.SetTheme("stone"); win:SetSize(w0, h0); A.Mode.Set(false); ap:SetView("ah"); ap:SetGroup("none"); tickSeconds(0.3)
  goTo("Activity", "activity")
end

-- FAL-332: at the smallest window and the largest text, the AH feed keeps the item and character names whole in both
-- modes: Unit hides first, then Flip (Goblinomics); at the normal text size every column is back
do
  local Sk = A.UI.Skin
  local w0, h0 = win:GetSize()
  local big = 0
  for _, t in ipairs(A.Settings.TEXT_SIZES) do big = math.max(big, t.offset) end
  local feed = ap.feed
  local function colOn(key)
    for i, c in ipairs(feed.columns) do if c.key == key then return not feed.off[i] and feed.headers[i]:IsVisible() end end
  end
  local function clipped(where)
    local n, rows = 0, 0
    feed.scrollBox:ForEachFrame(function(row)
      if row:IsVisible() and row.data ~= nil then
        rows = rows + 1
        for i, c in ipairs(feed.columns) do
          if not feed.off[i] and row.cells[i] and row.cells[i].fs then
            local fs = row.cells[i].fs
            local full = (fs.GetUnboundedStringWidth or fs.GetStringWidth)(fs) or 0
            if full > (fs:GetWidth() or 0) + 0.5 then
              n = n + 1
              if n <= 3 then fail(string.format("%s: the %s cell %q is clipped (%d of %d px)", where, c.key,
                fs:GetText() or "", math.floor(fs:GetWidth() or 0), math.ceil(full))) end
            end
          end
        end
      end
    end)
    check(rows > 3, where .. ": the feed draws too few rows (" .. rows .. ")")
    return n
  end
  win:SetSize(840, 498); Sk.ApplyTextSize(big); tickSeconds(0.3)
  for _, pro in ipairs({ true, false }) do
    local where = "AH feed at 840x498, text +" .. big .. (pro and ", Goblinomics" or ", Ledger")
    A.Mode.Set(pro); tickSeconds(0.3)
    click(visibleButton("Activity"), where .. ": Activity tab"); tickSeconds(0.3)
    click(ap.viewButtons.ah, where .. ": Auction House view"); tickSeconds(0.3)
    check(ap.feed.frame:IsVisible() and ap.group == "none", where .. ": the feed is not up")
    clipped(where)
    for _, k in ipairs({ "t", "kind", "itemName", "qty", "amount", "char" }) do check(colOn(k), where .. ": the " .. k .. " column hid") end
    if pro then
      check(not colOn("unit") and colOn("flipNet"), where .. ": Unit should give way first, Flip stay")
      local fr = rowWhere(function(d) return d.flip ~= nil end)
      if fr then
        local x, y = fr:GetCenter(); PG.mouseMove(x, PG.SH - y); tickSeconds(0.1)
        check(tipText():find("Flip:", 1, true), where .. ": a flip row's tooltip lost its Flip line")
        PG.mouseMove(1, 1); GameTooltip:Hide()
      end
    end
  end
  Sk.ApplyTextSize(0); tickSeconds(0.3)
  for _, pro in ipairs({ true, false }) do
    A.Mode.Set(pro); tickSeconds(0.3)
    click(visibleButton("Activity"), "Activity tab at the normal text size"); tickSeconds(0.3)
    check(colOn("unit") and (colOn("flipNet") == pro), "at the normal text size the AH feed should show Unit"
      .. (pro and " and Flip" or "") .. (pro and " (Goblinomics)" or " (Ledger)"))
  end
  win:SetSize(w0, h0); A.Mode.Set(false); tickSeconds(0.3)
  goTo("Activity", "activity")
  checkNoErrors("FAL-332 feed names")
end

-- an activity row opens Market
local arow = rowWhere(function(d) return d.itemName ~= nil end)
check(arow, "no activity row")
if arow then
  click(arow, "activity row")
  check(view.page == "activity" and win.peek and win.peek.frame:IsVisible(), "activity row click did not peek at the item")
  if win.peek then win.peek:Close() end
end

-- Shift-click an activity row does not open Market (the item peek's Open in Market does)
if arow then
  goTo("Activity", "activity")
  local arow2 = rowWhere(function(d) return d.itemName ~= nil end)
  local oldShift = IsShiftKeyDown
  IsShiftKeyDown = function() return true end
  if arow2 then click(arow2, "activity row (shift)"); check(view.page ~= "market", "shift-click on an activity row should not open Market") end
  do local w = A.UI.GetWindow(); if w and w.peek and w.peek.frame:IsShown() then w.peek:Close() end end
  IsShiftKeyDown = oldShift
end

-- Activity multi-select: Ctrl-click toggles, Shift-click extends a range, the footer sums, Clear drops it
do
  goTo("Activity", "activity")
  local ap2 = view.pages.activity
  local oldShift, oldCtrl = IsShiftKeyDown, IsControlKeyDown
  local r1 = rowWhere(function(d) return d.id ~= nil end)
  if r1 then
    IsControlKeyDown = function() return true end
    click(r1, "activity row (ctrl)")
    IsControlKeyDown = function() return false end
    check(view.page == "activity", "ctrl-click must not open Market")
    check(ap2:SelCount() == 1 and visibleTexts():find("1 selected", 1, true), "ctrl-click did not select the row")
    IsShiftKeyDown = function() return true end
    local rows = ap2.feed.rows
    local last = rows[math.min(4, #rows)]
    local r4 = rowWhere(function(d) return d == last end)
    if r4 then click(r4, "activity row (shift range)") end
    IsShiftKeyDown = oldShift
    check(ap2:SelCount() >= 1, "shift-click lost the selection")
    check(visibleTexts():find("selected", 1, true) and visibleTexts():find("net", 1, true), "selection footer not drawn")
    click(ap2.clearButton, "selection Clear button")
    check(ap2:SelCount() == 0 and not visibleTexts():find("selected", 1, true), "Clear did not drop the selection")
  end
  IsShiftKeyDown, IsControlKeyDown = oldShift, oldCtrl
  tickSeconds(0.3); checkNoErrors("activity selection")
  local before = #A.DB.Get().sales
  A.UI.ShowEntryDialog()
  local dlg = AHLedgerEntryFrame
  check(dlg and dlg:IsShown(), "entry dialog did not open")
  if dlg then
    dlg.name:SetText("Smoke Item"); dlg.qty:SetText("2"); dlg.gold:SetText("3g")
    dlg:Submit()
    check(#A.DB.Get().sales == before + 1 and A.DB.Get().sales[#A.DB.Get().sales].manual, "entry dialog did not add a manual sale")
    check(not dlg:IsShown(), "entry dialog stayed open after saving")
    local rec = A.DB.Get().sales[before + 1]
    local link = "|cff1eff00|Hitem:2592::::::::60:::::|h[Wool Cloth]|h|r"
    A.UI.ShowEntryDialog(rec.id)
    dlg.name:SetText(link); dlg:Submit()
    check(rec.link == link and rec.itemID == 2592, "editing a manual sale can paste an item link")
    A.UI.ShowEntryDialog(rec.id)
    dlg.qty:SetText("3"); dlg:Submit()
    check(rec.link == link and rec.itemID == 2592 and rec.qty == 3, "changing only the quantity keeps the linked item")
  end
  tickSeconds(0.3); checkNoErrors("manual entry")
end

-- Stats > By item: sortable headers, row click, cost and tag menu
local function goItems()
  goTo("Stats", "stats")
  click(view.pages.stats.rows.items, "stats section By item")
  tickSeconds(0.3)
end
goItems()
local ip = view.pages.stats
local ilist = ip.itemList
check(ip.section == "items" and ilist.frame:IsShown(), "By item section did not open its table")
check(ip.rail and ip.rows.items.name:IsShown() == false, "section list should shrink to an icon rail for By item")
check(#ilist.rows > 3, "items table has too few rows")
check(ilist.content:GetWidth() > 600, "By item table should get the full detail pane, width " .. tostring(ilist.content:GetWidth()))
do -- the item column keeps its floor (minFlex 130) next to the fixed columns
  local w = ilist.w[1] or 0
  check(w >= 130, "By item: the Item column is too narrow (" .. w .. ")")
end
click(visibleButton("SOLD"), "Sold header")
check(ilist.sortKey == "soldQty", "items header click did not sort by soldQty")
click(visibleButton("SOLD"), "Sold header again")
check(ilist.sortAsc == true, "second header click did not flip the sort")
tickSeconds(0.3); checkNoErrors("items sort")
check(ip:Export() and ip:Export():find("Deposits lost", 1, true), "By item CSV export is empty")
do -- search narrows the table
  local all = #ilist.rows
  click(ip.searchBox.edit, "By item search box")
  for ch in ("zzzzq"):gmatch(".") do PG.char(ch) end
  tickSeconds(0.5)
  check(#ilist.rows == 0, "By item search for a missing item should leave no rows (" .. #ilist.rows .. ")")
  for _ = 1, 5 do PG.key("Backspace") end
  tickSeconds(0.5)
  check(#ilist.rows == all, "clearing the By item search should restore the rows (" .. #ilist.rows .. " of " .. all .. ")")
end

-- FAL-254: sorting and searching By item work on the cached rows, never another Q.Items
do
  local calls, real = 0, A.Query.Items
  A.Query.Items = function(...) calls = calls + 1; return real(...) end
  local all = #ilist.rows
  click(visibleButton("SOLD"), "Sold header (cached rows)")
  click(visibleButton("NET"), "Net header (cached rows)")
  check(ilist.sortKey == "net", "the Net header should sort by net")
  local want = ilist.rows[1].itemName
  local needle = want:sub(2, 4):lower()
  click(ip.searchBox.edit, "By item search box (cached rows)")
  for ch in needle:gmatch(".") do PG.char(ch) end
  tickSeconds(0.5)
  local ok = #ilist.rows >= 1 and #ilist.rows <= all
  for _, r in ipairs(ilist.rows) do ok = ok and r.itemName:lower():find(needle, 1, true) ~= nil end
  check(ok, "By item search for '" .. needle .. "' should keep only matching items (" .. #ilist.rows .. " of " .. all .. ")")
  local found
  for _, r in ipairs(ilist.rows) do found = found or r.itemName == want end
  check(found, "By item search dropped the item it was taken from")
  for _ = 1, #needle do PG.key("Backspace") end
  tickSeconds(0.5)
  check(#ilist.rows == all, "clearing the search restores every row (" .. #ilist.rows .. " of " .. all .. ")")
  A.Query.Items = real
  check(calls == 0, "sorting and searching By item ran Q.Items " .. calls .. " times")
end

-- FAL-254: a Stats refresh computes the selected section and the headline numbers, not every section
do
  local sp = view.pages.stats
  local counts, undo = {}, {}
  local function count(tbl, name, label)
    local real = tbl[name]
    tbl[name] = function(...) counts[label] = (counts[label] or 0) + 1; return real(...) end
    undo[#undo + 1] = function() tbl[name] = real end
  end
  count(A.Stats, "Compute", "compute"); count(A.StatsMore, "Overview", "overview"); count(A.StatsMore, "TimeToSell", "tts")
  count(A.StatsMore, "BestTimes", "bestTimes"); count(A.StatsMore, "Fees", "fees"); count(A.StatsMore, "ItemsByProfitPerDay", "ppd")
  count(A.StatsMore, "PerCharacter", "perChar"); count(A.StatsMore, "GoldFlow", "goldFlow"); count(A.Flips, "Compute", "flips")
  count(A.CraftLoop, "Compute", "crafts"); count(A.Blackwater, "PerAH", "blackwater"); count(A.Query, "Items", "items")
  local function n(k) return counts[k] or 0 end
  click(sp.rows.money, "stats Money (refresh cost)"); tickSeconds(0.3)
  for k in pairs(counts) do counts[k] = nil end
  A.Data.Changed(); tickSeconds(1.5); checkNoErrors("stats refresh cost")
  check(sp.section == "money", "the Stats refresh moved off Money")
  check(n("compute") == 1, "a Stats refresh computes the numbers once (" .. n("compute") .. ")")
  check(n("goldFlow") == 1, "the selected Money section computes its gold flow (" .. n("goldFlow") .. ")")
  for _, k in ipairs({ "overview", "tts", "fees", "ppd", "perChar", "crafts", "blackwater" }) do
    check(n(k) == 0, "a Stats refresh on Money computed the " .. k .. " section's numbers (" .. n(k) .. ")")
  end
  check(n("bestTimes") == 1, "a Stats refresh computes the best post hour once for Timing's headline (" .. n("bestTimes") .. ")")
  local bestHour = sp.cache.BestTimes and sp.cache.BestTimes.bestHour
  check(bestHour, "the playground data should have a best post hour")
  check(bestHour and (sp.rows.timing.head:GetText() or ""):find(string.format("%02d:00", bestHour.index), 1, true),
    "Timing's headline should be the best post hour " .. (bestHour and bestHour.index or "?") .. ", got " .. tostring(sp.rows.timing.head:GetText()))
  check(n("items") <= 2, "a Stats refresh on Money ran Q.Items " .. n("items") .. " times")
  -- the same data again (the window shown again): nothing is recomputed
  for k in pairs(counts) do counts[k] = nil end
  view:Refresh(); sp:Refresh()
  check(n("compute") == 0 and n("items") == 0 and n("goldFlow") == 0, "a Stats refresh without a data change recomputed (" .. n("compute") .. " compute, " .. n("items") .. " items)")
  -- opening a section computes that section only, once per data version
  click(sp.rows.tts, "stats Time to sell (refresh cost)"); tickSeconds(0.3)
  check(n("tts") == 1 and n("bestTimes") == 0 and n("overview") == 0 and n("blackwater") == 0, "Time to sell computed its own numbers only (" .. n("tts") .. "," .. n("bestTimes") .. "," .. n("overview") .. ")")
  click(sp.rows.money, "stats Money again"); click(sp.rows.tts, "stats Time to sell again"); tickSeconds(0.3)
  check(n("tts") == 1, "going back to Time to sell without new data recomputed it (" .. n("tts") .. ")")
  A.Data.Changed(); tickSeconds(1.5)
  check(n("tts") == 2 and n("overview") == 0, "new data recomputes the open section once (" .. n("tts") .. ")")
  click(sp.rows.overview, "stats Overview (refresh cost)"); tickSeconds(0.3)
  check(n("overview") == 1, "Overview computes its numbers when opened (" .. n("overview") .. ")")
  for i = #undo, 1, -1 do undo[i]() end
  goItems(); checkNoErrors("stats refresh cost end")
end
do -- leaving By item before the typing pause ends keeps the section the player chose
  click(ip.searchBox.edit, "By item search box (leaving)")
  PG.char("z")
  ip:Select("money"); tickSeconds(0.5)
  check(ip.section == "money" and A.DB.Get().settings.statsSection == "money",
    "the By item search pulled the player back from Money (section " .. tostring(ip.section) .. ")")
  ip.searchBox.edit:ClearFocus()
  ip:Select("items"); ip.searchBox:SetText(""); tickSeconds(0.3)
  check(ip.section == "items", "By item did not open again after the search was cleared")
end
local irow = rowWhere(function(d) return d.itemName ~= nil end)
check(irow, "no items row")
if irow then
  -- right-click asks for a manual cost; accepting the popup stores the override and the table shows it
  PG.clickFrame(irow, 2)
  check(view.page == "stats", "right-click on an items row must not leave the page")
  local d = irow.data
  local dlg = StaticPopupDialogs["AHLEDGER_SET_COST"]
  check(dlg and dlg.hasEditBox and dlg.OnAccept, "cost popup missing")
  if dlg then
    dlg.OnAccept({ editBox = { GetText = function() return "7g 50s" end } }, { itemID = d.itemID, name = d.itemName })
    local key = d.itemID and tostring(d.itemID) or ("n:" .. d.itemName)
    check(A.DB.Get().costOverrides[key] == 75000, "cost override not stored")
    ip:Refresh()
    local found
    for _, r in ipairs(ilist.rows) do if r.itemName == d.itemName then found = r end end
    check(found and found.avgCost == 75000 and found.costSource == "override", "items row does not show the override")
    A.DB.Get().costOverrides[key] = nil
    ip:Refresh()
  end
  if PG.menu then PG.menu:Hide() end
  -- right-click menu: tag the item, filter by the tag, per-tag totals on Stats
  do
    local db = A.DB.Get()
    check(A.Tags.Create(db, "Smoke tag"), "could not create a tag")
    PG.clickFrame(irow, 2)
    check(PG.menu and PG.menu:IsShown(), "right-click on an items row did not open the menu")
    local entries = {}
    if PG.menu then for _, r in ipairs(PG.menu._rows) do if r:IsShown() then entries[#entries + 1] = r end end end
    check(menuEntry(entries, "Set cost per unit...") and menuEntry(entries, "New tag..."), "items menu entries missing")
    local tagEntry = menuEntry(entries, "Smoke tag")
    check(tagEntry, "items menu has no entry for the tag")
    if tagEntry then
      PG.clickFrame(tagEntry)
      check(A.Tags.Has(db, "Smoke tag", { itemID = d.itemID, itemName = d.itemName }), "menu click did not tag the item")
    end
    if PG.menu then PG.menu:Hide() end
    -- FAL-294: the same menu keeps or ignores the item (the records and totals stay), and each entry turns into its opposite
    if d.itemID then
      local function menuClick(text)
        PG.clickFrame(irow, 2)
        local es = {}
        if PG.menu then for _, r in ipairs(PG.menu._rows) do if r:IsShown() then es[#es + 1] = r end end end
        local e = menuEntry(es, text)
        check(e, "items menu has no \"" .. text .. "\" entry")
        if e then PG.clickFrame(e) end
        if PG.menu then PG.menu:Hide() end
      end
      local idb = A.DB.Get()
      menuClick("Ignore this item")
      check(A.IgnoredItems.Is(idb, d.itemID), "the menu's Ignore entry did not ignore the item")
      menuClick("Stop ignoring this item")
      check(not A.IgnoredItems.Is(idb, d.itemID), "the menu's Stop ignoring entry did not let the item go")
      menuClick("Keep this item")
      check(A.Kept.Is(idb, d.itemID), "the menu's Keep entry did not keep the item")
      menuClick("Stop keeping this item")
      check(not A.Kept.Is(idb, d.itemID), "the menu's Stop keeping entry did not let the item go")
      checkNoErrors("items menu keep and ignore")
      checkItemMenu(irow, "Stats item row", d.itemID, {})
    end
    click(view.pages.stats.rows.tags, "stats Tags section")
    tickSeconds(0.3); checkNoErrors("stats tags")
    check(visibleTexts():find("Smoke tag", 1, true), "Stats tags section does not list the tag")
    goItems()
    -- popups: new tag with an item, rename, delete
    local function box(text) return { editBox = { GetText = function() return text end } } end
    local item = { itemID = d.itemID, itemName = d.itemName }
    StaticPopupDialogs["AHLEDGER_NEW_TAG"].OnAccept(box("Popup tag"), item)
    check(A.Tags.Find(db, "Popup tag") and A.Tags.Has(db, "Popup tag", item), "new tag popup did not create and tag")
    StaticPopupDialogs["AHLEDGER_RENAME_TAG"].OnAccept(box("Renamed tag"), "Popup tag")
    check(A.Tags.Find(db, "Renamed tag") and not A.Tags.Find(db, "Popup tag"), "rename popup did not rename")
    click(view.gear, "cog (tags)"); tickSeconds(0.2)
    click(view.pages.settings.rows.people, "settings Characters & tags"); tickSeconds(0.3); checkNoErrors("settings tags")
    click(view.pages.settings.tabBars.people.buttons.tags, "Characters & tags > Tags tab"); tickSeconds(0.2)
    check(visibleTexts():find("Renamed tag", 1, true), "settings Tags section does not list the tag")
    click(view.gear, "cog back"); goItems()
    StaticPopupDialogs["AHLEDGER_DELETE_TAG"].OnAccept(nil, "Renamed tag")
    check(not A.Tags.Find(db, "Renamed tag"), "delete popup did not delete")
    tickSeconds(0.3); checkNoErrors("tag popups")
    A.Tags.Delete(db, "Smoke tag"); A.Data.Changed(); tickSeconds(0.2)
  end
  click(irow, "items row")
  check(view.page == "stats" and win.peek and win.peek:Key() ~= nil, "items row click did not peek at the item")
  if win.peek then win.peek:Close() end
end

-- Sniper: snipe list, shopping list, Crafts mode, scan placeholder
-- the Sniper tests below start from an empty list and no tagged deals (the playground ships both)
A.DB.Get().sniper = {}
for _, p in ipairs(A.DB.Get().purchases) do p.snipe = nil end
goTo("Sniper", "goldmaking")
local dp = view.pages.goldmaking
-- FAL-452: the footer under a Goldmaking list: "N shown, N profitable, total profit X, N low-trust hidden" counted from
-- the rows the page listed (rows; field: their profit field; risky: the hidden count, nil for a page without the
-- filter) and the age of Auctionator's last scan on the right. list: the list the footer sits under.
local function plainText(s) return ((s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T[^|]*|t", "")) end
local function expectFooter(label, rows, field, risky, list, total, ft)
  ft = ft or dp.footer
  check(ft.frame:IsShown(), label .. ": the footer should show")
  local left, right = plainText(ft.left:GetText()), plainText(ft.right:GetText())
  local n, sum = 0, 0
  for _, r in ipairs(rows) do if field and (r[field] or 0) > 0 then n = n + 1; sum = sum + r[field] end end -- no field: no profit part
  if total and total > #rows then
    check(left:match("^(%d+) of (%d+) shown") == tostring(#rows) and select(2, left:match("^(%d+) of (%d+) shown")) == tostring(total),
      label .. ": should say " .. #rows .. " of " .. total .. " shown: " .. left)
  else
    check(left:match("^(%d+) shown") == tostring(#rows), label .. ": should say " .. #rows .. " shown: " .. left)
  end
  check(left:match("(%d+) profitable") == (n > 0 and n < #rows and tostring(n) or nil),
    label .. ": profitable should read " .. n .. " of " .. #rows .. ": " .. left)
  check(left:find("total profit", 1, true) == (sum > 0 and left:find("total profit " .. plainText(A.Util.CoinsShort(sum)), 1, true) or nil),
    label .. ": total profit should read " .. sum .. ": " .. left)
  check(left:match("(%d+) low%-trust hidden") == (risky and risky > 0 and tostring(risky) or nil),
    label .. ": low-trust hidden should read " .. tostring(risky) .. ": " .. left)
  local scan = A.History.LastScanTime()
  check(right == (scan and "Your scan " .. A.Util.Ago(time() - scan) or "No scan yet"), label .. ": the scan age reads '" .. right .. "'")
  check(ft.frame:GetWidth() > 0 and ft.frame:GetHeight() > 0 and ft.left:GetStringWidth() + ft.right:GetStringWidth() <= ft.frame:GetWidth(),
    label .. ": the footer text should fit its width")
  if list then check(list.frame:GetBottom() >= ft.frame:GetTop() - 0.5, label .. ": the list should end above the footer") end
end
do -- FAL-452: a narrow footer drops the parts in order: profitable, low-trust hidden, the scan age, total profit
  local st, gold = { shown = 12, profitable = 9, profit = 34000, risky = 2 }, plainText(A.Util.CoinsShort(34000))
  local want = {
    "12 shown, 9 profitable, total profit " .. gold .. ", 2 low-trust hidden",
    "12 shown, total profit " .. gold .. ", 2 low-trust hidden",
    "12 shown, total profit " .. gold,
    "12 shown, total profit " .. gold,
    "12 shown",
  }
  for tier = 1, 5 do
    local left, right = A.UI.ToolFooterText(st, tier, time())
    check(plainText(left) == want[tier], "footer tier " .. tier .. " should read '" .. want[tier] .. "': " .. plainText(left))
    check((right ~= "") == (tier < 4), "footer tier " .. tier .. ": the scan age shows until tier 4: '" .. right .. "'")
  end
  check(plainText((A.UI.ToolFooterText({ shown = 3, total = 40, profit = 0 }, 5, time()))) == "3 of 40 shown", "a list cut short by a limit says how many exist")
  check(plainText((A.UI.ToolFooterText({ shown = 3, profitable = 3, profit = 0 }, 1, time()))) == "3 shown", "every row profitable and no profit: only the shown count")
end
check((A.DB.Get().settings.goldTab or "sniper") == "sniper", "Sniper opens in Snipe mode")
do
  local Sn = A.Sniper
  check(dp.snipe:IsShown() and not dp.clist.frame:IsShown(), "only the Snipe panel should show")
  check(not visibleButton("Open the AH") and not visibleButton("Scan"), "the window's Sniper page has no Scan button: Scan is on the AH panel")
  check(visibleTexts():find("Open the AH to scan", 1, true), "closed AH state not shown")
  check(dp.plist.frame:IsShown() and not dp.elist.frame:IsShown(), "the Sniper should open on Deals")
  do -- the view bar and the Deals list take three quarters of the page; the results get the rest
    local wOld, hOld = win:GetSize()
    win:SetSize(wOld, 900); tickSeconds(0.3)
    local top, H = 26 + 6 + dp.plist.frame:GetHeight(), dp.snipe:GetHeight()
    check(math.abs(top - math.floor(H * 0.75)) <= 1, string.format("Sniper top area %.0f of %.0f, want 75%%", top, H))
    win:SetSize(wOld, hOld); tickSeconds(0.3)
  end
  check(textOf(dp.picksChip):find("Deals (", 1, true), "the Deals chip should show its count")
  check(#dp.picks > 0 or visibleTexts():find("Looked at", 1, true) or visibleTexts():find("No Auctionator prices", 1, true),
    "Deals shows neither deals nor why there are none")
  do -- FAL-398: empty Deals and Sniper results under a threshold name the active value in a second line
    local SP, Snp = A.SniperPicks, A.Sniper
    local computeKept, statusKept, buyKept = SP.Compute, Snp.Status, Snp.BuyList
    SP.Compute = function() return {}, { seen = 5, picked = 0, lowProfit = 2, notCheap = 1, noPrice = 0, stale = 0, noHistory = 0,
      volatile = 0, lowVolume = 0, flooded = 0, held = 0, over = 0 } end
    dp:RefreshSnipe()
    local ptext = dp.plist.empty:GetText() or ""
    check(ptext:find("\n" .. A.L["Current min profit: %s"]:format(A.Util.CoinsShort(SP.MinProfit(A.DB.Get().settings))), 1, true),
      "Deals: the empty list should show the current min profit: " .. ptext)
    check(ptext:find("\n" .. A.L["Current Default buy price: %s%% of the market value"]:format(string.format("%.0f", Snp.DefaultPct() * 100)), 1, true),
      "Deals: the empty list should show the current Default buy price: " .. ptext)
    Snp.Status = function() local r = statusKept(); r.open, r.total, r.done = true, 3, true; return r end
    Snp.BuyList = function() return { rows = {}, hidden = 0, small = 2, minProfit = 12345, picked = 0, spent = 0, expected = 0 } end
    dp:RefreshScan()
    local rtext = dp.rlist.empty:GetText() or ""
    check(rtext:find("\n" .. A.L["Current min profit: %s"]:format(A.Util.CoinsShort(12345)), 1, true),
      "Sniper results: the empty list should show the current min profit: " .. rtext)
    SP.Compute, Snp.Status, Snp.BuyList = computeKept, statusKept, buyKept
    dp:RefreshSnipe()
  end
  do -- FAL-421: Min profit and Max price open the toolbar on Deals; the list follows them as you type
    local SP, U, s = A.SniperPicks, A.Util, A.DB.Get().settings
    local computeKept, minKept, maxKept = SP.Compute, s.sniperMinProfit, s.sniperMaxPrice
    local prices = { 10000, 20000, 50000, 100000 } -- profit 120000 - price: 11g, 10g, 7g, 2g
    SP.Compute = function(o) -- honours Min profit as the walk does and Max price as Compute does
      local rows, low, over = {}, 0, 0
      for i, p in ipairs(prices) do
        if 120000 - p < SP.MinProfit(A.DB.Get().settings) then low = low + 1
        elseif o and o.maxPrice and p > o.maxPrice then over = over + 1 else
          rows[#rows + 1] = { itemID = 9200 + i, key = tostring(9200 + i), current = p, safe = 150000, value = 150000, volume = 20,
            pct = p / 150000, profit = 120000 - p, days = 5, held = 0, score = 120000 - p }
        end
      end
      return rows, { seen = #prices, noPrice = 0, stale = 0, noHistory = 0, volatile = 0, lowVolume = 0, flooded = 0, notCheap = 0,
        lowProfit = low, held = 0, over = over, picked = #rows }
    end
    s.sniperMinProfit, s.sniperMaxPrice = nil, nil
    dp:RefreshSnipe(); tickSeconds(0.2)
    local minBox, maxBox = dp.minProfitBox, dp.maxPriceBox
    local function ids()
      local t = {}
      for _, r in ipairs(dp.picks) do t[#t + 1] = r.itemID - 9200 end
      table.sort(t)
      return table.concat(t, ",")
    end
    local function typeIn(box, text, enter)
      click(box.edit, "sniper filter box")
      box.edit:SetText("")
      for ch in text:gmatch(".") do PG.char(ch) end
      if enter then PG.key("Enter") end
      tickSeconds(0.3); checkNoErrors("sniper filter " .. text)
    end
    local function chip(n) return textOf(dp.picksChip) == A.L["Deals (%d)"]:format(n) end
    check(visible(minBox) and visible(maxBox) and visibleTexts():find("MIN PROFIT", 1, true) and visibleTexts():find("MAX PRICE", 1, true),
      "Deals: the Min profit and Max price boxes should open the toolbar")
    check((minBox.edit.placeholder:GetText() or ""):find("empty = ", 1, true) and (maxBox.edit.placeholder:GetText() or ""):find("empty = no limit", 1, true),
      "Deals: the boxes should show their empty value as placeholder text")
    check(minBox:GetRight() < maxBox:GetLeft() and (not visible(dp.helpButton) or maxBox:GetRight() <= dp.helpButton:GetLeft() + 1), "the boxes should come first on the toolbar, Min profit then Max price")
    check(not visibleTexts():find("Scan on the AH panel.", 1, true) and dp.info == nil and (dp.infoFull or "") ~= "",
      "the toolbar should drop the description; the (?) keeps it")
    check(ids() == "1,2,3,4" and chip(4), "no filter: all four deals, got " .. ids())
    typeIn(maxBox, "5g") -- no Enter: the list follows after a pause in typing
    check(s.sniperMaxPrice == 50000 and ids() == "1,2,3" and chip(3), "Max price 5g while typing: deals priced 5g or less, got " .. ids() .. " " .. tostring(textOf(dp.picksChip)))
    typeIn(maxBox, "5s", true)
    local ptext = dp.plist.empty:GetText() or ""
    check(#dp.picks == 0 and chip(0) and visible(dp.plist.empty) and ptext:find(A.L["No deals at or under your Max price: %d hidden."]:format(4), 1, true)
      and ptext:find("\n" .. A.L["Current Max price: %s"]:format(U.CoinsShort(500)), 1, true), "Max price 5s: the empty list should name it: " .. ptext)
    typeIn(maxBox, "", true)
    check(s.sniperMaxPrice == nil and ids() == "1,2,3,4" and chip(4), "an empty Max price should show every deal, got " .. ids())
    typeIn(minBox, "8g", true)
    check(s.sniperMinProfit == 80000 and ids() == "1,2" and chip(2), "Min profit 8g: the deals making 8g or more, got " .. ids())
    typeIn(minBox, "20g", true)
    ptext = dp.plist.empty:GetText() or ""
    check(#dp.picks == 0 and ptext:find("\n" .. A.L["Current min profit: %s"]:format(U.CoinsShort(200000)), 1, true),
      "Min profit 20g: the empty list should name it: " .. ptext)
    click(minBox.edit, "sniper Min profit typo"); PG.char("x"); PG.key("Enter"); tickSeconds(0.3) -- "20gx" is no amount
    check(s.sniperMinProfit == 200000 and minBox:GetText() == U.PlainMoney(200000), "a typo should keep Min profit, got " .. tostring(s.sniperMinProfit))
    typeIn(minBox, "8g", true)
    -- My list: the boxes go; back on Deals they show the saved amounts and the list keeps them
    click(dp.listChip, "My list"); tickSeconds(0.2)
    check(not visible(minBox) and not visible(maxBox) and not visibleTexts():find("MAX PRICE", 1, true), "My list should not show Min profit or Max price")
    click(dp.picksChip, "Deals"); tickSeconds(0.2)
    check(visible(minBox) and minBox:GetText() == "8g" and ids() == "1,2", "Deals should keep Min profit 8g, got " .. tostring(minBox:GetText()))
    -- Deal limits: the button names what it opens
    check(textOf(dp.picksSettings) == "Deal limits", "the view bar's button should read Deal limits")
    local hx, hy = dp.picksSettings:GetCenter()
    PG.mouseMove(hx, PG.SH - hy); tickSeconds(0.25)
    check(visible(GameTooltip) and tipText():find("Opens Settings > Goblinomics > Deals", 1, true),
      "Deal limits: the tooltip should say it opens Settings: " .. tipText())
    PG.mouseMove(1, 1); tickSeconds(0.25)
    SP.Compute, s.sniperMinProfit, s.sniperMaxPrice = computeKept, minKept, maxKept
    dp:RefreshSnipe()
  end
  do -- FAL-450: the Flips view lists items cheaper on one AH than they resell for on the other, both ways
    local db, UIm = A.DB.Get(), A.UI
    local day = A.Market.DayOf(time())
    local keptC, keptBW, keptRisky = db.candles, db.candlesBW, db.settings.sniperShowRisky
    local function both(id, home, bw)
      local k = tostring(id)
      db.candles[k], db.candlesBW[k] = {}, {}
      for d = 0, 3 do
        db.candles[k][day - d] = { o = home, h = home, l = home, c = home, n = 3, a = 40 }
        db.candlesBW[k][day - d] = { o = bw, h = bw, l = bw, c = bw, n = 3, a = 12 }
      end
    end
    db.candles, db.candlesBW, db.settings.sniperShowRisky = {}, {}, nil
    both(2589, 10000, 6000)   -- buy on Blackwater, sell at home
    both(14047, 10000, 15000) -- buy at home, sell on Blackwater
    both(3858, 100000, 30000) -- far under the resale price: a bait, low trust
    A.Data.Changed(); dp:RefreshSnipe()
    click(dp.flipsChip, "Flips"); tickSeconds(0.3); checkNoErrors("sniper flips")
    check(db.settings.sniperView == "flips" and dp.flist.frame:IsShown() and not dp.plist.frame:IsShown() and not dp.elist.frame:IsShown(),
      "Flips chip did not switch the view")
    check(not dp.minProfitBox:IsShown() and not dp.maxPriceBox:IsShown(), "Flips: the Deal limits should be hidden")
    local ft = visibleTexts()
    for _, h in ipairs({ "ITEM", "TYPE", "LISTED", "BUY", "NET", "PROFIT", "MARGIN", "TRUST" }) do
      check(ft:find(h, 1, true), "Flips: column header missing: " .. h)
    end
    -- trust is read at the selling AH from the playground's price history, so which rows are low-trust is not pinned
    -- here: the shown and hidden rows together are the three items, and the hidden count is the low-trust rows
    local data, low = dp:FlipData(), 0
    for _, r in ipairs(data.rows) do if r.trust and r.trust.level == "low" then low = low + 1 end end
    check(#data.rows == 3 and data.count == 3, "Flips: the three seeded items should all be rows, got " .. #data.rows)
    check(low >= 1 and #dp.flips == 3 - low and dp.flipsHidden == low, "Flips: low-trust rows should be hidden and counted, got "
      .. #dp.flips .. " shown, " .. tostring(dp.flipsHidden) .. " hidden, " .. low .. " low")
    check(dp:HelpText():find(("%d items compared"):format(data.count), 1, true), "Flips: the (?) should say how many items were compared: " .. dp:HelpText())
    -- FAL-452: the footer under the Flips list counts the rows shown and the low-trust ones left out (a unit profit has no total)
    expectFooter("Flips", dp.flips, nil, low, dp.flist, nil, dp.flipFooter)
    for _, r in ipairs(dp.flips) do
      check(r.trust and r.trust.level ~= "low", "Flips: a low-trust row is shown without Show low-trust")
    end
    -- Show low-trust brings every row, with the count of hidden ones at zero
    click(dp.riskyButton, "Show low-trust"); tickSeconds(0.3); checkNoErrors("sniper flips risky")
    check(#dp.flips == 3 and dp.flipsHidden == 0, "Flips: Show low-trust should add the low-trust rows")
    expectFooter("Flips, risky shown", dp.flips, nil, 0, dp.flist, nil, dp.flipFooter)
    ft = visibleTexts()
    check(ft:find("faction AH -> Blackwater", 1, true) and ft:find("Blackwater -> faction AH", 1, true),
      "Flips: both directions should read faction AH -> Blackwater and back: " .. ft)
    check(ft:find("Linen Cloth", 1, true) and ft:find("Runecloth", 1, true) and ft:find("Mithril Ore", 1, true), "Flips: the item names are missing")
    for _, r in ipairs(dp.flips) do
      local lv = A.Trust.LEVELS[r.trust.level].label
      check(ft:find(lv .. " " .. r.trust.score, 1, true), "Flips: the trust (" .. lv .. " " .. r.trust.score .. ") of item " .. r.itemID .. " is not drawn")
    end
    check(ft:find("%+%d+%%") ~= nil, "Flips: the margin is not drawn")
    check(ft:find("40 \194\183 today", 1, true), "Flips: the listed units and age are not drawn")
    local row = rowWhere(function(d) return d.itemID == 2589 end)
    check(row, "Flips: no clickable Linen Cloth row")
    if row then
      local rx, ry = row:GetCenter()
      PG.mouseMove(rx, PG.SH - ry); tickSeconds(0.25)
      check(visible(GameTooltip) and tipText():find("open the Blackwater and scan there", 1, true)
        and tipText():find("Trust:", 1, true), "Flips: the row tooltip should name the buy-side AH and give the trust: " .. tipText())
      PG.mouseMove(1, 1); tickSeconds(0.1)
      click(row, "flip row"); tickSeconds(0.3); checkNoErrors("sniper flips detail")
      check(dp.detail.frame:IsShown() and dp.sel and dp.sel.kind == "flip" and dp.sel.itemID == 2589, "Flips: clicking a row should open its detail pane")
      local pt = visibleTexts()
      check(pt:find("Buy at Blackwater", 1, true) and pt:find("Sell at faction AH (market value)", 1, true) and pt:find("Normal value", 1, true) == nil,
        "Flips: the pane should name both sides: " .. pt)
      check(pt:find("40 listed", 1, true) or pt:find("12 listed", 1, true) or pt:find("listed, today", 1, true), "Flips: the units and age of the buy price are missing")
      check(pt:find("open the Blackwater and scan there", 1, true), "Flips: the pane should say where to buy")
      local shown, keptShow = nil, UIm.PeekItem
      UIm.PeekItem = function(id) shown = id end
      click(dp.detail.item, "Item details"); tickSeconds(0.2)
      UIm.PeekItem = keptShow
      check(shown == 2589, "Flips: Item details should open the item, got " .. tostring(shown))
    end
    click(dp.riskyButton, "Hide low-trust"); tickSeconds(0.2)
    check(#dp.flips == 3 - low, "Flips: hiding risky should drop the low-trust rows again")
    db.candles, db.candlesBW, db.settings.sniperShowRisky = keptC, keptBW, keptRisky
    A.Data.Changed()
    click(dp.picksChip, "Deals"); tickSeconds(0.2); checkNoErrors("sniper flips back")
    check(db.settings.sniperView == nil and dp.plist.frame:IsShown() and not dp.flist.frame:IsShown(), "Deals chip did not leave Flips")
    check(not dp.detail.frame:IsShown() and dp.sel == nil, "leaving Flips should close a Flips row's pane")
    do -- a Deals row: low-trust deals are left out until Show low-trust (FAL-531); the Trust, Margin and Age columns; the pane
      local SP, T = A.SniperPicks, A.Trust
      local computeKept = SP.Compute
      local cut = A.Sniper.Cut()
      SP.Compute = function() -- a bait deal (7% of the usual price) and an ordinary one
        return { { itemID = 2589, key = "2589", current = 10000, safe = 130000, value = 150000, volume = 20, pct = 0.07,
          profit = A.Market.AfterCut(130000, nil, cut) - 10000, days = 14, held = 0, score = 120000 },
          { itemID = 2592, key = "2592", current = 70000, safe = 100000, value = 100000, volume = 20, pct = 0.7,
            profit = A.Market.AfterCut(100000, nil, cut) - 70000, days = 14, held = 0, score = 100 } },
          { seen = 2, noPrice = 0, stale = 0, noHistory = 0, volatile = 0, lowVolume = 0, flooded = 0,
          notCheap = 0, lowProfit = 0, held = 0, over = 0, picked = 2 }
      end
      local s = A.DB.Get().settings
      local riskyKept = s.sniperShowRisky
      s.sniperShowRisky = nil
      dp:RefreshSnipe(); tickSeconds(0.2)
      local function lowIn(rows) local n = 0 for _, r in ipairs(rows) do if r.trust and r.trust.level == "low" then n = n + 1 end end return n end
      local function deal(id) for _, r in ipairs(dp.picks) do if r.itemID == id then return r end end end
      -- by default: the low-trust deals are not listed and not counted
      check(lowIn(dp.picks) == 0 and #dp.picks < 2 and deal(2589) == nil, "Deals: the bait deal (Trust Low) should be hidden by default, got " .. #dp.picks .. " rows")
      check(textOf(dp.picksChip) == A.L["Deals (%d)"]:format(#dp.picks), "Deals (N) should count only the deals shown, got " .. tostring(textOf(dp.picksChip)))
      check(dp.hiddenDeals and dp.hiddenDeals >= 1, "Deals: the hidden low-trust deals should be counted")
      check(visibleButton("Show low-trust") and not visibleButton("Hide low-trust"), "Deals: the toggle should offer Show low-trust while they are hidden")
      if #dp.picks == 0 then
        check((dp.plist.empty:GetText() or ""):find(A.L["Low-trust deals hidden: %d. Click Show low-trust to see them."]:format(dp.hiddenDeals), 1, true)
          and visible(dp.plist.empty), "Deals: an empty list should say how many low-trust deals are hidden")
      end
      local before = #dp.picks
      click(visibleButton("Show low-trust"), "Show low-trust on Deals"); tickSeconds(0.2); checkNoErrors("deals show low-trust")
      local pick = deal(2589)
      check(#dp.picks == 2 and pick and pick.trust and pick.trust.level == "low" and pick.trust.score < 40,
        "Deals: Show low-trust should list the low-trust bait deal, got " .. #dp.picks .. " rows")
      check(textOf(dp.picksChip) == A.L["Deals (%d)"]:format(2) and dp.hiddenDeals == 0, "Deals (N) should count the low-trust deals too once shown")
      check(visibleButton("Hide low-trust") and not visibleButton("Show low-trust"), "Deals: the label should flip to Hide low-trust")
      if pick then
        local pt = visibleTexts()
        local lv = T.LEVELS[pick.trust.level]
        check(pt:find("TRUST", 1, true) and pt:find(lv.label .. " " .. pick.trust.score, 1, true),
          "Deals: the Trust column should read '" .. lv.label .. " " .. pick.trust.score .. "' like the detail pane: " .. pt)
        check(pt:find("MARGIN", 1, true) and pt:find("AGE", 1, true), "Deals: the Margin and Age columns are missing")
        check(pt:find(string.format("%+.0f%%", pick.margin * 100), 1, true), "Deals: the margin of the first row is not drawn")
        -- the pane reads the same trust as the list cell
        click(rowWhere(function(d) return d == pick end), "recommended row"); tickSeconds(0.3); checkNoErrors("sniper pick detail")
        check(dp.detail.frame:IsShown() and dp.sel and dp.sel.kind == "pick", "clicking a Deals row should open its detail pane")
        pt = visibleTexts()
        check(pt:find("Lowest listing", 1, true) and pt:find("Price age", 1, true) == nil and pt:find("Trust:", 1, true), "Deals: the pane lines are missing: " .. pt)
        check(pt:find(string.format("(%d/100)", pick.trust.score), 1, true), "Deals: the pane should show the same trust score as the list: " .. pt)
        check(pt:find("Market value", 1, true) and pt:find("Safe price net of the", 1, true), "Deals: the pane should name the usual and the safe price")
        click(dp.listChip, "My list"); tickSeconds(0.2)
        check(not dp.detail.frame:IsShown(), "switching view should close a Deals row's pane")
        click(dp.picksChip, "Deals"); tickSeconds(0.2)
        -- the Trust header sorts the deals: lowest first, then highest first
        local hdr
        for i, c in ipairs(dp.plist.columns) do if c.key == "trustScore" and not dp.plist.off[i] then hdr = dp.plist.headers[i] end end
        check(hdr and hdr:IsVisible(), "Deals: the Trust header should be drawn and clickable")
        if hdr then
          click(hdr, "Trust header"); tickSeconds(0.2)
          local a, b = dp.picks[1], dp.picks[2]
          local desc = a.trustScore >= b.trustScore
          click(hdr, "Trust header again"); tickSeconds(0.2)
          check(dp.plist.sortKey == "trustScore" and (dp.picks[1].trustScore >= dp.picks[2].trustScore) ~= desc or a.trustScore == b.trustScore,
            "Deals: the Trust header should sort by trust, both ways")
        end
      end
      -- a second click hides them again
      click(visibleButton("Hide low-trust"), "Hide low-trust on Deals"); tickSeconds(0.2); checkNoErrors("deals hide low-trust")
      check(#dp.picks == before and deal(2589) == nil and visibleButton("Show low-trust"), "Deals: Hide low-trust should take the low-trust deals away again")
      check(textOf(dp.picksChip) == A.L["Deals (%d)"]:format(before), "Deals (N) should drop the hidden deals again")
      -- nothing listed with both a Max price and the low-trust deals hidden: the empty list says both, with their counts
      do
        local two, maxKept = SP.Compute, s.sniperMaxPrice
        SP.Compute = function() local r, st = two(); st.over = 3; return { r[1] }, st end
        s.sniperMaxPrice = 5000
        dp:RefreshSnipe(); tickSeconds(0.2)
        local et = dp.plist.empty:GetText() or ""
        check(#dp.picks == 0 and visible(dp.plist.empty) and et:find(A.L["No deals at or under your Max price: %d hidden."]:format(3), 1, true)
          and et:find(A.L["Low-trust deals hidden: %d. Click Show low-trust to see them."]:format(1), 1, true),
          "Deals: with a Max price and low-trust deals hidden the empty list should say both counts, reads: " .. et)
        SP.Compute, s.sniperMaxPrice = two, maxKept
        dp:RefreshSnipe(); tickSeconds(0.2)
      end
      s.sniperShowRisky = riskyKept
      SP.Compute = computeKept
      dp:RefreshSnipe()
    end
  end
  click(dp.listChip, "My list"); tickSeconds(0.2); checkNoErrors("sniper view switch")
  check(A.DB.Get().settings.sniperView == "list" and dp.elist.frame:IsShown() and not dp.plist.frame:IsShown(), "My list chip did not switch the view")
  check(visibleTexts():find("My list is empty", 1, true), "empty snipe list text missing")
  -- add by name, by id, by link; duplicates and unknown names are refused with a message
  local function addText(t) dp.itemBox:SetText(t); click(dp.addButton, "Add"); tickSeconds(0.3); checkNoErrors("snipe add") end
  addText("Wool Cloth"); addText("14047"); addText("|cffffffff|Hitem:3858::::::::|h[Mithril Ore]|h|r")
  addText("Wool Cloth"); check(visibleTexts():find("already on My list", 1, true), "duplicate add not reported")
  addText("Zzzz Nothing"); check(visibleTexts():find("No item called", 1, true), "unknown name not reported")
  addText("1710"); addText("12640")
  check(#Sn.List() == 5, "snipe list should hold 5 items, has " .. #Sn.List())
  -- a shift-click while the Add box has focus fills it with an item the player does not own: Blizzard's link click (bags,
  -- chat) and Auctionator's rows (ChatFrameUtil.InsertLink); Add then takes that item, not whatever the name resolves to
  do
    local snapper = "|cffffffff|Hitem:6289::::::::|h[Longjaw Mud Snapper]|h|r"
    click(dp.itemBox.edit, "Add box"); check(PG.focus == dp.itemBox.edit, "clicking the Add box did not focus it")
    HandleModifiedItemClick("|cffffffff|Hitem:6291::::::::|h[Brilliant Smallfish]|h|r")
    check(dp.itemBox:GetText() == "Brilliant Smallfish", "a shift-clicked link did not fill the Add box: " .. dp.itemBox:GetText())
    ChatFrameUtil.InsertLink(snapper)
    check(dp.itemBox:GetText() == "Longjaw Mud Snapper", "an Auctionator row's link did not fill the Add box: " .. dp.itemBox:GetText())
    dp.itemBox.edit:ClearFocus(); ChatFrameUtil.InsertLink("|cffffffff|Hitem:6291::::::::|h[Brilliant Smallfish]|h|r")
    check(dp.itemBox:GetText() == "Longjaw Mud Snapper", "a link filled the Add box without focus")
    click(dp.addButton, "Add"); tickSeconds(0.3); checkNoErrors("snipe add shift-clicked")
    local added = false
    for _, e in ipairs(Sn.List()) do if e.itemID == 6289 then added = true end end
    check(added and #Sn.List() == 6, "Add did not take the shift-clicked item")
    Sn.Remove(6289); dp:RefreshSnipe()
  end
  check(#dp.entries == 5 and dp.entries[1].value, "editor rows missing the market value")
  check(visibleTexts():find("70% of value", 1, true), "threshold not shown as % of value")
  -- change pct through the row menu, a fixed max through the edit box, remove
  local pctBtn = visibleButton("70% of value")
  local entries = openMenu(pctBtn, "pct button")
  click(menuEntry(entries, "85%"), "85%"); tickSeconds(0.2)
  check(Sn.List()[1].pct == 0.85 or Sn.List()[2].pct == 0.85 or Sn.List()[3].pct == 0.85, "pct change not stored")
  local eid = dp.entries[1].itemID
  Sn.Set(eid, { mode = "max", max = 12345 }); dp:RefreshSnipe()
  check(visibleButton("Max " .. A.Util.CoinsShort(12345)), "fixed max not shown")
  Sn.Set(eid, { mode = "pct" }); dp:RefreshSnipe()
  local before = #Sn.List()
  click(visibleButton("Remove"), "Remove"); tickSeconds(0.2)
  check(#Sn.List() == before - 1, "remove did not shrink the list")
  -- a bulk add turns its button into Undo; Undo takes back only what that click added and keeps what was already on the list
  do
    local realWl, kept = Sn.FromWatchlist, Sn.List()[1].itemID
    Sn.FromWatchlist = function() return { kept, 2772, 2775 } end
    local n0 = #Sn.List()
    local function label() return textOf(dp.watchlistButton) end
    click(dp.watchlistButton, "Add Watchlist"); tickSeconds(0.2); checkNoErrors("add watchlist")
    check(#Sn.List() == n0 + 2 and label() == "Undo add", "watchlist add should add the 2 new items and offer Undo, label " .. tostring(label()))
    check(textOf(dp.addButton) == "Add", "only the button that added should offer Undo")
    click(dp.watchlistButton, "Undo add"); tickSeconds(0.2); checkNoErrors("undo bulk add")
    local ids = {}
    for _, e in ipairs(Sn.List()) do ids[e.itemID] = true end
    check(#Sn.List() == n0 and ids[kept] and not ids[2772] and not ids[2775], "Undo should remove only the items the click added")
    check(label() == "Add Watchlist" and visibleTexts():find("Removed the 2 items just added", 1, true), "Undo should report and restore the label")
    click(dp.watchlistButton, "Add watchlist again"); tickSeconds(0.2)
    addText("Zzzz Nothing")
    check(label() == "Add Watchlist", "a later add message should drop Undo")
    Sn.FromWatchlist = function() return { kept } end
    click(dp.watchlistButton, "Add watchlist, nothing new"); tickSeconds(0.2)
    check(label() == "Add Watchlist", "a bulk add that added nothing should not offer Undo")
    Sn.Remove(2772); Sn.Remove(2775); dp:RefreshSnipe()
    Sn.FromWatchlist = realWl
  end
  A.Settings = A.Settings
  A.DB.Get().sniper = {}; Sn.Add(2589, { pct = 0.7 }); Sn.Add(14047, { pct = 0.9 }); Sn.Add(6731, { pct = 0.9 }); Sn.Add(858, { max = 1, mode = "max" })
  dp:RefreshSnipe()
  do -- calibration: the Sniper deals you bought per trust level; hovering a level lists its top items
    check(visibleTexts():find("Deals you bought: none yet", 1, true), "empty calibration line missing")
    local db, t0 = A.DB.Get(), time() - 20 * 86400
    local added = {}
    local function rec(list, r)
      r.id = A.DB.NextId(); r.char = A.Util.Char(); r.house = A.Util.House()
      list[#list + 1] = r; added[#added + 1] = { list, r }
    end
    rec(db.purchases, { t = t0, itemID = 99001, itemName = "Test Deal Herb", qty = 4, price = 400, unit = 100, snipe = { level = "high", score = 80, profit = 40 } })
    rec(db.sales, { t = t0 + 86400, itemID = 99001, itemName = "Test Deal Herb", qty = 4, gross = 800, cut = 40 })
    rec(db.purchases, { t = t0, itemID = 99002, itemName = "Test Stuck Ore", qty = 2, price = 400, unit = 200, snipe = { level = "low", score = 20, profit = 30 } })
    -- the ore is still in a bag: only units held can be stuck (FAL-531)
    local invKept = db.inv
    db.inv = { [A.Util.Char()] = { bags = { [99002] = 2 }, bank = {}, mail = {} } }
    A.Inventory.rev = A.Inventory.rev + 1
    A.Data.Changed(); dp:RefreshSnipe(); tickSeconds(0.2); checkNoErrors("calibration")
    local txt = visibleTexts()
    check(txt:find("Deals you bought: 2", 1, true) and txt:find("realised vs expected", 1, true), "calibration line missing")
    local cal = dp.calibration
    check(cal and cal.levels.high.lots == 1 and cal.levels.high.sold == 4 and cal.levels.low.lots == 1 and cal.levels.low.stuck == 2,
      "calibration buckets wrong")
    local high = dp.calibCells[1]
    check(high and visible(high) and high.fs:GetText():find("High", 1, true), "High bucket not drawn")
    if high then
      high:GetScript("OnEnter")(high)
      local lines = {}
      for _, l in ipairs(GameTooltip._lines or {}) do lines[#lines + 1] = l.text end
      check(table.concat(lines, "\n"):find("Test Deal Herb", 1, true), "bucket tooltip lacks its top items")
      GameTooltip:Hide()
    end
    for i = #added, 1, -1 do
      local list, r = added[i][1], added[i][2]
      for j = #list, 1, -1 do if list[j] == r then table.remove(list, j) end end
    end
    db.inv = invKept
    A.Inventory.rev = A.Inventory.rev + 1
    A.Data.Changed(); dp:RefreshSnipe()
  end
  -- AH open: a full scan with stubbed search results, one search per click
  local sent, listingsFor = {}, {
    [2589] = { { 11, 20, 40, "c" }, { 12, 20, 55, "c" } },   -- auctionID, qty, unit, kind: 40 and 55 vs value ~55*...
  }
  local api = C_AuctionHouse
  local old = {}
  for _, k in ipairs({ "MakeItemKey", "SendSearchQuery", "GetNumCommoditySearchResults", "GetCommoditySearchResultInfo", "GetNumItemSearchResults",
    "GetItemSearchResultInfo", "StartCommoditiesPurchase", "ConfirmCommoditiesPurchase", "CancelCommoditiesPurchase", "PlaceBid" }) do old[k] = api[k] end
  local value = { [2589] = 1000, [14047] = 1000, [6731] = 100000, [858] = 1000 }
  Sn.SetValueProvider(function(id) return value[id] end)
  local calls = { start = 0, confirm = 0, bid = 0 }
  api.MakeItemKey = function(id) return { itemID = id } end
  api.SendSearchQuery = function(key) sent[#sent + 1] = key.itemID end
  api.GetNumCommoditySearchResults = function(id) return id == 2589 and 2 or (id == 14047 and 1 or 0) end
  api.GetCommoditySearchResultInfo = function(id, i)
    if id == 2589 then return ({ { auctionID = 1, quantity = 12, unitPrice = 400, itemLink = "|Hitem:2589::::::::|h[Linen Cloth]|h" },
      { auctionID = 2, quantity = 5, unitPrice = 900, itemLink = "|Hitem:2589::::::::|h[Linen Cloth]|h" } })[i] end
    return { auctionID = 3, quantity = 4, unitPrice = 850, itemLink = "|Hitem:14047::::::::|h[Runecloth]|h" }
  end
  api.GetNumItemSearchResults = function() return 1 end
  api.GetItemSearchResultInfo = function() return { auctionID = 9, quantity = 1, buyoutAmount = 60000, itemLink = "|Hitem:6731::::::::|h[Ironforge Breastplate]|h" } end
  api.StartCommoditiesPurchase = function() calls.start = calls.start + 1 end
  api.ConfirmCommoditiesPurchase = function() calls.confirm = calls.confirm + 1 end
  api.CancelCommoditiesPurchase = function() end
  api.PlaceBid = function() calls.bid = calls.bid + 1 end
  PG.fireEvent("AUCTION_HOUSE_SHOW"); tickSeconds(0.3); checkNoErrors("ah open")
  check(not A.Trust.ShowRisky(A.DB.Get().settings), "low-trust listings should be hidden by default")
  click(visibleButton("Show low-trust"), "Show low-trust"); tickSeconds(0.1) -- the dummy prices are a random walk: keep every hit
  check(A.Trust.ShowRisky(A.DB.Get().settings) and visibleButton("Hide low-trust"), "Show low-trust did not switch the setting")
  check(not visibleButton("Scan"), "the window's Sniper page has no Scan button with the AH open either")
  -- the Scan key and the AH panel's Scan button both press AHLedger_SnipeScan
  local function press() AHLedger_SnipeScan(); tickSeconds(0.2) end
  press()
  check(#sent == 1 and sent[1] == 2589, "first press should search the first item")
  check(Sn.Status().awaiting, "a search should be out after the first press")
  press(); check(#sent == 1, "a press while waiting must not send another search")
  check(dp:HelpText():find("Still waiting for the last search", 1, true), "waiting message missing")
  PG.fireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2589); tickSeconds(0.2); checkNoErrors("results 1")
  check(dp:HelpText():find("1 of 4 items searched", 1, true), "progress 1 of 4 missing")
  check(#dp.hits == 1 and dp.hits[1].itemID == 2589, "first result should produce one hit")
  press(); PG.fireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 14047); tickSeconds(0.2)
  press(); PG.fireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 6731 }); tickSeconds(0.2)
  press() -- 858 has a max of 1 copper: searched, no results event needed yet
  check(#sent == 4, "four presses should send four searches, sent " .. #sent)
  PG.fireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 858); tickSeconds(0.2)
  press()
  check(Sn.Status().done and dp:HelpText():find("4 of 4 items searched", 1, true), "scan not finished after the last press")
  check(#dp.hits == 3, "expected 3 hits (400, 850, 60000 copper), got " .. #dp.hits)
  check(dp.hits[1].rank < dp.hits[2].rank and dp.hits[1].inBudget, "hits not ranked by the buy list")
check(dp.hits[1].chance and dp.hits[1].confidence, "hit without a sell chance")
  check(visibleTexts():find("40%", 1, true) and visibleTexts():find("Linen Cloth", 1, true), "results table does not show the hit")
  local low = 0
  for _, h in ipairs(dp.hits) do
    check(h.trust and A.Trust.LEVELS[h.trust.level] and #h.trust.checks > 0, "hit without a trust score and reasons")
    if h.trust and h.trust.level == "low" then low = low + 1 end
  end
  check(visibleTexts():find("TRUST", 1, true) or visibleTexts():find("Trust", 1, true), "Trust column header missing")
  click(visibleButton("Hide low-trust"), "Hide low-trust"); tickSeconds(0.1)
  check(#dp.hits == 3 - low and dp.hiddenRisky == low, "Hide low-trust should drop the low-trust hits")
  click(visibleButton("Show low-trust"), "Show low-trust again"); tickSeconds(0.1)
  check(#dp.hits == 3, "Show low-trust should bring every hit back")
  do -- FAL-452: the footer counts the hits listed; low-trust hidden changes with Show low-trust
    expectFooter("Sniper results", dp.hits, "estProfit", 0)
    local realFilter = A.Trust.Filter
    A.Trust.Filter = function(hits, show)
      if show then return hits, 0 end
      local kept = {}
      for i = 2, #hits do kept[#kept + 1] = hits[i] end
      return kept, 1
    end
    click(visibleButton("Hide low-trust"), "Hide low-trust (footer)"); tickSeconds(0.1)
    check(#dp.hits == 2 and dp.hiddenRisky == 1, "Hide low-trust should drop the first hit here")
    expectFooter("Sniper results, low-trust hidden", dp.hits, "estProfit", 1)
    A.Trust.Filter = realFilter
    click(visibleButton("Show low-trust"), "Show low-trust (footer)"); tickSeconds(0.1)
    expectFooter("Sniper results, risky shown", dp.hits, "estProfit", 0)
  end
  do -- hovering a hit lists its trust level and reasons
    local hrow
    for _, e in ipairs(PG.frameOrder()) do
      if e.f.data == dp.hits[1] and visible(e.f) and e.f:GetScript("OnEnter") then hrow = e.f end
    end
    check(hrow, "no row frame for the first hit")
    if hrow then
      hrow:GetScript("OnEnter")(hrow)
      local txt = {}
      for _, l in ipairs(GameTooltip._lines or {}) do txt[#txt + 1] = l.text end
      txt = table.concat(txt, "\n")
      check(txt:find("Trust: ", 1, true) and txt:find("Click the row to see each check", 1, true), "hit tooltip lacks the trust level and the pointer to the pane")
      GameTooltip:Hide()
    end
  end
  do -- FAL-451: the scan table has Margin and Age columns; a click opens the detail pane with the numbers and every trust check
    local vt = visibleTexts()
    check(vt:find("MARGIN", 1, true) and vt:find("AGE", 1, true), "scan table: the Margin and Age columns are missing")
    local h = dp.hits[1]
    check(vt:find(string.format("%+.0f%%", h.margin * 100), 1, true), "scan table: the margin of the first hit is not drawn")
    check(h.ageSec and vt:find("now", 1, true), "scan table: a fresh scan reads now in the Age column")
    check(not dp.detail.frame:IsShown() and dp.sel == nil, "the pane should be closed before a row is clicked")
    local listW = dp.rlist.frame:GetWidth()
    local row = rowWhere(function(d) return d == h end)
    dp.focus = function(r) return r == h end -- what a jump from Plan leaves behind
    click(row, "scan row"); tickSeconds(0.3); checkNoErrors("sniper detail")
    check(dp.focus == nil, "a click on a row should clear the highlight a Plan jump left")
    check(dp.detail.frame:IsShown() and dp.sel and dp.sel.kind == "hit" and dp.sel.itemID == h.itemID, "clicking a scan row should open its detail pane")
    do -- a scan listing's pane sits beside the results: My list's add row and editor keep their width
      local keptView = A.DB.Get().settings.sniperView
      local chip = keptView == "list" and dp.listChip or keptView == "flips" and dp.flipsChip or dp.picksChip
      click(dp.listChip, "My list"); tickSeconds(0.3); checkNoErrors("sniper detail my list")
      check(dp.detail.frame:IsShown() and dp.sel and dp.sel.kind == "hit", "the pane should stay open on My list")
      for name, w in pairs({ itemBox = dp.itemBox, addButton = dp.addButton, watchlistButton = dp.watchlistButton }) do
        check(w:GetBottom() >= dp.detail.frame:GetTop() - 1 or w:GetRight() <= dp.detail.frame:GetLeft() + 1,
          "the add row's " .. name .. " runs under the detail pane")
      end
      check(dp.elist.frame:GetBottom() >= dp.detail.frame:GetTop() - 1, "the pane should start under My list's editor")
      click(dp.detail.close, "pane close"); tickSeconds(0.2)
      click(chip, "back to the view"); tickSeconds(0.2)
      for _, x in ipairs(dp.hits) do if x.itemID == h.itemID and x.auctionID == h.auctionID then h = x end end -- a refresh rebuilds the rows
      click(rowWhere(function(d) return d == h end), "scan row"); tickSeconds(0.3)
    end
    do -- a key that is no item (a pet) has no item peek to open
      dp.detail:Show({ kind = "flip", itemID = nil, facts = { { key = "lowest", label = "Buy at Blackwater", text = "1g" } } }, "A Pet")
      tickSeconds(0.1)
      check(not dp.detail.item:IsShown(), "Item details must be hidden for a row with no item")
      dp:RefreshDetail(); dp.detailRow = nil; dp:RefreshDetail(); tickSeconds(0.1)
      check(dp.detail.item:IsShown(), "Item details should come back for a row with an item")
    end
    check(dp.rlist.frame:GetWidth() < listW and dp.rlist.frame:GetRight() <= dp.detail.frame:GetLeft() + 1,
      "the pane should narrow the results, not cover them")
    check(dp.detail.frame:GetRight() <= dp.snipe:GetRight() + 1 and dp.detail.frame:GetLeft() >= dp.snipe:GetLeft(), "the pane should sit inside the Sniper page")
    local pt = visibleTexts()
    for _, label in ipairs({ "Lowest listing", "Market value (14-day median)", "Net of the", "Profit", "Price age" }) do
      check(pt:find(label, 1, true), "detail pane: line missing: " .. label)
    end
    check(pt:find("Scanned now", 1, true) or pt:find("Scanned 0", 1, true) or pt:find("Scanned", 1, true), "detail pane: the price age is missing")
    check(pt:find("Trust: " .. A.Trust.LEVELS[h.trust.level].label, 1, true), "detail pane: the trust level is missing")
    for i, c in ipairs(h.trust.checks) do
      local fs = dp.detail.checks[i]
      check(fs and (fs:GetText() or ""):find(c.text, 1, true), "detail pane: the trust check is missing: " .. c.text)
    end
    check(dp.detail.title:GetText() == h.itemName, "detail pane: the item name is the title")
    click(dp.detail.close, "pane close"); tickSeconds(0.2); checkNoErrors("sniper detail close")
    check(not dp.detail.frame:IsShown() and dp.sel == nil and dp.rlist.frame:GetWidth() >= listW - 1, "the x should close the pane and give the results their width back")
    click(rowWhere(function(d) return d == h end), "scan row again"); tickSeconds(0.2)
    check(dp.detail.frame:IsShown(), "the pane should open again")
    click(rowWhere(function(d) return d == h end), "scan row to close"); tickSeconds(0.2)
    check(not dp.detail.frame:IsShown(), "clicking the selected row should close the pane")
  end
  -- item buy: one click, a bid at the buyout
  local rows = {}
  for _, e in ipairs(PG.frameOrder()) do local fr = e.f
    if fr._cname == "Button" and fr._fs and fr._fs:GetText() == "Buy" and visible(fr) then rows[#rows + 1] = fr end end
  check(#rows == 3, "each hit needs a Buy button, found " .. #rows)
  local itemBuy
  for _, r in ipairs(rows) do if r:GetParent() and r:GetParent():GetParent() and r:GetParent():GetParent().data and not r:GetParent():GetParent().data.commodity then itemBuy = r end end
  click(itemBuy, "Buy item"); check(calls.bid == 0 and sent[#sent] == 6731, "item buy must search it again first, not bid")
  check(visibleButton("Checking..."), "item re-check label missing")
  PG.fireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 6731 }); tickSeconds(0.2); checkNoErrors("item recheck")
  click(visibleButton("Confirm 1\195\151 @ " .. A.Util.Coins(60000, true)), "Confirm item"); check(calls.bid == 1, "item confirm should place one bid")
  PG.fireEvent("BID_PLACED", 9); tickSeconds(0.2)
  check(#dp.hits == 2, "bought item should leave the results")
  local function buyFor(id)
    for _, e in ipairs(PG.frameOrder()) do local fr = e.f
      if fr._cname == "Button" and fr._fs and fr._fs:GetText() == "Buy" and visible(fr) then
        local row = fr:GetParent() and fr:GetParent():GetParent()
        if row and row.data and row.data.itemID == id then return fr end
      end
    end
  end
  -- commodity: Buy quotes the price, the second click confirms
  click(buyFor(2589), "Buy commodity"); tickSeconds(0.2)
  check(calls.start == 1 and calls.confirm == 0, "first commodity click must only start the purchase")
  check(visibleButton("Getting price..."), "waiting label missing")
  PG.fireEvent("COMMODITY_PRICE_UPDATED", 199, 2388); tickSeconds(0.2); checkNoErrors("price")
  -- the last price before the money goes is exact: 1s 99c, never rounded to 1s
  local confirm = visibleButton("Confirm 12\195\151 @ " .. A.Util.Coins(199, true))
  check(confirm and confirm:GetText():find("CopperIcon", 1, true), "Confirm label with quantity and the exact unit price (1s 99c) missing")
  check(visibleButton("Cancel"), "Cancel button missing for a pending purchase")
  click(visibleButton("Cancel"), "Cancel"); check(Sn.Pending() == nil, "cancel should clear the pending purchase")
  click(buyFor(2589), "Buy commodity again"); PG.fireEvent("COMMODITY_PRICE_UPDATED", 199, 2388); tickSeconds(0.2)
  click(visibleButton("Confirm 12\195\151 @ " .. A.Util.Coins(199, true)), "Confirm"); check(calls.confirm == 1, "second click should confirm")
  PG.fireEvent("COMMODITY_PURCHASE_SUCCEEDED"); tickSeconds(0.2); checkNoErrors("bought")
  check(#dp.hits == 1, "bought commodity should leave the results")
  -- Buy next key and the wheel over the results: the key starts the top listing, the wheel drops it again
  -- the stock cap keeps an item you hold plenty of off the buy list (the playground holds 100+ of it)
  check(Sn.Queue()[1] == nil, "the stock cap should keep an item held over the cap off the buy list")
  A.Targets.SetCap(A.DB.Get(), 0)
  local startedBefore = calls.start
  AHLedger_SnipeBuy(); tickSeconds(0.2); checkNoErrors("buy key")
  check(calls.start == startedBefore + 1 and calls.confirm == 1, "Buy next key must start the top listing and never confirm in the same press")
  PG.fireEvent("COMMODITY_PRICE_UPDATED", 850, 3400); tickSeconds(0.2)
  check(Sn.Pending() and Sn.Pending().armed, "price within the threshold should arm the confirm")
  local nhits = #Sn.Hits()
  -- wheel buying is opt-in (FAL-382): by default a wheel tick over the results never buys, however long the pause
  check(A.DB.Get().settings.sniperWheel == nil, "the wheel test starts on the default setting")
  tickSeconds(Sn.WHEEL_PAUSE + 0.2); PG.fire(dp.rlist.scrollBox, "OnMouseWheel", 1); tickSeconds(0.2); checkNoErrors("wheel off by default")
  check(calls.confirm == 1 and Sn.Pending() and Sn.Pending().armed, "wheel buying is off by default: a wheel tick must not buy")
  A.DB.Get().settings.sniperWheel = true
  PG.fire(dp.rlist.scrollBox, "OnMouseWheel", -1); tickSeconds(0.1); checkNoErrors("wheel")
  check(Sn.Pending() and Sn.Pending().armed and calls.confirm == 1 and #Sn.Hits() == nhits,
    "wheel down should scroll: keep the armed purchase and the listings, buy nothing")
  PG.fire(dp.rlist.scrollBox, "OnMouseWheel", 1); checkNoErrors("wheel up too soon")
  check(calls.confirm == 1 and Sn.Pending() and Sn.Pending().armed, "a wheel tick right after another must not confirm")
  local function fillBar()
    local b = visibleButton("Confirm 4\195\151 @ " .. A.Util.CoinsShort(850))
    local bar = b and b:GetParent() and nil
    for _, e in ipairs(PG.frameOrder()) do
      if e.f.fill and e.f.frac and e.f:GetParent() == b and visible(e.f) then bar = e.f end
    end
    return b, bar
  end
  PG.tick(0.25)
  local cb, bar = fillBar()
  check(cb, "armed Confirm button missing"); check(bar and bar.frac > 0 and bar.frac < 1, "the Confirm button should show the filling wheel bar")
  tickSeconds(0.5)
  cb, bar = fillBar(); check(bar and bar.frac == 1, "the wheel bar should be full after the pause")
  PG.fire(dp.rlist.scrollBox, "OnMouseWheel", 1); tickSeconds(0.2); checkNoErrors("wheel confirm")
  check(calls.confirm == 2, "a wheel tick after the pause should confirm")
  check(Sn.Pending() and Sn.Pending().status == "sent" and not visibleButton("Cancel"), "a sent purchase has no Cancel")
  AHLedger_SnipeBuy(); tickSeconds(0.2)
  check(Sn.Pending() and Sn.Pending().status == "sent", "Buy next must never cancel a sent purchase")
  PG.fireEvent("COMMODITY_PURCHASE_FAILED"); tickSeconds(0.2); checkNoErrors("wheel purchase failed") -- keeps the listing
  check(Sn.Pending() == nil, "a failed purchase clears the pending one")
  A.DB.Get().settings.sniperWheel = false; dp:Wheel(1); check(Sn.Pending() == nil, "wheel must do nothing when switched off")
  A.DB.Get().settings.sniperWheel = nil
  check(dp.rlist.scrollBox._wheel and dp.rlist.scrollBox:GetScript("OnMouseWheel"), "results list has no wheel handler")
  A.DB.Get().settings.sniperWheel = false
  local nh = #Sn.Hits(); PG.fire(dp.rlist.scrollBox, "OnMouseWheel", -1); tickSeconds(0.1); checkNoErrors("wheel script")
  check(#Sn.Hits() == nh, "wheel script must do nothing when switched off")
  A.DB.Get().settings.sniperWheel = nil
  -- A rejected popup must not leave the binding waiting for a dialog that never opened.
  local popup, realShow = nil, StaticPopup_Show
  StaticPopup_Show = function() return nil end
  A.DB.Get().settings.sniperAsk = "always"
  AHLedger_SnipeBuy()
  PG.fireEvent("COMMODITY_PRICE_UPDATED", 850, 3400); tickSeconds(0.2)
  AHLedger_SnipeBuy()
  check(Sn.Pending() == nil, "unavailable confirmation did not cancel the purchase")
  check(calls.confirm == 2, "unavailable confirmation should never pay")
  check(dp:HelpText():find("confirmation window is not available", 1, true), "unavailable confirmation did not say why")
  -- Declining an ask skips this listing: the binding must move on instead of asking again.
  StaticPopup_Show = function(which, text, _, data) popup = { which = which, text = text, data = data }; return popup end
  local function twoListings()
    Sn.Start({ 14047, 2589 })
    Sn.Step(); PG.fireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 14047)
    Sn.Step(); PG.fireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2589); tickSeconds(0.2)
  end
  twoListings()
  local first = Sn.Queue()[1]
  AHLedger_SnipeBuy()
  if first then PG.fireEvent("COMMODITY_PRICE_UPDATED", first.unitPrice, first.unitPrice * first.units) end
  AHLedger_SnipeBuy()
  check(popup and popup.which == "AHLEDGER_SNIPER_BUY", "Buy next did not open the confirmation")
  check(calls.confirm == 2, "Buy next paid without a confirmation click")
  if popup then StaticPopupDialogs[popup.which].OnCancel(nil, popup.data) end
  A.DB.Get().settings.sniperAsk = nil
  popup = nil
  AHLedger_SnipeBuy()
  local nextBuy = Sn.Pending()
  check(first and nextBuy and nextBuy.itemID ~= first.itemID, "Buy next did not advance after declining the confirmation")
  Sn.CancelPurchase()
  twoListings()
  AHLedger_SnipeBuy()
  local raised = Sn.Pending()
  if raised then PG.fireEvent("COMMODITY_PRICE_UPDATED", 5000, 5000 * raised.qty) end
  check(popup and popup.which == "AHLEDGER_SNIPER_BUY", "price offer did not open automatically")
  if popup then StaticPopupDialogs[popup.which].OnCancel(nil, popup.data) end
  popup = nil
  AHLedger_SnipeBuy()
  nextBuy = Sn.Pending()
  check(raised and nextBuy and nextBuy.itemID ~= raised.itemID, "Buy next did not advance after declining the new price")
  -- A quote above the deal price is offered at the new price; only accepting it pays.
  if nextBuy then PG.fireEvent("COMMODITY_PRICE_UPDATED", 5000, 5000 * nextBuy.qty) end
  tickSeconds(0.2)
  check(popup and popup.which == "AHLEDGER_SNIPER_BUY", "new price offer missing")
  check(calls.confirm == 2, "new price was paid without a confirmation click")
  if popup then StaticPopupDialogs[popup.which].OnAccept(nil, popup.data) end
  check(calls.confirm == 3, "accepting the offered price did not confirm it")
  PG.fireEvent("COMMODITY_PURCHASE_SUCCEEDED")
  StaticPopup_Show = realShow
  -- AH closed again: a press says so
  PG.fireEvent("AUCTION_HOUSE_CLOSED"); tickSeconds(0.2)
  AHLedger_SnipeScan(); tickSeconds(0.1)
  check(dp:HelpText():find("AH is closed", 1, true), "a Scan press with the AH closed should say it is closed")
  Sn.SetValueProvider(nil)
  for k, v in pairs(old) do api[k] = v end
  A.DB.Get().sniper = {}
  A.Targets.SetCap(A.DB.Get(), nil)
end

-- Crafts mode: cached recipes by profit, missing materials into a shopping list
do
  goTo("Goblinomics", "goldmaking")
  click(visibleButton("Crafts"), "Crafts mode")
  tickSeconds(0.4); checkNoErrors("crafts mode")
  check(A.DB.Get().settings.goldTab == "crafts", "crafts mode not saved")
  check(dp.clist.frame:IsShown() and not dp.snipe:IsShown(), "crafts list should replace the Sniper panel")
  check(#dp.rows > 0, "crafts mode has no rows from the dummy recipes")
  expectFooter("Crafts", dp.rows, "profit", nil, dp.clist, dp.craftTotal)
  do -- FAL-452: with no scan in Auctionator's data the footer says so
    local st = Auctionator.SavedState
    local keep = { st.TimeOfLastReplicateScan, st.TimeOfLastGetAllScan, st.TimeOfLastBrowseScan }
    check(A.History.LastScanTime() ~= nil, "the dummy data should carry a scan time")
    st.TimeOfLastReplicateScan, st.TimeOfLastGetAllScan, st.TimeOfLastBrowseScan = nil, nil, nil
    dp:Refresh()
    check(plainText(dp.footer.right:GetText()) == "No scan yet", "no scan: the footer says so: " .. tostring(dp.footer.right:GetText()))
    st.TimeOfLastReplicateScan, st.TimeOfLastGetAllScan, st.TimeOfLastBrowseScan = keep[1], keep[2], keep[3]
    dp:Refresh()
    expectFooter("Crafts (scan back)", dp.rows, "profit", nil, dp.clist, dp.craftTotal)
  end
  do -- FAL-452: the scan age moves on with time, and at once when a scan finishes
    local st = Auctionator.SavedState
    local keep = st.TimeOfLastBrowseScan
    st.TimeOfLastBrowseScan = time() - 5 * 60
    tickSeconds(16)
    check(plainText(dp.footer.right:GetText()) == "Your scan " .. A.Util.Ago(5 * 60), "the footer's scan age should follow the time: " .. tostring(dp.footer.right:GetText()))
    st.TimeOfLastBrowseScan = time() - 90 * 60
    Auctionator.EventBus:Fire(nil, "FullScanComplete", {})
    check(plainText(dp.footer.right:GetText()) == "Your scan " .. A.Util.Ago(90 * 60), "a finished scan should update the footer's scan age: " .. tostring(dp.footer.right:GetText()))
    st.TimeOfLastBrowseScan = keep
    dp:Refresh()
  end
  check(visibleTexts():find("MATERIALS", 1, true) and visibleTexts():find("MAKE", 1, true), "crafts headers not drawn")
  -- FAL-344: the sale column is what a craft is expected to bring (its chance to sell within a day, the deposit lost
  -- when it does not), and a craft that loses money at that is no row
  check(visibleTexts():find("EXPECTED", 1, true), "the crafts list should head its sale column Expected")
  do
    local loss
    for _, r in ipairs(dp.rows) do if not (r.profit and r.profit >= 1) then loss = r end end
    check(not loss, "a craft that loses money should be no row: " .. tostring(loss and loss.itemName))
  end
  -- FAL-344: a product whose price data DealMath does not trust is no row: the info line counts it as not enough data
  do
    local DM, realQ = A.DealMath, A.DealMath.Quality
    local first = dp.rows[1]
    DM.Quality = function(key, ...)
      if first and key == tostring(first.itemID) then return { ok = false, reason = "stale" } end
      return realQ(key, ...)
    end
    A.Data.Changed(); click(visibleButton("Crafts"), "Crafts mode (untrusted product)"); tickSeconds(0.4)
    local gone = true
    for _, r in ipairs(dp.rows) do if first and r.recipeID == first.recipeID then gone = false end end
    check(first and gone, "a craft whose product has too little data should be no row")
    check(dp:HelpText():find("need a scan", 1, true), "the crafts (?) should count the craft without enough data: " .. dp:HelpText())
    DM.Quality = realQ
    A.Data.Changed(); click(visibleButton("Crafts"), "Crafts mode (data back)"); tickSeconds(0.4)
    check(first and dp.rows[1] and dp.rows[1].recipeID == first.recipeID, "the craft is back once its data is trusted")
  end
  -- FAL-447: Known recipes only (on by default) lists the recipes a character knows; off adds the ones no character knows
  -- (Unlearned in Known by), and their detail says what the recipe costs and in how many crafts it pays back
  do
    local RS, db = A.RecipeSources, A.DB.Get()
    local set = db.settings
    local base = dp.rows[1]
    local taught = {}
    for k, v in pairs(RS.Get(db, 2598)) do taught[k] = v end
    taught.cost = 5000
    local realUnlearned = RS.Unlearned
    RS.Unlearned = function()
      return { { id = -9001, itemID = 2598, row = taught, can = { "Tester-Realm" },
        recipe = { o = base.recipe.o, q = base.recipe.q, r = base.recipe.r, p = base.recipe.p } } }
    end
    A.Data.Changed(); dp:Refresh(); tickSeconds(0.3)
    check(visible(dp.knownButton) and dp.knownButton:GetText() == "Known recipes only", "Crafts should show the Known recipes only button")
    check(visibleTexts():find("KNOWN BY", 1, true) and visibleTexts():find("TRUST", 1, true), "the crafts list should head Known by and Trust")
    check(not visibleTexts():find("RECIPE", 1, true) and not visibleTexts():find("PAYS BACK", 1, true), "Recipe and Pays back columns belong to the unlearned view")
    local known
    for _, r in ipairs(dp.rows) do
      check(not r.unlearned, "with Known recipes only on, no row is unlearned")
      if r.who or r.trust then known = r end
    end
    check(known and known.trust, "a known row carries the trust of its product")
    click(dp.knownButton, "Known recipes only (off)"); tickSeconds(0.4)
    checkNoErrors("crafts known off")
    check(set.craftUnlearned == true, "the button should turn Known recipes only off")
    dp.clist.sortKey, dp.clist.sortAsc = "recipePrice", true; dp:Refresh(); tickSeconds(0.2)
    local un
    for _, r in ipairs(dp.rows) do if r.unlearned then un = r end end
    check(un and un.recipePrice and un.recipePrice <= 5000 and un.payback == RS.Payback(un.recipePrice, un.profit), "the unlearned craft should have a recipe price and payback")
    local shownTexts = visibleTexts()
    check(shownTexts:find("Unlearned", 1, true), "the list should show Unlearned in Known by (rows " .. #dp.rows .. ", drawn " .. tostring(rowWhere(function(d) return d.unlearned end) ~= nil) .. "): " .. shownTexts:sub(1, 900))
    check(shownTexts:find("RECIPE", 1, true) and shownTexts:find("PAYS", 1, true), "the list should head Recipe and Pays back")
    for _, r in ipairs(dp:PlanCrafts()) do check(not r.unlearned, "Plan must not weigh an unlearned craft") end
    click(rowWhere(function(d) return d.unlearned end), "unlearned craft row"); tickSeconds(0.2)
    local t = visibleTexts()
    check(dp.craftDetail.frame:IsShown() and t:find("Unlearned recipe:", 1, true) and t:find("Recipe costs ", 1, true)
      and t:find("Pays back: ", 1, true), "the unlearned craft's detail should say the recipe price and payback: " .. t)
    check(t:find("Sale options:", 1, true) and t:find("vendor", 1, true), "the detail should compare the AH with the vendor")
    checkNoErrors("unlearned craft detail")
    do -- FAL-500: Guide me in the unlearned craft's detail, only while Polestar can guide
      check(not visibleButton("Guide me (Polestar)"), "no Polestar: the detail has no Guide me button")
      dp:CloseCraft()
      local rec = un.learn.recipeItem
      check(type(rec) == "number", "the unlearned craft names its recipe item")
      local calls = polestarStub(function(kind, id) return { id = "lookup/recipe/" .. id } end)
      click(rowWhere(function(d) return d.unlearned end), "unlearned craft row (Polestar)"); tickSeconds(0.2)
      local gb = visibleButton("Guide me (Polestar)")
      check(gb, "Polestar loaded: the unlearned craft's detail has a Guide me button")
      local n = #PG.chat
      if gb then click(gb, "Guide me (craft detail)") end
      check(calls.build and calls.build[1] == "recipe" and calls.build[2] == rec, "Guide me builds the guide of the recipe item")
      check(calls.reg and calls.reg.id == "lookup/recipe/" .. rec and calls.set == "lookup/recipe/" .. rec, "the guide is registered and set")
      check(chatFrom(n) == "", "a guide that built says nothing in chat")
      dp:CloseCraft()
      polestarStub(function() return nil, "nosource" end)
      click(rowWhere(function(d) return d.unlearned end), "unlearned craft row (no source)"); tickSeconds(0.2)
      n = #PG.chat
      click(visibleButton("Guide me (Polestar)"), "Guide me (no source)")
      check(chatFrom(n):find("Polestar knows no source for this recipe", 1, true), "a failed guide says why in chat")
      dp:CloseCraft()
      Polestar = nil
      click(rowWhere(function(d) return d.unlearned end), "unlearned craft row (Polestar gone)"); tickSeconds(0.2)
      check(not visibleButton("Guide me (Polestar)"), "Polestar gone: the Guide me button is gone")
      checkNoErrors("craft detail guide me")
    end
    dp:CloseCraft()
    click(dp.knownButton, "Known recipes only (on)"); tickSeconds(0.4)
    check(not set.craftUnlearned, "the button should turn Known recipes only back on")
    for _, r in ipairs(dp.rows) do check(not r.unlearned, "Known recipes only on hides the unlearned craft again") end
    check(not rowWhere(function(d) return d.unlearned end), "no unlearned row is drawn when Known recipes only is on")
    click(rowWhere(function(d) return d.recipe ~= nil end), "known craft row"); tickSeconds(0.2)
    t = visibleTexts()
    check(t:find("Sale options:", 1, true) and not t:find("Unlearned recipe:", 1, true), "a known craft's detail has sale options and no recipe line")
    dp:CloseCraft()
    RS.Unlearned = realUnlearned
    dp.clist.sortKey, dp.clist.sortAsc = "profit", false
    A.Data.Changed(); dp:Refresh(); tickSeconds(0.2); checkNoErrors("crafts known filter end")
  end
  -- Min profit hides recipes under it; off brings every row back
  do
    local before, st, below = #dp.rows, A.DB.Get().settings, 0
    for _, r in ipairs(dp.rows) do if r.profit < 100 then below = below + 1 end end
    check(dp.minProfitButton:IsShown(), "Min profit button not shown in Crafts mode")
    st.craftMinProfit = 100; dp:Refresh(); checkNoErrors("crafts min profit")
    check(#dp.rows == before - below, "Min profit 1s should hide exactly the recipes under 1s")
    check(dp.minProfitButton:GetText():find("Min profit", 1, true), "Min profit button label")
    -- every recipe under Min profit: the empty list counts the ones that make money and names the floor (FAL-397)
    st.dealMinProfit = 10000000; dp:Refresh()
    local emptyText = dp.clist.empty:GetText() or ""
    check(#dp.rows == 0 and emptyText:find(("%d recipes make money, none %s+ per craft"):format(before, A.Util.CoinsShort(10000000)), 1, true) ~= nil,
      "a Crafts list emptied by Min profit should say how many recipes make money under it: " .. emptyText)
    check(emptyText:find("\n" .. A.L["Current min profit: %s"]:format(A.Util.CoinsShort(10000000)), 1, true) ~= nil,
      "the emptied Crafts list should show the current min profit on a second line: " .. emptyText)
    st.dealMinProfit = nil; st.craftMinProfit = nil; dp:Refresh()
    check(#dp.rows == before, "Min profit off should bring every recipe back")
    -- a min profit per deal over the Crafts min wins: the list keeps only recipes at or over it, the label says so
    local top = 0
    for _, r in ipairs(dp.rows) do if r.profit > top then top = r.profit end end
    local atTop = 0
    for _, r in ipairs(dp.rows) do if r.profit >= top then atTop = atTop + 1 end end
    check(top > 100, "the dummy recipes have a craft over 1s profit")
    st.craftMinProfit = 100; st.dealMinProfit = top; dp:Refresh(); checkNoErrors("crafts deal min profit")
    check(#dp.rows == atTop, "Min profit over the Crafts min should keep only the recipes at or over it")
    check(dp.minProfitButton:GetText():find("(all deals)", 1, true), "Min profit button should name the deal minimum")
    st.craftMinProfit = nil; st.dealMinProfit = nil; dp:Refresh()
    check(#dp.rows == before and not dp.minProfitButton:GetText():find("(all deals)", 1, true), "both minimums off bring every recipe back")
  end
  -- fal-price-source-line: a Crafts row tooltip names only the sources other than Auctionator's data (its price, the
  -- market value, the realistic price): none on an all-Auctionator recipe, "your cost" for a material priced at it
  do
    local assumed = { auctionator = true, market = true, realistic = true }
    local arow = rowWhere(function(d)
      if not (d.recipe and d.sources and #d.sources > 0) then return false end
      for _, s in ipairs(d.sources) do if not assumed[s] then return false end end
      return true
    end)
    check(arow, "the dummy recipes have a craft priced from Auctionator alone")
    if arow then
      arow:GetScript("OnEnter")(arow); local tip = tipText(); GameTooltip:Hide()
      -- the trust lines may say "Prices from today."; the Prices from line names sources
      check(tip:find("per craft", 1, true) and not tip:gsub("Prices from today", ""):find("Prices from", 1, true),
        "an all-Auctionator craft's tooltip should have no Prices from line: " .. tip)
      local rec, H, Mk, Cost = arow._pgData.recipe, A.History, A.Market, A.Cost
      local mat, realHome, realFair, realBasis = rec.r[1][1], H.HomePrice, Mk.FairPrice, Cost.Basis
      H.HomePrice = function(id, ...) if id == mat then return nil end return realHome(id, ...) end
      Mk.FairPrice = function(id, ...) if id == mat then return nil end return realFair(id, ...) end
      Cost.Basis = function(db, q, ...) if q and q.itemID == mat then return 1, "purchases" end return realBasis(db, q, ...) end
      A.Data.Changed(); click(visibleButton("Crafts"), "Crafts mode (a material at your cost)"); tickSeconds(0.4)
      local crow2 = rowWhere(function(d) return d.recipe == rec end)
      check(crow2, "the craft with a material at your cost should still be a row")
      if crow2 then
        crow2:GetScript("OnEnter")(crow2); tip = tipText(); GameTooltip:Hide()
        check(tip:find("\nPrices from your cost", 1, true) and not tip:find("Auctionator", 1, true) and not tip:find("realistic", 1, true),
          "a craft with a material at your cost should list only that source: " .. tip)
      end
      H.HomePrice, Mk.FairPrice, Cost.Basis = realHome, realFair, realBasis
      A.Data.Changed(); click(visibleButton("Crafts"), "Crafts mode (prices back)"); tickSeconds(0.4)
    end
  end
  local crow = rowWhere(function(d) return d.recipe ~= nil end)
  if crow then
    -- a row opens its cost/profit detail over the list (AHL-89); Back returns, Item details peeks at the product
    click(crow, "crafts row"); tickSeconds(0.3); checkNoErrors("craft detail")
    local cd = dp.craftDetail
    check(dp.craftRecipe and cd.frame:IsShown() and not dp.clist.frame:IsShown(), "a crafts row click should open the detail over the list")
    check(view.page == "goldmaking", "a crafts row click should stay on the page")
    local t = visibleTexts()
    check(t:find("MATERIALS", 1, true) and t:find("EXPECTED", 1, true) and t:find("AH CUT", 1, true) and t:find("PROFIT", 1, true), "craft detail is missing a tile")
    check(t:find("MATERIAL", 1, true) and t:find("PRICE FROM", 1, true) and t:find("QTY", 1, true), "craft detail is missing the reagent table headers")
    local bd = cd.bd
    check(bd.profit and cd.row.profit == bd.profit and cd.tiles.profit.value:GetText() == A.UI.Skin.Signed(bd.profit), "craft detail profit is not the list row profit")
    -- AHL-166 / FAL-344: the sale tile is the list row's Expected (after the AH cut, times the chance to sell within a
    -- day, less the deposit when it does not), and the note gives the chance
    check(bd.expected and cd.row.sell == bd.expected and cd.tiles.sell.value:GetText() == A.Util.CoinsShort(cd.row.sell), "craft detail Expected is not the list row's")
    check(t:find("sell chance in a day", 1, true), "craft detail should give the chance to sell within a day")
    check(t:find("PRICE", 1, true) and cd.tiles.price.value:GetText() == A.Util.CoinsShort(math.floor(bd.gross)), "craft detail is missing the Price tile (before the cut)")
    click(visibleButton("< Crafts"), "craft detail back"); tickSeconds(0.2)
    check(dp.clist.frame:IsShown() and not cd.frame:IsShown() and not dp.craftRecipe, "Back should return to the crafts list")
    do -- FAL-257: opening and closing a craft re-renders without pricing every recipe again
      local realTime, t0 = time, time() -- the clock is pinned: a 10 s bucket must not roll in the middle
      time = function() return t0 end
      dp:Refresh()
      local realItems, items, deps = A.Query.Items, 0, 0
      local realDeps = A.Verdict.LearnedDeposits
      A.Query.Items = function(...) items = items + 1; return realItems(...) end
      A.Verdict.LearnedDeposits = function(...) deps = deps + 1; return realDeps(...) end
      local row = dp.rows[1]
      dp:OpenCraft(row); dp:CloseCraft(); dp:OpenCraft(row); dp:CloseCraft()
      check(items == 0, "opening and closing a craft priced every recipe again (" .. items .. " Items calls)")
      check(deps <= 1, "opening a craft walked every posting each time (" .. deps .. " LearnedDeposits calls)")
      A.Inventory.rev = A.Inventory.rev + 1; dp:Refresh() -- the bags changed, the data did not: the Make counts are fresh
      check(items == 1, "an inventory change should recompute the crafts rows once (" .. items .. ")")
      A.Data.Changed(); dp:Refresh()
      check(items == 2, "a data change should recompute the crafts rows once (" .. items .. ")")
      time = realTime
      A.Query.Items, A.Verdict.LearnedDeposits = realItems, realDeps
      tickSeconds(0.3)
    end
    click(rowWhere(function(d) return d.recipe ~= nil end), "crafts row again"); tickSeconds(0.2)
    do
      local row = dp.craftDetail.row
      click(visibleButton("Item details"), "craft detail Item details"); tickSeconds(0.2)
      check(view.page == "goldmaking" and win.peek and win.peek.frame:IsVisible() and win.peek:Key() == tostring(row.itemID),
        "craft detail Item details should peek at the product and keep the page")
      win.peek:Close()
    end
    goTo("Crafts", "goldmaking")
    check(dp.craftRecipe == nil or dp.craftDetail.frame:IsShown(), "craft detail state after leaving")
  end
  do -- Targets (AHL-177): Targets (n) opens the keep table over the list; the set picker and its popups; Keep on a craft
    dp:CloseCraft(); tickSeconds(0.1)
    local T, db = A.Targets, A.DB.Get()
    local tb, tp = dp.targetsButton, dp.targets
    local free -- a Sniper item with no target: a "sniper cap" row
    for _, r in ipairs(dp.rows) do if not T.Items(db)[r.itemID] then free = r.itemID end end
    check(free, "the Targets test needs a craft product with no target")
    db.sniper[#db.sniper + 1] = { itemID = free, mode = "pct", pct = 0.7 }; A.Data.Changed(); dp:Refresh()
    local want = "Targets (" .. #T.Compute(db, time()).rows .. ")"
    check(visible(tb) and tb:GetText() == want, "the Crafts bar should show " .. want .. ", got " .. tostring(tb and tb:GetText()))
    click(tb, "Targets (n)"); tickSeconds(0.2); checkNoErrors("targets open")
    check(dp.targetsOpen and tp.frame:IsShown() and not dp.clist.frame:IsShown(), "Targets should open over the crafts list")
    local t = visibleTexts()
    check(t:find("TARGET", 1, true) and t:find("HAVE", 1, true) and t:find("SHORT", 1, true) and t:find("SOURCE", 1, true), "the Targets table is missing a column")
    check(t:find('"(FAL) Targets"', 1, true), "the Targets note should name the one shopping list")
    local kinds = {}
    for _, r in ipairs(tp.list.rows or {}) do kinds[r.kind] = true end
    check(kinds.craft and kinds.set and kinds.cap, "Targets should list craft, set and sniper cap rows")
    check(tp.picker:GetText() == "Set: All targets", "the picker should start on All targets, got " .. tostring(tp.picker:GetText()))
    local live, ended
    for _, s in ipairs(T.Sets(db, time())) do if s.ended then ended = s else live = s end end
    local entries = openMenu(tp.picker, "Targets set picker")
    check(menuEntry(entries, "All targets") and menuEntry(entries, "New set..."), "the picker lacks All targets or New set...")
    check(live and menuEntry(entries, live.label), "the picker lacks the playground's raid set")
    check(ended and menuEntry(entries, ended.label .. " (ended)"), "the picker should mark the migrated raid set ended")
    click(menuEntry(entries, live.label), "pick the raid set"); tickSeconds(0.2); checkNoErrors("targets pick set")
    check(tp.set == live.id and tp.picker:GetText() == "Set: " .. live.name .. " " .. T.DayLabel(live.day), "picking a set should label the picker, got " .. tostring(tp.picker:GetText()))
    local only = #tp.list.rows > 0
    for _, r in ipairs(tp.list.rows) do only = only and r.kind == "set" end
    check(only, "a picked set shows its rows only")
    -- the popups: catch StaticPopup_Show and accept with typed text
    local shown, realShow = {}, StaticPopup_Show
    StaticPopup_Show = function(which, _, text2, data) shown[#shown + 1] = { which = which, text2 = text2, data = data } end
    local function accept(which, text)
      local s = shown[#shown]
      check(s and s.which == which, which .. " was not asked, got " .. tostring(s and s.which))
      if s then StaticPopupDialogs[which].OnAccept({ editBox = { GetText = function() return text end } }, s.data); tickSeconds(0.2) end
    end
    click(tp.add, "Targets Add...")
    accept("AHLEDGER_TARGET_ADD", "4500 7")
    local e = T.Items(db)[4500]
    check(e and e.keep == 7 and e.set == live.id, "Add should put the item into the picked set")
    click(rowWhere(function(d) return d.itemID == 4500 end), "Targets row")
    accept("AHLEDGER_TARGET_KEEP", "0")
    check(T.Items(db)[4500] == nil, "a keep of 0 should remove the target")
    -- a row of an ended set keeps its set: a new keep stays in it and 0 removes it (FAL-382)
    click(menuEntry(openMenu(tp.picker, "Targets picker (ended)"), ended.label .. " (ended)"), "pick the ended set"); tickSeconds(0.2)
    T.SetKeep(db, 4501, 3, { set = ended.id }); tp:Refresh()
    click(rowWhere(function(d) return d.itemID == 4501 end), "ended set row")
    accept("AHLEDGER_TARGET_KEEP", "5")
    e = T.Items(db)[4501]
    check(e and e.keep == 5 and e.set == ended.id, "a new keep on an ended set's row should keep it in that set, got set " .. tostring(e and e.set))
    click(rowWhere(function(d) return d.itemID == 4501 end), "ended set row again")
    accept("AHLEDGER_TARGET_KEEP", "0")
    check(T.Items(db)[4501] == nil, "a keep of 0 on an ended set's row should remove the target")
    click(menuEntry(openMenu(tp.picker, "Targets picker (new)"), "New set..."), "New set...")
    accept("AHLEDGER_TARGET_NEW_SET", "Patch night 2027-03-01")
    local newID = tp.set
    check(newID and T.Store(db).sets[newID] and T.Store(db).sets[newID].name == "Patch night", "a new set should be picked")
    click(menuEntry(openMenu(tp.picker, "Targets picker (delete)"), "Delete set..."), "Delete set...")
    accept("AHLEDGER_TARGET_DELETE_SET")
    check(not T.Store(db).sets[newID] and tp.set == nil, "Delete set should drop it and go back to All targets")
    -- FAL-286: the Bags page follows a Targets change at once. Bags is opened, a set is removed on Targets with a click,
    -- Bags is opened again: the list regrouped from the last pass (Scan is held off, so no bag read can explain it)
    do
      local SA, me = A.SellAdvisor, A.Util.Char()
      click(menuEntry(openMenu(tp.picker, "Targets picker (regroup new)"), "New set..."), "New set... (regroup)")
      accept("AHLEDGER_TARGET_NEW_SET", "Regroup night 2999-01-01")
      local rid = tp.set
      click(tp.add, "Targets Add... (regroup)")
      accept("AHLEDGER_TARGET_ADD", "2589 7")
      check(T.Items(db)[2589] and T.Items(db)[2589].set == rid, "the regroup set should hold the item's keep")
      local realScan, realRes, realInv = SA.Scan, SA.state.result, db.inv
      db.inv = { [me] = { bags = { [2589] = 5 }, bank = {}, mail = {} } }; A.Data.Changed()
      local list = SA.HoldBack(db, { { itemID = 2589, count = 5, verdict = { best = "ah", net = 100 } } }, time())
      local pass = SA.Group(list)
      pass.items, pass.skipped, pass.t, pass.ah = list, { count = 0 }, time(), "faction"
      SA.state.result, SA.Scan = pass, function() return true end
      check(pass.total == 0 and SA.KeepGroup(pass), "the seeded pass should hold all 5 back")
      do -- FAL-504: the held row's tooltip names the SkillUp route when that is what holds the units, Targets otherwise
        local held = list[1]
        A.UI.ShowBagsTooltip(win, "ANCHOR_RIGHT", held, "Sword", false)
        check(tipText():find("Held for Target x5", 1, true), "a Targets-held row's tooltip should say so: " .. tipText())
        GameTooltip:Hide()
        held.holdWhy = "SkillUp route: Tailoring to 150"
        A.UI.ShowBagsTooltip(win, "ANCHOR_RIGHT", held, "Sword", false)
        check(tipText():find("SkillUp route: Tailoring to 150 x5", 1, true) and not tipText():find("Held for Target", 1, true), "a route-held row's tooltip should name the route: " .. tipText())
        GameTooltip:Hide()
        held.holdWhy = nil
      end
      goTo("Bags", "bags")
      check(view.pages.bags.columns.note:GetText():find("kept", 1, true), "Bags should say units are kept before the change")
      goTo("Crafts", "goldmaking")
      if not dp.targetsOpen then click(tb, "Targets (n) again"); tickSeconds(0.2) end
      tp.set = rid; tp:Refresh(); tickSeconds(0.1)
      click(menuEntry(openMenu(tp.picker, "Targets picker (regroup delete)"), "Delete set..."), "Delete set... (regroup)")
      accept("AHLEDGER_TARGET_DELETE_SET")
      check(not T.Store(db).sets[rid] and T.Items(db)[2589] == nil, "removing the set should drop its keep row")
      check(SA.state.result.total == 500 and SA.KeepGroup(SA.state.result) == nil, "the result should regroup at once: all 5 sell, none held")
      goTo("Bags", "bags")
      check(not view.pages.bags.columns.note:GetText():find("kept", 1, true), "Bags should no longer say units are kept")
      checkNoErrors("targets regroup bags")
      SA.Scan, SA.state.result, db.inv = realScan, realRes, realInv
      goTo("Crafts", "goldmaking")
      if not dp.targetsOpen then click(tb, "Targets (n) after regroup"); tickSeconds(0.2) end
    end
    -- a sniper cap row: the box opens empty (not prefilled with the cap) and 0 creates no row
    click(rowWhere(function(d) return d.itemID == free end), "Targets sniper cap row")
    local capAsk = shown[#shown]
    check(capAsk and capAsk.data and capAsk.data.keep == nil, "a sniper cap row should open an empty keep box")
    check(capAsk and capAsk.text2 and capAsk.text2:find("default target", 1, true), "the cap row's question should say 0 leaves it on the default target")
    accept("AHLEDGER_TARGET_KEEP", "0")
    check(T.Items(db)[free] == nil, "0 on a sniper cap row should create no target")
    -- after the set's day: the cap row of an item in the ended set and Add in All targets make live targets
    local gone = {}
    for id, e in pairs(T.Items(db)) do if e.set == ended.id and #gone < 2 then gone[#gone + 1] = id end end
    check(#gone == 2, "the Targets test needs two items in the ended set")
    db.sniper[#db.sniper + 1] = { itemID = gone[1], mode = "pct", pct = 0.7 }; A.Data.Changed(); tp:Refresh(); tickSeconds(0.1)
    click(rowWhere(function(d) return d.itemID == gone[1] and d.kind == "cap" end), "Targets cap row of an ended set's item")
    accept("AHLEDGER_TARGET_KEEP", "5")
    check(T.Keep(db, gone[1], time()) == 5 and T.SniperKeep(db, gone[1], time()) == 5, "a keep on an ended set's cap row should count (Keep and the Sniper's 5)")
    click(tp.add, "Targets Add... (All targets)")
    accept("AHLEDGER_TARGET_ADD", gone[2] .. " 6")
    check(T.Keep(db, gone[2], time()) == 6 and T.Items(db)[gone[2]].set == nil, "Add in All targets on an ended set's item should make a live target")
    table.remove(db.sniper)
    StaticPopup_Show = realShow
    checkNoErrors("targets popups")
    click(tp.back, "Targets back"); tickSeconds(0.2)
    check(not dp.targetsOpen and not tp.frame:IsShown() and dp.clist.frame:IsShown(), "Back should return to the crafts list")
    -- the craft detail: Keep - [n] + sets the product's target, the line under it says what is short and where it goes
    click(rowWhere(function(d) return d.recipe ~= nil end), "crafts row (keep)"); tickSeconds(0.2)
    local cd = dp.craftDetail
    local id = cd.row.itemID
    local saved, k0 = T.Items(db)[id], cd:Keep()
    click(cd.plus, "Keep +"); tickSeconds(0.1)
    check(cd:Keep() == k0 + 1 and T.Items(db)[id] and T.Items(db)[id].keep == k0 + 1, "Keep + should raise the product's target")
    check(cd.field.edit:GetText() == tostring(k0 + 1), "the Keep box should show the new keep")
    local note = cd.keepNote:GetText() or ""
    check(note:find("Have ", 1, true) and (note:find("Short " .. (k0 + 1 - (T.Have(db, time())[id] or 0)) .. ": ", 1, true) or note:find("Stocked", 1, true)), "the keep line should say what is short: " .. note)
    click(cd.plus, "Keep +"); click(cd.minus, "Keep -"); tickSeconds(0.1)
    check(cd:Keep() == k0 + 1, "Keep - should lower the target")
    cd.field.edit:SetText("0"); PG.fire(cd.field.edit, "OnEnterPressed"); tickSeconds(0.1)
    check(cd:Keep() == 0 and not (T.Items(db)[id] and T.Items(db)[id].keep), "a typed 0 should remove the target")
    check((cd.keepNote:GetText() or ""):find("No target", 1, true), "with no target the line should say so")
    -- the product sits in an ended set: Keep shows no target, and a new keep makes it a craft target again
    T.SetKeep(db, id, 9, { set = ended.id }); cd:ShowKeep()
    check(cd:Keep() == 0, "a keep in an ended set should not show as the craft's target")
    cd.field.edit:SetText("0"); PG.fire(cd.field.edit, "OnEnterPressed"); tickSeconds(0.1)
    check(T.Items(db)[id] and T.Items(db)[id].keep == 9 and T.Items(db)[id].set == ended.id, "0 should leave the ended set's row alone")
    click(cd.plus, "Keep + (ended set)"); tickSeconds(0.1)
    local moved = T.Items(db)[id]
    check(moved and moved.keep == 1 and moved.set == nil, "Keep + on an ended set's item should make it a craft target of 1, got "
      .. tostring(moved and moved.keep) .. " in " .. tostring(moved and moved.set))
    -- the product in a live set: stepping 1, 0, 1 puts it back in that set
    T.SetKeep(db, id, 1, { set = live.id }); dp:CloseCraft()
    click(rowWhere(function(d) return d.recipe ~= nil and d.itemID == id end), "crafts row (live set)"); tickSeconds(0.2)
    click(cd.minus, "Keep - (live set)"); click(cd.plus, "Keep + (live set)"); tickSeconds(0.1)
    check(T.Items(db)[id] and T.Items(db)[id].keep == 1 and T.Items(db)[id].set == live.id, "Keep 1, 0, 1 should leave the item in its live set")
    T.Items(db)[id] = saved
    table.remove(db.sniper)
    dp:CloseCraft(); A.Data.Changed(); tickSeconds(0.2); checkNoErrors("targets end")
  end
  local createBtn = visibleButton("Create Auctionator list")
  if createBtn and createBtn:IsEnabled() then
    click(createBtn, "Create crafts list")
    tickSeconds(0.3); checkNoErrors("crafts list")
    check(PG.data.shoppingLists["(FAL) Crafts"] and #PG.data.shoppingLists["(FAL) Crafts"] > 0, "crafts shopping list not created")
  end
  check(dp:Export() and dp:Export():find("Materials", 1, true), "crafts export empty")
  click(visibleButton("Sniper"), "Sniper mode (after crafts)")
  check(A.DB.Get().settings.goldTab == "sniper" and dp.snipe:IsShown() and not dp.clist.frame:IsShown(), "the Sniper should come back")
  check(visible(dp.targetsButton) and dp.targetsButton:GetText():find("^Targets %(%d+%)$"), "the Sniper bar should show Targets (n)")
  click(dp.targetsButton, "Sniper Targets (n)"); tickSeconds(0.2)
  check(dp.targets.frame:IsShown() and not dp.snipe:IsShown(), "Targets should open over the Sniper")
  click(dp.targetsButton, "Sniper Targets (n) again"); tickSeconds(0.2)
  check(not dp.targets.frame:IsShown() and dp.snipe:IsShown(), "the Targets button again should close the table")
  check(not dp.minProfitButton:IsShown(), "Min profit button should hide outside Crafts")
end

-- Craft detail (AHL-89) at text 15 (+3) in 820x470, Stone and Terminal: no overlaps or overflow, also with a missing
-- price (the notice) and with eight reagents
do
  local Sk = A.UI.Skin
  local w0, h0 = win:GetSize()
  local function rect(f) local l, b, w, h = f:GetRect(); return l and { l, b, l + w, b + h } end
  local function overlaps(a, b) return a[1] < b[3] - 1 and b[1] < a[3] - 1 and a[2] < b[4] - 1 and b[2] < a[4] - 1 end
  local function inside(a, b, tol) return a[1] >= b[1] - tol and a[3] <= b[3] + tol and a[2] >= b[2] - tol and a[4] <= b[4] + tol end
  goTo("Goblinomics", "goldmaking")
  dp:SetMode("crafts"); tickSeconds(0.3)
  dp:CloseCraft()
  local row = dp.rows[1]
  check(row, "crafts detail test needs a crafts row")
  local cd = dp.craftDetail
  local function priced(id) return 100 * (id % 7 + 1), "auctionator" end
  local bigRecipe = { o = row.recipe.o, q = 2, p = "Alchemy", r = {} }
  for i = 1, 8 do bigRecipe.r[i] = { 1000 + i, i } end
  local cases = {
    { "priced", row, dp:CraftBreakdown(row) },
    { "missing price", row, A.Crafting.Breakdown(row.recipe, function(id) if id ~= row.recipe.r[1][1] then return priced(id) end end, 0.05, priced, { heldOf = function() return 0 end }) },
    { "eight reagents", { itemName = "Long Potion of Great Speed and Other Things", itemID = row.itemID, recipe = bigRecipe, canCraft = 3, recipeID = -1 },
      A.Crafting.Breakdown(bigRecipe, priced, 0.15, priced, { heldOf = function(id) return id % 3 end, depositOf = function() return 125 end }) },
    { "unlearned eight reagents", { itemName = "Long Potion of Great Speed and Other Things", itemID = row.itemID, recipe = bigRecipe, canCraft = 0, recipeID = -2,
        unlearned = true, recipePrice = 123456, payback = 12, learn = { row = A.RecipeSources.Get(A.DB.Get(), 2598), can = { "Alpha-Realm", "Beta-Realm" }, ah = 120000 } },
      A.Crafting.Breakdown(bigRecipe, priced, 0.15, priced, { heldOf = function(id) return id % 3 end, depositOf = function() return 125 end }) },
    { "sub-crafts", { itemName = "Long Potion of Great Speed and Other Things", itemID = row.itemID, recipe = bigRecipe, canCraft = 3, recipeID = -4 },
      A.Crafting.Breakdown(bigRecipe, priced, 0.15, priced, { heldOf = function(id) return id % 3 end,
        parts = function() return { materials = { { itemID = 1, count = 1 } }, subs = { { recipeID = 5, itemID = 1002, crafts = 2, made = 4 }, { recipeID = 6, itemID = 1003, crafts = 1, made = 1 } } } end }) },
    { "unlearned", { itemName = "Potion", itemID = row.itemID, recipe = row.recipe, canCraft = 0, recipeID = -3,
        unlearned = true, recipePrice = 5000, payback = 1, learn = { row = A.RecipeSources.Get(A.DB.Get(), 2598) } }, dp:CraftBreakdown(row) },
  }
  check(cases[2][3].profit == nil and cases[2][3].reason, "the missing-price breakdown should have no profit")
  Sk.ApplyTextSize(3)
  for _, skin in ipairs({ "stone", "terminal" }) do
    Sk.SetTheme(skin)
    win:SetSize(820, 470); tickSeconds(0.3)
    dp:SetMode("crafts"); tickSeconds(0.2)
    for _, c in ipairs(cases) do
      cd:Show(c[2], c[3]); tickSeconds(0.2)
      local where = skin .. " " .. c[1]
      checkNoErrors("craft detail " .. where)
      local page, shown = rect(cd.frame), {}
      local frames = { cd.back, cd.market, cd.title, cd.note, cd.warn, cd.sale, cd.sub, cd.learn, cd.head, cd.keepLabel, cd.minus, cd.field, cd.plus, cd.keepNote }
      for _, t in pairs(cd.tiles) do frames[#frames + 1] = t end
      local lines = c[3].sub and c[3].sub.materials or c[3].reagents -- the table shows the raw materials when the cost goes through sub-crafts
      for i = 1, #lines do frames[#frames + 1] = cd.rows[i] end
      check(not visible(cd.rows[#lines + 1]), "craft detail " .. where .. ": the table has no line past the " .. #lines .. " it shows")
      for _, f in ipairs(frames) do
        if visible(f) then
          local r = rect(f)
          check(r and inside(r, page, 1), "craft detail " .. where .. ": " .. tostring(textOf(f) or "a box") .. " leaves the panel: " .. (r and table.concat(r, ",") or "?") .. " in " .. table.concat(page, ","))
          shown[#shown + 1] = { f = f, r = r }
        end
      end
      for i = 1, #shown do
        for j = i + 1, #shown do
          local a, b = shown[i], shown[j]
          check(not (a.r and b.r and overlaps(a.r, b.r)), "craft detail " .. where .. ": " .. tostring(textOf(a.f) or "a box") .. " overlaps " .. tostring(textOf(b.f) or "a box"))
        end
      end
      -- each tile's label sits above its value (AHL-111: coin icons made the value taller than its font)
      for key, tile in pairs(cd.tiles) do
        local l, v = rect(tile.label), rect(tile.value)
        check(l and v and l[2] >= v[4] - 1 and inside(l, rect(tile), 1) and inside(v, rect(tile), 1), "craft detail " .. where .. ": the " .. key .. " tile's label overlaps its value or leaves the tile")
      end
      local t = visibleTexts()
      check(not not t:find("Crafting the parts: ", 1, true) == (c[3].sub ~= nil), "craft detail " .. where .. ": the sub-craft line shows exactly when the breakdown has one")
      if c[3].sub then check(t:find("(2 crafts)", 1, true) and t:find("instead of", 1, true), "craft detail " .. where .. ": the sub-craft line names the parts and both costs") end
      if c[3].profit then check(not t:find("Profit unknown", 1, true), "craft detail " .. where .. ": no notice expected")
      else check(t:find("Profit unknown: no price for 1 material", 1, true), "craft detail " .. where .. ": the missing-price notice is not shown") end
    end
    cd:Hide()
  end
  Sk.ApplyTextSize(0); Sk.SetTheme("stone"); win:SetSize(w0, h0); tickSeconds(0.3)
  dp:CloseCraft(); checkNoErrors("craft detail end")
end

-- Vendor mode with its Craft section (AHL-67) at text 15 (+3) in 820x470, Stone and Terminal: the section chips,
-- the list and the page's buttons stay inside the page and never overlap, in both sections
do
  local Sk = A.UI.Skin
  local w0, h0 = win:GetSize()
  local function rect(f) local l, b, w, h = f:GetRect(); return l and { l, b, l + w, b + h } end
  local function overlaps(a, b) return a[1] < b[3] - 1 and b[1] < a[3] - 1 and a[2] < b[4] - 1 and b[2] < a[4] - 1 end
  local function inside(a, b, tol) return a[1] >= b[1] - tol and a[3] <= b[3] + tol and a[2] >= b[2] - tol and a[4] <= b[4] + tol end
  goTo("Goblinomics", "goldmaking")
  local realInfo = C_Item.GetItemInfo
  C_Item.GetItemInfo = function(id, ...)
    local n, l, q, il, e1, e2, e3, e4, e5, e6, _, cls = realInfo(id, ...)
    if not n then return nil end
    return n, l, q, il, e1, e2, e3, e4, e5, e6, 1000000000, cls
  end
  A.VendorDeals.ResetCache(); A.Data.Changed()
  local vd = dp.vd
  Sk.ApplyTextSize(3)
  for _, skin in ipairs({ "stone", "terminal" }) do
    Sk.SetTheme(skin)
    win:SetSize(820, 470); tickSeconds(0.3)
    for _, section in ipairs({ "deals", "craft" }) do
      dp:SetMode("vendor"); vd:SetSection(section); tickSeconds(0.4); tickWalks()
      local where = skin .. " " .. section
      checkNoErrors("vendor large text " .. where)
      local list = section == "craft" and vd.craftList or vd.list
      local frames = { vd.chips.deals, vd.chips.craft, list.frame, dp.createButton }
      local page, shown = rect(dp.frame), {}
      check((section == "craft" and #vd.craftRows or #vd.rows) >= 1, "vendor " .. where .. ": no rows to lay out")
      check(list.frame:IsShown() and not (section == "craft" and vd.list.frame:IsShown()) and not (section == "deals" and vd.craftList.frame:IsShown()), "vendor " .. where .. ": the wrong list shows")
      for _, f in ipairs(frames) do
        if visible(f) then
          local r = rect(f)
          check(r and inside(r, page, 1), "vendor " .. where .. ": " .. tostring(textOf(f) or "a box") .. " leaves the page")
          shown[#shown + 1] = { f = f, r = r }
        end
      end
      for i = 1, #shown do
        for j = i + 1, #shown do
          local a, b = shown[i], shown[j]
          check(not (a.r and b.r and overlaps(a.r, b.r)), "vendor " .. where .. ": " .. tostring(textOf(a.f) or "a box") .. " overlaps " .. tostring(textOf(b.f) or "a box"))
        end
      end
    end
  end
  vd:SetSection("deals")
  C_Item.GetItemInfo = realInfo
  A.VendorDeals.ResetCache(); A.Data.Changed()
  Sk.ApplyTextSize(0); Sk.SetTheme("stone"); win:SetSize(w0, h0); tickSeconds(0.3)
  dp:SetMode("snipe"); checkNoErrors("vendor large text end")
end

-- The goblin ring is lit only while Goblinomics is on: in the medallion our green ring (UI.GOBLIN_RING) centred over
-- the frame's ring art and covering it, elsewhere a visible ring segment in goblin green. The frame's own art is never
-- tinted, on or off: its ring piece (NineSlice TopLeftCorner) also holds the top and left border (AHL-190).
local function ringLit(sw)
  local green = A.UI.Skin.C.ring
  if sw.portrait then
    local ns = sw:GetParent().NineSlice
    local art = ns and ns.TopLeftCorner
    if art then
      local r, g, b, a = art:GetVertexColor()
      check(r == 1 and g == 1 and b == 1 and (a or 1) == 1 and not art:IsDesaturated(), "goblin ring: the frame's ring art is tinted")
    end
    local rt = sw.ringTex
    local cx, cy = sw:GetCenter()
    local rx, ry = rt:GetCenter()
    check(math.abs(cx - rx) < 0.6 and math.abs(cy - ry) < 0.6 and rt:GetWidth() >= sw:GetWidth() and rt:GetWidth() < 1.1 * sw:GetWidth(),
      "goblin ring: the green ring is not centred over the frame's ring art at its size")
    return rt:IsShown() and rt:GetTexture() == A.UI.GOBLIN_RING
  end
  for _, r in ipairs(sw._regions) do
    local c = r._color
    if r:GetObjectType() == "Line" and r:IsShown() and c and c[1] == green[1] and c[2] == green[2] and c[3] == green[3] then return true end
  end
  return false
end

-- Title bar: [logo = goblin switch] ...title... [cog] [close]. The goblin is the logo (the portrait medallion, or the
-- flat chrome's corner medallion; no second one beside it), the title text lies between it and the cog, the cog is
-- left of close, the first nav tab clears the medallion. Portrait skins: the portrait texture stays drawn and opaque
-- under the goblin, filling the hole of the frame's own ring (the medallion's border; no ring of ours while off).
-- Flat chrome: an opaque disc under the goblin with the window's top-left corner point inside its ring.
local function titleBarChecks(win, where)
  local close = (win.flatChrome and win.flatChrome.close:IsShown() and win.flatChrome.close) or win.CloseButton
  local g, sw = win.gear, win.gob
  local swL, swR, gL = sw:GetLeft(), sw:GetLeft() + sw:GetWidth(), g:GetLeft()
  check(sw:GetParent() == win and sw:IsShown() and sw.tex:GetTexture() == A.UI.GOBLIN and not sw.tex:IsDesaturated(), "title bar " .. where .. ": the logo is not the goblin in colour")
  check(not (win.flatChrome and win.flatChrome.logo), "title bar " .. where .. ": a second logo beside the goblin")
  local pc = win.PortraitContainer
  if pc and pc:IsShown() then
    local pt = pc.portrait
    local gt = sw.tex
    check(pt:IsShown() and pt:GetAlpha() == 1 and pt:GetTexture() and pt:GetWidth() >= gt:GetWidth(), "title bar " .. where .. ": the medallion's hole is not filled under the goblin (the window corner shows)")
    check(gt:GetParent() == pc and gt:IsShown(), "title bar " .. where .. ": the goblin is not a texture of the PortraitContainer")
    local gl, gb, gw, gh = gt:GetRect()
    local pl, pb, pw, ph = pt:GetRect()
    check(gl and pl and math.abs((gl + gw / 2) - (pl + pw / 2)) < 0.6 and math.abs((gb + gh / 2) - (pb + ph / 2)) < 0.6, "title bar " .. where .. ": the goblin is not centred on the portrait")
    check(gw >= 0.85 * pw, string.format("title bar %s: the goblin (%.0f) is under 85%% of the portrait (%.0f)", where, gw, pw))
    check(sw:GetWidth() == pw and sw:GetFrameLevel() > (win.NineSlice and win.NineSlice:GetFrameLevel() or 0), "title bar " .. where .. ": the click target does not cover the portrait above the frame")
    local metal = 0
    for _, r in ipairs(sw._regions) do
      if r:GetObjectType() == "Line" and r:IsShown() and not r._add then metal = metal + 1 end
    end
    check(metal == 0, "title bar " .. where .. ": a ring of ours is drawn over the frame's own border (" .. metal .. " lines)")
    local tab = A.Mode.Pro() and win.view.tradeTabs.plan or win.view.tabs.ledger
    check(tab:GetLeft() >= pl + pw, "title bar " .. where .. ": the first nav tab reaches into the portrait")
  elseif win.flatChrome and win.flatChrome.bar:IsShown() then
    local w = sw:GetWidth()
    local cx, cy = swL + w / 2, sw:GetTop() - w / 2
    local corner = math.sqrt((win:GetLeft() - cx) ^ 2 + (win:GetTop() - cy) ^ 2)
    check(corner <= w / 2 - 4, string.format("title bar %s: the window's corner point (%.1f from the centre) is not well inside the medallion's disc (r %.1f)", where, corner, w / 2))
    check(sw.disc and sw.disc:IsShown() and sw.disc:GetTexture() and sw.disc:GetWidth() == w and sw.disc:GetAlpha() == 1 and sw.disc._vc and sw.disc._vc[4] == 1, "title bar " .. where .. ": the corner medallion has no opaque disc")
    check(sw:GetFrameLevel() > win:GetFrameLevel() and sw:GetTop() > win:GetTop() and swL < win:GetLeft(), "title bar " .. where .. ": the corner medallion does not overhang the window's top and left above its edge")
    local tab = A.Mode.Pro() and win.view.tradeTabs.plan or win.view.tabs.ledger
    check(tab:GetLeft() >= swR, string.format("title bar %s: the first nav tab (%.0f) starts inside the medallion (right edge %.0f)", where, tab:GetLeft(), swR))
    check(win.flatTitle:GetLeft() >= swR, "title bar " .. where .. ": the title starts inside the medallion")
  else
    check(sw.tex:GetParent() == sw, "title bar " .. where .. ": the plain goblin is not on its button")
  end
  check(swL <= win:GetLeft() + 12 and swR > win:GetLeft() + 16, string.format("title bar %s: the goblin logo (%.0f..%.0f) is not at the left edge", where, swL, swR))
  check(g:GetParent() == win and g:IsShown() and gL + g:GetWidth() <= close:GetLeft() + 1 and gL >= swR, "title bar " .. where .. ": the cog is not left of close and right of the logo")
  local ts = win.titleFS
  local tw = ts:GetText() ~= "" and ts:GetStringWidth() or 0
  local host = win.plaque and win.plaque:IsShown() and win or win.TitleContainer or win
  local tl = win.titleFlat and ts:GetLeft() or (host:GetLeft() + host:GetWidth() / 2 - tw / 2)
  check(tw == 0 or (tl >= swR - 1 and tl + tw <= gL + 1), string.format("title bar %s: the title (%.0f..%.0f) is not between the logo (%.0f) and the cog (%.0f)", where, tl, tl + tw, swR, gL))
  -- AHL-173: the Goblinomics pill sits beside the title, never over the plaque, the title, the logo or the cog
  local pill = win.modePill
  if A.Mode.Pro() and tw > 0 then
    check(pill and pill:IsShown(), "title bar " .. where .. ": no Goblinomics pill")
    if pill and pill:IsShown() then
      local pl, pb, pw2, ph = pill:GetRect()
      local right = win.gold and win.gold:IsShown() and win.gold:GetLeft() or gL
      local pr = pl + pw2
      local wl, wb, ww, wh = win:GetRect()
      check(pl >= swR - 0.5 and pr <= right + 0.5, "title bar " .. where .. ": the pill overlaps the logo or right controls")
      check(pl >= wl - 0.5 and pr <= wl + ww + 0.5 and pb >= wb - 0.5 and pb + ph <= wb + wh + 0.5,
        "title bar " .. where .. ": the pill leaves the window")
      local tr = win.plaque and win.plaque:IsShown() and win.plaque:GetRight() or (tl + tw)
      check(pl >= tr - 0.5, string.format("title bar %s: the pill (left %.1f) overlaps the %s (right %.1f)", where, pl, win.plaque and win.plaque:IsShown() and "plaque" or "title", tr))
    end
  end
end

-- Crafts > Can learn (AHL-220): recipes your characters can learn, opened by the Crafts bar's Can learn button; holds
-- at the minimum window size and the largest text in every skin; a row opens Market; the module switch drops it
do
  local db, M, Sk = A.DB.Get(), A.Modules, A.UI.Skin
  local char = A.Util.Char()
  db.profSkill[char] = db.profSkill[char] or {}
  db.profSkill[char].Tailoring = { cur = 300, max = 300, t = time() }
  A.RecipeSources.RecordStanding(db, char, 576, 5) -- Friendly with Timbermaw Hold (FAL-445)
  goTo("Goblinomics", "goldmaking")
  dp:SetMode("crafts"); dp:CloseCraft(); tickSeconds(0.3)
  local lb, ll = dp.learnButton, dp.learn
  check(visible(lb), "the Crafts bar should show Can learn")
  click(lb, "Can learn"); tickSeconds(0.3); checkNoErrors("can learn open")
  check(dp.learnOpen and ll.frame:IsShown() and not dp.clist.frame:IsShown() and not dp.targets.frame:IsShown(), "Can learn should open over the crafts list")
  check(#ll.rows > 0, "Can learn has no rows for a Tailoring 300 character")
  local t = visibleTexts()
  check(t:find("RECIPE", 1, true) and t:find("SOURCE", 1, true) and t:find("PROFIT", 1, true), "Can learn headers not drawn")
  check(not visible(dp.minProfitButton) and not visible(dp.createButton), "Min profit and the crafts list button belong to the crafts list")
  local function rect(f) local l, b, w, h = f:GetRect(); return l and { l, b, l + w, b + h } end
  local function inside(a, b) return a[1] >= b[1] - 1 and a[3] <= b[3] + 1 and a[2] >= b[2] - 1 and a[4] <= b[4] + 1 end
  local function overlaps(a, b) return a[1] < b[3] - 1 and b[1] < a[3] - 1 and a[2] < b[4] - 1 and b[2] < a[4] - 1 end
  local w0, h0 = win:GetSize()
  local largest = 0
  for _, ts in ipairs(A.Settings.TEXT_SIZES) do largest = math.max(largest, ts.offset) end
  for _, skin in ipairs({ "stone", "blizzard", "terminal" }) do
    for _, text in ipairs({ 0, largest }) do
      Sk.SetTheme(skin); win:SetSize(840, 498); Sk.ApplyTextSize(text); tickSeconds(0.3)
      dp:Refresh(); tickSeconds(0.2)
      local where = skin .. " 840x498 text +" .. text
      checkNoErrors("can learn " .. where)
      local page, lr, br = rect(dp.frame), rect(ll.frame), rect(lb)
      check(lr and inside(lr, page), "can learn " .. where .. ": the list leaves the page")
      check(br and inside(br, page), "can learn " .. where .. ": the Can learn button leaves the page")
      for _, other in ipairs({ dp.targetsButton, dp.helpButton }) do
        if visible(other) then check(not overlaps(br, rect(other)), "can learn " .. where .. ": Can learn overlaps " .. tostring(textOf(other))) end
      end
      local row = rowWhere(function(d) return d.where ~= nil end)
      check(row ~= nil, "can learn " .. where .. ": no row drawn")
      local hw = 0
      for i, h in ipairs(ll.list.headers) do if h:IsShown() then hw = hw + (ll.list.w[i] or 0) end end
      check(hw <= lr[3] - lr[1] + 1, "can learn " .. where .. ": the columns are wider than the list")
      local nr, ar, pr = rect(ll.nowChip), rect(ll.allChip), rect(ll.profButton)
      check(nr and ar and pr and inside(nr, lr) and inside(ar, lr) and inside(pr, lr), "can learn " .. where .. ": a scope chip or the profession button leaves the list")
      check(ar and pr and not overlaps(ar, pr), "can learn " .. where .. ": All recipes overlaps the profession button")
      local hr = rect(ll.list.frame)
      check(hr and nr and hr[4] <= nr[2] + 1, "can learn " .. where .. ": the rows start over the scope chips")
    end
  end
  Sk.ApplyTextSize(0); Sk.SetTheme("stone"); win:SetSize(w0, h0); tickSeconds(0.3)
  dp:Refresh(); tickSeconds(0.2)
  -- All recipes (FAL-440): every recipe none of the characters knows, also of professions none of them has; the
  -- profession filter narrows both scopes
  local nNow = #ll.rows
  for _, r in ipairs(ll.all) do check(r.climb == nil and r.climbTo == nil, "Can learn now should not have computed any climb") end
  click(ll.allChip, "All recipes"); tickSeconds(0.2); checkNoErrors("can learn all recipes")
  check(A.UI.Settings().learnScope == "all" and #ll.rows > nNow, "All recipes should list more than Can learn now")
  local newProf
  for _, r in ipairs(ll.rows) do if r.status == "new" then newProf = r.prof; break end end
  check(newProf ~= nil, "All recipes should list a profession the Tailoring character does not have")
  check((textOf(ll.allChip) or ""):find("^All recipes %(%d+%)$") ~= nil, "the All recipes chip should count its rows")
  -- Trainer recipes (FAL-444) and recipes that need a standing (FAL-445) are in All recipes, not in Can learn now
  local srcCol, skillCol
  for i, c in ipairs(ll.list.columns) do if c.key == "source" then srcCol = i elseif c.key == "skill" then skillCol = i end end
  local function cellOf(row, i) return row.cells[i] and row.cells[i].fs end
  local function showRow(pred, what)
    ll.list:ScrollTo(pred); tickSeconds(0.1)
    local row = rowWhere(pred)
    check(row ~= nil, "All recipes should draw " .. what)
    return row
  end
  local function trainerPred(d) return d.trainer and d.skillEst and d.status == "new" end
  local function realTrainerPred(d) return d.trainer and not d.skillEst end
  local function repPred(d) return d.rep ~= nil and d.rep.faction == 576 and d.rep.need == 6 end
  local trainerRow, repRow = showRow(trainerPred, "a trainer recipe"), nil
  if trainerRow then
    local d = trainerRow._pgData
    check(textOf(cellOf(trainerRow, srcCol)) == "Trainer", "a trainer recipe's Source should read Trainer, not " .. tostring(textOf(cellOf(trainerRow, srcCol))))
    check(textOf(cellOf(trainerRow, skillCol)) == "~" .. d.skill, "a trainer recipe's skill is shown as an estimate")
    check(d.itemID ~= nil and d.price == nil, "a trainer recipe opens its product and has no price the client could give")
    local cx, cy = trainerRow:GetCenter()
    PG.mouseMove(cx, PG.SH - cy); tickSeconds(0.3)
    local tip = tipText()
    check(tip:find(d.prof .. " ~" .. d.skill, 1, true), "the trainer recipe's tooltip should show the skill as ~" .. d.skill .. ": " .. tip)
    check(visible(GameTooltip) and tip:find("Taught by a profession trainer", 1, true) and tip:find("estimate", 1, true),
      "the trainer recipe's tooltip should say who teaches it and that the skill is an estimate: " .. tip)
    PG.mouseMove(1, 1); tickSeconds(0.2)
  end
  local realRow = showRow(realTrainerPred, "a trainer recipe with a real skill")
  if realRow then
    local d = realRow._pgData
    check(textOf(cellOf(realRow, skillCol)) == tostring(d.skill), "a trainer recipe with a real skill shows it without a ~: " .. tostring(textOf(cellOf(realRow, skillCol))))
    local cx, cy = realRow:GetCenter()
    PG.mouseMove(cx, PG.SH - cy); tickSeconds(0.3)
    local tip = tipText()
    check(tip:find(d.prof .. " " .. d.skill .. ".", 1, true) and not tip:find("estimate", 1, true), "its tooltip gives the skill and no estimate note: " .. tip)
    PG.mouseMove(1, 1); tickSeconds(0.2)
  end
  repRow = showRow(repPred, "a recipe that needs standing with Timbermaw Hold")
  if repRow then
    local src = textOf(cellOf(repRow, srcCol)) or ""
    check(src:find("Honored", 1, true) ~= nil, "a reputation recipe's Source should name the standing it needs: " .. src)
    local cx, cy = repRow:GetCenter()
    PG.mouseMove(cx, PG.SH - cy); tickSeconds(0.3)
    local tip = tipText()
    check(tip:find("Needs Honored with Timbermaw Hold", 1, true), "the reputation recipe's tooltip should name the faction and the standing: " .. tip)
    check(tip:find("Your best:", 1, true) and tip:find("Friendly", 1, true), "and your best recorded standing: " .. tip)
    PG.mouseMove(1, 1); tickSeconds(0.2)
  end
  -- a character with the skill but a recorded standing short of the recipe's does not count as able to learn it (FAL-445)
  do
    local whoCol
    for i, c in ipairs(ll.list.columns) do if c.key == "who" then whoCol = i end end
    -- a profession other than Enchanting (the Disenchant deals read that skill) with a recipe that needs Honored
    local prof
    for _, r in ipairs(ll.all) do
      if r.rep and r.rep.faction == 576 and r.rep.need == 6 and r.prof ~= "Enchanting" and not db.profSkill[char][r.prof] then prof = r.prof; break end
    end
    check(prof ~= nil, "some profession has a recipe that needs Honored with Timbermaw Hold")
    local function repPred(d) return d.rep ~= nil and d.rep.faction == 576 and d.rep.need == 6 and d.prof == prof end
    db.profSkill[char][prof] = { cur = 300, max = 300, t = time() }
    dp:Refresh(); tickSeconds(0.3)
    local row = showRow(repPred, "the standing recipe with a character at the skill")
    if row then
      local d = row._pgData
      check(d.status == "standing", "a character short of the standing is not 'can learn': " .. tostring(d.status))
      local who = (textOf(cellOf(row, whoCol)) or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
      check(who:find(" is Friendly$") ~= nil, "the Who cell names the character and the standing it has: " .. who)
      local cx, cy = row:GetCenter()
      PG.mouseMove(cx, PG.SH - cy); tickSeconds(0.3)
      local tip = tipText()
      check(tip:find("has the skill, short of the standing.", 1, true), "the tooltip says the character has the skill but not the standing: " .. tip)
      PG.mouseMove(1, 1); tickSeconds(0.2)
    end
    A.UI.Settings().learnScope = nil; ll:Apply()
    for _, r in ipairs(ll.rows) do check(not repPred(r), "Can learn now should not list a recipe whose standing is short") end
    A.UI.Settings().learnScope = "all"; ll:Apply()
    A.RecipeSources.RecordStanding(db, char, 576, 6)
    dp:Refresh(); tickSeconds(0.3)
    row = showRow(repPred, "the standing recipe once the standing is enough")
    check(row and row._pgData.status == "can", "at Honored the recipe is 'can learn'")
    A.RecipeSources.RecordStanding(db, char, 576, 5)
    db.profSkill[char][prof] = nil
    dp:Refresh(); tickSeconds(0.3)
  end
  -- Skill climb (FAL-446): recipes above your best skill, or of a profession nobody has, show what the climb costs
  local climbCol
  local whoCol
  for i, c in ipairs(ll.list.columns) do if c.key == "climb" then climbCol = i elseif c.key == "who" then whoCol = i end end
  check(climbCol ~= nil and not ll.list.off[climbCol], "All recipes should show the Climb column")
  local realFair = A.Market.FairPrice
  A.Market.FairPrice = function() return 100 end
  local climbProf = newProf -- the profession nobody has; giveSkill gives this character its first 20 points
  local function giveSkill(on)
    db.profSkill[char][climbProf] = on and { cur = 20, max = 75, t = time() } or nil
    dp:Refresh(); tickSeconds(0.2)
  end
  local function climbSkillPred(d) return d.status == "skill" and d.prof == climbProf and d.climb ~= nil end
  local function climbNewPred(d) return d.status == "new" and d.climb ~= nil end
  local function checkClimbRow(pred, what)
    local row = showRow(pred, what .. " with its climb")
    if row then
      local d = row._pgData
      local cell = textOf(cellOf(row, climbCol)) or ""
      check(cell:find("%d") ~= nil and not cell:find("^[^%d]*%-[^%d]*$"), "the Climb cell should hold the climb's cost, not " .. cell)
      check(d.climbFrom == (d.status == "skill" and 20 or 1) and d.climbTo == d.skill, "the climb runs from your best skill (or 1) to the recipe's")
      local cx, cy = row:GetCenter()
      PG.mouseMove(cx, PG.SH - cy); tickSeconds(0.3)
      local tip = tipText()
      check(tip:find("Climb from " .. d.climbFrom .. " to " .. (d.skillEst and "~" or "") .. d.climbTo .. ":", 1, true), "the tooltip should give the climb: " .. tip)
      if d.price then check(tip:find("Recipe and climb:", 1, true), "and the recipe and the climb together: " .. tip) end
      if d.skillEst then check(tip:find("to ~" .. d.climbTo .. ":", 1, true), "a trainer recipe's climb target is marked as an estimate: " .. tip) end
      check(not tip:find("trainer fees", 1, true), "no trainer fees line without SkillUp: " .. tip)
      PG.mouseMove(1, 1); tickSeconds(0.2)
      d.climbFee = 4321 -- what SkillUp's fees would give the climb (FAL-502)
      PG.mouseMove(cx, PG.SH - cy); tickSeconds(0.3)
      check(tipText():find("The climb includes trainer fees: ", 1, true), "the tooltip should name the trainer fees in the climb: " .. tipText())
      d.climbFee = nil
      PG.mouseMove(1, 1); tickSeconds(0.2)
    end
  end
  dp:Refresh(); tickSeconds(0.2)
  checkClimbRow(climbNewPred, "a recipe of a profession nobody has")
  giveSkill(true)
  checkClimbRow(climbSkillPred, "a recipe above your best skill")
  giveSkill(false)
  local nCanRows = 0
  for _, r in ipairs(ll.rows) do if r.status == "can" and not r.trainer then nCanRows = nCanRows + 1 end end
  local canRow = showRow(function(d) return d.status == "can" and not d.trainer end, "a recipe you can learn now (" .. nCanRows .. " of " .. #ll.rows .. " rows, scope " .. tostring(A.UI.Settings().learnScope) .. ")")
  if canRow then check((textOf(cellOf(canRow, climbCol)) or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") == "-", "a recipe you can learn now has no climb: " .. tostring(textOf(cellOf(canRow, climbCol)))) end
  A.UI.Settings().learnScope = nil; ll:Apply(); tickSeconds(0.1)
  check(ll.list.off[climbCol] == true, "Can learn now should leave the Climb column out")
  A.UI.Settings().learnScope = "all"; ll:Apply(); tickSeconds(0.1)
  check(not ll.list.off[climbCol], "All recipes should bring the Climb column back")
  A.UI.Settings().learnScope = nil; ll:Apply()
  for _, r in ipairs(ll.rows) do check(not (r.trainer and r.skillEst), "Can learn now should leave the trainer recipes whose skill is an estimate to All recipes") end
  A.UI.Settings().learnScope = "all"; ll:Apply()
  -- the Source and Skill cells hold in every skin and at the largest text in the smallest window
  do
    local sk, w1, h1 = A.UI.Skin, win:GetSize()
    local lg = 0
    for _, ts in ipairs(A.Settings.TEXT_SIZES) do lg = math.max(lg, ts.offset) end
    for _, skin in ipairs({ "stone", "blizzard", "terminal" }) do
      for _, text in ipairs({ 0, lg }) do
        sk.SetTheme(skin); win:SetSize(840, 498); sk.ApplyTextSize(text); tickSeconds(0.3)
        dp:Refresh(); tickSeconds(0.2)
        local where = skin .. " 840x498 text +" .. text
        local hw = 0
        for i, h in ipairs(ll.list.headers) do if h:IsShown() then hw = hw + (ll.list.w[i] or 0) end end
        local lw = ll.list.frame:GetWidth()
        check(hw <= lw + 1, "can learn all recipes " .. where .. ": the columns are wider than the list")
        check((text > 0) == (ll.list.off[climbCol] == true), "can learn all recipes " .. where .. ": the Climb column shows at the stock text size only")
        local function cellsHold(pred, what)
          local row = showRow(pred, "a " .. what .. " recipe at " .. where)
          if row then
            for _, i in ipairs({ srcCol, skillCol, climbCol, whoCol }) do
              local fs = cellOf(row, i)
              if fs and visible(fs) and not ll.list.off[i] then
                local lay = PG.textLayout(fs, fs:GetWidth())
                check(lay and not lay.cut, "can learn " .. where .. ": the " .. what .. " row's " .. ll.list.columns[i].key .. " cell is cut: " .. tostring(textOf(fs)))
              end
            end
          end
        end
        for _, pr in ipairs({ { trainerPred, "trainer" }, { repPred, "reputation" }, { climbNewPred, "new climb" } }) do cellsHold(pr[1], pr[2]) end
        giveSkill(true)
        cellsHold(climbSkillPred, "skill climb")
        giveSkill(false)
      end
    end
    sk.ApplyTextSize(0); sk.SetTheme("stone"); win:SetSize(w1, h1); tickSeconds(0.3)
  end
  A.Market.FairPrice = realFair
  dp:Refresh(); tickSeconds(0.2)
  local pick
  for _, r in ipairs(openMenu(ll.profButton, "profession filter")) do
    if newProf and (r.txt:GetText() or ""):find("^" .. newProf .. " %(%d+%)$") then pick = r end
  end
  check(pick ~= nil, "the profession menu should list " .. tostring(newProf) .. " with its count")
  if pick then click(pick, "profession " .. newProf); tickSeconds(0.2) end
  local only = #ll.rows > 0
  for _, r in ipairs(ll.rows) do if r.prof ~= newProf then only = false end end
  check(only and A.UI.Settings().learnProf == newProf, "the profession filter should leave only " .. tostring(newProf) .. " recipes")
  check(textOf(ll.profButton) == newProf, "the profession button should name the filter")
  click(ll.nowChip, "Can learn now"); tickSeconds(0.2); checkNoErrors("can learn now filtered")
  check(#ll.rows == 0 and visibleTexts():find("No " .. tostring(newProf) .. " recipes here.", 1, true) ~= nil,
    "Can learn now in a profession nobody has: no rows, and the empty text names it")
  click(menuEntry(openMenu(ll.profButton, "profession filter again"), "All professions"), "All professions"); tickSeconds(0.2)
  check(A.UI.Settings().learnProf == nil and #ll.rows == nNow and not A.UI.Settings().learnScope, "All professions should bring back the Can learn now list")
  local mv = view.pages.market
  local sel0 = mv.sel
  local learnWin = A.UI.GetWindow()
  click(rowWhere(function(d) return d.where ~= nil end), "can learn row"); tickSeconds(0.2)
  check(view.page ~= "market" and learnWin.peek and learnWin.peek.frame:IsVisible(), "a plain click on a Can learn row should peek at the item, not open Market")
  learnWin.peek:Close()
  do -- FAL-500: the row menu's Guide me to its source, only while Polestar can guide; a failed build says why in chat
    local row = rowWhere(function(d) return d.where ~= nil end)
    local data = row._pgData
    check(not menuEntry(rightClickMenu(row, "can learn row"), GUIDE_ME), "no Polestar: the Can learn menu has no Guide me")
    PG.closeMenu()
    local calls = polestarStub(function(kind, id) return { id = "lookup/recipe/" .. id } end)
    check(menuEntry(rightClickMenu(row, "can learn row (Polestar)"), "Add to Ledger Shopping list") or menuEntry(itemMenuRows(), "Remove from Ledger Shopping list"),
      "the shared item entries stay in the Can learn menu")
    PG.closeMenu()
    pickEntry(row, "can learn row", GUIDE_ME)
    check(calls.build and calls.build[1] == "recipe" and calls.build[2] == data.itemID, "Guide me builds the guide of the row's recipe item")
    check(calls.set == "lookup/recipe/" .. data.itemID, "Guide me sets Polestar's guide")
    for why, text in pairs({ nosource = "Polestar knows no source for this recipe", unknown = "Polestar has no data for this recipe",
      noguide = "Polestar can't build a guide to its source", nolocation = "its source has no known place" }) do
      polestarStub(function() return nil, why end)
      local n = #PG.chat
      pickEntry(row, "can learn row", GUIDE_ME)
      check(chatFrom(n):find(text, 1, true), "a build that fails with " .. why .. " says so in chat")
    end
    Polestar = nil
    check(not menuEntry(rightClickMenu(row, "can learn row (Polestar gone)"), GUIDE_ME), "Polestar gone: no Guide me")
    PG.closeMenu()
    checkNoErrors("can learn guide me")
  end
  do
    local oldShift = IsShiftKeyDown
    IsShiftKeyDown = function() return true end
    click(rowWhere(function(d) return d.where ~= nil and d.itemName ~= nil end), "can learn row (shift)"); tickSeconds(0.2)
    IsShiftKeyDown = oldShift
  end
  check(view.page ~= "market", "Shift-click on a Can learn row should not open Market")
  if learnWin.peek and learnWin.peek.frame:IsShown() then learnWin.peek:Close() end
  mv:Select(sel0) -- later checks expect the Market item they left
  goTo("Crafts", "goldmaking"); tickSeconds(0.2)
  check(ll.frame:IsShown(), "Can learn stays open after Market")
  click(dp.targetsButton, "Targets over Can learn"); tickSeconds(0.2)
  check(not dp.learnOpen and not ll.frame:IsShown() and dp.targets.frame:IsShown(), "Targets should replace Can learn")
  click(dp.targetsButton, "Targets closed"); tickSeconds(0.2)
  click(lb, "Can learn again"); tickSeconds(0.2)
  M.Set("recipes", false); dp:Refresh(); tickSeconds(0.2)
  check(not visible(lb) and not ll.frame:IsShown() and dp.clist.frame:IsShown(), "Recipe sources off: no Can learn button or list")
  M.Set("recipes", true); dp:Refresh(); tickSeconds(0.2)
  check(visible(lb) and not dp.learnOpen, "Recipe sources on: the button is back, the list closed")
  db.profSkill[char].Tailoring = nil
  db.reputation[char] = nil
  checkNoErrors("can learn done")
end

-- Crafts > Cooldowns (FAL-442): every cooldown your characters know with its profit per craft and per day, and the
-- cooldown recipes none of them has learned with the days they take to pay back; opened by the Crafts bar's Cooldowns
-- button, holds at the minimum window size and the largest text in every skin; a row opens its product in Market
do
  local db, M, Sk, CD = A.DB.Get(), A.Modules, A.UI.Skin, A.Cooldowns
  local H = A.History
  local mooncloth, owner = 18560, nil
  for c, list in pairs(db.cooldowns) do if list[mooncloth] then owner = c end end
  check(owner ~= nil, "the dummy data has a Mooncloth cooldown")
  local savedRec, savedEntry, savedHome, savedBase = db.recipes[mooncloth], db.cooldowns[owner][mooncloth], H.HomePrice, GetSpellBaseCooldown
  -- Mooncloth cached and priced (Felcloth x2 in, one bolt out), a 4 day cooldown; the Essence of Fire transmute
  -- (recipe item 13482, spell 17559) is a cooldown recipe none of the dummy characters knows
  db.recipes[mooncloth] = { n = "Mooncloth", o = 14342, q = 1, r = { { 14256, 2 } }, p = "Tailoring", kb = { [owner] = true } }
  db.cooldowns[owner][mooncloth] = { name = "Mooncloth", readyAt = time() + 3 * 86400, len = 4 * 86400 }
  local PRICE = { [14256] = 20000, [14342] = 120000, [7082] = 1000, [7078] = 6000 }
  H.HomePrice = function(id, ...) return PRICE[id] or savedHome(id, ...) end
  GetSpellBaseCooldown = function(spell) if spell == 17559 then return 86400 * 1000, 0 end return 0, 0 end
  CD.baseLen = {}
  goTo("Goblinomics", "goldmaking")
  dp:SetMode("crafts"); dp:CloseCraft(); dp.learnOpen, dp.targetsOpen, dp.cdOpen = nil, nil, nil
  M.Set("cooldowns", true); dp:Refresh(); tickSeconds(0.3)
  local cb, cl = dp.cooldownsButton, dp.cooldowns
  check(visible(cb), "the Crafts bar should show Cooldowns")
  click(cb, "Cooldowns"); tickSeconds(0.3); checkNoErrors("cooldowns open")
  check(dp.cdOpen and cl.frame:IsShown() and not dp.clist.frame:IsShown() and not dp.learn.frame:IsShown(), "Cooldowns should open over the crafts list")
  check(not visible(dp.minProfitButton) and not visible(dp.createButton), "Min profit and the crafts list button belong to the crafts list")
  local function rowOf(pred) for _, r in ipairs(cl.rows) do if pred(r) then return r end end end
  local moon = rowOf(function(r) return r.name == "Mooncloth" end)
  local transmutes = rowOf(function(r) return r.others == 2 end)
  local salt = rowOf(function(r) return r.name == "Salt Shaker" end)
  local unlearned = rowOf(function(r) return r.kind == "unlearned" and r.recipeItemID == 13482 end)
  check(moon and transmutes and unlearned, "Cooldowns lists the known cooldowns and the recipe nobody has learned")
  local nTransmute = 0
  for _, r in ipairs(cl.rows) do if r.kind == "known" and r.name:find("^Transmute") then nTransmute = nTransmute + 1 end end
  check(nTransmute == 1 and transmutes and transmutes.group == "transmute", "the three transmutes of one character are one row, not three")
  local expectProfit = A.Market.AfterCut(PRICE[14342], nil, A.Util.Cut()) - 2 * PRICE[14256]
  check(moon and moon.profit == expectProfit and moon.perDay == math.floor(expectProfit / 4 + 0.5), "Mooncloth: profit per craft and per day over its 4 day cooldown")
  check(unlearned and unlearned.len == 86400 and unlearned.price == 15000, "the unlearned recipe takes its length from the client and its price from the data")
  local t = visibleTexts()
  check(t:find("CHARACTER", 1, true) and t:find("RECIPE", 1, true) and t:find("PER DAY", 1, true) and t:find("PAYS BACK", 1, true), "Cooldowns headers not drawn")
  check(t:find("Mooncloth", 1, true) and t:find("Ready", 1, true) and t:find("Not learned", 1, true), "Cooldowns rows: the recipe, Ready and Not learned are drawn")
  check(salt and salt.ready and transmutes and not transmutes.ready, "a recipe whose time passed is ready, a running cooldown is not")
  local shown = rowWhere(function(d) return d.name == "Mooncloth" end)
  check(shown ~= nil, "the Mooncloth row is drawn")
  local function rect(f) local l, b, w, h = f:GetRect(); return l and { l, b, l + w, b + h } end
  local function inside(a, b) return a[1] >= b[1] - 1 and a[3] <= b[3] + 1 and a[2] >= b[2] - 1 and a[4] <= b[4] + 1 end
  local function overlaps(a, b) return a[1] < b[3] - 1 and b[1] < a[3] - 1 and a[2] < b[4] - 1 and b[2] < a[4] - 1 end
  local w0, h0 = win:GetSize()
  local largest = 0
  for _, ts in ipairs(A.Settings.TEXT_SIZES) do largest = math.max(largest, ts.offset) end
  for _, skin in ipairs({ "stone", "blizzard", "terminal" }) do
    for _, text in ipairs({ 0, largest }) do
      Sk.SetTheme(skin); win:SetSize(840, 498); Sk.ApplyTextSize(text); tickSeconds(0.3)
      dp:Refresh(); tickSeconds(0.2)
      local where = skin .. " 840x498 text +" .. text
      checkNoErrors("cooldowns " .. where)
      local page, lr, br = rect(dp.frame), rect(cl.frame), rect(cb)
      check(lr and inside(lr, page), "cooldowns " .. where .. ": the list leaves the page")
      check(br and inside(br, page), "cooldowns " .. where .. ": the Cooldowns button leaves the page")
      for _, other in ipairs({ dp.targetsButton, dp.learnButton, dp.helpButton }) do
        if visible(other) then check(not overlaps(br, rect(other)), "cooldowns " .. where .. ": Cooldowns overlaps " .. tostring(textOf(other))) end
      end
      check(lr and br and lr[4] <= br[2] + 1, "cooldowns " .. where .. ": the list starts under the bar's buttons")
      check(rowWhere(function(d) return d.name == "Mooncloth" end) ~= nil, "cooldowns " .. where .. ": no row drawn")
      local hw = 0
      for i, h in ipairs(cl.list.headers) do if h:IsShown() then hw = hw + (cl.list.w[i] or 0) end end
      check(hw <= lr[3] - lr[1] + 1, "cooldowns " .. where .. ": the columns are wider than the list")
    end
  end
  Sk.ApplyTextSize(0); Sk.SetTheme("stone"); win:SetSize(w0, h0); tickSeconds(0.3)
  dp:Refresh(); tickSeconds(0.2)
  local mv = view.pages.market
  local sel0 = mv.sel
  do
    local r = rowWhere(function(d) return d.name == "Mooncloth" end)
    local page0, id = view.page, r and r._pgData.itemID
    click(r, "cooldowns row"); tickSeconds(0.2)
    check(view.page == page0 and win.peek and win.peek.frame:IsVisible() and win.peek:Key() == tostring(id), "a Cooldowns row click should peek at its product and keep the page")
    win.peek:Close()
  end
  mv:Select(sel0)
  goTo("Crafts", "goldmaking"); tickSeconds(0.2)
  check(cl.frame:IsShown(), "Cooldowns stays open after Market")
  click(dp.learnButton, "Can learn over Cooldowns"); tickSeconds(0.2)
  check(not dp.cdOpen and not cl.frame:IsShown() and dp.learn.frame:IsShown(), "Can learn should replace Cooldowns")
  click(dp.learnButton, "Can learn closed"); tickSeconds(0.2)
  click(cb, "Cooldowns again"); tickSeconds(0.2)
  click(dp.targetsButton, "Targets over Cooldowns"); tickSeconds(0.2)
  check(not dp.cdOpen and not cl.frame:IsShown() and dp.targets.frame:IsShown(), "Targets should replace Cooldowns")
  click(dp.targetsButton, "Targets closed"); tickSeconds(0.2)
  click(cb, "Cooldowns once more"); tickSeconds(0.2)
  M.Set("recipes", false); dp:Refresh(); tickSeconds(0.2)
  check(cl.frame:IsShown() and not rowOf(function(r) return r.kind == "unlearned" end), "Recipe sources off: the list drops the unlearned recipes")
  M.Set("recipes", true)
  M.Set("cooldowns", false); dp:Refresh(); tickSeconds(0.2)
  check(not visible(cb) and not cl.frame:IsShown() and dp.clist.frame:IsShown(), "Cooldown alerts off: no Cooldowns button or list")
  M.Set("cooldowns", true); dp:Refresh(); tickSeconds(0.2)
  check(visible(cb) and not dp.cdOpen, "Cooldown alerts on: the button is back, the list closed")
  db.recipes[mooncloth], db.cooldowns[owner][mooncloth], H.HomePrice, GetSpellBaseCooldown = savedRec, savedEntry, savedHome, savedBase
  CD.baseLen = {}
  checkNoErrors("cooldowns done")
end

-- Plan (AHL-105): buys and crafts ranked by return and filled within the gold to invest; read-only, the detail
-- panel's button opens the tool
do
  local db, M = A.DB.Get(), A.Modules
  local U, pv = A.Util, dp.planView
  local function plain(s) return ((s or ""):gsub("|T.-|t", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
  -- FAL-478: what the detail panel shows. Every visible text of its scroll body is one line of the panel: a text that
  -- does not wrap holds no line break (the client cuts it to its first line with an ellipsis, as it did the breakdown),
  -- fits its width, stays inside the body and meets no other text. `expect` lists the strings the panel must show.
  local function checkDetail(where, expect)
    local body, texts, list = { pv.body:GetRect() }, {}, {}
    for _, r in ipairs(pv.body._regions) do
      if r.CanWordWrap and r:IsShown() and (r:GetText() or "") ~= "" then list[#list + 1] = r end
    end
    check(#list > 12, "plan detail " .. where .. ": the panel shows only " .. #list .. " texts")
    for i, fs in ipairs(list) do
      local t = plain(fs:GetText())
      texts[#texts + 1] = t
      if not fs:CanWordWrap() then
        check(not t:find("\n", 1, true), "plan detail " .. where .. ": a text that does not wrap holds several lines (the client cuts it to the first): " .. t)
        check(fs:GetUnboundedStringWidth() <= fs:GetWidth() + 1, "plan detail " .. where .. ": the text is wider than its box and gets cut: " .. t)
      else
        check(fs:GetStringHeight() <= fs:GetHeight() + 1, "plan detail " .. where .. ": the text is taller than its box: " .. t)
      end
      local l, b, w, h = fs:GetRect()
      check(l >= body[1] - 1 and b >= body[2] - 1 and l + w <= body[1] + body[3] + 1 and b + h <= body[2] + body[4] + 1,
        "plan detail " .. where .. ": the text leaves the scroll body: " .. t)
      for j = 1, i - 1 do
        local l2, b2, w2, h2 = list[j]:GetRect()
        check(l + w <= l2 + 1 or l2 + w2 <= l + 1 or b + h <= b2 + 1 or b2 + h2 <= b + 1,
          "plan detail " .. where .. ": '" .. t .. "' overlaps '" .. plain(list[j]:GetText()) .. "'")
      end
    end
    local all = table.concat(texts, "\n")
    for _, s in ipairs({ "WHAT TO DO", "CONFIDENCE", "PROFIT", "Sell chance in", "Expected profit", "If everything sells" }) do
      check(all:find(s, 1, true), "plan detail " .. where .. ": the panel lacks '" .. s .. "': " .. all)
    end
    check(plain(pv.why:GetText()) ~= "" and all:find(plain(pv.why:GetText()), 1, true), "plan detail " .. where .. ": the plan's why is not shown in full")
    for _, s in ipairs(expect or {}) do check(all:find(s, 1, true), "plan detail " .. where .. ": the panel lacks '" .. s .. "': " .. all) end
  end
  local function type_(box, text)
    click(box.edit, "plan invest box")
    box.edit:SetText("")
    for ch in text:gmatch(".") do PG.char(ch) end
    PG.key("Enter"); tickSeconds(0.3); checkNoErrors("plan invest " .. text)
  end
  goTo("Goblinomics", "goldmaking")
  click(visibleButton("Plan"), "Plan")
  tickSeconds(0.4); checkNoErrors("plan mode")
  check(db.settings.goldTab == "plan", "plan mode not saved")
  check(dp.plan:IsShown() and not dp.clist.frame:IsShown() and not dp.snipe:IsShown(), "plan should replace the other lists")
  check(not visibleButton("Create Auctionator list"), "plan mode should not offer a shopping list")
  check(#pv.rows > 0 and pv.result and #pv.result.steps > 0, "plan picked no action from the dummy data")
  local texts = visibleTexts()
  for _, h in ipairs({ "ACTION", "ITEM", "COST", "PROFIT", "RETURN", "INVEST", "SELLS", "CONFIDENCE" }) do
    check(texts:find(h, 1, true), "plan: header " .. h .. " not drawn")
  end
  check(plain(pv.hint:GetText()) == plain(U.CoinsShort(GetMoney())) .. " on hand", "plan: the hint should name the gold on hand, got " .. plain(pv.hint:GetText()))
  -- FAL-367, FAL-443: the top row reads Invest, Min profit, then the gold on hand; the filter row under it; the Plan has no reserve
  do
    local order, prev = { { "Invest box", pv.box }, { "Min profit box", pv.minBox }, { "gold on hand", pv.hint } }, nil
    for _, e in ipairs(order) do
      local l, _, w = e[2]:GetRect()
      check(l and (not prev or l >= prev + 0.5), "plan top row: " .. e[1] .. " is out of order")
      prev = l and l + w or prev
    end
    -- the filter row under it: the label, Quick, Week, a chip per tool, the confidence menu, in that order
    local _, rowBottom = pv.box:GetRect()
    check(visibleTexts():find("FILTERS", 1, true), "plan: the Filters label is not drawn")
    prev = nil
    local rowOrder = { { "Quick", pv.quick }, { "Week", pv.week } }
    local kinds = {}
    for k in pairs(A.Plan.KINDS) do kinds[#kinds + 1] = k end
    table.sort(kinds, function(x, y) return A.Plan.KINDS[x].order < A.Plan.KINDS[y].order end)
    for _, k in ipairs(kinds) do if pv.chips[k]:IsShown() then rowOrder[#rowOrder + 1] = { k .. " chip", pv.chips[k] } end end
    rowOrder[#rowOrder + 1] = { "confidence menu", pv.riskMenu.frame }
    local prevBottom
    for _, e in ipairs(rowOrder) do
      local l, b, w, h = e[2]:GetRect()
      check(l and b + h <= rowBottom + 0.5, "plan filter row: " .. e[1] .. " is not under the Invest row")
      -- the chips wrap to a line below when the row is full: then the next item starts left of the last
      check(l and (not prev or l >= prev + 0.5 or b + h <= prevBottom + 0.5), "plan filter row: " .. e[1] .. " is out of order")
      prev, prevBottom = l and l + w or prev, b
    end
    check(pv.reserveLink == nil and not visibleButton("Reserve"), "plan: the Reserve link should be gone")
    check(plain(pv.box.edit.placeholder:GetText()) == U.PlainMoney(GetMoney()), "plan: an empty Invest box should offer the gold on hand, got " .. plain(pv.box.edit.placeholder:GetText()))
  end
  check(pv.result.horizon == "quick" and (pv.summary:GetText() or ""):find("within 2 days", 1, true), "plan should start on Quick (2d)")
  check(not dp.homeRow and not dp.planRail and not dp.minutesBox and not dp.reserveBox, "the Home tiles, rail and minutes box are gone")
  check(pv.banner:IsShown() == (#A.Sniper.Hits() == 0 or (pv.result.left.gold or 0) > 0),
    "the banner shows exactly when Sniper has no listings or gold stays unused")
  -- everything of the plan stays inside the page frame
  local fl, fb, fw = dp.frame:GetRect()
  for _, e in ipairs(PG.frameOrder()) do
    local fr = e.f
    if fr:IsVisible() and fr ~= dp.plan then
      local p, inList = fr:GetParent(), false
      while p and p ~= dp.plan do
        if p == pv.list.scrollBox then inList = true end
        p = p:GetParent()
      end
      if p and not inList and fr.GetRect then
        local l, b2, w, h = fr:GetRect()
        if l and w and w > 0 and h and h > 0 then
          check(b2 >= fb - 1 and l >= fl - 1 and l + w <= fl + fw + 1, string.format("plan frame outside the page: %.0f,%.0f,%.0f,%.0f", l, b2, w, h))
        end
      end
    end
  end
  -- Invest: typing an amount saves it (copper), caps the plan and recomputes the summary
  type_(pv.box, "20g")
  check(db.settings.planInvest == 200000, "plan invest not saved (" .. tostring(db.settings.planInvest) .. ")")
  check(pv.result.amount == 200000 and (pv.result.totals.gold or 0) <= 200000, "the typed amount should cap the plan")
  do
    local sum = plain(pv.summary:GetText())
    check(sum:find(plain(U.CoinsShort(pv.result.totals.gold)), 1, true) == 1 and sum:find(" in,", 1, true), "plan summary does not show the gold spent: " .. sum)
    check((sum:find(" of " .. plain(U.CoinsShort(200000)) .. " in,", 1, true) ~= nil) == ((pv.result.left.gold or 0) > 0),
      "the summary names the amount exactly when some of it is unused: " .. sum)
  end
  local small = pv.result.totals.gold
  type_(pv.box, "400g")
  check(pv.result.amount == 4000000 and pv.result.totals.gold >= small, "a bigger amount should fund at least as much")
  -- silver rolls over into gold: 1050s is 10g 50s, and the box shows it so once it loses focus
  type_(pv.box, "1050s")
  check(db.settings.planInvest == 105000 and pv.result.amount == 105000, "1050s should invest 10g 50s, got " .. tostring(db.settings.planInvest))
  check(not pv.box.edit:HasFocus() and pv.box:GetText() == "10g 50s", "the Invest box should show 1050s as 10g 50s, got " .. pv.box:GetText())
  type_(pv.box, "")
  check(db.settings.planInvest == nil and pv.result.amount == GetMoney(), "an empty box goes back to all the gold on hand")
  -- Quick | Week: saved, and the summary names the window
  click(visibleButton("Week (7d)"), "Week"); tickSeconds(0.3); checkNoErrors("plan week")
  check(db.settings.planHorizon == "week" and pv.result.horizon == "week" and (pv.summary:GetText() or ""):find("within 7 days", 1, true), "Week should recompute the plan")
  click(visibleButton("Quick (2d)"), "Quick"); tickSeconds(0.3)
  check(db.settings.planHorizon == nil and (pv.summary:GetText() or ""):find("within 2 days", 1, true), "Quick should recompute the plan")
  -- FAL-443: the filters. A chip per tool (with its number of actions) and a confidence menu hide what the plan computed;
  -- the bar counts what they hide and Reset filters brings it back
  do
    local P = A.Plan
    local function rowsOfKind(kind) local n = 0; for _, a in ipairs(pv.rows) do if a.kind == kind then n = n + 1 end end; return n end
    local function chipLabel(kind) return P.KINDS[kind].chip .. " " .. (pv.result.kinds[kind] or 0) end
    check(pv.result.hidden == 0 and not pv.reset:IsShown() and db.settings.planKindsOff == nil and db.settings.planRisk == nil,
      "plan filters: nothing is hidden and Reset filters is not offered at first")
    local total, kind = #pv.result.actions, nil
    for _, k in ipairs({ "buy", "flips", "craft", "cooldown", "de", "vendor", "crates" }) do
      check(pv.chips[k]:IsVisible() and visibleButton(chipLabel(k)), "plan filters: the " .. k .. " chip should show its count: " .. chipLabel(k))
      if not kind and (pv.result.kinds[k] or 0) > 0 then kind = k end
    end
    check(kind ~= nil and total > 0, "plan filters: the dummy data should propose something")
    check(pv.riskMenu.frame:GetText() == "Any confidence", "plan filters: the confidence menu starts on Any confidence, got " .. tostring(pv.riskMenu.frame:GetText()))
    -- turn the tool off: its rows go, the chip keeps its count, the bar says how many are hidden
    local n, label = pv.result.kinds[kind], chipLabel(kind)
    click(visibleButton(label), kind .. " chip"); tickSeconds(0.3); checkNoErrors("plan tool off")
    check(db.settings.planKindsOff and db.settings.planKindsOff[kind] == true, "plan filters: the " .. kind .. " chip should save the tool as off")
    check(rowsOfKind(kind) == 0, "plan filters: a tool turned off leaves no rows")
    check(pv.result.hidden == n and #pv.result.actions == total - n, "plan filters: the plan hides exactly the " .. n .. " " .. kind .. " actions")
    check(chipLabel(kind) == label and visibleButton(label), "plan filters: the chip still counts what it would show")
    check(pv.reset:IsShown(), "plan filters: Reset filters is offered once a tool is off")
    local note = plain(pv.note:GetText())
    check(note:find(n .. " hidden by filters", 1, true) == 1 or total - n == 0,
      "plan filters: the bar should say " .. n .. " are hidden by the filters: " .. note)
    -- a confidence floor on top: only high rows stay, the menu names it
    local entries = openMenu(pv.riskMenu.frame, "plan confidence menu")
    local got = {}
    for _, e in ipairs(entries) do got[#got + 1] = e.txt:GetText() end
    check(table.concat(got, ",") == "Any confidence,Medium+ confidence,High confidence", "plan filters: the confidence menu entries: " .. table.concat(got, ","))
    click(menuEntry(entries, "High confidence"), "plan confidence high"); tickSeconds(0.3); checkNoErrors("plan confidence high")
    check(db.settings.planRisk == "high" and pv.riskMenu.frame:GetText() == "High confidence", "plan filters: the pick is saved and shown")
    for _, a in ipairs(pv.result.actions) do check(a.confidence == "high", "plan filters: an action under the floor stayed: " .. tostring(a.itemName)) end
    check(pv.result.hidden >= n and rowsOfKind(kind) == 0, "plan filters: the floor hides more, the tool stays off")
    -- everything hidden: the plan says so and offers the way back
    for _, k in ipairs({ "buy", "flips", "craft", "cooldown", "de", "vendor", "crates" }) do
      if not (db.settings.planKindsOff or {})[k] then click(visibleButton(chipLabel(k)), k .. " chip off"); tickSeconds(0.2) end
    end
    check(#pv.result.actions == 0 and #pv.rows == 0 and pv.result.hidden > 0, "plan filters: every tool off leaves an empty plan")
    check(plain(pv.summary:GetText()):find("Every action is hidden by the filters (" .. pv.result.hidden .. ")", 1, true) == 1,
      "plan filters: the summary should say the filters hide every action: " .. plain(pv.summary:GetText()))
    check(pv.reset:IsShown(), "plan filters: Reset filters is there when the plan is empty")
    -- Reset filters: tools on, any confidence, the plan is back (the time stays as it was)
    click(pv.reset, "plan reset filters"); tickSeconds(0.3); checkNoErrors("plan reset filters")
    check(db.settings.planKindsOff == nil and db.settings.planRisk == nil, "plan filters: Reset clears both settings")
    check(pv.result.hidden == 0 and #pv.result.actions == total and not pv.reset:IsShown(), "plan filters: Reset brings every action back")
    check(pv.riskMenu.frame:GetText() == "Any confidence" and pv.chips[kind].selected == true, "plan filters: the chip and the menu are back to on / any")
    check(rowsOfKind(kind) > 0 or n == 0, "plan filters: the tool's rows are back")
    -- a tool whose module is off has no chip, and Ctrl-click "only this tool" leaves it as it was
    M.Set("disenchant", false); dp:RefreshPlan(); tickSeconds(0.2)
    check(not pv.chips.de:IsShown() and pv.chips.craft:IsShown(), "plan filters: the Disenchant chip should go with its module")
    local ctrlKept = IsControlKeyDown
    IsControlKeyDown = function() return true end
    click(pv.chips.craft, "plan craft chip ctrl"); tickSeconds(0.2)
    IsControlKeyDown = ctrlKept
    local offNow = db.settings.planKindsOff or {}
    check(offNow.buy and offNow.vendor and not offNow.craft and not offNow.de,
      "plan filters: Ctrl-click Craft should turn off the other shown tools and leave the hidden one alone")
    -- only a hidden tool saved as off: no Reset (nothing the player can see is filtered)
    db.settings.planKindsOff = { de = true }; dp:RefreshPlan(); tickSeconds(0.2)
    check(not pv.reset:IsShown(), "plan filters: Reset should not show for a tool of a module that is off")
    -- the rule between Quick | Week and the tools follows the first chip shown
    check(pv.toolRule:IsShown(), "plan filters: the rule before the tools is drawn")
    M.Set("sniper", false); dp:RefreshPlan(); tickSeconds(0.2)
    check(not pv.chips.buy:IsShown() and pv.chips.craft:IsShown() and pv.toolRule:IsShown(), "plan filters: with Sniper off the rule goes to the Craft chip")
    M.Set("sniper", true)
    -- every shown tool off and nothing hidden by it: the empty plan names the filters
    local minKept = db.settings.planMinProfit
    db.settings.planKindsOff = { buy = true, flips = true, craft = true, cooldown = true, de = true, vendor = true, crates = true }
    db.settings.planMinProfit = 9999990000; M.Set("disenchant", true); dp:RefreshPlan(); tickSeconds(0.2)
    check(pv.result.hidden == 0 and #pv.result.actions == 0, "plan filters: nothing for the filters to hide under a huge Min profit")
    check(plain(pv.summary:GetText()):find("Every tool is turned off in the filters", 1, true) == 1,
      "plan filters: the empty plan should name the filters: " .. plain(pv.summary:GetText()))
    db.settings.planMinProfit = minKept; db.settings.planKindsOff = nil; dp:RefreshPlan(); tickSeconds(0.2)
    M.Set("disenchant", true); dp:RefreshPlan(); tickSeconds(0.2)
    check(pv.chips.de:IsShown() and db.settings.planKindsOff == nil and not pv.reset:IsShown(), "plan filters: the chip is back with its module and the filters are clear")
  end
  -- Min profit (FAL-318): the box right of Invest saves a minimum (copper); actions under it leave the plan and the
  -- note counts them; a minimum nothing reaches says so; an empty box takes it off
  do
    check(visibleTexts():find("MIN PROFIT", 1, true), "plan: the Min profit label is not drawn")
    check(pv.minBox:IsVisible() and plain(pv.minBox.edit.placeholder:GetText()) == plain(U.PlainMoney(A.Plan.DEFAULT_MIN_PROFIT)),
      "plan: the Min profit box should show, empty, with the default " .. U.PlainMoney(A.Plan.DEFAULT_MIN_PROFIT))
    -- a typed 0 is no floor at all: the dummy data's copper-making deals come in
    type_(pv.minBox, "0")
    check(db.settings.planMinProfit == 0 and pv.minBox:GetText() == "0g" and A.Plan.MinProfit(db.settings) == nil,
      "plan: a typed 0 in Min profit should be saved as no floor, got " .. tostring(db.settings.planMinProfit) .. " / " .. tostring(pv.minBox:GetText()))
    local before, top = {}, 0
    for _, a in ipairs(pv.result.actions) do before[#before + 1] = a; if a.net > top then top = a.net end end
    top = math.floor(top)
    local under, tiny = 0, 0
    for _, a in ipairs(before) do
      if a.net < top then under = under + 1 end
      if a.net < A.Plan.DEFAULT_MIN_PROFIT then tiny = tiny + 1 end
    end
    check(tiny > 0, "plan: Min profit 0 should let in an action under the default 1g")
    check(top > 0 and under > 0, "plan: the dummy data should have actions of different profits")
    type_(pv.minBox, U.PlainMoney(top))
    check(db.settings.planMinProfit == top, "plan min profit not saved (" .. tostring(db.settings.planMinProfit) .. ")")
    check(pv.result.small == under and #pv.result.actions == #before - under, "actions under the minimum should leave the plan")
    for _, a in ipairs(pv.result.actions) do check(a.net >= top, "an action under the minimum stayed: " .. tostring(a.itemName)) end
    local note = plain(pv.note:GetText())
    check(note:find(under .. " under Min profit " .. plain(U.CoinsShort(top)), 1, true) == 1, "the note should count the actions under the minimum: " .. note)
    -- the smallest window with the largest text: the summary stays whole, the note keeps the Min profit count
    do
      local Sk, w0, h0 = A.UI.Skin, win:GetSize()
      win:SetSize(840, 498); Sk.ApplyTextSize(4); tickSeconds(0.3)
      check(pv.summary:GetUnboundedStringWidth() <= pv.summary:GetWidth() + 0.5, "smallest window: the plan summary is cut off: " .. plain(pv.summary:GetText()))
      check(plain(pv.note:GetText()):find("Min profit", 1, true) ~= nil, "smallest window: the note should keep the Min profit count")
      local fl, _, fw = pv.frame:GetRect()
      local hl, _, hw = pv.hint:GetRect()
      local ml, _, mw = pv.minBox:GetRect()
      local wl, _, ww = pv.week:GetRect()
      check(pv.hint:GetText() == "" or (hl >= ml + mw and hl + hw <= fl + fw + 0.5), "smallest window: the hint leaves its room right of the Min profit box")
      check(wl + ww <= fl + fw + 0.5, "smallest window: Week runs off the page")
      Sk.ApplyTextSize(0); win:SetSize(w0, h0); tickSeconds(0.3)
    end
    -- FAL-348: an amount in gold, silver and copper shows whole once the box loses focus, in the smallest window at
    -- the normal and the largest text size, and the box still leaves Quick, Week and the hint their room
    do
      local Sk, w0, h0 = A.UI.Skin, win:GetSize()
      local kept = db.settings.planMinProfit
      local fs = pv.minBox:CreateFontString(nil, "OVERLAY", Sk.FONT)
      fs:Hide()
      for _, amount in ipairs({ "3g 55s 26c", "99g 99s 99c" }) do
        type_(pv.minBox, amount)
        for _, ts in ipairs({ 0, 4 }) do
          win:SetSize(840, 498); Sk.ApplyTextSize(ts); tickSeconds(0.3)
          local where = amount .. ", text +" .. ts
          check(not pv.minBox.edit:HasFocus() and pv.minBox:GetText() == amount, "Min profit should show " .. where .. ", got " .. pv.minBox:GetText())
          fs:SetText(pv.minBox:GetText())
          local il, ir = pv.minBox.edit:GetTextInsets()
          local room = pv.minBox.edit:GetWidth() - il - ir
          check(fs:GetUnboundedStringWidth() <= room + 0.5,
            ("Min profit clips %s: text %.0f px, room %.0f px"):format(where, fs:GetUnboundedStringWidth(), room))
          local bl, bb, bw = pv.minBox:GetRect()
          local fl, _, fw = pv.frame:GetRect()
          local hl, _, hw = pv.hint:GetRect()
          local wl, _, ww = pv.week:GetRect()
          local ql, qb, _, qh = pv.quick:GetRect()
          check(qb + qh <= bb + 0.5 or bl + bw <= ql + 0.5, "Min profit box runs under Quick: " .. where)
          check(wl + ww <= fl + fw + 0.5, "Week leaves the page: " .. where)
          check(pv.hint:GetText() == "" or (hl >= bl + bw and hl + hw <= fl + fw + 0.5), "the hint runs under the Min profit box or off the page: " .. where)
        end
        Sk.ApplyTextSize(0); win:SetSize(w0, h0); tickSeconds(0.3)
      end
      db.settings.planMinProfit = kept; dp:RefreshPlan(); tickSeconds(0.2)
    end
    -- a typo keeps the saved minimum and the box shows it again
    local kept = db.settings.planMinProfit
    type_(pv.minBox, "lots")
    check(db.settings.planMinProfit == kept and kept ~= nil, "a typo in Min profit cleared the saved minimum")
    check(pv.minBox:GetText() == U.PlainMoney(kept), "after a typo the box should show the saved minimum: " .. tostring(pv.minBox:GetText()))
    type_(pv.minBox, "999999g")
    check(#pv.result.steps == 0 and #pv.rows == 0, "a minimum nothing reaches empties the plan")
    check(plain(pv.summary:GetText()):find("Nothing makes " .. plain(U.CoinsShort(9999990000)) .. " profit or more right now.", 1, true) == 1,
      "the summary should say nothing reaches the minimum: " .. plain(pv.summary:GetText()))
    check((pv.list.empty:GetText() or ""):find("\n" .. A.L["Current min profit: %s"]:format(U.CoinsShort(9999990000)), 1, true),
      "Plan: the empty list should show the current min profit: " .. tostring(pv.list.empty:GetText()))
    type_(pv.minBox, "")
    check(db.settings.planMinProfit == nil and pv.minBox:GetText() == "" and A.Plan.MinProfit(db.settings) == A.Plan.DEFAULT_MIN_PROFIT,
      "an empty box goes back to the default Min profit")
    check(pv.result.small == tiny and #pv.result.actions == #before - tiny, "the default leaves out the actions under 1g")
    for _, a in ipairs(pv.result.actions) do check(a.net >= A.Plan.DEFAULT_MIN_PROFIT, "an action under the default stayed: " .. tostring(a.itemName)) end
  end
  -- FAL-364: Sniper Deals fund the plan without a scan, the Profit column is the expected net the
  -- summary and Return use, a bigger amount funds more steps and the banner names what is left out
  do
    local SP, DMq = A.SniperPicks, A.DealMath
    local computeKept, qualityKept = SP.Compute, DMq.Quality
    local investKept, minKept = db.settings.planInvest, db.settings.planMinProfit
    local modKept = {}
    for _, k in ipairs({ "crafts", "disenchant", "vendor" }) do modKept[k] = M.On(k); M.Set(k, false) end
    local steady = { ok = true, days = 14, price = 30000, safe = 30000, sigma = 0, current = 30001, age = 0, volume = 20, listed = 0, demand = 1 }
    DMq.Quality = function(key, ...)
      local id = tonumber(key)
      if id and id >= 9101 and id <= 9109 then return steady end
      return qualityKept(key, ...)
    end
    local prices = { 12000, 12000, 12000, 12000, 12000, 12000, 12000, 12000, 20000 }
    local count = 1
    SP.Compute = function()
      local rows = {}
      for i = 1, count do
        local p = prices[i] or 25000 -- past the plan's own picks: a long Deals list for Open in Sniper to scroll
        rows[i] = { itemID = 9100 + i, key = tostring(9100 + i), itemName = "Pick " .. i, current = p, safe = 30000, value = 30000,
          volume = 20, pct = p / 30000, profit = 28500 - p, days = 5, held = 0, score = 28500 - p }
      end
      return rows, { seen = count, noPrice = 0, stale = 0, noHistory = 0, volatile = 0, lowVolume = 0, flooded = 0, notCheap = 0,
        lowProfit = 0, held = 0, over = 0, picked = count }
    end
    local function cell(list, pred, key) -- the font string of column key in the drawn row whose data passes pred
      local fs
      list.scrollBox:ForEachFrame(function(row)
        if row.data and pred(row.data) and visible(row) then
          for i, c in ipairs(list.columns) do if c.key == key then fs = row.cells[i].fs end end
        end
      end)
      return fs
    end
    local function refresh() A.Data.Changed(); dp:RefreshPlan(); tickSeconds(0.3); checkNoErrors("plan picks") end
    local function steps(res)
      local n = 0
      for _, a in ipairs(res.steps) do if a.source == "picks" then n = n + 1 end end
      return n
    end
    type_(pv.minBox, "")
    type_(pv.box, "7g")
    refresh()
    local one
    for _, a in ipairs(pv.result.actions) do if a.source == "picks" then one = a end end
    check(one and #pv.result.steps == 1 and one.target.kind == "pick", "plan: a Deals deal should be the plan's one step without any scan")
    if one then
      local net, profit = math.floor(one.net + 0.5), math.floor(one.profit + 0.5)
      check(net < profit, "plan: a pick's expected net should be under its profit if everything sells")
      local profitCell = cell(pv.list, function(a) return a.source == "picks" end, "profit")
      local text = plain(profitCell and profitCell:GetText() or "")
      check(text:find(plain(U.CoinsUnit(net)), 1, true) and not text:find(plain(U.CoinsUnit(profit)), 1, true),
        "plan: the Profit cell should show the expected net " .. plain(U.CoinsUnit(net)) .. ", got " .. text)
      check(plain(pv.summary:GetText()):find(plain(U.CoinsShort(net)), 1, true), "plan: the summary should show the same net: " .. plain(pv.summary:GetText()))
      click(rowWhere(function(d) return d.source == "picks" end), "pick row"); tickSeconds(0.3)
      check(plain(pv.why:GetText()):find("not checked live", 1, true), "plan: the detail should say the pick was not checked live: " .. plain(pv.why:GetText()))
      checkDetail("pick", { "Lowest listing", "Auctionator,", "Market value", "safe 14-day price", "Net of the" })
      -- Open in Sniper: the Deals list with the item, and the scan the Sniper holds stays
      local viewKept, scanKept = db.settings.sniperView, A.Sniper.HitsVersion()
      db.settings.sniperView = "list"
      click(pv.go, "pick: Open in Sniper"); tickSeconds(0.3)
      check(dp.mode == "snipe" and db.settings.sniperView == nil and dp.plist.frame:IsVisible(),
        "plan: a pick's Open in Sniper should show Sniper > Deals, got mode " .. tostring(dp.mode))
      check(A.Sniper.HitsVersion() == scanKept, "plan: a pick's Open in Sniper should keep the current scan")
      -- a long Deals list: Open in Sniper scrolls to the item, last by score
      count = 40
      local sniperMinKept = db.settings.sniperMinProfit
      db.settings.sniperMinProfit = 0 -- the stub's rows past the ninth make 35s: Deals hides rows under its Min profit
      dp:SetMode("plan"); tickSeconds(0.2)
      dp:PlanGo({ target = { kind = "pick", itemID = 9140 } }); tickSeconds(0.3)
      local lf, shown = dp.plist.frame, false
      dp.plist.scrollBox:ForEachFrame(function(row)
        if row.data and row.data.itemID == 9140 and visible(row) and row:GetTop() <= lf:GetTop() + 1 and row:GetBottom() >= lf:GetBottom() - 1 then
          shown = true
        end
      end)
      check(shown, "plan: Open in Sniper should scroll Sniper > Deals to the item")
      count = 1
      db.settings.sniperMinProfit = sniperMinKept
      db.settings.sniperView = viewKept
      dp:SetMode("plan"); tickSeconds(0.3)
    end
    count = 8
    refresh()
    local at7 = steps(pv.result)
    check(at7 == 5 and pv.banner:IsShown(), "plan: 7g should fund 5 of the 8 picks, got " .. at7)
    check(plain(pv.bannerFull):find("unused: 3 over what is left", 1, true), "plan: the banner should count the 3 over what is left: " .. plain(pv.bannerFull))
    type_(pv.box, "12g")
    check(steps(pv.result) == 8 and steps(pv.result) > at7, "plan: a bigger amount should fund more steps, got " .. steps(pv.result))
    -- under the default Min profit a pick is counted; Min profit 0 lets it in
    count = 9
    refresh()
    local function has9() for _, a in ipairs(pv.result.actions) do if a.itemID == 9109 then return true end end end
    check(not has9() and pv.result.small == 1, "plan: a pick netting under 1g should be left out and counted under Min profit")
    type_(pv.minBox, "0")
    check(has9() and pv.result.small == 0, "plan: Min profit 0 should let the sub-1g pick in")
    SP.Compute, DMq.Quality = computeKept, qualityKept
    db.settings.planInvest, db.settings.planMinProfit = investKept, minKept
    for k, v in pairs(modKept) do M.Set(k, v) end
    refresh()
  end
  -- FAL-455: a ready cooldown craft and a crate fill are plan actions, each with its chip, count and a button that opens its page
  do
    local DMq, CDm, RSm, Fm, BW = A.DealMath, A.Cooldowns, A.RecipeSources, A.Favor, A.Blackwater
    local kept = { quality = DMq.Quality, flips = BW.Flips, candlesBW = db.candlesBW, rows = CDm.Rows, rate = RSm.FavorRate, learn = RSm.LearnRows, crates = Fm.Crates,
      invest = db.settings.planInvest, minP = db.settings.planMinProfit, off = db.settings.planKindsOff, risk = db.settings.planRisk }
    local modKept = {}
    for _, k in ipairs({ "crafts", "cooldowns", "crates", "recipes", "sniper" }) do modKept[k] = M.On(k); M.Set(k, true) end
    local steady = { ok = true, days = 14, price = 30000, safe = 30000, sigma = 0, current = 30001, age = 0, volume = 20, listed = 0, demand = 1 }
    DMq.Quality = function(key, ...) if tonumber(key) == 9201 or tonumber(key) == 9203 then return steady end return kept.quality(key, ...) end
    local crateID
    for id in pairs(A.CrateData.CRATES) do if not crateID or id < crateID then crateID = id end end
    local who = "Aldric-Realm"
    CDm.Rows = function()
      return { { kind = "known", char = who, name = "Mooncloth", itemID = 9201, ready = true, readyAt = 0, cost = 100, units = 1, profit = 28400, reagents = {} },
        { kind = "known", char = who, name = "Transmute", itemID = 9202, ready = false, readyAt = 2e9, cost = 100, units = 1, profit = 28400, reagents = {} } }
    end
    db.candlesBW = { ["9203"] = { [1] = { c = 10000 } } }
    BW.Flips = function()
      return { count = 1, rows = { { key = "9203", itemID = 9203, dir = "toBW", buyAH = "faction", sellAH = "blackwater", buy = 1000, sell = 30000,
        afterCut = 28500, cut = 0.05, profit = 27500, roi = 27.5, listed = 3, samples = 5, paired = 4, confidence = "high",
        trust = { level = "medium", score = 70, checks = {} } } } }
    end
    RSm.FavorRate = function() return { name = "Merchant's Favor", gold = 10 } end
    RSm.LearnRows = function() return { { itemID = 9401, status = "can", favor = 200, ah = 500000, profit = 10000 } } end
    Fm.Crates = function()
      return { { crateID = crateID, itemID = crateID, best = { itemID = 9301, qty = 5, name = "Fill" }, fill = 1000, cratePrice = 500, owned = 2, favor = 100, favorSource = "learned" } }
    end
    db.settings.planInvest, db.settings.planMinProfit, db.settings.planKindsOff, db.settings.planRisk = 1e9, 0, nil, nil
    A.Data.Changed(); dp:RefreshPlan(); tickSeconds(0.3); checkNoErrors("plan feeds")
    local P = A.Plan
    local function of(kind) for _, a in ipairs(pv.result.actions) do if a.kind == kind then return a end end end
    local cd, cr, fl = of("cooldown"), of("crates"), of("flips")
    check(cd ~= nil and cd.itemName == "Mooncloth on Aldric" and cd.target.char == who, "plan feeds: the ready cooldown should be one action named by recipe and character")
    check(not (function() for _, a in ipairs(pv.result.actions) do if a.itemID == 9202 then return true end end end)(), "plan feeds: a cooldown that is not ready gives no action")
    check(cr ~= nil and cr.qty == 2 and cr.itemID == crateID, "plan feeds: the crate fill should be one action for two crates, got " .. tostring(cr and cr.qty))
    check(fl ~= nil and fl.itemID == 9203 and fl.qty == 3 and fl.confidence == "medium" and fl.target.dir == "toBW",
      "plan feeds: the flip should be one action of the three units the cheap side lists, medium by its trust")
    for _, k in ipairs({ "cooldown", "crates", "flips" }) do
      local label = P.KINDS[k].chip .. " 1"
      check(pv.chips[k]:IsVisible() and visibleButton(label), "plan feeds: the " .. k .. " chip should show its count: " .. label)
    end
    -- a row opens its detail; the button names the tool and opens the right page
    local rowCD = rowWhere(function(d) return d.kind == "cooldown" end)
    check(rowCD ~= nil, "plan feeds: the cooldown row should be drawn")
    click(rowCD, "cooldown row"); tickSeconds(0.3)
    check(plain(pv.go:GetText()) == "Open in Crafts" and pv.go:IsEnabled(), "plan feeds: the cooldown's button should read Open in Crafts, got " .. plain(pv.go:GetText()))
    check(plain(pv.why:GetText()):find("Cooldown ready on " .. who, 1, true), "plan feeds: the detail should say why: " .. plain(pv.why:GetText()))
    checkDetail("cooldown", { "Market value", "Craft ", "post at" })
    click(pv.go, "cooldown: Open in Crafts"); tickSeconds(0.3)
    check(dp.mode == "crafts" and dp.cdOpen and dp.cooldowns.frame:IsShown(), "plan feeds: a cooldown action should open Crafts > Cooldowns, got mode " .. tostring(dp.mode))
    dp.cdOpen = nil; dp:SetMode("plan"); tickSeconds(0.3)
    local rowCr = rowWhere(function(d) return d.kind == "crates" end)
    check(rowCr ~= nil, "plan feeds: the crate row should be drawn")
    click(rowCr, "crate row"); tickSeconds(0.3)
    check(plain(pv.go:GetText()) == "Open in Crates" and pv.go:IsEnabled(), "plan feeds: the crate's button should read Open in Crates, got " .. plain(pv.go:GetText()))
    checkDetail("crates", { "The Favor is worth", "Fill 2 crates", "Level", "What the Favor buys" })
    click(pv.go, "crates: Open in Crates"); tickSeconds(0.3)
    check(dp.mode == "crates" and dp.cr.frame:IsShown(), "plan feeds: a crate action should open Crates, got mode " .. tostring(dp.mode))
    dp:SetMode("plan"); tickSeconds(0.3)
    local rowFl = rowWhere(function(d) return d.kind == "flips" end)
    check(rowFl ~= nil, "plan feeds: the flip row should be drawn")
    click(rowFl, "flip row"); tickSeconds(0.3)
    check(plain(pv.go:GetText()) == "Open in Sniper" and pv.go:IsEnabled(), "plan feeds: the flip's button should read Open in Sniper, got " .. plain(pv.go:GetText()))
    checkDetail("flips", { "Buy at ", "Sell at ", "Earlier scan,", "Buy 3 at" })
    click(pv.go, "flip: Open in Sniper"); tickSeconds(0.3)
    check(dp.mode == "snipe" and db.settings.sniperView == "flips" and dp.flist.frame:IsShown(), "plan feeds: a flip action should open Sniper > Flips, got mode " .. tostring(dp.mode))
    db.settings.sniperView = nil; dp:SetMode("plan"); tickSeconds(0.3)
    -- the chips filter them like any tool; the confidence floor hides the crate (a learned Favor is medium) under High
    click(visibleButton(P.KINDS.cooldown.chip .. " 1"), "cooldown chip off"); tickSeconds(0.3)
    check(db.settings.planKindsOff and db.settings.planKindsOff.cooldown and not of("cooldown") and pv.result.kinds.cooldown == 1,
      "plan feeds: the Cooldown chip off hides the action and keeps its count")
    click(visibleButton(P.KINDS.cooldown.chip .. " 1"), "cooldown chip on"); tickSeconds(0.3)
    check(of("cooldown") ~= nil, "plan feeds: the Cooldown chip on brings it back")
    db.settings.planRisk = "high"; dp:RefreshPlan(); tickSeconds(0.2)
    check(not of("cooldown") and not of("crates") and not of("flips") and pv.result.kinds.cooldown == nil and pv.result.kinds.crates == nil
      and pv.result.kinds.flips == nil, "plan feeds: High confidence hides all three and the chips count none")
    db.settings.planRisk = nil
    -- the Crafts or Recipe sources module off takes the chip away with the tool it reads
    M.Set("recipes", false); dp:RefreshPlan(); tickSeconds(0.2)
    check(not pv.chips.crates:IsShown() and pv.chips.cooldown:IsShown() and not of("crates"), "plan feeds: Recipe sources off: no Crates chip, no crate action")
    M.Set("recipes", true)
    M.Set("cooldowns", false); dp:RefreshPlan(); tickSeconds(0.2)
    check(not pv.chips.cooldown:IsShown() and not of("cooldown"), "plan feeds: Profession cooldown alerts off: no Cooldown chip, no action")
    DMq.Quality, CDm.Rows, RSm.FavorRate, RSm.LearnRows, Fm.Crates = kept.quality, kept.rows, kept.rate, kept.learn, kept.crates
    BW.Flips, db.candlesBW = kept.flips, kept.candlesBW
    db.settings.planInvest, db.settings.planMinProfit, db.settings.planKindsOff, db.settings.planRisk = kept.invest, kept.minP, kept.off, kept.risk
    for k, v in pairs(modKept) do M.Set(k, v) end
    A.Data.Changed(); dp:RefreshPlan(); tickSeconds(0.3); checkNoErrors("plan feeds done")
  end
  -- empty states
  local getMoney = GetMoney
  GetMoney = function() return 0 end; dp:RefreshPlan(); tickSeconds(0.2)
  check(#pv.rows == 0 and plain(pv.summary:GetText()) == "Type how much gold to invest.", "no amount: the summary should ask for one, got " .. plain(pv.summary:GetText()))
  GetMoney = getMoney
  M.Set("crafts", false); db.settings.planInvest = 1; dp:RefreshPlan(); tickSeconds(0.2)
  check(plain(pv.summary:GetText()):find("Nothing fits", 1, true) and plain(pv.summary:GetText()):find("The cheapest action costs", 1, true), "nothing fits: got " .. plain(pv.summary:GetText()))
  db.settings.planInvest = nil; M.Set("crafts", true)
  local deAction
  for _, a in ipairs(pv.result.actions) do if a.kind == "de" then deAction = a end end
  check(deAction ~= nil, "the plan should offer Buy to disenchant from the Disenchant deals")
  if deAction then
    local keptAction = pv.action
    pv:ShowDetail(deAction); checkDetail("disenchant", { "Materials sell for", "disenchant, post the materials", "Net of the" })
    pv:ShowDetail(keptAction)
    dp:PlanGo(deAction); tickSeconds(0.2)
    check(dp.mode == "de" and dp.de.frame:IsShown(), "a disenchant action should open the Disenchant tool")
    dp:SetMode("plan"); tickSeconds(0.2)
  end
  -- the dummy data's vendor deals make copper, under Plan's default 1g Min profit: set it to 0 to reach the Vendor routing
  local minProfit0 = db.settings.planMinProfit
  db.settings.planMinProfit = 0; dp:RefreshPlan(); tickSeconds(0.2)
  local vdAction
  for _, a in ipairs(pv.result.actions) do if a.kind == "vendor" then vdAction = a end end
  check(vdAction ~= nil, "the plan should offer Buy to vendor from the Vendor deals")
  if vdAction then
    local keptAction = pv.action
    pv:ShowDetail(vdAction); checkDetail("vendor", { "A vendor pays", "sell to a vendor", "A vendor always pays" })
    pv:ShowDetail(keptAction)
    dp:PlanGo(vdAction); tickSeconds(0.2)
    check(dp.mode == "vendor" and dp.vd.frame:IsShown(), "a vendor action should open the Vendor tool")
    dp:SetMode("plan"); tickSeconds(0.2)
  end
  db.settings.planMinProfit = minProfit0; dp:RefreshPlan(); tickSeconds(0.2)
  local offKept = {}
  for _, k in ipairs({ "sniper", "crafts", "disenchant", "vendor", "cooldowns", "crates" }) do offKept[k] = M.On(k); M.Set(k, false) end
  dp:RefreshPlan(); tickSeconds(0.2)
  check(#pv.rows == 0 and plain(pv.summary:GetText()) == "Plan uses Sniper, Crafts, Disenchant, Vendor, Cooldowns and Crates. Turn one on to start.", "all tools off: got " .. plain(pv.summary:GetText()))
  check(pv.modulesLink:IsShown(), "all tools off: the Settings > Modules link should show")
  do
    local before = view.page
    click(pv.modulesLink, "Plan Settings > Modules link"); tickSeconds(0.2)
    check(view.page == "settings" and view.pages.settings.section == "modules", "the Plan link should open Settings at Modules")
    view:SetPage(before); tickSeconds(0.2)
  end
  for k, v in pairs(offKept) do M.Set(k, v) end
  dp:RefreshPlan(); tickSeconds(0.2)
  check(#pv.rows > 0, "plan rows should come back with the tools")
  check(not pv.modulesLink:IsShown(), "the Settings > Modules link should hide once a tool is on")
  -- no scan: the banner's button opens Sniper
  if pv.banner:IsShown() then
    click(pv.bannerButton, "Open Sniper"); tickSeconds(0.3)
    check(db.settings.goldTab == "sniper" and dp.snipe:IsShown(), "the banner's Open Sniper should open Sniper")
    goTo("Goblinomics", "goldmaking"); click(visibleButton("Plan"), "Plan again"); tickSeconds(0.3)
  end
  -- export: one line per action, with what was left out
  check(dp:Export() and dp:Export():find("Left out", 1, true), "plan export empty")
  do -- the export's Profit and Return % are the plan's own (net of the chance to sell), as the page shows them (FAL-382)
    local Q = A.Query
    local realCSV, got = Q.CSV, nil
    Q.CSV = function(head, lines) got = lines; return realCSV(head, lines) end
    dp:Export(); Q.CSV = realCSV
    local a
    for _, r in ipairs(pv.rows) do if not r.divider then a = r; break end end
    local line = got and got[1]
    check(a and math.floor(a.net + 0.5) ~= math.floor(a.profit + 0.5), "the export test needs a plan row whose net is not its profit")
    check(a and line and line[6] == math.floor(a.net + 0.5), "plan export: Profit should be the net " .. tostring(a and math.floor(a.net + 0.5)) .. ", got " .. tostring(line and line[6]))
    check(a and line and line[7] == (a.ret and string.format("%.0f", a.ret * 100) or ""), "plan export: Return % should be the plan's return, got " .. tostring(line and line[7]))
  end
  -- panes at the default size, 820x470 with large text and 520x470: inside the page, none overlapping
  local Sk = A.UI.Skin
  local w0, h0 = win:GetSize()
  local function box(f) local l, b, w, h = f:GetRect(); return { l, b, l + w, b + h } end
  local function within(a, b) return a[1] >= b[1] - 1 and a[2] >= b[2] - 1 and a[3] <= b[3] + 1 and a[4] <= b[4] + 1 end
  local function apart(a, b) return a[3] <= b[1] + 1 or b[3] <= a[1] + 1 or a[4] <= b[2] + 1 or b[4] <= a[2] + 1 end
  for _, size in ipairs({ { w0, h0, 0 }, { 820, 470, 4 }, { 520, 470, 4 }, { 520, 470, 0 } }) do
    win:SetSize(size[1], size[2]); Sk.ApplyTextSize(size[3]); tickSeconds(0.3)
    local where = size[1] .. "x" .. size[2] .. " text +" .. size[3]
    checkNoErrors("plan panes " .. where)
    local page = box(dp.frame)
    local parts = { list = pv.list.frame, detail = pv.detail, invest = pv.box, quick = pv.quick, week = pv.week, summary = pv.bar }
    for name, f in pairs(parts) do check(within(box(f), page), "plan " .. where .. ": the " .. name .. " leaves the page") end
    check(apart(box(parts.list), box(parts.detail)), "plan " .. where .. ": the list and the detail panel overlap")
    check(apart(box(parts.invest), box(parts.quick)) and apart(box(parts.quick), box(parts.week)), "plan " .. where .. ": the invest box and the horizon buttons overlap")
    check(apart(box(parts.invest), box(parts.list)) and apart(box(parts.week), box(parts.list)) and apart(box(parts.summary), box(parts.list)), "plan " .. where .. ": the top row overlaps the list")
    check(apart(box(parts.summary), box(parts.detail)), "plan " .. where .. ": the summary overlaps the detail panel")
    if pv.banner:IsShown() then check(within(box(pv.banner), page) and apart(box(pv.banner), box(parts.list)), "plan " .. where .. ": the banner leaves the page or meets the list") end
    check(within(box(pv.go), box(pv.detail)), "plan " .. where .. ": the detail button leaves the detail panel")
    titleBarChecks(win, "plan " .. where)
  end
  Sk.ApplyTextSize(0); win:SetSize(w0, h0); tickSeconds(0.3)
  -- a row click only selects (the detail fills, the tool stays closed); only the detail's button opens it; a second click clears
  check(not pv.go:IsEnabled(), "nothing selected: the detail button should be disabled")
  local want = { hit = "sniper", pick = "sniper", craft = "crafts", de = "de", vendor = "vendor" }
  local prow = rowWhere(function(d) return d.kind ~= nil and d.target ~= nil end)
  check(prow, "plan has no action row to select")
  if prow then
    local act = prow._pgData
    local tab0 = db.settings.goldTab
    click(prow, "plan row"); tickSeconds(0.3)
    check(view.page == "goldmaking" and db.settings.goldTab == tab0 and dp.plan:IsShown(), "a plan row click must not navigate")
    check(pv.sel == act.key and pv.action and pv.action.key == act.key, "a plan row click did not select the action")
    check(pv.go:IsEnabled(), "a selected action should enable the detail button")
    check(plain(pv.title:GetText()):find(act.itemName, 1, true), "the detail does not show the selected item")
    check((pv.why:GetText() or "") ~= "", "the detail has no why line")
    -- FAL-471: the detail's text scrolls above its button, at the smallest window and the largest text too
    for _, size in ipairs({ { w0, h0, 0 }, { 820, 470, 4 } }) do
      win:SetSize(size[1], size[2]); Sk.ApplyTextSize(size[3]); tickSeconds(0.3)
      local where = size[1] .. "x" .. size[2] .. " text +" .. size[3]
      check(apart(box(pv.detailScroll), box(pv.go)) and within(box(pv.detailScroll), box(pv.detail)),
        "plan detail " .. where .. ": the text area meets the button or leaves the panel")
      -- every kind of action fills the panel without a cut, overlap or clipped line, whatever the window and text
      local shown, byKind = pv.action, {}
      for _, x in ipairs(pv.result.actions) do
        local k = x.kind .. tostring(x.source)
        byKind[k] = byKind[k] or x
      end
      for k, x in pairs(byKind) do pv:ShowDetail(x); checkDetail(k .. " " .. where) end
      pv:ShowDetail(shown)
    end
    Sk.ApplyTextSize(0); win:SetSize(w0, h0); tickSeconds(0.3)
    -- FAL-478: a row of several units shows the expected profit in all beside each; shrinking the window to the smallest
    -- with the largest text and growing it back re-measures every wrapped line to where a fresh panel puts it
    do
      local many, shown = nil, pv.action
      for _, x in ipairs(pv.result.actions) do if (x.qty or 1) > 1 then many = x; break end end
      check(many ~= nil, "plan detail: the plan has no row of several units")
      if many then
        local function lines()
          local out, top = {}, select(4, pv.body:GetRect()) + select(2, pv.body:GetRect())
          for _, r in ipairs(pv.body._regions) do
            if r.CanWordWrap and r:IsShown() and (r:GetText() or "") ~= "" then
              local l, b, w, h = r:GetRect()
              out[#out + 1] = string.format("%s|%d|%d|%d", plain(r:GetText()), math.floor(top - b - h + 0.5), math.floor(w + 0.5), math.floor(h + 0.5))
            end
          end
          table.sort(out)
          return table.concat(out, "\n"), out
        end
        pv:ShowDetail(many); tickSeconds(0.2)
        local before, list = lines()
        local each, total = false, false
        for _, s in ipairs(list) do
          if s:find("^Expected profit each|", 1) then each = true elseif s:find("^Expected profit|", 1) then total = true end
        end
        check(each and total, "plan detail: a row of " .. many.qty .. " units should show the expected profit each and in all")
        win:SetSize(820, 470); Sk.ApplyTextSize(4); tickSeconds(0.3)
        checkDetail("shrunk")
        win:SetSize(w0, h0); Sk.ApplyTextSize(0); tickSeconds(0.3)
        checkDetail("grown back")
        check(lines() == before, "plan detail: after shrinking and growing the window a line sits elsewhere or is another height:\n" .. before .. "\nnow:\n" .. lines())
        pv:ShowDetail(shown)
      end
    end
    pv:Refresh(); tickSeconds(0.2)
    check(pv.sel == act.key, "the selection did not survive a recompute")
    click(prow, "plan row again"); tickSeconds(0.3)
    check(pv.sel == nil and pv.action == nil and not pv.go:IsEnabled(), "clicking the selected action again should clear it")
    click(prow, "plan row (3)"); tickSeconds(0.3)
    click(pv.go, "plan detail button"); tickSeconds(0.3); checkNoErrors("plan go")
    check(view.page == "goldmaking" and db.settings.goldTab == want[act.target.kind], "the detail button opened '" .. tostring(db.settings.goldTab) .. "', wanted " .. tostring(want[act.target.kind]))
  end
  goTo("Goblinomics", "goldmaking")
  click(visibleButton("Plan"), "Plan back")
  check(dp.plan:IsShown(), "plan mode kept when the page comes back")
  click(visibleButton("Sniper"), "Sniper mode (after plan)")
  check(db.settings.goldTab == "sniper" and dp.snipe:IsShown() and not dp.plan:IsShown(), "the Sniper should come back after plan")
  click(visibleButton("Plan"), "Plan again")
  check(dp.plan:IsVisible(), "plan shown before /fal sniper")
  -- FAL-487: the Plan's (?) is a structured help: a gold title, a few headed sections and no line wider than the help width
  do
    local Sk = A.UI.Skin
    check(visible(dp.planView.help), "Plan: the (?) is shown")
    local hx, hy = dp.planView.help:GetCenter()
    PG.mouseMove(hx, PG.SH - hy); tickSeconds(0.3)
    check(PG.hover == dp.planView.help and visible(GameTooltip), "Plan: hovering the (?) shows its tooltip")
    local lines, headings, formulas, widest = GameTooltip._lines or {}, 0, 0, 0
    local function near(a, b) return math.abs(a - b) < 0.01 end
    local t1 = lines[1]
    check(t1 and near(t1.r, Sk.TIP.gold[1]) and near(t1.g, Sk.TIP.gold[2]) and near(t1.b, Sk.TIP.gold[3]), "Plan help: the title should be gold")
    for _, l in ipairs(lines) do
      local txt = plain(l.text)
      widest = math.max(widest, Sk.TipTextWidth(txt))
      if near(l.r, Sk.TIP.blue[1]) and near(l.g, Sk.TIP.blue[2]) and near(l.b, Sk.TIP.blue[3]) then headings = headings + 1 end
      if near(l.r, Sk.TIP.calc[1]) and near(l.g, Sk.TIP.calc[2]) and near(l.b, Sk.TIP.calc[3]) then formulas = formulas + 1 end
    end
    check(headings > 1, "Plan help: should have more than one section heading, got " .. headings)
    check(formulas >= 2, "Plan help: the Net and Return formulas should be coloured lines, got " .. formulas)
    check(widest <= Sk.HELP_WIDTH, "Plan help: a line is " .. widest .. "px wide, over the " .. Sk.HELP_WIDTH .. " limit")
    check(#lines >= 10, "Plan help: should be many short lines, got " .. #lines)
    PG.mouseMove(1, 1); tickSeconds(0.3)
    check(not visible(GameTooltip), "Plan help: moving off hides the tooltip")
  end
  PG.slash("/fal sniper"); tickSeconds(0.2)
  check(view.trade == "snipe" and db.settings.goldTab == "sniper" and dp.snipe:IsVisible() and not dp.plan:IsVisible(),
    "/fal sniper from Plan must select and show Sniper")
  -- FAL-346, FAL-486: the (?) comes and goes with its text; the bar buttons move with it at once, not on the next refresh
  local function rect(f) local l, b, w, h = f:GetRect(); return l and { l, b, l + w, b + h } end
  local function overlaps(a, b) return a[1] < b[3] - 1 and b[1] < a[3] - 1 and a[2] < b[4] - 1 and b[2] < a[4] - 1 end
  local barButtons = { dp.minProfitButton, dp.targetsButton, dp.learnButton, dp.cooldownsButton, dp.riskyButton }
  dp:SetInfo("")
  check(not dp.helpButton:IsShown(), "(?) hidden with no help text and no status")
  dp:SetInfo("First sentence. Second sentence.")
  check(visible(dp.helpButton), "(?) shown for a help text")
  local hr, shown = rect(dp.helpButton), 0
  for _, b in ipairs(barButtons) do
    if visible(b) then
      shown = shown + 1
      check(not overlaps(rect(b), hr), "Sniper bar: " .. tostring(textOf(b)) .. " overlaps (?)")
    end
  end
  check(shown > 0, "Sniper bar shows no buttons")
  check(helpTipOf(dp):find("First sentence. Second sentence.", 1, true), "the (?) tooltip should show the help text")
  -- FAL-486: the live status follows the help text in the tooltip, and goes with the counts
  dp:SetInfo({ title = "Tool", intro = "First sentence.", status = { "7 need a scan" } })
  check(helpTipOf(dp):find("First sentence.", 1, true) and helpTipOf(dp):find("7 need a scan", 1, true), "the (?) tooltip should show the status after the help: " .. helpTipOf(dp))
  dp:SetInfo({ title = "Tool", intro = "First sentence.", status = {} })
  check(not helpTipOf(dp):find("need a scan", 1, true), "the (?) tooltip should drop the status with the counts")
  dp:SetInfo("")
  dp:Refresh(); tickSeconds(0.2)
end

-- Goblinomics tab bar (AHL-101, FAL-290): Stats and Market as real tabs next to Plan; Activity opens without one, and the Ledger page's tiles fit
do
  local Sk = A.UI.Skin
  local function box(f) local l, b, w, h = f:GetRect(); return { l, b, l + w, b + h } end
  local function within(a, b) return a[1] >= b[1] - 1 and a[2] >= b[2] - 1 and a[3] <= b[3] + 1 and a[4] <= b[4] + 1 end
  local function apart(a, b) return a[3] <= b[1] + 1 or b[3] <= a[1] + 1 or a[4] <= b[2] + 1 or b[4] <= a[2] + 1 end
  A.Mode.Set(true); tickSeconds(0.2)
  goTo("Goblinomics", "goldmaking")
  click(visibleButton("Plan"), "Plan tab"); tickSeconds(0.4); checkNoErrors("plan tab")
  check((win.titleFS:GetText() or ""):find("Plan", 1, true), "the window title should name Plan, got " .. tostring(win.titleFS:GetText()))
  -- Stats and Market are tabs here, with the range dropdown and Filters
  for _, case in ipairs({ { "Stats", "stats" }, { "Market", "market" } }) do
    click(visibleButton("Plan"), "Plan"); tickSeconds(0.2)
    click(visibleButton(case[1]), case[1] .. " tab"); tickSeconds(0.4); checkNoErrors(case[1] .. " tab")
    check(A.Mode.Pro() and view.page == case[2] and view.pages[case[2]].frame:IsShown(), case[1] .. " tab did not open its page in Goblinomics")
    check(visible(view.filters), case[1] .. " tab: Filters should be shown")
    check(visible(view.rangeDrop), case[1] .. " tab: the range dropdown should be shown")
    check((win.titleFS:GetText() or ""):find(case[1], 1, true), case[1] .. " tab: the window title should name it")
  end
  -- the range is one dropdown named after it: every range in order, the pick is saved, never picked reads 7 days
  do
    local sset = A.DB.Get().settings
    local savedRange = sset.range
    sset.range = nil; view:Refresh()
    check(A.UI.Range() == "7d" and view.rangeDrop:GetText() == "7d", "a range never picked should read 7d in Goblinomics")
    local entries = openMenu(view.rangeDrop, "range dropdown")
    local got = {}
    for _, e in ipairs(entries) do got[#got + 1] = e.txt:GetText() end
    check(table.concat(got, ",") == "This session,Today,24 hours,Since weekly reset,7 days,30 days,90 days,All time",
      "range dropdown entries: " .. table.concat(got, ","))
    click(menuEntry(entries, "90 days"), "range dropdown 90 days"); tickSeconds(0.3); checkNoErrors("range dropdown 90 days")
    check(sset.range == "90d" and view.rangeDrop:GetText() == "90d", "the dropdown pick should be saved and shown")
    sset.range = savedRange; view:Refresh()
  end
  check(not view.tabs.ledger or not visible(view.tabs.ledger), "the Ledger tab must not show in Goblinomics")
  -- FAL-322: Activity is a Goblinomics tab right of Ledger; its tab is selected on the page, Filters and the range stay.
  click(view.tradeTabs.activity, "Goblinomics Activity tab"); tickSeconds(0.3); checkNoErrors("activity tab in Goblinomics")
  check(A.Mode.Pro() and view.page == "activity" and view.pages.activity.frame:IsShown(), "the Activity tab should open Activity in Goblinomics")
  check(view.trade == "activity" and view.tradeTabs.activity.selected, "the Activity tab should be selected on Activity")
  for k, tab in pairs(view.tradeTabs) do check(k == "activity" or not tab.selected, "trading tab " .. k .. " is selected on Activity") end
  check(visible(view.filters) and visible(view.rangeDrop), "Activity keeps Filters and the range in Goblinomics")
  check((win.titleFS:GetText() or ""):find("Activity", 1, true), "the title should name Activity")
  -- AHL-173: the switch keeps the page in both directions when both modes have a tab for it; Plan (Goblinomics only)
  -- goes to the Ledger page; the title names the mode
  for _, key in ipairs({ "ledger", "activity", "market", "bags", "stats", "settings" }) do
    A.Mode.Set(false); tickSeconds(0.2); A.UI.OpenPage(key); tickSeconds(0.2)
    A.Mode.Set(true); tickSeconds(0.3)
    check(view.page == key, key .. ": off -> on stays on the page, got " .. tostring(view.page))
    A.Mode.Set(false); tickSeconds(0.3)
    check(view.page == key, key .. ": on -> off stays on the page, got " .. tostring(view.page))
  end
  -- Turning off on Market must not restore the Ledger page that was open before switching on.
  A.UI.OpenPage("ledger"); A.Mode.Set(true); A.UI.OpenPage("market"); A.Mode.Set(false)
  check(view.page == "market", "Market -> off stays on Market even if another page was open before switching on")
  local w, h = win:GetSize()
  win:SetSize(840, 498)
  for _, skin in ipairs({ "blizzard", "stone", "terminal" }) do
    Sk.SetTheme(skin); Sk.ApplyTextSize(A.Settings.TextOffset({ textSize = "large" })); A.Mode.Set(true); tickSeconds(0.3)
    titleBarChecks(win, skin .. " 840x498 largest text")
    check(win.modePill and win.modePill:IsShown() and win.modePill.text:GetText() == "Goblinomics", skin .. ": the title bar shows the Goblinomics pill")
    A.Mode.Set(false); tickSeconds(0.3)
    check(not (win.modePill and win.modePill:IsShown()), skin .. ": no pill in Ledger mode")
  end
  Sk.SetTheme("stone"); Sk.ApplyTextSize(0); win:SetSize(w, h)
  view.gob:GetScript("OnEnter")(view.gob)
  local tip = tipText()
  check(tip:find("Your records stay the same", 1, true) and not tip:find("Bags tab", 1, true), "mode tooltip says records stay the same, not a Goblinomics-only Bags tab")
  view.gob:GetScript("OnLeave")(view.gob)
  A.UI.OpenPage("stats"); A.Mode.Set(true); view:SetTrade("plan"); tickSeconds(0.3)
  check(view.page == "goldmaking" and view.trade == "plan", "Plan is open before switching Goblinomics off")
  A.Mode.Set(false); tickSeconds(0.3)
  check(view.page == "ledger", "Plan -> off lands on the Ledger page, got " .. tostring(view.page))
  -- FAL-375, FAL-391: Crates is a Ledger-mode tab too, between Market and Bags, on the same page and tool as in Goblinomics;
  -- the mode switch keeps it in both directions, and the tab goes with the Crates module.
  do
    goTo("Ledger", "ledger")
    local tab = view.tabs.crates
    check(visible(tab), "Ledger mode: the Crates tab should show")
    check(tab and tab:GetLeft() > view.tabs.market:GetLeft() and tab:GetLeft() < view.tabs.bags:GetLeft(), "Ledger mode: Crates should sit between Market and Bags")
    click(tab, "Ledger mode Crates tab"); tickSeconds(0.3); checkNoErrors("Crates tab in Ledger mode")
    local gm = view.pages.goldmaking
    check(not A.Mode.Pro() and view.page == "goldmaking" and view.trade == "crates" and visible(gm.cr.frame), "the Ledger-mode Crates tab should open Crates")
    check(tab.selected and not view.tabs.ledger.selected and not view.tabs.market.selected, "the Crates tab should be the selected Ledger tab")
    check(not visible(view.rangeDrop), "Crates in Ledger mode: no date range, as in Goblinomics")
    check((win.titleFS:GetText() or ""):find("Crates", 1, true), "Crates in Ledger mode: the title should name Crates")
    click(view.gob, "Goblinomics on with Crates open"); tickSeconds(0.3); checkNoErrors("Crates: off -> on")
    check(A.Mode.Pro() and view.page == "goldmaking" and view.trade == "crates" and view.tradeTabs.crates.selected and visible(gm.cr.frame),
      "off -> on with Crates open should stay on Crates")
    click(view.gob, "Goblinomics off with Crates open"); tickSeconds(0.3); checkNoErrors("Crates: on -> off")
    check(not A.Mode.Pro() and view.page == "goldmaking" and view.trade == "crates" and tab.selected and visible(gm.cr.frame),
      "on -> off with Crates open should stay on Crates")
    A.UI.OpenPage("settings"); tickSeconds(0.2); view:CloseSettings(); tickSeconds(0.2)
    check(view.page == "goldmaking" and view.trade == "crates", "closing Settings should go back to Crates in Ledger mode")
    A.Modules.Set("crates", false); tickSeconds(0.3)
    check(not visible(tab) and view.page ~= "goldmaking", "Crates module off: the Ledger-mode tab goes and the page hands over")
    view:SetTrade("crates"); tickSeconds(0.2)
    check(view.page ~= "goldmaking", "Crates module off: the Ledger-mode Crates destination should not open")
    A.Modules.Set("crates", true); tickSeconds(0.3)
    check(visible(tab), "Crates module on: the Ledger-mode tab returns")
    -- a Goblinomics-only tool never opens in Ledger mode
    A.Mode.Set(true); view:SetTrade("snipe"); A.Mode.Set(false); tickSeconds(0.3)
    check(view.page == "ledger", "Sniper -> off lands on the Ledger page, got " .. tostring(view.page))
    A.UI.OpenPage("goldmaking"); tickSeconds(0.2)
    check(view.page == "ledger", "Ledger mode should not open the Goldmaking page on Sniper")
    -- the Ledger tabs fold into More when the row runs out of room
    local inset0 = view.navInset or 0
    view:SetNavInset(inset0 + 560); tickSeconds(0.3)
    local flow = view.ledgerFlow
    check(visible(flow.more) and #flow.hidden > 0, "a narrow Ledger tab row should fold into More")
    local folded
    for _, it in ipairs(flow.hidden) do if it.entry.key == "crates" then folded = it end end
    check(folded and not visible(tab), "Crates should be folded into More")
    if folded then
      click(menuEntry(openMenu(flow.more, "Ledger More menu"), folded.label), "Ledger More > Crates"); tickSeconds(0.3)
      check(view.page == "goldmaking" and view.trade == "crates", "More > Crates should open Crates")
    end
    view:SetNavInset(inset0); tickSeconds(0.3)
    check(visible(tab) and not visible(flow.more), "the Ledger tabs should return at normal width")
    checkNoErrors("Crates in Ledger mode")
  end
  A.Mode.Set(true); tickSeconds(0.3)
  A.UI.OpenPage("ledger"); tickSeconds(0.2)

  -- Ledger mode: the Ledger page's tiles fit wide and narrow, normal and large text, three skins
  local lp = view.pages.ledger
  local w0, h0 = win:GetSize()
  for _, skin in ipairs({ "blizzard", "stone", "terminal" }) do
    Sk.SetTheme(skin)
    for _, size in ipairs({ { 960, 588 }, { 520, 470 } }) do
      for _, text in ipairs({ 0, 4 }) do
        win:SetSize(size[1], size[2]); Sk.ApplyTextSize(text); tickSeconds(0.4)
        local where = skin .. " " .. size[1] .. "x" .. size[2] .. " text +" .. text
        checkNoErrors("plan tab " .. where)
        titleBarChecks(win, "plan tab " .. where)
        A.Mode.Set(false); tickSeconds(0.3)
        goTo("Ledger", "ledger")
        local lrow = {}
        for _, t in ipairs(lp.tiles) do lrow[#lrow + 1] = box(t) end
        for i = 1, #lrow do
          check(within(lrow[i], box(lp.frame)), "ledger " .. where .. ": tile " .. i .. " leaves the page")
          if i > 1 then check(apart(lrow[i - 1], lrow[i]), "ledger " .. where .. ": tiles overlap") end
        end
        -- the profit curve's title never runs into its total; a tile row that fits gives every tile its value's width
        local cp = lp.panels[2]
        if (cp.total:GetText() or "") ~= "" then
          check(box(cp.title)[3] <= box(cp.total)[1] + 1, "ledger " .. where .. ": the profit curve title runs into its total")
        end
        local need, avail = 0, lrow[#lrow][3] - lrow[1][1] - (lrow[2][1] - lrow[1][3]) * (#lrow - 1)
        for _, t in ipairs(lp.tiles) do need = need + t:MinWidth() end
        if need <= avail then
          for i, t in ipairs(lp.tiles) do check(lrow[i][3] >= t:MinWidth() - 1, "ledger " .. where .. ": tile " .. i .. " is narrower than its value needs") end
        end
        A.Mode.Set(true); tickSeconds(0.3)
        check(view.page == "ledger" and view.trade == "ledger", "ledger " .. where .. ": the mode switch should land on the Ledger page")
      end
    end
  end
  Sk.ApplyTextSize(0); Sk.SetTheme("stone"); win:SetSize(w0, h0); tickSeconds(0.3)
  click(visibleButton("Sniper"), "Sniper after Plan"); tickSeconds(0.2)
end

-- Sniper > Disenchant (AHL-64): gear by profit if disenchanted; a row click searches (AH open) or lists it
do
  goTo("Goblinomics", "goldmaking")
  click(visibleButton("Disenchant"), "Disenchant mode")
  tickSeconds(0.4); checkNoErrors("disenchant mode")
  local de = dp.de
  check(A.DB.Get().settings.goldTab == "de", "disenchant mode not saved")
  check(de.frame:IsShown() and not dp.clist.frame:IsShown() and not dp.snipe:IsShown(), "only the disenchant list should show")
  check(#de.rows >= 3, "disenchant mode has too few rows from the dummy gear: " .. #de.rows)
  local sword
  for _, r in ipairs(de.rows) do if r.itemID == 15210 then sword = r end end
  check(sword and sword.profit > 0 and sword.source == "estimate", "the cheap green weapon should be a profitable estimate row")
  check(de.rows[1].profit >= de.rows[#de.rows].profit, "disenchant rows not ranked by profit")
  local t = visibleTexts()
  check(t:find("DE VALUE", 1, true) and t:find("YIELD", 1, true) and t:find("Raider Shortsword", 1, true) and t:find("estimate", 1, true), "disenchant list not drawn")
  -- every visible frame of the list stays inside the page
  local fl, fb, fw, fh = dp.frame:GetRect()
  for _, e in ipairs(PG.frameOrder()) do
    local fr = e.f
    local p = fr:IsVisible() and fr:GetParent()
    local inList = false
    while p and p ~= de.frame do
      if p == de.list.scrollBox then inList = true end -- rows scrolled out of view may sit outside the page
      p = p:GetParent()
    end
    if p and not inList then
      local l, b2, w, h = fr:GetRect()
      if l and w and w > 0 and h and h > 0 then
        check(b2 >= fb - 1 and l >= fl - 1 and l + w <= fl + fw + 1 and b2 + h <= fb + fh + 1,
          string.format("disenchant list has a frame outside the page: %.0f,%.0f,%.0f,%.0f", l, b2, w, h))
      end
    end
  end
  -- hover: the materials with their chances
  local srow = rowWhere(function(d) return d.itemID == 15210 and d.de ~= nil end)
  check(srow, "no row frame for the green weapon")
  if srow then
    srow:GetScript("OnEnter")(srow)
    local lines = {}
    for _, l in ipairs(GameTooltip._lines or {}) do lines[#lines + 1] = (l.text or "") .. " " .. (l.right or "") end
    local tt = table.concat(lines, "\n")
    check(tt:find("Lesser Astral Essence: 75.0%", 1, true) and tt:find("Strange Dust: 15.0%", 1, true), "row tooltip lacks the material chances: " .. tt)
    check(tt:find("estimate", 1, true) and tt:find("Ledger Shopping list", 1, true), "row tooltip lacks the yield source or the click hint")
    GameTooltip:Hide()
    -- FAL-480: a click peeks at the item (the market helper drawer) and adds nothing to the shopping list
    PG.data.shoppingLists["(FAL) Disenchant"] = nil
    local deWin = A.UI.GetWindow()
    local dePage = view.page
    click(srow, "disenchant row (peek)"); tickSeconds(0.2); checkNoErrors("disenchant peek")
    check(view.page == dePage and deWin.peek and deWin.peek.frame:IsVisible() and deWin.peek:Key() == "15210", "a click on a Disenchant row should peek at the item")
    check(PG.data.shoppingLists["(FAL) Disenchant"] == nil, "a click on a Disenchant row must not add it to the shopping list")
    deWin.peek:Close()
    -- AH closed: Shift-click puts the item on the shopping list (a right-click is the item menu)
    local chat0 = #PG.chat
    shiftClick(srow, "disenchant row"); tickSeconds(0.2); checkNoErrors("disenchant list")
    check(not (PG.menu and PG.menu:IsShown()) and not deWin.peek.frame:IsShown() and view.page == dePage, "Shift-click on a Disenchant row should neither open the menu nor the peek")
    local l = PG.data.shoppingLists["(FAL) Disenchant"]
    check(l and #l == 1 and l[1]:find("Raider Shortsword", 1, true) and l[1]:find(";" .. sword.de .. ";", 1, true), "Shift-click did not put the item on the shopping list")
    check(table.concat(PG.chat, "\n", chat0 + 1):find("Added Raider Shortsword", 1, true), "shopping list result not in chat")
    -- FAL-321: a right-click opens the item menu and leaves the deal's own shopping list alone
    PG.data.shoppingLists["(FAL) Disenchant"] = nil
    checkItemMenu(srow, "Disenchant row", 15210, {})
    check(PG.data.shoppingLists["(FAL) Disenchant"] == nil and de.frame:IsShown(), "a plain right-click on a Disenchant row must not add it to the shopping list")
  end
  -- AH open: Shift-click still puts the item on the shopping list, sends no Sniper search and stays on Disenchant
  local api, sent = C_AuctionHouse, {}
  local realSend = api.SendSearchQuery
  api.SendSearchQuery = function(key, ...) sent[#sent + 1] = key.itemID; return realSend(key, ...) end
  PG.fireEvent("AUCTION_HOUSE_SHOW"); tickSeconds(0.2)
  click(visibleButton("Disenchant"), "Disenchant mode (AH open)"); tickSeconds(0.2)
  local goldTab = A.DB.Get().settings.goldTab
  PG.data.shoppingLists["(FAL) Disenchant"] = nil
  srow = rowWhere(function(d) return d.itemID == 15210 and d.de ~= nil end)
  check(srow, "no row frame for the green weapon (AH open)")
  if srow then
    chat0 = #PG.chat
    shiftClick(srow, "disenchant row (AH open)"); tickSeconds(0.2); checkNoErrors("disenchant list (AH open)")
    local l = PG.data.shoppingLists["(FAL) Disenchant"]
    check(l and #l == 1 and l[1]:find("Raider Shortsword", 1, true), "AH open: Shift-click did not put the item on the shopping list")
    check(#sent == 0, "AH open: the add should send no Sniper search")
    check(A.DB.Get().settings.goldTab == goldTab and not dp.snipe:IsShown() and de.frame:IsShown(), "AH open: the add should stay on Disenchant")
    check(table.concat(PG.chat, "\n", chat0 + 1):find("Added Raider Shortsword", 1, true), "AH open: shopping list result not in chat")
    PG.ensureAH(); local wasOpen = A.UI.AHOpen(); AuctionHouseFrame:Show()
    checkItemMenu(srow, "Disenchant row (AH open)", 15210, {})
    -- an add made while the AH is open writes nothing to Auctionator, before or after the AH closes
    local v1 = Auctionator.API.v1
    local create, made = v1.CreateShoppingList, 0
    v1.CreateShoppingList = function(c, n, sp) made = made + 1; return create(c, n, sp) end
    pickEntry(srow, "Disenchant row (AH open, then closed)", "Add to Ledger Shopping list"); tickSeconds(0.2)
    check(A.Shopping.Has(A.DB.Get(), 15210) and made == 0 and not PG.data.shoppingLists["Ledger Shopping"], "AH open: the add stays on the Ledger's list")
    AuctionHouseFrame:Hide(); PG.fireEvent("AUCTION_HOUSE_CLOSED") -- the playground's AH frame fires no events itself
    PG.tick(0.1) -- one frame
    check(made == 0 and not PG.data.shoppingLists["Ledger Shopping"], "after the AH closed nothing is written to Auctionator either (" .. made .. " creations)")
    v1.CreateShoppingList = create
    A.Shopping.Remove(A.DB.Get(), 15210)
    if wasOpen then AuctionHouseFrame:Show(); PG.fireEvent("AUCTION_HOUSE_SHOW"); tickSeconds(0.2) end
  end
  api.SendSearchQuery = realSend
  PG.fireEvent("AUCTION_HOUSE_CLOSED"); tickSeconds(0.2)
  shiftKeepsMarketClosed(rowWhere(function(d) return d.itemID == 15210 and d.de ~= nil end), "disenchant row")
  goTo("Disenchant", "goldmaking")
  click(visibleButton("Disenchant"), "Disenchant mode (export)"); tickSeconds(0.2)
  check(dp:Export() and dp:Export():find("DE value", 1, true) and dp:Export():find("Raider Shortsword", 1, true), "disenchant export empty")
  -- every deal under Min profit: the empty list names the floor on a second line (FAL-399)
  do
    local st = A.DB.Get().settings
    st.dealMinProfit = 1000000000; A.DEDeals.ResetCache(); A.Data.Changed(); tickSeconds(0.4); tickWalks(); dp:Refresh()
    local want = "\n" .. A.L["Current min profit: %s"]:format(A.Util.CoinsShort(1000000000))
    check(#de.rows == 0 and (de.list.empty:GetText() or ""):find(want, 1, true) ~= nil,
      "the Disenchant list emptied by Min profit should show the current min profit on a second line: " .. tostring(de.list.empty:GetText()))
    st.dealMinProfit = nil; A.DEDeals.ResetCache(); A.Data.Changed(); tickSeconds(0.4); tickWalks(); dp:Refresh()
    check(#de.rows >= 3 and not (de.list.empty:GetText() or ""):find("Current min profit", 1, true), "Min profit off should bring the Disenchant rows back and drop the second line")
  end
  expectFooter("Disenchant", de.rows, "profit", nil, de.list, de.stats.rows)
  -- FAL-344: a listing last seen over a day ago is gone (an auction runs 24 h at most): no row, and the info line says
  -- there is not enough data for it
  do
    local H, DM = A.History, A.DealMath
    local realAge, realKeyAge = H.AuctionAge, DM.KeyAge
    H.AuctionAge = function(id, ...) if id == 15210 then return 3 end return realAge(id, ...) end
    DM.KeyAge = function(key, ...) if key:match("^g[r]?:15210:") then return 3 end return realKeyAge(key, ...) end
    A.DEDeals.ResetCache(); A.Data.Changed()
    click(visibleButton("Disenchant"), "Disenchant mode (old listing)"); tickSeconds(0.2); tickWalks()
    local shown = false
    for _, r in ipairs(de.rows) do if r.itemID == 15210 then shown = true end end
    check(not shown and (de.stats.stale or 0) >= 1, "a listing last seen 3 days ago should be no disenchant row")
    local tip = helpTipOf(dp)
    check(tip:find("1 no data: 1 old", 1, true),
      "the disenchant (?) should say there is not enough data for the old listing: " .. tip)
    H.AuctionAge, DM.KeyAge = realAge, realKeyAge
    A.DEDeals.ResetCache(); A.Data.Changed()
    click(visibleButton("Disenchant"), "Disenchant mode (listing seen again)"); tickSeconds(0.2); tickWalks()
    shown = false
    for _, r in ipairs(de.rows) do if r.itemID == 15210 then shown = true end end
    check(shown, "the listing seen again is a row again")
  end
  -- an item the client has not loaded yet: counted as loading, its row appears once the item arrives
  local realInfo = C_Item.GetItemInfo
  C_Item.GetItemInfo = function(id, ...) if id == 15210 then return nil end return realInfo(id, ...) end
  A.DEDeals.ResetCache(); A.Data.Changed()
  click(visibleButton("Disenchant"), "Disenchant mode (item not loaded)"); tickSeconds(0.2); tickWalks()
  local function hasSword() for _, r in ipairs(de.rows) do if r.itemID == 15210 then return true end end return false end
  check(not hasSword(), "an unloaded item should have no row yet")
  check(dp:HelpText():find("Loading 1…", 1, true), "the (?) should count the item still loading")
  check((de.list.empty:GetText() or ""):find("^Loading item info %(1 left%)"), "while items load the empty text says loading, not No deals: " .. tostring(de.list.empty:GetText()))
  C_Item.GetItemInfo = realInfo
  PG.fireEvent("GET_ITEM_INFO_RECEIVED", 15210, true); tickSeconds(0.75); tickWalks(); checkNoErrors("disenchant item arrived")
  check(hasSword(), "the disenchant list should refresh when the item arrives")
  check(visibleTexts():find("Raider Shortsword", 1, true) and not dp:HelpText():find("Loading", 1, true), "the arrived item is not drawn")
  check(not (de.list.empty:GetText() or ""):find("Loading", 1, true), "the loading text goes once nothing is loading")
  -- a walk that keeps failing (FAL-265): the page walks again on its own until the walk is given up (DD.MAX_FAILS walks),
  -- then says so, with the last rows when it has them, never "Looking through..."; only the first refresh is by hand
  do
    local DD, H = A.DEDeals, A.History
    local realKeys, realLog, realTTL = H.Keys, A.UI.LogOnce, DD.TTL
    local walks = 0
    local function fault(iterator)
      H.Keys = function()
        walks = walks + 1
        if iterator then return function() error("iterator fault") end end
        error("keys fault")
      end
    end
    A.UI.LogOnce = function() end
    click(visibleButton("Disenchant"), "Disenchant mode (failing walks)"); tickSeconds(0.2)
    check(#de.rows >= 3, "failing walks: the list starts with rows")
    local rowsBefore = #de.rows
    DD.TTL = 0 -- every Auctionator update may walk again
    fault(false)
    H.Bump()
    de:Refresh(); tickSeconds(1)
    local info = dp:HelpText()
    check(walks == DD.MAX_FAILS, "failing walks: the page walked " .. DD.MAX_FAILS .. " times on its own, not " .. walks)
    check(#de.rows == rowsBefore and de.stats.failed and not de.stats.pending, "failing walks: the last rows stay with st.failed")
    check(info:find(DD.STALE, 1, true) and not info:find("Looking through", 1, true), "failing walks: the (?) has the note, not Looking through: " .. info)
    tickSeconds(1)
    check(walks == DD.MAX_FAILS, "failing walks: no walk after the give-up (" .. walks .. ")")
    DD.TTL = realTTL
    DD.ResetCache(); walks = 0
    fault(true) -- the fault inside the walk's key copy
    de:Refresh(); tickSeconds(1)
    info = dp:HelpText()
    check(walks == 2 * DD.MAX_FAILS, "failing walks: three walks, each copying the keys twice, not " .. walks .. " copies")
    check(#de.rows == 0 and de.stats.failed and (de.list.empty:GetText() or "") == DD.FAILED, "failing walks: no rows, the empty text is the error: " .. tostring(de.list.empty:GetText()))
    check(info:find(DD.FAILED, 1, true) and info:find("Couldn't read Auctionator", 1, true) and not info:find("Looking through", 1, true), "failing walks: the (?) has the error, not Looking through: " .. info)
    -- the vendor page, the same
    click(visibleButton("Vendor"), "Vendor mode (failing walks)"); tickSeconds(0.2)
    A.VendorDeals.ResetCache(); walks = 0
    local vd = dp.vd
    vd:Refresh(); tickSeconds(1)
    info = dp:HelpText()
    check(walks == 2 * DD.MAX_FAILS, "failing walks: the vendor page walked three times on its own (" .. walks .. " copies)")
    check(vd.stats.failed and not vd.stats.pending and (vd.list.empty:GetText() or "") == DD.FAILED, "failing walks: the vendor page says it failed: " .. tostring(vd.list.empty:GetText()))
    check(info:find(DD.FAILED, 1, true) and info:find("Couldn't read Auctionator", 1, true) and not info:find("Looking through", 1, true), "failing walks: the vendor (?) has the error: " .. info)
    H.Keys, A.UI.LogOnce = realKeys, realLog
    A.VendorDeals.ResetCache(); DD.ResetCache(); A.Data.Changed()
    click(visibleButton("Disenchant"), "Disenchant mode (walks fixed)"); tickSeconds(0.4); tickWalks()
    check(#de.rows >= 3 and not de.stats.failed, "failing walks: after a reset the walk shows the rows again")
    -- the header counts every deal, not just the DD.LIMIT rows kept: "N deals" with N above the rows shown
    local all = #de.rows
    local realLimit = DD.LIMIT
    DD.LIMIT = 2; DD.ResetCache(); A.Data.Changed()
    click(visibleButton("Disenchant"), "Disenchant mode (limit 2)"); tickSeconds(0.4); tickWalks()
    local want = ("%d deals"):format(all)
    check(#de.rows == 2 and all > 2, "limit 2: the list keeps 2 of " .. all .. " rows, not " .. #de.rows)
    check((dp.infoFull or ""):find(want, 1, true) and not (dp.infoSpec and table.concat(dp.infoSpec.status or {}, " "):find("deals", 1, true)),
      "limit 2: the help should read '" .. want .. "' and the status count no deals: " .. dp:HelpText())
    expectFooter("Disenchant (limit 2)", de.rows, "profit", nil, de.list, all)
    DD.LIMIT = realLimit; DD.ResetCache(); A.Data.Changed()
    click(visibleButton("Disenchant"), "Disenchant mode (limit back)"); tickSeconds(0.4); tickWalks()
  end
  click(visibleButton("Sniper"), "Sniper mode (after disenchant)"); tickSeconds(0.2); checkNoErrors("sniper after disenchant")
end

-- Sniper > Vendor (AHL-74): items under the vendor price; the vendor price is stubbed on every item (the
-- dummy client data has none), so every priced item is an under-vendor row. A row click lists it (AH
-- closed) or searches it (AH open).
do
  goTo("Goblinomics", "goldmaking")
  local VD = A.VendorDeals
  local realInfo = C_Item.GetItemInfo
  C_Item.GetItemInfo = function(id, ...)
    local n, l, q, il, e1, e2, e3, e4, e5, e6, _, cls = realInfo(id, ...)
    if not n then return nil end
    return n, l, q, il, e1, e2, e3, e4, e5, e6, 1000000000, cls
  end
  VD.ResetCache(); A.Data.Changed()
  click(visibleButton("Vendor"), "Vendor mode")
  tickSeconds(0.4); tickWalks(); checkNoErrors("vendor mode")
  local vd = dp.vd
  check(A.DB.Get().settings.goldTab == "vendor", "vendor mode not saved")
  check(vd.frame:IsShown() and not dp.de.frame:IsShown() and not dp.snipe:IsShown(), "only the vendor list should show")
  check(#vd.rows >= 1, "vendor mode has no rows from the dummy items")
  check(vd.rows[1].profit >= vd.rows[#vd.rows].profit, "vendor rows not ranked by profit")
  check(visible(dp.createButton), "the create button should show in vendor mode")
  local t = visibleTexts()
  check(t:find("VENDOR", 1, true) and t:find("under vendor", 1, true), "vendor list not drawn")
  local top = vd.rows[1]
  local frow = rowWhere(function(d) return d.itemID == top.itemID end)
  check(frow, "no row frame for the top vendor row")
  PG.data.shoppingLists[VD.LIST_NAME] = nil
  peekOpens(frow, top.itemID, "vendor row")
  check(PG.data.shoppingLists[VD.LIST_NAME] == nil, "a click on a vendor row must not add it to the shopping list")
  shiftClick(frow, "vendor row (AH closed)"); tickSeconds(0.2); checkNoErrors("vendor list")
  local l = PG.data.shoppingLists[VD.LIST_NAME]
  check(l and #l == 1 and l[1]:find(top.name, 1, true), "Shift-click did not put the item on the vendor shopping list")
  local api, sent = C_AuctionHouse, {}
  local realSend = api.SendSearchQuery
  api.SendSearchQuery = function(key, ...) sent[#sent + 1] = key.itemID; return realSend(key, ...) end
  PG.fireEvent("AUCTION_HOUSE_SHOW"); tickSeconds(0.2)
  click(visibleButton("Vendor"), "Vendor mode (AH open)"); tickSeconds(0.2)
  frow = rowWhere(function(d) return d.itemID == top.itemID end)
  PG.data.shoppingLists[VD.LIST_NAME] = nil
  shiftClick(frow, "vendor row (AH open)"); tickSeconds(0.2); checkNoErrors("vendor list (AH open)")
  l = PG.data.shoppingLists[VD.LIST_NAME]
  check(l and #l == 1 and l[1]:find(top.name, 1, true), "AH open: vendor row click did not put the item on the shopping list")
  check(#sent == 0, "AH open: vendor row click should send no Sniper search")
  check(A.DB.Get().settings.goldTab == "vendor" and not dp.snipe:IsShown() and vd.frame:IsShown(), "AH open: vendor row click should stay on Vendor")
  api.SendSearchQuery = realSend
  PG.fireEvent("AUCTION_HOUSE_CLOSED"); tickSeconds(0.2)
  click(visibleButton("Vendor"), "Vendor mode (export)"); tickSeconds(0.2)
  check(dp:Export() and dp:Export():find("Vendor price", 1, true) and dp:Export():find(top.name, 1, true), "vendor export empty")
  -- FAL-344: a listing last seen over a day ago is gone: no row, the info line says there is not enough data for it
  do
    local H, DM = A.History, A.DealMath
    local realAge, realKeyAge = H.AuctionAge, DM.KeyAge
    H.AuctionAge = function(id, ...) if id == top.itemID then return 3 end return realAge(id, ...) end
    DM.KeyAge = function(key, ...) if key:match("^g[r]?:" .. top.itemID .. ":") then return 3 end return realKeyAge(key, ...) end
    VD.ResetCache(); A.Data.Changed()
    click(visibleButton("Vendor"), "Vendor mode (old listing)"); tickSeconds(0.4); tickWalks()
    local shown = false
    for _, r in ipairs(vd.rows) do if r.itemID == top.itemID then shown = true end end
    check(not shown and (vd.stats.stale or 0) >= 1, "a vendor listing last seen 3 days ago should be no row")
    local tip = helpTipOf(dp)
    check(tip:find("1 need a scan", 1, true),
      "the vendor (?) should say there is not enough data for the old listing: " .. tip)
    check(not dp.info, "no info line on the bar")
    H.AuctionAge, DM.KeyAge = realAge, realKeyAge
    VD.ResetCache(); A.Data.Changed()
    click(visibleButton("Vendor"), "Vendor mode (listing seen again)"); tickSeconds(0.4); tickWalks()
  end
  -- Craft for vendor (AHL-67): the second section lists recipes that pay off at a vendor; a row click puts the
  -- materials, up to their break-even prices, on its own shopping list
  click(visibleButton("Craft for vendor"), "Craft for vendor section"); tickSeconds(0.4); checkNoErrors("craft for vendor")
  check(vd:Craft() and vd.craftList.frame:IsShown() and not vd.list.frame:IsShown(), "the craft section should replace the deals list")
  check(A.DB.Get().settings.vendorView == "craft" or A.UI.Settings().vendorView == "craft", "the section is not kept")
  check(#vd.craftRows >= 1, "craft for vendor has no rows from the dummy recipes")
  check(visibleTexts():find("VENDOR PAYS", 1, true) and visibleTexts():find("BUY, UP TO", 1, true), "craft for vendor headers not drawn")
  check(dp:Export() and dp:Export():find("Vendor pays", 1, true), "craft for vendor export empty")
  expectFooter("Craft for vendor", vd.craftRows, "profit", nil, vd.craftList, vd.craftStats.seen)
  local crow = rowWhere(function(d) return d.materials ~= nil end)
  check(crow, "no row frame for a craft deal")
  PG.data.shoppingLists[VD.CRAFT_LIST_NAME] = nil
  peekOpens(crow, crow.data.itemID, "craft deal row")
  check(PG.data.shoppingLists[VD.CRAFT_LIST_NAME] == nil, "a click on a craft deal row must not add its materials to the shopping list")
  shiftClick(crow, "craft deal row"); tickSeconds(0.2); checkNoErrors("craft deal list")
  local cl = PG.data.shoppingLists[VD.CRAFT_LIST_NAME]
  check(cl and #cl >= 1, "a craft deal Shift-click did not put its materials on the shopping list")
  check(#vd:Specs() > 0 and vd:ListName() == VD.CRAFT_LIST_NAME, "the create button should list the craft deals' materials")
  click(visibleButton("Under the vendor price"), "back to vendor deals"); tickSeconds(0.2)
  check(not vd:Craft() and vd.list.frame:IsShown() and not vd.craftList.frame:IsShown(), "the deals list should come back")
  expectFooter("Vendor", vd.rows, "profit", nil, vd.list, vd.stats.under + vd.stats.use)
  -- every deal under Min profit: both empty lists name the floor on a second line (FAL-399)
  do
    local st = A.DB.Get().settings
    local want = "\n" .. A.L["Current min profit: %s"]:format(A.Util.CoinsShort(1000000000))
    st.dealMinProfit = 1000000000; VD.ResetCache(); A.Data.Changed(); tickSeconds(0.4); tickWalks(); dp:Refresh()
    check(#vd.rows == 0 and (vd.list.empty:GetText() or ""):find(want, 1, true) ~= nil,
      "the Vendor deals list emptied by Min profit should show the current min profit on a second line: " .. tostring(vd.list.empty:GetText()))
    click(visibleButton("Craft for vendor"), "Craft for vendor (min profit)"); tickSeconds(0.4); tickWalks(); dp:Refresh()
    check(#vd.craftRows == 0 and (vd.craftList.empty:GetText() or ""):find(want, 1, true) ~= nil,
      "the Craft for vendor list emptied by Min profit should show the current min profit on a second line: " .. tostring(vd.craftList.empty:GetText()))
    st.dealMinProfit = nil; VD.ResetCache(); A.Data.Changed(); tickSeconds(0.4); tickWalks(); dp:Refresh()
    check(#vd.craftRows >= 1 and not (vd.craftList.empty:GetText() or ""):find("Current min profit", 1, true), "Min profit off should bring the craft rows back and drop the second line")
    click(visibleButton("Under the vendor price"), "back to vendor deals (min profit)"); tickSeconds(0.3); tickWalks()
    check(#vd.rows >= 1 and not (vd.list.empty:GetText() or ""):find("Current min profit", 1, true), "Min profit off should bring the vendor rows back and drop the second line")
  end
  -- Shift-click on a vendor deal and a craft-for-vendor row does not open Market
  shiftKeepsMarketClosed(rowWhere(function(d) return d.itemID == top.itemID and d.materials == nil end), "vendor row")
  goTo("Vendor", "goldmaking")
  click(visibleButton("Craft for vendor"), "Craft for vendor (shift)"); tickSeconds(0.25)
  shiftKeepsMarketClosed(rowWhere(function(d) return d.materials ~= nil end), "craft for vendor row")
  goTo("Vendor", "goldmaking")
  click(visibleButton("Under the vendor price"), "back to vendor deals (shift)"); tickSeconds(0.25)
  check(not vd:Craft() and vd.list.frame:IsShown(), "the deals list should be back after the shift-clicks")
  do -- items the client has not loaded: the lists say loading, not "No ... deals"
    local stubbed = C_Item.GetItemInfo
    C_Item.GetItemInfo = function() return nil end
    VD.ResetCache(); A.Data.Changed(); tickSeconds(0.3)
    click(visibleButton("Craft for vendor"), "Craft for vendor (unloaded)"); tickSeconds(0.3); tickWalks()
    check((vd.craftList.empty:GetText() or ""):find("^Loading item info"), "craft for vendor: the empty text should say loading, got " .. tostring(vd.craftList.empty:GetText()))
    click(visibleButton("Under the vendor price"), "Under the vendor price (unloaded)"); tickSeconds(0.3); tickWalks()
    check((vd.list.empty:GetText() or ""):find("^Loading item info"), "vendor deals: the empty text should say loading, got " .. tostring(vd.list.empty:GetText()))
    C_Item.GetItemInfo = stubbed
    VD.ResetCache(); A.Data.Changed(); tickSeconds(0.3)
    click(visibleButton("Craft for vendor"), "Craft for vendor (loaded)"); tickSeconds(0.3); tickWalks()
    click(visibleButton("Under the vendor price"), "Under the vendor price (loaded)"); tickSeconds(0.3); tickWalks()
    check(not (vd.list.empty:GetText() or ""):find("Loading", 1, true) and not (vd.craftList.empty:GetText() or ""):find("Loading", 1, true), "the loading text goes once items are loaded")
  end
  C_Item.GetItemInfo = realInfo
  VD.ResetCache(); A.Data.Changed()
  click(visibleButton("Sniper"), "Sniper mode (after vendor)"); tickSeconds(0.2); checkNoErrors("sniper after vendor")
end

-- Goblinomics > Crates (AHL-219): Waylaid Crates by gold per Merchant's Favor, Craftsman's Writs by gold per reputation.
-- Earthroot gets a price, so the Apprentice Herbs crate has a fill; a row click lists it, the button lists held crates.
do
  goTo("Goblinomics", "goldmaking")
  local F, H = A.Favor, A.History
  local realHome = H.HomePrice
  H.HomePrice = function(id) if id == 2449 then return 80 end return realHome(id) end
  local db = A.DB.Get()
  local me = A.Util.Char()
  db.inv[me] = db.inv[me] or {}
  db.inv[me].bags = db.inv[me].bags or {}
  db.inv[me].bags[248682] = 2
  A.Data.Changed()
  click(visibleButton("Crates"), "Crates mode"); tickSeconds(0.3); checkNoErrors("crates mode")
  local cr = dp.cr
  check(A.DB.Get().settings.goldTab == "crates", "crates mode not saved")
  check(cr.frame:IsShown() and cr.list.frame:IsShown() and not cr.writList.frame:IsShown() and not dp.vd.frame:IsShown(), "only the crates list should show")
  check(#cr.rows >= 30, "every crate should have a row, got " .. #cr.rows)
  check(visibleTexts():find("PER FAVOR", 1, true), "crate headers not drawn")
  local herbs
  for _, r in ipairs(cr.rows) do if r.crateID == 248682 then herbs = r end end
  check(herbs and herbs.best and herbs.best.itemID == 2449 and herbs.owned == 2, "Apprentice Herbs should fill with Earthroot and count 2 held")
  check(visible(dp.createButton) and dp.createButton:IsEnabled(), "Create Auctionator list should be on with a held, priced crate")
  cr.list:ScrollTo(function(r) return r.crateID == 248682 end); tickSeconds(0.1)
  local row = rowWhere(function(d) return d.crateID == 248682 end)
  check(row, "no row frame for the Apprentice Herbs crate")
  PG.data.shoppingLists[F.CRATE_LIST] = nil
  peekOpens(row, row.data.itemID, "crate row")
  check(PG.data.shoppingLists[F.CRATE_LIST] == nil, "a click on a crate row must not list its bundle")
  shiftClick(row, "crate row"); tickSeconds(0.2); checkNoErrors("crate row list")
  local l = PG.data.shoppingLists[F.CRATE_LIST]
  check(l and #l == 1 and l[1]:find("Earthroot", 1, true), "a crate row Shift-click should list its cheapest bundle")
  PG.data.shoppingLists[F.CRATE_LIST] = nil
  click(dp.createButton, "crates create list"); tickSeconds(0.2); checkNoErrors("crates create list")
  l = PG.data.shoppingLists[F.CRATE_LIST]
  check(l and #l == 1 and l[1]:find("Earthroot", 1, true), "Create Auctionator list should list the held crates' fills")
  check(dp:Export() and dp:Export():find("Per Favor", 1, true), "crates export empty")
  click(cr.chips.writs, "Writs view"); tickSeconds(0.3); checkNoErrors("writs view")
  check(cr:Writs() and cr.writList.frame:IsShown() and not cr.list.frame:IsShown(), "the writs list should replace the crates")
  check(#cr.writRows == 150, "every writ should have a row, got " .. #cr.writRows)
  check(visibleTexts():find("PER REP", 1, true), "writ headers not drawn")
  check(dp:Export() and dp:Export():find("Per rep", 1, true), "writs export empty")
  local wrow = rowWhere(function(d) return d.writID ~= nil end)
  check(wrow, "no row frame for a writ")
  PG.data.shoppingLists[F.WRIT_LIST] = nil
  peekOpens(wrow, wrow.data.itemID, "writ row")
  check(PG.data.shoppingLists[F.WRIT_LIST] == nil, "a click on a writ row must not list its item")
  shiftClick(wrow, "writ row"); tickSeconds(0.2); checkNoErrors("writ row list")
  check(PG.data.shoppingLists[F.WRIT_LIST] and #PG.data.shoppingLists[F.WRIT_LIST] == 1, "a writ row Shift-click should list its item")
  -- Shift-click on a writ row does not open Market
  shiftKeepsMarketClosed(rowWhere(function(d) return d.writID ~= nil end), "writ row")
  goTo("Disenchant", "goldmaking")
  click(visibleButton("Crates"), "Crates mode (after shift)"); tickSeconds(0.3)
  if not cr:Writs() then click(cr.chips.writs, "Writs view (after shift)"); tickSeconds(0.3) end
  check(cr:Writs() and cr.writList.frame:IsShown(), "the writs list should be back after the shift-click")
  click(cr.chips.crates, "Crates view"); tickSeconds(0.2)
  check(not cr:Writs() and cr.list.frame:IsShown(), "the crates list should come back")
  H.HomePrice = realHome
  db.inv[me].bags[248682] = nil
  A.Data.Changed()
  click(visibleButton("Sniper"), "Sniper mode (after crates)"); tickSeconds(0.2); checkNoErrors("sniper after crates")
end

-- At large text in a small window, tool controls must stay inside the page without overlapping.
do
  local Sk = A.UI.Skin
  local w0, h0 = win:GetSize()
  goTo("Goblinomics", "goldmaking")
  local function boxName(fr) return fr._cname == "Button" and textOf(fr) or fr._cname or "a box" end
  local function rect(f) local l, b, w, h = f:GetRect(); return l and { l, b, l + w, b + h } end
  local function overlaps(a, b) return a[1] < b[3] - 1 and b[1] < a[3] - 1 and a[2] < b[4] - 1 and b[2] < a[4] - 1 end
  local function inside(a, b, tol) return a[1] >= b[1] - tol and a[3] <= b[3] + tol and a[2] >= b[2] - tol and a[4] <= b[4] + tol end
  -- the Plan header (FAL-486): Invest and the (?) on the first row, the filters right under it, no text over either
  local function planHeader(where)
      -- the Plan header (FAL-486): Invest and the (?) on the first row, the filters right under it, no text over either
      local pv = dp.planView
      local ir, qr, hr, pr = rect(pv.box), rect(pv.quick), rect(pv.help), rect(dp.frame)
      check(not dp.bar:IsShown() and not visibleTexts():find("ranked by return on the gold you invest", 1, true), "sniper " .. where .. ": the Plan shows an info line")
      check(ir[4] >= pr[4] - 6, "sniper " .. where .. ": the Invest row is not the top row")
      check(qr[4] <= ir[2] + 1 and ir[2] - qr[4] <= 14, "sniper " .. where .. ": the filters should sit right under the Invest row")
      check(hr[3] >= pr[3] - 1 and math.abs((hr[2] + hr[4]) / 2 - (ir[2] + ir[4]) / 2) <= 2, "sniper " .. where .. ": the (?) should end the Invest row")
      if (pv.hint:GetText() or "") ~= "" then
        local nr = rect(pv.hint)
        check(nr[3] <= hr[1] + 1 and nr[1] >= rect(pv.minBox)[3] - 1, "sniper " .. where .. ": on hand should sit between Min profit and the (?)")
      end
      check(helpTipOf(dp.planView and { helpButton = pv.help }):find("Net = sell chance", 1, true), "sniper " .. where .. ": the Plan (?) should hold the explanation")
      local controls = { pv.box, pv.minBox, pv.quick, pv.week, pv.help, pv.riskMenu.frame }
      for _, c in pairs(pv.chips) do controls[#controls + 1] = c end
      local function within(o, c) while o do if o == c then return true end o = o.GetParent and o:GetParent() end return false end
      for _, p in ipairs(PG.drawList(true)) do
        if p.k == "t" and p.o then
          local l, rr = p.x, p.x + PG.measure(p.s, p.sz)
          local t, bt = p.y - p.sz / 2, p.y + p.sz / 2
          for _, c in ipairs(controls) do
            if visible(c) then
              local cr = rect(c)
              local cl, ct, cb2, cright = cr[1], PG.SH - cr[4], PG.SH - cr[2], cr[3]
              if l < cright - 1 and rr > cl + 1 and t < cb2 - 1 and bt > ct + 1 then
                check(within(p.o, c), "sniper " .. where .. ": the text '" .. p.s .. "' is drawn over " .. boxName(c))
              end
            end
          end
        end
      end
  end
  Sk.ApplyTextSize(3)
  for _, size in ipairs({ { 820, 470 }, { 520, 470 } }) do
    for _, skin in ipairs({ "stone", "blizzard", "terminal" }) do
      Sk.SetTheme(skin) -- sizes the window for the skin, so the small size comes after it
      win:SetSize(size[1], size[2])
      for _, mode in ipairs({ "snipe", "crafts", "plan", "de", "vendor", "crates" }) do
        dp:SetMode(mode); tickSeconds(0.3)
        local where = skin .. " " .. size[1] .. "x" .. size[2] .. " " .. mode
        checkNoErrors("sniper large text " .. where)
        local frames = { dp.createButton, dp.addButton, dp.watchlistButton, dp.itemBox,
          dp.riskyButton, dp.minProfitBox, dp.maxPriceBox, dp.learnButton, dp.cooldownsButton, dp.minProfitButton, dp.targetsButton, dp.deHelperButton, dp.planView.box, dp.planView.minBox, dp.planView.quick, dp.planView.week, dp.planView.go, dp.planView.bannerButton, dp.planView.help, dp.helpButton,
          dp.cr.chips.crates, dp.cr.chips.writs, dp.vd.chips.deals, dp.vd.chips.craft }
        local page, shown = rect(dp.frame), {}
        for _, f in ipairs(frames) do
          if visible(f) then
            local r = rect(f)
            check(r and inside(r, page, 1), "sniper " .. where .. ": " .. tostring(textOf(f) or "a box") .. " leaves the page")
            shown[#shown + 1] = { f = f, r = r }
          end
        end
        for i = 1, #shown do
          for j = i + 1, #shown do
            local a, b = shown[i], shown[j]
            check(not (a.r and b.r and overlaps(a.r, b.r)), "sniper " .. where .. ": " .. boxName(a.f)
              .. " overlaps " .. boxName(b.f))
          end
        end
        -- FAL-486: no tool has an info line; its controls are at most two rows, the (?) and the main action end the first
        check(dp.info == nil, "sniper " .. where .. ": the toolbar has an info line")
        if mode ~= "plan" then
          local tops = {}
          for _, s in ipairs(shown) do
            if s.f ~= dp.itemBox and s.f ~= dp.addButton and s.f ~= dp.watchlistButton and s.f:GetParent() == dp.helpButton:GetParent()
              or s.f == dp.vd.chips.deals or s.f == dp.vd.chips.craft or s.f == dp.cr.chips.crates or s.f == dp.cr.chips.writs then
              local t, seen = s.r[4], false
              for _, v in ipairs(tops) do if math.abs(v - t) <= 3 then seen = true end end
              if not seen then tops[#tops + 1] = t end
            end
          end
          table.sort(tops, function(a, b) return a > b end)
          check(#tops <= 2, "sniper " .. where .. ": the header has " .. #tops .. " rows")
          for _, f in ipairs({ dp.helpButton, dp.createButton }) do
            if visible(f) then check(tops[1] and math.abs(rect(f)[4] - tops[1]) <= 3, "sniper " .. where .. ": " .. boxName(f) .. " is not on the first row") end
          end
          if visible(dp.helpButton) and visible(dp.createButton) then
            check(rect(dp.helpButton)[3] <= rect(dp.createButton)[1] + 1, "sniper " .. where .. ": the (?) should be left of the main action")
          end
        end
        if mode == "crafts" and visible(dp.learnButton) then
          -- The Crafts bar (FAL-477, FAL-486): Min profit, Known recipes only and the views (Targets, Can learn, Cooldowns) wrap
          -- over two rows, with the (?) and Create Auctionator list ending the first; the list starts under it
          local lb, lr = rect(dp.learnButton), rect(dp.clist.frame)
          check(lr[4] <= lb[2] + 1, "sniper " .. where .. ": the crafts list starts above the bar's buttons")
          for _, btn in ipairs({ dp.minProfitButton, dp.knownButton }) do
            if visible(btn) then check(rect(btn)[4] >= lb[4] - 1, "sniper " .. where .. ": " .. tostring(textOf(btn)) .. " should not sit under the views") end
          end
        end
        if mode == "plan" then planHeader(where) end
      end
    end
  end
  -- the same Plan header at the default text size
  Sk.ApplyTextSize(0)
  for _, size in ipairs({ { 820, 470 }, { 520, 470 } }) do
    for _, skin in ipairs({ "stone", "blizzard", "terminal" }) do
      Sk.SetTheme(skin); win:SetSize(size[1], size[2])
      dp:SetMode("plan"); tickSeconds(0.3)
      checkNoErrors("plan header " .. skin .. " " .. size[1])
      planHeader(skin .. " " .. size[1] .. "x" .. size[2] .. " text 0 plan")
    end
  end
  Sk.ApplyTextSize(3)
  -- The workspace's top-level navigation overflows as one row on a small window.
  win:SetSize(330, 470); dp:SetMode("snipe"); tickSeconds(0.3)
  local flow = view.tradeFlow
  check(flow.more:IsShown() and #flow.hidden > 0, "narrow trading workflow destinations should fold into More")
  local folded = flow.hidden[#flow.hidden]
  check(not folded.b:IsShown(), "a folded mode button is still shown")
  local entries = openMenu(flow.more, "trading workflow More menu")
  click(menuEntry(entries, folded.label), "More menu " .. folded.label); tickSeconds(0.2)
  check(view.page == folded.page and (view.page ~= "goldmaking" or A.DB.Get().settings.goldTab ~= "sniper"), "the More menu did not switch the tab")
  view:SetTrade("snipe"); tickSeconds(0.2)
  Sk.ApplyTextSize(0); Sk.SetTheme("stone"); win:SetSize(w0, h0); dp:SetMode("snipe"); tickSeconds(0.3)
  check(view.tradeTabs.snipe:IsShown() and not flow.more:IsShown(), "trading destinations should return at normal width")
  checkNoErrors("sniper large text restore")
end

-- Bags page (UI/BagsColumns.lua): the three columns stay side by side and shrink with the window, the text size and
-- every skin; nothing overlaps or leaves the page, names truncate instead
do
  local Sk = A.UI.Skin
  local w0, h0 = win:GetSize()
  goTo("Bags", "bags")
  local bp = view.pages.bags
  local bc = bp.columns
  local function rect(f) local l, b, w, h = f:GetRect(); return l and { l, b, l + w, b + h } end
  local function overlaps(a, b) return a[1] < b[3] - 1 and b[1] < a[3] - 1 and a[2] < b[4] - 1 and b[2] < a[4] - 1 end
  local function inside(a, b, tol) return a[1] >= b[1] - tol and a[3] <= b[3] + tol and a[2] >= b[2] - tol and a[4] <= b[4] + tol end
  for _, text in ipairs({ 0, 3 }) do
    Sk.ApplyTextSize(text)
    for _, skin in ipairs({ "stone", "blizzard", "terminal" }) do
      Sk.SetTheme(skin) -- sizes the window for the skin, so the small size comes after it
      for _, size in ipairs({ { 960, 588 }, { 840, 498 }, { 820, 470 }, { 520, 470 } }) do
        win:SetSize(size[1], size[2]); tickSeconds(0.3)
        local where = skin .. " " .. size[1] .. "x" .. size[2] .. " text +" .. text
        checkNoErrors("bags " .. where)
        local page = rect(bp.frame)
        local barR, footR, colsR = rect(bc.bar), rect(bc.foot), rect(bc.colsFrame)
        check(inside(barR, page, 1) and inside(footR, page, 1) and inside(colsR, page, 1), "bags " .. where .. ": the summary, columns or footer leave the page")
        check(not overlaps(barR, colsR) and not overlaps(footR, colsR) and not overlaps(barR, footR), "bags " .. where .. ": the summary or footer overlaps the columns")
        check(bc.total:GetStringWidth() <= bc.total:GetWidth() + 1, "bags " .. where .. ": the summary line is cut off")
        local prev
        for i, col in ipairs(bc.cols) do
          local c, head, body = rect(col.frame), rect(col.head), rect(col.body)
          check(col.frame:IsShown() and inside(c, colsR, 1), "bags " .. where .. ": column " .. i .. " leaves the page")
          if prev then check(not overlaps(prev, c) and c[1] > prev[1], "bags " .. where .. ": column " .. i .. " overlaps the one before it") end
          prev = c
          check(inside(head, c, 1) and inside(body, c, 1) and not overlaps(head, body), "bags " .. where .. ": column " .. i .. " header and body overlap or leave the column")
          check(col.head.name:GetWidth() > 0 and col.head.name:GetRight() <= col.head.amount:GetLeft() + 0.5, "bags " .. where .. ": column " .. i .. " header text overlaps its total")
          check(col.head.amount:GetLeft() >= c[1], "bags " .. where .. ": column " .. i .. " total leaves the column")
          local last
          for _, r in ipairs(col.rows) do
            if r:IsShown() then
              local rr = rect(r)
              check(inside(rr, body, 1), "bags " .. where .. ": a row of column " .. i .. " leaves the column")
              check(r.name:GetWidth() > 0 and r.name:GetRight() <= r.amount:GetLeft() + 0.5 and r.name:GetLeft() >= (r.chev:IsShown() and r.chev or r.icon):GetRight() - 0.5,
                "bags " .. where .. ": a row of column " .. i .. " has its name over the icon or the value")
              if last then check(last[2] >= rr[4] - 0.5, "bags " .. where .. ": rows of column " .. i .. " overlap") end
              last = rr
            end
          end
          if col.empty:IsShown() then
            check(inside(rect(col.empty), body, 1), "bags " .. where .. ": the empty line of column " .. i .. " leaves its column")
          end
        end
      end
    end
  end
  Sk.ApplyTextSize(0); Sk.SetTheme("stone"); win:SetSize(w0, h0); tickSeconds(0.3)
  checkNoErrors("bags geometry restore")
end
-- TSM import dialog: preview, import, undo
do
  local before = #A.DB.Get().sales
  A.SlashHandler("import tsm")
  local d = AHLedgerImportFrame
  check(d and d:IsShown(), "TSM import dialog did not open")
  if d then
    d.edit:SetText("item,quantity,price,time\nTin Ore,2,50,1799990000\nTin Ore,3,60,1799990100\n")
    d:Preview()
    check(d.status:GetText():find("Would add 2 sales", 1, true), "TSM preview did not count the sales: " .. tostring(d.status:GetText()))
    tickSeconds(0.3)
    click(d.import, "TSM Import button")
    tickSeconds(0.5); checkNoErrors("tsm import")
    check(#A.DB.Get().sales == before + 2, "TSM import did not add the sales")
    check(d.undo:IsEnabled(), "Undo should be enabled after an import")
    click(d.undo, "TSM Undo button (asks first)")
    check(#A.DB.Get().sales == before + 2, "undo ran without the confirmation")
    WOW_MOCK_AUTO_ACCEPT = true
    click(d.undo, "TSM Undo button")
    WOW_MOCK_AUTO_ACCEPT = nil
    tickSeconds(0.3); checkNoErrors("tsm undo")
    check(#A.DB.Get().sales == before, "undo did not remove the imported sales")
    d:Hide()
  end
end

-- Filters menu
goTo("Ledger", "ledger")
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
  -- At the largest text size, pick an auction house too: "Filters (2)" fits its button (FAL-337)
  local largest = 0
  for _, t in ipairs(A.Settings.TEXT_SIZES) do largest = math.max(largest, t.offset) end
  A.UI.Skin.ApplyTextSize(largest); tickSeconds(0.3)
  entries = openMenu(view.filters, "filters menu (auction house)")
  local ahEntry
  for _, k in ipairs({ "Alliance", "Horde", "Blackwater" }) do ahEntry = ahEntry or menuEntry(entries, A.L[k]) end
  check(ahEntry, "filters menu lists no auction house for the picked character")
  if ahEntry then
    click(ahEntry, "filters auction house"); tickSeconds(0.3); checkNoErrors("filter auction house")
    local fs = view.filters.fs
    check(view.filters:GetText() == "Filters (2)", "Filters button should count both filters")
    check(fs:GetStringWidth() <= view.filters:GetWidth() - 8,
      string.format("Filters (2) needs %.0f px in a %.0f px button at the largest text size", fs:GetStringWidth(), view.filters:GetWidth()))
    entries = openMenu(view.filters, "filters menu (all auction houses)")
    click(menuEntry(entries, "All available"), "filters all auction houses")
    check(A.UI.state.ah == nil, "All available did not clear the auction house")
  end
  A.UI.Skin.ApplyTextSize(0); tickSeconds(0.3)
  entries = openMenu(view.filters, "filters menu again")
  click(menuEntry(entries, "All characters"), "filters all characters")
  check(A.UI.state.char == nil, "All characters did not clear the filter")
end

-- CSV: no toolbar button for now; view:Export still exports the current page
for _, p in ipairs({ { "Ledger", "ledger" }, { "Activity", "activity" }, { "Market", "market" }, { "Bags", "bags" }, { "Goblinomics", "goldmaking" }, { "Stats", "stats" } }) do
  goTo(p[1], p[2])
  check(not visibleButton("CSV"), "the CSV button should be hidden on " .. p[1])
  view:Export()
  check(AHLedgerExportFrame and AHLedgerExportFrame:IsShown(), "export box did not open for " .. p[1])
  local csv = AHLedgerExportFrame and AHLedgerExportFrame.edit:GetText() or ""
  check(#csv > 20 and csv:find(",") and csv:find("\n"), "export for " .. p[1] .. " is empty")
  if AHLedgerExportFrame then AHLedgerExportFrame:Hide() end
end

-- Settings page: opened by the cog, sections, controls, resets
WOW_MOCK_AUTO_ACCEPT = true
local SE = A.Settings
local sset = A.DB.Get().settings
local function frameWhere(pred)
  for _, e in ipairs(PG.frameOrder()) do if pred(e.f) and visible(e.f) then return e.f end end
end
local function dropdowns()
  local out = {}
  for _, e in ipairs(PG.frameOrder()) do
    if e.f.dropdown and visible(e.f) then out[#out + 1] = e.f end
  end
  table.sort(out, function(a, b) local _, ya = a:GetCenter(); local _, yb = b:GetCenter(); return ya > yb end)
  return out
end
local function pickFromDropdown(dd, label)
  click(dd, "dropdown " .. label)
  local rows = {}
  for _, r in ipairs(PG.menu._rows) do if r:IsShown() then rows[#rows + 1] = r end end
  local e = menuEntry(rows, label)
  click(e, "dropdown entry " .. label)
  tickSeconds(0.2); checkNoErrors("dropdown " .. label)
end
-- Settings controls inside the scroll area, in a section.
local function toggleChecks(sp, where)
  local n = 0
  local cy, ch = select(2, sp.scroll:GetCenter()), sp.scroll:GetHeight()
  for _, e in ipairs(PG.frameOrder()) do
    local f = e.f
    if f.box and f.tick and visible(f) and f:IsShown() and f:IsEnabled() then
      local _, y = f:GetCenter()
      if y and y < cy + ch / 2 - 10 and y > cy - ch / 2 + 10 then
        n = n + 1
        local before = f:GetChecked()
        click(f, where .. " check box"); check(f:GetChecked() ~= before, where .. " check box did not toggle")
        click(f, where .. " check box again"); check(f:GetChecked() == before, where .. " check box did not toggle back")
      end
    end
  end
  return n
end
-- Scroll the settings page so a control is on screen.
local function reveal(sp, f)
  local cy, ch = select(2, sp.scroll:GetCenter()), sp.scroll:GetHeight()
  local _, y = f:GetCenter()
  if y < cy - ch / 2 + 20 or y > cy + ch / 2 - 20 then
    sp.scroll:SetVerticalScroll(math.max(0, sp.scroll:GetVerticalScroll() + (cy - y)))
    PG.tick(0)
  end
  return f
end
local function clickReveal(sp, text)
  local b = visibleButton(text)
  check(b, "missing button: " .. text)
  if b then click(reveal(sp, b), text) end
end
-- FAL-299: a settings control or heading is on screen, inside the settings scroll area
local function inSettingsScroll(f)
  local sc = view.pages.settings.scroll
  return f and f:IsVisible() and sc:IsVisible() and f:GetTop() <= sc:GetTop() + 0.5 and f:GetBottom() >= sc:GetBottom() - 0.5 or false
end
check(view.pages.settings and view.pages.settings.frame, "settings page missing")
do -- sections are built on their first visit; the search and the fields set by a section build the rest
  local sp0 = view.pages.settings
  check(rawget(sp0.secs, "keys") == nil, "Settings should not build a section nobody opened")
end
check(not view.pages.settings.frame:IsShown(), "settings should not show before the cog is clicked")
click(view.gear, "cog")
tickSeconds(0.3); checkNoErrors("settings")
check(view.page == "settings" and view.pages.settings.frame:IsShown(), "cog did not open the Settings page")
-- FAL-336: a wrapped check label is measured once its button sits in the page, so on a section's first visit (the
-- terminal skin wraps Chat & alerts' long labels to two lines) no row below draws over the label's second line
do
  local sp = view.pages.settings
  local sec0 = sp.section
  check(rawget(sp.secs, "chat") == nil, "Chat & alerts should be built by this visit, not before")
  A.UI.Skin.SetTheme("terminal"); tickSeconds(0.3)
  click(sp.rows.chat, "settings Chat & alerts"); tickSeconds(0.2)
  local bad = {}
  for _, f in ipairs(dofile("tests/layout_scan.lua").findings(PG, { sp.frame }, {}, false)) do
    bad[#bad + 1] = f[1] .. " " .. tostring(f[2]) .. " / " .. tostring(f[3])
  end
  check(#bad == 0, "Chat & alerts on its first visit, terminal skin: " .. table.concat(bad, "; "))
  A.UI.Skin.SetTheme("stone"); tickSeconds(0.3)
  click(sp.rows[sec0], "settings " .. tostring(sec0)); tickSeconds(0.2)
  checkNoErrors("FAL-336 wrapped checks")
end
do
  local built = 0
  for _ in pairs(view.pages.settings.secs) do built = built + 1 end
  check(built >= 1 and built < #SE.SECTIONS, "opening Settings should not build every section, got " .. built)
end
check(not view.pages.ledger.frame:IsShown(), "Settings page should replace the current page")
do
  local sp = view.pages.settings
  local t2 = visibleTexts()
  for _, d in ipairs(SE.VisibleSections()) do check(t2:find(d.label, 1, true), "settings page is missing the section " .. d.label) end
  check(not visibleButton("Reset to defaults"), "the footer reset buttons are gone; the resets live in Data & backups")
  check(win.plaque and win.plaque.text:GetText():find("Settings", 1, true), "window title should say Settings")
  local totalChecks = 0
  for _, d in ipairs(SE.VisibleSections()) do
    click(sp.rows[d.key], "settings section " .. d.label)
    tickSeconds(0.3); checkNoErrors("settings section " .. d.key)
    check(sp.section == d.key and sset.settingsSection == d.key, "section " .. d.key .. " not selected or saved")
    for k, sec in pairs(sp.secs) do check(sec.body:IsShown() == (k == d.key), "section body " .. k .. " visibility when " .. d.key .. " selected") end
    check(sp.content:GetHeight() >= sp.secs[d.key].body:GetHeight(), "content shorter than section " .. d.key)
    totalChecks = totalChecks + toggleChecks(sp, d.label)
    local range = sp.scroll:GetVerticalScrollRange()
    if range > 0 then
      local x, y = sp.scroll:GetCenter()
      PG.wheel(x, PG.SH - y, -50)
      check(sp.scroll:GetVerticalScroll() > 0, d.key .. ": mouse wheel did not scroll the settings page")
      PG.wheel(x, PG.SH - y, 100)
      check(sp.scroll:GetVerticalScroll() == 0, d.key .. ": mouse wheel did not scroll back")
    end
    local fl, fb, fw, fh = sp.frame:GetRect()
    for _, e in ipairs(PG.frameOrder()) do
      local fr = e.f
      if fr:IsVisible() and fr._cname ~= "ScrollFrame" then
        local p = fr:GetParent()
        while p and p ~= sp.secs[d.key].body do p = p:GetParent() end
        if p and fr.GetRect then
          local l, b2, w, h = fr:GetRect()
          if l and w and w > 0 then check(l >= fl - 1 and l + w <= fl + fw + 1, d.key .. ": a control leaves the settings page horizontally") end
        end
      end
    end
  end
  check(totalChecks >= 5, "too few settings check boxes clicked: " .. totalChecks)
  -- the search index covers every section, so reading it builds the ones the mode never showed
  check(#sp.index > 20, "the search index is too small")
  for _, d in ipairs(SE.SECTIONS) do check(rawget(sp.secs, d.key) ~= nil, "reading the search index should build the section " .. d.key) end
  -- integrations: only the addons that run alongside; every one-time import lives in Data & backups
  click(sp.rows.integrations, "settings Integrations")
  do
    local t3 = visibleTexts()
    for _, w in ipairs({ "Auctionator", "Find one-time imports" }) do
      check(t3:find(w, 1, true), "Integrations is missing " .. w)
    end
    for _, w in ipairs({ "Journalator history", "TSM Accounting", "Undo last import", "posting history" }) do
      check(not t3:find(w, 1, true), "Integrations should not hold the import " .. w)
    end
    check(not visibleButton("Import Journalator history") and not visibleButton("Import TSM CSV..."), "Integrations import buttons should be in Data & backups")
    click(sp.rows.data, "settings Data & backups")
    click(sp.tabBars.data.buttons.import, "Data & backups > Import tab")
    check(visibleButton("Import string...") and visibleButton("Undo last import"), "Data & backups lacks Import string / Undo")
    check(visibleButton("Import Journalator history") and visibleButton("Import TSM CSV..."), "Data & backups lacks the Journalator and TSM imports")
    local apb = visibleButton("Import Auctionator history")
    check(apb, "Data & backups: Auctionator posting history import missing")
    check(apb and not apb:IsEnabled(), "Import posting history should be disabled without Auctionator's table")
    AUCTIONATOR_POSTING_HISTORY = {}
    A.Data.Changed(); PG.tick(0) -- the listeners run on the next frame
    check(apb and apb:IsEnabled(), "Import posting history should enable with Auctionator's table")
    AUCTIONATOR_POSTING_HISTORY = nil
    A.Data.Changed(); PG.tick(0)
    check(apb and not apb:IsEnabled(), "Import posting history should disable again")
  end
  -- tooltip lines: one button per line that cycles Always > Shift > Off (right-click goes back)
  click(sp.rows.tooltips, "settings Tooltips")
  do
    local T = A.Tooltip
    local btns = sp.tipLines
    check(btns and next(btns), "no tooltip line buttons")
    check(not visibleButton("Always") or visibleButton("Always"):GetWidth() > 0, "stray Always chip")
    local key = T.LINES[1].key
    local btn = btns[key]
    local n = #T.MODES
    local old = T.Config().lines[key]
    local start
    for i, m in ipairs(T.MODES) do if m == old then start = i end end
    -- bring the button into view (the first line starts below the fold)
    local _, by = btn:GetCenter()
    local cy, ch = select(2, sp.scroll:GetCenter()), sp.scroll:GetHeight()
    if by < cy - ch / 2 + 12 then sp.scroll:SetVerticalScroll(sp.scroll:GetVerticalScroll() + (cy - ch / 2 + 30 - by)); tickSeconds(0.1) end
    -- the same width on every line, wide enough for the longest label
    local wide = 0
    for _, mode in ipairs(T.MODES) do btn.fs:SetText(T.MODE_LABEL[mode]); wide = math.max(wide, btn.fs:GetStringWidth()) end
    btn:SetText(T.MODE_LABEL[old])
    for k, bt in pairs(btns) do check(math.abs(bt:GetWidth() - btn:GetWidth()) < 0.5, "tooltip button width differs on " .. k) end
    check(btn:GetWidth() >= wide, "tooltip button narrower than its widest label")
    for step = 1, n + 1 do
      click(btn, "tooltip line button")
      local want = T.MODES[(start + step - 1) % n + 1]
      check(T.Config().lines[key] == want, "click " .. step .. " stored " .. tostring(T.Config().lines[key]) .. ", want " .. want)
      check(btn:GetText() == T.MODE_LABEL[want], "button label after click " .. step .. " is " .. tostring(btn:GetText()))
    end
    for step = 1, n + 1 do
      PG.clickFrame(btn, 2)
      local want = T.MODES[(start - step) % n + 1]
      check(T.Config().lines[key] == want, "right-click " .. step .. " stored " .. tostring(T.Config().lines[key]) .. ", want " .. want)
    end
    check(T.Config().lines[key] == old, "cycling forward then back did not return to the start")
    do -- the new lines have their buttons, and the Disenchant AH cycles Current > Blackwater > Best beside the Disenchant line
      for _, k in ipairs({ "sellThrough", "droppedBy", "otherAH" }) do check(btns[k], "Tooltips has no button for the " .. k .. " line") end
      local de = sp.tipDEAH
      check(de, "Tooltips lacks the Disenchant AH button")
      if de and btns.disenchant then
        local _, dy = de:GetCenter()
        local _, ly = btns.disenchant:GetCenter()
        check(dy < ly, "the Disenchant AH button is not below the Disenchant line")
        local cy, ch = select(2, sp.scroll:GetCenter()), sp.scroll:GetHeight()
        if dy < cy - ch / 2 + 12 then sp.scroll:SetVerticalScroll(sp.scroll:GetVerticalScroll() + (cy - ch / 2 + 30 - dy)); tickSeconds(0.1) end
        T.Config().deAH = "home"; tickSeconds(0.1)
        local labelOf = {}
        for _, o in ipairs(T.DE_AH) do labelOf[o.key] = o.label end
        for _, want in ipairs({ "blackwater", "best", "home" }) do
          click(de, "Disenchant AH button")
          check(T.Config().deAH == want, "the Disenchant AH click stored " .. tostring(T.Config().deAH) .. ", want " .. want)
          check(de:GetText() == labelOf[want], "the Disenchant AH button says " .. tostring(de:GetText()) .. ", want " .. labelOf[want])
        end
        PG.clickFrame(de, 2)
        check(T.Config().deAH == "best", "right-click did not go back to the previous AH")
        T.Config().deAH = "home"
        checkNoErrors("Disenchant AH cycle")
      end
    end
    btn:GetScript("OnEnter")(btn)
    local tip = tipText()
    for _, mode in ipairs(T.MODES) do check(tip:find(T.MODE_LABEL[mode], 1, true), "tooltip lacks the mode " .. mode) end
    check(tip:find("> " .. T.MODE_LABEL[old], 1, true), "tooltip does not mark the current mode")
    GameTooltip:Hide()
    checkNoErrors("tooltip cycle")
    -- no overlaps at text 15 in 820x470, Stone and Terminal
    local Sk = A.UI.Skin
    local w0, h0 = win:GetSize()
    Sk.ApplyTextSize(3)
    for _, skin in ipairs({ "stone", "terminal" }) do
      Sk.SetTheme(skin); win:SetSize(820, 470); tickSeconds(0.3)
      click(sp.rows.tooltips, "settings Tooltips " .. skin); tickSeconds(0.2)
      btns = sp.tipLines
      local page = { sp.scroll:GetRect() }
      local lastBottom
      for i, ln in ipairs(T.LINES) do
        local bt = btns[ln.key]
        local l, b, w, h = bt:GetRect()
        check(l and l >= page[1] - 1 and l + w <= page[1] + page[3] + 1, "tooltip button " .. i .. " leaves the page at " .. skin)
        check(h >= select(2, bt.fs:GetFont()) + 2, "tooltip button " .. i .. " too short for its text at " .. skin)
        if lastBottom then check(b + h <= lastBottom + 1, "tooltip button " .. i .. " overlaps the one above at " .. skin) end
        lastBottom = b
      end
    end
    Sk.ApplyTextSize(0); Sk.SetTheme("stone"); win:SetSize(w0, h0); tickSeconds(0.3)
    T.Config().lines[key] = old
    sp.scroll:SetVerticalScroll(0); tickSeconds(0.1)
  end
  -- display: skin, scale, text size
  click(sp.rows.look, "settings Look")
  local dds = dropdowns()
  check(#dds >= 2, "display should show the Skin and Scale dropdowns")
  do -- every dropdown draws its chevron at the right edge on every skin, and the label stops short of it
    local Sk = A.UI.Skin
    for _, skin in ipairs({ "stone", "blizzard", "classicdark", "terminal" }) do
      Sk.SetTheme(skin); tickSeconds(0.2)
      for i, dd in ipairs(dropdowns()) do
        local ch = dd.chev
        local where = "dropdown " .. i .. " on " .. skin
        check(ch and ch:IsVisible() and ch:GetWidth() > 0 and ch:GetHeight() > 0, where .. " has no visible chevron")
        if ch then
          local cr, cg, cb = ch:GetVertexColor()
          check(cr and (cr + cg + cb) > 0.3, where .. ": the chevron is too dark to read")
          check(ch:GetRight() <= dd:GetRight() and dd:GetRight() - ch:GetRight() <= 10, where .. ": the chevron is not at the right edge")
          check(dd.fs:GetRight() <= ch:GetLeft() + 0.5, where .. ": the label runs into the chevron")
          check(dd.fs._justH == "CENTER" and math.abs((dd.fs:GetLeft() - dd:GetLeft()) - (dd:GetRight() - dd.fs:GetRight())) < 0.5,
            where .. ": the label should stay centred, with the same room on both sides")
        end
      end
    end
    Sk.SetTheme("stone"); tickSeconds(0.2)
  end
  do -- a long label in a fixed-width dropdown truncates clear of the chevron, on every skin
    local Sk = A.UI.Skin
    local long = "A dropdown label far too long for its ninety pixel button"
    local dd = Sk.Dropdown(UIParent, { width = 90, items = function() return { { value = 1, text = long } } end,
      get = function() return 1 end, set = function() end })
    local b = dd.frame
    b:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    b:Show()
    for _, skin in ipairs({ "stone", "blizzard", "terminal" }) do
      Sk.SetTheme(skin); dd.Update(); tickSeconds(0.1)
      check(b:GetWidth() == 90, "the fixed-width dropdown keeps its width on " .. skin)
      check(b.fs:GetText() == long and b.fs:GetStringWidth() > b.fs:GetWidth(), "the long label is wider than its room on " .. skin)
      check(b.fs:GetRight() <= b.chev:GetLeft() + 0.5, "the long label truncates before the chevron on " .. skin)
    end
    b:Hide()
    Sk.SetTheme("stone"); tickSeconds(0.1)
  end
  do -- buttons without a height follow the skin's btnH, "compact" ones S.Compact("btnH"), through skin switches
    local Sk = A.UI.Skin
    local plain = Sk.Button(UIParent, "Plain", 60, nil, function() end)
    local compact = Sk.Button(UIParent, "Compact", 60, "compact", function() end)
    local action = Sk.ActionButton(UIParent, "Action", 60, nil, function() end)
    for _, skin in ipairs({ "stone", "terminal", "blizzard", "stone" }) do
      Sk.SetTheme(skin); tickSeconds(0.1)
      check(plain:GetHeight() == Sk.theme.btnH and action:GetHeight() == Sk.theme.btnH,
        "a button without a height is btnH (" .. Sk.theme.btnH .. ") on " .. skin .. ": " .. plain:GetHeight() .. ", " .. action:GetHeight())
      check(compact:GetHeight() == Sk.Compact("btnH"), "a compact button is Compact(btnH) on " .. skin .. ": " .. compact:GetHeight())
    end
    plain:Hide(); compact:Hide(); action:Hide()
  end
  do -- a fixed icon button keeps the Blizzard grey and gold on every skin (the Fixed Blizzard Rule)
    local Sk = A.UI.Skin
    local ib = Sk.IconButton(UIParent, A.UI.COG, 14, nil, nil, { fixed = true })
    ib:SetFrameStrata("TOOLTIP"); ib:SetPoint("CENTER", UIParent, "CENTER", 0, 0); ib:Show()
    local function over(on)
      local l, b, w, h = ib:GetRect()
      if on then PG.mouseMove(l + w / 2, PG.SH - (b + h / 2)) else PG.mouseMove(2, 2) end
      PG.tick(0.05)
    end
    local function tint() local r, g, bl = ib.icon:GetVertexColor(); return r, g, bl end
    for _, skin in ipairs({ "terminal", "stone", "blizzard" }) do
      Sk.SetTheme(skin); tickSeconds(0.1)
      local r, g, bl = tint()
      check(math.abs(r - 0.8) < 0.01 and math.abs(g - 0.8) < 0.01 and math.abs(bl - 0.8) < 0.01, "a fixed icon button rests grey on " .. skin)
      over(true)
      r, g, bl = tint()
      check(math.abs(r - 1) < 0.01 and math.abs(g - 0.82) < 0.01 and bl < 0.01, "a fixed icon button turns Blizzard gold on hover on " .. skin)
      over(false)
    end
    ib:Hide()
    Sk.SetTheme("stone"); tickSeconds(0.1)
  end
  do -- a disabled check box dims and ignores a click; enabled again it works
    local Sk = A.UI.Skin
    local n = 0
    local cb = Sk.Check(UIParent, "Disabled check", function(c) n = n + 1; c:SetChecked(not c:GetChecked()) end)
    cb:SetFrameStrata("TOOLTIP")
    cb:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    cb:Show()
    tickSeconds(0.1)
    cb:SetEnabled(false)
    local dr, dg, db = Sk.C.dim[1], Sk.C.dim[2], Sk.C.dim[3]
    local tr, tg, tb = cb.fs:GetTextColor()
    check(math.abs(tr - dr) < 0.01 and math.abs(tg - dg) < 0.01 and math.abs(tb - db) < 0.01, "a disabled check box should show its label in the dim colour")
    PG.clickFrame(cb); tickSeconds(0.1)
    check(n == 0 and not cb:GetChecked(), "a disabled check box must ignore a click")
    cb:SetEnabled(true)
    PG.clickFrame(cb); tickSeconds(0.1)
    check(n == 1 and cb:GetChecked(), "an enabled check box should take the click")
    cb:Hide()
  end
  if #dds >= 2 then
    pickFromDropdown(dds[1], "Terminal")
    check(sset.skin == "terminal", "skin dropdown did not store terminal")
    pickFromDropdown(dropdowns()[1], "Classic")
    check(sset.skin == "blizzard", "skin dropdown did not store Classic")
    pickFromDropdown(dropdowns()[1], "Classic dark")
    check(sset.skin == "classicdark", "skin dropdown did not store Classic dark")
    do -- the selected sidebar label turns dark on the solid gold fill at once, and gold again on another skin
      local function selColor(skin)
        local r, g, b = sp.rows[sp.section].name:GetTextColor()
        local want = skin == "classicdark" and A.UI.Themes.classicdark.selFg or A.UI.Themes[skin].c.gold
        check(math.abs(r - want[1]) < 0.01 and math.abs(g - want[2]) < 0.01 and math.abs(b - want[3]) < 0.01,
          skin .. ": selected Settings sidebar label colour after a skin switch from Look")
      end
      selColor("classicdark")
      pickFromDropdown(dropdowns()[1], "Classic")
      selColor("blizzard")
      pickFromDropdown(dropdowns()[1], "Classic dark")
    end
    pickFromDropdown(dropdowns()[1], "Stone")
    check(sset.skin == "stone", "skin dropdown did not store stone")
    pickFromDropdown(dropdowns()[2], "120%")
    check(sset.scale == 1.2 and win:GetScale() == 1.2, "scale 120% not applied to the window")
    pickFromDropdown(dropdowns()[2], "80%")
    check(sset.scale == 0.8 and win:GetScale() == 0.8, "scale 80% not applied to the window")
    pickFromDropdown(dropdowns()[2], "100%")
    check(sset.scale == nil and win:GetScale() == 1, "scale 100% not applied to the window")
  end
  local baseSize = select(2, GameFontHighlight:GetFont())
  check(A.UI.Skin.Fonts.base:GetFont() and select(2, A.UI.Skin.Fonts.base:GetFont()) == baseSize, "normal text size should match Blizzard's")
  for _, p in ipairs({ { "Large", 2 }, { "Smaller", -2 }, { "Small", -1 }, { "Normal", 0 } }) do
    click(visibleButton(p[1]), "text size " .. p[1])
    tickSeconds(0.3); checkNoErrors("text size " .. p[1])
    check(select(2, A.UI.Skin.Fonts.base:GetFont()) == baseSize + p[2], "text size " .. p[1] .. " did not change the addon font")
    check(select(2, GameFontHighlight:GetFont()) == baseSize, "text size must not touch Blizzard fonts")
    check(view.page == "settings" and visibleButton("Reset window") and sp.section == "look", "settings page lost after text size " .. p[1])
  end
  check(sset.textSize == nil, "Normal text size should store nothing")
  -- resize grip (AHL-112): dragging keeps the top-left corner, stops at the 840 x 498 minimum, saves the size
  do
    win:SetSize(960, 588); win:ClearAllPoints(); win:SetPoint("CENTER"); tickSeconds(0.1)
    local l0, t0 = win:GetLeft(), win:GetTop()
    local function drag(dx, dy) -- dy > 0 drags down
      local gx, gy = win.grip:GetCenter()
      PG.mouseDown(gx, PG.SH - gy, 1); PG.mouseMove(gx + dx / 2, PG.SH - gy + dy / 2); PG.mouseMove(gx + dx, PG.SH - gy + dy)
      PG.mouseUp(gx + dx, PG.SH - gy + dy, 1); tickSeconds(0.2)
    end
    drag(-400, -300)
    local w, h = win:GetSize()
    check(w == 840 and h == 498, "resizing below the minimum should stop at 840 x 498, got " .. w .. " x " .. h)
    check(math.abs(win:GetLeft() - l0) < 1 and math.abs(win:GetTop() - t0) < 1, "resizing moved the window's top-left corner")
    check(sset.windowSize and sset.windowSize.w == 840 and sset.windowSize.h == 498, "the resized window's size was not saved")
    drag(60, 40)
    w, h = win:GetSize()
    check(w == 900 and h == 538 and sset.windowSize.w == 900 and sset.windowSize.h == 538, "resizing up should give 900 x 538, got " .. w .. " x " .. h)
    A.UI.Skin.SetTheme("terminal"); tickSeconds(0.2)
    w, h = win:GetSize()
    check(w == 900 and h == 538, "a skin change should keep the dragged size, got " .. w .. " x " .. h)
    A.UI.Skin.SetTheme("stone"); tickSeconds(0.2)
    checkNoErrors("resize grip")
  end
  -- reset window: back to the default size, centred
  win:ClearAllPoints(); win:SetPoint("CENTER", 120, 90); sset.window = { point = "CENTER", x = 120, y = 90 }
  click(visibleButton("Reset window"), "Reset window")
  do
    local cx, cy = win:GetCenter()
    local w, h = win:GetSize()
    check(math.abs(cx - PG.SW / 2) < 1 and math.abs(cy - PG.SH / 2) < 1, "Reset window did not centre the window")
    check(sset.window == nil and sset.windowSize == nil, "Reset window did not clear the saved position and size")
    check(w == 960 and h == 560 + (A.UI.Skin.Metric("winTop") or 28), "Reset window did not restore the default size, got " .. w .. " x " .. h)
  end
  -- AHL-176: Reset settings (dialog, safety copy, toast, Restore), then Reset everything I made
  local ncandles = 0
  for _ in pairs(A.DB.Get().candles) do ncandles = ncandles + 1 end
  local nsales = #A.DB.Get().sales
  A.Mode.Set(true); tickSeconds(0.2)
  SE.SetScale(sset, 1.1); sset.textSize = "small"; sset.defaultTab = "stats"; sset.minimap = { angle = 100 }; sset.modules = { stats = false }; sset.dealChime = false
  A.Tooltip.Config().period = "30d"; A.Query.SetIgnored(sset, "Someone-Realm", true); sset.phaseMarkers = { { id = "u1", t = 86400, label = "P2" } }
  A.UI.ApplyAll(); tickSeconds(0.2)
  local scaled = win:GetScale()
  click(sp.rows.tooltips, "settings Tooltips again")
  click(sp.rows.data, "settings Data again")
  for _, d in ipairs(SE.VisibleSections()) do
    if d.key ~= "data" then
      A.UI.OpenSettings(d.key); tickSeconds(0.1)
      check(not visibleButton("Reset settings...") and not visibleButton("Reset everything I made..."), "a reset button shows in " .. d.label)
    end
  end
  A.UI.OpenSettings("data", "danger"); tickSeconds(0.2)
  check(visibleButton("Erase all records...") and visibleButton("Reset everything I made..."), "the Danger block lacks its buttons")
  clickReveal(sp, "Reset settings...")
  local dlg = _G.AHLedgerResetDialog
  tickSeconds(0.2); checkNoErrors("reset settings dialog")
  check(dlg and dlg:IsShown(), "Reset settings... should open its dialog")
  check(sset.scale ~= nil, "nothing is reset before the dialog's button")
  local lines = SE.ResetLines(false)
  local dtext = dlg and (dlg.clear:GetText() .. "\n" .. dlg.keep:GetText()) or ""
  for _, l in ipairs(lines.clear) do check(dlg and dlg.clear:GetText():find(l, 1, true), "the dialog does not list as cleared: " .. l) end
  for _, l in ipairs(lines.keep) do check(dlg and dlg.keep:GetText():find(l, 1, true), "the dialog does not list as kept: " .. l) end
  check(dtext:find("Watch groups", 1, true) and dlg.intro:GetText():find("kept to restore", 1, true), "the dialog names what it keeps and that your settings are kept")
  check(dlg.keep:GetText():find("Price history and archive limits", 1, true), "the dialog should list the shared data settings as kept")
  check(not visibleButton("Restore settings from before the reset"), "the Danger restore button shows before any reset")
  local safetyBefore = AHLEDGER_BAK and AHLEDGER_BAK.safety
  click(visibleButton("Reset settings"), "dialog Reset settings")
  tickSeconds(0.3); checkNoErrors("reset settings")
  check(not dlg:IsShown(), "the dialog closes on reset")
  check(sset.scale == nil and sset.textSize == nil and sset.defaultTab == nil and A.Chime.Enabled(sset), "Reset settings left settings behind (the deal chime goes back on)")
  check(not (sset.minimap and sset.minimap.angle) and sset.modules == nil, "Reset settings left the minimap button or module settings")
  check(A.Tooltip.Config().period == A.Tooltip.Defaults().period and sset.skin == "stone", "Reset settings left tooltip/skin behind")
  check(sset.ignoredChars and sset.ignoredChars["Someone-Realm"] and sset.phaseMarkers and sset.phaseMarkers[1].label == "P2", "Reset settings should keep ignored characters and phase markers")
  check(A.Mode.Pro() and view.gob:GetChecked() == true, "Reset settings should keep Goblinomics mode")
  check(view.page == "settings" and sset.settingsSection == "data" and sset.setupDone == true, "Reset settings should keep the page, section and setup done")
  check(win:GetScale() == 1 and select(2, A.UI.Skin.Fonts.base:GetFont()) == baseSize, "Reset settings did not re-apply scale and text size")
  check(#A.DB.Get().sales == nsales, "Reset settings erased records")
  check((AHLEDGER_BAK and AHLEDGER_BAK.safety) == safetyBefore, "a reset must leave the safety slot alone")
  local toast = _G.AHLedgerResetToast
  check(toast and toast:IsShown() and toast.restore:IsShown() and toast.text:GetText():find("arlier settings are kept", 1, true), "the toast should offer Restore")
  -- the toast shows once: reopening the window does not bring it back; the Danger block keeps the way back
  win:Hide(); tickSeconds(0.1); win:Show(); tickSeconds(0.2)
  check(not toast:IsShown(), "the toast came back when the window reopened")
  A.UI.OpenSettings("data", "danger"); tickSeconds(0.2)
  check(visibleButton("Restore settings from before the reset"), "the Danger block lacks the restore button while a copy is kept")
  clickReveal(sp, "Restore settings from before the reset")
  tickSeconds(0.3); checkNoErrors("danger restore")
  check(sset.scale == 1.1 and sset.textSize == "small" and sset.defaultTab == "stats" and sset.modules and sset.modules.stats == false and sset.dealChime == false, "Restore did not bring the settings back")
  check(win:GetScale() == scaled and select(2, A.UI.Skin.Fonts.base:GetFont()) ~= baseSize, "Restore did not apply the scale and text size live")
  check(#A.DB.Get().sales == nsales, "Restore changed the records")
  check(A.Settings.UndoInfo() == nil and not visibleButton("Restore settings from before the reset"), "the restore button should go once used")
  check((AHLEDGER_BAK and AHLEDGER_BAK.safety) == safetyBefore, "a restore must leave the safety slot alone")
  A.UI.OpenSettings("data", "danger"); tickSeconds(0.2)
  clickReveal(sp, "Reset everything I made...")
  tickSeconds(0.2); checkNoErrors("reset everything dialog")
  check(dlg:IsShown() and dlg.keep:GetText():find("Profiles", 1, true) and dlg.clear:GetText():find("Phase markers", 1, true), "Reset everything lists phase markers as cleared")
  check(dlg.clear:GetText():find("First-time setup runs again", 1, true), "Reset everything should say first-time setup runs again")
  click(visibleButton("Reset everything"), "dialog Reset everything")
  tickSeconds(0.3); checkNoErrors("reset everything")
  check(sset.scale == nil and not (sset.ignoredChars and next(sset.ignoredChars)) and sset.phaseMarkers == nil, "Reset everything left settings or what you made")
  check(not A.Mode.Pro() and view.gob:GetChecked() == false, "Reset everything should go back to Ledger mode and clear the nav switch")
  check(sset.setupDone == nil and view.page == "setup" and sset.settingsSection == "data", "Reset everything should open setup and keep the Settings section")
  check((AHLEDGER_BAK and AHLEDGER_BAK.safety) == safetyBefore, "Reset everything must leave the safety slot alone")
  check(toast:IsShown() and toast.restore:IsShown() and toast:GetFrameStrata() == "DIALOG", "the toast offers Restore above setup after Reset everything")
  local ncandles2 = 0
  for _ in pairs(A.DB.Get().candles) do ncandles2 = ncandles2 + 1 end
  check(ncandles2 == ncandles and ncandles > 0, "the resets erased price candles")
  -- Restore after Reset everything brings setupDone and the mode back and leaves setup for Settings
  click(toast.restore, "toast Restore after Reset everything"); tickSeconds(0.3); checkNoErrors("restore after reset everything")
  sset = A.DB.Get().settings
  check(sset.setupDone == true and A.Mode.Pro() and sset.phaseMarkers and sset.phaseMarkers[1].label == "P2", "Restore after Reset everything did not bring setup done, the mode and phase markers back")
  check(view.page == "settings" and sset.settingsSection == "data" and toast:IsShown() and toast.text:GetText():find("Settings restored", 1, true),
    "Restore after Reset everything should leave setup for Settings and say so")
  click(toast.ok, "toast OK")
  A.Mode.Set(false); tickSeconds(0.2)
  -- Reset everything once more: Skip setup leaves it set up, and the cog reopens Settings on its section
  A.UI.OpenSettings("data", "danger"); tickSeconds(0.2)
  clickReveal(sp, "Reset everything I made..."); tickSeconds(0.2)
  click(visibleButton("Reset everything"), "dialog Reset everything again"); tickSeconds(0.3)
  check(view.page == "setup", "Reset everything should open setup again")
  click(toast.ok, "toast OK")
  click(visibleButton("Skip setup"), "Skip setup after Reset everything"); tickSeconds(0.3)
  sset = A.DB.Get().settings
  check(sset.setupDone == true and view.page ~= "setup", "Skip setup after Reset everything did not close setup")
  click(view.gear, "settings cog after setup"); tickSeconds(0.3)
  check(view.page == "settings" and sp.section == "data" and sp:TabOf("data") == "danger", "the cog should reopen Settings on its section and tab after setup")
  -- Data section: archive counts and the restore button
  click(sp.rows.data, "settings Data")
  click(sp.tabBars.data.buttons.backups, "Data & backups > Backups tab")
  tickSeconds(0.3); checkNoErrors("settings data")
  check(visibleTexts():find("Archive records older than", 1, true), "Data section lacks the archive setting")
  local arDb, arSales = A.DB.Get(), #A.DB.Get().sales
  A.Archive.Run(arDb, 1, time() + 3650 * 86400) -- everything is "old"
  sp:Refresh()
  tickSeconds(0.3)
  check(#arDb.sales == 0 and A.Archive.Counts(arDb).sales == arSales, "archive run did not move the sales")
  check(visibleTexts():find("Archived:", 1, true), "Data section does not show archived counts")
  check(#A.Query.Activity(arDb, "all", nil, time()) > 0, "archived records vanished from the activity feed")
  clickReveal(sp, "Restore archived records")
  tickSeconds(0.3); checkNoErrors("archive restore")
  check(#arDb.sales == arSales and next(arDb.archive) == nil, "restore button did not bring the records back")
  -- size readout, export and import string dialogs
  click(sp.tabBars.data.buttons.prices, "Data & backups > Price history tab")
  clickReveal(sp, "Measure saved data size")
  tickSeconds(0.3); checkNoErrors("size readout")
  check(visibleTexts():find("Records: ~", 1, true) and visibleTexts():find("Total: ~", 1, true), "size readout missing")
  click(sp.tabBars.data.buttons.export, "Data & backups > Export tab")
  clickReveal(sp, "Export string...")
  tickSeconds(0.3); checkNoErrors("export string")
  check(AHLedgerExportFrame and AHLedgerExportFrame.edit:GetText():find("^AHLX1:"), "export dialog lacks the string")
  local exported = AHLedgerExportFrame.edit:GetText()
  AHLedgerExportFrame:Hide(); tickSeconds(0.1)
  click(sp.tabBars.data.buttons.import, "Data & backups > Import tab")
  clickReveal(sp, "Import string...")
  tickSeconds(0.3); checkNoErrors("import string")
  check(AHLedgerDataImportFrame and AHLedgerDataImportFrame:IsShown(), "import dialog not shown")
  AHLedgerDataImportFrame.edit:SetText(exported)
  check(AHLedgerDataImportFrame.merge:IsEnabled(), "import dialog rejects a valid string")
  AHLedgerDataImportFrame.edit:SetText("AHLX1:00000000:3:xxxx")
  check(not AHLedgerDataImportFrame.merge:IsEnabled(), "import dialog accepts a bad string")
  AHLedgerExportFrame:Hide(); AHLedgerDataImportFrame:Hide()
end
-- AHL-175: the nine-section Settings structure
do
  local sp = view.pages.settings
  local P = A.Prices
  local popups = {}
  local realShow = StaticPopup_Show
  StaticPopup_Show = function(which, text, _, data) popups[#popups + 1] = { which = which, text = text, data = data } end
  local function lastPopup() return popups[#popups] end
  local function open(section, tab) A.UI.OpenSettings(section, tab); tickSeconds(0.3); checkNoErrors("open settings " .. section) end
  local function textOf(f) return f.fs and f.fs:GetText() end
  local function checkBox(label)
    for _, e in ipairs(PG.frameOrder()) do
      if e.f.box and e.f.tick and visible(e.f) and textOf(e.f) == label then return e.f end
    end
  end
  -- the cog on a control's row (it sits in the cog column right of the control), nil when there is none on screen
  local function cogOf(ctl)
    local ref = ctl.box or ctl
    local _, cy = ref:GetCenter()
    for _, g in ipairs(sp.gears) do
      local _, gy = g.cog:GetCenter()
      if visible(g.cog) and gy and math.abs(gy - cy) < 2 and math.abs(g.cog:GetLeft() - ref:GetRight() - 6) < 1 then return g.cog end
    end
  end
  local function openCog(ctl, what)
    local cog = cogOf(ctl)
    check(cog, what .. ": no cog on the row")
    if cog then click(reveal(sp, cog), what .. " cog"); tickSeconds(0.2) end
  end
  A.Mode.Set(false); tickSeconds(0.2)
  if view.page ~= "settings" then A.UI.OpenSettings("general"); tickSeconds(0.2) end

  -- every settings key has its control in the section and tab SE.WHERE names
  A.Mode.Set(true); tickSeconds(0.2)
  A.UI.OpenSettings("general"); tickSeconds(0.2)
  for key, where in pairs(SE.WHERE) do
    local at = sp.keys[key]
    check(at, "settings page has no control for " .. key)
    if at then
      check(at[1] == where[1] and at[2] == where[2], "control for " .. key .. " is in " .. tostring(at[1]) .. "/" .. tostring(at[2]) .. ", want " .. where[1] .. "/" .. tostring(where[2]))
    end
  end
  for key in pairs(SE.NO_CONTROL) do check(not sp.keys[key], key .. " has no control but the page tags one") end
  -- FAL-299: every control is reachable by a player: its section and tab open, with every cog opened by "Expand less
  -- common settings", show it
  sset.settingsExpand = true
  local onlyWhen = { font = A.Ellesmere.Loaded } -- a row the page shows only with something installed
  for key, where in pairs(SE.WHERE) do
    local ctl = sp.keys[key] and sp.keys[key].control
    if ctl and (not onlyWhen[key] or onlyWhen[key]()) then
      open(where[1], where[2])
      check(sp.section == where[1] and (not where[2] or sp:TabOf(where[1]) == where[2]),
        "opening " .. key .. " did not land on " .. where[1] .. "/" .. tostring(where[2]))
      check(visible(ctl), "the control for " .. key .. " is not shown on " .. where[1] .. "/" .. tostring(where[2]) .. " with every cog open")
    end
  end
  sset.settingsExpand = nil

  -- Min profit: a typed amount is stored in copper, junk keeps the saved value, empty turns it off
  do
    open("goblinomics", "sniper")
    check(visibleTexts():find("Min profit", 1, true), "min profit per deal is not above the Goblinomics tabs")
    local e = sp.keys.dealMinProfit.control.edit
    local function enter(text) e:SetText(text); e:GetScript("OnEditFocusLost")(e) end
    enter("2g 50s"); check(sset.dealMinProfit == 25000, "min profit per deal: 2g 50s is not 25000 copper")
    enter("lots"); tickSeconds(0.2)
    check(sset.dealMinProfit == 25000, "min profit per deal: junk changed the saved value")
    check(e:GetText() == "2g 50s", "min profit per deal: the field does not show the saved amount after junk")
    enter("50s"); check(sset.dealMinProfit == 5000, "min profit per deal: 50s is not 5000 copper")
    enter("200000000g"); check(sset.dealMinProfit == nil, "min profit per deal: an amount the floor reads as off is not stored")
    enter("50s"); enter(""); check(sset.dealMinProfit == nil, "min profit per deal: empty does not turn it off")
  end

  -- UI.OpenSettings selects a section and a Goblinomics tab, and never closes the page
  open("goblinomics", "crafts")
  check(view.page == "settings" and sp.section == "goblinomics" and sset.settingsGoblinTab == "crafts", "OpenSettings did not select Goblinomics > Crafts")
  check(visibleTexts():find("Crafts per Auctionator list", 1, true) and not visibleTexts():find("Default buy price", 1, true), "the Crafts tab is not showing alone")
  open("goblinomics", "vendor")
  check(sset.settingsGoblinTab == "vendor" and visibleTexts():find("List gear to use then vendor", 1, true), "OpenSettings did not select the Vendor tab")
  check(view.page == "settings", "a second OpenSettings must not leave the page")
  -- a tab for a module that is off shows the banner, dims its controls and a click turns the module on
  A.Modules.Set("crafts", false); open("goblinomics", "crafts")
  check(visibleTexts():find("Crafts is off", 1, true), "no banner for the Crafts module being off")
  local cb = sp.keys.craftBatch.control
  check(cb and not cb:IsEnabled() and cb:GetParent():GetAlpha() < 1, "a module-off setting should be greyed and disabled")
  clickReveal(sp, "Turn on"); tickSeconds(0.2)
  check(A.Modules.On("crafts") and not visibleTexts():find("Crafts is off", 1, true), "Turn on did not switch the module on and drop the banner")
  check(sp.keys.craftBatch.control:IsEnabled(), "the Crafts settings should be live again")
  -- the module switch links to its settings
  open("modules")
  local link
  for _, e in ipairs(PG.frameOrder()) do if visible(e.f) and textOf(e.f) == "Settings >" and e.f._cname == "Button" then link = e.f; break end end
  check(link, "Modules has no Settings > link")
  A.Mode.Set(false); tickSeconds(0.2)
  open("general")
  check(sp.section == "general", "Ledger mode: a Goblinomics-only target falls back to General")
  A.UI.OpenSettings("goblinomics", "sniper"); tickSeconds(0.2)
  check(sp.section == "general", "OpenSettings(goblinomics) in Ledger mode should land on General, got " .. tostring(sp.section))

  -- no frame is created when the text size or a setting changes (the old page rebuilt every control)
  do
    local made, orig = 0, CreateFrame
    CreateFrame = function(...) made = made + 1; return orig(...) end
    open("look")
    local snapshot = made
    for _, key in ipairs({ "large", "smaller", "normal" }) do
      SE.SetTextSize(sset, key); A.UI.Skin.ApplyTextSize(SE.TextOffset(sset)); A.UI.RefreshSettings(); tickSeconds(0.2)
    end
    local with0 = sset.includeTransfers
    sset.includeTransfers = not with0; A.Data.Changed(); tickSeconds(0.2)
    sset.includeTransfers = with0; A.Data.Changed(); tickSeconds(0.2)
    for _, k in ipairs({ "general", "chat", "data", "look" }) do open(k) end
    CreateFrame = orig
    check(made == snapshot, "Settings created " .. (made - snapshot) .. " frames while refreshing")
  end

  -- Characters & tags: the lists are not capped and scroll
  do
    local realChars = A.Query.Chars
    local names = {}
    for i = 1, 20 do names[i] = string.format("Alt%02d-Realm", i) end
    A.Query.Chars = function() return names end
    local tagsBefore = #A.Tags.List(A.DB.Get())
    for i = 1, 14 do A.Tags.Create(A.DB.Get(), "Tag " .. i) end
    open("people", "chars")
    check(#sp.charList.items == 20 and sp.charList.rows[20]:IsShown(), "the character list should hold all 20 characters")
    check(#sp.tagList.items == tagsBefore + 14, "the tag list should hold all " .. (tagsBefore + 14) .. " tags")
    check(sp.charList.frame:GetVerticalScrollRange() > 0, "20 characters should scroll in their list")
    local x, y = sp.charList.frame:GetCenter()
    reveal(sp, sp.charList.frame)
    x, y = sp.charList.frame:GetCenter()
    PG.wheel(x, PG.SH - y, -3)
    check(sp.charList.frame:GetVerticalScroll() > 0, "the mouse wheel did not scroll the character list")
    sp.charList.frame:SetVerticalScroll(0); tickSeconds(0.3)
    local row = sp.charList.rows[1]
    click(reveal(sp, row.cb), "ignore the first character"); tickSeconds(0.2)
    check(A.Query.IsIgnored(names[1]), "the check box did not ignore the character")
    A.Query.SetIgnored(sset, names[1], false)
    A.Query.Chars = realChars
    for i = 1, 14 do A.Tags.Delete(A.DB.Get(), "Tag " .. i) end
    A.Data.Changed(); tickSeconds(0.2)
  end
  -- watch groups: create, rename and delete from Settings
  do
    open("people", "groups")
    local before = #sp.groupList.items
    StaticPopupDialogs["AHLEDGER_NEW_GROUP"].OnAccept({ editBox = { GetText = function() return "Herbs" end } }, nil)
    A.Data.Changed(); tickSeconds(0.2)
    check(#sp.groupList.items == before + 1, "a new watch group should be listed in Settings")
    local g = sp.groupList.items[#sp.groupList.items]
    check(g.name == "Herbs", "the new group is named Herbs")
    popups = {}
    local grow = sp.groupList.rows[#sp.groupList.items]
    click(reveal(sp, grow.ren), "rename the new group")
    check(lastPopup() and lastPopup().which == "AHLEDGER_RENAME_GROUP", "Rename opens the rename popup")
    StaticPopupDialogs["AHLEDGER_RENAME_GROUP"].OnAccept({ editBox = { GetText = function() return "Flowers" end } }, { id = g.id })
    A.Data.Changed(); tickSeconds(0.2)
    check(sp.groupList.items[#sp.groupList.items].name == "Flowers", "the rename did not reach the list")
    StaticPopupDialogs["AHLEDGER_DELETE_GROUP"].OnAccept(nil, { id = g.id })
    A.Data.Changed(); tickSeconds(0.2)
    check(#sp.groupList.items == before, "deleting the group should drop it from the list")
    checkNoErrors("watch groups in settings")
  end

  -- FAL-294: Settings lists the kept and ignored items; Remove lets one go, Clear all asks first
  do
    local db = A.DB.Get()
    A.Kept.Set(db, 4306, true); A.Kept.Set(db, 2318, true)
    A.IgnoredItems.Set(db, 2589, true); A.IgnoredItems.Set(db, 14047, true); A.IgnoredItems.Set(db, 4306, true)
    open("people", "ignored"); tickSeconds(0.3)
    check(#sp.keptList.items == 1 and sp.keptList.items[1] == 2318 and #sp.ignoredList.items == 3,
      "Settings lists both item marks and never shows an ignored item as kept")
    local first = sp.ignoredList.items[1]
    local row = sp.ignoredList.rows[1]
    click(reveal(sp, row.del), "remove the first ignored item"); tickSeconds(0.3)
    check(not A.IgnoredItems.Is(db, first) and #sp.ignoredList.items == 2, "Remove should drop the item from the ignored list")
    check(A.Kept.Is(db, 2318) and not A.Kept.Is(db, first), "removing an ignored mark does not change the kept list")
    popups = {}
    clickReveal(sp, "Clear all ignored items...")
    check(lastPopup() and lastPopup().which == "AHLEDGER_CLEAR_IGNORED", "Clear all asks before it clears the ignored items")
    check(A.IgnoredItems.Count(db) == 2, "nothing is cleared before the player accepts")
    StaticPopupDialogs["AHLEDGER_CLEAR_IGNORED"].OnAccept(); tickSeconds(0.3)
    check(A.IgnoredItems.Count(db) == 0 and #sp.ignoredList.items == 0, "accepting Clear all should empty the ignored list")
    popups = {}
    open("people", "kept")
    clickReveal(sp, "Clear all kept items...")
    check(lastPopup() and lastPopup().which == "AHLEDGER_CLEAR_KEPT", "Clear all asks before it clears the kept items")
    StaticPopupDialogs["AHLEDGER_CLEAR_KEPT"].OnAccept(); tickSeconds(0.3)
    check(#A.Kept.List(db) == 0 and #sp.keptList.items == 0, "accepting Clear all should empty the kept list")
    checkNoErrors("kept and ignored lists in settings")
  end

  -- Chat & alerts: price check channels store only what differs from the defaults
  do
    open("chat", "alerts")
    sset.priceCheck = true; A.Data.Changed(); tickSeconds(0.3)
    check(not checkBox("Guild"), "the price check channels should sit behind the cog on Answer !pc")
    openCog(sp.keys.priceCheck.control, "price checks")
    local guild = checkBox("Guild")
    check(guild, "price check channel check boxes are missing")
    if guild then
      reveal(sp, guild)
      click(guild, "Guild channel"); tickSeconds(0.3)
      check(sset.priceCheckChannels and sset.priceCheckChannels.guild == true, "Guild on was not stored")
      click(guild, "Guild channel off"); tickSeconds(0.3)
      check(sset.priceCheckChannels == nil, "back to the default should drop priceCheckChannels")
    end
    sset.priceCheck = nil; A.Data.Changed(); tickSeconds(0.3)
    local whisper = checkBox("Whispers")
    check(whisper and not whisper:IsEnabled(), "channel check boxes should grey out while price checks are off")
  end

  -- Data & backups: restore buttons ask first
  do
    local db = A.DB.Get()
    A.DB.Safety("settings test")
    open("data", "backups")
    local info = A.DB.BackupInfo()
    check(info.safety, "no safety copy to restore")
    local sales = #db.sales
    popups = {}
    clickReveal(sp, "Restore safety copy...")
    check(lastPopup() and lastPopup().which == "AHLEDGER_RESTORE_BACKUP" and lastPopup().data == "safety", "Restore safety copy should ask first")
    check(lastPopup() and lastPopup().text:find("not kept", 1, true), "the safety restore warns the current state is not kept")
    check(#A.DB.Get().sales == sales, "nothing is restored before Accept")
    popups = {}
    if info.prev then
      clickReveal(sp, "Restore previous session...")
      check(lastPopup() and lastPopup().data == "prev" and lastPopup().text:find("safety copy first", 1, true), "the previous-session restore says a safety copy is taken first")
    end
    local calls = 0
    local realRestore = A.DB.Restore
    A.DB.Restore = function(which) calls = calls + 1; check(which == "safety", "restore asked for " .. tostring(which)); return true end
    StaticPopupDialogs["AHLEDGER_RESTORE_BACKUP"].OnAccept(nil, "safety")
    A.DB.Restore = realRestore
    check(calls == 1, "Accept should restore once")
    StaticPopupDialogs["AHLEDGER_RESTORE_BACKUP"].OnAccept(nil, nil)
  end

  -- price history limits: a smaller one asks first, one that loses nothing applies
  do
    local db = A.DB.Get()
    local today = A.Market.DayOf(time())
    db.candles["900"] = { [today - 400] = { c = 1, n = 1 }, [today - 3] = { c = 2, n = 1 } }
    sset.candleDays, sset.candleWeeks = nil, nil
    open("data", "prices")
    popups = {}
    check(not visible(sp.keys.candleWeeks.control), "the weekly history limit should sit behind the cog on the daily one")
    openCog(sp.keys.candleDays.control, "days to keep price candles")
    local weeks = sp.keys.candleWeeks.control
    reveal(sp, weeks)
    weeks.edit:SetText("200"); weeks.edit:GetScript("OnEnterPressed")(weeks.edit); weeks.edit:GetScript("OnEditFocusLost")(weeks.edit)
    check(sset.candleWeeks == 200 and #popups == 0, "a longer weekly limit applies without asking")
    local days = sp.keys.candleDays.control
    PG.menu = nil
    pickFromDropdown(reveal(sp, days), "30d")
    local pop = lastPopup()
    check(pop and pop.which == "AHLEDGER_PRICE_RETENTION", "a smaller daily limit should ask first")
    check(db.candles["900"][today - 400] ~= nil and (sset.candleDays or P.DEFAULT_DAYS) == P.DEFAULT_DAYS, "nothing is pruned or stored before Accept")
    check(pop and pop.text:find("cannot be undone", 1, true), "the prompt says price history is not in the backups")
    StaticPopupDialogs["AHLEDGER_PRICE_RETENTION"].OnAccept(nil, pop.data)
    check(sset.candleDays == 30 and db.candles["900"][today - 400] == nil, "Accept should store the limit and prune")
    popups = {}
    pickFromDropdown(reveal(sp, sp.keys.candleDays.control), "90d")
    check(#popups == 0 and sset.candleDays == 90, "a larger limit applies directly")
    sset.candleDays, sset.candleWeeks = nil, nil
    db.candles["900"] = nil
  end

  -- record every Auctionator item follows record prices, and keeps AHL-179's warning
  do
    open("data", "prices")
    local all = sp.keys.recordAllPrices.control
    sset.recordPrices = false; A.Data.Changed(); tickSeconds(0.3)
    check(not all:IsEnabled(), "Record every item should be disabled while prices are not recorded")
    sset.recordPrices = nil; A.Data.Changed(); tickSeconds(0.3)
    check(all:IsEnabled(), "Record every item should be live while prices are recorded")
  end

  -- the erase prompt says where the safety copy comes back
  local erase = StaticPopupDialogs["AHLEDGER_ERASE_ALL"].text
  check(erase:find("A safety copy is kept; restore it from Data & backups > Backups.", 1, true) and not erase:find("cannot be undone", 1, true),
    "the erase prompt should name the safety copy and Data & backups > Backups")

  -- the Mail helper block is in Chat & alerts, next to the mail warning; its link lands on it and it greys with its module
  do
    A.UI.OpenSettings("profiles"); tickSeconds(0.3)
    check(sp.section == "general" and sp:TabOf("general") == "profiles" and visibleButton("New blank profile..."), "OpenSettings(profiles) should open General > Profiles")
    A.UI.OpenSettings("mail"); tickSeconds(0.3)
    check(sp.section == "chat" and sp:TabOf("chat") == "mail", "OpenSettings(mail) should open Chat & alerts > Mail helper")
    check(sp.keys.dealChime and sp.keys.dealChime[1] == "chat" and sp.keys.dealChime.control, "the deal chime row is on Chat & alerts")
    check(sp.keys.mailRoutes and sp.keys.mailRoutes[1] == "chat" and sp.keys.mailRoutes[2] == "mail", "the Mail helper rows are tagged chat/mail")
    local ctl = sp.keys.mailRoutes.control
    check(ctl and ctl.edit:IsEnabled(), "the Mail helper rows are live while the module is on")
    A.Modules.Set("mailhelper", false); tickSeconds(0.3)
    check(visibleTexts():find("Mail helper is off", 1, true) and not ctl.edit:IsEnabled(), "the Mail helper rows grey out while its module is off")
    A.Modules.Set("mailhelper", true); tickSeconds(0.3)
    check(ctl.edit:IsEnabled(), "the Mail helper rows are live again with the module on")
    open("modules")
    local n = 0
    for _, e in ipairs(PG.frameOrder()) do if visible(e.f) and textOf(e.f) == "Settings >" and e.f._cname == "Button" then n = n + 1 end end
    check(sp.moduleRows.mailhelper and sp.moduleRows.mailhelper.link and sp.moduleRows.mailhelper.link:IsShown(), "the Mail helper switch has a Settings > link")
  end

  -- review fixes: the sell price option never greys; actions gate with their block; one action width per section
  do
    A.Modules.Set("tooltip", false); open("tooltips")
    local hide = checkBox("Hide the vendor sell price line")
    local last = checkBox("Last sold and last bought under Auctionator's prices")
    check(hide and hide:IsEnabled() and hide:GetAlpha() == 1, "Hide the vendor sell price line should stay live with the Tooltips module off")
    check(last and not last:IsEnabled(), "the Ledger lines should grey out with the Tooltips module off")
    -- FAL-392: the check sits under the What shows heading (above the gated rows), no Vendor price heading, and toggles with the module off
    check(not visibleTexts():find("Vendor price", 1, true), "no Vendor price heading on the Tooltips tab")
    local wsHead
    for _, e in ipairs(PG.frameOrder()) do
      if visible(e.f) and textOf(e.f) == "What shows" and e.f:GetTop() then wsHead = e.f end
    end
    check(wsHead and hide and hide:GetTop() < wsHead:GetTop() and hide:GetTop() > last:GetTop(), "the hide-sell-price check sits under What shows, before the gated rows")
    local before = A.Tooltip.Config().hideSellPrice
    click(hide, "Hide the vendor sell price line")
    check(A.Tooltip.Config().hideSellPrice == not before, "toggling the sell price check with the Tooltips module off sets hideSellPrice")
    click(hide, "Hide the vendor sell price line")
    check(A.Tooltip.Config().hideSellPrice == before, "toggling it back restores hideSellPrice")
    A.Modules.Set("tooltip", true)
    -- FAL-511: the page opens with the Item tooltip lines switch (the Modules page's switch), the lines sit under topic
    -- headings and every row has a (?) that says what it shows
    do
      local T, Mod = A.Tooltip, A.Modules
      Mod.Set("tooltip", true); open("tooltips")
      local btns = sp.tipLines
      local function scrollTo(f)
        sp.scroll:SetVerticalScroll(0); tickSeconds(0.1)
        local _, fy = f:GetCenter()
        local cy, ch = select(2, sp.scroll:GetCenter()), sp.scroll:GetHeight()
        if fy < cy - ch / 2 + 30 then sp.scroll:SetVerticalScroll(sp.scroll:GetVerticalScroll() + (cy - ch / 2 + 50 - fy)); tickSeconds(0.1) end
      end
      local function squash(s) return (tostring(s):gsub("%s+", " ")) end
      local master = sp.tipMaster
      check(master and visible(master) and master:GetChecked() and textOf(master) == "Item tooltip lines", "Settings > Tooltips opens without the Item tooltip lines switch on")
      check(master and master:GetTop() > btns[T.LINES[1].key]:GetTop(), "the Item tooltip lines switch sits above the lines")
      -- a heading above each group's lines
      for _, g in ipairs(T.GROUPS) do
        local first
        for _, l in ipairs(T.LINES) do if l.group == g.key then first = first or btns[l.key] end end
        scrollTo(first)
        check(visibleTexts():find(g.label:upper(), 1, true), "Settings > Tooltips has no " .. g.label .. " heading")
      end
      -- a (?) on every line row (and the Disenchant AH), with its help line on a real hover
      for _, l in ipairs(T.LINES) do
        local b = btns[l.key]
        check(b and b.help and b.help.text == l.help, l.key .. ": the row has no (?) with its help line")
      end
      check(sp.tipDEAH and sp.tipDEAH.help, "the Disenchant AH row has no (?)")
      -- the Period, Trend threshold and Low supply rows have a (?) as well: a (?) sits beside each of their controls
      do
        local want = { [A.L["Period"]] = false, [A.L["Trend threshold (%)"]] = false, [A.L["Low supply below (avg listed)"]] = false }
        local function walk(f)
          for _, c in ipairs({ f:GetChildren() }) do
            if c.help == nil and c.fs and c.fs.GetText and c.fs:GetText() == "(?)" and c.text then
              for label in pairs(want) do
                if c.text == (label == A.L["Period"] and A.L["The time span the lines are read over: market value, volatility, volume and your sales. The trend reads the last day."]
                  or label == A.L["Trend threshold (%)"] and A.L["The change in percent from which the trend reads rising or falling."]
                  or A.L["Fewer units than this on the AH, on average, count as low supply."]) then want[label] = true end
              end
            end
            walk(c)
          end
        end
        walk(sp.scroll:GetScrollChild())
        for label, found in pairs(want) do check(found, "Settings > Tooltips: the " .. label .. " row has no (?)") end
      end
      -- the Item tooltip lines switch is on the Modules page too; searching its name gives one hit, not two
      do
        local named = 0
        for _, h in ipairs((SE.Search(sp.index, "item tooltip lines"))) do
          if h.text == "Item tooltip lines" then named = named + 1 end
        end
        check(named == 1, "searching Item tooltip lines should find the switch once, found it " .. named .. " times")
      end
      for _, b in ipairs({ btns.verdict, btns.droppedBy, sp.tipDEAH }) do
        scrollTo(b)
        local hx, hy = b.help:GetCenter()
        PG.mouseMove(hx + 400, PG.SH - hy + 300); tickSeconds(0.05)
        PG.mouseMove(hx, PG.SH - hy); tickSeconds(0.25)
        local tip = visible(GameTooltip) and squash(tipText()) or ""
        GameTooltip:Hide()
        check(tip:find(squash(b.help.text), 1, true), "hovering the (?) shows its help line, got: " .. tip)
        check(not tip:find("click", 1, true), "the (?) tooltip is the help line, not the button's mode list: " .. tip)
      end
      sp.scroll:SetVerticalScroll(0); tickSeconds(0.1)
      -- an item hover: the Ledger block goes with the switch
      local sale = A.DB.Get().sales[1]
      check(sale and sale.itemID, "no seeded sale to hover")
      local saveTDP, saveEnum, setLink = TooltipDataProcessor, Enum, GameTooltip.SetHyperlink
      local post
      TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) post = fn end, AddLinePreCall = function() end }
      Enum = { TooltipDataType = { Item = 0 } }
      T.Install()
      TooltipDataProcessor, Enum = saveTDP, saveEnum
      rawset(GameTooltip, "HookScript", false) -- no deferred OnUpdate in the playground: the block goes on in the post call
      GameTooltip.SetHyperlink = function(self, link, ...)
        local ok = setLink(self, link, ...)
        rawset(self, "GetItem", function() return nil, link end)
        if post and ok ~= false then post(self, { id = tonumber(tostring(link):match("item:(%d+)")) }) end
        return ok
      end
      local function hover()
        PG.fire(GameTooltip, "OnTooltipCleared") -- the playground does not clear the tooltip between two fills
        GameTooltip:SetOwner(UIParent, "ANCHOR_CURSOR"); GameTooltip:SetHyperlink(("|cffffffff|Hitem:%d::::::::|h[%s]|h|r"):format(sale and sale.itemID or 0, sale and sale.itemName or "Item")); tickSeconds(0.3)
        local t = tipText(); GameTooltip:Hide(); return t
      end
      local cfg = T.Config()
      local soldMode = cfg.lines.sold
      cfg.lines.sold = "always"
      local first = hover()
      check(first:find("Ledger", 1, true), "an item hover lacks the Ledger block with the switch on: " .. first)
      click(master, "Item tooltip lines switch")
      check(not Mod.On("tooltip") and not master:GetChecked(), "the switch did not turn the Item tooltip lines module off")
      check(not hover():find("Ledger", 1, true), "the Ledger block stays on an item hover with the switch off")
      check(not btns.verdict:IsEnabled() and not sp.tipDEAH:IsEnabled(), "the line buttons stay live with the switch off")
      local hide = checkBox("Hide the vendor sell price line")
      check(hide and hide:IsEnabled(), "the sell price check should stay live with the switch off")
      check(not visibleTexts():find("Item tooltip lines is off", 1, true), "the page says the module is off in a banner as well as on its switch")
      open("modules")
      check(sp.moduleRows.tooltip and not sp.moduleRows.tooltip.check:GetChecked(), "the Modules page does not show Item tooltip lines off")
      open("tooltips")
      check(not sp.tipMaster:GetChecked(), "the switch is not off when the page is opened again")
      Mod.Set("tooltip", true); tickSeconds(0.3) -- the Modules page turns it on again
      check(sp.tipMaster:GetChecked() and btns.verdict:IsEnabled(), "the switch and the lines do not follow the Modules page")
      check(hover():find("Ledger", 1, true), "the Ledger block is not back on an item hover with the module on")
      cfg.lines.sold = soldMode
      GameTooltip.SetHyperlink = setLink
      rawset(GameTooltip, "GetItem", nil); rawset(GameTooltip, "HookScript", nil)
      checkNoErrors("tooltip master switch")
    end
    A.Modules.Set("mailhelper", false); open("mail")
    local reset = visibleButton("Reset panel position")
    check(reset and not reset:IsEnabled(), "Reset panel position should be disabled while the Mail helper is off")
    A.Modules.Set("mailhelper", true); tickSeconds(0.3)
    check(reset and reset:IsEnabled(), "Reset panel position should be live with the Mail helper on")

    -- one action width per tab, so the notes beside them line up
    open("data")
    local want = {
      export = { "Export string...", "Export CSV..." },
      import = { "Import string...", "Import Auctionator history", "Import Journalator history", "Import TSM CSV...", "Undo last import" },
      backups = { "Restore safety copy...", "Restore previous session...", "Restore archived records" },
      prices = { "Measure saved data size" },
      danger = { "Reset settings...", "Erase all records..." },
    }
    for _, t in ipairs(SE.TABS.data) do
      click(sp.tabBars.data.buttons[t.key], "Data & backups > " .. t.label); tickSeconds(0.2)
      local w0
      for _, label in ipairs(want[t.key]) do
        local b = visibleButton(label)
        check(b, "Data & backups > " .. t.label .. " lacks " .. label)
        if b then
          w0 = w0 or b:GetWidth()
          check(math.abs(b:GetWidth() - w0) < 0.5, string.format("Data & backups > %s: %s is %.0f wide, the others %.0f", t.label, label, b:GetWidth(), w0))
        end
      end
    end
    -- the CSV note names the page the table comes from
    goTo("Activity", "activity")
    click(view.gear, "cog from Activity"); tickSeconds(0.3); open("data", "export")
    check(visibleTexts():find("Exports the Activity table.", 1, true), "Export CSV should name the Activity table")
    local csvBtn = visibleButton("Export CSV...")
    check(csvBtn and csvBtn:IsEnabled(), "Export CSV should be live after Activity")
    if AHLedgerExportFrame then AHLedgerExportFrame:Hide() end
    if csvBtn then clickReveal(sp, "Export CSV...") end
    check(AHLedgerExportFrame and AHLedgerExportFrame:IsShown() and #AHLedgerExportFrame.edit:GetText() > 20, "Export CSV did not open the Activity table")
    if AHLedgerExportFrame then AHLedgerExportFrame:Hide() end
    click(view.gear, "cog back"); tickSeconds(0.3)
    if view.page ~= "settings" then click(view.gear, "cog to Settings"); tickSeconds(0.3) end
    -- the price status is read again only when the recorder's stamp moves, not on every refresh
    local P_, orig, n = A.Prices, A.Prices.Status, 0
    P_.Status = function(...) n = n + 1; return orig(...) end
    open("data", "prices"); A.UI.RefreshSettings()
    local first = n
    for _ = 1, 3 do A.UI.RefreshSettings() end
    A.Data.Changed(); tickSeconds(0.3)
    check(first <= 1 and n == first, "Prices.Status ran again on a refresh: " .. n)
    P_.passes = P_.passes; P_.state.passes = P_.state.passes + 1; A.UI.RefreshSettings()
    check(n == first + 1, "Prices.Status should run again after a recorder pass: " .. n)
    P_.state.passes = P_.state.passes - 1
    P_.Status = orig
  end

  -- the Stats tags hint links to its settings
  do
    open("data")
    local tags = A.DB.Get().tags
    A.DB.Get().tags = {}
    goTo("Stats", "stats"); view.pages.stats:Select("tags"); A.Data.Changed(); tickSeconds(0.3)
    local link = visibleButton("Characters & tags")
    check(link, "Stats > Tags with no tags should link to Characters & tags")
    if link then
      click(link, "tags link"); tickSeconds(0.3)
      check(view.page == "settings" and sp.section == "people" and sp:TabOf("people") == "tags", "the tags link should open Characters & tags > Tags")
    end
    A.DB.Get().tags = tags
    if view.page ~= "settings" then click(view.gear, "cog to Settings"); tickSeconds(0.3) end
  end

  -- a value outside the presets (a restore or profile switch brings one) stays shown; a data change refreshes once
  do
    local mode0 = A.Mode.Pro()
    local data = {}
    for k, v in pairs(A.DB.Get()) do data[k] = v end
    data.settings = {}
    for k, v in pairs(A.DB.Get().settings) do data.settings[k] = v end
    data.settings.goblinomics, data.settings.sniperBudget = true, 3333 * 10000
    A.DB.ApplyData(data); tickSeconds(0.3)
    open("goblinomics", "sniper")
    local bd = sp.keys.sniperBudget.control
    check(bd:GetText():find("3,333", 1, true), "a restored 3333g budget should show in Sniper budget, got '" .. tostring(bd:GetText()) .. "'")
    data.settings.sniperBudget, data.settings.goblinomics = nil, mode0 or nil
    A.DB.ApplyData(data); tickSeconds(0.3)

    open("data")
    local n = 0
    table.insert(sp.regs.data, function() n = n + 1 end)
    A.Data.Changed(); tickSeconds(0.3)
    check(n == 1, "one data change should refresh the Settings page once, ran " .. n)
    sp.regs.data[#sp.regs.data] = nil
  end

  -- values set in Goblinomics survive a Ledger-mode visit to Settings
  do
    local mode0 = A.Mode.Pro()
    A.Mode.Set(true); tickSeconds(0.3)
    local s = A.DB.Get().settings
    local want = { sniperBudget = 500 * 10000, sniperMaxAgeDays = 7, sniperShowRisky = true, sniperWheel = false,
      sniperMinVolume = 5, sniperMinProfit = 50000, sniperScanTop = 50, craftBatch = 5, craftMinProfit = 10000,
      vendorMargin = 0.35, vendorGear = true, priceAdvice = false, sniperDefaultPct = 0.7 }
    for k, v in pairs(want) do s[k] = v end
    local before = {}
    for k in pairs(want) do before[k] = s[k] end
    A.Mode.Set(false); tickSeconds(0.3)
    open("general"); A.UI.RefreshSettings(); A.Data.Changed(); tickSeconds(0.3)
    for _, d in ipairs(SE.VisibleSections()) do open(d.key); A.UI.RefreshSettings() end
    A.Mode.Set(true); tickSeconds(0.3)
    open("goblinomics", "sniper"); A.UI.RefreshSettings()
    for k, v in pairs(before) do check(s[k] == v, "Goblinomics setting " .. k .. " changed across a Ledger-mode visit: " .. tostring(s[k]) .. " vs " .. tostring(v)) end
    for k in pairs(want) do s[k] = nil end
    A.Mode.Set(mode0); tickSeconds(0.3)
  end

  -- a restore applies the restored skin at once, without a /reload
  do
    local Sk = A.UI.Skin
    local before = Sk.theme.name
    local data = {}
    for k, v in pairs(A.DB.Get()) do data[k] = v end
    data.settings = {}
    for k, v in pairs(A.DB.Get().settings) do data.settings[k] = v end
    local other = before == "terminal" and "stone" or "terminal"
    data.settings.skin = other
    A.DB.ApplyData(data); tickSeconds(0.3)
    check(Sk.theme.name == other, "restoring settings with another skin should apply it live, got " .. Sk.theme.name)
    data.settings.skin = before
    A.DB.ApplyData(data); tickSeconds(0.3)
    check(Sk.theme.name == before, "the skin should come back with the next restore")
    checkNoErrors("restore applies settings")
  end

  -- key bindings: every row (toggle, Sniper scan and buy, Disenchant next) binds and clears through clicks and key presses
  do
    open("keys")
    local TOGGLE, SCAN, BUY = "AHLEDGER_TOGGLE", "AHLEDGER_SNIPE_SCAN", "AHLEDGER_SNIPE_BUY"
    local DE = "CLICK AHLedgerDEButton:LeftButton"
    local row = sp.keyRows and sp.keyRows[TOGGLE]
    check(row and row.button and row.clear, "key bindings section lacks the capture button")
    check(visibleTexts():find("Toggle window", 1, true) and visibleTexts():find("Scan the next item", 1, true), "key bindings lacks the toggle and Sniper rows")
    click(row.button, "capture key"); tickSeconds(0.3)
    check(row.button:GetText() == "Press a key...", "capture should prompt for a key")
    click(row.button, "capture key again"); tickSeconds(0.3)
    check(row.button:GetText() ~= "Press a key...", "a second click should cancel the capture")
    click(row.button, "capture key before leaving"); tickSeconds(0.3)
    check(row.capture.active, "capture should be on")
    open("look")
    check(not row.capture.active, "capture should stop when the section is left")
    open("keys")
    click(row.button, "capture key before closing"); tickSeconds(0.3)
    check(row.capture.active, "capture should be on again")
    click(view.gear, "cog closes Settings"); tickSeconds(0.3)
    check(not row.capture.active, "capture should stop when the page is closed")
    click(view.gear, "cog reopens Settings"); tickSeconds(0.3)
    open("keys")
    click(row.button, "capture key before combat"); tickSeconds(0.3)
    PG.fireEvent("PLAYER_REGEN_DISABLED")
    check(not row.capture.active, "capture should stop when combat starts")

    -- each Sniper and Disenchant row: click, press a key (Escape cancels, a bare modifier waits), Clear
    local function pressKey(r, k, shift)
      IsShiftKeyDown = function() return shift == true end
      r.button:GetScript("OnKeyDown")(r.button, k)
      IsShiftKeyDown = function() return false end
    end
    for _, d in ipairs({ { SCAN, "F7", "Scan the next item" }, { BUY, "F8", "Buy next (press again to confirm)" }, { DE, "F9", "Disenchant next" } }) do
      local action, key, name = d[1], d[2], d[3]
      local r = sp.keyRows and sp.keyRows[action]
      check(r and r.button and r.clear, name .. " has no key button and Clear")
      if r then
        check(r.button:GetText() == "Not Bound" and not GetBindingKey(action), name .. " should start unbound")
        PG.inCombat = true
        click(r.button, name .. " key (combat)")
        check(not r.capture.active, name .. " capture must not start in combat")
        PG.inCombat = false
        click(r.button, name .. " key"); tickSeconds(0.3)
        check(r.button:GetText() == "Press a key...", name .. " click should start the capture")
        pressKey(r, "LSHIFT")
        check(r.capture.active, name .. ": a bare modifier should not end the capture")
        pressKey(r, "ESCAPE")
        check(not r.capture.active and r.button:GetText() == "Not Bound" and not GetBindingKey(action), name .. ": Escape should cancel")
        click(r.button, name .. " key again"); tickSeconds(0.3)
        pressKey(r, key)
        check(GetBindingKey(action) == key, name .. " should bind " .. key .. ", got " .. tostring(GetBindingKey(action)))
        check(PG.bindings[key] == action, name .. ": the game's binding set should hold " .. key)
        check(r.button:GetText() == key, name .. " should show the bound key, shows " .. tostring(r.button:GetText()))
        check(not r.capture.active, name .. " capture should end after the key")
        PG.inCombat = true
        click(r.clear, name .. " Clear (combat)")
        check(GetBindingKey(action) == key, name .. " Clear must refuse in combat")
        PG.inCombat = false
        click(r.clear, name .. " Clear"); tickSeconds(0.3)
        check(GetBindingKey(action) == nil and r.button:GetText() == "Not Bound", name .. " Clear did not unbind")
      end
    end
    -- a key taken from another row leaves that row unbound and its button shows it; one capture at a time
    local scan, buy = sp.keyRows[SCAN], sp.keyRows[BUY]
    click(scan.button, "scan key"); tickSeconds(0.3)
    pressKey(scan, "F7")
    click(buy.button, "buy key"); tickSeconds(0.3)
    pressKey(buy, "F7")
    check(GetBindingKey(BUY) == "F7" and GetBindingKey(SCAN) == nil, "a key bound to a second row should leave the first")
    check(scan.button:GetText() == "Not Bound" and buy.button:GetText() == "F7", "both buttons should show the new bindings")
    click(scan.button, "scan key capture"); tickSeconds(0.3)
    click(buy.button, "buy key capture"); tickSeconds(0.3)
    check(buy.capture.active and not scan.capture.active and scan.button:GetText() == "Not Bound", "starting one capture should stop the other")
    pressKey(buy, "ESCAPE")
    click(buy.clear, "buy Clear"); tickSeconds(0.3)
    check(GetBindingKey(BUY) == nil, "the buy key should clear")
    checkNoErrors("key bindings rows")
    PG.settingsOpened = nil
    clickReveal(sp, "Open Key Bindings"); tickSeconds(0.3)
    checkNoErrors("open key bindings")
  end

  -- About: the version, the two buttons and the links to copy
  do
    open("about")
    check(sp.aboutVersion and sp.aboutBug and sp.aboutHelp and sp.aboutLinks, "the About section lacks its controls")
    local ver = A.Version()
    check(sp.aboutVersion:GetText() == (ver and ("Forever Auctionator Ledger " .. ver) or "Forever Auctionator Ledger"), "About shows the wrong version line: " .. tostring(sp.aboutVersion:GetText()))
    check(sp.aboutLinks.discord.edit:GetText() == "discord.gg/ah7rYrht85", "About shows the wrong Discord link")
    check(sp.aboutLinks.issues.edit:GetText() == "github.com/ttik3r/ForeverAuctionatorLedger/issues", "About shows the wrong GitHub link")
    local box = sp.aboutLinks.discord.edit
    box:SetText("something else"); PG.fire(box, "OnTextChanged", true)
    check(box:GetText() == "discord.gg/ah7rYrht85", "typing into a link box should be undone")
    if _G.AHLedgerBugReport then _G.AHLedgerBugReport:Hide() end
    click(sp.aboutBug, "About Report a bug"); tickSeconds(0.3)
    check(_G.AHLedgerBugReport and _G.AHLedgerBugReport:IsShown(), "Report a bug should open the bug report window")
    -- Esc closes the report alone, back to the window (FAL-354); the next Esc closes the window
    PG.key("Escape"); tickSeconds(0.3)
    check(not _G.AHLedgerBugReport:IsShown() and win:IsShown(), "Escape on the bug report should close it and leave the Ledger window open")
    PG.key("Escape"); tickSeconds(0.3)
    check(not win:IsShown(), "a second Escape should close the Ledger window")
    win:Show(); tickSeconds(0.3)
    click(sp.aboutHelp, "About Help"); tickSeconds(0.3)
    check(view.page == "help", "Help should open the help page")
    click(view.gear, "cog back to Settings"); tickSeconds(0.3)
    open("general")
  end

  -- FAL-299 density: tabs, cogs and the expand switch, the Tooltips power switch, one grid per column, the footer
  do
    local w0, h0 = win:GetSize()
    local sset = A.DB.Get().settings -- the restores above put a new settings table in place
    win:SetSize(1280, 800); A.Mode.Set(false); tickSeconds(0.3)
    local function under(f, root)
      while f and f ~= root do f = f:GetParent() end
      return f == root
    end
    -- the title and the description of the page under the sidebar row clicked
    click(sp.rows.people, "sidebar Characters & tags"); tickSeconds(0.2)
    check(sp.section == "people" and visibleTexts():find("Characters & tags", 1, true), "the Characters & tags row did not open its page")
    -- a tab click swaps the page body and lights the tab
    local bar = sp.tabBars.people
    check(bar and visible(bar.frame) and visible(bar.buttons.chars) and visible(bar.buttons.ignored), "Characters & tags shows no tab row")
    click(bar.buttons.tags, "Characters & tags > Tags tab"); tickSeconds(0.2)
    check(sp:TabOf("people") == "tags" and bar.buttons.tags.selected and not bar.buttons.chars.selected, "the Tags tab is not lit after its click")
    check(visible(sp.tagList.frame) and not visible(sp.charList.frame), "the Tags tab shows the Characters list")
    click(bar.buttons.chars, "Characters & tags > Characters tab"); tickSeconds(0.2)
    check(sp:TabOf("people") == "chars" and visible(sp.charList.frame) and not visible(sp.tagList.frame), "the Characters tab did not come back")

    -- the Tooltips power switch: off greys the row and the page, on brings both back
    local row = sp.rows.tooltips
    check(row.power and visible(row.power) and row.power:GetChecked() and row.name:GetAlpha() == 1, "the Tooltips row lacks its lit power switch")
    click(row.power, "Tooltips power switch off"); tickSeconds(0.3)
    check(not A.Modules.On("tooltip") and not row.power:GetChecked() and row.name:GetAlpha() < 1, "the power switch did not turn Tooltips off and grey its row")
    click(row, "sidebar Tooltips"); tickSeconds(0.2)
    local last = checkBox("Last sold and last bought under Auctionator's prices")
    check(last and not last:IsEnabled(), "the Tooltips rows stay live with the module off")
    click(row.power, "Tooltips power switch on"); tickSeconds(0.3)
    check(A.Modules.On("tooltip") and row.power:GetChecked() and row.name:GetAlpha() == 1 and last:IsEnabled(), "the power switch did not bring Tooltips back")
    -- Reset Tooltips also turns the module back on, so the power switch lights again
    local undoT, tipKeys = A.DB.Get().resetUndo, {}
    for _, k in ipairs(SE.SectionResetKeys("tooltips")) do tipKeys[k] = sset[k] end
    click(row.power, "Tooltips power switch off again"); tickSeconds(0.3)
    popups = {}
    click(sp.resetBtn, "Reset Tooltips"); tickSeconds(0.2)
    local pt = lastPopup()
    check(pt and pt.which == "AHLEDGER_RESET_SECTION" and pt.data and pt.data.key == "tooltips", "Reset Tooltips did not ask first")
    check(not A.Modules.On("tooltip"), "Reset Tooltips turned Tooltips on before Accept")
    if pt then StaticPopupDialogs[pt.which].OnAccept(nil, pt.data); tickSeconds(0.3) end
    check(A.Modules.On("tooltip") and row.power:GetChecked() and row.name:GetAlpha() == 1 and last:IsEnabled(), "Reset Tooltips left the Tooltips power switch off")
    for _, k in ipairs(SE.SectionResetKeys("tooltips")) do sset[k] = tipKeys[k] end
    A.DB.Get().resetUndo = undoT; A.Data.Changed(); tickSeconds(0.2)

    -- a cog shows its less common rows and hides them again
    sset.settingsExpand = nil
    open("chat", "alerts")
    local flash = sp.keys.flashOnDeal.control
    check(not visible(flash), "Flash on a deal should sit behind the cog on the deal chime")
    openCog(sp.keys.dealChime.control, "deal chime")
    check(visible(flash), "the deal chime cog did not show Flash on a deal")
    openCog(sp.keys.dealChime.control, "deal chime again")
    check(not visible(flash), "a second cog click did not hide Flash on a deal")
    -- a search hit on a cog's row opens the cog
    local flashText = flash.fs:GetText()
    click(sp.search.edit, "settings search box (cog row)")
    sp.search:SetText(flashText); tickSeconds(0.2)
    local hitRow
    for _, h in ipairs(sp.hits.rows) do if h:IsVisible() and h.rec.text == flashText then hitRow = h end end
    check(hitRow, "searching the Flash on a deal label shows no hit")
    if hitRow then click(hitRow, "hit Flash on a deal"); tickSeconds(0.3) end
    check(sp.section == "chat" and sp:TabOf("chat") == "alerts" and visible(flash) and inSettingsScroll(flash), "the hit did not open the cog and land on Flash on a deal")
    openCog(sp.keys.dealChime.control, "deal chime, closing")

    -- Expand less common settings: every cog's rows show and the cogs go
    open("general", "general")
    local ex = sp.expandCheck
    check(ex and visible(ex) and not ex:GetChecked(), "General lacks Expand less common settings")
    click(ex, "Expand less common settings on"); tickSeconds(0.3)
    check(sset.settingsExpand == true and ex:GetChecked(), "the expand switch did not turn on")
    open("chat", "alerts")
    check(visible(flash) and not cogOf(sp.keys.dealChime.control), "with Expand on, Flash on a deal should show with no cog")
    -- one grid per column: boxes and cogs share a right edge in each of the two columns
    for _, place in ipairs({ { "chat", "alerts" }, { "tooltips" }, { "data", "prices" }, { "general", "general" } }) do
      open(place[1], place[2])
      local edges = {}
      for _, e in ipairs(PG.frameOrder()) do
        local f = e.f
        if f.box and f.tick and visible(f) and under(f, sp.scroll) then
          local r, seen = f.box:GetRight(), false
          for _, x in ipairs(edges) do if math.abs(x - r) < 1 then seen = true end end
          if not seen then edges[#edges + 1] = r end
        end
      end
      check(#edges >= 1 and #edges <= 2, table.concat(place, " > ") .. ": check boxes stand at " .. #edges .. " right edges, not one per column")
    end
    open("general", "general")
    click(ex, "Expand less common settings off"); tickSeconds(0.3)
    check(sset.settingsExpand == nil or sset.settingsExpand == false, "the expand switch did not turn off")
    open("chat", "alerts")
    check(not visible(flash) and cogOf(sp.keys.dealChime.control), "with Expand off, the deal chime cog should be back")
    -- a cell with no partner on its line takes the full line: with no pair on Alerts (its cogs shut; the price check
    -- test left the channels open), every box and control there stands at the one right edge
    do
      for _, g in ipairs(sp.gears) do
        if visible(g.cog) and sp.gearOpen[g] then click(reveal(sp, g.cog), "shut a cog on Alerts"); tickSeconds(0.1) end
      end
      local edges = {}
      local function add(r) local seen = false
        for _, x in ipairs(edges) do if math.abs(x - r) < 1 then seen = true end end
        if not seen then edges[#edges + 1] = r end
      end
      for _, e in ipairs(PG.frameOrder()) do
        local f = e.f
        if f.box and f.tick and visible(f) and under(f, sp.scroll) then add(f.box:GetRight()) end
      end
      local dd = sp.keys.mailExpiryDays.control
      add((dd.frame or dd):GetRight())
      check(#edges == 1, "Chat & alerts > Alerts at 1280: boxes and controls stand at " .. #edges .. " right edges, not one")
    end

    -- Reset <page>: asks first, Cancel keeps it, Accept resets that page only
    local db = A.DB.Get()
    local undo0, debug0, text0 = db.resetUndo, sset.debug, sset.textSize
    sset.debug, sset.textSize = true, "small"; A.Data.Changed(); tickSeconds(0.3)
    check(visible(sp.resetBtn) and sp.resetBtn:GetText() == "Reset Chat & alerts", "the footer lacks Reset Chat & alerts: " .. tostring(sp.resetBtn:GetText()))
    check(visible(sp.reloadBtn) and visible(sp.doneBtn) and sp.doneBtn:GetRight() > sp.reloadBtn:GetRight(), "the footer lacks Reload UI or Done")
    popups = {}
    click(sp.resetBtn, "Reset Chat & alerts"); tickSeconds(0.2)
    local p = lastPopup()
    check(p and p.which == "AHLEDGER_RESET_SECTION" and p.data and p.data.key == "chat", "Reset Chat & alerts did not ask first")
    check(sset.debug == true and sset.textSize == "small", "Reset Chat & alerts changed settings before Accept")
    if p then
      -- Cancel: the mock draws no popup frame, so press its second button the way the client's StaticPopup_OnClick
      -- does (OnCancel when the dialog has one, then the popup hides; Escape does the same with hideOnEscape). It
      -- must exist, reset nothing and keep no undo copy, and the next Reset press asks again.
      local dlg = StaticPopupDialogs[p.which]
      check(dlg.button2 ~= nil and dlg.hideOnEscape == true, "Reset Chat & alerts offers no Cancel or Escape")
      local resetNow, resets = SE.ResetSectionNow, 0
      SE.ResetSectionNow = function(...) resets = resets + 1; return resetNow(...) end
      if dlg.OnCancel then dlg.OnCancel(nil, p.data, "clicked") end
      if dlg.OnHide then dlg.OnHide(nil, p.data) end
      tickSeconds(0.2)
      SE.ResetSectionNow = resetNow
      check(resets == 0 and sset.debug == true and sset.textSize == "small" and db.resetUndo == undo0,
        "Cancel on Reset Chat & alerts reset settings or wrote the undo copy")
      popups = {}
      click(sp.resetBtn, "Reset Chat & alerts after Cancel"); tickSeconds(0.2)
      p = lastPopup()
      check(p and p.which == "AHLEDGER_RESET_SECTION" and p.data and p.data.key == "chat", "Reset Chat & alerts did not ask again after Cancel")
    end
    if p then
      local want = {}
      for k, v in pairs(sset) do want[k] = v end
      SE.ResetSection(want, "chat")
      StaticPopupDialogs[p.which].OnAccept(nil, p.data); tickSeconds(0.3)
      check(sset.debug == want.debug and sset.debug ~= true, "Accept did not reset Chat & alerts")
      check(sset.textSize == "small", "Reset Chat & alerts reset a Look setting")
    end
    sset.debug, sset.textSize, db.resetUndo = debug0, text0, undo0; A.Data.Changed(); tickSeconds(0.3)
    open("keys")
    check(not sp.resetBtn:IsShown() or #SE.SectionResetKeys("keys") > 0, "Reset shows on a page with nothing to reset")
    -- Reload UI is the press itself
    local reload0, reloads = _G.ReloadUI, 0
    _G.ReloadUI = function() reloads = reloads + 1 end
    click(sp.reloadBtn, "Reload UI"); tickSeconds(0.1)
    _G.ReloadUI = reload0
    check(reloads == 1, "Reload UI did not reload once: " .. reloads)
    -- Done goes back to the page before
    click(sp.doneBtn, "Done"); tickSeconds(0.3)
    check(view.page ~= "settings", "Done did not close Settings")
    click(view.gear, "cog back to Settings after Done"); tickSeconds(0.3)
    check(view.page == "settings", "the cog did not reopen Settings")
    win:SetSize(w0, h0); tickSeconds(0.2)
    checkNoErrors("settings density")
  end

  StaticPopup_Show = realShow
  open("general")
end
-- leaving: the cog again, a nav tab, slash toggle
click(view.gear, "cog again")
check(view.page ~= "settings", "cog did not leave the Settings page")
click(view.gear, "cog third time"); check(view.page == "settings", "cog did not reopen Settings")
goTo("Stats", "stats")
check(not view.pages.settings.frame:IsShown(), "a nav tab should leave Settings")
PG.slash("/fal options")
check(view.page == "settings", "/fal options did not open the Settings page")
PG.slash("/fal options")
check(view.page == "stats", "/fal options did not leave the Settings page for the previous page")
goTo("Ledger", "ledger")

-- slash commands, scan, timers, minimap button
A.Mode.Set(true)
for _, k in ipairs({ "goldmaking", "sniper", "stats", "market", "activity", "desk", "ledger" }) do
  PG.slash("/fal " .. k); tickSeconds(0.3)
  local want = (k == "desk" and "ledger") or (k == "sniper" and "goldmaking") or k
  check(view.page == want and win:IsShown(), "/fal " .. k .. " did not open the " .. want .. " page")
  checkNoErrors("slash " .. k)
end
win:ClearAllPoints(); win:SetPoint("CENTER", -60, -20) -- clear of the mock minimap
PG.slash("/fal stats"); PG.slash("/fal prices"); PG.slash("/fal dump 3")
PG.data.fireScan()
tickSeconds(2)
checkNoErrors("scan + slash")
local mm = AHLedgerMinimapButton
do -- the Minimap button module: off hides the only icon live, on shows it again
  check(mm and mm:IsShown(), "minimap button shown by default")
  A.Modules.Set("minimap", false); check(mm and not mm:IsShown(), "module off hides the only icon")
  A.Modules.Set("minimap", true); check(mm and mm:IsShown(), "module on shows it again")
end
do -- the tooltip names the AH figure Net, as the Ledger page does
  mm:GetScript("OnEnter")(mm)
  local t = tipText(); GameTooltip:Hide()
  check(t:find("Today net", 1, true) and not t:find("profit", 1, true), "minimap tooltip says Net, not profit: " .. t)
end
check(mm and mm:IsShown(), "minimap button missing")
if mm then click(mm, "minimap button"); check(not win:IsShown(), "minimap click should toggle the window off"); click(mm, "minimap button"); check(win:IsShown(), "minimap click should toggle the window on") end
if mm then
  IsShiftKeyDown = function() return true end
  click(mm, "minimap button (shift)")
  check(win:IsShown() and view.page == "settings", "shift-click on the minimap button did not open the Settings page")
  click(mm, "minimap button (shift again)")
  check(view.page ~= "settings", "second shift-click should leave the Settings page")
  IsShiftKeyDown = function() return false end
  AHLedger_ToggleWindow(); check(not win:IsShown(), "AHLedger_ToggleWindow should toggle the window"); AHLedger_ToggleWindow()
end

-- FAL-490: the Helpers tab in Ledger mode, between Crates and Bags, with the Disenchanting helper: its tiles and lists follow
-- the range and the character picked in Filters; Pop out opens the same helper in its own window, which Escape, its close
-- button, the slash command, the key binding, the minimap menu and the Disenchant helper's History button reach too.
do
  local UIx, D, M, db = A.UI, A.Destroy, A.Market, A.DB.Get()
  local saved = { destroys = db.destroys, fair = M.FairPrice, range = UIx.Settings().range, char = UIx.state.char }
  local PRICE = { [10940] = 1000, [10938] = 5000 }
  M.FairPrice = function(id) return PRICE[id] end
  local now, me = time(), A.Util.Char()
  db.destroys = {}
  D.Record(db, now - 3600, "de", 2589, 1, { { 10940, 2 } }, 2, 20)
  D.Record(db, now - 2 * 86400, "de", 2589, 1, { { 10938, 1 } }, 2, 20)
  -- from before the character and the worth then were recorded: counts under All characters, priced today
  db.destroys[#db.destroys + 1] = { t = now - 20 * 86400, method = "de", srcItemID = 14047, srcQty = 1, results = { { 10940, 3 } } }
  A.Data.Changed()
  local function cut(v) return math.floor(M.AfterCut(v, "faction")) end
  local function coins(v) return plain(A.Util.CoinsShort(v)) end
  local function pickRange(label) click(menuEntry(openMenu(view.rangeDrop, "range menu (" .. label .. ")"), label), "range " .. label); tickSeconds(0.3) end
  local function value(inst, i) return plain(inst.tiles[i].value:GetText()) end

  -- Ledger mode: a tab between Crates and Bags. Goblinomics: no tab (its row has no room at the default 960 px, and the
  -- eleven tabs it has stay whole); /fal helpers opens the page there, says it is a Ledger-mode tab, with the range and
  -- Filters as on the tab.
  local w0, h0 = win:GetSize()
  win:SetSize(960, h0); tickSeconds(0.3)
  for _, pro in ipairs({ true, false }) do
    if A.Mode.Pro() ~= pro then click(view.gob, "Goblinomics toggle (Helpers)"); tickSeconds(0.3) end
    local mode = pro and "Goblinomics" or "Ledger mode"
    if pro then
      check(not visibleButton("Helpers") and visibleButton("Bags") and visibleButton("Stats") and not visible(view.tradeFlow.more),
        "Goblinomics at the default width: no Helpers tab, and the row keeps Bags and Stats without a More menu")
      local oldPrint, printed = A.Print, {}
      A.Print = function(...) printed[#printed + 1] = table.concat({ ... }, " ") end
      PG.slash("/fal helpers")
      A.Print = oldPrint
      check((printed[1] or ""):find("Ledger tab", 1, true), "/fal helpers in Goblinomics names it a Ledger tab, got " .. tostring(printed[1]))
    else
      local crates, helpers, bags = visibleButton("Crates"), visibleButton("Helpers"), visibleButton("Bags")
      check(crates and helpers and bags and helpers:GetLeft() > crates:GetLeft() and helpers:GetLeft() < bags:GetLeft(),
        mode .. ": Helpers should sit between Crates and Bags")
      click(helpers, mode .. " Helpers tab")
    end
    tickSeconds(0.3); checkNoErrors(mode .. " Helpers tab")
    check(view.page == "helpers" and visible(view.pages.helpers.frame), mode .. ": Helpers did not open the Helpers page, got " .. tostring(view.page))
    check(visible(view.rangeDrop) and visible(view.filters), mode .. ": Helpers follows the range and Filters")
  end
  local hp = view.pages.helpers
  local de = hp.instances.disenchanting
  check(de and visible(de.frame) and hp.switch.disenchanting and hp.switch.disenchanting.selected and visible(hp.popButton),
    "the Helpers tab should show the Disenchanting helper, picked in the switch, with Pop out")
  -- one (?) on the switch row, left of Pop out, with the picked helper's help (FAL-530)
  check(visible(hp.helpButton) and hp.helpButton:GetRight() <= hp.popButton:GetLeft() and math.abs(hp.helpButton:GetTop() - hp.popButton:GetTop()) < 2,
    "the Helpers (?) should sit on the switch row, left of Pop out")
  check(helpTipOf(hp):find("Disenchants are kept for a year.", 1, true), "the Helpers (?) should show the Disenchanting help")
  pickRange("7 days")
  check(value(de, 1) == "2", "7 days: two disenchants, got " .. value(de, 1))
  check(value(de, 2) == coins(cut(2000) + cut(5000)), "7 days: Materials got is the worth then, got " .. value(de, 2))
  local linen = rowWhere(function(d) return d.itemID == 2589 end)
  check(linen and linen._pgData.times == 2 and plain(visibleTexts()):find("Linen Cloth", 1, true), "7 days: Linen Cloth, disenchanted twice, is listed")
  check(not rowWhere(function(d) return d.itemID == 14047 end), "7 days: the Runecloth from 20 days ago is out of the range")
  check(rowWhere(function(d) return d.itemID == 10940 and d.qty == 2 end), "7 days: the two dust got are listed")
  if linen then peekOpens(linen, 2589, "Disenchanting item row") end
  -- a wider range takes in the old cast, priced at today's prices, and the tile says so
  pickRange("All time")
  check(value(de, 1) == "3" and rowWhere(function(d) return d.itemID == 10940 and d.qty == 5 end),
    "All time: three disenchants and five dust, got " .. value(de, 1))
  check(value(de, 2) == coins(cut(2000) + cut(5000) + cut(3000)), "All time: the old cast is valued today, got " .. value(de, 2))
  do
    local t = de.tiles[2]
    local x, y = t:GetCenter()
    PG.mouseMove(2, 2); PG.mouseMove(x, PG.SH - y); tickSeconds(0.2)
    check(tipText():find("1 disenchants from before this was recorded", 1, true), "the Materials got tip should name the old cast: " .. tipText())
    PG.mouseMove(2, 2)
  end
  -- one character: the cast from before characters were recorded drops out
  click(menuEntry(openMenu(view.filters, "Filters (Helpers)"), me), "filter " .. me); tickSeconds(0.3)
  check(value(de, 1) == "2", "one character: only the casts recorded with it, got " .. value(de, 1))
  click(menuEntry(openMenu(view.filters, "Filters (Helpers again)"), "All characters"), "filter all characters"); tickSeconds(0.3)
  checkNoErrors("Disenchanting helper on the tab")

  -- Pop out: the same numbers in a window of its own, which follows the range picked in the main window
  click(hp.popButton, "Pop out"); tickSeconds(0.3)
  local hw = UIx.HelperWindow("disenchanting")
  check(hw and hw:IsShown() and hw.inst, "Pop out should open the Disenchanting window")
  if hw and hw.inst then
    local heading = hw.TitleText or (hw.TitleContainer and hw.TitleContainer.TitleText)
    check(heading and heading:GetText() == "Disenchanting", "the window's title should name the helper")
    local function hasHelp(fr)
      for _, c in ipairs({ fr:GetChildren() }) do
        if c:IsShown() and c.fs and c.fs.GetText and c.fs:GetText() == "(?)" then return true end
        if hasHelp(c) then return true end
      end
      return false
    end
    check(not hasHelp(hw), "the Disenchanting window should have no (?)")
    check(value(hw.inst, 1) == "3" and value(hw.inst, 2) == value(de, 2), "the window should show the tab's numbers")
    check(plain(hw.info:GetText()):find("All time", 1, true), "the window should name the range: " .. tostring(hw.info:GetText()))
    check(math.floor(hw:GetWidth() + 0.5) == 620 and math.floor(hw:GetHeight() + 0.5) == 420, "the window opens at 620x420")
    hw:ClearAllPoints(); hw:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 0, 0) -- clear of the range dropdown
    pickRange("7 days")
    check(value(hw.inst, 1) == "2" and plain(hw.info:GetText()):find("7 days", 1, true), "the window should follow the range: " .. value(hw.inst, 1))
    PG.key("Escape"); tickSeconds(0.2)
    check(not hw:IsShown(), "Escape should close the helper window")
    if not win:IsShown() then AHLedger_ToggleWindow(); tickSeconds(0.3) end
    AHLedger_ToggleHelper("disenchanting"); tickSeconds(0.2)
    check(hw:IsShown(), "the key binding should open the window")
    if hw.CloseButton then click(hw.CloseButton, "helper window close button") else AHLedger_ToggleHelper("disenchanting") end
    check(not hw:IsShown(), "the close button should close the window")
    PG.slash("/fal helpers disenchanting"); tickSeconds(0.2)
    check(hw:IsShown(), "/fal helpers disenchanting should open the window")
    PG.slash("/fal helpers disenchanting"); tickSeconds(0.2)
    check(not hw:IsShown(), "/fal helpers disenchanting again should close it")
    local entry = menuEntry(rightClickMenu(mm, "minimap right-click menu (helpers)"), "Disenchanting")
    check(entry, "the minimap menu lacks Disenchanting")
    if entry then PG.clickFrame(entry); tickSeconds(0.2) end
    check(hw:IsShown(), "the minimap menu should open the Disenchanting window")
    UIx.CloseHelperWindow("disenchanting")
    -- the Disenchant helper's History button
    if UIx.OpenDisenchant() then
      tickSeconds(0.3)
      local dw = UIx.DisenchantFrame()
      click(dw.history, "Disenchant helper History"); tickSeconds(0.2)
      check(hw:IsShown(), "History in the Disenchant helper should open the Disenchanting window")
      UIx.CloseDisenchant()
    else
      fail("the Disenchant helper did not open for its History button")
    end
    -- the window goes with the helper's module, and the tab shows why it is empty
    A.Modules.Set("disenchant", false); tickSeconds(0.3)
    check(not hw:IsShown(), "the Disenchanting window should close with the Disenchant module off")
    A.UI.OpenPage("helpers"); tickSeconds(0.3)
    check(view.page == "helpers" and not visible(hp.switch.disenchanting) and hp.instances.services and visible(hp.instances.services.frame),
      "Disenchant off: the tab drops Disenchanting and shows the Services helper")
    A.Modules.Set("disenchant", true); tickSeconds(0.3)
  end
  PG.slash("/fal helpers"); tickSeconds(0.3)
  check(view.page == "helpers" and visible(de.frame), "/fal helpers should open the Helpers tab")
  A.Modules.Set("helpers", false); tickSeconds(0.3)
  check(not visibleButton("Helpers") and view.page ~= "helpers", "Helpers module off: the tab goes")
  A.Modules.Set("helpers", true); tickSeconds(0.3)
  check(visibleButton("Helpers"), "Helpers module on: the tab returns")
  db.destroys, M.FairPrice, UIx.state.char = saved.destroys, saved.fair, saved.char
  UIx.SetRange(saved.range)
  win:SetSize(w0, h0)
  A.Mode.Set(true); A.Data.Changed(); tickSeconds(0.3)
  checkNoErrors("Helpers")
end

-- FAL-284: the Services helper, picked in the Helpers tab's switch: tips tied to services in the range, the enchant price
-- list with Your tip typed in and the tick, and Post to Trade (one message per press, only to the Trade channel); Pop out
-- shows the same numbers in its own window.
do
  local UIx, db = A.UI, A.DB.Get()
  local saved = { other = db.other, known = db.knownRecipes, enchants = db.enchants, tips = db.settings.serviceTips,
    post = db.settings.servicePost, range = UIx.Settings().range, char = UIx.state.char, fair = A.Market.FairPrice,
    list = rawget(_G, "GetChannelList"), name = rawget(_G, "GetChannelName"), send = rawget(_G, "SendChatMessage"),
    cci = C_ChatInfo and C_ChatInfo.SendChatMessage, spells = db.serviceSpells, classes = db.classes,
    page = UIx.Settings().servicesPage }
  local now, me = time(), A.Util.Char()
  db.other = {
    { id = 9101, t = now - 7200, char = me, kind = "trade", amount = 4000, source = "Cid" },
    { id = 9102, t = now - 3600, char = me, kind = "trade", amount = 10000, source = "Amy", service = "portal" },
    { id = 9103, t = now - 600, char = me, kind = "trade", amount = 20000, source = "Bob", service = "enchant", spell = 7443 },
  }
  db.knownRecipes = { [me] = { [7443] = true } }
  db.serviceSpells, db.classes = { [me] = { [11416] = true } }, { [me] = "PALADIN", ["Grunt-Nowhere"] = "WARRIOR" }
  db.enchants, db.settings.serviceTips, db.settings.servicePost = nil, nil, nil
  UIx.Settings().servicesPage = nil
  local function price(id) return (id == 10938 and 300) or (id == 17032 and 1000) or nil end -- Rune of Portals 10s
  A.Market.FairPrice = price
  local homePrice = A.History.HomePrice
  A.History.HomePrice = price
  local sent = {}
  GetChannelList = function() return 1, "General - Stormwind City", false, 2, "Trade - City", false end
  GetChannelName = function(name) return name == "Trade - City" and 2 or 0 end
  local function record(text, kind, _, target) sent[#sent + 1] = { text = text, kind = kind, target = target } end
  SendChatMessage = record
  if C_ChatInfo then C_ChatInfo.SendChatMessage = record end
  A.Data.Changed()
  local function coins(v) return plain(A.Util.CoinsShort(v)) end

  if not win:IsShown() then AHLedger_ToggleWindow(); tickSeconds(0.3) end
  A.UI.OpenPage("helpers"); tickSeconds(0.3)
  local hp = view.pages.helpers
  check(hp and hp.switch.services, "the Helpers switch should offer Services")
  if hp and hp.switch.services then
    click(hp.switch.services, "Services in the Helpers switch"); tickSeconds(0.3); checkNoErrors("Services helper")
    local sv = hp.instances.services
    check(sv and visible(sv.frame) and hp.switch.services.selected, "the Services switch should show the Services helper")
    click(menuEntry(openMenu(view.rangeDrop, "range menu (Services)"), "7 days"), "range 7 days"); tickSeconds(0.3)
    local txt = visibleTexts()
    check(plain(sv.tiles[1].value:GetText()) == coins(30000), "Tips: the portal and the enchant, got " .. plain(sv.tiles[1].value:GetText()))
    check(plain(sv.tiles[2].value:GetText()) == coins(15000), "Average tip, got " .. plain(sv.tiles[2].value:GetText()))
    check(plain(sv.tiles[3].value:GetText()) == "Bob", "Best customer is Bob, got " .. plain(sv.tiles[3].value:GetText()))
    check(#sv.tiles == 3 and not sv.tiles[4], "Services shows three cards")
    do -- the three cards share one row: same top, side by side with no overlap, filling the width
      local x1, x2, x3 = sv.tiles[1]:GetLeft(), sv.tiles[2]:GetLeft(), sv.tiles[3]:GetLeft()
      check(x1 and x2 and x3 and x1 < x2 and x2 < x3, "the cards are side by side")
      check(sv.tiles[1]:GetRight() <= x2 and sv.tiles[2]:GetRight() <= x3, "the cards do not overlap")
      check(sv.tiles[1]:GetTop() == sv.tiles[3]:GetTop(), "the cards share a row")
      check(txt:find("Tips earned", 1, true) and not txt:find("No service", 1, true), "no No service card is shown")
    end
    check(rowWhere(function(d) return d.from == "Amy" and d.tip == 10000 end), "the feed lists Amy's tip")
    -- Overview: one Service row per page, the feed across the width, no price list
    check(sv.page == "overview" and sv.pageTabs.overview and sv.pageTabs.overview.selected, "Services opens on Overview")
    check(visible(sv.pageTabs.enchant) and visible(sv.pageTabs.portal)
      and not (sv.pageTabs.conjure and visible(sv.pageTabs.conjure)), "the page row offers Enchanting and Portals, not Water and food")
    check(rowWhere(function(d) return d.id == "portal" and d.label == "Portals" and d.times == 1 end), "Overview's Service list has Portals")
    check(not visible(sv.postButton), "Overview has no price list")
    click(rowWhere(function(d) return d.id == "enchant" and d.label == "Enchanting" end), "Enchanting row on Overview"); tickSeconds(0.2)
    check(sv.page == "enchant" and sv.pageTabs.enchant.selected and UIx.Settings().servicesPage == "enchant",
      "a click on Overview's Enchanting row opens Enchanting and keeps it")
    check(plain(sv.tiles[1].value:GetText()) == coins(20000), "Enchanting's cards sum its tips only, got " .. plain(sv.tiles[1].value:GetText()))
    local ench = rowWhere(function(d) return d.spellID == 7443 end)
    check(ench and ench._pgData.mats == 300 and ench._pgData.charge == 20300, "the enchant row: mats 300 and charge mats + your average tip")
    check(visible(sv.postButton), "Post to Trade is shown on Enchanting")
    -- type your own tip: the charge follows
    if ench then
      local edit
      for i, col in ipairs(sv.enchants.columns) do if col.key == "tip" then edit = ench.cells[i].edit end end
      click(edit.edit, "Your tip box"); edit.edit:SetText(""); PG.char("1"); PG.char("g"); PG.key("Enter"); tickSeconds(0.2)
      ench = rowWhere(function(d) return d.spellID == 7443 end)
      check(ench and ench._pgData.tip == 10000 and ench._pgData.charge == 10300, "typing 1g as Your tip sets the charge to 1g 3s")
    end
    -- nothing ticked: Post to Trade says why and sends nothing
    click(sv.postButton, "Post to Trade (nothing ticked)"); tickSeconds(0.1)
    check(#sent == 0 and table.concat(PG.chat, "\n"):find("Tick an enchant", 1, true), "Post with nothing ticked sends nothing and says why")
    -- tick it, one press = one message to Trade
    local tick
    for i, col in ipairs(sv.enchants.columns) do if col.key == "post" then tick = ench and ench.cells[i].btn end end
    click(tick, "enchant tick"); tickSeconds(0.1)
    check(db.settings.servicePost and db.settings.servicePost[7443], "the tick is saved")
    click(sv.postButton, "Post to Trade"); tickSeconds(0.1)
    check(#sent == 1 and sent[1].kind == "CHANNEL" and sent[1].target == 2, "one press sends one message to the Trade channel")
    check(sent[1] and sent[1].text:find("1g 3s", 1, true), "the message carries the charge: " .. tostring(sent[1] and sent[1].text))
    -- no Trade channel (outside a city): nothing is sent
    GetChannelList = function() return 1, "General - Elwynn Forest", false end
    click(sv.postButton, "Post to Trade (no Trade)"); tickSeconds(0.1)
    check(#sent == 1 and table.concat(PG.chat, "\n"):find("No Trade channel here", 1, true), "outside a city Post says why and sends nothing")
    -- Portals: its own rows, a Rune of Portals as mats, a tip typed there changes that row only, Post sends its rows only
    click(sv.pageTabs.portal, "Portals page"); tickSeconds(0.2); checkNoErrors("Services Portals")
    check(sv.page == "portal" and sv.pageTabs.portal.selected and not sv.pageTabs.enchant.selected, "the Portals tab shows Portals")
    check(plain(sv.tiles[1].value:GetText()) == coins(10000), "Portals' cards sum the portal tip, got " .. plain(sv.tiles[1].value:GetText()))
    check(rowWhere(function(d) return d.from == "Amy" end) and not rowWhere(function(d) return d.from == "Bob" end),
      "the Portals feed lists Amy's tip, not the enchant")
    local port = rowWhere(function(d) return d.key == "portal:11416" end)
    check(port and port._pgData.mats == 1000 and port._pgData.charge == 1000, "the portal row: a Rune of Portals as mats, no tip yet")
    local pl = sv.prices.portal
    check(pl and pl.columns[2].title == "Portal", "the portal list's first column is Portal")
    if port then
      local edit, tick
      for i, col in ipairs(pl.columns) do if col.key == "tip" then edit = port.cells[i].edit end end
      click(edit.edit, "portal Your tip box"); edit.edit:SetText(""); PG.char("5"); PG.char("s"); PG.key("Enter"); tickSeconds(0.2)
      port = rowWhere(function(d) return d.key == "portal:11416" end)
      check(port and port._pgData.charge == 1500, "typing 5s on the portal sets its charge to 15s")
      check(db.settings.serviceTips[7443] == 10000, "the enchant's tip is unchanged")
      for i, col in ipairs(pl.columns) do if col.key == "post" then tick = port and port.cells[i].btn end end
      click(tick, "portal tick"); tickSeconds(0.1)
      GetChannelList = function() return 1, "General - Stormwind City", false, 2, "Trade - City", false end
      click(sv.postButton, "Post to Trade (Portals)"); tickSeconds(0.1)
      local last = sent[#sent] and sent[#sent].text or ""
      check(#sent == 2 and last:find("^Portals: ") and last:find(" 15s$") and not last:find("Enchant", 1, true),
        "Post on Portals sends the portal rows only: " .. last)
    end
    -- the page is kept: Pop out opens on it
    click(hp.popButton, "Pop out (Services)"); tickSeconds(0.3)
    local hw = UIx.HelperWindow("services")
    check(hw and hw:IsShown() and hw.inst and hw.inst.page == "portal" and plain(hw.inst.tiles[1].value:GetText()) == coins(10000),
      "Pop out opens Services on the page picked")
    UIx.CloseHelperWindow("services")
    -- a warrior picked: Overview only
    UIx.state.char = "Grunt-Nowhere"; UIx.ChangedNow(); tickSeconds(0.3)
    check(sv.page == "overview" and visible(sv.pageTabs.overview) and not visible(sv.pageTabs.portal)
      and not visible(sv.pageTabs.enchant), "a warrior with no services sees Overview only")
    UIx.state.char = saved.char; UIx.ChangedNow(); tickSeconds(0.3)
    check(sv.page == "portal", "back on your character, Portals shows again")
  end
  db.other, db.knownRecipes, db.enchants = saved.other, saved.known, saved.enchants
  db.serviceSpells, db.classes, UIx.Settings().servicesPage = saved.spells, saved.classes, saved.page
  db.settings.serviceTips, db.settings.servicePost = saved.tips, saved.post
  A.Market.FairPrice, UIx.state.char, A.History.HomePrice = saved.fair, saved.char, homePrice
  GetChannelList, GetChannelName, SendChatMessage = saved.list, saved.name, saved.send
  if C_ChatInfo then C_ChatInfo.SendChatMessage = saved.cci end
  UIx.SetRange(saved.range); A.Mode.Set(true); A.Data.Changed(); tickSeconds(0.3)
  checkNoErrors("Services helper")
end

-- FAL-321, FAL-373: the Ledger Shopping list window opens from the minimap menu and works with real clicks: quantity box, unit price,
-- totals, Search on AH (Auctionator's temporary search), remove, Clear
do
  local Sh, db = A.Shopping, A.DB.Get()
  local SK = A.UI.Skin
  Sh.Clear(db); PG.data.shoppingLists["Ledger Shopping"] = nil
  local realPrice = A.History.HomePriceOf
  local PRICES = { [2589] = 5500, [14047] = nil } -- Linen Cloth has a price, Runecloth has none
  A.History.HomePriceOf = function(id) return PRICES[id] end
  local entry = menuEntry(rightClickMenu(mm, "minimap right-click menu"), "Ledger Shopping list")
  check(entry, "the minimap menu lacks Ledger Shopping list")
  if entry then PG.clickFrame(entry) end
  tickSeconds(0.3)
  local sw = A.UI.ShoppingFrame()
  check(sw and sw:IsShown(), "Ledger Shopping list in the minimap menu did not open the window")
  if sw and sw:IsShown() then
    check(visibleTexts():find("Nothing on the Ledger Shopping list", 1, true), "the empty window should say so")
    check(not sw.search:IsEnabled() and not sw.clear:IsEnabled(), "with nothing on the list Search on AH and Clear are greyed out")
    Sh.Add(db, 2589); Sh.Add(db, 14047); tickSeconds(0.3)
    local r1, r2 = sw.rows[1], sw.rows[2]
    check(r1:IsShown() and r2:IsShown() and not sw.rows[3]:IsShown(), "the window should show one row per item")
    check(r1.name:GetText():find("Linen Cloth", 1, true) and r2.name:GetText():find("Runecloth", 1, true), "rows show the names in the order they were added")
    check(not visibleTexts():find("Nothing on the Ledger Shopping list", 1, true), "the empty text should go once there are items")
    check(not sw.hint, "the window has no help text any more")
    -- quantity, unit price and total
    check(r1.qty.edit:GetText() == "1" and r1.unit:GetText() == SK.Money(5500) and r1.total:GetText() == SK.Money(5500), "a row starts at one: unit price and total are the price")
    check(r2.unit:GetText() == SK.Color("-", "muted") and r2.total:GetText() == SK.Color("-", "muted"), "an item without a price shows a dash for the unit price and the total")
    check(sw.total:GetText() == "Total: " .. SK.Money(5500), "the list total is the known totals: " .. tostring(sw.total:GetText()))
    click(r1.qty.edit, "shopping quantity box")
    r1.qty.edit:SetText("")
    for ch in ("3"):gmatch(".") do PG.char(ch) end
    PG.key("Enter"); tickSeconds(0.5)
    check(db.shopping[1].qty == 3, "typing 3 in the quantity box should save 3, got " .. tostring(db.shopping[1].qty))
    check(r1.unit:GetText() == SK.Money(5500) and r1.total:GetText() == SK.Money(16500), "the total follows the quantity: " .. tostring(r1.total:GetText()))
    check(sw.total:GetText() == "Total: " .. SK.Money(16500), "the list total follows too: " .. tostring(sw.total:GetText()))
    check(Sh.Qty(db.shopping[2]) == 1 and r2.qty.edit:GetText() == "1", "the other row keeps its quantity")
    do -- the main window's badge counts the quantities, live: type 10, then 3 and 4, then Clear
      local badge = view.shopBtn.badge
      local function badgeNow() return badge:IsShown() and badge.text:GetText() or nil end
      check(badgeNow() == "4", "badge: 3 + 1 to buy reads 4, got " .. tostring(badgeNow()))
      Sh.Remove(db, 14047); tickSeconds(0.3)
      click(r1.qty.edit, "shopping quantity box")
      r1.qty.edit:SetText("")
      for ch in ("10"):gmatch(".") do PG.char(ch) end
      PG.key("Enter"); tickSeconds(0.5)
      check(db.shopping[1].qty == 10 and badgeNow() == "10", "typing 10 in the quantity box should put 10 on the badge, got " .. tostring(badgeNow()))
      Sh.Add(db, 14047, "Runecloth"); tickSeconds(0.3)
      local r2b = sw.rows[2]
      click(r1.qty.edit, "shopping quantity box")
      r1.qty.edit:SetText("")
      PG.char("3"); PG.key("Enter"); tickSeconds(0.5)
      click(r2b.qty.edit, "shopping quantity box (second)")
      r2b.qty.edit:SetText("")
      PG.char("4"); PG.key("Enter"); tickSeconds(0.5)
      check(badgeNow() == "7", "3 and 4 read 7 on the badge, got " .. tostring(badgeNow()))
      Sh.Remove(db, 2589); tickSeconds(0.3)
      check(badgeNow() == "4", "removing the 3 leaves 4, got " .. tostring(badgeNow()))
      Sh.Clear(db); tickSeconds(0.3)
      check(not badge:IsShown(), "Clear hides the badge")
      Sh.Add(db, 2589); Sh.Add(db, 14047); Sh.SetQty(db, 2589, 3); tickSeconds(0.3)
      check(badgeNow() == "4", "the list is back to 3 + 1 and reads 4, got " .. tostring(badgeNow()))
    end
    PG.ensureAH(); local wasOpen = A.UI.AHOpen()
    if wasOpen then AuctionHouseFrame:Hide(); PG.fireEvent("AUCTION_HOUSE_CLOSED") end
    local before = #PG.chat
    local shown = win:IsShown()
    -- a click inside the quantity box never searches
    local api = Auctionator.API.v1
    -- a click on the item's name (the row's click spot; its middle is the quantity box)
    local function clickName(r, what)
      local x, y = r.name:GetCenter()
      PG.mouseMove(x, PG.SH - y)
      check(PG.hover == r, "click on " .. what .. " landed on " .. (PG.hover and (PG.hover._ctype .. "#" .. PG.hover._seq) or "nothing"))
      PG.clickAt(x, y)
    end
    local searched0, oldSearch0 = nil, api.MultiSearchExact
    api.MultiSearchExact = function(_, names) searched0 = names end
    AuctionHouseFrame:Show(); tickSeconds(0.5)
    click(r1.qty.edit, "shopping quantity box (AH open)")
    api.MultiSearchExact = oldSearch0
    check(searched0 == nil, "a click in the quantity box must not search the item")
    r1.qty.edit:ClearFocus()
    AuctionHouseFrame:Hide(); PG.fireEvent("AUCTION_HOUSE_CLOSED"); tickSeconds(0.5)
    -- Search on AH: greyed out and labelled while the AH is closed
    check(not sw.search:IsEnabled(), "with the AH closed Search on AH is greyed out and says why: " .. tostring(sw.search:GetText()))
    local before2 = #(PG.data.advancedSearches)
    PG.clickFrame(sw.search)
    check(#PG.data.advancedSearches == before2, "a click on the greyed-out Search on AH must do nothing")
    clickName(r1, "shopping row (AH closed)")
    check(#PG.chat == before + 1 and PG.chat[#PG.chat]:find("AH closed", 1, true), "a click with the AH closed should say so in the chat")
    check(win:IsShown() == shown, "a click with the AH closed must not open another window")
    AuctionHouseFrame:Show(); PG.fireEvent("AUCTION_HOUSE_SHOW"); tickSeconds(0.5)
    check(sw.search:IsEnabled() and sw.search:GetText() == "Search on AH", "with the AH open Search on AH is on: " .. tostring(sw.search:GetText()))
    local searched, oldSearch = nil, api.MultiSearchExact
    api.MultiSearchExact = function(_, names) searched = names end
    clickName(r1, "shopping row (AH open)")
    api.MultiSearchExact = oldSearch
    check(searched and searched[1] == "Linen Cloth", "a click with the AH open should search the item")
    -- the footer button: Auctionator's temporary search with every entry and its quantity
    local advanced = #PG.data.advancedSearches
    click(sw.search, "Search on AH")
    local got = PG.data.advancedSearches[advanced + 1]
    check(got and #got == 2 and got[1].searchString == "Linen Cloth" and got[1].isExact == true and got[1].quantity == 3
      and got[2].searchString == "Runecloth" and got[2].quantity == 1, "Search on AH should send every entry with its quantity")
    check(#PG.data.advancedSearches == advanced + 1, "one press, one search")
    checkNoErrors("Search on AH")
    if not wasOpen then AuctionHouseFrame:Hide(); PG.fireEvent("AUCTION_HOUSE_CLOSED") end; tickSeconds(0.5)
    local nx, ny = r2.name:GetCenter()
    PG.mouseMove(nx, PG.SH - ny); PG.clickAt(nx, ny, 2)
    check(menuEntry(itemMenuRows(), "Remove from Ledger Shopping list"), "a right-click on a row opens the item menu with Remove from Ledger Shopping list")
    PG.closeMenu()
    click(r1.remove, "shopping row x"); tickSeconds(0.3)
    check(not Sh.Has(db, 2589) and r1.name:GetText():find("Runecloth", 1, true) and not r2:IsShown(), "x should take the item off and close the gap")
    check(sw.total:GetText() == "Total: " .. SK.Color("-", "muted"), "with no known price the list total is a dash: " .. tostring(sw.total:GetText()))
    check(PG.data.shoppingLists["Ledger Shopping"] == nil, "nothing is written to Auctionator's lists")
    -- drag: the position is saved and the window opens there again
    sw:ClearAllPoints(); sw:SetPoint("CENTER", UIParent, "CENTER", 120, -40)
    sw:GetScript("OnDragStop")(sw)
    check(A.UI.Settings().shoppingPos and A.UI.Settings().shoppingPos.x == 120, "dragging should save the position")
    -- Clear asks first
    local popup, realShow = nil, StaticPopup_Show
    StaticPopup_Show = function(which, text) popup = { which = which, text = text } end
    click(sw.clear, "shopping Clear")
    StaticPopup_Show = realShow
    check(popup and popup.which == "AHLEDGER_CLEAR_SHOPPING" and Sh.Count(db) == 1, "Clear should ask before it empties the list")
    StaticPopupDialogs["AHLEDGER_CLEAR_SHOPPING"].OnAccept(); tickSeconds(0.3)
    check(Sh.Count(db) == 0 and not r1:IsShown() and visibleTexts():find("Nothing on the Ledger Shopping list", 1, true), "accepting Clear should empty the window")
    check(not sw.search:IsEnabled(), "with the list empty Search on AH is greyed out")
    sw:Hide()
    PG.slash("/fal shopping"); tickSeconds(0.5)
    check(sw:IsShown(), "/fal shopping should open the window")
    local _, _, _, x = sw:GetPoint(1)
    check(x == 120, "the window should open where it was left")
    sw:Hide()
  end
  A.History.HomePriceOf = realPrice
  checkNoErrors("shopping list window")
end

-- Escape closes the window
PG.key("Escape"); check(not win:IsShown(), "Escape did not close the window")

-- Blizzard Options page: a small launcher with the key binding
do
  local cat = PG.settingsCategories[1]
  check(cat and cat.panel and cat.name == "Forever Auctionator Ledger", "options page not registered with the Settings API")
  if cat then
    local p = cat.panel
    p:SetSize(600, 400); p:SetPoint("CENTER"); p:SetFrameStrata("FULLSCREEN_DIALOG"); p:Show()
    tickSeconds(0.3); checkNoErrors("options page")
    local ot = visibleTexts()
    for _, label in ipairs({ "Forever Auctionator Ledger", "Version 0.1.0", "or type /fal", "Key binding" }) do
      check(ot:find(label, 1, true), "options page is missing " .. label)
    end
    local open, keyb, clear = visibleButton("Open the window"), visibleButton("Not Bound"), visibleButton("Clear")
    check(open and keyb and clear, "options page buttons missing")
    local O = A.Options
    -- key capture
    local onKey = keyb:GetScript("OnKeyDown")
    check(onKey, "key button has no OnKeyDown")
    PG.inCombat = true
    click(keyb, "key binding button (combat)")
    check(keyb:GetText() == "Not Bound", "key capture must not start in combat")
    PG.inCombat = false
    click(keyb, "key binding button")
    check(keyb:GetText() == "Press a key...", "click did not start key capture")
    onKey(keyb, "LSHIFT")
    check(keyb:GetText() == "Press a key...", "a bare modifier should not end capture")
    onKey(keyb, "ESCAPE")
    check(keyb:GetText() == "Not Bound" and not GetBindingKey("AHLEDGER_TOGGLE"), "ESC did not cancel capture")
    click(keyb, "key binding button (again)")
    IsShiftKeyDown = function() return true end
    onKey(keyb, "K")
    IsShiftKeyDown = function() return false end
    check(GetBindingKey("AHLEDGER_TOGGLE") == "SHIFT-K", "capture did not bind SHIFT-K: " .. tostring(GetBindingKey("AHLEDGER_TOGGLE")))
    check(keyb:GetText() == "Shift-K", "key button should show the bound key, shows " .. tostring(keyb:GetText()))
    check(PG.bindingsSaved == 1, "SaveBindings was not called")
    click(keyb, "key binding button (rebind)")
    onKey(keyb, "F6")
    check(GetBindingKey("AHLEDGER_TOGGLE") == "F6" and PG.bindings["SHIFT-K"] == nil, "rebinding should replace the old key")
    PG.inCombat = true
    click(clear, "Clear (combat)")
    check(GetBindingKey("AHLEDGER_TOGGLE") == "F6", "Clear must refuse in combat")
    PG.inCombat = false
    click(clear, "Clear")
    check(GetBindingKey("AHLEDGER_TOGGLE") == nil and keyb:GetText() == "Not Bound", "Clear did not unbind")
    win:Hide()
    click(open, "Open the window")
    check(win:IsShown(), "Open the window did not open the window")
    p:Hide()
  end
end

-- Auction House mode: the Ledger side panel docks to the right edge of the AH frame
do
  local A_ = A.UI
  check(A_.AHPanelFrame() == nil or not A_.AHPanelFrame():IsShown(), "AH panel shown before the AH opened")
  PG.setMode("ah")
  tickSeconds(1)
  local ah = AuctionHouseFrame
  check(ah and ah:IsShown(), "AuctionHouseFrame not shown")
  check(ah and not ah.AHLedgerTabFrame, "the Ledger tab must be gone from the AH frame")
  local panel = A_.AHPanelFrame()
  check(panel and panel:IsShown(), "AH panel not shown when the AH opened")
  checkNoErrors("ah mode")
  if panel and ah then
    -- FAL-411: Bags is the top tab and the one the panel opens on
    check(panel.tabs[1].key == "bags" and panel.bags.frame:IsShown() and not panel.list:IsShown(), "AH panel should open on its Bags tab, the top one")
    click(panel.tabs[2], "Recent tab")
    check(panel:GetParent() == UIParent, "AH panel must be parented to UIParent")
    local al, ab, aw, ah3 = ah:GetRect()
    local pl, pb, pw, ph = panel:GetRect()
    check(pl >= al + aw and pl - (al + aw) <= 8, "AH panel is not docked to the right of the AH frame")
    check(math.abs(ph - ah3) < 1 and math.abs(pb - ab) < 1, "AH panel height differs from the AH frame")
    local txt = visibleTexts()
    check(txt:find("Today", 1, true) and txt:find("on the AH", 1, true) and txt:find("Ledger", 1, true), "AH panel headings missing")
    local rows = 0
    for _, r in ipairs(panel.rows) do
      if r:IsShown() then
        rows = rows + 1
        check(r.e and r.name:GetText() ~= "", "AH panel row without an item")
        local _, rb, _, rh = r:GetRect()
        local _, lb = panel.list:GetRect()
        check(rb >= lb - 0.5, "AH panel row leaves the list area")
        -- the time text stays on one line above the amount (it once wrapped "36m ago" onto it): one line even in a box
        -- narrower than its text, as the game's wider font gave it
        check(#PG.textLayout(r.ago, r.ago:GetStringWidth() / 2).lines == 1, "AH panel time text wraps: " .. tostring(r.ago:GetText()))
        local _, tb, _, th = r.ago:GetRect()
        local _, mb, _, mh = r.amount:GetRect()
        check(tb and mb and tb + th / 2 > mb + mh, "AH panel time text sits on the amount line: " .. tostring(r.ago:GetText()))
      end
    end
    check(rows >= 3 and rows == math.min(#panel.events, rows), "AH panel drew too few rows: " .. rows)
    -- the numbers are the Ledger page's
    local db = A.DB.Get()
    local T = A.Query.Totals(db, "today", nil, time(), { house = nil })
    check(panel.today:GetText():find(A.Util.CoinsShort(math.abs(T.net)), 1, true), "AH panel Today is not the Ledger page's net for today")
    -- after a trade record the panel builds its posting lists over frames, then refreshes (FAL-363)
    panel.today:SetText("stale")
    A.Data.Changed()
    check(not A.Query.PostingListKept(A.Archive.View(db, A.Query.StartOf("today", time())), A.Query.StartOf("today", time())),
      "a trade record left the panel's posting list kept")
    tickSeconds(1)
    check(panel.today:GetText():find(A.Util.CoinsShort(math.abs(T.net)), 1, true), "AH panel Today did not refresh after a trade record")
    checkNoErrors("ah panel after a record")
    -- a posting list that fails to build (a time that is not a number) shows its error, and the warm-up does not
    -- start over every frame: the panel stays live and refreshes once the posting is gone (FAL-363)
    do
      local Qy, nErr, nChat, warms = A.Query, #PG.errors, #PG.chat, 0
      local realCold = Qy.ColdPostingSteps
      Qy.ColdPostingSteps = function(...) warms = warms + 1; return realCold(...) end
      db.postings[990001] = { id = 990001, t = "soon", itemID = 7, qty = 1, state = "sold" }
      A.Data.Changed()
      tickSeconds(2)
      check(#PG.errors > nErr, "a posting list that failed to build showed no error")
      check(warms <= 2, "the AH panel warm-up started " .. warms .. " times after a failed build")
      for i = nErr + 1, #PG.errors do PG.errors[i].reported = true end
      PG.chatSeen = PG.chatSeen or {}
      for i = nChat + 1, #PG.chat do PG.chatSeen[PG.chat[i]] = true end
      db.postings[990001] = nil
      panel.today:SetText("stale")
      A.Data.Changed()
      tickSeconds(1)
      Qy.ColdPostingSteps = realCold
      check(panel.today:GetText():find(A.Util.CoinsShort(math.abs(T.net)), 1, true), "AH panel did not refresh after a failed build")
      checkNoErrors("ah panel after a failed build")
    end
    -- a second record while the steps run (a post is two records a few frames apart) drops their work: the warm-up
    -- starts over on it, so the frame that draws never builds the posting list itself; a record every frame still
    -- lets the panel draw, a few runs later (FAL-423)
    do
      local realTick, realMemo, realAfter, realCold = PG.tick, A.Data.TradeMemo, C_Timer.After, A.Query.ColdPostingSteps
      local frame, builds, drawn, warmAt, recordAt = 0, {}, nil, nil, nil
      C_Timer.After = function(sec, fn) return realAfter(sec <= 0 and 0.001 or sec, fn) end -- a timer for now runs next frame, as the game's do
      A.Query.ColdPostingSteps = function(...)
        local s = realCold(...)
        if #s > 0 and not warmAt then warmAt, recordAt = frame, frame + #s - 1 end -- the record lands during the last steps
        return s
      end
      PG.tick = function(dt)
        frame = frame + 1
        if frame == recordAt then A.Data.Changed() end
        realTick(dt)
        if not drawn and panel.today:GetText() ~= "stale" then drawn = frame end
      end
      A.Data.TradeMemo = function(d, key, build)
        if type(key) ~= "string" or not key:find("^pl.n$") then return realMemo(d, key, build) end
        return realMemo(d, key, function(...) builds[#builds + 1] = frame; return build(...) end)
      end
      panel.today:SetText("stale")
      A.Data.Changed()
      for _ = 1, 30 do PG.tick(0.25) end
      local built
      for _, b in ipairs(builds) do if drawn and b <= drawn then built = b end end
      check(warmAt and drawn and built and built < drawn, "the AH panel built its posting list in the frame it drew after a second record (warm-up from "
        .. tostring(warmAt) .. ", record " .. tostring(recordAt) .. ", built " .. tostring(built) .. ", drawn " .. tostring(drawn) .. ")")
      panel.today:SetText("stale")
      drawn = nil
      for _ = 1, 40 do A.Data.Changed(); PG.tick(0.25) end
      check(drawn, "a record every frame held the AH panel back")
      PG.tick, A.Data.TradeMemo, C_Timer.After, A.Query.ColdPostingSteps = realTick, realMemo, realAfter, realCold
      tickSeconds(1)
      checkNoErrors("ah panel after records during its warm-up")
    end
    -- row click searches the item on the AH (Auctionator's Shopping tab); ctrl-click opens it in the window (Market);
    -- shift-click puts it on the "(FAL) AH panel" Auctionator list; without Auctionator's search a click says so in the chat
    local first = panel.rows[1]
    if first and first.e and first.e.itemID then
      local api = Auctionator.API.v1
      local oldSearch, searched = api.MultiSearchExact, nil
      api.MultiSearchExact = function(_, names) searched = names end
      local name = A.UI.RecordItemName(first.e)
      win:Hide()
      click(first, "AH panel row")
      check(searched and searched[1] == name and not win:IsShown(), "row click did not search the item on the AH")
      local oldCtrl, oldShift = IsControlKeyDown, IsShiftKeyDown
      IsControlKeyDown = function() return true end
      click(first, "AH panel row, ctrl")
      IsControlKeyDown = oldCtrl
      check(win:IsShown() and win.view.page == "market", "ctrl-click did not open the window on the item")
      win:Hide()
      PG.data.shoppingLists["(FAL) AH panel"] = nil
      IsShiftKeyDown = function() return true end
      click(first, "AH panel row, shift")
      IsShiftKeyDown = oldShift
      local l = PG.data.shoppingLists["(FAL) AH panel"]
      check(l and #l == 1 and l[1]:find(name, 1, true), "shift-click did not put the item on the Ledger shopping list")
      api.MultiSearchExact = nil
      local before = #PG.chat
      click(first, "AH panel row, no Auctionator search")
      check(not win:IsShown() and #PG.chat == before + 1 and PG.chat[#PG.chat]:find("can't search the AH", 1, true),
        "without Auctionator's search a row click should say so and leave the window closed")
      api.MultiSearchExact = oldSearch
      checkItemMenu(first, "AH panel row", first.e.itemID, { open = true })
    end
    -- Open Ledger
    win:Hide()
    click(visibleButton("Open Ledger"), "Open Ledger")
    check(win:IsShown(), "Open Ledger did not open the window")
    win:Hide()
    -- every skin
    local S = A.UI.Skin
    for _, name in ipairs(A.DB.SKIN_KEYS) do
      S.SetTheme(name); tickSeconds(0.3)
      checkNoErrors("ah panel skin " .. name)
      check(panel:IsShown(), "AH panel hidden by a skin change")
    end
    S.SetTheme("stone")
    -- scale follows the setting
    A.DB.Get().settings.scale = 1.2; A.UI.ApplyScale()
    check(panel:GetScale() == 1.2, "AH panel did not take the window scale")
    A.DB.Get().settings.scale = nil; A.UI.ApplyScale()
    check(panel:GetScale() == 1, "AH panel scale not reset")
    -- live data refresh
    local before = panel.events
    A.Data.Changed(); tickSeconds(0.5)
    check(panel.events ~= before, "AH panel did not refresh on a data change")
    -- item data arriving re-renders
    local ev = panel.events
    panel.events = { { itemID = 1 } } -- an item on screen
    PG.fireEvent("GET_ITEM_INFO_RECEIVED", 1, true); tickSeconds(0.5)
    check(panel.events ~= ev and #panel.events == #ev, "AH panel did not refresh on GET_ITEM_INFO_RECEIVED")
    -- only an item on screen is worth a re-render
    local ev2 = panel.events
    panel.events = { { itemID = 1 } }
    local sentinel = panel.events
    PG.fireEvent("GET_ITEM_INFO_RECEIVED", 987654321, true); tickSeconds(0.5)
    check(panel.events == sentinel, "AH panel refreshed for an item that is not on screen")
    PG.fireEvent("GET_ITEM_INFO_RECEIVED", 1, true); tickSeconds(0.5)
    check(panel.events ~= sentinel, "AH panel did not refresh for an item on screen")
    -- post price hint: an item selected on the Auctionator Selling tab, then one in the AH sell frame
    check(not panel.hint:IsShown(), "post hint shown without a selected item")
    local hid
    for _, s in ipairs(A.DB.Get().sales) do if s.itemID then hid = s.itemID; break end end
    check(hid ~= nil, "no sale with an item id in the playground data")
    if hid then
      Auctionator.EventBus:Fire(nil, "BagItemClicked", { itemID = hid })
      tickSeconds(0.3)
      check(panel.hint:IsShown() and panel.hint:GetText():find("Post at", 1, true), "Selling tab selection did not show the post hint")
      check(panel.hint:GetText():find("chance in", 1, true) and panel.hint:GetText():find("[", 1, true), "post hint lacks sale chance or confidence badge")
      -- price points from your own outcomes (PriceCurve): 2-3 lines with chance and net, the best marked
      local adv = panel.advice:IsShown() and panel.advice:GetText() or ""
      check(adv:find("post: sell chance", 1, true), "post hint lacks the price points")
      local _, points = adv:gsub("%d%%|r  |c%x+", "")
      check(points >= 2 and points <= 3, "post hint shows " .. points .. " price points, want 2-3")
      check(adv:find("best", 1, true), "no price point marked best")
      A.DB.Get().settings.priceAdvice = false; A.UI.RefreshAHPanel()
      check(not panel.advice:IsShown() and panel.hint:IsShown(), "the price advice setting did not hide the price points")
      A.DB.Get().settings.priceAdvice = nil; A.UI.RefreshAHPanel()
      check(panel.advice:IsShown(), "price points did not come back with the setting on")
      -- no length picked: chances and the deposit are both for a 24 h post, even when the item's newest
      -- posting (the learned deposit) was a 2 h one
      local newest
      for _, p in pairs(A.DB.Get().postings) do
        if p.itemID == hid and (p.deposit or 0) > 0 and (p.qty or 0) > 0 and A.Verdict.DURATION_MULT[p.duration]
          and (not newest or (p.t or 0) >= (newest.t or 0)) then newest = p end
      end
      check(newest ~= nil, "no posting with a deposit for the hint item in the playground data")
      if newest then
        local oldDur, V = newest.duration, A.Verdict
        newest.duration = 1; A.Data.Changed()
        local realDeposit, depDur = V.Deposit, nil
        V.Deposit = function(l, v, d, ah) depDur = d; return realDeposit(l, v, d, ah) end
        A.UI.RefreshAHPanel(); tickSeconds(0.5) -- after a record it refreshes once its posting lists are built (FAL-363)
        V.Deposit = realDeposit
        local hrs = tonumber((panel.advice:GetText() or ""):match("Per (%d+)h post"))
        check(hrs == 24, "price points not for 24 h with no length picked (" .. tostring(hrs) .. ")")
        check(depDur and V.DURATION_HOURS[depDur] == hrs, "price point deposit for " .. tostring(depDur and V.DURATION_HOURS[depDur])
          .. " h, chances for " .. tostring(hrs) .. " h")
        newest.duration = oldDur; A.Data.Changed(); A.UI.RefreshAHPanel()
      end
      -- every advice line fits the panel width, coin icons included, under Stone and Terminal, from copper
      -- to six-figure gold prices: one line per point (never wrapped), no line truncated, 10% room left
      local H, Sk = A.History, A.UI.Skin
      local realHome = H.HomePrice
      for _, skin in ipairs({ "stone", "terminal" }) do
        Sk.SetTheme(skin)
        for _, price in ipairs({ 9999, 999999, 12345678, 1234567890 }) do
          H.HomePrice = function() return price end
          A.UI.RefreshAHPanel()
          local where = "price points (" .. skin .. ", " .. price .. "c)"
          local fsA = panel.advice
          check(fsA:IsShown(), where .. " not shown")
          local boxW = fsA:GetWidth()
          check(boxW > 150 and boxW <= 240, where .. ": unexpected text width " .. boxW)
          local lay = PG.textLayout(fsA, boxW)
          local _, nl = fsA:GetText():gsub("\n", "")
          check(#lay.lines == nl + 1, where .. ": lines wrapped (" .. #lay.lines .. " laid out, " .. (nl + 1) .. " written)")
          for i, ln in ipairs(lay.lines) do
            local cut = false
            for _, a in ipairs(ln.atoms) do if a.s and a.s:find("...", 1, true) then cut = true end end
            check(ln.w <= boxW + 0.01, where .. ": line " .. i .. " overflows")
            check(not cut and ln.w * 1.1 <= boxW, string.format("%s: line %d too wide (%.0f of %.0f px)", where, i, ln.w, boxW))
          end
        end
      end
      H.HomePrice = realHome; Sk.SetTheme("stone"); A.UI.RefreshAHPanel()
      A.UI.AHPanelSelect(nil); tickSeconds(0.3)
      check(not panel.hint:IsShown(), "clearing the selection did not hide the hint")
      ah:SetPostItem({ itemID = hid }) -- stub location; C_Item.GetItemID may be missing, so select directly too
      A.UI.AHPanelSelect(hid); tickSeconds(0.3)
      check(panel.hint:IsShown(), "sell frame selection did not show the post hint")
      A.UI.AHPanelSelect(nil)
    end
    -- Undercut tab
    click(panel.tabs[3], "Undercut tab")
    check(panel.events ~= nil, "undercut tab has no event list")
    local ownedChar = A.Util.Char()
    local function ownedList() -- two variants of one item: one cheapest on the AH, one every other seller undercuts
      return { { auctionID = 1, itemID = hid, ilvl = 10, suffix = 0, qty = 1, buyout = 1, timeLeftSeconds = 3600 },
        { auctionID = 2, itemID = hid, ilvl = 10, suffix = 7, qty = 1, buyout = 9999999, timeLeftSeconds = 3600 } }
    end
    A.UndercutScan.Clear()
    A.DB.Get().owned[ownedChar] = { t = time(), list = ownedList() }
    A.Data.Changed(); tickSeconds(0.5)
    check(#panel.events == 2 and panel.events[1].kindText and panel.events[1].agoText, "undercut tab did not list the own auctions")
    check(panel.rows[1]:IsShown(), "undercut row not shown")
    do -- FAL-474: Undercut scan checks the AH, one search per press; Cancel undercut cancels a confirmed one, one per press
      local AH, cancels = C_AuctionHouse, {}
      local savedCan, savedCancel, savedOwned = AH.CanCancelAuction, AH.CancelAuction, AH.GetOwnedAuctions
      AH.CanCancelAuction = function() return true end
      AH.CancelAuction = function(id) cancels[#cancels + 1] = id end
      AH.GetOwnedAuctions = function() -- the live list the cancel checks: the snapshot's auctions, unchanged
        local out = {}
        for i, o in ipairs(ownedList()) do
          out[i] = { auctionID = o.auctionID, itemKey = { itemID = o.itemID, itemLevel = o.ilvl, itemSuffix = o.suffix },
            quantity = o.qty, buyoutAmount = o.buyout, status = 0 }
        end
        return out
      end
      local desc = panel.section.desc
      for _, e in ipairs(panel.events) do check(plain(e.kindText):find("Not checked", 1, true), "a row before a scan: " .. plain(e.kindText)) end
      check(desc:GetText() == "Not checked yet", "Undercut header before a scan: " .. tostring(desc:GetText()))
      check(panel.undercutScanBtn:IsShown() and panel.undercutScanBtn:IsEnabled() and panel.toolBar:IsShown(), "Undercut scan not shown")
      check(panel.cancelBtn:IsShown() and not panel.cancelBtn:IsEnabled(), "Cancel undercut enabled before a scan")
      check(panel.cancelBtn:GetRight() <= panel:GetRight() and panel.undercutScanBtn:GetLeft() >= panel:GetLeft(), "Undercut buttons wider than the panel")
      panel.cancelBtn:GetScript("OnEnter")(panel.cancelBtn)
      check(tipText():find("Scan first", 1, true), "Cancel undercut tooltip before a scan: " .. tipText())
      GameTooltip:Hide()
      tickSeconds(2) -- earlier AH searches settle
      click(panel.undercutScanBtn, "Undercut scan")
      check(panel.undercutScanBtn:GetText() == "Waiting...", "Undercut scan while its search runs: " .. tostring(panel.undercutScanBtn:GetText()))
      tickSeconds(1)
      check((desc:GetText() or ""):find("^Scanning"), "Undercut header mid-scan: " .. tostring(desc:GetText()))
      click(panel.undercutScanBtn, "Undercut scan, second variant"); tickSeconds(1)
      check(panel.undercutScanBtn:GetText() == "Rescan", "Undercut scan once done: " .. tostring(panel.undercutScanBtn:GetText()))
      check((desc:GetText() or ""):find("Checked 2 of 2", 1, true), "Undercut header after a scan: " .. tostring(desc:GetText()))
      check(desc:GetStringWidth() <= desc:GetWidth() + 0.5, "Undercut header clipped: " .. tostring(desc:GetText()))
      local first, second = plain(panel.events[1].kindText), plain(panel.events[2].kindText)
      check(first:find("Undercut by", 1, true) and first:find("%d+ ahead"), "the undercut row is not first or not red: " .. first)
      check(panel.events[1].kindText:find("|cffff", 1, true), "the undercut row is not red")
      check(second:find("Lowest", 1, true), "the cheapest row is not Lowest: " .. second)
      panel.rows[1]:GetScript("OnEnter")(panel.rows[1])
      check(tipText():find("%d+ cheaper from other sellers"), "undercut row tooltip: " .. tipText())
      GameTooltip:Hide()
      check(#cancels == 0, "an auction was cancelled without a press")
      check(panel.cancelBtn:IsEnabled(), "Cancel undercut disabled with a confirmed undercut")
      panel.cancelBtn:GetScript("OnEnter")(panel.cancelBtn)
      check(tipText():find("Deposit lost", 1, true), "Cancel undercut tooltip: " .. tipText())
      GameTooltip:Hide()
      click(panel.cancelBtn, "Cancel undercut"); tickSeconds(0.5)
      check(#cancels == 1 and cancels[1] == 2, "Cancel undercut should cancel auction 2 once, got " .. #cancels)
      check(not panel.cancelBtn:IsEnabled(), "Cancel undercut still enabled with nothing left to cancel")
      click(panel.cancelBtn, "Cancel undercut again"); tickSeconds(0.5)
      check(#cancels == 1, "a second press cancelled again: " .. #cancels)
      panel.cancelBtn:GetScript("OnEnter")(panel.cancelBtn)
      check(tipText():find("Nothing undercut", 1, true), "Cancel undercut tooltip with none left: " .. tipText())
      GameTooltip:Hide()
      A.DB.Get().owned[ownedChar].list = {}
      A.Data.Changed(); tickSeconds(0.5)
      check(not panel.cancelBtn:IsShown() and not panel.undercutScanBtn:IsShown(), "Undercut buttons shown without rows")
      AH.CanCancelAuction, AH.CancelAuction, AH.GetOwnedAuctions = savedCan, savedCancel, savedOwned
      A.UndercutScan.Clear()
    end
    checkNoErrors("undercut tab")
    A.DB.Get().owned[ownedChar] = nil
    do -- FAL-411: the small ribbon right of the X swaps the list for the shopping list, in both modes, and back
      local rib, db, Sh, api = panel.shopTab, A.DB.Get(), A.Shopping, Auctionator.API.v1
      local savedList, wasPro = db.shopping, A.Mode.Pro()
      db.shopping = {}
      for _, pro in ipairs({ false, true }) do
        A.Mode.Set(pro); tickSeconds(0.3)
        local mode = pro and "Goblinomics" or "Ledger"
        check(rib:IsShown(), mode .. ": no shopping list ribbon on the AH panel")
        local rl, rb, rw, rh = rib:GetRect()
        local pl, _, pw = panel:GetRect()
        local xl, xb, xw, xh = panel.CloseButton:GetRect()
        check(math.abs(rl - (pl + pw)) < 1 and rl >= xl + xw - 0.5 and rb < xb + xh and rb + rh > xb and rw < 32,
          mode .. ": the shopping ribbon should hang off the panel's edge right of the X, smaller than the side tabs")
        rib:GetScript("OnEnter")(rib)
        check(tipText():find("Ledger Shopping list", 1, true) and tipText():find("click again to go back", 1, true), mode .. ": shopping ribbon tooltip")
        GameTooltip:Hide()
        click(rib, mode .. " shopping ribbon")
        check(panel.section.name:GetText() == "Ledger Shopping list" and panel.empty:IsShown()
          and panel.empty:GetText():find("Nothing on the Ledger Shopping list", 1, true), mode .. ": the ribbon did not show the empty shopping list")
        Sh.Add(db, 2589, "Linen Cloth"); Sh.SetQty(db, 2589, 3); tickSeconds(0.5)
        local r = panel.rows[1]
        check(r:IsShown() and r.name:GetText():find("Linen Cloth", 1, true) and r.kind:GetText():find("x3", 1, true)
          and not panel.empty:IsShown() and panel.section.desc:GetText():find("Total", 1, true), mode .. ": the shopping list row is missing")
        local oldExact, oldAdv, searched, terms = api.MultiSearchExact, api.MultiSearchAdvanced, nil, nil
        api.MultiSearchExact = function(_, names) searched = names end
        api.MultiSearchAdvanced = function(_, t) terms = t end
        click(r, mode .. " shopping row")
        click(panel.shopSearch, mode .. " shopping Search on AH")
        api.MultiSearchExact, api.MultiSearchAdvanced = oldExact, oldAdv
        check(searched and searched[1] == "Linen Cloth" and not win:IsShown(), mode .. ": a shopping row click should search the item")
        check(terms and #terms == 1, mode .. ": Search on AH did not search the shopping list")
        Sh.Clear(db); tickSeconds(0.5)
        click(rib, mode .. " shopping ribbon again")
        check(panel.section.name:GetText() == "Undercut" and not panel.shopSearch:IsShown(), mode .. ": the ribbon did not bring the Undercut tab back")
        checkNoErrors(mode .. " shopping ribbon")
      end
      A.Modules.Set("shopping", false); tickSeconds(0.3)
      check(not rib:IsShown(), "the shopping ribbon stays with the Ledger Shopping list module off")
      A.Modules.Set("shopping", true)
      db.shopping = savedList; A.Mode.Set(wasPro); tickSeconds(0.3)
    end
    click(panel.tabs[2], "Recent tab")
    A.Data.Changed(); tickSeconds(0.5)
    -- X hides it until the next visit; the Ledger tab at the end of the AH tab row and /fal panel bring it back
    click(panel.CloseButton, "AH panel X")
    check(not panel:IsShown() and ah:IsShown(), "X did not hide only the panel")
    A.UI.UpdateAHPanel()
    check(not panel:IsShown(), "panel came back without a new AH visit")
    local back = visibleButton("Ledger")
    check(back ~= nil, "no Ledger tab in the AH tab row after the panel's X")
    if back then
      click(back, "Ledger tab in the AH tab row")
      check(panel:IsShown() and not visible(back), "the Ledger tab did not bring the panel back")
    end
    click(panel.CloseButton, "AH panel X again")
    A.SlashHandler("panel")
    check(panel:IsShown() and not visibleButton("Ledger"), "/fal panel did not bring the panel back")
    click(panel.CloseButton, "AH panel X a third time")
    ah:Hide(); tickSeconds(0.2)
    ah:Show(); tickSeconds(0.2)
    check(panel:IsShown(), "panel did not return on the next AH visit")
    -- setting off: hidden live, stays hidden on the next visit
    A.Modules.Set("ahpanel", false)
    check(not panel:IsShown(), "turning the module off did not hide the panel")
    ah:Hide(); tickSeconds(0.2); ah:Show(); tickSeconds(0.2)
    check(not panel:IsShown(), "panel shown with the module off")
    A.Modules.Set("ahpanel", true)
    check(panel:IsShown(), "turning the module on did not show the panel")
    -- closing the AH hides it
    ah:Hide(); tickSeconds(0.2)
    check(not panel:IsShown(), "panel stayed after the AH closed")
    PG.fireEvent("AUCTION_HOUSE_SHOW"); ah:Show(); tickSeconds(0.2)
    check(panel:IsShown(), "AUCTION_HOUSE_SHOW did not show the panel")
    -- migration of the old tab setting
    local st = { showTab = false }
    A.DB.MigrateSettings(st)
    check(st.ahPanel == nil and st.showTab == nil and st.modules and st.modules.ahpanel == false, "showTab=false not migrated to the AH panel module")
    st = { showTab = true }; A.DB.MigrateSettings(st)
    check(st.modules == nil and st.showTab == nil, "showTab=true not dropped")
  end
end

-- Sell protection (AHL-214): while a post pays less than a vendor after the cut and the deposit, an overlay of ours
-- sits on the sell frame's Post button and eats the click; it goes at the break-even price, Alt-click unlocks Post
-- until the price changes, the module switches it off. Auctionator's Selling tab gets the same overlay.
do
  local ah, Sk = AuctionHouseFrame, A.UI.Skin
  local sf = ah and ah.CommoditiesSellFrame
  local loc, item, loc2
  for b = 0, 4 do
    for s = 1, C_Container.GetContainerNumSlots(b) do
      local c = C_Container.GetContainerItemInfo(b, s)
      local classID = c and select(12, C_Item.GetItemInfo(c.itemID))
      if c and not c.isBound and classID ~= 2 and classID ~= 4 and A.History.VendorPrice(c.itemID, c.hyperlink) then
        if not loc then loc, item = { itemID = c.itemID }, c
        elseif not loc2 and c.itemID ~= item.itemID then loc2 = { itemID = c.itemID } end
      end
    end
  end
  check(loc2, "sell guard: needs a second commodity with a vendor price in the bags")
  check(ah and ah:IsShown() and sf and loc, "sell guard: needs the open AH and a commodity with a vendor price in the bags")
  if ah and ah:IsShown() and sf and loc then
    local post, realPost, posts = sf.PostButton, C_AuctionHouse.PostCommodity, 0
    C_AuctionHouse.PostCommodity = function() posts = posts + 1; return false end -- counts, never posts (keeps the item)
    ah:SetPostItem(loc)
    sf.QuantityInput.InputBox:SetText("1")
    sf.PriceInput:SetAmount(1); tickSeconds(0.5)
    local o = A.UI.SellGuardOverlay("commodity")
    check(o and o:IsShown(), "sell guard: no overlay on Post at 1c")
    if o and o:IsShown() then
      check(PG.clickFrame(post) == o and posts == 0 and o:IsShown(), "sell guard: a plain click on Post got through")
      check((o.text:GetText() or ""):find("Below what a vendor pays: post at", 1, true), "sell guard: the warning line is missing")
      -- the line holds inside the AH window at the largest text size
      Sk.ApplyTextSize(A.Settings.TextOffset({ textSize = "large" })); tickSeconds(0.5)
      local al, ab, aw, ahh = ah:GetRect()
      local ml, mb, mw, mh = o.msg:GetRect()
      check(ml and ml >= al and ml + mw <= al + aw and mb >= ab and mb + mh <= ab + ahh, "sell guard: the warning leaves the AH window at the largest text size")
      check(o.text:GetStringWidth() <= mw, "sell guard: the warning is cut at the largest text size")
      Sk.ApplyTextSize(0); tickSeconds(0.3)
      -- at the break-even price it goes; a copper under, it is back
      local be = o.res.breakEven
      sf.PriceInput:SetAmount(be); tickSeconds(0.5)
      check(not o:IsShown(), "sell guard: overlay stays at the break-even price")
      sf.PriceInput:SetAmount(be - 1); tickSeconds(0.5)
      check(o:IsShown(), "sell guard: overlay missing a copper under break-even")
      -- Alt-click unlocks Post for this price: the next click reaches the Post button
      PG.setMods(false, false, true); click(o, "sell guard overlay with Alt"); PG.setMods(); tickSeconds(0.5)
      check(not o:IsShown(), "sell guard: Alt-click did not unlock Post")
      click(post, "Post after the Alt-click")
      check(posts == 1, "sell guard: Post after the Alt-click did not post")
      sf.PriceInput:SetAmount(be - 2); tickSeconds(0.5)
      check(o:IsShown(), "sell guard: a new price did not lock Post again")
      -- the module off: no overlay; back on: there again
      A.Modules.Set("sellguard", false); tickSeconds(0.5)
      check(not o:IsShown(), "sell guard: overlay shown with the module off")
      A.Modules.Set("sellguard", true); tickSeconds(0.5)
      check(o:IsShown(), "sell guard: overlay missing with the module back on")
      -- an Alt-pass locks again when the quantity, the duration or the item changes, or the AH closes
      local function pass(what)
        sf.PriceInput:SetAmount(1); tickSeconds(0.5)
        PG.setMods(false, false, true); click(o, "sell guard overlay with Alt (" .. what .. ")"); PG.setMods(); tickSeconds(0.5)
        check(not o:IsShown(), "sell guard: Alt-click did not unlock Post before the " .. what .. " change")
      end
      pass("quantity"); sf.QuantityInput.InputBox:SetText("2"); tickSeconds(0.5)
      check(o:IsShown(), "sell guard: a new quantity did not lock Post again")
      pass("duration"); sf.duration = 1; tickSeconds(0.5)
      check(o:IsShown(), "sell guard: a new duration did not lock Post again")
      sf.duration = 2
      if loc2 then
        pass("item"); sf:SetItem(loc2); sf.QuantityInput.InputBox:SetText("2"); sf.PriceInput:SetAmount(1); tickSeconds(0.5)
        check(o:IsShown(), "sell guard: another item at the same price did not lock Post again")
        sf:SetItem(loc); sf.QuantityInput.InputBox:SetText("2")
      end
      pass("AH close"); ah:Hide(); tickSeconds(0.5)
      check(not o:IsShown(), "sell guard: overlay stayed after the AH closed")
      ah:Show(); tickSeconds(0.5)
      check(o:IsShown(), "sell guard: reopening the AH did not lock Post again")
    end
    C_AuctionHouse.PostCommodity = realPost
    sf:SetItem(nil); tickSeconds(0.5)
    check(not (o and o:IsShown()), "sell guard: overlay stayed with no item to post")

    -- Blizzard's item form with several units: the price is per unit, the formula deposit is the whole-copper
    -- total for the post (the stub client has no deposit of its own)
    local isf = ah.ItemSellFrame
    sf:Hide(); isf:Show(); isf:SetItem(loc)
    local vendor = A.History.VendorPrice(item.itemID, item.hyperlink)
    isf.QuantityInput.InputBox:SetText("7"); isf.PriceInput:SetAmount(1); tickSeconds(0.5)
    local io_ = A.UI.SellGuardOverlay("item")
    check(io_ and io_:IsShown() and PG.clickFrame(isf.PostButton) == io_, "sell guard: no overlay on the item form's Post at 1c")
    if io_ and io_:IsShown() then
      local dep = A.SellGuard.FormulaDeposit(vendor, 2, A.Util.AH(), 7)
      check(io_.res.vendorTotal == vendor * 7 and io_.res.deposit == dep and dep == math.floor(dep),
        "sell guard: item form with 7 units: vendor total or deposit wrong")
      local ibe = io_.res.breakEven
      isf.PriceInput:SetAmount(ibe); tickSeconds(0.5)
      check(not io_:IsShown(), "sell guard: item form overlay stays at the break-even unit price for 7")
      isf.PriceInput:SetAmount(ibe - 1); tickSeconds(0.5)
      check(io_:IsShown(), "sell guard: item form overlay missing a copper under break-even for 7")
    end
    isf:SetItem(nil); isf:Hide(); tickSeconds(0.5)
    check(not (io_ and io_:IsShown()), "sell guard: item form overlay stayed with no item")

    -- FAL-345: an item the client has not loaded yet has no vendor price, though Auctionator's vendor cache has one
    -- (what a merchant charges, 4 times what a vendor pays): Post at 1c is not blocked; once the item loads, it is
    local realGI, realAV = C_Item.GetItemInfo, Auctionator.API.v1.GetVendorPriceByItemID
    C_Item.GetItemInfo = function(x, ...)
      local iid = type(x) == "number" and x or tonumber(tostring(x):match("item:(%d+)"))
      if iid == item.itemID then return nil end
      return realGI(x, ...)
    end
    Auctionator.API.v1.GetVendorPriceByItemID = function(_, id) return id == item.itemID and 4 * vendor or nil end
    isf:Show(); isf:SetItem(loc); isf.QuantityInput.InputBox:SetText("1"); isf.PriceInput:SetAmount(1); tickSeconds(0.5)
    check(not (io_ and io_:IsShown()), "sell guard: Post blocked on a vendor price the client has not loaded")
    C_Item.GetItemInfo = realGI; tickSeconds(0.5)
    check(io_ and io_:IsShown(), "sell guard: Post at 1c not blocked once the item loaded")
    Auctionator.API.v1.GetVendorPriceByItemID = realAV
    isf:SetItem(nil); isf:Hide(); tickSeconds(0.5)

    -- Auctionator's Selling tab: the same guard on its Post button (form read through History.SaleForm)
    ah:SelectTab(1) -- the Buy tab: no Blizzard sell frame shows
    local form = CreateFrame("Frame", nil, ah)
    form:SetAllPoints(ah)
    local apost = CreateFrame("Button", nil, form, "UIPanelButtonTemplate")
    apost:SetSize(194, 22); apost:SetPoint("BOTTOMRIGHT", form, "BOTTOMRIGHT", -40, 40); apost:SetText("Post")
    local aprice = 1
    form.PostButton = apost
    form.itemInfo = { itemID = item.itemID, itemLink = item.hyperlink, location = loc, isCommodity = true }
    form.Price = { GetAmount = function() return aprice end }
    form.Quantity = { GetNumber = function() return 1 end }
    function form:GetDuration() return 2 end
    AuctionatorSellingFrame = { SaleItemFrame = form }
    tickSeconds(0.5)
    local ao = A.UI.SellGuardOverlay("auctionator")
    check(ao and ao:IsShown() and PG.clickFrame(apost) == ao, "sell guard: no overlay on Auctionator's Post at 1c")
    aprice = ao and ao.res.breakEven or 1; tickSeconds(0.5)
    check(not (ao and ao:IsShown()), "sell guard: Auctionator overlay stays at the break-even price")
    form:Hide(); AuctionatorSellingFrame = nil; tickSeconds(0.5)
    checkNoErrors("sell guard")
  end
end

-- AH panel Sniper tab: its Scan button starts the scan (one search per click) and shows where it is
do
  local panel, Sn = A.UI.AHPanelFrame(), A.Sniper
  local pro, list = A.Mode.Pro(), A.DB.Get().sniper
  A.Mode.Set(true); tickSeconds(0.2)
  A.DB.Get().sniper = {}; Sn.Add(2589, { pct = 0.9 })
  local snipeTab
  for _, t in ipairs(panel and panel.tabs or {}) do if t.key == "snipe" then snipeTab = t end end
  check(panel and panel:IsShown() and snipeTab and snipeTab:IsShown(), "AH panel has no Sniper tab in Goblinomics mode")
  if snipeTab then
    click(snipeTab, "AH panel Sniper tab"); tickSeconds(0.3)
    check(panel.scanBtn:IsShown() and panel.scanBtn:GetText() == "Scan", "AH panel Sniper tab has no Scan button")
    click(panel.scanBtn, "AH panel Scan")
    local label = panel.scanBtn:GetText()
    check(Sn.Status().total > 0, "AH panel Scan did not start the scan")
    check(label == "Waiting..." or label:match("^Scan %d+/%d+$"), "AH panel Scan label does not follow the scan: " .. tostring(label))
    checkNoErrors("ah panel scan")
    Sn.Stop(); tickSeconds(0.3)
    click(panel.tabs[2], "AH panel Recent tab")
  end
  A.DB.Get().sniper = list
  A.Mode.Set(pro); tickSeconds(0.2)
end

-- AH panel Mass buy tab (FAL-489): a Recent row's menu opens the tab with the item, the order is typed in, Start sends one
-- search, then each Buy next click does one step: the quote, then the confirm. Nothing is bought without a click.
do
  local panel, MB = A.UI.AHPanelFrame(), A.MassBuy
  local pro = A.Mode.Pro()
  A.Mode.Set(true); tickSeconds(0.2)
  local massTab
  for _, t in ipairs(panel and panel.tabs or {}) do if t.key == "massbuy" then massTab = t end end
  check(panel and panel:IsShown() and massTab and massTab:IsShown(), "AH panel has no Mass buy tab in Goblinomics mode")
  if massTab then
    local m = panel.mass
    click(panel.tabs[2], "AH panel Recent tab"); tickSeconds(0.3)
    local row
    for i, r in ipairs(panel.rows) do
      local e = panel.events[i]
      if r:IsVisible() and e and e.itemID == 2589 then row = r break end
    end
    if row then
      pickEntry(row, "AH panel Recent row", "Mass buy"); tickSeconds(0.3)
      check(m.frame:IsVisible() and m.itemBox:GetText() == "Linen Cloth", "the menu's Mass buy did not open the tab with the item: " .. tostring(m.itemBox:GetText()))
    else
      click(massTab, "AH panel Mass buy tab"); tickSeconds(0.3)
    end
    check(m.frame:IsVisible() and not panel.list:IsShown() and m.startBtn:IsVisible() and m.buyBtn:IsVisible(), "Mass buy tab: form and buttons not shown")
    local function typeInto(box, text, what)
      click(box, what); box:SetText("")
      for ch in text:gmatch(".") do PG.char(ch) end
      PG.key("Enter")
    end
    -- the empty Item box says what it takes; a shift-click fills it with an item the player does not own, from Blizzard's link
    -- click (bags, chat) and from Auctionator's rows (ChatFrameUtil.InsertLink), and only while the box has focus
    do
      local snapper = "|cffffffff|Hitem:6289::::::::|h[Longjaw Mud Snapper]|h|r"
      click(m.itemBox, "Mass buy item box"); m.itemBox:SetText("")
      check(m.placeholder:IsShown() and visibleTexts():find("Shift-click or type a name", 1, true) and not visibleTexts():find("drop an item", 1, true), "the empty Item box shows no placeholder, or still offers a drop")
      HandleModifiedItemClick(snapper)
      check(m.itemBox:GetText() == "Longjaw Mud Snapper" and not m.placeholder:IsShown(), "a shift-clicked link did not fill the Item box: " .. m.itemBox:GetText())
      ChatFrameUtil.InsertLink("|cffffffff|Hitem:6291::::::::|h[Brilliant Smallfish]|h|r")
      check(m.itemBox:GetText() == "Brilliant Smallfish", "an Auctionator row's link did not fill the Item box: " .. m.itemBox:GetText())
      m.itemBox:ClearFocus(); HandleModifiedItemClick(snapper)
      check(m.itemBox:GetText() == "Brilliant Smallfish", "a link filled the Item box without focus")
      click(m.qtyBox, "Mass buy quantity"); HandleModifiedItemClick(snapper)
      check(m.itemBox:GetText() == "Brilliant Smallfish", "a link went into the Item box while another box had the focus")
      m.itemBox:SetText(""); check(m.placeholder:IsShown(), "the placeholder did not come back with an empty box")
    end
    typeInto(m.itemBox, "2589", "Mass buy item box"); typeInto(m.qtyBox, "10", "Mass buy quantity"); typeInto(m.maxBox, "40c", "Mass buy max")
    local api = C_AuctionHouse
    local realStart, realConfirm, starts, confirms = api.StartCommoditiesPurchase, api.ConfirmCommoditiesPurchase, 0, 0
    api.StartCommoditiesPurchase = function(...) starts = starts + 1; return realStart(...) end
    api.ConfirmCommoditiesPurchase = function(...) confirms = confirms + 1; return realConfirm(...) end
    click(m.startBtn, "Mass buy Start"); tickSeconds(1)
    checkNoErrors("mass buy start")
    check(m.itemBox:GetText() == "Linen Cloth", "Start did not show the item it found: " .. tostring(m.itemBox:GetText()))
    check(m.startBtn:GetText() == "Stop" and m.buyBtn:GetText() == "Buy 10", "after the search: Stop and Buy 10, got " .. tostring(m.buyBtn:GetText()))
    check((m.range:GetText() or ""):match("^%d+ in range from"), "the listings in range are not shown: " .. tostring(m.range:GetText()))
    check(starts == 0, "Mass buy started a purchase without a Buy next click")
    click(m.buyBtn, "Mass buy Buy next (quote)"); tickSeconds(1)
    check(starts == 1 and confirms == 0 and m.buyBtn:GetText() == "Confirm 10", "the first Buy next should quote 10: " .. tostring(m.buyBtn:GetText()))
    tickSeconds(2)
    check(confirms == 0, "Mass buy confirmed without a click")
    m.itemBox:SetText("Wool Cloth") -- an edit after Start changes nothing the run buys; the progress names the run's item
    click(m.buyBtn, "Mass buy Buy next (confirm)"); tickSeconds(1)
    checkNoErrors("mass buy confirm")
    check(confirms == 1, "the second Buy next should confirm")
    check((m.prog:GetText() or ""):match("^Linen Cloth: bought 10 of 10 for") and m.prog:IsVisible(), "progress not shown: " .. tostring(m.prog:GetText()))
    check((m.state:GetText() or ""):find("Done: bought 10", 1, true), "the run should end at the target: " .. tostring(m.state:GetText()))
    check(m.startBtn:GetText() == "Start" and not m.buyBtn:IsEnabled(), "a finished run: Start again, Buy next off")
    api.StartCommoditiesPurchase, api.ConfirmCommoditiesPurchase = realStart, realConfirm
    MB.Clear()
    click(panel.tabs[2], "AH panel Recent tab"); tickSeconds(0.3)
    check(not m.frame:IsShown() and not m.startBtn:IsShown(), "the Mass buy pane stays on another tab")
  end
  A.Mode.Set(pro); tickSeconds(0.2)
end

-- AH panel Bags tab: bag items grouped by best way to sell, with totals; rebuilt once a bag burst settles
do
  local panel = A.UI.AHPanelFrame()
  -- no character disenchants here: the demo gear has a disenchant value, and these checks are about the AH and vendor
  local oldCanDE, oldKnows = A.DB.Get().canDE, A.SellAdvisor.KnowsDisenchant
  A.DB.Get().canDE, A.SellAdvisor.KnowsDisenchant = nil, function() return false end
  local oldC, oldV = C_Container, Auctionator.API.v1.GetVendorPriceByItemID
  local slots = {
    { itemID = 2589, stackCount = 20, hyperlink = "|cffffffff|Hitem:2589::::::::|h[Linen Cloth]|h|r" },
    { itemID = 2934, stackCount = 5, hyperlink = "|cff9d9d9d|Hitem:2934::::::::|h[Ruined Leather Scraps]|h|r" },
    { itemID = 6731, stackCount = 1, isBound = true },
    { itemID = 4306, stackCount = 1, hasLoot = true },
    -- more AH items (no vendor price) so the AH group has types: cloth, herbs, potions
    { itemID = 2592, stackCount = 8 }, { itemID = 4338, stackCount = 3 }, { itemID = 2447, stackCount = 12 },
    { itemID = 765, stackCount = 6 }, { itemID = 929, stackCount = 2 }, { itemID = 858, stackCount = 4 },
  }
  C_Container = { GetContainerNumSlots = function(b) return b == 0 and #slots or 0 end,
    GetContainerItemInfo = function(b, s) return b == 0 and slots[s] or nil end }
  local BAG_VENDOR = { [2589] = 10, [2934] = 500 }
  -- Auctionator's vendor price cache is what a merchant charges (4x here): never the vendor price (FAL-345)
  Auctionator.API.v1.GetVendorPriceByItemID = function(_, id) return BAG_VENDOR[id] and BAG_VENDOR[id] * 4 end
  local realInfo = C_Item.GetItemInfo -- the client's own vendor price (11th value) is the vendor price
  C_Item.GetItemInfo = function(id, ...)
    local iid = type(id) == "number" and id or tonumber(tostring(id):match("item:(%d+)"))
    local n, l, q, il, e1, e2, e3, e4, e5, e6, _, cls = realInfo(id, ...)
    if not n then return nil end
    return n, l, q, il, e1, e2, e3, e4, e5, e6, BAG_VENDOR[iid], cls
  end
  check(panel and panel:IsShown(), "AH panel not shown for the Bags tab")
  if panel and panel:IsShown() then
    click(panel.tabs[1], "AH panel Bags tab")
    tickSeconds(1)
    checkNoErrors("ah panel bags")
    check(panel.bags.frame:IsShown() and not panel.list:IsShown(), "Bags tab not shown")
    local R = A.SellAdvisor.state.result
    check(R and #R.groups == 2 and R.groups[1].action == "ah" and R.groups[2].action == "vendor", "bag list groups")
    do -- Bags are split by item type inside a sell-way group: sub-header rows, subtotal desc, items by value desc
      local ag, vg = R.groups[1], R.groups[2]
      check(#ag.items > A.SellAdvisor.TYPE_MIN and #ag.types == 3, "AH group should hold three types, got " .. #ag.types)
      local keys = {}
      for _, t in ipairs(ag.types) do keys[#keys + 1] = t.key end
      table.sort(keys)
      check(table.concat(keys, ",") == "0:1,7:5,7:9", "bag types: " .. table.concat(keys, ","))
      local sum, units = 0, 0
      for i, t in ipairs(ag.types) do
        sum, units = sum + t.total, units + t.count
        if i > 1 then check(ag.types[i - 1].total >= t.total, "bag types not by subtotal desc") end
        for j = 2, #t.items do check(t.items[j - 1].total >= t.items[j].total, "bag items not by value desc inside " .. t.label) end
      end
      check(sum == ag.total and units == ag.count, "the type subtotals do not add up to the group total")
      check(R.total == ag.total + vg.total, "bag total changed by the types")
      panel.bags:Render()
      local ent = panel.bags:Entries()
      check(ent[1].g == ag, "first entry is the AH group header")
      local at, subs = 2, {}
      for i, t in ipairs(ag.types) do
        check(ent[at] and ent[at].sub == t, "entry " .. at .. " should be the sub-header of " .. t.label)
        subs[#subs + 1] = t.label .. " " .. A.Util.CoinsShort(t.total)
        at = at + 1
        for _, it in ipairs(t.items) do
          check(ent[at] and ent[at].it == it, "item " .. it.itemID .. " not under its type " .. t.label)
          at = at + 1
        end
      end
      check(ent[at] and ent[at].g == vg and ent[at + 1] and ent[at + 1].it and not ent[at + 1].sub, "a one-item vendor group has no sub-header")
      local r2 = panel.bags.rows[2]
      local t1 = ag.types[1]
      check(r2 and r2:IsShown() and r2.e.sub == t1 and r2.name:GetText():find(t1.label, 1, true)
        and r2.amount:GetText():find(A.Util.CoinsShort(t1.total), 1, true), "sub-header row lacks the type name or subtotal")
      check(panel.bags.rows[3].e.indent == 10 and panel.bags.rows[1].e.indent == nil, "type items should be indented under their sub-header")
      do -- geometry: header text at 6, sub-header text and the items' icons 10 further in, no row overlaps the next
        local rows = panel.bags.rows
        local function dx(r, part) return part:GetLeft() - r:GetLeft() end
        check(dx(rows[1], rows[1].name) == 6, "group header text should start 6 in, got " .. dx(rows[1], rows[1].name))
        check(dx(rows[2], rows[2].name) == 16, "sub-header text should start 16 in, got " .. dx(rows[2], rows[2].name))
        check(dx(rows[3], rows[3].icon) == 16, "an item under a sub-header should start 16 in, got " .. dx(rows[3], rows[3].icon))
        check(rows[3].name:GetLeft() > rows[3].icon:GetRight() and rows[3].name:GetRight() <= rows[3].amount:GetLeft(), "type item name overlaps its icon or amount")
        check(rows[2].name:GetRight() <= rows[2].amount:GetLeft(), "sub-header name overlaps its subtotal")
        check(rows[2]:GetBottom() >= rows[3]:GetTop() - 0.5, "sub-header row overlaps the first item row")
      end
    end
    check(R and R.skipped.soulbound == 1 and R.skipped.openable == 1, "bound and openable bag items not skipped")
    do -- FAL-499: an item Polestar says a guide step needs is listed under Keep, and its hover says why
      local SA = A.SellAdvisor
      local list = { { itemID = 2589, count = 3, kept = true, polestar = true, verdict = { best = "vendor", net = 100 } },
        { itemID = 2592, count = 1, verdict = { best = "ah", net = 100 } } }
      local pass = SA.Group(list)
      pass.items, pass.skipped, pass.t, pass.ah = list, { count = 0 }, time(), "faction"
      SA.state.result = pass
      check(SA.KeepGroup(pass) and SA.KeepGroup(pass).items[1].polestar, "the seeded pass should keep the Polestar item")
      panel.bags:Render()
      local header, prow
      for _, r in ipairs(panel.bags.rows) do
        if r:IsShown() and r.e and r.e.g and r.e.g.action == "keep" then header = r end
        if r:IsShown() and r.e and r.e.it and r.e.it.polestar then prow = r end
      end
      check(header and prow, "the panel's list should show the Keep group and the item Polestar needs")
      if prow then
        prow:GetScript("OnEnter")(prow)
        check(tipText():find("Needed by Polestar x3", 1, true), "its hover should say Polestar needs it, got: " .. tipText())
        GameTooltip:Hide()
      end
      checkNoErrors("polestar bags row")
      SA.state.result = R
      panel.bags:Render()
    end
    local txt = visibleTexts()
    check(txt:find("Post on the AH", 1, true) and txt:find("Sell to a vendor", 1, true), "bag group headers not drawn")
    local drawn = false
    for _, r in ipairs(panel.bags.rows) do
      if r:IsShown() and R and r.amount:GetText():find(A.Util.CoinsShort(R.groups[2].total), 1, true) then drawn = true end
    end
    check(drawn, "vendor group total not drawn")
    do -- AHL-155: a plain click puts the item up for sale on Auctionator's Selling tab (the player presses Post), Ctrl-click opens the Ledger
      local H = A.History
      local fired, tabClicks, posted = {}, 0, 0
      local saved = { tab = AuctionatorTabs_Selling, cache = AuctionatorBagCacheFrame, loc = ItemLocation, cah = C_AuctionHouse,
        link = C_Item.GetItemLink, groups = Auctionator.Groups, chat = IsControlKeyDown, alt = IsAltKeyDown }
      local valid = true
      AuctionatorTabs_Selling = { Click = function() tabClicks = tabClicks + 1 end }
      AuctionatorBagCacheFrame = {
        CacheLinkInfo = function(_, link, cb) cb() end,
        GetByLinkInstant = function(_, link)
          local id = tonumber(link:match("item:(%d+)"))
          return { locations = {}, itemCount = 0, itemLink = link, itemID = id, itemName = "x", quality = 1, classID = 7, sortKey = "k" .. id }
        end }
      Auctionator.Groups = { Utilities = { ToPostingItem = function(i)
        return { itemLink = i.itemLink, itemID = i.itemID, count = i.itemCount, location = i.locations[1], auctionable = true } end } }
      ItemLocation = { CreateFromBagAndSlot = function(_, b, s) return { bag = b, slot = s, IsValid = function() return true end } end }
      C_AuctionHouse = { IsSellItemValid = function() return valid end, GetAvailablePostCount = function(loc) return 20 end,
        PostItem = function() posted = posted + 1 end, PostCommodity = function() posted = posted + 1 end,
        ConfirmCommoditiesPurchase = function() posted = posted + 1 end, CancelAuction = function() posted = posted + 1 end }
      C_Item.GetItemLink = function(loc) return "|Hitem:" .. tostring(slots[loc.slot].itemID) .. "::::::::|h[x]|h" end
      local listener = { ReceiveEvent = function(_, ev, info) fired[#fired + 1] = { ev = ev, info = info } end }
      Auctionator.EventBus:Register(listener, { Auctionator.Selling.Events.BagItemClicked })
      local function chatSince(n)
        local out = {}
        for i = n + 1, #PG.chat do out[#out + 1] = PG.chat[i] end
        PG.chatSeen = PG.chatSeen or {}
        for _, l in ipairs(out) do PG.chatSeen[l] = true end -- expected messages, not errors
        return table.concat(out, "\n")
      end
      check(H.CanSell(), "the mock Selling path should be complete")
      panel.bags:Render()
      local linen
      for _, g in ipairs(R.groups) do for _, it in ipairs(g.items) do if it.itemID == 2589 then linen = it end end end
      local function bagRow()
        for _, r in ipairs(panel.bags.rows) do if r:IsShown() and r.e and r.e.it == linen then return r end end
      end
      local row = bagRow()
      check(row and linen and linen.bag == 0 and linen.slot == 1, "the Linen Cloth bag row is missing")
      if row then
        row:GetScript("OnEnter")(row)
        local tip = tipText()
        check(tip:find("Click post it", 1, true) and tip:find("Ctrl-click open it in the Ledger", 1, true), "bag row hover lacks the click lines: " .. tip)
        -- every hint reads "<Key> action" and comes last, after one blank line
        check(tip:find("\n  \nClick post it", 1, true) and not tip:find("Click:", 1, true), "the bag row hints should follow one blank line, as Key action: " .. tip)
        GameTooltip:Hide()
        win:Hide()
        click(row, "AH panel bag row")
        check(#fired == 1 and fired[1].info.itemID == 2589 and fired[1].info.location.bag == 0 and fired[1].info.location.slot == 1
          and fired[1].info.count == 20 and fired[1].info.itemLink:find("item:2589", 1, true), "a bag row click did not hand the item to the Selling tab")
        check(tabClicks == 1 and not win:IsShown() and posted == 0, "a bag row click should open the Selling tab only: no window, nothing posted")
        -- the slot hint may be stale: the item is looked up again
        linen.bag, linen.slot = 0, 9
        click(row, "AH panel bag row, stale slot")
        check(#fired == 2 and fired[2].info.location.slot == 1, "a stale slot hint should fall back to the slot that holds the item")
        linen.bag, linen.slot = 0, 1
        -- Ctrl-click: the Ledger
        IsControlKeyDown = function() return true end
        click(row, "AH panel bag row, ctrl")
        IsControlKeyDown = saved.chat
        check(#fired == 2 and win:IsShown() and win.view.page == "market", "ctrl-click on a bag row did not open the item in the Ledger")
        win:Hide()
        -- an item the AH refuses, and a client without Auctionator's Selling tab: a message, no error, no window
        local n = #PG.chat
        valid = false
        click(row, "AH panel bag row, not sellable")
        valid = true
        check(#fired == 2 and not win:IsShown() and chatSince(n):find("can't put it up for sale", 1, true), "an item the AH refuses should say so")
        n = #PG.chat
        AuctionatorTabs_Selling = nil
        click(row, "AH panel bag row, no Selling tab")
        check(#fired == 2 and not win:IsShown() and chatSince(n):find("Selling tab is not available", 1, true), "without Auctionator's Selling tab a click should say so")
        AuctionatorTabs_Selling = { Click = function() tabClicks = tabClicks + 1 end }
        -- the AH closed: the row keeps opening the Ledger
        local ahShown = AuctionHouseFrame.IsShown
        AuctionHouseFrame.IsShown = function() return false end
        row:GetScript("OnClick")(row)
        AuctionHouseFrame.IsShown = ahShown
        check(#fired == 2 and win:IsShown() and win.view.page == "market", "with the AH closed a bag row click should open the Ledger")
        win:Hide()
        -- Ledger mode keeps the Bags tab, selected, and its click still sells
        local wasPro = A.Mode.Pro()
        A.Mode.Set(false); tickSeconds(0.5)
        check(panel.tabs[1]:IsShown() and panel.bags.frame:IsShown(), "Ledger mode: the Bags tab should stay shown and selected")
        row = bagRow()
        check(row ~= nil, "Ledger mode: the Linen Cloth bag row is missing")
        if row then
          click(row, "AH panel bag row, Ledger mode")
          check(#fired == 3 and fired[3].info.itemID == 2589 and not win:IsShown(), "Ledger mode: a bag row click did not put the item up for sale")
        end
        A.Mode.Set(wasPro); tickSeconds(0.3)
      end
      -- the other tabs' rows: sell-side rows with the item in the bags sell, everything else keeps its action
      click(panel.tabs[2], "AH panel Recent tab")
      local r1 = panel.rows[1]
      local function rowOf(e)
        r1.e = e
        return r1:GetScript("OnClick")
      end
      local search, searched = Auctionator.API.v1.MultiSearchExact, nil
      Auctionator.API.v1.MultiSearchExact = function(_, names) searched = names end
      local function press(e, alt)
        fired, searched = {}, nil
        IsAltKeyDown = function() return alt == true end
        rowOf(e)(r1)
        IsAltKeyDown = saved.alt
      end
      press({ itemID = 2589, kind = "expired", itemName = "Linen Cloth" })
      check(#fired == 1 and fired[1].info.itemID == 2589 and not searched, "an expired posting with the item in the bags should go to the Selling tab")
      press({ itemID = 2589, kind = "cancelled", itemName = "Linen Cloth" })
      check(#fired == 1 and not searched, "a cancelled posting with the item in the bags should go to the Selling tab")
      press({ itemID = 2589, kind = "expired", itemName = "Linen Cloth" }, true)
      check(#fired == 0 and searched and searched[1] == "Linen Cloth", "Alt-click should search instead")
      press({ itemID = 2589, kind = "sold", itemName = "Linen Cloth" })
      check(#fired == 0 and searched and searched[1] == "Linen Cloth", "a sold row should search")
      press({ itemID = 2589, kind = "bought", itemName = "Linen Cloth" })
      check(#fired == 0 and searched, "a bought row should search")
      press({ itemID = 12345, kind = "expired", itemName = "Not In Bags" })
      check(#fired == 0 and searched and searched[1] == "Not In Bags", "an expired posting whose item is not in the bags should search")
      r1.e = { itemID = 2589, kind = "expired", itemName = "Linen Cloth" }
      r1:GetScript("OnEnter")(r1)
      check(tipText():find("Click put it up for sale in Auctionator", 1, true) and tipText():find("Alt-click search the AH", 1, true), "a sell-side row hover lacks its click lines")
      GameTooltip:Hide()
      r1.e = { itemID = 2589, kind = "sold", itemName = "Linen Cloth" }
      r1:GetScript("OnEnter")(r1)
      check(tipText():find("Click search the AH", 1, true) and not tipText():find("put it up for sale", 1, true), "a sold row hover should offer the search")
      GameTooltip:Hide()
      click(panel.tabs[3], "AH panel Undercut tab")
      press({ itemID = 2589, itemName = "Linen Cloth", qty = 3 })
      check(#fired == 1, "an Undercut row with the item in the bags should go to the Selling tab")
      click(panel.tabs[2], "AH panel Recent tab again")
      Auctionator.API.v1.MultiSearchExact = search
      check(posted == 0, "nothing may be posted, bought or cancelled from a click")
      for _, i in ipairs(Auctionator.EventBus.listeners) do if i == listener then table.remove(Auctionator.EventBus.listeners, _) break end end
      AuctionatorTabs_Selling, AuctionatorBagCacheFrame, ItemLocation, C_AuctionHouse = saved.tab, saved.cache, saved.loc, saved.cah
      C_Item.GetItemLink, Auctionator.Groups = saved.link, saved.groups
      click(panel.tabs[1], "AH panel Bags tab again"); tickSeconds(0.3)
      checkNoErrors("ah panel bag clicks")
    end
    do -- the window's Bags page: one column per sell way over the same data (UI/BagsColumns.lua)
      local prevPage, wasShown = view.page, win:IsShown()
      local w0, h0 = win:GetSize()
      win:Show(); view:SetPage("bags"); tickSeconds(1)
      checkNoErrors("bags page")
      local bp = view.pages.bags
      local bc = bp.columns
      local R2 = A.SellAdvisor.state.result
      local ag, vg = R2.groups[1], R2.groups[2]
      local CS = A.Util.CoinsShort
      check(bp.frame:IsShown() and bc.frame:IsVisible(), "the Bags page did not show")
      local cols = bc.cols
      check(#cols == 3 and cols[1].action == "ah" and cols[2].action == "vendor" and cols[3].action == "de", "the Bags columns are not AH, vendor, disenchant in that order")
      local function box(f) local l, b, w, h = f:GetRect(); return { l, b, l + w, b + h } end
      for i, want in ipairs({ "Post on the AH", "Sell to a vendor", "Disenchant" }) do
        check(cols[i].head.name:GetText():find(want, 1, true), "column " .. i .. " header lacks " .. want)
        check(cols[i].frame:IsShown(), "column " .. i .. " is hidden")
        if i > 1 then check(box(cols[i - 1].frame)[3] <= box(cols[i].frame)[1] + 0.5, "column " .. i .. " overlaps the one before") end
      end
      local w1, w2, w3 = cols[1].frame:GetWidth(), cols[2].frame:GetWidth(), cols[3].frame:GetWidth()
      check(w1 > w2 and math.abs(w2 - w3) <= 1, "the columns keep their widths whatever they hold (" .. w1 .. ", " .. w2 .. ", " .. w3 .. ")")
      -- per-column totals add up to the grand total; each header shows its total and its share
      local sum = 0
      for _, col in ipairs(cols) do sum = sum + (col.group and col.group.total or 0) end
      check(sum == R2.total and sum == ag.total + vg.total, "the column totals do not add up to the grand total")
      for _, col in ipairs(cols) do
        local g = col.group
        local amount = col.head.amount:GetText()
        check(amount:find(CS(g and g.total or 0), 1, true), col.action .. " column header lacks its total")
        check(tonumber(amount:gsub("|c%x%x%x%x%x%x%x%x", ""):match("(%d+)%%")) == math.floor((g and g.total or 0) / R2.total * 100 + 0.5), col.action .. " column header has the wrong share: " .. amount)
        check(col.head.name:GetText():find("· " .. (g and g.count or 0), 1, true), col.action .. " column header lacks its unit count")
      end
      check(bc.total:GetText():find("Bags", 1, true) and bc.total:GetText():find(CS(R2.total), 1, true) and bc.total:GetText():find("best way per item", 1, true), "the summary line lacks the grand total")
      check(bc.note:GetText():find("Skipped 1 soulbound, 1 openable", 1, true), "the footer lacks what was skipped: " .. tostring(bc.note:GetText()))
      -- the same items as the AH panel's list
      local nPanel = 0
      for _, e in ipairs(panel.bags:Entries()) do if e.it then nPanel = nPanel + 1 end end
      check(nPanel == #ag.items + #vg.items and nPanel > 0, "the AH panel list and the Bags page hold different items")
      check(panel.bags.total:GetText():find(CS(R2.total), 1, true), "the AH panel list shows another grand total")
      -- type groups: sub-header (chevron, type, units, subtotal), biggest subtotal first, collapsible
      local ent = bc:Entries("ah")
      local nAll = #ent
      local t1 = ag.types[1]
      check(ent[1].sub == t1 and ent[1].open, "the AH column should start with its biggest type group")
      local r1, r2 = cols[1].rows[1], cols[1].rows[2]
      check(r1:IsShown() and r1.e.sub == t1 and r1.name:GetText():find(t1.label, 1, true) and r1.name:GetText():find("· " .. t1.count, 1, true)
        and r1.amount:GetText():find(CS(t1.total), 1, true), "the type group header lacks its type, units or subtotal")
      check(r1.chev:IsShown() and not r1.icon:IsShown() and r2.icon:IsShown() and not r2.chev:IsShown(), "sub-headers carry a chevron, items an icon")
      check(r1.chev._rot == 0, "an open group's chevron should point down")
      click(r1, "AH column first type group"); tickSeconds(0.1)
      local after = bc:Entries("ah")
      check(#after == nAll - #t1.items and not after[1].open, "closing a type group should hide its items")
      check(cols[1].rows[2].e.sub == ag.types[2], "the next type group should follow a closed one")
      check(cols[1].rows[1].chev._rot ~= 0, "a closed group's chevron should turn")
      check(#bc:Entries("vendor") == #vg.items + #vg.types, "closing a group in one column changed another")
      click(cols[1].rows[1], "AH column first type group again"); tickSeconds(0.1)
      check(#bc:Entries("ah") == nAll, "opening the type group again should bring its items back")
      local ve = bc:Entries("vendor")
      check(#ve == 2 and ve[1].sub and ve[2].it and ve[2].indent > 0, "a one-item way keeps its type group on the Bags page")
      -- a way with nothing in it keeps its column and shows one dim line
      check(cols[3].group == nil and cols[3].empty:IsShown() and cols[3].empty:GetText() == "Nothing to disenchant", "the empty disenchant column lacks its line")
      check(not (cols[3].rows[1] and cols[3].rows[1]:IsShown()) and not cols[1].empty:IsShown(), "empty line shown with items, or rows without any")
      -- rows: click opens the item
      local linenRow
      -- the row showing Linen Cloth now: rows are reused, and a data change (a module toggle relearns the deposit
      -- rate from the postings) can reorder them
      local function findLinen()
        for _, r in ipairs(cols[1].rows) do if r:IsShown() and r.e and r.e.it and r.e.it.itemID == 2589 then linenRow = r end end
        return linenRow
      end
      findLinen()
      check(linenRow, "the Bags page lacks the Linen Cloth row")
      if linenRow then
        linenRow:GetScript("OnEnter")(linenRow)
        GameTooltip:Hide()
        -- FAL-294: a right-click opens the Keep / Ignore menu; Ignore takes the item off the page at once, Stop
        -- ignoring (Settings, /fal unignore) brings it back with the next bag pass
        checkItemMenu(linenRow, "Bags row", 2589, {})
        do
          local idb = A.DB.Get()
          local function menuEntries()
            local es = {}
            if PG.menu then for _, r in ipairs(PG.menu._rows) do if r:IsShown() then es[#es + 1] = r end end end
            return es
          end
          PG.clickFrame(linenRow, 2)
          local es = menuEntries()
          check(menuEntry(es, "Keep this item") and menuEntry(es, "Ignore this item"), "the Bags page right-click menu lacks Keep and Ignore")
          local ignore = menuEntry(es, "Ignore this item")
          if ignore then PG.clickFrame(ignore) end
          if PG.menu then PG.menu:Hide() end
          tickSeconds(0.5)
          check(A.IgnoredItems.Is(idb, 2589), "the Bags page menu did not ignore the item")
          local function onPage()
            for _, col in ipairs(cols) do
              for _, r in ipairs(col.rows) do if r:IsShown() and r.e and r.e.it and r.e.it.itemID == 2589 then return r end end
            end
          end
          check(onPage() == nil, "an ignored item is still on the Bags page")
          A.IgnoredItems.Set(idb, 2589, false); tickSeconds(1.5)
          linenRow = nil; findLinen()
          check(linenRow, "an item let go of is not back on the Bags page")
          checkNoErrors("bags page keep and ignore menu")
        end
        -- AHL-150: a plain click peeks at the item beside the window and the page stays
        local pw, ph = win:GetSize()
        local pt = { win:GetPoint(1) }
        click(linenRow, "Bags page item row"); tickSeconds(0.3)
        local peek = win.peek
        check(view.page == "bags" and peek and peek.frame:IsVisible() and peek:Key() == "2589",
          "a Bags page item click should peek at the item and keep the page")
        check(peek and peek.detail.pinButton:IsVisible() and peek.detail.chart.frame:IsVisible(), "the peek lacks the item's detail")
        local other
        for _, r in ipairs(cols[1].rows) do if r:IsShown() and r.e and r.e.it and r.e.it.itemID ~= 2589 then other = r end end
        if other and peek then
          click(other, "another Bags page item row"); tickSeconds(0.2)
          check(view.page == "bags" and peek:Key() == tostring(other.e.it.itemID), "a second item click should swap the peek's item")
        end
        checkNoErrors("item peek")
        if peek then
          -- docks right, else left, else over the window's right side
          local function placeAt(point, w)
            win:ClearAllPoints(); win:SetPoint(point, UIParent, point, 0, 0); win:SetSize(w, ph); tickSeconds(0.1)
            peek:Place(); PG.tick(0)
          end
          placeAt("LEFT", 840)
          check(peek.side == "right" and peek.frame:GetLeft() >= win:GetRight(), "the peek should dock right with room there, side " .. tostring(peek.side))
          -- AHL-197: docked outside, the drawer has its own backdrop, so a see-through theme panel (Classic) is opaque.
          -- AHL-199: it wears the window's frame: the same template, flat chrome exactly when the window has it, no
          -- close X of its own beside its Close button.
          local Sk = A.UI.Skin
          local skin0 = Sk.theme.name
          local function flat(fr) return fr.flatChrome ~= nil and fr.flatChrome.bg:IsShown() end
          for _, skin in ipairs({ "blizzard", "stone", "terminal" }) do
            Sk.SetTheme(skin); PG.tick(0)
            local bg = peek.body.skinBg
            check(bg and bg:IsShown() and select(4, bg:GetVertexColor()) >= 1, skin .. ": the docked peek is see-through")
            check(peek.frame.TitleContainer ~= nil and flat(peek.frame) == flat(win),
              skin .. ": the docked peek does not wear the window's frame")
            local x = peek.frame.CloseButton
            check(not (x and x:IsVisible()), skin .. ": the docked peek shows a close X beside its Close button")
          end
          Sk.SetTheme(skin0); PG.tick(0)
          placeAt("RIGHT", 840)
          check(peek.side == "left" and peek.frame:GetRight() <= win:GetLeft(), "the peek should dock left with room only there, side " .. tostring(peek.side))
          placeAt("CENTER", 960)
          check(peek.side == "inside" and peek.frame:GetRight() <= win:GetRight() and peek.frame:GetLeft() > win:GetLeft(),
            "the peek should sit inside the window with no room either side, side " .. tostring(peek.side))
          -- over the window it starts under the nav row: every nav button stays clickable
          local function navBlocked()
            PG.tick(0)
            for _, e in ipairs(PG.frameOrder()) do
              local b = e.f
              if b._cname == "Button" and b:IsVisible() then
                local p, inNav = b:GetParent(), false
                while p do if p == view.nav then inNav = true; break end; p = p:GetParent() end
                if inNav then
                  local x, y = b:GetCenter()
                  PG.mouseMove(x, PG.SH - y)
                  local h, ok = PG.hover, false
                  while h do if h == b then ok = true; break end; h = h:GetParent() end
                  if not ok then return b end
                end
              end
            end
          end
          local function blockedName(b) return tostring(b and b._fs and b._fs:GetText() or b) end
          local blocked = navBlocked()
          check(not blocked, "the peek over the window covers a nav button: " .. blockedName(blocked))
          local theme0 = Sk.theme.name
          Sk.SetTheme("stone"); Sk.ApplyTextSize(3); win:SetSize(820, 470); tickSeconds(0.3); peek:Place()
          blocked = navBlocked()
          check(peek.side == "inside" and not blocked, "stone 820x470 at text size +3: the peek covers a nav button: " .. blockedName(blocked))
          Sk.ApplyTextSize(0); Sk.SetTheme(theme0); win:SetSize(960, ph); tickSeconds(0.3); peek:Place()
          -- over the page, Close is the peek's own button
          click(peek.closeButton, "peek Close"); tickSeconds(0.1)
          check(not peek.frame:IsShown() and view.page == "bags", "Close should hide the peek and keep the page")
          win:ClearAllPoints(); win:SetPoint(unpack(pt)); win:SetSize(pw, ph); tickSeconds(0.3)
          -- Escape closes it, other keys go on to the game
          click(linenRow, "Bags page item row (peek again)"); tickSeconds(0.1)
          peek.frame:GetScript("OnKeyDown")(peek.frame, "B")
          check(peek.frame:IsShown(), "a key other than Escape closed the peek")
          peek.frame:GetScript("OnKeyDown")(peek.frame, "ESCAPE")
          check(not peek.frame:IsShown() and win:IsShown(), "Escape should close the peek and leave the window")
          -- turning the Market module off closes it
          click(linenRow, "Bags page item row (peek, then Market off)"); tickSeconds(0.1)
          A.Modules.Set("market", false); tickSeconds(0.2)
          check(not peek.frame:IsShown(), "turning Market off should close the peek")
          A.Modules.Set("market", true); tickSeconds(0.2)
          if view.page ~= "bags" then view:SetPage("bags"); tickSeconds(0.3) end
          -- hiding the window closes it
          click(linenRow, "Bags page item row (peek, then hide)"); tickSeconds(0.1)
          win:Hide(); win:Show(); tickSeconds(0.2)
          check(not peek.frame:IsShown(), "the peek should not come back when the window opens again")
          -- Open in Market opens the Market page on the item and closes the peek
          view:SetPage("bags"); tickSeconds(0.2); bp:Refresh(); tickSeconds(0.3); findLinen()
          click(linenRow, "Bags page item row (peek, then Market)"); tickSeconds(0.1)
          click(peek.openButton, "peek Open in Market"); tickSeconds(0.2)
          check(view.page == "market" and view.pages.market.sel == "2589" and not peek.frame:IsShown(), "Open in Market should open Market on the item")
          -- on the Market page a peek selects the item there
          A.UI.PeekItem(2592); tickSeconds(0.2)
          check(view.page == "market" and view.pages.market.sel == "2592" and not peek.frame:IsShown(), "a peek on the Market page should select the item there")
          -- Shift-click does not open Market any more: Open in Market is the drawer's button
          view:SetPage("bags"); tickSeconds(0.2); bp:Refresh(); tickSeconds(0.3); findLinen()
          local oldShift = IsShiftKeyDown
          IsShiftKeyDown = function() return true end
          click(linenRow, "Bags page item row (shift)"); tickSeconds(0.2)
          IsShiftKeyDown = oldShift
          check(view.page ~= "market", "Shift-click on a Bags item should not open Market")
          if peek.frame:IsShown() then peek:Close() end
          checkNoErrors("item peek actions")
        end
        win:ClearAllPoints(); win:SetPoint(unpack(pt)); win:SetSize(pw, ph)
        view:SetPage("bags"); tickSeconds(0.3)
      end
      -- each column scrolls on its own; Focus scrolls an item into view and opens its group
      win:SetSize(w0, 250); tickSeconds(0.4)
      local c1 = cols[1]
      check(c1.offset == 0, "nothing scrolled yet")
      local shownRows = 0
      for _, r in ipairs(c1.rows) do if r:IsShown() then shownRows = shownRows + 1 end end
      local room = #bc:Entries("ah") - shownRows
      check(room > 0, "the short window should leave the AH column more to scroll to")
      local top0 = c1.rows[1].e
      c1.frame:GetScript("OnMouseWheel")(c1.frame, -1)
      check(c1.offset == math.min(3, room) and c1.rows[1].e ~= top0 and cols[2].offset == 0 and cols[3].offset == 0, "the wheel should scroll only its own column")
      check(c1.thumb:IsShown(), "a scrolled column should show its scroll marker")
      c1.frame:GetScript("OnMouseWheel")(c1.frame, 1)
      check(c1.offset == 0, "the wheel up should scroll back")
      local lastType = ag.types[#ag.types]
      local id = lastType.items[1].itemID
      bc.collapsed["ah:" .. lastType.key] = true
      bp:Open(id); bc:Render()
      local seen
      for _, r in ipairs(c1.rows) do if r:IsShown() and r.e and r.e.it and r.e.it.itemID == id then seen = r end end
      check(seen and c1.offset > 0 and bc.collapsed["ah:" .. lastType.key] == nil, "Focus should open the item's type group and scroll it into view")
      win:SetSize(w0, h0); tickSeconds(0.4)
      do -- FAL-385: Stash (what is held in the bags, bank and mail), reached through the view switch, the character
        -- dropdown and the window switch
        local idb, M = A.DB.Get(), A.Market
        local savedInv, savedHeld = idb.inv, M.HeldPrices
        local me, alt = A.Util.Char(), "Goldbank-" .. (A.Util.Char():match("%-(.+)$") or "Realm")
        local both = { me, alt }
        local MY, ALT = A.Inventory.ShortName(me, both), A.Inventory.ShortName(alt, both)
        idb.inv = {
          [me] = { bags = { [2589] = 40, [2592] = 10 }, bank = { [2589] = 20 }, mail = {}, t = { bags = time() - 60, bank = time() - 7200, mail = time() - 86400 } },
          [alt] = { bags = { [2589] = 10 }, t = { bags = time() - 300 } },
        }
        local nowP = { [2589] = 1000, [2592] = 500 }
        local thenP = { [1] = { [2589] = 1100, [2592] = 450 }, [3] = { [2589] = 1000 }, [7] = { [2589] = 1250, [2592] = 400 } }
        M.HeldPrices = function() return function(k) return nowP[tonumber(k)] end, function(k, d) return thenP[d][tonumber(k)] end end
        A.Inventory.rev = A.Inventory.rev + 1; A.Data.Changed(); tickSeconds(0.5)
        local function plain(t) return ((t or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "")) end
        local function rowOf(col, id)
          for _, r in ipairs(col.rows) do if r:IsShown() and r.e and r.e.it and r.e.it.itemID == id then return r end end
        end
        check(bc:View() == "sell" and bc.viewButtons.sell.selected and bc.de:IsShown() and not bc.dropdown.frame:IsShown(), "Sell action should be the default view")
        check(bc.windowButtons[7].selected and bc:Window() == 7, "7d should be the default window")
        click(bc.viewButtons.stash, "Bags Stash switch"); tickSeconds(0.3)
        checkNoErrors("stash view")
        check(bc:View() == "stash" and A.UI.Settings().bagsView == "stash", "the Stash switch should show and save the view")
        for i, want in ipairs({ "Bags", "Bank", "Mail" }) do
          check(cols[i].frame:IsShown() and plain(cols[i].head.name:GetText()):find(want, 1, true), "Stash column " .. i .. " header lacks " .. want)
        end
        check(not bc.de:IsShown() and bc.dropdown.frame:IsShown(), "Stash hides Disenchant and shows the character dropdown")
        A.UI.Settings().bagsChar = alt -- a stale saved pick of another character is ignored
        check(bc:Char() == me, "a fresh Stash view opens on the character you play: " .. tostring(bc:Char()))
        A.UI.Settings().bagsChar = nil
        A.DB.Get().settings.ignoredChars = { [me] = true } -- the character you play is ignored: All characters
        bc:Render(); tickSeconds(0.3)
        check(bc:Char() == nil and bc.dropdown.frame:GetText() == "All characters",
          "an ignored playing character should open on All characters: " .. tostring(bc.dropdown.frame:GetText()))
        A.DB.Get().settings.ignoredChars = nil
        bc:Render(); tickSeconds(0.3)
        do -- All characters, picked once, lasts through leaving the page and coming back
          local m = openMenu(bc.dropdown.frame, "Stash character dropdown")
          PG.clickFrame(menuEntry(m, "All characters")); if PG.menu then PG.menu:Hide() end
          tickSeconds(0.3)
          check(bc:Char() == nil, "picking All characters should show all")
          view:SetPage("ledger"); tickSeconds(0.3)
          view:SetPage("bags"); tickSeconds(0.3)
          check(bc:Char() == nil, "All characters should stay for the session after leaving the page")
        end
        local linen, wool = rowOf(cols[1], 2589), rowOf(cols[1], 2592)
        check(linen and wool, "Stash lists the bag items")
        check(cols[1].rows[1].e.sub and cols[3].rows[1] and cols[3].rows[1].e.note, "type sub-headers show in Stash, even for one type")
        check(linen and plain(linen.tag:GetText()):find("x50", 1, true) and plain(linen.tag:GetText()):find("2 characters", 1, true), "a row held by two characters says so: " .. tostring(linen and linen.tag:GetText()))
        check(wool and plain(wool.tag:GetText()):find(MY, 1, true), "a row held by one character names it: " .. tostring(wool and wool.tag:GetText()))
        check(linen and plain(linen.pct:GetText()) == "-20.0%", "7d change of the linen row: " .. tostring(linen and linen.pct:GetText()))
        check(wool and plain(wool.pct:GetText()) == "+25.0%", "7d change of the wool row: " .. tostring(wool and wool.pct:GetText()))
        check(cols[1].rows[1].pct:GetText() ~= "", "a type sub-header shows its change")
        check(plain(cols[1].head.amount:GetText()):find("%%"), "the column header shows its change")
        local tot = plain(bc.total:GetText())
        check(tot:find("^Stash%s*%d") and not tot:find("cut", 1, true) and tot:find("%-%d") and tot:find("7d", 1, true), "the Stash headline: the value and the change, no after-the-cut note (every amount is after it): " .. tot)
        check(cols[2].rows[1].e.note and plain(cols[2].rows[1].e.note):find("Not read yet: " .. ALT, 1, true), "All characters says which banks were not read")
        check(plain(bc.note:GetText()):find("2 characters", 1, true), "the Stash footer counts the characters: " .. plain(bc.note:GetText()))
        linen:GetScript("OnEnter")(linen)
        local tip = tipText()
        check(tip:find("Price now", 1, true) and tip:find("24h ago", 1, true) and tip:find("72h ago", 1, true) and tip:find("7d ago", 1, true)
          and tip:find(MY, 1, true) and tip:find(ALT, 1, true), "the Stash row tooltip: " .. tip)
        GameTooltip:Hide()
        -- one character
        local es = openMenu(bc.dropdown.frame, "Stash character dropdown")
        check(menuEntry(es, "All characters") and menuEntry(es, MY) and menuEntry(es, ALT), "the dropdown lists All characters and each character")
        PG.clickFrame(menuEntry(es, ALT)); if PG.menu then PG.menu:Hide() end
        tickSeconds(0.3)
        check(bc:Char() == alt and A.UI.Settings().bagsChar == nil, "picking a character should show it and not save it")
        check(cols[2].empty:IsShown() and cols[2].empty:GetText() == "Open " .. ALT .. "'s bank once", "an unread bank says so: " .. tostring(cols[2].empty:GetText()))
        check(cols[3].empty:GetText() == "Open " .. ALT .. "'s mailbox once", "an unread mailbox says so: " .. tostring(cols[3].empty:GetText()))
        linen = rowOf(cols[1], 2589)
        check(linen and plain(linen.tag:GetText()) == "x10", "one character picked: no holder tag, " .. tostring(linen and linen.tag:GetText()))
        check(rowOf(cols[1], 2592) == nil, "one character picked: only theirs")
        check(plain(bc.note:GetText()):find("Bags read 5m ago", 1, true) and plain(bc.note:GetText()):find("Bank never read", 1, true), "the footer says when each place was read: " .. plain(bc.note:GetText()))
        click(bc.windowButtons[1], "Bags 24h switch"); tickSeconds(0.3)
        check(bc:Window() == 1 and A.UI.Settings().bagsWindow == 1, "the 24h switch should show and save the window")
        linen = rowOf(cols[1], 2589)
        check(linen and plain(linen.pct:GetText()) == "-9.1%", "24h change of the linen row: " .. tostring(linen and linen.pct:GetText()))
        check(plain(bc.total:GetText()):find("24h", 1, true), "the headline names the window: " .. plain(bc.total:GetText()))
        -- the % chip (FAL-409): hides the change on rows, sub-headers, column headers and the headline, keeps the gold
        -- change, gives the names the room, and is saved
        local function pctShown()
          local n = 0
          for _, col in ipairs(cols) do
            for _, r in ipairs(col.rows) do if r:IsShown() and (r.pct:GetText() or "") ~= "" then n = n + 1 end end
          end
          return n
        end
        check(bc.pctButton:IsShown() and bc.pctButton.selected and bc:Pct(), "the % chip should be on by default")
        bc.pctButton:GetScript("OnEnter")(bc.pctButton)
        check(tipText():find("Change in percent", 1, true), "the % chip has a tooltip: " .. tipText())
        GameTooltip:Hide()
        local nameW = linen and linen.name:GetWidth() or 0
        click(bc.pctButton, "Bags % chip off"); tickSeconds(0.3)
        checkNoErrors("bags % chip off")
        check(A.UI.Settings().bagsNoPct == true and not bc:Pct() and not bc.pctButton.selected, "the % chip should save the hidden state")
        linen = rowOf(cols[1], 2589)
        check(linen and linen.pct:GetText() == "" and linen.pct:GetWidth() == 0, "the linen row hides its %: " .. tostring(linen and linen.pct:GetText()))
        check(linen and linen.name:GetWidth() > nameW, "the linen name takes the freed width: " .. nameW .. " -> " .. tostring(linen and linen.name:GetWidth()))
        check(pctShown() == 0, "no row or sub-header shows a % with the chip off")
        for i = 1, 3 do check(not plain(cols[i].head.amount:GetText()):find("%%"), "Stash column header " .. i .. " hides its %: " .. plain(cols[i].head.amount:GetText())) end
        tot = plain(bc.total:GetText())
        check(not tot:find("%%") and tot:find("%-%d") and tot:find("24h", 1, true), "the headline keeps the gold change without the %: " .. tot)
        A.DB.MigrateSettings(A.UI.Settings())
        check(A.UI.Settings().bagsNoPct == true, "the hidden % survives the settings pass of a /reload")
        linen:GetScript("OnEnter")(linen)
        local tipOff = tipText()
        GameTooltip:Hide()
        check(tipOff:find("24h ago", 1, true) and tipOff:find("%-%d") and not tipOff:find("%%"), "the Stash row tooltip keeps the gold change without the %: " .. tipOff)
        -- the window switch works in Sell action too
        click(bc.viewButtons.sell, "Bags Sell action switch"); tickSeconds(0.3)
        check(bc:View() == "sell" and A.UI.Settings().bagsView == nil and bc.de:IsShown() and plain(cols[1].head.name:GetText()):find("Post on the AH", 1, true), "the Sell action switch brings the ways back")
        check(plain(bc.total:GetText()):find("24h", 1, true), "Sell action's headline shows the window too: " .. plain(bc.total:GetText()))
        check(not bc:Pct() and pctShown() == 0 and not plain(bc.total:GetText()):find("%%"), "Sell action keeps the % hidden: " .. plain(bc.total:GetText()))
        for i = 1, 3 do check(not plain(cols[i].head.amount:GetText()):find("%d%.%d%%"), "Sell action column header " .. i .. " hides its change: " .. plain(cols[i].head.amount:GetText())) end
        click(bc.pctButton, "Bags % chip on"); tickSeconds(0.3)
        check(bc:Pct() and A.UI.Settings().bagsNoPct == nil and bc.pctButton.selected, "the % chip turns the % back on and clears the setting")
        check(pctShown() > 0, "Sell action rows show the % again")
        click(bc.viewButtons.stash, "Bags Stash switch, % back"); tickSeconds(0.3)
        linen = rowOf(cols[1], 2589)
        check(linen and plain(linen.pct:GetText()) == "-9.1%" and plain(cols[1].head.amount:GetText()):find("%%") and plain(bc.total:GetText()):find("%%"),
          "Stash shows the % again: " .. tostring(linen and linen.pct:GetText()) .. " | " .. plain(bc.total:GetText()))
        -- the person chip (FAL-438): hides the holder part of the tags, keeps the count, gives the names the room, is
        -- saved, and the hover still lists the holders
        check(bc.namesButton:IsShown() and bc.namesButton.selected and bc:Names() and bc.namesButton.icon:IsShown(), "the person chip should be on by default in Stash")
        bc.namesButton:GetScript("OnEnter")(bc.namesButton)
        check(tipText():find("Character names", 1, true) and tipText():find("who holds each item", 1, true), "the person chip has a tooltip: " .. tipText())
        GameTooltip:Hide()
        bc:SetChar(""); tickSeconds(0.3)
        linen, wool = rowOf(cols[1], 2589), rowOf(cols[1], 2592)
        check(linen and wool and plain(linen.tag:GetText()):find(" · ", 1, true) and plain(wool.tag:GetText()):find(" · ", 1, true), "the rows name the holders before the chip: " .. tostring(linen and linen.tag:GetText()))
        local nameW2 = wool.name:GetWidth() or 0
        click(bc.namesButton, "Bags person chip off"); tickSeconds(0.3)
        checkNoErrors("bags person chip off")
        check(A.UI.Settings().bagsNoNames == true and not bc:Names() and not bc.namesButton.selected, "the person chip should save the hidden state")
        linen, wool = rowOf(cols[1], 2589), rowOf(cols[1], 2592)
        check(linen and wool and not plain(linen.tag:GetText()):find(" · ", 1, true) and not plain(wool.tag:GetText()):find(" · ", 1, true)
          and not plain(linen.tag:GetText()):find("characters", 1, true) and not plain(wool.tag:GetText()):find(MY, 1, true),
          "the rows lose the holder: " .. tostring(linen and linen.tag:GetText()) .. " | " .. tostring(wool and wool.tag:GetText()))
        check(plain(linen.tag:GetText()):find("x50", 1, true) and plain(wool.tag:GetText()):find("x", 1, true), "the count stays: " .. tostring(linen.tag:GetText()))
        do -- FAL-532: the Not read yet note counts the characters instead of naming them
          local note = cols[2].rows[1] and cols[2].rows[1].e.note and plain(cols[2].rows[1].e.note) or ""
          check(note == "Not read yet: 1 character" and not visibleTexts():find("Not read yet: " .. ALT, 1, true),
            "with the names hidden, Not read yet counts the characters: " .. note)
        end
        check(wool.name:GetWidth() > nameW2, "the name takes the freed width: " .. nameW2 .. " -> " .. tostring(wool.name:GetWidth()))
        A.DB.MigrateSettings(A.UI.Settings())
        check(A.UI.Settings().bagsNoNames == true, "the hidden names survive the settings pass of a /reload")
        wool:GetScript("OnEnter")(wool)
        check(tipText():find(MY, 1, true), "the hover still names the holder: " .. tipText())
        GameTooltip:Hide()
        linen:GetScript("OnEnter")(linen)
        check(tipText():find(MY, 1, true) and tipText():find(ALT, 1, true), "the hover still lists both holders: " .. tipText())
        GameTooltip:Hide()
        bc:SetChar(alt); tickSeconds(0.3)
        linen = rowOf(cols[1], 2589)
        linen:GetScript("OnEnter")(linen)
        check(not tipText():find(ALT, 1, true), "a picked character is not named again in the hover: " .. tipText())
        GameTooltip:Hide()
        bc:SetChar(""); tickSeconds(0.3)
        click(bc.viewButtons.sell, "Bags Sell action switch, person chip"); tickSeconds(0.3)
        check(not bc.namesButton:IsShown(), "the person chip belongs to Stash only")
        click(bc.viewButtons.stash, "Bags Stash switch, person chip back"); tickSeconds(0.3)
        click(bc.namesButton, "Bags person chip on"); tickSeconds(0.3)
        linen = rowOf(cols[1], 2589)
        check(bc:Names() and A.UI.Settings().bagsNoNames == nil and bc.namesButton.selected and plain(linen.tag:GetText()):find(" · 2 characters", 1, true),
          "the person chip brings the names back and clears the setting: " .. tostring(linen.tag:GetText()))
        local unreadNote = cols[2].rows[1] and cols[2].rows[1].e.note and plain(cols[2].rows[1].e.note) or ""
        check(unreadNote:find("Not read yet: " .. ALT, 1, true) and visibleTexts():find("Not read yet: " .. ALT, 1, true),
          "with the names back, Not read yet names the character again: " .. unreadNote)
        click(bc.viewButtons.sell, "Bags Sell action switch again"); tickSeconds(0.3)
        checkNoErrors("stash view switch")
        click(bc.windowButtons[7], "Bags 7d switch"); tickSeconds(0.2)
        check(A.UI.Settings().bagsWindow == nil, "7d is the default and is not saved")
        bc:SetChar(nil)
        idb.inv, M.HeldPrices = savedInv, savedHeld
        A.Inventory.rev = A.Inventory.rev + 1; A.Data.Changed(); tickSeconds(0.5)
      end
      view:SetPage(prevPage ~= "bags" and prevPage or "ledger"); tickSeconds(0.5)
      if not wasShown then win:Hide() end
      R = A.SellAdvisor.state.result
    end
    for _ = 1, 20 do PG.fireEvent("BAG_UPDATE", 0) end
    tickSeconds(0.5)
    check(A.SellAdvisor.state.result == R, "bag list rebuilt before the bag burst settled")
    tickSeconds(3)
    check(A.SellAdvisor.state.result ~= R, "bag change did not rebuild the list")
    checkNoErrors("ah panel bags rebuild")
    click(panel.tabs[2], "AH panel Recent tab")
    check(panel.list:IsShown() and not panel.bags.frame:IsShown(), "Recent tab not restored")
    do -- the Bags module off: the panel's Bags tab goes with it and no bag pass runs anywhere
      click(panel.tabs[1], "AH panel Bags tab (module)"); tickSeconds(0.5)
      check(panel.bags.frame:IsShown(), "the Bags tab should open with the module on")
      local scans, realScan = 0, A.SellAdvisor.Scan
      A.SellAdvisor.Scan = function(...) scans = scans + 1; return realScan(...) end
      A.Modules.Set("bags", false); tickSeconds(0.5)
      check(not panel.tabs[1]:IsShown() and panel.list:IsShown() and not panel.bags.frame:IsShown(), "Bags off: the tab goes and the panel falls back to Recent")
      scans = 0
      A.Data.Changed(); AuctionHouseFrame:Hide(); tickSeconds(0.3); AuctionHouseFrame:Show(); tickSeconds(0.5)
      view:SetPage("goldmaking"); tickSeconds(0.5); view:SetPage("ledger"); tickSeconds(0.3)
      check(scans == 0, "Bags off: SellAdvisor.Scan was called " .. scans .. " times")
      checkNoErrors("ah panel bags off")
      A.Modules.Set("bags", true); tickSeconds(0.5)
      check(panel.tabs[1]:IsShown(), "Bags on again: the tab returns")
      A.SellAdvisor.Scan = realScan
    end
  end
  C_Container, Auctionator.API.v1.GetVendorPriceByItemID = oldC, oldV
  C_Item.GetItemInfo = realInfo
  A.DB.Get().canDE, A.SellAdvisor.KnowsDisenchant = oldCanDE, oldKnows
end

-- FAL-350: random-suffix gear on the AH panel's Bags tab is priced per suffix. The Bear version has an Auctionator price
-- of its own (50000) and sells on the AH; the plain copy is priced from the item id's (520, any suffix's cheapest
-- listing), under its vendor price.
do
  -- no character disenchants: the plain copy's best way is the vendor
  local oldCanDE, oldKnows = A.DB.Get().canDE, A.SellAdvisor.KnowsDisenchant
  A.DB.Get().canDE, A.SellAdvisor.KnowsDisenchant = nil, function() return false end
  local panel = A.UI.AHPanelFrame()
  local ID, GR = 7455, "gr:7455:7"
  local BEAR = "|cff1eff00|Hitem:7455::::::::::::1:12722|h[Knight's Legguards of the Bear]|h|r"
  local PLAIN = "|cff1eff00|Hitem:7455::::::::|h[Knight's Legguards]|h|r"
  local adb, v1, U = Auctionator.Database, Auctionator.API.v1, Auctionator.Utilities
  local saved = { C_Container, C_Item.GetItemInfo, U.DBKeyFromLink, adb.GetPrice, adb.GetPriceHistory, v1.GetAuctionPriceByItemID,
    adb.db[GR], adb.db[tostring(ID)] }
  local own = { [GR] = 50000, [tostring(ID)] = 520 }
  local today = math.floor((time() - Auctionator.Constants.SCAN_DAY_0) / 86400)
  for k, p in pairs(own) do adb.db[k] = { m = p, h = {}, l = {} } end
  function adb:GetPrice(k) if own[k] then return own[k] end return saved[4](self, k) end
  function adb:GetPriceHistory(k)
    if not own[k] then return saved[5](self, k) end
    local out = {}
    for d = today, today - 4, -1 do out[#out + 1] = { rawDay = d, minSeen = own[k], maxSeen = own[k], available = 3 } end
    return out
  end
  v1.GetAuctionPriceByItemID = function(c, id) if own[tostring(id)] then return own[tostring(id)] end return saved[6](c, id) end
  U.DBKeyFromLink = function(link, cb) cb(link:find("of the Bear", 1, true) and { GR, tostring(ID) } or { tostring(ID) }) end
  C_Item.GetItemInfo = function(item, ...)
    local isOurs = item == ID or (type(item) == "string" and item:find("item:" .. ID .. ":", 1, true))
    if not isOurs then return saved[2](item, ...) end
    local name = type(item) == "string" and item:match("%[(.-)%]") or "Knight's Legguards"
    return name, type(item) == "string" and item or PLAIN, 2, 30, 25, "Armor", "Mail", 1, "INVTYPE_LEGS", 134583, 500, 4, 3
  end
  local slots = { { itemID = ID, stackCount = 1, hyperlink = BEAR }, { itemID = ID, stackCount = 1, hyperlink = PLAIN } }
  C_Container = { GetContainerNumSlots = function(b) return b == 0 and #slots or 0 end,
    GetContainerItemInfo = function(b, s) return b == 0 and slots[s] or nil end }
  A.History.Bump(); A.ItemStats.Invalidate()
  check(panel and panel:IsShown(), "AH panel not shown for the suffix gear check")
  if panel and panel:IsShown() then
    click(panel.tabs[1], "AH panel Bags tab (suffix gear)")
    tickSeconds(1)
    checkNoErrors("ah panel bags suffix gear")
    local R = A.SellAdvisor.state.result
    local ways = {}
    for _, g in ipairs(R and R.groups or {}) do
      for _, it in ipairs(g.items) do if it.itemID == ID then ways[#ways + 1] = g.action .. ":" .. tostring(it.link == BEAR) end end
    end
    table.sort(ways)
    check(table.concat(ways, ",") == "ah:true,vendor:false", "suffix gear rows: want the Bear copy on the AH and the plain one at the vendor, got " .. table.concat(ways, ","))
    panel.bags:Render()
    local shown = false
    for _, r in ipairs(panel.bags.rows) do
      if r:IsShown() and r.e and r.e.it and r.e.it.link == BEAR and (r.amount:GetText() or ""):find(A.Util.CoinsShort(r.e.it.total), 1, true) then shown = true end
    end
    check(shown, "the Bear row is not on the Bags tab with its own total")
    click(panel.tabs[2], "AH panel Recent tab (suffix gear)")
  end
  C_Container, C_Item.GetItemInfo, U.DBKeyFromLink, adb.GetPrice, adb.GetPriceHistory, v1.GetAuctionPriceByItemID = saved[1], saved[2], saved[3], saved[4], saved[5], saved[6]
  adb.db[GR], adb.db[tostring(ID)] = saved[7], saved[8]
  A.History.Bump(); A.ItemStats.Invalidate()
  A.DB.Get().canDE, A.SellAdvisor.KnowsDisenchant = oldCanDE, oldKnows
end
PG.setMode("standalone")
check(win:IsShown() and not AuctionHouseFrame:IsShown() and not A.UI.AHPanelFrame():IsShown(), "switching back to standalone failed")
checkNoErrors("end")

-- FAL-358: held random-suffix gear is valued per suffix. A bag holding a Bear copy (its own price 50000) and a plain
-- copy (the item id's 520) shows on Stats > Capital at the Bear's value plus the item id's, not twice the item id's.
do
  local ID, GR = 7455, "gr:7455:7"
  local BEAR = "|cff1eff00|Hitem:7455::::::::::::1:12722|h[Knight's Legguards of the Bear]|h|r"
  local PLAIN = "|cff1eff00|Hitem:7455::::::::|h[Knight's Legguards]|h|r"
  local adb, v1, U = Auctionator.Database, Auctionator.API.v1, Auctionator.Utilities
  local saved = { C_Container, C_Item.GetItemInfo, U.DBKeyFromLink, adb.GetPrice, adb.GetPriceHistory, v1.GetAuctionPriceByItemID,
    adb.db[GR], adb.db[tostring(ID)] }
  local own = { [GR] = 50000, [tostring(ID)] = 520 }
  local today = math.floor((time() - Auctionator.Constants.SCAN_DAY_0) / 86400)
  for k, p in pairs(own) do adb.db[k] = { m = p, h = {}, l = {} } end
  function adb:GetPrice(k) if own[k] then return own[k] end return saved[4](self, k) end
  function adb:GetPriceHistory(k)
    if not own[k] then return saved[5](self, k) end
    local out = {}
    for d = today, today - 4, -1 do out[#out + 1] = { rawDay = d, minSeen = own[k], maxSeen = own[k], available = 3 } end
    return out
  end
  v1.GetAuctionPriceByItemID = function(c, id) if own[tostring(id)] then return own[tostring(id)] end return saved[6](c, id) end
  U.DBKeyFromLink = function(link, cb) cb(link:find("of the Bear", 1, true) and { GR, tostring(ID) } or { tostring(ID) }) end
  C_Item.GetItemInfo = function(item, ...)
    local isOurs = item == ID or (type(item) == "string" and item:find("item:" .. ID .. ":", 1, true))
    if not isOurs then return saved[2](item, ...) end
    local name = type(item) == "string" and item:match("%[(.-)%]") or "Knight's Legguards"
    return name, type(item) == "string" and item or PLAIN, 2, 30, 25, "Armor", "Mail", 1, "INVTYPE_LEGS", 134583, 500, 4, 3
  end
  local slots = { { itemID = ID, stackCount = 1, hyperlink = BEAR }, { itemID = ID, stackCount = 1, hyperlink = PLAIN } }
  C_Container = { GetContainerNumSlots = function(b) return b == 0 and #slots or 0 end,
    GetContainerItemInfo = function(b, s) return b == 0 and slots[s] or nil end }
  A.History.Bump(); A.ItemStats.Invalidate()
  PG.fireEvent("BAG_UPDATE_DELAYED"); tickSeconds(1); checkNoErrors("suffix stock bag scan")
  local pro = A.Mode.Pro()
  if not pro then click(view.gob, "suffix stock: enter trading workspace"); tickSeconds(0.3) end
  if visible(view.tradeTabs.stats) then click(view.tradeTabs.stats, "suffix stock: Stats tab")
  else click(menuEntry(openMenu(view.tradeFlow.more, "suffix stock: More"), A.L["Stats"]), "suffix stock: More > Stats") end
  tickSeconds(0.3)
  local sp = view.pages.stats
  click(sp.rows.capital, "suffix stock: Stats > Capital"); tickSeconds(0.3); checkNoErrors("suffix stock capital")
  local cs = sp.sections.capital
  local net = function(k) return A.Market.HeldValue(k, time()) or 0 end
  local want = net(GR) + net(tostring(ID))
  check(want > 2 * net(tostring(ID)), "suffix stock: the Bear's value should be above the item id's")
  local r = cs.itemList:ScrollTo(function(d) return d.itemID == ID end); tickSeconds(0.1)
  check(r and r.held == 2 and r.value == want, string.format("suffix stock: Capital row wants 2 held worth %s, got %s held worth %s",
    tostring(want), tostring(r and r.held), tostring(r and r.value)))
  local row = rowWhere(function(d) return d.itemID == ID end)
  check(row, "suffix stock: no Capital row frame for the Bear's item")
  local shown = false
  if row then
    for i, col in ipairs(cs.itemList.columns) do
      if col.key == "value" and row.cells[i] and (row.cells[i].fs:GetText() or ""):find(A.Util.CoinsUnit(want), 1, true) then shown = true end
    end
  end
  check(shown, "suffix stock: the Capital row does not show the per-suffix value " .. A.Util.CoinsUnit(want))
  C_Container, C_Item.GetItemInfo, U.DBKeyFromLink, adb.GetPrice, adb.GetPriceHistory, v1.GetAuctionPriceByItemID = saved[1], saved[2], saved[3], saved[4], saved[5], saved[6]
  adb.db[GR], adb.db[tostring(ID)] = saved[7], saved[8]
  A.History.Bump(); A.ItemStats.Invalidate()
  PG.fireEvent("BAG_UPDATE_DELAYED"); tickSeconds(1); checkNoErrors("suffix stock bag rescan")
  if not pro then click(view.gob, "suffix stock: return to Ledger"); tickSeconds(0.3) end
end

-- skins: switch the theme and render a full ledger view plus window chrome for each
A.Mode.Set(false)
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
    for _, p in ipairs({ "ledger", "activity", "market", "goldmaking", "stats" }) do
      v:SetPage(p); tickSeconds(0.3)
      check(#PG.drawList() > 100, name .. ": " .. p .. " drew too little")
      checkNoErrors("skin " .. name .. " " .. p)
    end
    local th = A.UI.Themes[name]
    check((th.chrome.plaque and true or false) == (w.plaque ~= nil), name .. ": title plaque presence is wrong")
    check((th.chrome.flat and true or false) == (w.flatChrome ~= nil), name .. ": flat chrome presence is wrong")
    host:Hide(); w:Hide()
  end
  S.Apply("stone")
end

-- skin hot-reload: switch the built window through every skin, several times
do
  local S = A.UI.Skin
  local st = A.DB.Get().settings
  local function counts()
    local regions = 0
    for _, f in ipairs(PG.frames) do regions = regions + #f._regions end
    return #PG.frames, regions
  end
  local function walk(view, name)
    for _, p in ipairs(A.UI.PAGES) do
      view:SetPage(p.key); tickSeconds(0.2)
      checkNoErrors("reskin " .. name .. " " .. p.key)
    end
    view:SetPage("settings"); tickSeconds(0.2)
    checkNoErrors("reskin " .. name .. " settings")
    view:SetPage("ledger")
  end
  local function cycle()
    for _, name in ipairs(A.DB.SKIN_KEYS) do
      st.skin = name
      S.SetTheme(name)
      tickSeconds(0.3)
      check(S.theme.name == name, "SetTheme(" .. name .. ") did not switch the theme")
      local th = A.UI.Themes[name]
      check(S.C.gold[1] == th.c.gold[1], name .. ": tokens not swapped in place")
      check(win.plaque and win.plaque:IsShown() == (th.chrome.plaque and true or false), name .. ": plaque visibility on the live window")
      if win.plaque and th.chrome.plaque then
        local r, g, b = win.plaque.text:GetTextColor()
        check(math.abs(r - th.plaque.text[1]) < 0.01 and math.abs(g - th.plaque.text[2]) < 0.01 and math.abs(b - th.plaque.text[3]) < 0.01,
          name .. ": plaque text colour not applied")
      end
      local hl = win.view.pages.ledger.sourceRows[1]:GetHighlightTexture()
      check(hl._color and math.abs(hl._color[1] - S.C.hi[1]) < 0.01 and math.abs(hl._color[3] - S.C.hi[3]) < 0.01,
        name .. ": ledger source row highlight not on the theme")
      local nav = win.view.tabs.ledger
      local NAV = { stone = "raised", blizzard = "underline", classicdark = "fill", terminal = "underline", ellesmere = "underline" }
      check(th.nav == NAV[name], name .. ": nav style is " .. tostring(th.nav) .. ", expected " .. tostring(NAV[name]))
      check(nav.bg:IsShown() == (NAV[name] == "raised" or (NAV[name] == "fill" and nav.selected == true)), name .. ": nav tab look not switched")
      local btn = win.view.filters
      check(btn.mode == (th.btn == "native" and "native" or th.btn), name .. ": button mode " .. tostring(btn.mode))
      check((win.flatChrome and win.flatChrome.bar:IsShown() or false) == (th.chrome.flat and true or false),
        name .. ": flat window chrome not switched")
      local feed = win.view.pages.activity.feed
      check(feed.rowH == S.RowH(28) and feed.headerH == S.Metric("headerH"), name .. ": list heights did not follow the skin")
      if th.layout and th.layout.rowH then
        check(feed.rowH < 28, name .. ": compact rows expected, got " .. tostring(feed.rowH))
        S.ApplyTextSize(4) -- bigger text grows compact rows instead of clipping them
        local _, size = S.Fonts.base:GetFont()
        check(feed.rowH >= math.ceil(size) + 6, name .. ": rows clip at a bigger text size")
        S.ApplyTextSize(0)
        check(feed.rowH == S.RowH(28), name .. ": rows did not shrink back after the text size reset")
      end
      walk(win.view, name)
    end
  end
  -- the first two passes build whatever is lazy: a chart's settled redraw (Chart.lua RequestRedraw) can land a pass
  -- late and fill its pooled labels to their high-water mark (a hidden skin-test view's chart did, +13 once, then flat)
  cycle(); cycle()
  local f0, r0 = counts()
  for _ = 1, 4 do cycle() end
  local f1, r1 = counts()
  check(f1 == f0, string.format("re-skinning created frames: %d -> %d", f0, f1))
  check(r1 == r0, string.format("re-skinning created textures/font strings: %d -> %d", r0, r1))
  st.skin = "stone"; S.SetTheme("stone")
  checkNoErrors("reskin end")
end

-- removed skins fall back to stone; optional tokens fall back too
do
  local S = A.UI.Skin
  S.Apply("tritone")
  check(S.theme.name == "stone", "removed tritone skin should fall back to stone")
  local p1 = S.Panel(UIParent, { role = "side" })
  local p2 = S.Panel(UIParent)
  check(p1.bg and p2.bg, "side/main panels not built")
  S.Apply("stone")
  check(S.C.side[1] == S.C.panel[1] and S.C.accent[1] == S.C.blue[1], "stone: optional tokens should fall back")
end

-- EllesmereUI (AHL-233): before it hands over its facade the Look section has no Font row and no EllesmereUI skin, and a
-- saved EllesmereUI skin draws as Stone; then the addon fonts take its UI font at the same size, the row and the skin
-- appear, the saved skin applies, and the skin follows its looks live. Bad facade answers and an unloadable font file
-- fall back to the defaults.
do
  local S, E, st = A.UI.Skin, A.Ellesmere, A.DB.Get().settings
  local sp = view.pages.settings
  local STOCK, EUI_FONT = "Fonts\\FRIZQT__.TTF", "Interface\\AddOns\\EllesmereUI\\media\\fonts\\Expressway.ttf"
  PG.fontFiles[EUI_FONT] = true
  local function font() return S.Fonts.base:GetFont() end
  local _, size0 = font()
  local function fontHit()
    for _, rec in ipairs((A.Settings.Search(sp.index, "font"))) do if rec.text == "Font" then return true end end
  end
  win:Show()
  A.UI.OpenSettings("look"); tickSeconds(0.3)
  check(euiSkin.name == A.name and euiSkin.fn ~= nil, "EllesmereUI: the addon did not register its skin at login")
  check(not E.Loaded() and font() == STOCK, "EllesmereUI: the addon fonts left the game font without EllesmereUI")
  local gameBtn = sp.keys.font and sp.keys.font.control
  check(gameBtn and not gameBtn:IsShown(), "EllesmereUI: the Font row shows without EllesmereUI")
  local entries = openMenu(sp.keys.skin.control, "skin menu without EllesmereUI")
  check(menuEntry(entries, "Terminal") and not menuEntry(entries, "EllesmereUI"), "EllesmereUI: its skin is offered without it")
  PG.menu:Hide()
  check(not fontHit(), "EllesmereUI: settings search finds the hidden Font row")
  st.skin = "ellesmere"; A.UI.ApplyAll(); tickSeconds(0.3)
  check(S.theme.name == "stone" and sp.keys.skin.control._fs:GetText() == "Stone",
    "EllesmereUI: a saved EllesmereUI skin should draw and show as Stone without EllesmereUI")

  local accent, looks = { 0.9, 0.3, 0.6 }, {}
  local facade = {
    GetFont = function() return EUI_FONT, "" end,
    GetAccentColor = function() return accent[1], accent[2], accent[3] end,
    GetPanelColor = function() return 0.1, 0.1, 0.12, 0.92 end,
    OnLooksChanged = function(fn) looks[#looks + 1] = fn end,
  }
  local function looksChanged() for _, fn in ipairs(looks) do fn() end; tickSeconds(0.3) end
  euiSkin.fn(facade)
  tickSeconds(0.3); checkNoErrors("EllesmereUI attach")
  local path, size = font()
  check(E.Loaded() and path == EUI_FONT and size == size0, "EllesmereUI: the addon fonts did not take its UI font at the same size")
  check(gameBtn and gameBtn:IsShown(), "EllesmereUI: the Font row did not appear")
  check(st.skin == "ellesmere" and S.theme.name == "ellesmere", "EllesmereUI: the saved EllesmereUI skin did not apply once it attached")
  entries = openMenu(sp.keys.skin.control, "skin menu with EllesmereUI")
  click(menuEntry(entries, "Terminal"), "Terminal skin"); tickSeconds(0.3)
  entries = openMenu(sp.keys.skin.control, "skin menu with EllesmereUI")
  click(menuEntry(entries, "EllesmereUI"), "EllesmereUI skin"); tickSeconds(0.3); checkNoErrors("EllesmereUI skin")
  check(st.skin == "ellesmere" and S.theme.name == "ellesmere", "EllesmereUI: picking its skin did not switch to it")
  check(math.abs(S.C.gold[1] - 0.9) < 0.01 and math.abs(S.C.panel[3] - 0.12) < 0.01, "EllesmereUI: the skin did not take its accent and panel tone")
  accent[1], accent[2], accent[3] = 0.2, 0.5, 0.9
  looksChanged(); checkNoErrors("EllesmereUI looks changed")
  check(math.abs(S.C.gold[3] - 0.9) < 0.01 and math.abs(S.C.accent[1] - 0.2) < 0.01, "EllesmereUI: the skin did not follow a live accent change")
  check(fontHit(), "EllesmereUI: settings search does not find the Font row")

  facade.GetFont = function() return 42 end
  facade.GetAccentColor = function() error("boom") end
  facade.GetPanelColor = function() return "dark" end
  looksChanged(); checkNoErrors("EllesmereUI bad answers")
  check(E.Loaded() and font() == STOCK and math.abs(S.C.gold[2] - 0.824) < 0.01 and math.abs(S.C.panel[1] - 0.08) < 0.01,
    "EllesmereUI: bad facade answers should give the game font and EllesmereUI's default colours")
  facade.GetFont = function() return "Interface\\AddOns\\EllesmereUI\\media\\fonts\\Gone.ttf" end
  S.ApplyTextSize(2); looksChanged()
  path, size = font()
  check(path == STOCK and size == size0 + 2, "EllesmereUI: a font file the game cannot load should fall back to the game font")
  S.ApplyTextSize(0)
  facade.GetFont = function() return EUI_FONT, "" end
  facade.GetAccentColor = function() return accent[1], accent[2], accent[3] end
  facade.GetPanelColor = function() return 0.1, 0.1, 0.12, 0.92 end
  looksChanged()
  check(font() == EUI_FONT, "EllesmereUI: its font did not come back once it answers again")

  click(gameBtn, "Font: Game default"); tickSeconds(0.3)
  path, size = font()
  check(st.font == "game" and path == STOCK and size == size0, "EllesmereUI: Game default did not bring the game font back")
  local euiBtn
  for _, e in ipairs(PG.frameOrder()) do
    local f = e.f
    if f ~= sp.keys.skin.control and f._cname == "Button" and f._fs and f._fs:GetText() == "EllesmereUI" and visible(f) then euiBtn = f end
  end
  click(euiBtn, "Font: EllesmereUI"); tickSeconds(0.3)
  S.ApplyTextSize(2)
  path, size = font()
  check(st.font == nil and path == EUI_FONT and size == size0 + 2, "EllesmereUI: its font with a bigger text size")
  S.ApplyTextSize(0)
  st.skin = "stone"; S.SetTheme("stone"); tickSeconds(0.3)
  checkNoErrors("EllesmereUI end")
end

-- Ledger search opens Market; the layout also fits at text size 15 in an 820x470 window.
do
  local Sk = A.UI.Skin
  local sset = A.DB.Get().settings
  local lp = view.pages.ledger
  local mv = view.pages.market
  win:Show()
  goTo("Ledger", "ledger")
  local function typeInto(box, text)
    click(box.edit, "ledger search box")
    for ch in text:gmatch(".") do PG.char(ch) end
  end
  -- search + Enter: Market with the query and the first match selected
  local realSearch, linenSearches = A.Market.Search, 0
  A.Market.Search = function(q, ...) if q == "Linen" then linenSearches = linenSearches + 1 end; return realSearch(q, ...) end
  typeInto(lp.searchBox, "Linen")
  PG.key("Enter"); tickSeconds(0.4); checkNoErrors("ledger search")
  A.Market.Search = realSearch
  check(linenSearches == 1, "the Ledger search should search the items once, not " .. linenSearches .. " times")
  check(view.page == "market", "search + Enter did not open Market, page=" .. tostring(view.page))
  check(mv.query == "Linen" and mv.searchBox:GetText() == "Linen", "Market did not get the query: " .. tostring(mv.query))
  check(mv.sel == "2589", "the first match (Linen Cloth) was not selected, sel=" .. tostring(mv.sel))
  check(lp.searchBox:GetText() == "", "the Ledger search box should clear after a search")
  -- the [>] button does the same
  goTo("Ledger", "ledger")
  typeInto(lp.searchBox, "Wool")
  click(lp.goButton, "ledger search go"); tickSeconds(0.4); checkNoErrors("ledger search button")
  check(view.page == "market" and mv.query == "Wool" and mv.sel == "2592", "[>] did not open Market on Wool Cloth, sel=" .. tostring(mv.sel))
  -- an empty search just opens Market; a query without a match leaves the selection
  goTo("Ledger", "ledger")
  click(lp.goButton, "ledger search go empty"); tickSeconds(0.3)
  check(view.page == "market" and mv.sel == "2592", "an empty search should open Market and keep the selection")
  goTo("Ledger", "ledger")
  typeInto(lp.searchBox, "zzzzqq")
  PG.key("Enter"); tickSeconds(0.3); checkNoErrors("ledger search no match")
  check(view.page == "market" and mv.sel == "2592", "a search without a match should keep the selection")
  -- FAL-400: the empty result names the search
  check(visibleTexts():find('Filters: "zzzzqq"', 1, true), "a search without a match should name it in a second note")
  mv.searchBox:SetText(""); mv.query = ""
  goTo("Ledger", "ledger")

  -- a saved defaultTab still decides the page a new view opens on
  sset.defaultTab = "activity"
  local v1 = A.UI.CreateLedgerView(UIParent, {})
  check(v1.page == "activity", "defaultTab=activity should open Activity, got " .. tostring(v1.page))
  sset.defaultTab = "ledger"
  local v0 = A.UI.CreateLedgerView(UIParent, {})
  check(v0.page == "ledger", "defaultTab=ledger should open the Ledger page, got " .. tostring(v0.page))
  sset.defaultTab = "bags"
  local vb = A.UI.CreateLedgerView(UIParent, {})
  check(vb.page == "bags", "defaultTab=bags should open the Bags page, got " .. tostring(vb.page))
  v1.frame:Hide(); v0.frame:Hide(); vb.frame:Hide()
  sset.defaultTab = nil
  table.remove(A.UI.views); table.remove(A.UI.views); table.remove(A.UI.views)

  -- the simple block at text 15 (+3) in 820x470, every skin: nothing overlaps or leaves the page
  local function boxName(fr) return fr._cname == "Button" and textOf(fr) or fr._cname or "a box" end
  local function rect(f) local l, b, w, h = f:GetRect(); return l and { l, b, l + w, b + h } end
  local function overlaps(a, b) return a[1] < b[3] - 1 and b[1] < a[3] - 1 and a[2] < b[4] - 1 and b[2] < a[4] - 1 end
  local function inside(a, b, tol) return a[1] >= b[1] - tol and a[3] <= b[3] + tol and a[2] >= b[2] - tol and a[4] <= b[4] + tol end
  local w0, h0 = win:GetSize()
  Sk.ApplyTextSize(3)
  for _, case in ipairs({ { "stone", 820, 470 }, { "blizzard", 820, 470 }, { "terminal", 820, 470 },
    { "stone", 960, 588 }, { "blizzard", 960, 588 }, { "terminal", 960, 588 } }) do
    local skin = case[1]
    Sk.SetTheme(skin); win:SetSize(case[2], case[3]); tickSeconds(0.3)
    checkNoErrors("ledger large text " .. skin)
    local where = skin .. " " .. case[2] .. "x" .. case[3]
    local page = rect(lp.frame)
    local frames = { lp.searchBox, lp.goButton, lp.allActivity }
    local tiles = {}
    for _, e in ipairs(PG.frameOrder()) do
      local fr = e.f
      if fr.value and fr.sub and fr.label and visible(fr) then tiles[#tiles + 1] = fr end
      if fr._cname == "Button" and fr.badge and fr.ago and visible(fr) then frames[#frames + 1] = fr end
    end
    check(#tiles == 3, "ledger " .. where .. ": expected 3 Simple tiles, got " .. #tiles)
    for _, tl in ipairs(tiles) do frames[#frames + 1] = tl end
    local recentPanel = lp.allActivity:GetParent()
    frames[#frames + 1] = recentPanel
    for _, pn in ipairs(lp.panels) do frames[#frames + 1] = pn end
    local shown = {}
    for _, fr in ipairs(frames) do
      if visible(fr) then
        local r = rect(fr)
        check(r and inside(r, page, 1), "ledger " .. where .. ": " .. boxName(fr) .. " leaves the page")
        shown[#shown + 1] = { f = fr, r = r }
      end
    end
    for i = 1, #shown do
      for j = i + 1, #shown do
        local a, b = shown[i], shown[j]
        local function under(x, y) while x do if x == y then return true end; x = x:GetParent() end end
        local nested = under(a.f, b.f) or under(b.f, a.f)
        check(nested or not (a.r and b.r and overlaps(a.r, b.r)), "ledger " .. where .. ": " .. boxName(a.f) .. " overlaps " .. boxName(b.f))
      end
    end
    -- the side panel's rows stay inside it
    local sideR = rect(lp.panels[3])
    local srcFrames = { lp.sourceTotal, lp.sourceFoot }
    for _, r in ipairs(lp.sourceRows) do srcFrames[#srcFrames + 1] = r end
    for _, fr in ipairs(srcFrames) do
      if visible(fr) then check(inside(rect(fr), sideR, 1), "ledger " .. where .. ": a source row leaves the side panel") end
    end
    local rr = rect(recentPanel)
    check(rr and math.abs(rr[2] - page[2]) <= 1, "ledger " .. where .. ": the Recent panel should reach the bottom")
    local nrows = 0
    for _, e in ipairs(PG.frameOrder()) do
      local fr = e.f
      if fr._cname == "Button" and fr.badge and fr.ago and visible(fr) then
        nrows = nrows + 1
        check(inside(rect(fr), rr, 1), "ledger " .. where .. ": a recent row leaves the Recent panel")
      end
    end
    check(nrows >= 3, "ledger " .. where .. ": too few recent rows (" .. nrows .. ")")
    -- tile text: label, value and sub line stack inside the tile without touching
    for i, tl in ipairs(tiles) do
      local tr = rect(tl)
      local lt, lb, vt, vb, st, sb = tl.label:GetTop(), tl.label:GetBottom(), tl.value:GetTop(), tl.value:GetBottom(), tl.sub:GetTop(), tl.sub:GetBottom()
      check(lt and lt <= tr[4] + 1 and sb and sb >= tr[2] - 1, "ledger " .. where .. ": tile " .. i .. " text leaves the tile")
      check(lb and vt and lb >= vt - 1, "ledger " .. where .. ": tile " .. i .. " label runs into the value")
      check(vb and st and vb >= st - 1, "ledger " .. where .. ": tile " .. i .. " value runs into the sub line")
    end
  end
  Sk.ApplyTextSize(0); Sk.SetTheme("stone"); win:SetSize(w0, h0); tickSeconds(0.3)
  goTo("Ledger", "ledger")
end

-- Goblinomics mode (AHL-85): the logo switch and the AH panel switch flip each other, and Settings follows;
-- Ledger mode hides the Sniper tab, the AH Bags tab and the price advice; off on Sniper lands on the Ledger page.
do
  local Sk = A.UI.Skin
  local sset = A.DB.Get().settings
  local function boxName(fr) return fr._cname == "Button" and textOf(fr) or fr._cname or "a box" end
  local function rect(f) local l, b, w, h = f:GetRect(); return l and { l, b, l + w, b + h } end
  local function overlaps(a, b) return a[1] < b[3] - 1 and b[1] < a[3] - 1 and a[2] < b[4] - 1 and b[2] < a[4] - 1 end
  win:Show()
  goTo("Stats", "stats")
  click(view.gob, "enter Goblinomics from Stats"); tickSeconds(0.2)
  check(view.gob:GetChecked() and visible(view.tradeTabs.snipe) and not visible(view.tabs.ledger), "workspace nav was not replaced")
  check(view.page == "stats" and view.trade == "stats", "entering Goblinomics keeps the Stats page")
  do
    local restored = A.UI.CreateLedgerView(UIParent, {})
    check(restored.page == "ledger" and restored.trade == "ledger",
      "rebuilding the window with Goblinomics saved should start on the Ledger page")
    restored.frame:Hide(); table.remove(A.UI.views)
  end
  do -- FAL-290: a saved opens-on page that is no tab in the mode falls back to the Ledger page
    local saved = sset.defaultTab
    sset.defaultTab = "activity"
    local gobView = A.UI.CreateLedgerView(UIParent, {})
    check(gobView.page == "activity", "opens-on Activity is a Goblinomics tab too (FAL-322), got " .. tostring(gobView.page))
    gobView.frame:Hide(); table.remove(A.UI.views)
    sset.defaultTab = "stats"
    gobView = A.UI.CreateLedgerView(UIParent, {})
    check(gobView.page == "stats", "opens-on Stats is a tab in both modes, got " .. tostring(gobView.page))
    gobView.frame:Hide(); table.remove(A.UI.views)
    A.Mode.Set(false)
    sset.defaultTab = "activity"
    local ledView = A.UI.CreateLedgerView(UIParent, {})
    check(ledView.page == "activity", "opens-on Activity is a Ledger tab, got " .. tostring(ledView.page))
    ledView.frame:Hide(); table.remove(A.UI.views)
    sset.defaultTab = "goldmaking"
    ledView = A.UI.CreateLedgerView(UIParent, {})
    check(ledView.page == "ledger", "opens-on Goldmaking is no Ledger tab: Ledger, got " .. tostring(ledView.page))
    ledView.frame:Hide(); table.remove(A.UI.views)
    sset.defaultTab = saved
    A.Mode.Set(true); tickSeconds(0.2)
  end
  goTo("Sniper", "goldmaking")
  click(view.gob, "nav Goblinomics switch"); tickSeconds(0.2); checkNoErrors("mode off")
  check(not A.Mode.Pro() and sset.goblinomics == false, "the nav switch did not turn Goblinomics off")
  check(view.page == "ledger", "turning Goblinomics off on Sniper should land on the Ledger page, got " .. tostring(view.page))
  check(not view.gob:GetChecked() and not visible(view.tradeTabs.snipe), "trading navigation should be hidden")
  check(not visibleButton("Sniper"), "no Sniper button in the nav in Ledger mode")
  view:SetPage("goldmaking")
  check(view.page == "ledger", "the Sniper page must not open in Ledger mode")
  -- the old and the new page names
  A.UI.OpenPage("goldmaking"); check(view.page == "ledger", "goldmaking must not open in Ledger mode")
  A.UI.OpenPage("ledger"); check(view.page == "ledger", "ledger opens the Ledger page")
  -- settings: no mode checkbox (the logo is the switch); the section list and General follow the mode
  click(view.gear, "settings cog"); tickSeconds(0.2)
  local sp = view.pages.settings
  local function inBody(f, body)
    local p = f:GetParent()
    while p and p ~= body do p = p:GetParent() end
    return p == body
  end
  local function listed()
    local names = {}
    for _, d in ipairs(SE.SECTIONS) do if visible(sp.rows[d.key]) then names[#names + 1] = d.key end end
    return table.concat(names, ",")
  end
  local function opensOn()
    for _, e in ipairs(PG.frameOrder()) do if e.f.isOpensOn and visible(e.f) then return e.f end end
  end
  -- gap between the top of a section's body and its first visible control: hidden rows leave none
  local function topGap(sec)
    local _, bb, _, bh = sec.body:GetRect()
    local best
    for _, e in ipairs(PG.frameOrder()) do
      local f = e.f
      if f ~= sec.body and visible(f) and inBody(f, sec.body) then
        local _, b2, w, h = f:GetRect()
        if b2 and w > 1 and h > 1 then
          local d = (bb + bh) - (b2 + h)
          if not best or d < best then best = d end
        end
      end
    end
    return best
  end
  local function onSettings()
    if view.page ~= "settings" then click(view.gear, "settings cog"); tickSeconds(0.2) end
    check(view.page == "settings", "could not show the Settings page")
  end
  local ledgerListed = "general,look,home,modules,keys,tooltips,chat,people,data,integrations,about"
  local proListed = "general,look,home,modules,keys,goblinomics,tooltips,chat,people,data,integrations,about"

  -- Ledger mode: nine sections, no Goblinomics; General has the mode switch and a live Opens on
  check(listed() == ledgerListed, "Ledger mode section list, got " .. listed())
  click(sp.rows.general, "settings General"); tickSeconds(0.2)
  local opens = opensOn()
  check(opens, "Opens on is missing from General in Ledger mode")
  check(opens:GetAlpha() == 1 and opens:IsEnabled(), "Opens on should be live in Ledger mode")
  check(visibleTexts():find("Goblinomics", 1, true), "General lacks the Goblinomics mode switch")
  local ledgerGap = topGap(sp.secs.general)
  check(ledgerGap and ledgerGap < 8, "General's first row should sit at the top")
  do
    local names = {}
    for _, r in ipairs(openMenu(opens, "Opens on")) do names[#names + 1] = r.txt:GetText() end
    click(opens, "close Opens on"); tickSeconds(0.1)
    check(table.concat(names, ",") == "Ledger,Activity,Farming,Market,Helpers,Bags,Stats", "Opens on in Ledger mode lists only the shown pages, got " .. table.concat(names, ","))
  end
  -- a stored Goblinomics section falls back to General in Ledger mode
  sset.settingsSection = "goblinomics"; sp:Refresh(); tickSeconds(0.1)
  check(sp.section == "general" and sset.settingsSection == "general", "a stored Goblinomics section should fall back to General in Ledger mode")

  -- the switch on General turns the mode on and the page stays on Settings
  sset.settingsGoblinTab = nil
  local modeCheck
  for _, e in ipairs(PG.frameOrder()) do
    if e.f.box and e.f.tick and visible(e.f) and e.f.fs and e.f.fs:GetText() == "Goblinomics" then modeCheck = e.f end
  end
  check(modeCheck, "General's Goblinomics mode check box is missing")
  click(modeCheck, "General Goblinomics mode"); tickSeconds(0.3); checkNoErrors("settings mode on")
  check(A.Mode.Pro() and view.page == "settings" and sp.frame:IsShown(), "switching Goblinomics mode on in Settings must leave the page open")
  check(view.gob:GetChecked() and visible(view.tradeTabs.plan), "the logo switch did not follow the General switch")
  check(listed() == proListed, "Goblinomics mode section list, got " .. listed())
  click(sp.rows.general, "settings General (Goblinomics)"); tickSeconds(0.2)
  click(sp.tabBars.general.buttons.general, "General > General tab"); tickSeconds(0.2)
  opens = opensOn()
  check(opens and opens:GetAlpha() < 1, "Opens on should be greyed in Goblinomics mode")
  do
    PG.clickFrame(opens)
    check(not opens:IsEnabled() and not (PG.menu and PG.menu:IsShown()), "Opens on should be disabled and open no menu in Goblinomics mode")
  end
  check(visibleTexts():find("always opens on the Ledger page", 1, true), "General does not say Goblinomics opens on Ledger")
  local proGap = topGap(sp.secs.general)
  check(proGap and proGap < 8, "General's first row should sit at the top in Goblinomics mode")
  click(sp.rows.chat, "settings Chat & alerts"); tickSeconds(0.2)
  do
    local t = visibleTexts()
    for _, w in ipairs({ "Mail warning", "!pc price checks", "Debug messages" }) do
      check(t:find(w, 1, true), "Chat & alerts is missing " .. w)
    end
    check(not t:find("Include transfers", 1, true), "Chat & alerts should not hold General settings")
  end
  -- the sub-tabs: one group of controls each, the choice saved
  click(sp.rows.goblinomics, "settings Goblinomics"); tickSeconds(0.2)
  check(sp.section == "goblinomics" and sset.settingsSection == "goblinomics", "Goblinomics section not selected")
  local tabs = {
    { "Sniper", { "Default buy price", "Sniper budget", "max price age", "low-trust", "Mouse wheel" }, "sniper" },
    { "Deals", { "Min listed per day", "Default target", "Deals searched" }, "picks" },
    { "Crafts", { "Crafts per Auctionator list" }, "crafts" },
    { "Vendor", { "use-then-vendor margin", "List gear to use then vendor" }, "vendor" },
    { "AH panel", { "Post hint" }, "ah" },
  }
  for _, tab in ipairs(tabs) do
    local btn = visibleButton(tab[1])
    check(btn, "sub-tab " .. tab[1] .. " missing")
    if btn then
      click(btn, "sub-tab " .. tab[1]); tickSeconds(0.2); checkNoErrors("sub-tab " .. tab[1])
      check(sset.settingsGoblinTab == tab[3], "sub-tab " .. tab[1] .. " not saved")
      local t = visibleTexts():lower()
      for _, other in ipairs(tabs) do
        for _, w in ipairs(other[2]) do
          check(t:find(w:lower(), 1, true) ~= nil == (other == tab), "control '" .. w .. "' visibility on sub-tab " .. tab[1])
        end
      end
      -- FAL-421: Sniper picks' min profit is the Min profit box on the Sniper tab, no Settings control
      if tab[3] == "picks" then check(not t:find("min profit per unit", 1, true), "Deals settings should not offer a min profit: " .. t) end
      local gap = topGap(sp.secs.goblinomics)
      check(gap and gap < 8, "sub-tab " .. tab[1] .. ": first row should be the tab strip")
    end
  end
  -- the chosen sub-tab survives leaving the section
  click(sp.rows.general, "settings General again"); click(sp.rows.goblinomics, "settings Goblinomics again"); tickSeconds(0.2)
  check(visibleTexts():find("use-then-vendor margin", 1, true) == nil and visibleTexts():find("Post hint", 1, true), "the Goblinomics sub-tab was not kept")
  -- turning the mode off while Goblinomics is selected selects General and unlists the section
  A.Mode.Set(false); tickSeconds(0.2); checkNoErrors("settings mode off")
  onSettings()
  check(sp.section == "general" and sset.settingsSection == "general", "Goblinomics section should give way to General when the mode turns off")
  check(listed() == ledgerListed, "Ledger mode section list after switching off, got " .. listed())
  check(opensOn() and opensOn():GetAlpha() == 1, "Opens on should be live again in Ledger mode")
  -- the AH panel and the logo still flip the mode
  click(view.gob, "nav Goblinomics switch on"); tickSeconds(0.2)
  check(view.gob:GetChecked() and A.Mode.Pro(), "the logo switch did not reactivate Goblinomics")
  onSettings()
  check(listed() == proListed, "the section list did not follow the logo switch, got " .. listed())
  A.Mode.Set(false); tickSeconds(0.1)
  if view.page == "settings" then click(view.gear, "settings cog off"); tickSeconds(0.2) end
  check(view.page ~= "settings", "the cog should leave Settings")

  -- Profiles (AHL-188, in Settings > General since AHL-175): one row per profile; Use switches live to another mode, skin and text size, and back
  do
    local Pf, Sk = A.Profiles, A.UI.Skin
    onSettings()
    click(sp.rows.general, "settings General (Profiles)"); tickSeconds(0.2); checkNoErrors("settings profiles")
    click(sp.tabBars.general.buttons.profiles, "General > Profiles tab"); tickSeconds(0.2)
    check(visibleButton("New blank profile...") and visibleButton("New copy of this profile..."), "Profiles: the New buttons are missing")
    check(not visibleButton("Use") and not visibleButton("Delete"), "Profiles: the active profile should offer neither Use nor Delete")
    local first, theme0, size0 = Pf.Active(), Sk.theme.name, SE.TextSize(A.UI.Settings()).key
    check(Pf.Create("Smoke", "copy"), "Profiles: could not create Smoke")
    local stored = A.DB.Get().profiles.Smoke
    stored.goblinomics, stored.skin, stored.textSize = true, theme0 == "terminal" and "stone" or "terminal", "large"
    A.Data.Changed(); tickSeconds(1)
    check(visibleTexts():find("Smoke", 1, true), "Profiles: the new profile is not listed")
    clickReveal(sp, "Use"); tickSeconds(0.3); checkNoErrors("profile switch")
    check(Pf.Active() == "Smoke", "Profiles: Use did not switch")
    check(A.Mode.Pro() and view.gob:GetChecked(), "Profiles: the switch did not turn Goblinomics on")
    check(Sk.theme.name ~= theme0, "Profiles: the switch did not change the skin")
    check(SE.TextSize(A.UI.Settings()).key == "large", "Profiles: the switch did not change the text size")
    check(view.page == "settings" and sp.section == "general", "Profiles: the switch should stay on Settings")
    check(visibleButton("Use") and visibleButton("Delete"), "Profiles: the other profile should offer Use and Delete")
    Pf.Switch(first); tickSeconds(0.3); checkNoErrors("profile switch back")
    check(not A.Mode.Pro() and Sk.theme.name == theme0 and SE.TextSize(A.UI.Settings()).key == size0, "Profiles: switching back did not restore mode, skin and text size")
    Pf.Delete("Smoke"); A.Data.Changed(); tickSeconds(1)
    check(not visibleButton("Use") and not visibleTexts():find("Smoke", 1, true), "Profiles: the deleted profile is still listed")
    -- fade while moving (FAL-296): a profile switch that turns it on starts the check, and a new percent applies
    do
      local WF, W = A.UI.WindowFade, A.UI.GetWindow()
      local realSpeed = GetUnitSpeed
      GetUnitSpeed = function() return 5 end
      check(Pf.Create("Fade", "copy"), "Fade: could not create the profile")
      local st = A.DB.Get().profiles.Fade
      st.fadeMoving, st.fadeMovingPct = true, 30
      W:Show(); tickSeconds(1)
      check(not WF.Faded() and W:GetAlpha() == 1, "Fade: off in the active profile, the window stays opaque")
      Pf.Switch("Fade"); tickSeconds(1)
      check(WF.Faded() and math.abs(W:GetAlpha() - 0.3) < 1e-6, "Fade: a profile switch that turns it on fades the open window")
      A.DB.Get().settings.fadeMovingPct = 60; A.UI.ApplyAll(); tickSeconds(1)
      check(math.abs(W:GetAlpha() - 0.6) < 1e-6, "Fade: a changed percent applies while faded")
      Pf.Switch(first); tickSeconds(1)
      check(not WF.Faded() and W:GetAlpha() == 1, "Fade: switching back restores the window")
      Pf.Delete("Fade"); GetUnitSpeed = realSpeed
    end
    -- window scale and position belong to the profile: no drift across switches
    do
      local W = A.UI.GetWindow()
      local function pos() local p, _, rp, x, y = W:GetPoint(1); return string.format("%s %s %d %d", p, rp, x, y) end
      A.Settings.SetScale(A.UI.Settings(), 1.0)
      A.UI.ApplyScale()
      A.UI.Settings().window = { point = "CENTER", relPoint = "CENTER", x = -40, y = 30 }
      A.UI.ApplyWindow()
      check(Pf.Create("Big", "copy"), "Profiles: could not create Big")
      local big = A.DB.Get().profiles.Big
      big.scale, big.window = 1.2, { point = "CENTER", relPoint = "CENTER", x = 120, y = -60 }
      local homePos = pos()
      for round = 1, 2 do
        A.UI.SwitchProfile("Big"); tickSeconds(1)
        check(W:GetScale() == 1.2 and pos() == "CENTER CENTER 120 -60", "Profiles: Big's window, round " .. round .. ", got " .. W:GetScale() .. " " .. pos())
        A.UI.SwitchProfile(first); tickSeconds(1)
        check(W:GetScale() == 1.0 and pos() == homePos, "Profiles: the first profile's window, round " .. round .. ", got " .. W:GetScale() .. " " .. pos())
      end
      Pf.Delete("Big"); A.UI.Settings().window = nil; A.UI.ApplyWindow(); A.Data.Changed(); tickSeconds(1)
    end
    -- the popups: New (a copy, in Goblinomics) switches and stays on Settings; Rename and Delete
    local function box(text) return { editBox = { GetText = function() return text end } } end
    A.Mode.Set(false); onSettings(); click(sp.rows.general, "settings General again"); tickSeconds(0.2)
    A.UI.Settings().goblinomics = true
    StaticPopupDialogs["AHLEDGER_NEW_PROFILE"].OnAccept(box("Popped"), "copy"); tickSeconds(1); checkNoErrors("new profile popup")
    check(Pf.Active() == "Popped" and view.page == "settings" and sp.section == "general", "Profiles: New should switch and stay on Settings")
    StaticPopupDialogs["AHLEDGER_RENAME_PROFILE"].OnAccept(box("Popped 2"), "Popped"); tickSeconds(1)
    check(Pf.Active() == "Popped 2" and visibleTexts():find("Popped 2", 1, true), "Profiles: Rename did not show the new name")
    Pf.Switch(first); tickSeconds(0.3)
    StaticPopupDialogs["AHLEDGER_DELETE_PROFILE"].OnAccept(nil, "Popped 2"); tickSeconds(1)
    check(#Pf.List() == 1 and not visibleButton("Use"), "Profiles: Delete did not remove the profile")
    A.Mode.Set(false); tickSeconds(0.2); checkNoErrors("profiles popups")
    if view.page == "settings" then click(view.gear, "settings cog off after profiles"); tickSeconds(0.2) end
  end

  -- Setup (AHL-189): opens after login on a profile not set up, takes the nav's place, applies each answer at once,
  -- Use the usual reaches Start, Start lands on the mode's page; /fal setup, Run setup again, Skip and closing
  do
    local MH, SE0 = A.MailHelper, A.UI.Settings()
    local SP = view.pages.setup
    check(SP ~= nil, "Setup: the page was not built")
    local routes0 = SE0.mailRoutes and { MH.Alt(1), MH.Alt(2) } or nil
    local function navShown()
      if visible(view.gear) then return true end
      for _, t in pairs(view.tabs) do if visible(t) then return true end end
      return false
    end
    -- the smoke has no Journalator and no posts to import: pretend TSM is installed so the Data step shows (AHL-181)
    local status0 = A.Settings.AddonStatus
    A.Settings.AddonStatus = function(name, ...)
      if name == "TradeSkillMaster" then return "installed" end
      return status0(name, ...)
    end
    SE0.setupDone = nil
    -- in combat it waits for combat to end
    PG.inCombat = true
    A.Events.Dispatch("PLAYER_LOGIN"); tickSeconds(4); checkNoErrors("setup at login in combat")
    check(view.page ~= "setup", "Setup: should not open in combat")
    PG.inCombat = false
    A.Events.Dispatch("PLAYER_REGEN_ENABLED"); tickSeconds(0.3); checkNoErrors("setup at login")
    check(win:IsShown() and view.page == "setup" and SP.step == "mode", "Setup: did not open after login on a profile not set up")
    check(not navShown(), "Setup: the nav and cog should hide while setup shows")
    check(visibleTexts():find("Welcome to Forever Auctionator Ledger", 1, true) and visibleTexts():find("Most players", 1, true), "Setup: the Mode step text is missing")
    -- number keys only while the mouse is on the window: an action-bar key 2 leaves setup alone
    local mx0, my0 = PG.mx, PG.my
    local function key(k) SP.frame:GetScript("OnKeyDown")(SP.frame, k); tickSeconds(0.2) end
    local function mouseOnWindow() local l, b, w, h = win:GetRect(); PG.mx, PG.my = l + w / 2, b + h / 2 end
    PG.mx, PG.my = -50, -50
    key("2")
    check(SP.step == "mode" and not A.Mode.Pro(), "Setup: key 2 with the mouse off the window should leave the step and the mode alone")
    PG.mx, PG.my = mx0, my0
    click(SP.cards[2], "Setup: Goblinomics card"); tickSeconds(0.3); checkNoErrors("setup mode")
    check(A.Mode.Pro() and view.page == "setup", "Setup: the Goblinomics card should turn Goblinomics on and stay in setup")
    local hasAlts = #MH.Alts(A.DB.Get()) > 0
    check((SP.step == "alts") == hasAlts, "Setup: the Alts step should show exactly when there are alts, got " .. tostring(SP.step))
    if hasAlts then
      local first = MH.Alts(A.DB.Get())[1]
      check(not visibleButton("Continue") or not visibleButton("Continue"):IsEnabled(), "Setup: Continue before both rows are answered")
      SP:Key(1); tickSeconds(0.2)
      check(MH.Alt(1) == first, "Setup: key 1 should pick the first alt as AH alt")
      SP:Key(math.min(#MH.Alts(A.DB.Get()), 7) + 1); tickSeconds(0.2)
      check(MH.Alt(2) == nil, "Setup: the Not yet key should leave the disenchanter empty")
      check(visibleTexts():find("Change it in Settings > Mail helper.", 1, true), "Setup: the mail helper line is missing")
      click(visibleButton("Continue"), "Setup: Continue after Alts"); tickSeconds(0.3)
    end
    check(SP.step == "addons" and visibleTexts():find("Auctionator", 1, true) and visibleTexts():find("Add-ons installed later", 1, true), "Setup: the Add-ons step is missing")
    click(visibleButton("Continue"), "Setup: Continue after Add-ons"); tickSeconds(0.3); checkNoErrors("setup data")
    check(SP.step == "data" and visibleTexts():find("Past records", 1, true) and visibleButton("Paste CSV..."), "Setup: the Data step is missing")
    for _, t in ipairs(SP.dataTiles) do -- no import in the smoke: switch every lit tile off
      if t.fill:IsShown() then click(t, "Setup: switch an import off"); tickSeconds(0.2) end
    end
    check(not SP.dataTiles[1].fill:IsShown() and not SP.dataTiles[2].fill:IsShown(), "Setup: the import tiles did not switch off")
    A.Settings.AddonStatus = status0
    click(visibleButton("Back"), "Setup: Back"); tickSeconds(0.2)
    check(SP.step == "addons", "Setup: Back should go to the Add-ons step")
    click(visibleButton("Use the usual for the rest"), "Setup: Use the usual"); tickSeconds(0.3); checkNoErrors("setup start")
    check(SP.step == "start" and visibleTexts():find("You're set", 1, true) and visibleTexts():find("Goblinomics", 1, true), "Setup: Use the usual should reach Start")
    check(A.Mode.Pro(), "Setup: Use the usual should keep the picked mode")
    click(visibleButton("Open Plan"), "Setup: Open Plan"); tickSeconds(0.5); checkNoErrors("setup finish")
    check(SE0.setupDone == true and view.page ~= "setup" and navShown(), "Setup: Start should set the profile up and bring the nav back, got " .. tostring(view.page))
    -- /fal setup opens it again on Mode; Skip sets up and leaves
    SE0.setupDone = nil
    A.SlashHandler("setup"); tickSeconds(0.3)
    check(view.page == "setup" and SP.step == "mode", "Setup: /fal setup did not reopen it on Mode")
    check(SP.step == "mode" and not visibleTexts():find("Data", 1, true), "Setup: with nothing to import the Data stop should be left out")
    mouseOnWindow(); key("1")
    check(SP.step ~= "mode" and not A.Mode.Pro(), "Setup: key 1 with the mouse on the window should pick Ledger and go on")
    PG.mx, PG.my = mx0, my0
    click(visibleButton("Use the usual for the rest"), "Setup: Use the usual without a source"); tickSeconds(0.3)
    check(SP.step == "start" and not visibleTexts():find("IMPORTS", 1, true) and not visibleTexts():find("Imports", 1, true), "Setup: with nothing to import Start should have no Imports row")
    click(visibleButton("Skip setup"), "Setup: Skip"); tickSeconds(0.3)
    check(SE0.setupDone == true and view.page ~= "setup" and navShown(), "Setup: Skip should set up and leave")
    -- closing the window counts as Skip
    A.UI.OpenSetup(); tickSeconds(0.2)
    SE0.setupDone = nil
    win:Hide(); tickSeconds(0.2)
    check(SE0.setupDone == true, "Setup: closing the window should count as Skip")
    win:Show(); tickSeconds(0.3)
    check(view.page ~= "setup" and navShown(), "Setup: the window should reopen on its page after a skip")
    -- Settings > General > Profiles: Run setup again
    A.Mode.Set(false); tickSeconds(0.2)
    A.UI.OpenSettings("profiles"); tickSeconds(0.3)
    click(visibleButton("Run setup again"), "Profiles: Run setup again"); tickSeconds(0.3)
    check(view.page == "setup" and SP.step == "mode", "Setup: Run setup again did not open it")
    click(visibleButton("Skip setup"), "Setup: Skip again"); tickSeconds(0.3)
    MH.SetAlt(1, routes0 and routes0[1] or ""); MH.SetAlt(2, routes0 and routes0[2] or "")
    A.Mode.Set(false); tickSeconds(0.2); checkNoErrors("setup")
  end

  -- the nav fits at 820x470 with large text, both skins, with the switch in place
  do
    Sk.ApplyTextSize(3)
    for _, skin in ipairs({ "stone", "blizzard", "terminal" }) do
      Sk.SetTheme(skin); win:SetSize(820, 470)
      for _, pro in ipairs({ false, true }) do
        A.Mode.Set(pro); tickSeconds(0.3)
        local frames = {}
        for _, b in ipairs({view.gear, view.filters, view.rangeDrop}) do
          if visible(b) and b:GetParent() ~= win then frames[#frames + 1] = b end
        end
        local more = pro and view.tradeFlow.more or view.ledgerFlow.more
        if visible(more) then frames[#frames + 1] = more end
        for _, t in pairs(pro and view.tradeTabs or view.tabs) do if visible(t) then frames[#frames + 1] = t end end
        local where = skin .. (pro and " on" or " off")
        if os.getenv("NAVDBG") then
          for _, f in ipairs(frames) do local r = rect(f); say(where, textOf(f) or "?", r and r[1], r and r[3]) end
        end
        local nav = rect(pro and view.tradeTabs.plan:GetParent() or view.tabs.ledger:GetParent())
        local gob = rect(view.gob)
        for _, f in ipairs(frames) do
          local r = rect(f)
          check(not (gob and r and overlaps(gob, r)), "the goblin logo covers " .. tostring(textOf(f) or "a button") .. ": " .. where)
        end
        for i, f in ipairs(frames) do
          local r = rect(f)
          check(r and r[1] >= nav[1] - 1 and r[3] <= nav[3] + 1, "nav " .. where .. ": " .. tostring(textOf(f) or "a button") .. " leaves the nav")
          for j = i + 1, #frames do
            local r2 = rect(frames[j])
            check(not (r and r2 and overlaps(r, r2)), "nav " .. where .. ": " .. tostring(textOf(f) or "a button") .. " overlaps " .. tostring(textOf(frames[j]) or "a button"))
          end
        end
        check(view.gob:GetChecked() == pro, "nav switch state " .. where)
        check(not view.gob.tex:IsDesaturated() and ringLit(view.gob) == pro, "goblin ring " .. where .. ": lit only while Goblinomics is on, the goblin always in colour")
        if skin == "terminal" then
          local C = Sk.C
          check(C.ring[1] == C.gold[1] and C.ring[2] == C.gold[2] and C.ring[3] == C.gold[3],
            "terminal: the lit goblin ring is the cyan of the selected tab's underline, not goblin green")
        end
      end
    end
    Sk.ApplyTextSize(0); Sk.SetTheme("stone"); win:SetSize(960, 530 + 24)
  end

  -- title bar at both sizes with large text, portrait + plaque (stone, Classic) and flat chrome (terminal), both modes
  do
    Sk.ApplyTextSize(4)
    for _, skin in ipairs({ "stone", "blizzard", "terminal" }) do
      Sk.SetTheme(skin)
      for _, size in ipairs({ { 960, 588 }, { 520, 470 } }) do
        Sk.ApplyTextSize(0); win:SetSize(size[1], size[2]); tickSeconds(0.3)
        Sk.ApplyTextSize(4); tickSeconds(0.3) -- a text size change alone must re-fit the title
        titleBarChecks(win, skin .. " " .. size[1] .. "x" .. size[2] .. " after the text size change")
        for _, pro in ipairs({ false, true }) do
          A.Mode.Set(pro); tickSeconds(0.3)
          titleBarChecks(win, skin .. " " .. size[1] .. "x" .. size[2] .. (pro and " on" or " off"))
        end
      end
    end
    Sk.ApplyTextSize(0); Sk.SetTheme("stone"); win:SetSize(960, 530 + 24); tickSeconds(0.3)
  end

  -- One-time pointer (AHL-137): shown in Ledger mode until Goblinomics was used, in the title bar right of the
  -- medallion (portrait: past the ring art): it covers no nav tab (a click on each tab's top edge reaches
  -- the tab), not the title text or plaque, and stays inside the window top and, flat, the title bar; its text is
  -- unclipped. Each skin, both window sizes, normal and the largest text size. A click on it (or the medallion) turns
  -- the mode on and it never comes back after turning the mode off (Reset to defaults: tests/modes.lua).
  do
    local s = A.UI.Settings()
    local HINT = "<--- Goblinomics"
    local keep = { goldTab = s.goldTab, settingsGoblinTab = s.settingsGoblinTab }
    local function fresh()
      A.Mode.Set(false); s.goblinHintSeen, s.goldTab, s.settingsGoblinTab = nil, nil, nil; A.Mode.Notify(); tickSeconds(0.3)
    end
    local largest = 0
    for _, t in ipairs(A.Settings.TEXT_SIZES) do largest = math.max(largest, t.offset) end
    local function hits(x, y) PG.mouseMove(x, PG.SH - y); return PG.hover end
    for _, skin in ipairs({ "stone", "blizzard", "terminal" }) do
      Sk.SetTheme(skin)
      for _, size in ipairs({ { 960, 588 }, { 840, 498 } }) do
        for _, text in ipairs({ 0, largest }) do
          Sk.ApplyTextSize(text); win:SetSize(size[1], size[2]); fresh()
          local where = string.format("hint %s %dx%d text %+d", skin, size[1], size[2], text)
          local h = win.gobHint
          check(visible(h) and h.text:GetText() == HINT, where .. ": not shown in Ledger mode before Goblinomics was used")
          if visible(h) then
            local hr, gr, cr = rect(h), rect(win.gob), rect(win.gear)
            local edge = gr[3]
            if win.gob.portrait then edge = (gr[1] + gr[3]) / 2 + win.gob.ringTex:GetWidth() / 2 end -- the ring art and our ring over it
            check(hr[1] >= edge and hr[3] < cr[1], string.format("%s: not between the medallion (%.0f) and the cog (%.0f): %.0f..%.0f", where, edge, cr[1], hr[1], hr[3]))
            check(hr[4] <= win:GetTop(), where .. ": pokes above the window top")
            local flat = win.flatChrome and win.flatChrome.bar:IsShown()
            if flat then check(hr[2] >= win:GetTop() - Sk.Metric("titleH"), where .. ": taller than the flat title bar") end
            check(h.text:GetStringWidth() <= h:GetWidth() - 10 and h.text:GetStringHeight() <= h:GetHeight(), where .. ": text clipped")
            for _, set in ipairs({ win.view.tabs, win.view.tradeTabs or {} }) do
              for k, tab in pairs(set) do
                if visible(tab) then
                  local tr = rect(tab)
                  check(not overlaps(hr, tr), string.format("%s: covers the %s tab", where, k))
                  local got = hits((tr[1] + tr[3]) / 2, tr[4] - 1)
                  check(got == tab or (got and got:GetParent() == tab), string.format("%s: a click on the %s tab's top edge hits %s", where, k, tostring(got and (got:GetName() or got:GetObjectType()))))
                end
              end
            end
            local ts = win.titleFS
            local tw = ts:GetText() ~= "" and ts:GetStringWidth() or 0
            local host = win.plaque and win.plaque:IsShown() and win or win.TitleContainer or win
            local tl = win.titleFlat and ts:GetLeft() or (host:GetLeft() + host:GetWidth() / 2 - tw / 2)
            check(tw == 0 or tl >= hr[3], string.format("%s: the title (%.0f..%.0f) starts under the pointer (right edge %.0f)", where, tl, tl + tw, hr[3]))
            if win.plaque and win.plaque:IsShown() then check(not overlaps(hr, rect(win.plaque)), where .. ": draws over the plaque") end
            click(h, "Goblinomics hint")
          end
          tickSeconds(0.2)
          check(A.Mode.Pro() and s.goblinHintSeen and not visible(win.gobHint), where .. ": a click should turn Goblinomics on and hide it")
          A.Mode.Set(false); tickSeconds(0.2)
          check(not visible(win.gobHint), where .. ": came back after Goblinomics was turned off")
        end
      end
    end
    Sk.ApplyTextSize(0); Sk.SetTheme("stone"); win:SetSize(960, 530 + 24)
    fresh()
    check(visible(win.gobHint), "hint: not shown again after its flag was cleared")
    click(win.gob, "medallion with the hint up"); tickSeconds(0.2)
    check(A.Mode.Pro() and s.goblinHintSeen and not visible(win.gobHint), "hint: the medallion click did not dismiss it")
    fresh(); s.goldTab = "sniper"; A.Mode.Notify(); tickSeconds(0.2)
    check(not visible(win.gobHint), "hint: shown to a player who has picked a Goldmaking tool")
    -- already in Goblinomics from before the flag: the login migration marks it seen, the logo turns it off, no pointer
    s.goldTab, s.goblinomics = nil, true; A.DB.MigrateSettings(s); A.Mode.Notify(); tickSeconds(0.2)
    click(win.gob, "medallion, Goblinomics from an old save"); tickSeconds(0.3)
    check(not A.Mode.Pro() and not visible(win.gobHint), "hint: shown after turning off Goblinomics carried over from an old save")
    s.goldTab, s.settingsGoblinTab = keep.goldTab, keep.settingsGoblinTab
    s.goblinHintSeen = true; A.Mode.Notify(); tickSeconds(0.3)
    checkNoErrors("goblinomics hint")
  end

  -- Last scan: how long ago Auctionator last started a scan (any of its full and summary scan times), right of the
  -- medallion and of the first-run pointer while that shows; minutes under an hour, else whole hours; read again when
  -- the window shows and every 15 s; empty when Auctionator never scanned. It covers no nav tab and not the title,
  -- stays in the window top, its text unclipped, centred on the right-hand group's line (gold, ?, cog) in the gold
  -- amount's font and colour, and the cog no taller than the ?: each skin, both window sizes, normal and the largest
  -- text size, with and without the pointer.
  do
    local s, st = A.UI.Settings(), Auctionator.SavedState
    local keep = { st.TimeOfLastReplicateScan, st.TimeOfLastGetAllScan, st.TimeOfLastBrowseScan, s.goldTab, s.settingsGoblinTab }
    local function scanned(full, legacy, browse)
      local now = time()
      st.TimeOfLastReplicateScan = full and now - full
      st.TimeOfLastGetAllScan = legacy and now - legacy
      st.TimeOfLastBrowseScan = browse and now - browse
      win:Hide(); win:Show(); tickSeconds(0.2)
    end
    local function shows() local ls = win.lastScan; return visible(ls) and ls.text:GetText() or "" end
    scanned(3 * 3600, nil, 10 * 60)
    check(shows() == "Last scan 10 min", "last scan: the latest of the scans in minutes, got " .. shows())
    scanned(nil, 2 * 3600 + 59 * 60, 5 * 3600)
    check(shows() == "Last scan 2h", "last scan: a legacy full scan in whole hours, got " .. shows())
    scanned(76 * 3600, nil, nil)
    check(shows() == "Last scan 76h", "last scan: 76 hours, got " .. shows())
    st.TimeOfLastReplicateScan = time() - 30; tickSeconds(16)
    check(shows() == "Last scan 0 min", "last scan: not read again while the window shows, got " .. shows())
    scanned(nil, nil, nil)
    check(shows() == "", "last scan: shown with no scan, got " .. shows())
    scanned(76 * 3600, nil, nil)
    local largest = 0
    for _, t in ipairs(A.Settings.TEXT_SIZES) do largest = math.max(largest, t.offset) end
    for _, skin in ipairs({ "stone", "blizzard", "terminal" }) do
      Sk.SetTheme(skin)
      for _, size in ipairs({ { 960, 588 }, { 840, 498 } }) do
        for _, text in ipairs({ 0, largest }) do
          for _, hint in ipairs({ true, false }) do
            Sk.ApplyTextSize(text); win:SetSize(size[1], size[2])
            A.Mode.Set(false); s.goldTab, s.settingsGoblinTab = nil, nil
            s.goblinHintSeen = not hint or nil; A.Mode.Notify(); tickSeconds(0.3)
            local where = string.format("last scan %s %dx%d text %+d%s", skin, size[1], size[2], text, hint and " with the pointer" or "")
            local ls = win.lastScan
            check(shows() == "Last scan 76h", where .. ": not shown, got " .. shows())
            check((visible(win.gobHint) and true or false) == hint, where .. ": the pointer is not as set up")
            local r, gr, cr = rect(ls), rect(win.gob), rect(win.gear)
            local edge = gr[3]
            if win.gob.portrait then edge = (gr[1] + gr[3]) / 2 + win.gob.ringTex:GetWidth() / 2 end
            if hint then edge = rect(win.gobHint)[3] end
            check(r[1] >= edge and r[3] < cr[1], string.format("%s: not between the medallion or pointer (%.0f) and the cog (%.0f): %.0f..%.0f", where, edge, cr[1], r[1], r[3]))
            check(r[4] <= win:GetTop(), where .. ": pokes above the window top")
            check(ls.text:GetStringWidth() <= ls:GetWidth() + 0.5 and ls.text:GetStringHeight() <= ls:GetHeight(), where .. ": text clipped")
            local tr, gear = rect(ls.text), rect(win.gear)
            local lmid, gmid = (tr[2] + tr[4]) / 2, (gear[2] + gear[4]) / 2
            check(math.abs(lmid - gmid) <= 0.5, string.format("%s: centred at %.1f, the cog's line at %.1f", where, lmid, gmid))
            local _, lsize = ls.text:GetFont()
            local _, gsize = win.gold.text:GetFont()
            check(lsize == gsize, string.format("%s: font size %s, the gold amount's %s", where, tostring(lsize), tostring(gsize)))
            local lc, gc = { ls.text:GetTextColor() }, { win.gold.text:GetTextColor() }
            check(lc[1] == gc[1] and lc[2] == gc[2] and lc[3] == gc[3], where .. ": not in the gold amount's colour")
            check(win.gear.icon:GetHeight() <= win.help.text:GetStringHeight(), string.format("%s: the cog (%.0f) is taller than the ? (%.0f)",
              where, win.gear.icon:GetHeight(), win.help.text:GetStringHeight()))
            for _, set in ipairs({ win.view.tabs, win.view.tradeTabs or {} }) do
              for k, tab in pairs(set) do
                if visible(tab) then check(not overlaps(r, rect(tab)), string.format("%s: covers the %s tab", where, k)) end
              end
            end
            local ts = win.titleFS
            local tw = ts:GetText() ~= "" and ts:GetStringWidth() or 0
            local host = win.plaque and win.plaque:IsShown() and win or win.TitleContainer or win
            local tl = win.titleFlat and ts:GetLeft() or (host:GetLeft() + host:GetWidth() / 2 - tw / 2)
            check(tw == 0 or tl >= r[3], string.format("%s: the title (%.0f..%.0f) starts under the last scan (right edge %.0f)", where, tl, tl + tw, r[3]))
            if win.plaque and win.plaque:IsShown() then check(not overlaps(r, rect(win.plaque)), where .. ": draws over the plaque") end
          end
        end
      end
    end
    st.TimeOfLastReplicateScan, st.TimeOfLastGetAllScan, st.TimeOfLastBrowseScan = keep[1], keep[2], keep[3]
    s.goldTab, s.settingsGoblinTab, s.goblinHintSeen = keep[4], keep[5], true
    Sk.ApplyTextSize(0); Sk.SetTheme("stone"); win:SetSize(960, 530 + 24); A.Mode.Notify(); tickSeconds(0.3)
    checkNoErrors("last scan")
  end

  -- Auction House panel: the goblin tab switch, the Bags tab in both modes and no advice in Ledger mode
  do
    local U_ = A.UI
    PG.setMode("ah"); tickSeconds(1)
    local panel = U_.AHPanelFrame()
    check(panel and panel:IsShown(), "AH panel not shown for the mode checks")
    if panel then
      A.Mode.Set(true); tickSeconds(0.2)
      check(panel.gob:GetChecked() and not panel.gob.sel:IsShown() and not panel.gob.icon:IsDesaturated() and panel.tabs[1]:IsShown(),
        "AH panel: Goblinomics on shows the goblin tab in colour, with no glow, and the Bags tab")
      click(panel.tabs[1], "AH Bags tab"); tickSeconds(0.3)
      check(panel.bags.frame:IsShown(), "AH panel: the Bags tab did not open with Goblinomics on")
      click(panel.gob, "AH panel Goblinomics switch"); tickSeconds(0.3); checkNoErrors("ah panel mode off")
      check(not A.Mode.Pro() and not view.gob:GetChecked(), "the AH panel switch did not turn Goblinomics off in the nav")
      check(panel.gob:IsShown() and not panel.gob.sel:IsShown() and panel.gob.icon:IsDesaturated(), "AH panel: the goblin tab should show, grey, in Ledger mode")
      check(panel.tabs[1]:IsShown(), "AH panel: the Bags tab should stay in Ledger mode")
      do -- top to bottom: Bags, Recent, Undercut (FAL-411)
        local _, yb = panel.tabs[1]:GetRect()
        local _, yr = panel.tabs[2]:GetRect()
        local _, yu = panel.tabs[3]:GetRect()
        check(panel.tabs[1].key == "bags" and panel.tabs[3].key == "undercut" and panel.tabs[3]:IsShown() and yb > yr and yr > yu,
          "AH panel: Ledger mode tabs should read Bags, Recent, Undercut from the top")
      end
      check(panel.bags.frame:IsShown() and not panel.list:IsShown(), "AH panel: a selected Bags tab should stay selected in Ledger mode")
      for i = 4, #panel.tabs do check(not panel.tabs[i]:IsShown(), "AH panel: tool tab " .. panel.tabs[i].text .. " shown in Ledger mode") end
      click(panel.tabs[2], "AH Recent tab"); tickSeconds(0.3)
      win:Show(); tickSeconds(0.1)
      click(view.gob, "nav Goblinomics switch on from the AH"); tickSeconds(0.3)
      check(panel.gob:GetChecked() and panel.tabs[1]:IsShown(), "the nav switch did not reach the AH panel")
      A.Mode.Set(false); tickSeconds(0.2)
    end
    PG.setMode("normal"); tickSeconds(0.5)
  end
  A.Mode.Set(bootPro); tickSeconds(0.1)
end
-- Skin.Flow: one line when the buttons fit, a second line when they do not, the More menu when two lines do not
-- hold them (five 60 px buttons, 4 px gaps), at three widths, at text 15 and in every skin.
do
  local Sk = A.UI.Skin
  local function rect(f) local l, b, w, h = f:GetRect(); return l and { l, b, l + w, b + h } end
  local function overlaps(a, b) return a[1] < b[3] - 1 and b[1] < a[3] - 1 and a[2] < b[4] - 1 and b[2] < a[4] - 1 end
  local host = CreateFrame("Frame", nil, UIParent)
  host:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
  host:SetFrameStrata("TOOLTIP")
  host:SetHeight(120)
  local items, picked = {}, nil
  local flow = Sk.Flow(host, { gap = 4, rowGap = 3, maxLines = 2, title = "Test", btnH = 22 })
  for i = 1, 5 do
    local b = Sk.Button(host, "B" .. i, 60, 22, function() picked = i end)
    b.fit = nil
    items[i] = { b = b, label = "Item " .. i, selected = function() return i == 5 end, pick = function() picked = i end }
  end
  flow:Set(items)
  Sk.ApplyTextSize(3)
  for _, skin in ipairs({ "stone", "blizzard", "terminal" }) do
    Sk.SetTheme(skin); tickSeconds(0.1)
    local moreW = flow.more:GetWidth()
    for _, case in ipairs({ { 330, 1, 0 }, { 250, 2, 0 }, { 150, 2, 2 }, { 40, 1, 5 } }) do
      local width, lines, hidden = case[1], case[2], case[3]
      host:SetWidth(width)
      for _, it in ipairs(items) do it.b:SetWidth(60) end
      local h = flow:Fit(width)
      local where = "flow " .. skin .. " at " .. width
      check(flow.lines == lines, where .. ": expected " .. lines .. " line(s), got " .. flow.lines)
      check(#flow.hidden == hidden, where .. ": expected " .. hidden .. " folded, got " .. #flow.hidden)
      check(flow.more:IsShown() == (hidden > 0), where .. ": the More button should be shown only when something is folded")
      check(h >= 22 and (lines == 1 or h >= 2 * 22 + 3), where .. ": the height does not cover the lines")
      local shown = {}
      for i, it in ipairs(items) do
        check(it.b:IsShown() == (i <= #items - hidden), where .. ": button " .. i .. " has the wrong visibility")
        if it.b:IsShown() then shown[#shown + 1] = it.b end
      end
      if flow.more:IsShown() then shown[#shown + 1] = flow.more end
      local hr = rect(host)
      for i, a in ipairs(shown) do
        local ra = rect(a)
        check(ra and ra[1] >= hr[1] - 0.5 and (ra[3] <= hr[3] + 0.5 or width < moreW + 4), where .. ": a button leaves the bar")
        for j = i + 1, #shown do
          local rb = rect(shown[j])
          check(not (ra and rb and overlaps(ra, rb)), where .. ": two buttons overlap")
        end
      end
      check(hidden == 0 or not flow.more:GetText():find("Item"), where .. ": the More button keeps its label")
      if hidden > 0 and width > 100 then
        local entries = openMenu(flow.more, where .. " More")
        for k = #items - hidden + 1, #items do check(menuEntry(entries, "Item " .. k), where .. ": Item " .. k .. " is not in the More menu") end
        check(not menuEntry(entries, "Item 1"), where .. ": a shown button is in the More menu")
        click(menuEntry(entries, "Item 4"), "More menu Item 4")
        check(picked == 4, where .. ": the More entry did not run its action"); picked = nil
      end
      -- a reserved end (a primary action beside the buttons) is kept free on the first line
      if width == 330 then
        flow:Fit(width, { reserve = 40 })
        check(flow.lines == 2 and #flow.hidden == 0, where .. ": a 40 px reserve should wrap the fifth button")
        local first = rect(items[1].b)
        local last = rect(items[4].b)
        check(last[3] <= rect(host)[3] - 40 + 0.5, where .. ": the first line runs into the reserved end")
        flow:Fit(width)
      end
    end
  end
  host:Hide()
  Sk.ApplyTextSize(0); Sk.SetTheme("stone"); tickSeconds(0.2)
  checkNoErrors("flow toolbar")
end
-- Skin.Flow lead and rule: the extra gap and its divider sit before a button only while it follows another on its
-- line; a button that wraps starts its line flush with no divider, and one that fits only without its gap folds
-- (three 60 px buttons, 4 px gaps, the third with lead 8).
do
  local Sk = A.UI.Skin
  local function rect(f) local l, b, w, h = f:GetRect(); return l and { l, b, l + w, b + h } end
  local function build(maxLines)
    local host = CreateFrame("Frame", nil, UIParent)
    host:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    host:SetFrameStrata("TOOLTIP")
    host:SetHeight(60)
    local flow = Sk.Flow(host, { gap = 4, rowGap = 3, maxLines = maxLines, btnH = 22 })
    local items = {}
    for i = 1, 3 do
      local b = Sk.Button(host, "L" .. i, 60, 22, function() end)
      b.fit = nil
      items[i] = { b = b, label = "Lead " .. i, pick = function() end }
    end
    local rule = Sk.Divider(items[3].b, Sk.C.border, 0.9)
    rule:SetSize(1, 14)
    items[3].lead, items[3].rule = 8, rule
    flow:Set(items)
    return host, flow, items, rule
  end
  local function fit(host, flow, items, width)
    host:SetWidth(width)
    for _, it in ipairs(items) do it.b:SetWidth(60) end
    flow:Fit(width)
    tickSeconds(0.05)
  end
  local host, flow, items, rule = build(2)
  fit(host, flow, items, 200)
  local r2, r3 = rect(items[2].b), rect(items[3].b)
  check(flow.lines == 1 and math.abs(r3[1] - r2[3] - 12) < 0.5, "flow lead: the third button should sit 12 px past the second on one line")
  local rr = rule:IsVisible() and rect(rule)
  check(rr and math.abs((rr[1] + rr[3]) / 2 - (r2[3] + r3[1]) / 2) < 0.5, "flow lead: the divider should stand centred in the gap")
  fit(host, flow, items, 140)
  r3 = rect(items[3].b)
  check(flow.lines == 2 and math.abs(r3[1] - rect(host)[1]) < 0.5, "flow lead: a wrapped button should start its line flush, without its lead")
  check(not rule:IsVisible(), "flow lead: the divider shows before a button that starts its line")
  host:Hide()
  -- one line of 190 px: the third button fits without its gap and lead (184) but not with them (196), so it folds
  local host1, flow1, items1, rule1 = build(1)
  fit(host1, flow1, items1, 190)
  check(not items1[3].b:IsShown() and flow1.hidden[#flow1.hidden] == items1[3], "flow lead: a button that fits only without its lead should fold")
  check(not rule1:IsVisible(), "flow lead: the divider of a folded button shows")
  local hr = rect(host1)
  for _, b in ipairs({ items1[1].b, items1[2].b, items1[3].b, flow1.more }) do
    if b:IsShown() then check(rect(b)[3] <= hr[3] + 0.5, "flow lead: a button leaves the bar") end
  end
  host1:Hide()
  checkNoErrors("flow lead")
end
-- Auction House panel at its smallest (a short AH window, Goblinomics on, a post hint showing) and text 15: the
-- header, the tabs and the texts stay inside the panel and never overlap or clip, in every skin.
do
  local Sk = A.UI.Skin
  local function rect(f) local l, b, w, h = f:GetRect(); return l and { l, b, l + w, b + h } end
  local function overlaps(a, b) return a[1] < b[3] - 1 and b[1] < a[3] - 1 and a[2] < b[4] - 1 and b[2] < a[4] - 1 end
  local function inside(a, b, tol) return a[1] >= b[1] - tol and a[3] <= b[3] + tol and a[2] >= b[2] - tol and a[4] <= b[4] + tol end
  A.Mode.Set(true); tickSeconds(0.2)
  PG.setMode("ah"); tickSeconds(1)
  local panel, ahf = A.UI.AHPanelFrame(), AuctionHouseFrame
  check(panel and panel:IsShown() and ahf, "AH panel not shown for the compact checks")
  if panel and ahf then
    local h0 = select(2, ahf:GetSize())
    Sk.ApplyTextSize(3)
    ahf:SetHeight(420)
    local item = PG.data and PG.data.items and PG.data.items[1]
    A.UI.AHPanelSelect(item and item.id or 6948)
    for _, skin in ipairs({ "stone", "blizzard", "terminal" }) do
      Sk.SetTheme(skin); tickSeconds(0.3)
      local tabIdx = {}
      for i, t in ipairs(panel.tabs) do if t:IsShown() then tabIdx[#tabIdx + 1] = i end end
      for _, tabKey in ipairs(tabIdx) do
        click(panel.tabs[tabKey], "AH panel tab " .. tabKey); tickSeconds(0.3)
        local where = "AH panel " .. skin .. " tab " .. tabKey
        checkNoErrors(where)
        local pr = rect(panel)
        local boxes = { { "today", panel.today }, { "on the AH", panel.onAH }, { "rule", panel.rule }, { "section", panel.section } }
        if panel.open.isTab then
          -- Open Ledger hangs under the panel in the AH's tab row: inside the panel's width, below its bottom edge.
          local r = rect(panel.open)
          check(r and r[1] >= pr[1] - 1 and r[3] <= pr[3] + 1 and r[2] < pr[2], where .. ": the Open Ledger tab does not hang under the panel")
        else
          boxes[#boxes + 1] = { "open button", panel.open }
        end
        if panel.TitleText then table.insert(boxes, 1, { "title", panel.TitleText }) end
        -- the tabs hang off the right edge, top to bottom within the panel's height, apart from each other
        local tabRects = {}
        local side = {}
        for _, t in ipairs(panel.tabs) do side[#side + 1] = t end
        side[#side + 1] = panel.gob
        for _, t in ipairs(side) do
          if t:IsShown() then
            local r = rect(t)
            check(r and r[1] >= pr[3] - 2 and r[2] >= pr[2] - 1 and r[4] <= pr[4] + 1, where .. ": tab " .. t.text .. " does not hang off the right edge")
            for _, o in ipairs(tabRects) do check(not overlaps(r, o), where .. ": tab " .. t.text .. " overlaps another tab") end
            tabRects[#tabRects + 1] = r
          end
        end
        check(panel.section.name:GetText() == panel.tabs[tabKey].text, where .. ": the header does not name the selected tab")
        if panel.hint:IsShown() then boxes[#boxes + 1] = { "hint", panel.hint } end
        if panel.advice:IsShown() then boxes[#boxes + 1] = { "advice", panel.advice } end
        if panel.list:IsShown() then boxes[#boxes + 1] = { "list", panel.list } end
        if panel.toolBar:IsShown() then boxes[#boxes + 1] = { "tool buttons", panel.toolBar } end
        local shown = {}
        for _, b in ipairs(boxes) do
          local r = rect(b[2])
          if os.getenv("AHDBG") and skin == "stone" and tabKey == 1 then say(b[1], r and r[1], r and r[2], r and r[3], r and r[4]) end
          check(r and inside(r, pr, 1), where .. ": " .. b[1] .. " leaves the panel")
          shown[#shown + 1] = { b[1], r, b[2] }
        end
        for i = 1, #shown do
          for j = i + 1, #shown do
            local a, b = shown[i], shown[j]
            -- the rule is a hairline between texts
            check(not (a[2] and b[2] and overlaps(a[2], b[2])), where .. ": " .. a[1] .. " overlaps " .. b[1])
          end
        end
        for _, fsName in ipairs({ "today", "onAH" }) do
          local fs = panel[fsName]
          check(fs:GetStringWidth() <= fs:GetWidth() + 0.5, where .. ": " .. fsName .. " text is clipped")
        end
        local sec = panel.section
        check(sec.name:GetStringWidth() + 6 + sec.desc:GetStringWidth() <= sec:GetWidth() + 0.5, where .. ": the header text is clipped")
      end
    end
    click(panel.tabs[2], "AH panel Recent"); A.UI.AHPanelSelect(nil)
    Sk.ApplyTextSize(0); Sk.SetTheme("stone"); ahf:SetHeight(h0); tickSeconds(0.3)
  end
  PG.setMode("normal"); tickSeconds(0.5)
  A.Mode.Set(bootPro); tickSeconds(0.1)
end
-- FAL-447: with Known recipes only off, the Crafts list shows recipes nobody knows; the AH panel's Crafts tab, the Ledger
-- ribbon (both read page:CraftRows) and the shopping lists never do (no character can craft them)
do
  local RS, db, dp = A.RecipeSources, A.DB.Get(), A.UI.sniperPage
  local base = dp:CraftRows()[1]
  check(base, "an unlearned-recipe check needs a known craft to copy")
  if base then
    local taught = {}
    for k, v in pairs(RS.Get(db, 2598)) do taught[k] = v end
    taught.cost = 5000
    local realUnlearned = RS.Unlearned
    RS.Unlearned = function()
      return { { id = -9002, itemID = 2598, row = taught, can = { "Tester-Realm" },
        recipe = { o = base.recipe.o, q = base.recipe.q, r = base.recipe.r, p = base.recipe.p } } }
    end
    db.settings.craftUnlearned = true
    A.Data.Changed(); tickSeconds(0.2)
    local listed, craftable = false, false
    for _, r in ipairs(dp:CraftListRows()) do if r.unlearned then listed = true; craftable = craftable or r.canCraft ~= 0 end end
    check(listed, "the Crafts list should hold the unlearned craft")
    check(not craftable, "an unlearned craft can make 0, whatever the bags hold")
    for _, r in ipairs(dp:CraftRows()) do check(not r.unlearned, "page:CraftRows is the known crafts only") end
    for _, r in ipairs(dp:PlanCrafts()) do check(not r.unlearned, "Plan only weighs the known crafts") end
    A.Mode.Set(true); tickSeconds(0.2)
    PG.setMode("ah"); tickSeconds(1)
    local panel = A.UI.AHPanelFrame()
    local tab
    for _, b in ipairs(panel and panel.tabs or {}) do if b.key == "crafts" then tab = b end end
    if tab and tab:IsShown() then
      click(tab, "AH panel Crafts tab (Known recipes only off)"); tickSeconds(0.3)
      check(#panel.toolRows > 0, "the AH panel Crafts tab should list the known crafts")
      for _, r in ipairs(panel.toolRows) do check(not r.unlearned, "the AH panel Crafts tab never lists an unlearned craft") end
    else fail("AH panel Crafts tab missing") end
    PG.setMode("normal"); tickSeconds(0.3)
    RS.Unlearned = realUnlearned
    db.settings.craftUnlearned = nil
    A.Data.Changed(); tickSeconds(0.2)
  end
end
-- AH panel Goldmaking tool tabs (Goblinomics): each lists its tool's rows, a row click searches the AH, the button fills
-- the tool's shopping list; a tool whose module is off has no tab.
do
  A.Mode.Set(true); tickSeconds(0.2)
  PG.setMode("ah"); tickSeconds(1)
  local panel = A.UI.AHPanelFrame()
  check(panel and panel:IsShown(), "AH panel not shown for the tool tabs")
  if panel then
    local api = Auctionator.API.v1
    local oldSearch, oldPrint, searched, printed = api.MultiSearchExact, A.Print, nil, {}
    api.MultiSearchExact = function(_, names) searched = names end
    A.Print = function(...) printed[#printed + 1] = table.concat({ ... }, " ") end
    local byKey = {}
    for _, b in ipairs(panel.tabs) do byKey[b.key] = b end
    local listed = 0
    for _, m in ipairs(A.UI.GOLD_MODES) do
      local b, where = byKey[m[1]], "AH panel " .. m[2] .. " tab"
      check(b and b:IsShown(), where .. " missing")
      if b and b:IsShown() then
        click(b, where); tickSeconds(0.3)
        checkNoErrors(where)
        check(panel.toolBar:IsShown() and panel.listBtn:IsShown(), where .. ": no To Auctionator list button")
        check(panel.listBtn:GetText() == "To Auctionator list", where .. ": the list button should say it puts the rows on the Auctionator list, got " .. tostring(panel.listBtn:GetText()))
        check(#panel.events > 0 or panel.empty:IsShown(), where .. ": neither rows nor the empty text")
        local r = panel.rows[1]
        if #panel.events > 0 and r:IsShown() then
          searched = nil
          click(r, where .. " row")
          check(searched and #searched > 0 and searched[1] ~= "", where .. ": row click did not search the AH")
          local _, rb = panel.list:GetRect()
          local _, bb, _, bh = panel.toolBar:GetRect()
          check(rb >= bb + bh - 0.5, where .. ": the rows run under the buttons")
        end
        if m[1] == "crafts" and #panel.events > 0 and r:IsShown() then
          -- the second line lists the materials, not a bare "Craft"
          local mat = panel.toolRows[1].recipe.r[1]
          local nm = A.Market.NameOf(mat[1]) or ("Item " .. mat[1])
          check((r.kind:GetText() or ""):find(nm, 1, true) and not (r.kind:GetText() or ""):find("Craft", 1, true),
            where .. ": the row's second line should list its materials, got " .. tostring(r.kind:GetText()))
        end
        if m[1] == "plan" and #panel.events > 0 and r:IsShown() then
          -- the amount is the plan's net, as on the Plan page (FAL-382)
          local a = panel.toolRows[1]
          local net, txt = math.floor(a.net + 0.5), r.amount:GetText() or ""
          check(net ~= math.floor(a.profit + 0.5), where .. ": the test needs a row whose net is not its profit")
          check(txt:find(A.Util.CoinsShort(math.abs(net)), 1, true) and (net >= 0) == (txt:find("+", 1, true) ~= nil or net == 0),
            where .. ": the amount should be the net " .. net .. ", got " .. txt)
          -- FAL-455: a cooldown row ("<recipe> on <character>") searches the item, not the row's text
          local gpv = A.UI.sniperPage.planView
          local keptRefresh, keptName = gpv.Refresh, A.Market.NameOf
          gpv.Refresh = function(self, ...)
            keptRefresh(self, ...)
            table.insert(self.rows, 1, { kind = "cooldown", itemID = 2589, itemName = "Linen Cloth on Aldric", qty = 1, gold = 0, net = 100,
              profit = 100, target = { kind = "cooldown" } })
          end
          A.Market.NameOf = function(id, ...) if id == 2589 then return "Linen Cloth" end return keptName(id, ...) end
          A.Data.Changed(); A.UI.RefreshAHPanel(); tickSeconds(0.5)
          local cdRow
          for _, row in ipairs(panel.rows) do
            if row:IsShown() and row.e and row.e.itemID == 2589 then cdRow = row end
          end
          check(cdRow, where .. ": the cooldown row is not listed")
          if cdRow then
            searched = nil
            click(cdRow, where .. " cooldown row")
            check(searched and searched[1] == "Linen Cloth", where .. ": a cooldown row searches the item, got " .. tostring(searched and searched[1]))
          end
          gpv.Refresh, A.Market.NameOf = keptRefresh, keptName
          A.Data.Changed(); A.UI.RefreshAHPanel(); tickSeconds(0.5)
        end
        local L = panel.listBtn.listName
        check(L and L ~= "", where .. ": the list button names no list")
        -- shift-click on a tool row without its own entry (an unfunded or craft step, a use-then-vendor row) adds nothing:
        -- no name-only entry without a max price
        for _, row in ipairs(panel.rows) do
          local e = row:IsShown() and row.e
          if e and not (e.spec or e.specs) then
            local before = PG.data.shoppingLists[L] and #PG.data.shoppingLists[L] or 0
            local oldShift = IsShiftKeyDown
            IsShiftKeyDown = function() return true end
            click(row, where .. " row without a list entry, shift")
            IsShiftKeyDown = oldShift
            check((PG.data.shoppingLists[L] and #PG.data.shoppingLists[L] or 0) == before, where .. ": shift-click listed a row without a max price")
            break
          end
        end
        if panel.listBtn:IsEnabled() then
          -- an existing one-entry list: a panel-only list is replaced; a list shared with the window is updated in place,
          -- and what cannot fit (no DeleteShoppingList) is reported, not counted
          PG.data.shoppingLists[L] = { api.ConvertToSearchString("test", { searchString = "Stale Seed", isExact = true }) }
          printed = {}
          click(panel.listBtn, where .. " Ledger Shopping list")
          local msg = printed[1] or ""
          local got = PG.data.shoppingLists[L]
          local said = tonumber(msg:match('^Auctionator list ".-": (%d+) items'))
          check(said or msg == "Nothing to add", where .. ": list button said " .. msg)
          if said then
            listed = listed + 1
            check(#got == said, string.format("%s: said %d items, the list has %d", where, said, #got))
            local stale = false
            for _, s in ipairs(got) do if s:find("Stale Seed", 1, true) then stale = true end end
            local replaced = m[1] == "plan" or m[1] == "snipe" or m[1] == "crafts"
            check(not (replaced and stale), where .. ": the panel-only list kept an old entry")
            check(replaced or #got > 1 or not stale, where .. ": the shared list kept the old entry")
          end
        end
      end
    end
    check(listed >= 1, "no AH panel tool tab put anything on a shopping list")
    -- Vendor and Disenchant: one row per item, its best level first, however many levels the tool found
    for _, t in ipairs({ { "vendor", A.VendorDeals, { kind = "under", vendor = 50 } }, { "de", A.DEDeals, { de = 50 } } }) do
      local mod, real = t[2], t[2].Compute
      mod.Compute = function()
        local rows = {}
        for i, p in ipairs({ { 6948, 20 }, { 6948, 22 }, { 6948, 24 }, { 2589, 30 } }) do
          local row = { itemID = p[1], itemName = "Item " .. p[1], name = "Item " .. p[1], price = p[2], profit = 50 - p[2] - i }
          for k, v in pairs(t[3]) do row[k] = v end
          rows[i] = row
        end
        return rows, {}
      end
      click(byKey[t[1]], "AH panel " .. t[1] .. " tab, duplicates"); tickSeconds(0.3)
      local where = "AH panel " .. t[1] .. " tab"
      check(#panel.events == 2 and panel.events[1].itemID == 6948 and panel.events[2].itemID == 2589, where .. ": an item shows more than once")
      check(panel.rows[1].ago:GetText():find("20", 1, true), where .. ": the item's row is not its best level")
      mod.Compute = real
    end
    A.Modules.Set("crafts", false); tickSeconds(0.2)
    check(not byKey.crafts:IsShown(), "the Crafts tab stayed with its module off")
    A.Modules.Set("crafts", true); tickSeconds(0.2)
    check(byKey.crafts:IsShown(), "the Crafts tab did not come back with its module on")
    api.MultiSearchExact, A.Print = oldSearch, oldPrint
    click(panel.tabs[2], "AH panel Recent")
    check(not panel.toolBar:IsShown(), "tool buttons stayed on the Recent tab")
  end
  PG.setMode("normal"); tickSeconds(0.5)
  A.Mode.Set(bootPro); tickSeconds(0.1)
end
-- Trading destinations, slash links and large-text navigation.
do
  local Sk = A.UI.Skin
  local sset = A.DB.Get().settings
  A.Mode.Set(true); tickSeconds(0.2)
  local gm = view.pages.goldmaking
  goTo("Goblinomics", "goldmaking")
  check(not visible(view.tabs.ledger) and not visibleButton("Goblinomics"), "trading must replace the Ledger nav, not add a tab")
  local order = { "Plan", "Sniper", "Crafts", "Disenchant", "Vendor", "Crates" } -- the Goldmaking tools; Bags is a page of its own
  local last = -1
  for _, label in ipairs(order) do
    local b = visibleButton(label)
    check(b, "Goldmaking sub-tab " .. label .. " is missing")
    local l = b and b:GetRect()
    check(l and l > last, "Goldmaking sub-tab " .. label .. " is out of order")
    last = l or last
  end
  -- the whole Goblinomics row: Ledger, Activity, Market, Plan, the tools, Bags, Stats (FAL-365: Market left of Plan)
  do
    local full = { "Ledger", "Activity", "Market", "Plan", "Sniper", "Crafts", "Disenchant", "Vendor", "Crates", "Bags", "Stats" }
    local prev = -1
    for _, label in ipairs(full) do
      local b = visibleButton(label)
      check(b, "Goblinomics tab " .. label .. " is missing")
      local l = b and b:GetRect()
      check(l and l > prev, "Goblinomics tab " .. label .. " is out of order")
      prev = l or prev
    end
    check(view.tradeTabs.ledger and view.tradeTabs.activity and view.tradeTabs.stats and view.tradeTabs.market, "trade tabs should be Ledger..Stats")
  end
  do -- FAL-365/371: Ledger Shopping list at the right end of the nav row opens and closes the Ledger Shopping list window, both modes
    local shop, sw0 = view.shopBtn, A.UI.ShoppingFrame()
    if sw0 then sw0:Hide() end
    check(visible(shop) and tostring(shop.icon:GetTexture()):find("Tracking\\Auctioneer", 1, true), "Goblinomics should show the Ledger Shopping list button with the auctioneer icon")
    if shop then
      shop:GetScript("OnEnter")(shop)
      check(tipText():find("Ledger Shopping list", 1, true) and tipText():find("/fal shopping", 1, true), "the Ledger Shopping list button's tooltip should name it: " .. tipText())
      shop:GetScript("OnLeave")(shop)
    end
    -- a themed button like Filters and the range: same frame and height, the icon inside its face
    local _, _, bw, bh = shop:GetRect()
    local _, _, _, fh = view.filters:GetRect()
    check(bh and fh and math.abs(bh - fh) < 0.5 and bw > bh, "the Ledger Shopping list button should be a button as tall as Filters, got " .. tostring(bw) .. "x" .. tostring(bh))
    check(shop.bg and shop.edge and shop.Restyle, "the Ledger Shopping list button should use the theme's button look")
    local il, ib, iw, ih = shop.icon:GetRect()
    local bl, bb = shop:GetRect()
    check(il and il > bl and ib > bb and il + iw < bl + bw and ib + ih < bb + bh, "the Ledger Shopping list icon should sit inside the button's face")
    PG.fire(shop, "OnMouseDown", "LeftButton")
    local pl, pb = shop.icon:GetRect()
    check(shop.mode == "flat" or (pl > il and pb < ib), "the Ledger Shopping list icon should sink while the button is pressed")
    PG.fire(shop, "OnMouseUp", "LeftButton")
    local ul, ub = shop.icon:GetRect()
    check(ul == il and ub == ib, "the Ledger Shopping list icon should come back up on release")
    local sl, stats = shop and shop:GetRect(), view.tradeTabs.stats
    local more = view.tradeFlow.more
    local lastTab = visible(more) and more or stats
    local tl, _, tw = lastTab:GetRect()
    check(sl and tl and sl >= tl + tw, "the Ledger Shopping list button should sit right of the last tab")
    local nl, _, nw = view.nav:GetRect()
    local _, _, sw = shop:GetRect()
    check(sl and sl + sw <= nl + nw + 0.5, "the Ledger Shopping list button should stay inside the nav")
    click(shop, "Ledger Shopping list button"); tickSeconds(0.2); checkNoErrors("Ledger Shopping list button")
    local swin = A.UI.ShoppingFrame()
    check(swin and swin:IsShown(), "the Ledger Shopping list button should open the Ledger Shopping list window")
    click(shop, "Ledger Shopping list button again"); tickSeconds(0.2)
    check(swin and not swin:IsShown(), "a second click on the Ledger Shopping list button should close the window")
    click(view.tradeTabs.market, "Market trading tab"); tickSeconds(0.3)
    check(view.page == "market" and visible(shop), "the Ledger Shopping list button should stay on Market")
    check(not visible(view.filters) or view.filters:GetRect() + view.filters:GetWidth() <= shop:GetRect(), "Filters should sit left of the Ledger Shopping list button")
    A.Modules.Set("shopping", false); tickSeconds(0.2)
    check(not visible(shop), "the Ledger Shopping list button should hide with the shopping module off")
    A.Modules.Set("shopping", true); tickSeconds(0.2)
    check(visible(shop), "the Ledger Shopping list button should return with the shopping module on")
    A.Mode.Set(false); tickSeconds(0.2)
    check(visible(shop), "Ledger mode should show the Ledger Shopping list button too")
    do
      local sl2, _, sw2 = shop:GetRect()
      local nl2, _, nw2 = view.nav:GetRect()
      check(sl2 and sl2 + sw2 <= nl2 + nw2 + 0.5, "Ledger mode: the Ledger Shopping list button should stay inside the nav")
      check(not visible(view.filters) or view.filters:GetRect() + view.filters:GetWidth() <= sl2, "Ledger mode: Filters should sit left of the Ledger Shopping list button")
      local leftmost = visible(view.rangeDrop) and view.rangeDrop or visible(view.filters) and view.filters or shop
      for key, tb in pairs(view.tabs) do
        if visible(tb) then
          local tl2, _, tw2 = tb:GetRect()
          check(tl2 + tw2 <= leftmost:GetRect(), "Ledger mode: the " .. key .. " tab runs under the controls on the right")
        end
      end
    end
    click(shop, "Ledger Shopping list button, Ledger mode"); tickSeconds(0.2); checkNoErrors("Ledger Shopping list button, Ledger mode")
    check(A.UI.ShoppingFrame() and A.UI.ShoppingFrame():IsShown(), "Ledger mode: the Ledger Shopping list button should open the Ledger Shopping list window")
    click(shop, "Ledger Shopping list button again, Ledger mode"); tickSeconds(0.2)
    check(not A.UI.ShoppingFrame():IsShown(), "Ledger mode: a second click should close the Ledger Shopping list window")
    A.Modules.Set("shopping", false); tickSeconds(0.2)
    check(not visible(shop), "Ledger mode: the Ledger Shopping list button should hide with the shopping module off")
    A.Modules.Set("shopping", true); tickSeconds(0.2)
    A.Mode.Set(true); tickSeconds(0.2)
    check(visible(shop), "the Ledger Shopping list button should return with Goblinomics")
    checkNoErrors("Ledger Shopping list button modes")
  end
  local want = { Plan = "plan", Sniper = "sniper", Crafts = "crafts", Disenchant = "de", Vendor = "vendor", Crates = "crates" }
  local shown = { plan = gm.plan, sniper = gm.snipe, crafts = gm.clist.frame, de = gm.de.frame, vendor = gm.vd.frame, crates = gm.cr.frame }
  for _, label in ipairs(order) do
    click(visibleButton(label), "sub-tab " .. label); tickSeconds(0.4); checkNoErrors("sub-tab " .. label)
    check(sset.goldTab == want[label], label .. " did not save goldTab, got " .. tostring(sset.goldTab))
    for k, fr in pairs(shown) do check(fr:IsShown() == (k == want[label]), label .. ": the " .. k .. " body should " .. (k == want[label] and "" or "not ") .. "show") end
    check(#visibleTexts() > 0 and gm.info == nil, label .. " shows no text, or an info line")
  end
  click(visibleButton("Vendor"), "Vendor tab"); click(view.gear, "trading settings"); click(view.gear, "back to Vendor")
  check(sset.goldTab == "vendor" and gm.vd.frame:IsVisible(), "returning from Settings lost the trading destination")
  do -- Bags is a trading destination too, and the very page the Ledger nav opens
    local bp = view.pages.bags
    click(visibleButton("Bags"), "Bags trading tab"); tickSeconds(0.5); checkNoErrors("bags trading tab")
    check(view.page == "bags" and bp.frame:IsShown() and not gm.frame:IsShown() and view.trade == "bags", "the Bags trading tab should open the Bags page")
    check(view.tradeTabs.bags.selected == true and not view.tradeTabs.vendor.selected, "the Bags trading tab should be the selected one")
    check(sset.goldTab == "vendor", "Bags is a page of its own: it must not replace the saved Goldmaking tool")
    check(not visible(view.filters) and not visible(view.rangeDrop), "Bags has neither Filters nor a range")
    check(#bp.columns.cols == 3 and bp.columns.cols[1].frame:IsVisible(), "the Bags page shows no columns in Goblinomics")
    click(view.gear, "Bags settings"); click(view.gear, "back to Bags")
    check(view.page == "bags", "returning from Settings lost the Bags page")
    -- Bags is a tab in both modes: leaving Goblinomics stays on it, entering lands on the Ledger page
    A.Mode.Set(false); tickSeconds(0.3)
    check(view.page == "bags" and visible(view.tabs.bags) and view.tabs.bags.selected == true and view.pages.bags == bp, "turning Goblinomics off should keep the Bags page")
    A.Mode.Set(true); tickSeconds(0.3)
    check(view.page == "bags" and view.trade == "bags", "turning Goblinomics on keeps the Bags page")
    click(visibleButton("Bags"), "Bags trading tab (again)"); tickSeconds(0.3)
    check(view.page == "bags", "the Bags trading tab did not come back")
  end
  click(visibleButton("Plan"), "Plan sub-tab")
  -- slash names: open in Goblinomics, hint when off
  for _, k in ipairs({ "goldmaking", "sniper" }) do
    goTo("Market", "market"); PG.slash("/fal " .. k); tickSeconds(0.2)
    check(view.page == "goldmaking" and win:IsShown(), "/fal " .. k .. " did not open Goldmaking")
  end
  A.Mode.Set(false); tickSeconds(0.2); goTo("Ledger", "ledger")
  check(not view.tabs.goldmaking or not visible(view.tabs.goldmaking), "Goldmaking tab shown in Ledger mode")
  check(not view.tabs.sniper and not visibleButton("Sniper"), "a Sniper tab appears in Ledger mode")
  for _, k in ipairs({ "goldmaking", "sniper", "plan" }) do
    local printed = {}
    local oldPrint = A.Print
    A.Print = function(...) printed[#printed + 1] = table.concat({ ... }, " ") end
    PG.slash("/fal " .. k); tickSeconds(0.1)
    A.Print = oldPrint
    check(view.page == "ledger" and not A.Mode.Pro(), "/fal " .. k .. " must not open Goldmaking or flip the mode while off")
    check(printed[1] == "Goblinomics only: click the goblin to turn it on.", "/fal " .. k .. " did not print the hint, got " .. tostring(printed[1]))
  end
  A.Mode.Set(true); tickSeconds(0.2)
  -- no overlaps at text 15 in 820x470, each sub-tab, Stone and Terminal
  local function boxName(fr) return fr._cname == "Button" and textOf(fr) or fr._cname or "a box" end
  local function rect(f) local l, b, w, h = f:GetRect(); return l and { l, b, l + w, b + h } end
  local function overlaps(a, b) return a[1] < b[3] - 1 and b[1] < a[3] - 1 and a[2] < b[4] - 1 and b[2] < a[4] - 1 end
  local w0, h0 = win:GetSize()
  Sk.ApplyTextSize(3)
  for _, skin in ipairs({ "stone", "terminal" }) do
    Sk.SetTheme(skin); win:SetSize(820, 470); goTo("Goblinomics", "goldmaking")
    for _, label in ipairs(order) do
      local b = visibleButton(label) or menuEntry(openMenu(view.tradeFlow.more, "workflow More"), label)
      click(b, "trading destination " .. label)
      tickSeconds(0.3); checkNoErrors("goldmaking " .. skin .. " " .. label)
      local where = skin .. " 820x470 " .. label
      local page = rect(gm.frame)
      local items = { gm.helpButton, gm.createButton }
      local rs = {}
      for _, fr in ipairs(items) do
        if visible(fr) then
          local r = rect(fr)
          check(r and r[1] >= page[1] - 4 and r[3] <= page[3] + 4, "goldmaking " .. where .. ": " .. boxName(fr) .. " leaves the page")
          rs[#rs + 1] = { f = fr, r = r }
        end
      end
      for i = 1, #rs do for j = i + 1, #rs do
        check(not (rs[i].r and rs[j].r and overlaps(rs[i].r, rs[j].r)), "goldmaking " .. where .. ": " .. boxName(rs[i].f) .. " overlaps " .. boxName(rs[j].f))
      end end
    end
  end
  Sk.ApplyTextSize(0); Sk.SetTheme("stone"); win:SetSize(w0, h0); tickSeconds(0.3)
  sset.goldTab = nil
  goTo("Ledger", "ledger")
end

-- Market panes (AHL-88, AHL-92, AHL-205): filters + watch groups | sortable results | detail in both modes; the
-- filters fold into a menu in a narrow window; groups change only through A.Watch; group rows sum the price change over the range.
do
  local Sk = A.UI.Skin
  local sset = A.DB.Get().settings
  local Wt = A.Watch
  local R = A.UI.MarketRow
  A.Mode.Set(true); tickSeconds(0.2)
  local w0, h0 = win:GetSize()
  win:Show()
  goTo("Market", "market")
  local mv = view.pages.market
  local res, det = mv.results, mv.detail
  local function reset()
    mv.searchBox:SetText(""); mv.query = ""; sset.marketQuery = nil
    mv:SetGroup("all"); mv.cat, mv.sub, mv.fOwned, mv.fSold, mv.sortKey = nil, nil, false, false, nil
    mv.fQuality, mv.fReqMin, mv.fReqMax, mv.fIlvlMin, mv.fIlvlMax, mv.fUsable, mv.fExact = nil, nil, nil, nil, nil, false, false
    mv.pane = "groups"
    for _, k in ipairs({ "marketCat", "marketSub", "marketOwned", "marketSold", "marketSort", "marketQuality", "marketReqMin", "marketReqMax",
      "marketIlvlMin", "marketIlvlMax", "marketUsable", "marketExact" }) do sset[k] = nil end
    mv:Refresh(); tickSeconds(0.2)
  end
  reset()
  local function items() local out = {}; for _, r in ipairs(res.rows or {}) do if r.kind == "item" then out[#out + 1] = r end end; return out end
  local function boxName(fr) return fr._cname == "Button" and textOf(fr) or fr._cname or "a box" end
  local function rect(f) local l, b, w, h = f:GetRect(); return l and { l, b, l + w, b + h } end
  local function overlaps(a, b) return a[1] < b[3] - 1 and b[1] < a[3] - 1 and a[2] < b[4] - 1 and b[2] < a[4] - 1 end
  local function inside(a, b, tol) return a[1] >= b[1] - tol and a[3] <= b[3] + tol and a[2] >= b[2] - tol and a[4] <= b[4] + tol end

  -- three panes with dummy data
  check(mv:Layout() == "wide", "Market should use three panes at the default size, got " .. tostring(mv:Layout()))
  check(visible(mv.filters) and visible(res.frame) and visible(det.frame), "a Market pane is hidden")
  check(visible(mv.searchBox) and mv.searchBox:GetParent() == mv.filters, "the search box belongs in the filters pane")
  check(#items() >= 5, "the results pane lists no items")
  check(visible(res.header) and visible(res.header.buttons.price) and visible(res.header.buttons.net), "no sort header with Sold and Net columns")
  check(#visibleTexts() > 0 and (visibleTexts():find("Market value", 1, true) or visibleTexts():find("no price", 1, true)), "the detail pane draws nothing")
  check(rowWhere(function(d) return d.id == "all" end) and rowWhere(function(d) return d.id == Wt.UNGROUPED end), "the group list lacks All watched or Ungrouped")
  local total = #items()
  check(mv.groupRows[1].name == "All watched" and mv.groupRows[1].count == total, "All watched should count the watchlist")

  -- create a group through the popup: A.Watch.Create, the settings and the group list follow
  local shown, created = nil, 0
  local realShow, realCreate = StaticPopup_Show, Wt.Create
  StaticPopup_Show = function(which, a, b, data) shown = { which = which, data = data } end
  Wt.Create = function(...) created = created + 1; return realCreate(...) end
  local function box(text) return { editBox = { GetText = function() return text end } } end
  click(mv.buttons.new, "New group button")
  check(shown and shown.which == "AHLEDGER_NEW_GROUP", "New group did not open its popup")
  StaticPopupDialogs[shown.which].OnAccept(box("Raid prep"), shown.data)
  local gid = Wt.Find(sset, "Raid prep")
  check(created == 1 and gid, "the new group did not go through A.Watch.Create")
  check(sset.watchGroups[#sset.watchGroups].name == "Raid prep" and sset.watchGroups[#sset.watchGroups].id == gid, "settings.watchGroups lacks the new group")
  check(mv:Group() == gid and sset.marketGroup == gid, "the new group should open and persist")
  tickSeconds(0.3); checkNoErrors("new group")
  check(rowWhere(function(d) return d.id == gid and d.name == "Raid prep" and d.count == 0 end), "the group list lacks Raid prep")
  check(#items() == 0 and (visibleTexts():find("NOTHING IN THIS GROUP YET", 1, true)), "an empty group should say so")
  -- a search with no match: a short header and a note row under it, in the group and in All watched (FAL-334)
  do
    local function noteRow(text) return rowWhere(function(d) return d.kind == "note" and d.text == text end) end
    click(mv.searchBox.edit, "Market search box (no match)")
    for ch in ("zzqx"):gmatch(".") do PG.char(ch) end
    PG.key("Enter"); tickSeconds(0.3)
    local nr = noteRow("Try All watched.")
    check(visibleTexts():find("NO MATCHES IN THIS GROUP", 1, true) and nr, "a search with no match in a group should show its header and the note row")
    if nr then
      local sel = mv.sel
      click(nr, "the no-match note row")
      check(mv.sel == sel, "a click on the note row should not change the selection")
    end
    click(rowWhere(function(d) return d.id == "all" end), "All watched (no match)")
    tickSeconds(0.3)
    check(visibleTexts():find("NO MATCHES", 1, true) and noteRow("Names may be loading."), "a search with no match in All watched should show its header and the note row")
    click(rowWhere(function(d) return d.id == gid end), "Raid prep again")
    click(mv.searchBox.edit, "Market search box (clear)")
    for _ = 1, 4 do PG.key("Backspace") end
    tickSeconds(0.3); checkNoErrors("no-match note")
    check(mv.query == "" and mv:Group() == gid, "the search should be cleared, back in Raid prep (query=" .. tostring(mv.query) .. ")")
  end
  -- a name that is taken is refused with a message
  local before = #sset.watchGroups
  StaticPopupDialogs["AHLEDGER_NEW_GROUP"].OnAccept(box("raid PREP"), { mv = mv })
  check(#sset.watchGroups == before, "a duplicate group name was accepted")

  -- right-click Move to group
  click(rowWhere(function(d) return d.id == "all" end), "All watched row")
  tickSeconds(0.2)
  local first = items()[1]
  local firstRow = rowWhere(function(d) return d == first end)
  check(firstRow, "no row for the first item")
  local moveKey = first.key
  PG.clickFrame(firstRow, 2); tickSeconds(0.1)
  check(PG.menu and PG.menu:IsShown(), "right-click on a row opened no menu")
  local entries = {}
  for _, r in ipairs(PG.menu._rows) do if r:IsShown() then entries[#entries + 1] = r end end
  check(menuEntry(entries, "Move to group") or menuEntry(entries, "Pin to group"), "the row menu lacks Move to group")
  check(menuEntry(entries, "Unwatch") or menuEntry(entries, "Pin to watchlist"), "the row menu lacks Unwatch / Pin")
  click(menuEntry(entries, "Raid prep"), "Raid prep in the row menu")
  tickSeconds(0.2); checkNoErrors("move to group")
  check(Wt.GroupOf(sset, moveKey) == gid, "Move to group did not put the item in Raid prep")
  -- selecting the group filters the results
  click(rowWhere(function(d) return d.id == gid end), "Raid prep group row")
  tickSeconds(0.2)
  check(mv:Group() == gid and #items() == 1 and items()[1].key == moveKey, "the Raid prep group should list just the moved item, has " .. #items())
  check(visibleTexts():find("RAID PREP", 1, true), "the group's name should head the list")
  click(rowWhere(function(d) return d.id == "all" end), "All watched row (again)")
  tickSeconds(0.2)
  check(#items() == total, "All watched should list the whole watchlist again, " .. #items() .. " vs " .. total)
  check(rowWhere(function(d) return d.id == gid and d.count == 1 end), "the group count should be 1")
  -- FAL-366: a right-click on a group row sends the group to an Auctionator shopping list named after it
  do
    local moveName = A.Market.NameOf(tonumber(moveKey))
    local SEND = "Send to Auctionator list"
    local es = rightClickMenu(rowWhere(function(d) return d.id == gid end), "Raid prep group row")
    check(menuEntry(es, SEND), "the group row menu lacks \"" .. SEND .. "\"")
    PG.closeMenu()
    local before = #PG.chat
    pickEntry(rowWhere(function(d) return d.id == gid end), "Raid prep group row", SEND)
    local said = table.concat(PG.chat, "\n", before + 1)
    local list = PG.data.shoppingLists["Raid prep"]
    check(moveName and list and #list == 1 and list[1]:find(moveName, 1, true), "the \"Raid prep\" Auctionator list should hold just the group's item, has " .. (list and #list or "nothing"))
    check(said:find('1 items sent to the Auctionator list "Raid prep"', 1, true), "the chat should say the group was sent: " .. said)
    pickEntry(rowWhere(function(d) return d.id == "all" end), "All watched row", SEND)
    local all = PG.data.shoppingLists["All watched"]
    check(all and #all == total, "the \"All watched\" list should hold every watched item, has " .. (all and #all or "nothing") .. " of " .. total)
    check(not A.Shopping.Has(A.DB.Get(), tonumber(moveKey)), "sending a group must not touch the Ledger Shopping list")
    -- without Auctionator's shopping list API the entry is greyed out and does nothing
    local H, can = A.History, A.History.CanCreateShoppingList
    H.CanCreateShoppingList = function() return false end
    local greyed = menuEntry(rightClickMenu(rowWhere(function(d) return d.id == gid end), "Raid prep group row (no Auctionator)"), SEND .. " (Auctionator not loaded)")
    check(greyed, "without Auctionator the entry should say so")
    PG.data.shoppingLists["Raid prep"] = nil
    if greyed then PG.clickFrame(greyed) end
    check(PG.data.shoppingLists["Raid prep"] == nil and PG.menu:IsShown(), "the greyed-out entry must do nothing")
    if PG.menu and PG.menu:IsShown() then PG.closeMenu() end
    H.CanCreateShoppingList = can
    checkNoErrors("send a watch group to a shopping list")
  end
  -- each group row shows its items' summed price change over the page's range left of the count, and follows a range pick
  -- through the range button (FAL-524); an item with under two priced days in the range is left out, and a row none
  -- of whose items has two shows "-". The Trend column and the item header read the same rule. A range of a day or
  -- less (1d, Today, Session) holds one of Auctionator's daily prices at most, so it reads the 24h change: today's
  -- price against the last priced day before it, the 24h column's
  do
    local H, M = A.History, A.Market
    local DAY = { ["1d"] = true, today = true, session = true }
    -- { first, last } of one item over a range, worked out from its history here, or nil
    local function changeOf(k, range)
      local h = H.History(k)
      if DAY[range] then
        local n = #h
        if n >= 2 and h[n].low and h[n - 1].low and h[n].day - h[n - 1].day <= 3 then return { first = h[n - 1].low, last = h[n].low } end
        return nil
      end
      local startT = M.StartT(range, time())
      local n, first, last = 0, nil, nil
      for _, p in ipairs(h) do
        if not startT or p.t >= startT then n = n + 1; first = first or p.low; last = p.low end
      end
      return n >= 2 and { first = first, last = last } or nil
    end
    local function basket(keys, range)
      local f, l = 0, 0
      for _, k in ipairs(keys) do
        local c = changeOf(k, range)
        if c then f, l = f + c.first, l + c.last end
      end
      return f > 0 and { first = f, last = l } or nil
    end
    local function textOf(b)
      if not b then return "-" end
      if b.last == b.first then return "0%" end
      return M.PctText((b.last - b.first) / b.first * 100)
    end
    local keys = {}
    for _, it in ipairs(items()) do keys[#keys + 1] = it.key end
    check(#keys == total and total >= 5, "the test needs the whole watchlist listed, has " .. #keys .. " of " .. total)
    local function groupRow(id) return rowWhere(function(d) return d.id == id end) end
    local function shown(id) local r = groupRow(id); return r and plain(r.pct:GetText()) end
    local function tipOf(id)
      local r = groupRow(id)
      if not r then return "" end
      r:GetScript("OnEnter")(r); tickSeconds(0.1)
      local t = visible(GameTooltip) and tipText() or ""
      r:GetScript("OnLeave")(r); GameTooltip:Hide()
      return t
    end
    local range0, seen = A.UI.Range(), {}
    local sel0 = mv.sel
    mv:Select(items()[1].key); tickSeconds(0.2) -- an item row's header shows its change under the page's range
    local steps = { { "7 days", "7d" }, { "30 days", "30d" }, { "All time", "all" }, { "24 hours", "1d" }, { "Today", "today" },
      { "This session", "session" }, { "7 days", "7d" } }
    for _, r in ipairs(steps) do
      click(menuEntry(openMenu(view.rangeDrop, "Market range menu"), r[1]), "Market range " .. r[1])
      tickSeconds(0.3); checkNoErrors("Market range " .. r[2])
      check(A.UI.Range() == r[2], "the range button did not set " .. r[2])
      local allWant, raidWant = basket(keys, r[2]), basket({ moveKey }, r[2])
      check(shown("all") == textOf(allWant), "All watched at " .. r[2] .. " should show " .. textOf(allWant) .. ", shows " .. tostring(shown("all")))
      check(shown(gid) == textOf(raidWant), "Raid prep at " .. r[2] .. " should show " .. textOf(raidWant) .. ", shows " .. tostring(shown(gid)))
      check(shown(Wt.UNGROUPED) == textOf(basket(Wt.Items(sset, Wt.UNGROUPED), r[2])), "Ungrouped at " .. r[2] .. " should follow the range, shows " .. tostring(shown(Wt.UNGROUPED)))
      local allRow = groupRow("all")
      local cx, nx = allRow.pct:GetCenter(), allRow.count:GetCenter()
      check(cx and nx and cx < nx, "the change should sit left of the count at " .. r[2])
      local tip = tipOf("all")
      check(tip:find("Range: " .. A.UI.RANGE_NAME[r[2]], 1, true), "the group tooltip should name the range " .. A.UI.RANGE_NAME[r[2]] .. ": " .. tip)
      if allWant then
        check(tip:find("Price change of the group's items, summed", 1, true), "the group tooltip should say what the change is: " .. tip)
      else
        check(tip:find("priced days", 1, true), "a group with no change should say why: " .. tip)
      end
      local cells = 0
      for _, it in ipairs(items()) do
        local want = basket({ it.key }, r[2])
        check((it.change ~= nil) == (want ~= nil), "the Trend of " .. it.key .. " at " .. r[2] .. " should be " .. (want and "a change" or "none (under two priced days)"))
        local row = rowWhere(function(d) return d == it end)
        if row then
          cells = cells + 1
          check(plain(row.change:GetText()) == textOf(want), "the Trend cell of " .. it.key .. " at " .. r[2] .. " should read " .. textOf(want) .. ", reads " .. plain(row.change:GetText()))
          if DAY[r[2]] then
            check(row.change:GetText() == row.change24:GetText(), "the Trend cell of " .. it.key .. " at " .. r[2] .. " should read the 24h column's: " .. plain(row.change:GetText()) .. " vs " .. plain(row.change24:GetText()))
          end
        end
      end
      check(cells >= 3, "the test needs Trend cells to read at " .. r[2] .. ", found " .. cells)
      local head = plain(det.changeFS:GetText() or "")
      local label, wantHead = A.UI.ShortRangeName(r[2]) .. ":", textOf(basket({ mv.sel }, r[2]))
      check(head:sub(1, #label) == label and head:sub(-#wantHead) == wantHead and (wantHead ~= "-" or not head:find("%", 1, true)),
        "the item header at " .. r[2] .. " should read " .. label .. " ... " .. wantHead .. ", reads \"" .. head .. "\"")
      seen[r[2]] = shown("all")
    end
    check(seen["7d"] ~= seen["30d"] and seen["30d"] ~= seen["all"] and seen["7d"] ~= seen["all"], "the test data should give the groups another change in each range")
    check(seen["1d"] ~= "-" and seen["1d"] == seen["today"] and seen["1d"] == seen["session"],
      "1d, Today and Session read the 24h change, not a dash: " .. tostring(seen["1d"]) .. " / " .. tostring(seen["today"]) .. " / " .. tostring(seen["session"]))
    local allC = mv.groupRows[1].change
    check(allC and groupRow("all").pct:GetText() == R.ChangeText(allC), "the row should show the change its data carries")
    if sel0 then mv:Select(sel0) end
    A.UI.SetRange(range0); A.UI.ChangedNow(); tickSeconds(0.3)
  end
  -- search inside a group is limited to it
  click(rowWhere(function(d) return d.id == gid end), "Raid prep (search)")
  mv.searchBox:SetText("a"); mv.searchBox:SetText("cloth"); tickSeconds(0.3)
  local inGroup = 0
  for _, r in ipairs(items()) do if Wt.GroupOf(sset, r.key) ~= gid then inGroup = inGroup + 1 end end
  check(inGroup == 0, "a search in a group listed items outside it")
  mv.searchBox:SetText(""); tickSeconds(0.2)

  -- rename and delete through the popups
  local renamed = 0
  local realRename, realDelete = Wt.Rename, Wt.Delete
  Wt.Rename = function(...) renamed = renamed + 1; return realRename(...) end
  local deleted = 0
  Wt.Delete = function(...) deleted = deleted + 1; return realDelete(...) end
  check(mv.buttons.rename:IsEnabled() and mv.buttons.delete:IsEnabled(), "Rename and Delete should work on a user group")
  click(mv.buttons.rename, "Rename button")
  check(shown.which == "AHLEDGER_RENAME_GROUP" and shown.data.id == gid, "Rename did not open its popup for the group")
  StaticPopupDialogs[shown.which].OnAccept(box("Raid gear"), shown.data)
  check(renamed == 1 and Wt.Find(sset, "Raid gear") == gid and not Wt.Find(sset, "Raid prep"), "rename did not go through A.Watch.Rename")
  tickSeconds(0.3)
  check(rowWhere(function(d) return d.id == gid and d.name == "Raid gear" end), "the group list should show the new name")
  click(mv.buttons.delete, "Delete button")
  check(shown.which == "AHLEDGER_DELETE_GROUP" and shown.data.id == gid, "Delete did not open its popup")
  StaticPopupDialogs[shown.which].OnAccept(nil, shown.data)
  check(deleted == 1 and not Wt.Find(sset, "Raid gear"), "delete did not go through A.Watch.Delete")
  check(Wt.GroupOf(sset, moveKey) == Wt.UNGROUPED, "the deleted group's item should land in Ungrouped")
  check(mv:Group() == "all" and sset.marketGroup == nil, "deleting the open group should return to All watched")
  tickSeconds(0.3); checkNoErrors("rename and delete")
  click(rowWhere(function(d) return d.id == Wt.UNGROUPED end), "Ungrouped row")
  check(not mv.buttons.rename:IsEnabled() and not mv.buttons.delete:IsEnabled(), "Ungrouped cannot be renamed or deleted")
  Wt.Rename, Wt.Delete, Wt.Create, StaticPopup_Show = realRename, realDelete, realCreate, realShow
  click(rowWhere(function(d) return d.id == "all" end), "All watched row (third)")
  tickSeconds(0.2)

  -- FAL-481: All watched and Ungrouped, then My groups (the player's), then Default groups (the addon's, made by Add to Watchlist)
  do
    local function names()
      local out = {}
      for _, d in ipairs(mv.groupRows) do out[#out + 1] = d.header and ("#" .. d.name) or d.name end
      return table.concat(out, "|")
    end
    local function headings() local n = 0; for _, d in ipairs(mv.groupRows) do if d.header then n = n + 1 end end; return n end
    local function headRow(name) return rowWhere(function(d) return d.header and d.name == name end) end
    check(#sset.watchGroups == 1 and headings() == 0 and headRow("My groups") == nil and headRow("Default groups") == nil,
      "with only Ungrouped the list should show no section heading: " .. names())
    local mine = Wt.Create(sset, "Targets mine")
    mv:Refresh(); tickSeconds(0.2)
    check(names() == "All watched|Ungrouped|#My groups|Targets mine", "a group the player made should sit under My groups: " .. names())
    check(headRow("Default groups") == nil, "without a default group there should be no Default groups heading")
    local herbs = Wt.Create(sset, "Herbs", "herb")
    Wt.Create(sset, "Mining", "ore")
    mv:Refresh(); tickSeconds(0.2)
    check(names() == "All watched|Ungrouped|#My groups|Targets mine|#Default groups|Herbs|Mining", "the groups Add to Watchlist makes should sit under Default groups, in stored order: " .. names())
    local head = headRow("My groups")
    check(head and head.head:GetText() == "MY GROUPS" and visibleTexts():find("DEFAULT GROUPS", 1, true), "the section headings should draw in capitals like the pane's other labels")
    local open = mv:Group()
    check(head and PG.clickFrame(head) ~= head and mv:Group() == open, "a section heading should not be a button")
    click(rowWhere(function(d) return d.id == herbs end), "Herbs default group row"); tickSeconds(0.2)
    check(mv:Group() == herbs and mv.buttons.rename:IsEnabled() and mv.buttons.delete:IsEnabled(), "a default group should open and allow Rename and Delete")
    -- a default group that is renamed stays under Default groups
    check(Wt.Rename(sset, herbs, "Herbs and flowers"), "renaming a default group failed")
    mv:Refresh(); tickSeconds(0.2)
    check(names() == "All watched|Ungrouped|#My groups|Targets mine|#Default groups|Herbs and flowers|Mining", "a renamed default group should stay under Default groups: " .. names())
    -- the shopping list menu works on a row of either section
    for _, id in ipairs({ mine, herbs }) do
      check(menuEntry(rightClickMenu(rowWhere(function(d) return d.id == id end), "group row " .. id), "Send to Auctionator list"),
        "the group row menu should work in both sections")
      PG.closeMenu()
    end
    for _, g in ipairs({ mine, herbs, Wt.Find(sset, "Mining") }) do Wt.Delete(sset, g) end
    mv:SetGroup("all"); tickSeconds(0.2)
    check(names() == "All watched|Ungrouped" and headRow("My groups") == nil and headRow("Default groups") == nil, "deleting the groups should drop their headings: " .. names())
    checkNoErrors("group sections")
  end

  -- Unwatch from the row menu
  local victim = items()[2]
  PG.clickFrame(rowWhere(function(d) return d == victim end), 2); tickSeconds(0.1)
  entries = {}
  for _, r in ipairs(PG.menu._rows) do if r:IsShown() then entries[#entries + 1] = r end end
  click(menuEntry(entries, "Unwatch"), "Unwatch"); tickSeconds(0.2)
  check(not Wt.GroupOf(sset, victim.key), "Unwatch left the item on a watchlist")
  check(#items() == total - 1, "the unwatched item should leave the list")
  A.Market.TogglePin(sset, victim.key, A.DB.Get(), time()); mv:Refresh()

  -- sort by a column: descending, ascending, then the list order back
  local function keys() local out = {}; for i, r in ipairs(items()) do out[i] = r.key end; return table.concat(out, ",") end
  local natural = keys()
  click(res.header.buttons.price, "Price header"); tickSeconds(0.2)
  local prev, ok = math.huge, true
  for _, r in ipairs(items()) do if (r.price or 0) > prev then ok = false end; prev = r.price or 0 end
  check(ok and mv.sortKey == "price" and not mv.sortAsc and sset.marketSort == "price", "Price should sort high to low")
  click(res.header.buttons.price, "Price header (again)"); tickSeconds(0.2)
  prev, ok = -1, true
  for _, r in ipairs(items()) do if (r.price or 0) < prev then ok = false end; prev = r.price or 0 end
  check(ok and mv.sortAsc, "Price should then sort low to high")
  click(res.header.buttons.price, "Price header (third)"); tickSeconds(0.2)
  check(mv.sortKey == nil and keys() == natural, "a third click should restore the list order")
  for _, key in ipairs({ "name", "change24", "change", "sold", "net", "ilvl", "normal", "vs", "listed" }) do
    if visible(res.header.buttons[key]) then
      click(res.header.buttons[key], key .. " header"); tickSeconds(0.1); checkNoErrors("sort " .. key)
      check(mv.sortKey == key, "the " .. key .. " header did not sort")
    end
  end
  click(res.header.buttons.name, "Item header (cycle)"); click(res.header.buttons.name, "Item header (cycle 2)")
  mv.sortKey = nil; mv:Refresh()

  -- category tree (FAL-448, FAL-481): the Filters tab lists the item classes under the filters, a class opens to its subclasses
  local all = #items()
  check(mv.buttons.category == nil and visibleButton("Category") == nil, "the pane should have no Category tab")
  click(mv.buttons.filters, "Filters tab (category)"); tickSeconds(0.2)
  check(mv.pane == "filters" and visible(mv.catList) and visible(mv.buttons.owned) and not visible(mv.groupList), "the Filters tab should show the category tree with the filters")
  do
    local clearR, treeR, paneR = rect(mv.buttons.clear), rect(mv.catList), rect(mv.filters)
    check(clearR and treeR and paneR and treeR[4] <= clearR[2] + 1 and treeR[2] >= paneR[2] - 1,
      "the category tree should sit under the filters and inside the pane")
  end
  check(mv.catRows[1].all and mv.catRows[1].name == "All Categories" and mv.catRows[2].name == "Trade goods", "the tree should start with All Categories and the classes")
  check(rowWhere(function(d) return d.sub ~= nil end) == nil, "the subclasses should stay closed until their class opens")
  click(rowWhere(function(d) return d.class == 0 and d.sub == nil end), "Consumables row"); tickSeconds(0.2)
  local cons = items()
  check(mv.cat == 0 and mv.sub == nil and sset.marketCat == 0 and sset.marketSub == nil, "the category was not saved")
  check(#cons < all and #cons > 0, "a category should narrow the list")
  for _, r in ipairs(cons) do check(A.Market.ItemFacts(r.itemID).class == 0, "a non-consumable passed the category filter: " .. tostring(r.key)) end
  check(mv.buttons.filters:GetText() == "Filters (1)", "the Filters tab should count the category pick, got " .. tostring(mv.buttons.filters:GetText()))
  check(rowWhere(function(d) return d.class == 0 and d.sub == 1 end), "picking Consumables should open its subclasses")
  click(rowWhere(function(d) return d.class == 0 and d.sub == nil end).expand, "Consumables expander"); tickSeconds(0.1)
  check(rowWhere(function(d) return d.class == 0 and d.sub ~= nil end) == nil and mv.cat == 0, "the expander should close the subclasses and keep the pick")
  click(rowWhere(function(d) return d.class == 7 and d.sub == nil end), "Trade goods row"); tickSeconds(0.2)
  local goods = items()
  check(mv.cat == 7 and #goods > 0 and #goods < all, "Trade goods should narrow the list")
  local cloth = rowWhere(function(d) return d.class == 7 and d.sub == 5 end)
  check(cloth and textOf(cloth.name) == "Cloth", "picking Trade goods should open its subclasses")
  click(cloth, "Cloth row"); tickSeconds(0.2)
  local cloths = items()
  check(mv.cat == 7 and mv.sub == 5 and sset.marketCat == 7 and sset.marketSub == 5, "the subclass was not saved")
  check(#cloths > 0 and #cloths < #goods, "a subclass should narrow the class")
  for _, r in ipairs(cloths) do check(A.Market.ItemFacts(r.itemID).sub == 5, "a non-cloth item passed the subclass filter: " .. tostring(r.key)) end
  click(rowWhere(function(d) return d.class == 7 and d.sub == nil end).expand, "Trade goods expander"); tickSeconds(0.1)
  check(rowWhere(function(d) return d.class == 7 and d.sub ~= nil end) == nil and mv.sub == 5, "the expander should close the subclasses and keep the pick")
  click(rowWhere(function(d) return d.all end), "All Categories row"); tickSeconds(0.2)
  check(mv.cat == nil and mv.sub == nil and sset.marketCat == nil and sset.marketSub == nil and #items() == all, "All Categories should clear the pick")
  mv:SetFilter("cat", 0)
  check(mv.cat == 0 and mv.sub == nil, "SetFilter cat should still pick a class")
  mv:SetFilter("cat", nil)
  -- Clear filters also clears the category: with only a category picked it is enabled, and a click brings All Categories back
  do
    click(rowWhere(function(d) return d.class == 0 and d.sub == nil end), "Consumables row (Clear filters)"); tickSeconds(0.2)
    check(mv:FilterCount() == 0 and mv.cat == 0 and mv.buttons.clear:IsEnabled(), "Clear filters should be enabled with only a category picked")
    click(mv.buttons.clear, "Clear filters (category only)"); tickSeconds(0.2)
    check(mv.cat == nil and mv.sub == nil and sset.marketCat == nil and sset.marketSub == nil and #items() == all, "Clear filters should clear the category")
    check(mv.buttons.filters:GetText() == "Filters" and not mv.buttons.clear:IsEnabled(), "the count should be gone and Clear filters disabled, got " .. tostring(mv.buttons.filters:GetText()))
  end

  -- the Filters tab: owned and sold before
  click(mv.buttons.filters, "Filters tab"); tickSeconds(0.2)
  check(mv.pane == "filters" and visible(mv.buttons.owned) and visible(mv.catList) and not visible(mv.groupList), "the Filters tab should show the filters and the category tree")
  click(mv.buttons.sold, "Sold before check"); tickSeconds(0.2)
  check(mv.fSold and sset.marketSold == true, "Sold before was not saved")
  check(mv.buttons.filters:GetText() == "Filters (1)", "the Filters tab should count the filter, got " .. tostring(mv.buttons.filters:GetText()))
  local sbl = A.ItemStats.SoldLostByItem(A.DB.Get(), nil)
  for _, r in ipairs(items()) do check(sbl.sold(r.itemID, r.name) > 0, "Sold before listed an item never sold: " .. tostring(r.key)) end
  click(mv.buttons.sold, "Sold before check (off)")
  click(mv.buttons.owned, "Owned check"); tickSeconds(0.2); checkNoErrors("owned filter")
  check(mv.fOwned and sset.marketOwned == true, "Owned was not saved")
  click(mv.buttons.owned, "Owned check (off)"); tickSeconds(0.2)
  check(#items() == all, "turning the filters off should restore the list")
  click(mv.buttons.groups, "Groups tab"); tickSeconds(0.1)
  check(mv.pane == "groups" and visible(mv.groupList), "the Groups tab should bring the groups back")

  -- FAL-448: the Filters tab narrows the results by item level, required level, quality, usable and exact name
  do
    local F = A.Market.ItemFacts
    click(mv.buttons.filters, "Filters tab (search filters)"); tickSeconds(0.2)
    local function typeInto(b, text, what)
      b:SetText("")
      click(b.edit, what)
      for ch in text:gmatch(".") do PG.char(ch) end
      tickSeconds(0.7); checkNoErrors(what)
      b.edit:ClearFocus()
    end
    mv.searchBox:SetText("of the"); tickSeconds(0.3)
    local base = items()
    check(#base >= 6, "the gear search lists too few items to test the filters: " .. #base)
    typeInto(mv.boxes.ilvlMin, "40", "item level at least")
    check(mv.fIlvlMin == 40 and sset.marketIlvlMin == 40, "the item level floor was not saved")
    local hi = items()
    check(#hi > 0 and #hi < #base, "an item level floor should narrow the list, " .. #hi .. " of " .. #base)
    for _, r in ipairs(hi) do check((r.ilvl or 0) >= 40, "item level " .. tostring(r.ilvl) .. " passed the floor of 40: " .. tostring(r.key)) end
    check(visible(mv.boxes.ilvlMin) and visible(mv.boxes.ilvlMax), "the item level boxes are hidden")
    typeInto(mv.boxes.ilvlMax, "50", "item level at most")
    for _, r in ipairs(items()) do check(r.ilvl and r.ilvl >= 40 and r.ilvl <= 50, "item level " .. tostring(r.ilvl) .. " passed 40-50: " .. tostring(r.key)) end
    check(mv.buttons.filters:GetText() == "Filters (1)", "a range counts once, got " .. tostring(mv.buttons.filters:GetText()))
    typeInto(mv.boxes.ilvlMax, "x", "item level at most (not a number)")
    check(mv.fIlvlMax == nil, "text that is no number should leave the filter off")
    mv.boxes.ilvlMin:SetText(""); tickSeconds(0.2)
    check(mv.fIlvlMin == nil and sset.marketIlvlMin == nil and #items() == #base, "clearing the box should restore the list")
    typeInto(mv.boxes.reqMin, "30", "required level at least")
    check(mv.fReqMin == 30 and #items() > 0 and #items() < #base, "a required level floor should narrow the list")
    for _, r in ipairs(items()) do check(F(r.itemID).req >= 30, "required level " .. tostring(F(r.itemID).req) .. " passed the floor of 30") end
    mv.boxes.reqMin:SetText(""); tickSeconds(0.2)
    check(#items() == #base, "clearing the required level should restore the list")

    local q = F(base[1].itemID).quality
    local qe = openMenu(mv.buttons.quality, "Quality dropdown")
    click(menuEntry(qe, R.QualityName(q)), "quality " .. q); tickSeconds(0.2)
    check(mv.fQuality == q and sset.marketQuality == q, "the quality was not saved")
    check(#items() > 0 and mv.buttons.quality:GetText() == R.QualityName(q), "the quality button should name the pick")
    for _, r in ipairs(items()) do check(F(r.itemID).quality == q, "another quality passed the filter: " .. tostring(r.key)) end
    qe = openMenu(mv.buttons.quality, "Quality dropdown (Poor)")
    click(menuEntry(qe, R.QualityName(0)), "quality Poor"); tickSeconds(0.2)
    check(#items() == 0 and visibleTexts():find("Filters: ", 1, true) and visibleTexts():find(R.QualityName(0), 1, true), "an empty list should name the quality filter")
    click(mv.buttons.clear, "Clear filters"); tickSeconds(0.2)
    check(mv.fQuality == nil and sset.marketQuality == nil and #items() == #base, "Clear filters should remove the quality filter")

    -- Usable: the level and the class of the character that plays (the mock is a level 60 warrior)
    mv.searchBox:SetText("plate"); tickSeconds(0.3)
    local plate = #items()
    check(plate >= 1, "no plate item in the mock to test Usable")
    local realClass, realLevel = UnitClass, UnitLevel
    UnitClass = function() return "Mage", "MAGE", 8 end
    click(mv.buttons.usable, "Usable check"); tickSeconds(0.2)
    check(mv.fUsable and sset.marketUsable == true and #items() == 0, "a mage cannot wear plate: " .. #items() .. " left")
    UnitClass = function() return "Warrior", "WARRIOR", 1 end
    res:Invalidate(); mv:Refresh(); tickSeconds(0.2)
    check(#items() == plate, "a warrior of level 60 can use the plate")
    UnitLevel = function() return 10 end
    res:Invalidate(); mv:Refresh(); tickSeconds(0.2)
    check(#items() == 0, "a level 10 character cannot use level 48 plate")
    UnitClass, UnitLevel = realClass, realLevel
    click(mv.buttons.usable, "Usable check (off)"); tickSeconds(0.2)
    check(#items() == plate and not mv.fUsable, "turning Usable off should restore the list")

    -- Exact name: with a search, only the item that is called like it
    mv.searchBox:SetText("Linen Cloth"); tickSeconds(0.3)
    local loose = #items()
    click(mv.buttons.exact, "Exact name check"); tickSeconds(0.2)
    check(mv.fExact and sset.marketExact == true and #items() == 1 and items()[1].itemID == 2589, "Exact name should leave only Linen Cloth, got " .. #items())
    click(mv.buttons.exact, "Exact name check (off)"); tickSeconds(0.2)
    check(#items() == loose, "turning Exact name off should restore the search")
    mv.searchBox:SetText(""); tickSeconds(0.3)

    -- Items the client has not loaded: a filter that needs the item holds it back and shows it once it arrives, even on a
    -- later event than the first; an item the category already drops is never asked for
    do
      local D, id = PG.data, 4700001
      local asked, late = {}, true
      local real = { name = C_Item.GetItemNameByID, instant = C_Item.GetItemInfoInstant, info = C_Item.GetItemInfo, load = C_Item.RequestLoadItemDataByID }
      C_Item.GetItemNameByID = function(x) if x == id then return "Zorbstone Blade" end return real.name(x) end
      C_Item.GetItemInfoInstant = function(x, ...) if x == id then return id, nil, nil, nil, 1, 2, 7 end return real.instant(x, ...) end
      C_Item.GetItemInfo = function(x, ...)
        if x == id then
          if late then return nil end
          return "Zorbstone Blade", nil, 4, 30, 10, nil, nil, nil, nil, nil, nil, 2, 7
        end
        return real.info(x, ...)
      end
      C_Item.RequestLoadItemDataByID = function(x, ...) asked[#asked + 1] = x; return real.load(x, ...) end
      D.hist[tostring(id)], D.cur[tostring(id)] = D.hist["2589"], D.cur["2589"]
      Auctionator.Database.db[tostring(id)] = { m = D.cur["2589"] }
      A.History.Bump()
      mv.searchBox:SetText("Zorbstone"); tickSeconds(0.4)
      check(#items() == 1, "the search should find the new item, got " .. #items())
      check(res.pending == 0 and res.pendingIDs[id] == true, "a shown row waiting for its item is awaited, not held back")
      asked = {} -- what the list showing the item asked for before is no matter here
      mv:SetCategory(4, nil); mv:SetFilter("fQuality", 4); tickSeconds(0.3)
      check(#items() == 0 and res.pending == 0 and not res.pendingIDs[id], "an armor filter drops a weapon without waiting for it")
      local askedFor = 0
      for _, x in ipairs(asked) do if x == id then askedFor = askedFor + 1 end end
      check(askedFor == 0, "an item the category drops should not be asked for, asked " .. askedFor .. " times")
      mv:SetCategory(2, nil); tickSeconds(0.3)
      check(#items() == 0 and res.pending == 1 and res.pendingIDs[id], "a weapon that has not loaded waits for its quality")
      check(visibleTexts():find("Details loading.", 1, true), "the empty list should say the details are loading")
      PG.fireEvent("GET_ITEM_INFO_RECEIVED", 2589, true); tickSeconds(0.75)
      check(#items() == 0 and res.pendingIDs[id], "another item arriving leaves the waiting item waiting")
      late = false
      PG.fireEvent("GET_ITEM_INFO_RECEIVED", id, true); tickSeconds(0.75)
      check(#items() == 1 and items()[1].itemID == id, "the item should show when it arrives on a later event, got " .. #items())
      check(res.pending == 0, "nothing waits any more")
      C_Item.GetItemNameByID, C_Item.GetItemInfoInstant, C_Item.GetItemInfo, C_Item.RequestLoadItemDataByID = real.name, real.instant, real.info, real.load
      D.hist[tostring(id)], D.cur[tostring(id)], Auctionator.Database.db[tostring(id)] = nil, nil, nil
      A.History.Bump()
      click(mv.buttons.clear, "Clear filters (late item)"); mv:SetCategory(nil, nil)
      mv.searchBox:SetText(""); tickSeconds(0.3)
    end

    -- the character's level is part of what the list was built from: a level-up with Usable on builds it again
    do
      mv.searchBox:SetText("plate"); tickSeconds(0.3)
      click(mv.buttons.usable, "Usable check (level up)"); tickSeconds(0.2)
      local before = #items()
      local realLevel = UnitLevel
      UnitLevel = function() return 10 end
      mv:Refresh(); tickSeconds(0.2)
      check(before >= 1 and #items() == 0, "a level 10 character cannot use the plate, and the list follows the level without a manual rebuild")
      UnitLevel = realLevel
      mv:Refresh(); tickSeconds(0.2)
      check(#items() == before, "back at the old level the plate is usable again")
      click(mv.buttons.usable, "Usable check (level up, off)"); tickSeconds(0.2)
      mv.searchBox:SetText(""); tickSeconds(0.3)
    end

    -- Clear filters removes them all
    mv:SetFilter("fQuality", 2, true); mv:SetFilter("fReqMin", 5, true); mv:SetFilter("fUsable", true, true); mv:SetFilter("fSold", true)
    check(mv.buttons.filters:GetText() == "Filters (4)", "the Filters tab should count four filters, got " .. tostring(mv.buttons.filters:GetText()))
    click(mv.buttons.clear, "Clear filters (all)"); tickSeconds(0.2)
    check(mv:FilterCount() == 0 and sset.marketQuality == nil and sset.marketReqMin == nil and sset.marketUsable == nil and sset.marketSold == nil, "Clear filters should remove every filter and its saved value")
    check(mv.boxes.reqMin:GetText() == "", "Clear filters should empty the boxes")
    click(mv.buttons.groups, "Groups tab (after the filters)"); tickSeconds(0.1)
  end

  -- FAL-448: the new columns: item level, normal price, price against normal, listed
  do
    -- the normal price is only worked out for rows that draw it (or a sort reads it): a window too small for the columns does not
    local w0s, h0s = win:GetSize()
    local hiddenAt
    for _, sz in ipairs({ { w0s, h0s }, { 820, 470 }, { 700, 440 } }) do
      win:SetSize(sz[1], sz[2]); tickSeconds(0.4)
      if not (res.pos.normal or res.pos.vs) then hiddenAt = sz; break end
    end
    check(hiddenAt, "a small window should leave out the Normal and vs Normal columns")
    res:Invalidate(); mv:Refresh(); tickSeconds(0.2)
    local worked = 0
    for _, r in ipairs(items()) do if r.valued then worked = worked + 1 end end
    check(#items() > 0 and worked == 0, "no normal price should be worked out while its columns are left out, got " .. worked)
    win:SetSize(1500, 700); tickSeconds(0.4)
    local drawn = rowWhere(function(d) return d.kind == "item" end)
    check(drawn and drawn.data.valued == true, "a window wide enough for the columns should work the normal price out for the rows it draws")
    win:SetSize(w0s, h0s); tickSeconds(0.3)
    local withVs, shown = 0, nil
    for _, r in ipairs(items()) do
      res.EnsureValue(r)
      if r.normal and r.price then
        withVs = withVs + 1
        check(math.abs(r.vs - (r.price / r.normal - 1) * 100) < 1e-6, "vs normal is not the price against the normal price: " .. tostring(r.key))
        shown = shown or r
      else
        check(r.vs == nil, "a row without a normal price has a vs normal: " .. tostring(r.key))
      end
      check(r.listed == nil or type(r.listed) == "number", "listed is no number: " .. tostring(r.key))
    end
    check(withVs >= 3, "too few rows with a normal price: " .. withVs)
    local w1, h1 = win:GetSize()
    win:SetSize(1500, 700); tickSeconds(0.4)
    check(visible(res.header.buttons.vs) and visible(res.header.buttons.sold), "the vs normal column is hidden in a wide window")
    local frame = shown and rowWhere(function(d) return d == shown end)
    check(frame and (textOf(frame.vs) or ""):find("%%") and textOf(frame.normal) ~= "", "a row should draw its vs normal as a percent")
    click(res.header.buttons.vs, "vs normal header"); tickSeconds(0.2)
    local prev, ok = math.huge, true
    for _, r in ipairs(items()) do if r.vs then if r.vs > prev + 1e-9 then ok = false end; prev = r.vs end end
    check(ok and mv.sortKey == "vs" and not mv.sortAsc, "vs normal should sort high to low")
    mv.sortKey = nil; sset.marketSort = nil; mv:Refresh()
    win:SetSize(w1, h1); tickSeconds(0.4)
  end

  -- FAL-449: a row with other gear versions has a [+] that lists them under it
  do
    local D = PG.data
    local base, extra = "gr:15811:10", { "gr:15811:11", "gr:15811:12", "g:15811:55" }
    local db, now = A.DB.Get(), time()
    for i, k in ipairs(extra) do
      D.hist[k], D.cur[k] = D.hist[base], D.cur[base] + 1000 * i
      Auctionator.Database.db[k] = { m = D.cur[k] }
    end
    A.History.Bump()
    check(#A.Market.VariantMap()[15811] == 4 and A.Market.VariantMap()[99] == nil, "the item should have 4 versions and an item with none no list")
    local gid = Wt.Create(sset, "Gear versions")
    Wt.Add(sset, base, gid)
    mv:SetGroup(gid); tickSeconds(0.3)
    local rows = items()
    check(#rows == 1 and rows[1].key == base and rows[1].nVariants == 3, "the pinned version should know its 3 siblings")
    local parent = rowWhere(function(d) return d.key == base end)
    check(parent and visible(parent.expand) and textOf(parent.expand.fs) == "+", "the row should offer a [+]")
    check(parent.expand:GetRight() <= parent.icon:GetLeft() + 1, "the [+] should sit left of the icon")
    click(parent.expand, "[+] of the pinned version"); tickSeconds(0.3); checkNoErrors("expand variants")
    rows = items()
    local want = { base, "g:15811:55", "gr:15811:11", "gr:15811:12" }
    local got = {}
    for i, r in ipairs(rows) do got[i] = r.key end
    check(table.concat(got, " ") == table.concat(want, " "), "the versions should follow the item: " .. table.concat(got, " "))
    for i = 2, #rows do
      check(rows[i].depth == 1 and rows[i].nVariants == nil and rows[i].price and rows[i].listed, "a version row needs a price and the units listed: " .. rows[i].key)
    end
    check(textOf(rowWhere(function(d) return d.key == base end).expand.fs) == "-", "an expanded row should offer a [-]")
    local child = rowWhere(function(d) return d.key == "gr:15811:11" end)
    check(child and not visible(child.expand), "a version row has nothing to expand")
    check(child.icon:GetLeft() > parent.icon:GetLeft() + 1, "a version row sits in from its item")
    check(textOf(child.name):find("variant 11", 1, true), "a version row names its version, got " .. tostring(textOf(child.name)))
    click(child, "a version row"); tickSeconds(0.3)
    check(mv.sel == "gr:15811:11", "a click on a version row should select it")
    click(rowWhere(function(d) return d.key == base end).expand, "[-] of the pinned version"); tickSeconds(0.3)
    check(#items() == 1, "[-] should hide the versions again")
    -- a suffix named in words is a version too, listed after the numbered ones
    local named = "gr:15811:of the Boar"
    D.hist[named], D.cur[named] = D.hist[base], D.cur[base] + 5000
    Auctionator.Database.db[named] = { m = D.cur[named] }
    A.History.Bump(); tickSeconds(0.3)
    click(rowWhere(function(d) return d.key == base end).expand, "[+] of the pinned version (named)"); tickSeconds(0.3)
    got = {}
    for i, r in ipairs(items()) do got[i] = r.key end
    check(table.concat(got, "|") == table.concat({ base, "g:15811:55", "gr:15811:11", "gr:15811:12", named }, "|"), "a suffix named in words should come last: " .. table.concat(got, "|"))
    local namedRow = rowWhere(function(d) return d.key == named end)
    check(namedRow and textOf(namedRow.name):find("variant of the Boar", 1, true), "a named suffix should name its version, got " .. tostring(namedRow and textOf(namedRow.name)))
    -- sorting while a row is open: the versions stay under their item, whichever way the list is sorted
    local oldGroup = Wt.GroupOf(sset, "2589") -- Add moves it out of its group: it goes back afterwards
    Wt.Add(sset, "2589", gid); mv:Refresh(); tickSeconds(0.3)
    for _, asc in ipairs({ true, false }) do
      mv.sortKey, mv.sortAsc = "price", asc; mv:Refresh(); tickSeconds(0.3)
      local at, tops = nil, 0
      for i, r in ipairs(res.rows) do
        if r.key == base then at = i end
        if r.kind == "item" and r.depth ~= 1 then tops = tops + 1 end
      end
      local under = {}
      for i = 1, 4 do local r = at and res.rows[at + i]; under[i] = r and r.depth == 1 and r.key or "?" end
      check(tops == 2 and table.concat(under, "|") == "g:15811:55|gr:15811:11|gr:15811:12|" .. named,
        "the versions should stay under their item when sorted by price " .. (asc and "up" or "down") .. ": " .. table.concat(under, "|"))
    end
    mv.sortKey = nil; sset.marketSort = nil; if oldGroup then Wt.Add(sset, "2589", oldGroup) else Wt.Remove(sset, "2589") end; mv:Refresh(); tickSeconds(0.3)
    click(rowWhere(function(d) return d.key == base end).expand, "[-] of the pinned version (named)"); tickSeconds(0.3)
    -- filters that drop every version keep the [+] and say why
    do
      Wt.Remove(sset, base); Wt.Add(sset, "g:15811:55", gid); res.expanded = {}; mv:Refresh(); tickSeconds(0.3)
      local itemIlvl = A.Market.ItemFacts(15811).ilvl
      check(itemIlvl and itemIlvl ~= 55, "the test needs an item level other than the version's 55")
      click(rowWhere(function(d) return d.key == "g:15811:55" end).expand, "[+] of the level version"); tickSeconds(0.3)
      check(#items() == 5, "the level version should list its 4 siblings, got " .. #items())
      mv:SetFilter("fIlvlMin", 55); mv:SetFilter("fIlvlMax", 55); tickSeconds(0.3)
      check(#items() == 1 and items()[1].key == "g:15811:55", "the item level range should leave the version itself, got " .. #items())
      local opener = rowWhere(function(d) return d.key == "g:15811:55" end)
      check(opener and visible(opener.expand) and textOf(opener.expand.fs) == "-", "a row whose versions the filters drop keeps its [-]")
      check(visibleTexts():find("All versions hidden by the filters", 1, true), "the list should say the filters hide the versions")
      click(opener.expand, "[-] of the level version (filtered)"); tickSeconds(0.3)
      check(not visibleTexts():find("All versions hidden by the filters", 1, true), "closed, the row has no note under it")
      click(rowWhere(function(d) return d.key == "g:15811:55" end).expand, "[+] of the level version (filtered)"); tickSeconds(0.3)
      mv:SetFilter("fIlvlMin", nil); mv:SetFilter("fIlvlMax", nil); tickSeconds(0.3)
      check(#items() == 5 and not visibleTexts():find("All versions hidden by the filters", 1, true), "without the filter the versions are listed again, got " .. #items())
      click(rowWhere(function(d) return d.key == "g:15811:55" end).expand, "[-] of the level version"); tickSeconds(0.3)
      Wt.Remove(sset, "g:15811:55"); Wt.Add(sset, base, gid); res.expanded = {}
      D.hist[named], D.cur[named], Auctionator.Database.db[named] = nil, nil, nil
      A.History.Bump(); mv:Refresh(); tickSeconds(0.3)
    end
    -- more versions than fit: 30 rows and a note with the rest
    local many = {}
    for i = 1, 32 do
      local k = "g:15811:" .. (100 + i)
      many[i] = k
      D.hist[k], D.cur[k] = D.hist[base], D.cur[base] + 2000 + i
      Auctionator.Database.db[k] = { m = D.cur[k] }
    end
    A.History.Bump(); mv.sel = nil; tickSeconds(0.3)
    click(rowWhere(function(d) return d.key == base end).expand, "[+] of the pinned version (many)"); tickSeconds(0.3)
    local noteText
    for _, r in ipairs(res.rows) do if r.kind == "note" and r.text:find("Not listed", 1, true) then noteText = r.text end end
    check(#items() == 31 and noteText == "Not listed: 5 more", "35 versions should list 30 and say 5 are not listed, got " .. #items() .. " rows and " .. tostring(noteText))
    click(rowWhere(function(d) return d.key == base end).expand, "[-] of the pinned version (many)"); tickSeconds(0.3)
    for _, k in ipairs(many) do D.hist[k], D.cur[k], Auctionator.Database.db[k] = nil, nil, nil end
    A.History.Bump(); tickSeconds(0.3)
    -- a search that lists every version as a row of its own has nothing to open under them
    mv:SetGroup("all"); mv.searchBox:SetText("Imperial Plate Boots"); tickSeconds(0.4)
    local seen, dup = {}, nil
    for _, r in ipairs(items()) do
      if seen[r.key] then dup = r.key end
      seen[r.key] = true
    end
    check(#items() == 4 and dup == nil, "the search should list the 4 versions once each, got " .. #items())
    for _, r in ipairs(items()) do check(r.nVariants == nil, "a version the list shows already has no [+]: " .. r.key) end
    check(rowWhere(function(d) return d.key == "gr:15811:10" end) and not visible(rowWhere(function(d) return d.key == "gr:15811:10" end).expand), "no [+] is drawn when every version is a row already")
    -- a search for one version offers the other three, and they are not listed twice once opened
    Wt.Remove(sset, base); Wt.Add(sset, "gr:15811:11", gid); mv:SetGroup(gid); tickSeconds(0.3)
    mv.searchBox:SetText("Imperial Plate Boots"); tickSeconds(0.4)
    local one = items()
    check(#one == 1 and one[1].key == "gr:15811:11" and one[1].nVariants == 3, "a search for one version should offer the other 3, got " .. #one)
    click(rowWhere(function(d) return d.key == "gr:15811:11" end).expand, "[+] in a search"); tickSeconds(0.3)
    seen, dup = {}, nil
    for _, r in ipairs(items()) do if seen[r.key] then dup = r.key end; seen[r.key] = true end
    check(#items() == 4 and dup == nil, "opened, the search lists each version once, got " .. #items() .. " rows, twice: " .. tostring(dup))
    mv.searchBox:SetText(""); tickSeconds(0.3)
    -- cleanup
    res.expanded = {}; res:Invalidate()
    Wt.Remove(sset, base); Wt.Remove(sset, "gr:15811:11"); Wt.Delete(sset, gid); mv:SetGroup("all")
    for _, k in ipairs(extra) do D.hist[k], D.cur[k], Auctionator.Database.db[k] = nil, nil, nil end
    A.History.Bump(); mv.sel = nil; reset()
    check(A.Market.VariantMap()[15811] == nil or #A.Market.VariantMap()[15811] == 1, "the versions are gone with their keys")
  end

  -- results are built once, not per frame: idle ticks, a selection change and a repeat refresh rebuild nothing
  do
    local builds, realBuild = 0, res.Build
    res.Build = function(...) builds = builds + 1; return realBuild(...) end
    tickSeconds(1.5); mv:Refresh(); mv:Refresh()
    local other = items()[3]
    mv:Select(other.key); tickSeconds(0.3)
    check(builds == 0, "the results were rebuilt " .. builds .. "x without a change")
    mv.searchBox:SetText("wool"); tickSeconds(0.3)
    check(builds >= 1, "a new query should rebuild the results")
    res.Build = realBuild
    mv.searchBox:SetText(""); tickSeconds(0.2)
  end

  -- an Auctionator scan (History.Stamp moves) updates the rows
  do
    local builds, realBuild = 0, res.Build
    res.Build = function(...) builds = builds + 1; return realBuild(...) end
    mv:Refresh(); local b0 = builds
    A.History.Bump(); mv:Refresh()
    check(builds == b0 + 1, "the Market rows were not rebuilt after the price data moved")
    res.Build = realBuild
  end

  -- Market off: clicking items says so once, not on every click
  do
    local told, realPrint = 0, A.Print
    A.Print = function() told = told + 1 end
    local realOn = A.Modules.On
    A.Modules.On = function(k) if k == "market" then return false end return realOn(k) end
    A.UI.OpenItem("2589"); A.UI.OpenItem("2589"); A.UI.PeekItem("2589")
    A.Modules.On = realOn
    A.Print = realPrint
    check(told == 1, "Market is off was printed " .. told .. "x for a burst of clicks")
  end

  -- keyboard: Up / Down move the selection, Enter opens it; never while an edit box has the keyboard or the
  -- mouse is elsewhere
  do
    local function key(k) mv.frame:GetScript("OnKeyDown")(mv.frame, k) end
    local cx, cy = mv.frame:GetCenter()
    PG.mouseMove(cx, PG.SH - cy)
    local list = items()
    mv:Select(list[1].key); tickSeconds(0.1)
    mv.keyIntent = false
    key("DOWN")
    check(mv.sel == list[1].key, "Down moved the selection with no click in the list")
    mv.keyIntent = true
    key("DOWN")
    check(mv.sel == list[2].key and sset.marketSel == list[2].key, "Down should select the next item, selected " .. tostring(mv.sel))
    key("DOWN"); key("UP")
    check(mv.sel == list[2].key, "Up should step back")
    for _ = 1, #list + 6 do key("UP") end
    check(mv.sel == list[1].key, "Up at the first item should stay on it, selected " .. tostring(mv.sel))
    for _ = 1, #list + 2 do key("DOWN") end
    check(mv.sel == list[#list].key, "Down at the last item should stay on it")
    tickSeconds(0.2); checkNoErrors("market keys")
    local f1 = rowWhere(function(d) return d.key == mv.sel end)
    check(f1 and f1:IsVisible() and (rect(f1)[2] >= rect(res.content)[2] - 1), "the keyboard selection should be scrolled into view")
    mv:Select(list[2].key)
    key("ENTER")
    check(mv.sel == list[2].key, "Enter should keep the selection open")
    -- typing: the page does not take the keys
    click(mv.searchBox.edit, "search box")
    key("DOWN")
    check(mv.sel == list[2].key, "Down moved the selection while the search box had the keyboard")
    -- Enter in the search box opens the first result and gives the keyboard back
    mv.searchBox:SetText("cloth"); tickSeconds(0.2)
    local firstHit
    for _, r in ipairs(items()) do firstHit = r.key; break end
    PG.key("Enter"); tickSeconds(0.1)
    check(firstHit and mv.sel == firstHit and PG.focus == nil, "Enter in the search box should open the first result and release the keyboard")
    mv.searchBox:SetText(""); tickSeconds(0.2)
    -- the mouse is somewhere else: the keys go to the game
    PG.mouseMove(2, 2)
    local before = mv.sel
    key("DOWN")
    check(mv.sel == before, "Down moved the selection with the mouse off the page")
    PG.mouseMove(cx, PG.SH - cy)
  end

  -- Shift-click on an item link (bags, chat) opens Market on it while the window is open
  do
    local link = "|cff1eff00|Hitem:2592::::::::60:::::|h[Wool Cloth]|h|r"
    local shift = false
    local realShift, realActive = IsShiftKeyDown, ChatEdit_GetActiveWindow
    IsShiftKeyDown = function() return shift end
    goTo("Ledger", "ledger"); mv:Select("2589")
    HandleModifiedItemClick(link)
    check(view.page == "ledger" and mv.sel == "2589", "a link click without Shift should not open Market")
    shift = true
    ChatEdit_GetActiveWindow = function() return {} end
    HandleModifiedItemClick(link)
    check(view.page == "ledger", "with a chat box open the link belongs to the chat")
    ChatEdit_GetActiveWindow = realActive
    local realFocus = GetCurrentKeyBoardFocus
    GetCurrentKeyBoardFocus = function() return {} end
    HandleModifiedItemClick(link)
    GetCurrentKeyBoardFocus = realFocus
    check(view.page == "ledger", "with an edit box focused the link belongs to the box")
    HandleModifiedItemClick("|cff71d5ff|Hspell:2550|h[Cooking]|h|r")
    check(view.page == "ledger", "a link that is not an item should not open Market")
    win:Hide()
    HandleModifiedItemClick(link)
    check(view.page == "ledger" and mv.sel == "2589", "a link click with the window closed should do nothing")
    win:Show()
    HandleModifiedItemClick(link); tickSeconds(0.3); checkNoErrors("link click")
    check(view.page == "market" and mv.sel == "2592", "Shift-click on an item link should open Market on it, page " .. tostring(view.page) .. " sel " .. tostring(mv.sel))
    HandleModifiedItemClick(nil)
    IsShiftKeyDown = realShift
  end

  -- An item box with focus takes a shift-click on one of our own rows (a Market result), and the row does nothing else; the
  -- same click with no item box focused still opens the row
  do
    local took = {}
    local realShift = IsShiftKeyDown
    IsShiftKeyDown = function() return PG.mods.shift end -- earlier blocks left a fixed answer here: the click's own modifiers count
    PG.focusStaysOnButton = true -- as in the client: a click on a row leaves the keyboard in the item box
    local eb = CreateFrame("EditBox", nil, UIParent)
    eb:SetSize(60, 20); eb:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 0, 0); eb:SetAutoFocus(false)
    A.UI.ItemBox(eb, function(id, link) took[#took + 1] = id end)
    goTo("Market", "market"); mv:SetGroup("all"); tickSeconds(0.4)
    local withID = {}
    for _, r in ipairs(items()) do if r.itemID then withID[#withID + 1] = r end end
    local first, second = withID[1], withID[2]
    check(first and second and first.itemID and second.itemID, "the Market list has no two item rows to click")
    if first and second then
      mv:Select(first.key); tickSeconds(0.2)
      local f2 = rowWhere(function(d) return d.key == second.key end)
      eb:SetFocus()
      shiftClick(f2, "Market row, item box focused"); tickSeconds(0.2)
      check(took[1] == second.itemID and mv.sel == first.key, "a shift-click on a Market row should fill the item box and leave the selection, got " .. tostring(took[1]) .. " sel " .. tostring(mv.sel))
      eb:ClearFocus()
      shiftClick(f2, "Market row, no item box focused"); tickSeconds(0.2)
      check(#took == 1 and mv.sel == second.key, "a shift-click on a Market row with no item box focused should open it, sel " .. tostring(mv.sel))
    end
    eb:Hide()
    PG.focusStaysOnButton = nil
    IsShiftKeyDown = realShift
  end

  -- Ledger mode: the same three panes, groups, filters and sort header; the selection survives the switch
  mv:Select(items()[1].key)
  local selBefore = mv.sel
  A.Mode.Set(false); goTo("Market", "market"); tickSeconds(0.3); checkNoErrors("market ledger mode")
  check(mv:Layout() == "wide" and visible(mv.filters) and visible(res.header), "Ledger mode should show the three panes")
  check(visible(res.frame) and visible(det.frame) and mv.searchBox:GetParent() == mv.filters, "Ledger mode lost a pane")
  check(mv.sel == selBefore, "the selection changed with the mode")
  check(visible(res.header.buttons.net), "Ledger mode should show the Net column")
  check(rowWhere(function(d) return d.id == Wt.UNGROUPED end), "Ledger mode should list the watch groups")
  check(#items() == total, "Ledger mode lists the watchlist")
  do
    PG.clickFrame(rowWhere(function(d) return d.kind == "item" end), 2); tickSeconds(0.1)
    local entries = {}
    for _, r in ipairs(PG.menu._rows) do if r:IsShown() then entries[#entries + 1] = r end end
    check(menuEntry(entries, "Move to group") or menuEntry(entries, "Pin to group"), "Ledger mode row menu lacks Move to group")
    PG.menu:Hide()
  end
  sset.marketGroup = nil
  -- the Ledger page search opens Market on the first match in both modes
  for _, mode in ipairs({ false, true }) do
    A.Mode.Set(mode); tickSeconds(0.2)
    if mode then PG.slash("/fal ledger") else goTo("Ledger", "ledger") end
    local lp = view.pages.ledger
    click(lp.searchBox.edit, "ledger search box")
    for ch in ("Linen"):gmatch(".") do PG.char(ch) end
    PG.key("Enter"); tickSeconds(0.4); checkNoErrors("ledger search to market")
    check(view.page == "market" and mv.sel == "2589" and mv.query == "Linen", "the Ledger search did not open Market on Linen Cloth (pro=" .. tostring(mode) .. ")")
    reset()
  end
  mv:Select(selBefore)

  -- AHL-222: every listed item has stored scans, so the footer's Sell chance cell carries the speed and its
  -- confidence through every size below
  local SDf = A.ScanDiff
  do
    local dbS, house, rings = A.DB.Get(), SDf.House("faction"), {}
    local now = time()
    for i, it in ipairs(items()) do
      local id = it.itemID or tonumber(it.key)
      if id then
        local r, q = {}, 1000
        for k = 0, 8 do r[#r + 1] = { now - (8 - k) * 3600, q, 100 + k }; q = q * (1 - 0.05 * i) end
        rings[id] = r
      end
    end
    dbS.scanDiff = { [house] = rings }
    SDf.version = SDf.version + 1
    A.ItemStats.Invalidate(); mv:Select(items()[1].key); tickSeconds(0.3)
    check(visibleTexts():find("(inferred, ", 1, true), "Market footer lacks the scan speed with its confidence")
    mv:Select(selBefore)
  end

  -- no overlaps at the default size and at 820x470 with text 15, Stone and Terminal, both modes
  local function regions()
    local rs = { mv.filters, res.frame, det.frame }
    return rs
  end
  local function noOverlap(list, where)
    local rs = {}
    for _, fr in ipairs(list) do
      if visible(fr) then rs[#rs + 1] = { f = fr, r = rect(fr) } end
    end
    for i = 1, #rs do for j = i + 1, #rs do
      check(not (rs[i].r and rs[j].r and overlaps(rs[i].r, rs[j].r)), "market " .. where .. ": " .. boxName(rs[i].f) .. " overlaps " .. boxName(rs[j].f))
    end end
    return rs
  end
  local function checkPage(where)
    local page = rect(mv.frame)
    local panes = noOverlap(regions(), where .. " panes")
    for _, p in ipairs(panes) do check(p.r and inside(p.r, page, 2), "market " .. where .. ": " .. boxName(p.f) .. " leaves the page") end
    local function group(name, list, within)
      local rs = noOverlap(list, where .. " " .. name)
      local box = rect(within)
      for _, p in ipairs(rs) do check(p.r and box and inside(p.r, box, 2), "market " .. where .. ": " .. boxName(p.f) .. " leaves the " .. name) end
    end
    if mv:Layout() == "wide" then
      -- every view of the pane: its controls stay inside it and apart
      for _, pane in ipairs({ "groups", "filters" }) do
        mv:SetPane(pane); tickSeconds(0.2)
        local l = { mv.searchBox, mv.buttons.groups, mv.buttons.filters }
        if pane == "groups" then
          for _, b in ipairs({ mv.groupList, mv.buttons.new, mv.buttons.rename, mv.buttons.delete }) do l[#l + 1] = b end
        else
          for _, b in ipairs({ mv.buttons.quality, mv.boxes.reqMin, mv.boxes.reqMax, mv.boxes.ilvlMin, mv.boxes.ilvlMax, mv.buttons.usable,
            mv.buttons.exact, mv.buttons.owned, mv.buttons.sold, mv.buttons.clear, mv.catList }) do l[#l + 1] = b end
        end
        group("filters pane (" .. pane .. ")", l, mv.filters)
      end
      mv:SetPane("groups")
    else
      group("results strip", { mv.searchBox, mv.filtersButton }, res.frame)
    end
    local hb = {}
    for _, c in ipairs({ "name", "ilvl", "price", "normal", "vs", "listed", "change24", "change", "sold", "net" }) do hb[#hb + 1] = res.header.buttons[c] end
    group("sort header", hb, res.frame)
    -- the Hist / Mkt tags on the chart's right axis keep a text line apart
    local _, fsize = Sk.Fonts.label:GetFont()
    local sel0 = mv.sel
    for i = 1, 5 do
      local it = items()[i]
      if it then
        mv:Select(it.key)
        local hist, mkt
        for _, r in ipairs({ det.chart.canvas:GetRegions() }) do
          local txt = r._cname == "FontString" and r:IsShown() and r:GetText()
          if txt and txt:find("^Hist") then hist = select(2, r:GetCenter()) end
          if txt and txt:find("^Mkt") then mkt = select(2, r:GetCenter()) end
        end
        check(not (hist and mkt) or math.abs(hist - mkt) >= math.ceil(fsize) + 1, "market " .. where .. ": the Hist and Mkt tags crowd each other on " .. tostring(it.key))
      end
    end
    mv:Select(sel0)
    local dl = { det.modeButton, det.pinButton, det.footer }
    for _, b in pairs(det.toggles) do dl[#dl + 1] = b end
    group("detail pane", dl, det.frame)
  end
  Sk.ApplyTextSize(0)
  for _, skin in ipairs({ "stone", "terminal" }) do
    Sk.SetTheme(skin)
    for _, pro in ipairs({ true, false }) do
      A.Mode.Set(pro); goTo("Market", "market"); win:SetSize(w0, h0); tickSeconds(0.4); checkNoErrors("market " .. skin)
      check(visible(det.footer), "no footer")
      checkPage(skin .. " default " .. (pro and "pro" or "ledger"))
    end
  end
  Sk.ApplyTextSize(3)
  for _, skin in ipairs({ "stone", "terminal" }) do
    Sk.SetTheme(skin)
    for _, pro in ipairs({ true, false }) do
      A.Mode.Set(pro); goTo("Market", "market"); win:SetSize(820, 470); tickSeconds(0.4); checkNoErrors("market narrow " .. skin)
      local where = skin .. " 820x470 text 15 " .. (pro and "pro" or "ledger")
      check(mv:Layout() == "narrow", where .. ": layout " .. tostring(mv:Layout()))
      do
        check(not visible(mv.filters) and visible(mv.filtersButton), where .. ": the filters should fold into the Filters button")
        -- the menu holds the groups, the category and the quick filters
        local fe = openMenu(mv.filtersButton, where .. " Filters menu")
        check(menuEntry(fe, "All watched (" .. total .. ")") and menuEntry(fe, "Ungrouped (0)") or menuEntry(fe, "Ungrouped (" .. #Wt.Items(sset, Wt.UNGROUPED) .. ")"), where .. ": the Filters menu lacks the groups")
        check(menuEntry(fe, "Consumables") and menuEntry(fe, "Owned") and menuEntry(fe, "Sold before") and menuEntry(fe, "New group..."), where .. ": the Filters menu lacks the filters")
        click(menuEntry(fe, "Ungrouped (" .. #Wt.Items(sset, Wt.UNGROUPED) .. ")") or menuEntry(fe, "Ungrouped (0)"), "Ungrouped in the Filters menu")
        check(mv:Group() == Wt.UNGROUPED and mv.filtersButton:GetText() == "Filters (1)", where .. ": a group chosen in the menu should count in the button")
        -- FAL-448: the menu also holds the subclasses, the quality, the level ranges, Usable and Exact name
        fe = openMenu(mv.filtersButton, where .. " Filters menu (category)")
        check(menuEntry(fe, "Quality") and menuEntry(fe, "Required level...") and menuEntry(fe, "Item level...") and menuEntry(fe, "Usable") and menuEntry(fe, "Exact name"), where .. ": the Filters menu lacks the new filters")
        click(menuEntry(fe, "Potion"), "Potion in the Filters menu"); tickSeconds(0.2)
        check(mv.cat == 0 and mv.sub == 1 and mv.filtersButton:GetText() == "Filters (2)", where .. ": a subclass chosen in the menu should count once, got " .. tostring(mv.filtersButton:GetText()))
        fe = openMenu(mv.filtersButton, where .. " Filters menu (quality)")
        click(menuEntry(fe, R.QualityName(2)), "quality in the Filters menu"); tickSeconds(0.2)
        check(mv.fQuality == 2 and mv.filtersButton:GetText() == "Filters (3)", where .. ": a quality chosen in the menu should count in the button")
        local popup, realShow = nil, StaticPopup_Show
        StaticPopup_Show = function(which, text, _, data) popup = { which = which, text = text, data = data } end
        fe = openMenu(mv.filtersButton, where .. " Filters menu (level)")
        click(menuEntry(fe, "Required level..."), "Required level in the Filters menu")
        check(popup and popup.which == "AHLEDGER_MARKET_RANGE" and popup.text:find("10-40", 1, true), where .. ": Required level... did not ask for a range")
        StaticPopupDialogs[popup.which].OnAccept({ editBox = { GetText = function() return "10-40" end } }, popup.data); tickSeconds(0.2)
        check(mv.fReqMin == 10 and mv.fReqMax == 40 and sset.marketReqMin == 10 and sset.marketReqMax == 40, where .. ": the range from the popup was not applied")
        StaticPopupDialogs[popup.which].OnAccept({ editBox = { GetText = function() return "" end } }, popup.data); tickSeconds(0.2)
        check(mv.fReqMin == nil and mv.fReqMax == nil, where .. ": an empty range should clear the filter")
        -- the popup starts with the range that is on now, and a range typed the wrong way round is the same range
        mv:SetBounds("fReqMin", "fReqMax", 10, 40); tickSeconds(0.1)
        fe = openMenu(mv.filtersButton, where .. " Filters menu (level again)")
        click(menuEntry(fe, "Required level..."), "Required level in the Filters menu (current)")
        check(popup.data.current == "10-40", where .. ": the popup should start with the current range, got " .. tostring(popup.data.current))
        local shownText
        StaticPopupDialogs[popup.which].OnShow({ editBox = { SetText = function(_, t) shownText = t end } }, popup.data)
        check(shownText == "10-40", where .. ": the popup's box should be filled with the current range, got " .. tostring(shownText))
        StaticPopupDialogs[popup.which].OnAccept({ editBox = { GetText = function() return "40-10" end } }, popup.data); tickSeconds(0.2)
        check(mv.fReqMin == 10 and mv.fReqMax == 40, where .. ": 40-10 should be the range 10 to 40")
        -- Clear filters is in the menu
        fe = openMenu(mv.filtersButton, where .. " Filters menu (clear)")
        click(menuEntry(fe, "Clear filters"), "Clear filters in the Filters menu"); tickSeconds(0.2)
        check(mv:FilterCount() == 0 and mv.fReqMin == nil and mv.fQuality == nil and sset.marketQuality == nil, where .. ": Clear filters in the menu should remove the filters")
        StaticPopup_Show = realShow
        reset()
      end
      check(#items() >= 1, where .. ": no results")
      checkPage(where)
    end
  end

  -- the three-pane layout at its smallest and with the largest text: the pane's views fit, the columns stay in the results
  Sk.ApplyTextSize(3)
  for _, skin in ipairs({ "stone", "terminal" }) do
    Sk.SetTheme(skin)
    A.Mode.Set(true); goTo("Market", "market")
    local W = 900
    repeat W = W + 10; win:SetSize(W, 498); tickSeconds(0.1) until mv:Layout() == "wide" or W >= 1100
    tickSeconds(0.4); checkNoErrors("market wide small " .. skin)
    local where = skin .. " " .. W .. "x498 text 15 wide"
    check(mv:Layout() == "wide", where .. ": layout " .. tostring(mv:Layout()))
    checkPage(where)
  end
  Sk.ApplyTextSize(0); Sk.SetTheme("stone"); win:SetSize(w0, h0)
  check(#items() >= 1, "no results after the small-window checks")
  Sk.ApplyTextSize(0); Sk.SetTheme("stone"); win:SetSize(w0, h0); A.Mode.Set(true); goTo("Market", "market")
  A.DB.Get().scanDiff = {}; SDf.version = SDf.version + 1; A.ItemStats.Invalidate()

  -- persistence across a rebuild: group, search and selection
  mv:SetGroup(Wt.UNGROUPED)
  mv.searchBox:SetText("cloth"); mv:Select("2592"); tickSeconds(0.3)
  check(sset.marketGroup == Wt.UNGROUPED and sset.marketQuery == "cloth" and sset.marketSel == "2592", "the group, search and selection are not saved")
  local v2 = A.UI.CreateLedgerView(UIParent, {})
  v2.frame:SetSize(900, 500); v2.frame:SetPoint("CENTER"); v2.frame:Show(); v2:SetPage("market"); tickSeconds(0.3)
  local m2 = v2.pages.market
  check(m2.query == "cloth" and m2.searchBox:GetText() == "cloth", "the search did not survive a rebuild")
  check(m2:Group() == Wt.UNGROUPED, "the group did not survive a rebuild")
  check(m2.sel == "2592", "the selection did not survive a rebuild")
  check(m2.results.rows and #m2.results.rows > 3, "the rebuilt page lists nothing")
  v2.frame:Hide(); table.remove(A.UI.views)
  mv:SetGroup("all"); mv.searchBox:SetText(""); tickSeconds(0.2)
  win:SetSize(w0, h0)
  goTo("Ledger", "ledger")
  A.Mode.Set(true)
end

-- Modules (Settings > Modules): each switch takes its tab or surface away live in both modes, a way in to a module that is
-- off prints one line and stays put, saved tabs fall back, and the section's notes say what a dependent loses.
do
  local M = A.Modules
  local sset = A.DB.Get().settings
  local function lines(fn)
    local n0 = #PG.chat
    fn()
    local out = {}
    for i = n0 + 1, #PG.chat do if not PG.chat[i]:find("|cffaaaaaa>", 1, true) then out[#out + 1] = PG.chat[i] end end -- the echoed command is not a reply
    return out
  end
  local function count(list, needle)
    local n = 0
    for _, l in ipairs(list) do if l:find(needle, 1, true) then n = n + 1 end end
    return n
  end
  local function offLine(label) return label .. " is off. Turn it on in Settings > Modules." end
  A.Mode.Set(true); tickSeconds(0.2)
  goTo("Plan", "goldmaking")

  -- every trading tab follows its module, and comes back
  local TRADE = { { "market", "market" }, { "bags", "bags" }, { "stats", "stats" }, { "sniper", "snipe" },
    { "crafts", "crafts" }, { "disenchant", "de" }, { "vendor", "vendor" }, { "crates", "crates" } }
  for _, t in ipairs(TRADE) do
    check(visible(view.tradeTabs[t[2]]), "trading tab " .. t[2] .. " should show with its module on")
    M.Set(t[1], false); tickSeconds(0.2)
    check(not visible(view.tradeTabs[t[2]]), "trading tab " .. t[2] .. " still shown with " .. t[1] .. " off")
    check(visible(view.tradeTabs.ledger) and visible(view.tradeTabs.plan), "Ledger and Plan are core: they stay with " .. t[1] .. " off")
    M.Set(t[1], true); tickSeconds(0.2)
    check(visible(view.tradeTabs[t[2]]), "trading tab " .. t[2] .. " did not return with " .. t[1] .. " on")
  end
  checkNoErrors("modules trading tabs")

  -- Ledger mode: the page tabs follow Farming, Market, Bags and Stats; Ledger and Activity stay
  A.Mode.Set(false); tickSeconds(0.2); goTo("Ledger", "ledger")
  for _, k in ipairs({ "farming", "market", "bags", "stats" }) do
    check(visible(view.tabs[k]), "nav tab " .. k .. " should show with its module on")
    M.Set(k, false); tickSeconds(0.2)
    check(not visible(view.tabs[k]), "nav tab " .. k .. " still shown with the module off")
    check(visible(view.tabs.ledger) and visible(view.tabs.activity), "Ledger and Activity stay with " .. k .. " off")
    local row = visibleButton(M.Label(k))
    check(row == nil, "a nav button named " .. k .. " is still drawn")
    M.Set(k, true); tickSeconds(0.2)
    check(visible(view.tabs[k]), "nav tab " .. k .. " did not return")
  end

  -- a way in to a page that is off: one chat line, the window stays where it is
  for _, k in ipairs({ "farming", "market", "bags", "stats" }) do
    M.Set(k, false)
    local label = M.Label(k)
    local out = lines(function() PG.slash("/fal " .. k); tickSeconds(0.1) end)
    check(count(out, offLine(label)) == 1 and #out == 1, "/fal " .. k .. " with the module off should print one line, got " .. #out .. ": " .. tostring(out[1]))
    check(view.page == "ledger", "/fal " .. k .. " with the module off moved the window to " .. tostring(view.page))
    out = lines(function() view:SetPage(k) end)
    check(count(out, offLine(label)) == 1 and view.page == "ledger", "SetPage(" .. k .. ") with the module off")
    M.Set(k, true)
    out = lines(function() PG.slash("/fal " .. k); tickSeconds(0.2) end)
    check(#out == 0 and view.page == k, "/fal " .. k .. " with the module on opens it quietly, page=" .. tostring(view.page))
    goTo("Ledger", "ledger")
  end
  do -- an item link, a Ledger search and a Home row all lead to Market
    M.Set("market", false)
    local out = lines(function() A.UI.OpenItem(2589); tickSeconds(0.1) end)
    check(count(out, offLine("Market")) == 1 and view.page == "ledger", "OpenItem with Market off prints one line and stays")
    local box = view.pages.ledger.searchBox
    check(not visible(box), "the Ledger page's search box should go with Market")
    M.Set("market", true); tickSeconds(0.2)
    check(visible(view.pages.ledger.searchBox), "the search box did not return")
  end
  do -- /fal sniper and the tool keys with Sniper off
    A.Mode.Set(true); tickSeconds(0.2)
    M.Set("sniper", false)
    view:SetPage("activity"); tickSeconds(0.2)
    local out = lines(function() PG.slash("/fal sniper"); tickSeconds(0.2) end)
    check(#out == 1 and count(out, offLine("Sniper")) == 1, "/fal sniper with Sniper off should print one line")
    check(view.page == "activity", "/fal sniper with Sniper off must leave the page unchanged")
    out = lines(function() AHLedger_SnipeScan(); AHLedger_SnipeBuy() end)
    check(#out == 0, "the Sniper keys are silent with Sniper off")
    M.Set("sniper", true)
    A.Mode.Set(false); tickSeconds(0.2)
  end
  do -- other commands
    M.Set("cooldowns", false)
    local out = lines(function() PG.slash("/fal cd") end)
    check(count(out, offLine("Profession cooldown alerts")) == 1, "/fal cd with the alerts off")
    M.Set("cooldowns", true)
    do -- /fal cd: nothing recorded vs everything ready
      local db0, saved = A.DB.Get(), A.DB.Get().cooldowns
      db0.cooldowns = nil
      out = lines(function() PG.slash("/fal cd") end)
      check(count(out, "no profession cooldowns recorded") == 1, "/fal cd with nothing recorded says so")
      db0.cooldowns = { ["Ann-Realm"] = { [18560] = { name = "Mooncloth", readyAt = time() - 5, len = 4 * 86400, idle = true } } }
      out = lines(function() PG.slash("/fal cd") end)
      check(count(out, "no profession cooldown is running") == 1 and count(out, "recorded") == 0, "/fal cd with every cooldown ready says nothing is running")
      db0.cooldowns = saved
    end
    M.Set("crafts", false)
    for _, c in ipairs({ "craftlist", "levelup" }) do
      out = lines(function() PG.slash("/fal " .. c) end)
      check(count(out, offLine("Crafts")) == 1, "/fal " .. c .. " with Crafts off")
    end
    -- Targets serve the Sniper too: /fal target works while either is on
    out = lines(function() PG.slash("/fal target") end)
    check(count(out, offLine("Crafts")) == 0 and #out > 0, "/fal target with Crafts off but the Sniper on should list the targets")
    M.Set("sniper", false)
    out = lines(function() PG.slash("/fal target") end)
    check(count(out, offLine("Crafts")) == 1, "/fal target with Crafts and the Sniper off")
    M.Set("sniper", true); M.Set("crafts", true)
  end

  -- the page that is open goes off: the window falls back at once
  goTo("Stats", "stats"); M.Set("stats", false); tickSeconds(0.3)
  check(view.page == "ledger" and win:IsShown(), "Stats off while open should fall back to the default page, got " .. tostring(view.page))
  M.Set("stats", true)
  A.Mode.Set(true); tickSeconds(0.2)
  view:SetTrade("market"); tickSeconds(0.2)
  check(view.page == "market", "could not open Market from the trading row")
  M.Set("market", false); tickSeconds(0.3)
  check(view.page == "ledger" and view.trade == "ledger", "Market off while open should land on the Ledger page, got " .. tostring(view.page) .. "/" .. tostring(view.trade))
  M.Set("market", true)
  view:SetTrade("crafts"); tickSeconds(0.2)
  check(view.trade == "crafts", "could not open Crafts")
  M.Set("crafts", false); tickSeconds(0.3)
  check(view.page == "ledger" and view.trade == "ledger" and A.UI.GoldMode(view.pages.goldmaking) == nil, "Crafts off while open should show the Ledger page")
  check(sset.goldTab == "crafts", "the saved tool is kept for when the module is switched on")
  M.Set("crafts", true); tickSeconds(0.3)
  check(A.UI.GoldMode(view.pages.goldmaking) == "crafts", "Crafts on again shows the saved tool")
  view:SetTrade("plan")

  -- The tools ribbon is Goblinomics only; module changes update its items and each link opens its tool.
  do
    local lp = view.pages.ledger
    local function cardKeys()
      local t = {}
      for _, r in ipairs(lp.ribbon.items) do if visible(r) and r.line then t[r.line.key] = r end end
      return t
    end
    view:SetTrade("ledger"); tickSeconds(0.3); checkNoErrors("tools card")
    check(view.page == "ledger" and visible(lp.ribbon.frame) and cardKeys().sniper, "Goblinomics Ledger should show the Sniper ribbon item")
    check(lp.ribbon.frame:GetTop() <= lp.tiles[1]:GetBottom() + 1, "the ribbon sits under the tiles")
    M.Set("sniper", false); tickSeconds(0.3)
    check(view.page == "ledger" and not cardKeys().sniper, "Sniper off should remove its line from the card live")
    M.Set("sniper", true); tickSeconds(0.3)
    check(cardKeys().sniper, "Sniper on should bring its line back")
    click(cardKeys().sniper, "Sniper card line"); tickSeconds(0.3)
    check(view.page == "goldmaking" and view.trade == "snipe", "the Sniper line should open the Sniper tool")
    M.Set("sniper", false); tickSeconds(0.3)
    check(view.page == "ledger" and view.trade == "ledger" and A.UI.GoldMode(view.pages.goldmaking) == nil, "Sniper off while open should show the Ledger page")
    M.Set("sniper", true); tickSeconds(0.3)
    for _, m in ipairs({ "sniper", "crafts", "disenchant", "vendor", "bags", "market", "mailexpiry" }) do M.Set(m, false) end
    tickSeconds(0.3)
    check(not visible(lp.ribbon.frame), "with every module off the ribbon hides")
    for _, m in ipairs({ "sniper", "crafts", "disenchant", "vendor", "bags", "market", "mailexpiry" }) do M.Set(m, true) end
    tickSeconds(0.3)
    A.Mode.Set(false); tickSeconds(0.3); goTo("Ledger", "ledger")
    check(not visible(lp.ribbon.frame), "Ledger mode never shows the ribbon")
    A.Mode.Set(true); tickSeconds(0.2)
    local realLines = A.ToolsCard.Lines
    A.ToolsCard.Lines = function()
      return {
        { key = "todo", label = "To do", text = "collect 1 mail" },
        { key = "de", label = "Disenchant", text = "1 worth more disenchanted", target = { page = "bags", arg = "de" } },
        { key = "vendor", label = "Vendor", text = "1 worth more to a vendor", target = { page = "bags", arg = "vendor" } },
      }
    end
    view:SetTrade("ledger"); tickSeconds(0.3)
    local mail = cardKeys().todo
    if mail then
      local x, y = mail:GetCenter()
      PG.mouseMove(x, PG.SH - y); tickSeconds(0.2)
      check(not mail.go:IsShown() and tipText():find("collect 1 mail", 1, true),
        "mail without a destination has a readable reminder but no link")
      PG.mouseMove(1, 1)
    else fail("mail reminder is missing from the ribbon") end
    for _, way in ipairs({ "de", "vendor" }) do
      click(cardKeys()[way], way .. " card line"); tickSeconds(0.3)
      check(view.page == "bags", way .. " card line opens Bags")
      for _, col in ipairs(view.pages.bags.columns.cols) do
        check(col.frame:IsShown() == (col.action == way), way .. " card line shows only the " .. way .. " column")
      end
      view:SetTrade("ledger"); tickSeconds(0.3)
    end
    A.ToolsCard.Lines = realLines
    view:SetTrade("bags"); tickSeconds(0.3)
    for _, col in ipairs(view.pages.bags.columns.cols) do
      check(col.frame:IsShown(), "the Bags tab shows all ways again")
    end
    view:SetTrade("ledger"); tickSeconds(0.3)
  end

  -- saved tabs that point at an off module fall back
  A.Mode.Set(false); tickSeconds(0.2)
  sset.defaultTab = "stats"; M.Set("stats", false)
  do
    local fresh = A.UI.CreateLedgerView(UIParent, {})
    check(fresh.page == "ledger", "a saved defaultTab on an off page should open the Ledger page, got " .. tostring(fresh.page))
    fresh.frame:Hide(); table.remove(A.UI.views)
  end
  M.Set("stats", true); sset.defaultTab = nil

  -- Settings > Modules: groups, switches, notes, live effect
  goTo("Ledger", "ledger")
  click(view.gear, "settings cog"); tickSeconds(0.3)
  local sp = view.pages.settings
  click(sp.rows.modules, "settings Modules"); tickSeconds(0.3)
  check(sp.section == "modules" and sset.settingsSection == "modules", "the Modules section did not open")
  local t = visibleTexts()
  for _, g in ipairs(M.GROUPS) do check(t:find(g.label, 1, true), "Modules is missing the heading " .. g.label) end
  for _, m in ipairs(M.LIST) do
    check(t:find(m.label, 1, true), "Modules is missing the switch " .. m.label)
    check(t:find((m.note:gsub("\n", "")), 1, true), "Modules is missing the note of " .. m.label)
  end
  check(not visibleButton("Activity") or visibleButton("Activity") == view.tabs.activity, "Activity is core, not a switch")
  check(sp.scroll:GetVerticalScrollRange() > 0, "the Modules section should scroll to reach its last switch")
  -- General and Alerts no longer hold the old switches
  click(sp.rows.general, "settings General"); tickSeconds(0.2)
  t = visibleTexts()
  check(not t:find("Ledger panel beside", 1, true) and not t:find("Minimap button", 1, true), "General still holds a switch that became a module")
  click(sp.rows.chat, "settings Chat & alerts"); tickSeconds(0.2)
  t = visibleTexts()
  check(not t:find("Warn about mail", 1, true) and not t:find("cooldown notice", 1, true), "Alerts still holds a switch that became a module")
  click(sp.rows.tooltips, "settings Tooltips"); tickSeconds(0.2)
  check(not visibleTexts():find("Show Ledger lines on item tooltips", 1, true), "Tooltips still holds its old on/off switch")
  click(sp.rows.modules, "settings Modules again"); tickSeconds(0.2)
  -- a switch: click the check; the nav, the note and the saved table follow
  click(visibleButton("Bags"), "Bags switch"); tickSeconds(0.3)
  check(M.On("bags") == false and sset.modules and sset.modules.bags == false, "the Bags switch did not turn the module off")
  check(not visible(view.tabs.bags), "the Bags tab should be gone at once")
  t = visibleTexts()
  check(t:find("Bags is off: no Bags tab", 1, true), "the Auction House panel's note should say it lost the Bags tab")
  check(t:find("AH panel: no Bags tab", 1, true), "the Bags note should say what the panel loses")
  click(visibleButton("Bags"), "Bags switch again"); tickSeconds(0.3)
  check(M.On("bags") and (not sset.modules or sset.modules.bags == nil), "the Bags switch did not turn the module back on")
  check(visible(view.tabs.bags), "the Bags tab did not return")
  check(not visibleTexts():find("Bags is off", 1, true), "the lost-note should be gone with Bags on")
  -- Opens on lists only the pages that are on
  M.Set("market", false); click(sp.rows.general, "settings General"); tickSeconds(0.2)
  local opens
  for _, e in ipairs(PG.frameOrder()) do if e.f.isOpensOn and visible(e.f) then opens = e.f end end
  if opens then
    local names = {}
    for _, r in ipairs(openMenu(opens, "Opens on")) do names[#names + 1] = r.txt:GetText() end
    click(opens, "close Opens on"); tickSeconds(0.1)
    check(table.concat(names, ",") == "Ledger,Activity,Farming,Bags,Stats", "Opens on should drop Market, got " .. table.concat(names, ","))
  end
  M.Set("market", true)
  click(sp.rows.modules, "settings Modules last"); tickSeconds(0.2)
  click(view.gear, "close settings"); tickSeconds(0.3)
  checkNoErrors("modules settings")

  -- the Vendor way off: the Bags page says so
  goTo("Bags", "bags")
  M.Set("vendor", false); tickSeconds(0.5)
  check(visibleTexts():find("Vendor is off", 1, true), "the Bags page's vendor column should say Vendor is off")
  do
    local link = visibleButton("Settings > Modules")
    check(link, "the Bags vendor column should link to Settings > Modules")
    if link then
      click(link, "Bags Settings > Modules link"); tickSeconds(0.2)
      check(view.page == "settings" and view.pages.settings.section == "modules", "the Bags link should open Settings at Modules")
      view:SetPage("bags"); tickSeconds(0.3)
    end
  end
  M.Set("vendor", true); tickSeconds(0.5)
  check(not visibleTexts():find("Vendor is off", 1, true), "the vendor column's note should go with Vendor on")
  goTo("Ledger", "ledger")
  A.Mode.Set(true); tickSeconds(0.2)
  checkNoErrors("modules")
end

-- report
say("")
say(string.format("draw list: %d primitives, %d frames", #PG.drawList(), #PG.frames))
local json = PG.json(PG.drawList())
check(#json > 1000, "draw list JSON too short")
-- Skin audit: every button the addon draws follows the active skin. The stock red template (UIPanelButtonTemplate)
-- belongs to the Classic skin only, whatever the button's role: a primary action in Stone is a raised bronze button,
-- in Terminal a flat chip. Blizzard's own Auction House frame keeps its stock chrome.
do
  local Sk = A.UI.Skin
  local w0, h0 = win:GetSize()
  local function stockLook(f)
    for _, r in ipairs({ f:GetRegions() }) do
      if r._btnbg and r:IsShown() and (r:GetAlpha() or 1) > 0 then return true end
    end
    return false
  end
  local function hostChrome(f)
    local p = f
    while p do
      if p == _G.AuctionHouseFrame then return true end
      p = p:GetParent()
    end
    return false
  end
  local function label(f) return f._fs and f._fs:GetText() or textOf(f) or f._name or "?" end
  local function audit(where, skin)
    local want = A.UI.Themes[skin].btn
    local n = 0
    for _, e in ipairs(PG.frameOrder()) do
      local f = e.f
      if f._cname == "Button" and f:IsVisible() and not hostChrome(f) then
        n = n + 1
        local stock = stockLook(f)
        if f.mode then
          check(f.mode == want, where .. ": '" .. label(f) .. "' is drawn " .. f.mode .. ", the skin's buttons are " .. want)
          check(stock == (want == "native"), where .. ": '" .. label(f) .. "' shows the stock template look in " .. skin .. " (" .. tostring(stock) .. ")")
        else
          check(not stock or want == "native", where .. ": '" .. label(f) .. "' is a stock Blizzard button outside the Classic skin")
        end
      end
    end
    return n
  end
  local host = CreateFrame("Frame", nil, win)
  host:SetSize(300, 60); host:SetPoint("CENTER", win, "CENTER", 0, 0)
  local plain = Sk.Button(host, "Plain", 80, 22)
  local act = Sk.ActionButton(host, "Action", 80, 22)
  plain:SetPoint("LEFT", host, "LEFT", 0, 0); act:SetPoint("LEFT", plain, "RIGHT", 10, 0)
  local pages = { { "Ledger", "ledger" }, { "Activity", "activity" }, { "Market", "market" }, { "Bags", "bags" }, { "Stats", "stats" }, { "Goblinomics", "goldmaking" } }
  for _, skin in ipairs({ "stone", "blizzard", "terminal" }) do
    Sk.SetTheme(skin); win:SetSize(960, 588); tickSeconds(0.3)
    local want = A.UI.Themes[skin].btn
    check(plain.mode == want and act.mode == want, skin .. ": plain and action buttons must both use the skin's " .. want .. " style")
    check(stockLook(act) == (want == "native"), skin .. ": the action button shows the stock red template outside Classic")
    check(stockLook(plain) == (want == "native"), skin .. ": a plain button shows the stock template outside Classic")
    local seen = audit(skin .. " window", skin)
    for _, p in ipairs(pages) do
      goTo(p[1], p[2]); tickSeconds(0.3)
      seen = seen + audit(skin .. " " .. p[1], skin)
    end
    do -- the Plan page with an action selected: the detail's button and the banner's too
      goTo("Goblinomics", "goldmaking"); dp:SetMode("plan"); tickSeconds(0.3)
      local pv = dp.planView
      for _, a in ipairs(pv.rows or {}) do
        if not a.divider then pv.sel = a.key; pv.list:RefreshSelection(); pv:ShowDetail(a); break end
      end
      tickSeconds(0.2)
      seen = seen + audit(skin .. " Plan", skin)
      pv.sel = nil; pv:ShowDetail(nil)
    end
    click(view.gear, "cog"); tickSeconds(0.3)
    local sp = view.pages.settings
    for _, d in ipairs(SE.VisibleSections()) do
      click(sp.rows[d.key], "settings section " .. d.label); tickSeconds(0.3)
      seen = seen + audit(skin .. " Settings " .. d.label, skin)
    end
    check(seen > 40, skin .. ": the audit saw too few buttons (" .. seen .. ")")
    A.UI.ShowEntryDialog(); A.UI.ShowExport("a,b\n1,2", "Export"); A.UI.ShowTSMImport(); A.UI.ShowDataImport()
    PG.slash("/fal bug"); tickSeconds(0.3)
    local dialogs = { "AHLedgerEntryFrame", "AHLedgerExportFrame", "AHLedgerImportFrame", "AHLedgerDataImportFrame", "AHLedgerBugReport" }
    for _, name in ipairs(dialogs) do
      local d = _G[name]
      check(d and d:IsShown(), skin .. ": dialog " .. name .. " did not open")
    end
    audit(skin .. " dialogs", skin)
    for _, name in ipairs(dialogs) do
      local d = _G[name]
      if d then
        check(not d.TitleText and not d.Inset and not d.CloseButton, skin .. ": dialog " .. name .. " uses Blizzard frame chrome instead of the skin")
        -- the panel is a child frame, which draws over the dialog's own FontStrings unless its level is below the dialog's
        check(d.panel and d.panel:GetFrameLevel() < d:GetFrameLevel(), skin .. ": dialog " .. name .. " panel is not below the dialog's own text")
        check(d.panel and d.panel.bg and select(4, d.panel.bg:GetVertexColor()) >= 1, skin .. ": dialog " .. name .. " panel is see-through")
        d:Hide()
      end
    end
    checkNoErrors("skin audit " .. skin)
    goTo("Ledger", "ledger")
  end
  plain:Hide(); act:Hide(); host:Hide()
  Sk.ApplyTextSize(0); Sk.SetTheme("stone"); win:SetSize(w0, h0); tickSeconds(0.3)
end
-- /fal bug (AHL-93, FAL-347): the dialog opens on the open page's area, the player picks where and what through the
-- dropdowns and types a line, and the report, the Discord line and the GitHub link follow; it fits 820x470 at text 15
do
  local Sk = A.UI.Skin
  Sk.ApplyTextSize(3)
  view:SetPage("bags"); tickSeconds(0.3)
  PG.slash("/fal bug"); tickSeconds(0.3)
  local d = _G.AHLedgerBugReport
  check(d and d:IsShown(), "/fal bug did not open the bug report dialog")
  local function text() return d and d.edit and textOf(d.edit) or "" end
  check(text():find("Forever Auctionator Ledger bug report", 1, true) ~= nil, "bug report dialog has no report text")
  check(text():find("Area: bags", 1, true) ~= nil, "/fal bug on the Bags page should preset the Bags area")
  check(d.area.frame:GetText() == A.Modules.Label("bags"), "the area dropdown should read Bags, got " .. tostring(d.area.frame:GetText()))
  check(d:GetWidth() <= 820 and d:GetHeight() <= 470, "bug report dialog does not fit 820x470")
  local function inside(child)
    local l, b, w, h = child:GetRect(); local L, B, W, H = d:GetRect()
    return l >= L and b >= B and l + w <= L + W and b + h <= B + H
  end
  for name, f in pairs({ text = d.edit:GetParent(), area = d.area.frame, problem = d.problem.frame, said = d.said,
    discord = d.discord, github = d.github, link = d.link }) do
    check(f:IsShown() and inside(f), "the bug report's " .. name .. " box is outside the dialog")
  end
  check(d.link.edit:GetText() == A.LINKS.discord, "the bug report dialog does not show the Discord link")

  -- Pick the Sniper through the area menu: its heading is there and the report switches to the Sniper's facts.
  local entries = openMenu(d.area.frame, "bug report area")
  check(menuEntry(entries, A.L["Goblinomics tools"]) ~= nil, "the area menu has no Goblinomics tools heading")
  click(menuEntry(entries, A.Modules.Label("sniper")), "area menu Sniper"); tickSeconds(0.3)
  check(d.area.frame:GetText() == A.Modules.Label("sniper"), "the area dropdown should read Sniper after the pick")
  check(text():find("Area: sniper", 1, true) and text():find("\nsniper: module on", 1, true), "picking Sniper should add its facts")
  -- Pick the kind of problem.
  entries = openMenu(d.problem.frame, "bug report problem")
  click(menuEntry(entries, A.L["A button, key or menu does nothing"]), "problem menu Does nothing"); tickSeconds(0.3)
  check(text():find("Problem: Does nothing", 1, true) ~= nil, "picking a problem should change the report")
  -- Type a line.
  click(d.said.edit, "bug report words box")
  d.said.edit:SetText("Buy key does nothing"); PG.fire(d.said.edit, "OnTextChanged", true); tickSeconds(0.5)
  check(text():find("What happened: Buy key does nothing", 1, true) ~= nil, "the typed line should be in the report")
  -- The copy boxes: one Discord line, one GitHub link; clicking selects all, typing puts the text back.
  local line = d.discord.edit:GetText()
  check(not line:find("\n", 1, true) and line:find("Area: sniper | Problem: Does nothing | What happened: Buy key does nothing", 1, true),
    "the Discord box should hold one line with the picks and words: " .. line:sub(1, 120))
  local url = d.github.edit:GetText()
  check(url:find(A.BugReport.ISSUE_URL, 1, true) == 1 and url:find("&steps=Buy%20key%20does%20nothing", 1, true),
    "the GitHub box should hold the filled-in issue link: " .. url:sub(1, 160))
  click(d.github.edit, "GitHub link box")
  d.github.edit:SetText("typed over"); PG.fire(d.github.edit, "OnTextChanged", true)
  check(d.github.edit:GetText() == url, "typing in the GitHub box should put the link back")
  -- Reopened: the words start empty again and the area follows the page.
  d:Hide(); view:SetPage("ledger"); tickSeconds(0.3)
  PG.slash("/fal bug"); tickSeconds(0.3)
  check(d.said:GetText() == "" and text():find("Area: ledger", 1, true), "a reopened report should start empty on the open page's area")
  checkNoErrors("bug report dialog")
  Sk.ApplyTextSize(0)
  d:Hide()
end
-- A list's empty-state message wraps inside the list (AHL-107): a long one never runs past its edges
do
  local function box(f) local l, b, w, h = f:GetRect(); return { l, b, l + w, b + h } end
  local function within(a, b) return a[1] >= b[1] - 1 and a[2] >= b[2] - 1 and a[3] <= b[3] + 1 and a[4] <= b[4] + 1 end
  local host = CreateFrame("Frame", nil, win)
  host:SetSize(260, 200); host:SetPoint("CENTER", win, "CENTER", 0, 0)
  local l = A.UI.CreateList(host, { { key = "a", title = "A", weight = 1, text = function() return "" end } },
    { emptyText = "Nothing below market value right now: items need a 50% sale rate, 3 or more sold in this range and a price." })
  l.frame:SetAllPoints(host)
  l:SetRows({}); tickSeconds(0.2)
  check(within(box(l.empty), box(l.frame)), "a long empty-state message leaves its list")
  host:Hide()
end
-- Stats section list (AHL-153): at the minimum window size every section row and group header stays inside the
-- list and every row is at least its text's height, at each text size (the largest included) in every skin
do
  local Sk = A.UI.Skin
  local theme0, w0, h0 = Sk.theme.name, win:GetSize()
  view:SetPage("stats"); tickSeconds(0.3)
  local sp = view.pages.stats
  local list = sp.rows.overview:GetParent()
  for _, ts in ipairs(A.Settings.TEXT_SIZES) do
    Sk.ApplyTextSize(ts.offset)
    for _, skin in ipairs({ "stone", "blizzard", "terminal" }) do
      Sk.SetTheme(skin) -- sizes the window for the skin, so the small size comes after it
      win:SetSize(840, 498); tickSeconds(0.3)
      for _, sec in ipairs({ "overview", "items" }) do -- items: the icon rail
        sp:Select(sec); tickSeconds(0.2)
        local where = string.format("%s text %+d %s", skin, ts.offset, sec)
        local B, T = list:GetBottom(), list:GetTop()
        local frames = {}
        for _, r in pairs(sp.rows) do frames[#frames + 1] = r end
        for _, h in ipairs(sp.headers) do frames[#frames + 1] = h end
        local over = 0
        for _, f in ipairs(frames) do
          if f:IsShown() then over = math.max(over, B - f:GetBottom(), f:GetTop() - T) end
        end
        check(over <= 0.5, string.format("Stats %s at 840x498: the section list runs %.0f px past its panel", where, over))
        local textH = math.ceil(select(2, Sk.Fonts.base:GetFont()))
        check(sp.rows.overview:GetHeight() >= textH, string.format("Stats %s: section rows (%d px) are shorter than their text (%d px)",
          where, sp.rows.overview:GetHeight(), textH))
        checkNoErrors("stats list " .. where)
      end
    end
  end
  Sk.ApplyTextSize(0); Sk.SetTheme(theme0); win:SetSize(w0, h0); sp:Select("overview"); tickSeconds(0.3)
end
-- Settings (AHL-175): at the minimum window size, every section (and Goblinomics tab) in every skin and at the
-- smallest and largest text size keeps its section list inside the panel and every control inside the page
do
  local Sk = A.UI.Skin
  local theme0, w0, h0 = Sk.theme.name, win:GetSize()
  local sp = view.pages.settings
  local mode0 = A.Mode.Pro()
  A.Mode.Set(true); tickSeconds(0.3)
  view:SetPage("settings"); tickSeconds(0.3)
  local list = sp.rows.general:GetParent()
  local sizes = A.Settings.TEXT_SIZES
  for _, ts in ipairs({ sizes[1], sizes[#sizes] }) do
    Sk.ApplyTextSize(ts.offset)
    for _, skin in ipairs({ "stone", "blizzard", "terminal" }) do
      Sk.SetTheme(skin)
      win:SetSize(840, 498); tickSeconds(0.3)
      for _, d in ipairs(SE.VisibleSections()) do
        local tabs = { false }
        if d.key == "goblinomics" then tabs = {}; for _, t in ipairs(SE.GOBLIN_TABS) do tabs[#tabs + 1] = t.key end end
        for _, tab in ipairs(tabs) do
          A.UI.OpenSettings(d.key, tab or nil); tickSeconds(0.2)
          local where = string.format("%s text %+d %s%s", skin, ts.offset, d.key, tab and ("/" .. tab) or "")
          local B, T = list:GetBottom(), list:GetTop()
          for _, r in pairs(sp.rows) do
            if r:IsShown() then check(r:GetBottom() >= B - 0.5 and r:GetTop() <= T + 0.5, "Settings " .. where .. ": the section list runs past its panel") end
          end
          local L, R = sp.scroll:GetLeft(), sp.scroll:GetRight()
          for key, at in pairs(sp.keys) do
            local c = at.control
            if at[1] == d.key and (not tab or at[2] == tab) and c and c:IsVisible() and c:GetWidth() > 0 then
              check(c:GetLeft() >= L - 0.5 and c:GetRight() <= R + 0.5, string.format("Settings %s: the control for %s leaves the page (%.0f..%.0f of %.0f..%.0f)", where, key, c:GetLeft(), c:GetRight(), L, R))
            end
          end
          checkNoErrors("settings fit " .. where)
        end
      end
    end
  end
  Sk.ApplyTextSize(0); Sk.SetTheme(theme0); win:SetSize(w0, h0)
  A.Mode.Set(mode0); A.UI.OpenSettings("general"); tickSeconds(0.3)
end
-- Disenchant helper (FAL-291): the secure button points at one bag slot out of combat only, a stale slot never acts,
-- and the Bags page and its Disenchant header open the window
do
  local SA, DH, UIx = A.SellAdvisor, A.DEHelper, A.UI
  local db = A.DB.Get()
  local C = C_Container
  local saved = { n = C.GetContainerNumSlots, info = C.GetContainerItemInfo, link = C.GetContainerItemLink, result = SA.state.result,
    canDE = db.canDE, destroys = db.destroys }
  db.canDE = { [A.Util.Char()] = true }
  db.destroys = {}
  local function lnk(id) return "|cff0070dd|Hitem:" .. id .. "::::::::|h[Helper Item " .. id .. " of the Unreasonably Long and Winding Name of Eternal Mountain Guardians]|h|r" end
  local bag = { [1] = 10, [2] = 20 }
  local realCount = C_Item.GetItemCount
  C_Item.GetItemCount = function() return 1 end -- one of each in the fake bag
  C.GetContainerNumSlots = function(b) return b == 0 and 3 or 0 end
  C.GetContainerItemInfo = function(b, n)
    local id = b == 0 and bag[n]
    return id and { itemID = id, stackCount = 1, hyperlink = lnk(id), isLocked = false } or nil
  end
  C.GetContainerItemLink = function(b, n) local id = b == 0 and bag[n]; return id and lnk(id) or nil end
  local function it(id, net) return { itemID = id, link = lnk(id), count = 1, verdict = { best = "de", net = net, options = { de = { eligible = true, net = net } } } } end
  SA.state.result = { groups = { { action = "de", label = "Disenchant", count = 2, total = 14000, items = {} } },
    items = { it(10, 5000), it(20, 9000) }, total = 14000, unpriced = 0, skipped = {}, t = PG.now and PG.now() or 0 }
  local clicks0 = #PG.secureClicks

  -- opens out of combat, armed with the best pick: a spell cast on a bag slot (type spell, target-bag, target-slot), never a macro
  check(UIx.OpenDisenchant() == true, "the Disenchant helper did not open")
  tickSeconds(0.5)
  local win, btn = UIx.DisenchantFrame(), UIx.DisenchantButton()
  checkNoErrors("disenchant helper open")
  check(win and win:IsShown() and btn, "the Disenchant helper window is not shown")
  check(btn:GetAttribute("type") == "spell" and btn:GetAttribute("macrotext") == nil, "the button is not a plain spell cast")
  check(btn:GetAttribute("target-bag") == 0 and btn:GetAttribute("target-slot") == 2, "the button does not point at the best item")
  check(btn:GetAttribute("spell") ~= nil, "the button has no spell")
  check(win.pick.name:GetText():find("Helper Item 20", 1, true), "the pick does not name the next item: " .. tostring(win.pick.name:GetText()))
  check(win.pick.sub:GetText():find("Rare", 1, true) and win.pick.sub:GetText():find("Not soulbound", 1, true), "the pick lacks the quality and bound state")
  check(win.rows[1]:IsShown() and win.rows[2]:IsShown() and not win.rows[3]:IsShown(), "the list does not hold the two items")
  check(win.status:GetText():find("0 disenchanted this session, 2 left", 1, true), "the session line is wrong: " .. tostring(win.status:GetText()))
  check(win.more:GetText() == "", "no 'more' line for two items")
  -- a list row takes the mouse, but a drag that starts on it still moves the window (FAL-483)
  do
    local row = win.rows[1]
    local moved0, stopped0 = 0, 0
    local realStart, realStop = win.StartMoving, win.StopMovingOrSizing
    win.StartMoving = function() moved0 = moved0 + 1 end
    win.StopMovingOrSizing = function() stopped0 = stopped0 + 1 end
    check(row:GetScript("OnDragStart") and row:GetScript("OnDragStop"), "a list row has no drag scripts")
    row:GetScript("OnDragStart")(row)
    check(moved0 == 1 and win.dragging, "dragging a list row did not move the window")
    row:GetScript("OnDragStop")(row)
    check(stopped0 == 1 and not win.dragging, "releasing a list row did not stop moving the window")
    win.StartMoving, win.StopMovingOrSizing = realStart, realStop
  end
  -- a repaint under the mouse: the row's tooltip follows its new item, and goes when the row empties
  do
    local row = win.rows[1]
    row:GetScript("OnEnter")(row)
    check(GameTooltip:IsShown() and GameTooltip:GetOwner() == row and tipText():find("Helper Item 20", 1, true), "a list row's tooltip does not name its item")
    A.Kept.Set(db, 20, true); UIx.RefreshDisenchant()
    check(GameTooltip:IsShown() and GameTooltip:GetOwner() == row and tipText():find("Helper Item 10", 1, true) and not tipText():find("Helper Item 20", 1, true),
      "the hovered row's tooltip went stale when the list repainted")
    A.Kept.Set(db, 10, true); UIx.RefreshDisenchant()
    check(not (GameTooltip:IsShown() and GameTooltip:GetOwner() == row), "an emptied row left its tooltip up")
    A.Kept.Set(db, 10, false); A.Kept.Set(db, 20, false); UIx.RefreshDisenchant()
    GameTooltip:Hide()
  end
  -- FAL-483: the window is as narrow as its content, and its button wears the skin (a skin button with its bevel and fill)
  check(win:GetWidth() <= 340, "the Disenchant helper is wider than 340 px: " .. tostring(win:GetWidth()))
  check(btn.bg and btn.edge and btn.lit and btn.mode == (A.UI.Skin.theme.btn == "native" and "native" or A.UI.Skin.theme.btn),
    "the Disenchant next button is not a skin button")
  check(btn:GetHeight() >= A.UI.Skin.theme.btnH, "the Disenchant next button is shorter than the theme's buttons")
  -- FAL-299: its cog lands on Settings > Chat & alerts > Disenchant helper, at the tab's top
  do
    local cog
    for _, c in ipairs({ win:GetChildren() }) do if c.icon and c.icon:GetTexture() == A.UI.COG then cog = c end end
    local main = A.UI.GetWindow()
    local wasShown = main:IsShown()
    main:Hide() -- the window would cover the helper
    click(cog, "Disenchant helper cog"); tickSeconds(0.3)
    local dsp = main.view.pages.settings
    check(main:IsShown() and main.view.page == "settings" and dsp.section == "chat" and dsp:TabOf("chat") == "de" and dsp.scroll:GetVerticalScroll() == 0,
      "the Disenchant helper cog does not land on Settings > Chat & alerts > Disenchant helper")
    if not wasShown then main:Hide() end
    checkNoErrors("disenchant helper cog")
  end

  -- one press, one item
  btn:_click("LeftButton", false)
  check(#PG.secureClicks == clicks0 + 1 and PG.secureClicks[#PG.secureClicks]["target-slot"] == 2, "a press did not act on the pick")
  checkNoErrors("disenchant helper press")

  -- combat: blanked before the lockdown, nothing changes during it, armed again after
  PG.fireEvent("PLAYER_REGEN_DISABLED") -- the game fires it with the lockdown still off
  check(win.pick.msg:GetText():find("In combat", 1, true) and not win.pick.name:IsShown(), "the pick line still names the item as the fight starts")
  PG.inCombat = true
  check(btn:GetAttribute("type") == nil and btn:GetAttribute("spell") == nil and btn:GetAttribute("target-bag") == nil
    and btn:GetAttribute("target-slot") == nil, "the button was not blanked on entering combat")
  bag[2] = nil
  PG.fireEvent("BAG_UPDATE_DELAYED"); tickSeconds(0.5) -- a bag update in combat must not touch the attributes (the mock errors on one)
  PG.fireEvent("PLAYER_REGEN_DISABLED")
  local n = #PG.secureClicks
  btn:_click("LeftButton", true); btn:_click("LeftButton", false)
  check(#PG.secureClicks == n, "a press in combat acted")
  check(select(2, pcall(UIx.OpenDisenchant)) == false, "the window opened in combat")
  UIx.CloseDisenchant()
  check(win:IsShown(), "the window closed in combat")
  checkNoErrors("disenchant helper combat")
  PG.inCombat = false
  PG.fireEvent("PLAYER_REGEN_ENABLED"); tickSeconds(0.5)
  check(btn:GetAttribute("type") == "spell" and btn:GetAttribute("target-slot") == 1, "the button is not armed again after combat, on what is left")
  checkNoErrors("disenchant helper after combat")

  -- a slot that changed behind the label (no bag event yet): the press does nothing, the label moves, the next press acts
  bag[1] = 30
  n = #PG.secureClicks
  btn:_click("LeftButton", true); btn:_click("LeftButton", false) -- one press: a down and an up
  check(#PG.secureClicks == n, "a press on a stale slot acted")
  check(UIx.DisenchantTarget() == nil and btn:GetAttribute("type") == nil, "a stale pick is still armed")
  bag[1] = 10; bag[2] = 20
  PG.fireEvent("BAG_UPDATE_DELAYED"); tickSeconds(0.5)
  check(btn:GetAttribute("target-slot") == 2, "the button did not follow the bags")
  btn:_click("LeftButton", true)
  check(#PG.secureClicks == n + 1 and PG.secureClicks[#PG.secureClicks]["target-slot"] == 2, "the press after a blanked one did not act")
  -- the item left the slot between the label and the press
  bag[2] = nil
  n = #PG.secureClicks
  btn:_click("LeftButton", true); btn:_click("LeftButton", false)
  check(#PG.secureClicks == n, "a press on an emptied slot acted")
  check(win.pick.name:GetText():find("Helper Item 10", 1, true), "the label did not move to the next item after a blanked press")
  tickSeconds(0.5)
  check(btn:GetAttribute("target-slot") == 1, "the next press is not armed on the next item")
  checkNoErrors("disenchant helper stale")

  -- an item that joined an Equipment Manager set, or that Targets now holds, since the label: the press does nothing
  bag[2] = 20
  PG.fireEvent("BAG_UPDATE_DELAYED"); tickSeconds(0.5)
  local realSets, realHeld = C_EquipmentSet, A.Targets.Held
  C_EquipmentSet = { GetEquipmentSetIDs = function() return { 1 } end, GetItemIDs = function() return { [1] = 20 } end }
  n = #PG.secureClicks
  btn:_click("LeftButton", true); btn:_click("LeftButton", false)
  check(#PG.secureClicks == n, "a press acted on an item that joined an equipment set")
  C_EquipmentSet = realSets
  PG.fireEvent("BAG_UPDATE_DELAYED"); tickSeconds(0.5)
  check(btn:GetAttribute("target-slot") == 2, "the button did not come back after the set check")
  A.Targets.Held = function() return 1 end
  n = #PG.secureClicks
  btn:_click("LeftButton", true); btn:_click("LeftButton", false)
  check(#PG.secureClicks == n, "a press acted on an item Targets just held back")
  A.Targets.Held = realHeld
  PG.fireEvent("BAG_UPDATE_DELAYED"); tickSeconds(0.5)
  check(btn:GetAttribute("target-slot") == 2, "the button did not come back after the hold check")
  -- the bag count cannot be read: Targets' hold cannot be checked, so the press does nothing
  C_Item.GetItemCount = function() error("boom") end
  n = #PG.secureClicks
  btn:_click("LeftButton", true); btn:_click("LeftButton", false)
  check(#PG.secureClicks == n, "a press acted while the bag count could not be read")
  C_Item.GetItemCount = function() return 1 end
  PG.fireEvent("BAG_UPDATE_DELAYED"); tickSeconds(0.5)
  check(btn:GetAttribute("target-slot") == 2, "the button did not come back after the count check")
  do -- FAL-504: a tracked SkillUp route starts needing the armed item after the last pass: the press does nothing
    local realHold = A.SkillUp.RouteHold
    A.SkillUp.RouteHold = function(id) if id == 20 then return 1, "Enchanting", 100 end end
    check(btn:GetAttribute("target-slot") == 2, "the button should still be armed before the press")
    n = #PG.secureClicks
    btn:_click("LeftButton", true); btn:_click("LeftButton", false)
    check(#PG.secureClicks == n, "a press acted on an item a SkillUp route just held back")
    A.SkillUp.RouteHold = realHold
    PG.fireEvent("BAG_UPDATE_DELAYED"); tickSeconds(0.5)
    check(btn:GetAttribute("target-slot") == 2, "the button did not come back after the route check")
  end
  do -- FAL-499: Polestar starts needing the armed item after the last pass: the press does nothing, then the pick moves on
    local savedP, needed = Polestar, false
    Polestar = { API = { version = 1, IsItemNeeded = function() return needed end } }
    needed = true -- no new pass yet: the armed target is the old one
    check(btn:GetAttribute("target-slot") == 2, "the button should still be armed before the press")
    n = #PG.secureClicks
    btn:_click("LeftButton", true); btn:_click("LeftButton", false)
    check(#PG.secureClicks == n, "a press acted on an item Polestar just started needing")
    Polestar = savedP
    PG.fireEvent("BAG_UPDATE_DELAYED"); tickSeconds(0.5)
    check(btn:GetAttribute("target-slot") == 2, "the button did not come back after the Polestar check")
  end

  -- dragging the window in combat is left to the client's block
  local moved = 0
  local realStart = win.StartMoving
  win.StartMoving = function() moved = moved + 1 end
  PG.inCombat = true
  win._scripts.OnDragStart(win)
  PG.inCombat = false
  check(moved == 0, "the window started moving in combat")
  win._scripts.OnDragStart(win)
  check(moved == 1, "the window does not move out of combat")
  -- a drag started before the fight and released in it is stopped when the fight ends
  local stopped = 0
  local realStop = win.StopMovingOrSizing
  win.StopMovingOrSizing = function() stopped = stopped + 1 end
  PG.inCombat = true
  win._scripts.OnDragStop(win)
  check(stopped == 0, "the window stopped moving in combat")
  PG.inCombat = false
  PG.fireEvent("PLAYER_REGEN_ENABLED")
  check(stopped == 1, "a drag released in combat was not stopped when the fight ended")
  PG.fireEvent("PLAYER_REGEN_ENABLED")
  check(stopped == 1, "the drag was stopped twice")
  win.StopMovingOrSizing = realStop
  win.StartMoving = realStart
  bag[2] = nil
  PG.fireEvent("BAG_UPDATE_DELAYED"); tickSeconds(0.5)

  -- kept items leave the list
  A.Kept.Set(db, 10, true)
  UIx.RefreshDisenchant()
  check(btn:GetAttribute("type") == nil and win.pick.msg:GetText():find("Nothing to disenchant", 1, true), "a kept item is still offered")
  -- FAL-483: never the stock disabled grey (flat, outside the theme): the themed button stays, dimmed, and a press does nothing
  check(btn:IsEnabled() and btn:GetAlpha() < 1, "the button does not look idle (dimmed, themed) with nothing to disenchant")
  do
    local n0 = #PG.secureClicks
    btn:_click("LeftButton", true); btn:_click("LeftButton", false)
    check(#PG.secureClicks == n0, "a press with nothing to disenchant acted")
  end
  A.Kept.Set(db, 10, false)
  UIx.RefreshDisenchant()
  check(btn:GetAttribute("type") == "spell", "the item is not offered again once released")
  check(btn:IsEnabled() and btn:GetAlpha() == 1, "the button stayed dimmed once an item is offered again")

  -- the layout follows the skin and the text size: every control sits inside the window, and the parts stack without overlap
  do
    local Sk = A.UI.Skin
    local function rect(f) local l, b, w, h = f:GetRect(); return l and { l, b, l + w, b + h } end
    local function inside(a, b) return a[1] >= b[1] - 1 and a[3] <= b[3] + 1 and a[2] >= b[2] - 1 and a[4] <= b[4] + 1 end
    local keep = A.DB.Get().settings.textSize
    local fixture = SA.state.result -- the pass a data change would replace
    local request = SA.Request
    SA.Request = function() end -- no new pass while the skins change
    local function settle() SA.state.result = fixture; UIx.RefreshDisenchant() end
    for _, skin in ipairs(A.DB.SKIN_KEYS) do
      for _, offset in ipairs({ -2, 2 }) do
        Sk.SetTheme(skin); Sk.ApplyTextSize(offset); tickSeconds(0.3); settle()
        local where = "Disenchant helper, " .. skin .. ", text " .. offset
        local wr = rect(win.Inset or win)
        local function stack(parts, tag)
          local last
          for i, part in ipairs(parts) do
            local r = rect(part)
            check(r and inside(r, wr), where .. tag .. ": part " .. i .. " is outside the inset")
            if last and r then check(r[4] <= last[2] + 1, where .. tag .. ": part " .. i .. " overlaps the one above") end
            last = r
          end
        end
        local lastRow = win.rows[1]
        for i = 1, 8 do if win.rows[i]:IsShown() then lastRow = win.rows[i] end end
        stack({ btn, win.pick, win.status, win.intro, win.head, lastRow }, "")
        check(btn.fs:GetStringWidth() <= btn:GetWidth(), where .. ": the button's label does not fit")
        check(btn.mode == (A.UI.Skin.theme.btn == "native" and "native" or A.UI.Skin.theme.btn), where .. ": the button did not follow the skin")
        check(win:GetWidth() <= (offset > 0 and 420 or 360), where .. ": the window is wider than its content needs: " .. tostring(win:GetWidth()))
        check(win.pick.name:GetWidth() <= win.pick:GetWidth() - 28 and inside(rect(win.pick.name), rect(win.pick)) and inside(rect(win.pick.sub), rect(win.pick)),
          where .. ": a long item name spills out of the pick line")
        -- the one item kept: the note is the bottom part
        A.Kept.Set(db, 10, true); settle()
        check(win.note:GetText() ~= "" and rect(win.note) and inside(rect(win.note), wr), where .. ": the left-out note is outside the inset")
        stack({ btn, win.pick, win.status, win.note }, " (kept)")
        A.Kept.Set(db, 10, false); settle()
      end
    end
    Sk.SetTheme("stone"); Sk.ApplyTextSize(keep and A.Settings.TextOffset(A.DB.Get().settings) or 0); tickSeconds(0.3); settle()
    SA.Request = request
    checkNoErrors("disenchant helper skins")
  end

  -- entry points: the Bags page's header button and its Disenchant column header open the window
  UIx.CloseDisenchant()
  check(not win:IsShown(), "the window did not close")
  -- closed and with no key bound: a refresh (each bag pass runs one) reads no bags and leaves the button blank
  do
    local realBuild, builds = A.DEHelper.Build, 0
    A.DEHelper.Build = function(...) builds = builds + 1; return realBuild(...) end
    UIx.RefreshDisenchant()
    check(builds == 0, "the closed, unbound helper still read the bags")
    check(btn:GetAttribute("type") == nil, "the closed, unbound helper left the button armed")
    A.DEHelper.Build = realBuild
  end
  local host = CreateFrame("Frame", nil, UIParent)
  host:SetSize(700, 300)
  host:SetPoint("CENTER")
  local bc = UIx.CreateBagsColumns(host)
  bc.frame:SetAllPoints(host)
  bc:Render()
  check(bc.de:GetText():find("Disenchant (2)", 1, true), "the Bags header button lacks the count: " .. tostring(bc.de:GetText()))
  bc.de:Click()
  check(win:IsShown(), "the Bags header button did not open the helper")
  UIx.CloseDisenchant()
  local head = bc.cols[3].head
  head._scripts.OnMouseUp(head, "LeftButton")
  check(win:IsShown(), "the Disenchant column header did not open the helper")
  UIx.CloseDisenchant()
  local list = UIx.CreateBagsList(host, { total = host:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall") })
  list.frame:SetAllPoints(host)
  list:Render()
  local row = list.rows[1]
  check(row and row.e and row.e.g and row.e.g.action == "de", "the AH panel's list has no Disenchant group header")
  if row then
    row._scripts.OnClick(row, "LeftButton")
    check(win:IsShown(), "the AH panel's Disenchant group header did not open the helper")
    UIx.CloseDisenchant()
  end
  -- FAL-469: with the AH closed a plain click on an item row peeks at it and the page stays
  local W = A.UI.GetWindow()
  local ahShown = AuctionHouseFrame.IsShown
  AuctionHouseFrame.IsShown = function() return false end
  for _, r in ipairs(list.rows) do
    if r:IsShown() and r.e and r.e.it and r.e.it.itemID then
      local page0, id = W.view.page, r.e.it.itemID
      r._scripts.OnClick(r, "LeftButton"); tickSeconds(0.2)
      check(W.view.page == page0 and W.peek and W.peek.frame:IsVisible() and W.peek:Key() == tostring(id), "a Bags list row click (AH closed) should peek at the item and keep the page")
      if W.peek then W.peek:Close() end
      local oldShift = IsShiftKeyDown
      IsShiftKeyDown = function() return true end
      r._scripts.OnClick(r, "LeftButton"); tickSeconds(0.2)
      IsShiftKeyDown = oldShift
      check(W.view.page ~= "market", "Shift-click on a Bags list row (AH closed) should not open Market, page " .. tostring(W.view.page))
      if W.peek and W.peek.frame:IsShown() then W.peek:Close() end
      break
    end
  end
  AuctionHouseFrame.IsShown = ahShown

  -- the module off: nothing opens and the button stays blank
  -- One second, not 0.5: the helper's refresh waits on its 0.2 s timer (DEHelper later), and by here the mock holds ~2400
  -- timers, mostly S.FitWidth's re-measure (C_Timer.After(0)) from every skin and text size switch above. PG.runTimers runs
  -- at most 1000 per tick, earliest first, so the refresh fires on the second tick.
  A.Modules.Set("disenchant", false)
  tickSeconds(1)
  check(btn:GetAttribute("type") == nil, "the button is armed with the Disenchant module off")
  check(UIx.OpenDisenchant() == false and not win:IsShown(), "the helper opened with the module off")
  A.Modules.Set("disenchant", true)
  tickSeconds(0.5)
  checkNoErrors("disenchant helper entry points")

  C_Item.GetItemCount = realCount
  C.GetContainerNumSlots, C.GetContainerItemInfo, C.GetContainerItemLink = saved.n, saved.info, saved.link
  SA.state.result, db.canDE, db.destroys = saved.result, saved.canDE, saved.destroys
  host:Hide()
  UIx.RefreshDisenchant()
end
-- Mail helper (AHL-187): the panel beside Send Mail shows only on the Send Mail tab, moves and remembers where
do
  local MH, U_, M = A.MailHelper, A.UI, A.Modules
  local mf = CreateFrame("Frame", "MailFrame", UIParent)
  mf:SetSize(384, 512); mf:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 16, -116)
  local sf = CreateFrame("Frame", "SendMailFrame", mf)
  sf:SetAllPoints()
  local box = CreateFrame("EditBox", "SendMailNameEditBox", sf)
  box:SetSize(120, 20); box:SetPoint("TOPLEFT", sf, "TOPLEFT", 80, -30) -- Blizzard's To: box spot
  local savedGet, savedUse = GetSendMailItem, C_Container.UseContainerItem
  GetSendMailItem = function() return nil end
  local uses = 0
  C_Container.UseContainerItem = function() uses = uses + 1 end
  sf:Hide()
  PG.fireEvent("MAIL_SHOW"); tickSeconds(0.3)
  check(not (U_.MailHelperFrame() and U_.MailHelperFrame():IsShown()), "Mail helper shown on the Inbox tab")
  sf:Show(); tickSeconds(0.3)
  local panel = U_.MailHelperFrame()
  check(panel and panel:IsShown(), "Mail helper not shown on the Send Mail tab")
  checkNoErrors("mail helper open")
  if panel then
    local ml, _, mw = mf:GetRect()
    local pl = panel:GetRect()
    check(pl >= ml + mw and pl - (ml + mw) <= 8, "Mail helper is not beside the mail frame")
    local first = panel.lines[1]
    check(math.abs(panel:GetWidth() - 208) < 0.5, "Mail helper is not 208 wide: " .. panel:GetWidth())
    -- FAL-351: each row (line and paper plane) sits as far from the panel's left edge as from its right, at every text
    -- size; a text size change refits the open panel by itself
    local off0 = U_.Skin.textOffset or 0
    for _, offset in ipairs({ 0, 4 }) do
      U_.Skin.ApplyTextSize(offset)
      for _, line in ipairs(panel.lines) do
        local left, right = line:GetLeft() - panel:GetLeft(), panel:GetRight() - line.to:GetRight()
        check(math.abs(left - right) <= 1, string.format("Mail helper row off-centre (text %d): %.1f left, %.1f right", offset, left, right))
        check(math.abs(line.to:GetLeft() - line:GetRight() - 4) < 0.5, "Mail helper paper plane not 4 from its line")
        local fs = line:GetFontString()
        check(not PG.textLayout(fs, fs:GetWidth()).cut, string.format("Mail helper label cut at text %d: %s", offset, line:GetText()))
      end
    end
    U_.Skin.ApplyTextSize(off0)
    check(first:GetText():find("Pick", 1, true), "Mail helper line without an alt: " .. first:GetText())
    check(not first.to:IsEnabled(), "Mail helper paper plane enabled without an alt")
    local skin = U_.Skin.theme.name
    for _, name in ipairs({ "blizzard", "terminal", "stone" }) do
      U_.Skin.SetTheme(name)
      for _, line in ipairs(panel.lines) do
        local highlight = line:GetHighlightTexture()
        check(highlight and highlight:GetAlpha() > 0, "Mail helper lost its Blizzard button highlight under " .. name)
      end
    end
    U_.Skin.SetTheme(skin)
    MH.SetAlt(1, "Goldbank"); U_.RefreshMailHelper()
    check(first:GetText():find("Send", 1, true) and not first:GetText():find("Goldbank", 1, true), "Mail helper button is not the short label: " .. first:GetText())
    for _, line in ipairs(panel.lines) do
      local fs = line:GetFontString()
      check(fs:GetLeft() >= line:GetLeft() and fs:GetRight() <= line:GetRight(), "Mail helper label overflows its button: " .. line:GetText())
      check(math.abs((fs:GetLeft() - line:GetLeft()) - (line:GetRight() - fs:GetRight())) < 0.5, "Mail helper label is not centred: " .. line:GetText())
    end
    PG.fire(first, "OnEnter")
    check(tipText():find("to Goldbank", 1, true), "Mail helper tooltip does not name the alt")
    GameTooltip:Hide()
    -- dragged away: the spot is saved and comes back the next time
    panel:ClearAllPoints(); panel:SetPoint("CENTER", UIParent, "CENTER", 120, 40)
    panel:GetScript("OnDragStop")(panel)
    local p = U_.Settings().mailPanel
    check(p and p.point == "CENTER" and p.x == 120 and p.y == 40, "Mail helper position not saved")
    sf:Hide(); tickSeconds(0.2)
    check(not panel:IsShown(), "Mail helper still shown after leaving the Send Mail tab")
    sf:Show(); tickSeconds(0.2)
    local point, rel, _, x, y = panel:GetPoint(1)
    check(panel:IsShown() and point == "CENTER" and rel == UIParent and x == 120 and y == 40, "Mail helper position not restored")
    U_.ResetMailHelperPosition()
    local _, rel2 = panel:GetPoint(1)
    check(U_.Settings().mailPanel == nil and rel2 == mf, "Mail helper reset does not put it back beside the mail frame")
    M.Set("mailhelper", false)
    check(not panel:IsShown(), "Mail helper shown with its module off")
    M.Set("mailhelper", true)
    check(panel:IsShown(), "Mail helper not back with its module on")
    win:Hide() -- the window would cover the panel
    click(panel.lines[1], "Mail helper AH line"); tickSeconds(0.2)
    check(uses > 0 and uses <= 12 and box:GetText() == "Goldbank", string.format("the AH line did not fill the mail (%d uses, To: %s)", uses, tostring(box:GetText())))
    -- FAL-362: the paper plane writes only To:, nothing attached
    uses = 0
    box:SetText("Someone")
    check(first.to:IsEnabled() and not panel.lines[2].to:IsEnabled(), "Mail helper paper planes: only the route with an alt is enabled")
    PG.fire(first.to, "OnEnter")
    check(tipText():find("To: Goldbank", 1, true), "Mail helper paper plane tooltip does not name the alt: " .. tipText())
    GameTooltip:Hide()
    click(first.to, "Mail helper AH paper plane"); tickSeconds(0.2)
    check(box:GetText() == "Goldbank" and uses == 0, string.format("the paper plane did not fill only To: (%d uses, To: %s)", uses, tostring(box:GetText())))
    -- the To: alt menu beside the To: box: this realm's alts in class colours; a pick writes To:
    local rawCC = rawget(_G, "RAID_CLASS_COLORS")
    rawset(_G, "RAID_CLASS_COLORS", { MAGE = { r = 0.25, g = 0.78, b = 0.92, colorStr = "ff3fc7eb" } })
    local classes = A.DB.Get().classes
    classes["Goldbank-" .. A.Util.Realm()] = "MAGE"
    local arrow = U_.MailToMenuButton()
    check(visible(arrow), "the To: alt menu button is not beside the To: box")
    if visible(arrow) then
      local bl, _, bw = box:GetRect()
      check(arrow:GetLeft() >= bl + bw and arrow:GetLeft() - (bl + bw) <= 4, "the To: alt menu button is not right of the To: box")
      -- Postal's BlackBook button on the same spot (its anchor): the arrow moves right of it, and back once it hides
      local bb = CreateFrame("Button", "Postal_BlackBookButton", sf)
      bb:SetSize(25, 25); bb:SetPoint("LEFT", box, "RIGHT", -2, 2)
      U_.UpdateMailHelper(); tickSeconds(0.1)
      local bbl, _, bbw = bb:GetRect()
      check(arrow:GetLeft() >= bbl + bbw and arrow:GetLeft() - (bbl + bbw) <= 4,
        string.format("the To: alt menu button overlaps Postal's BlackBook button (arrow at %s, Postal ends at %s)", tostring(arrow:GetLeft()), tostring(bbl + bbw)))
      bb:Hide(); U_.UpdateMailHelper(); tickSeconds(0.1)
      check(arrow:GetLeft() >= bl + bw and arrow:GetLeft() - (bl + bw) <= 4, "the To: alt menu button is not back beside the To: box once Postal's button hides")
      rawset(_G, "Postal_BlackBookButton", nil)
      box:SetText("Someone")
      local entry = menuEntry(openMenu(arrow, "To: alt menu"), "|cff3fc7ebGoldbank|r")
      check(entry, "the To: alt menu has no Goldbank in the mage colour")
      if entry then click(entry, "To: alt menu Goldbank"); tickSeconds(0.2) end
      check(box:GetText() == "Goldbank" and uses == 0, "the To: alt menu pick did not fill only To: " .. tostring(box:GetText()))
      if PG.menu and PG.menu:IsShown() then PG.closeMenu() end
      M.Set("mailhelper", false)
      check(not arrow:IsShown(), "the To: alt menu button shown with the module off")
      M.Set("mailhelper", true)
    end
    classes["Goldbank-" .. A.Util.Realm()] = nil
    rawset(_G, "RAID_CLASS_COLORS", rawCC)
    click(panel.cog, "Mail helper cog"); tickSeconds(0.3)
    local msp = win.view.pages.settings
    check(win:IsShown() and win.view.page == "settings" and msp.section == "chat" and msp:TabOf("chat") == "mail" and msp.scroll:GetVerticalScroll() == 0,
      "the cog does not land on Settings > Chat & alerts > Mail helper")
    check(visibleTexts():find("items go to", 1, true), "Settings > Chat & alerts > Mail helper rows missing")
    checkNoErrors("mail helper settings")
    -- Blizzard-style close: MAIL_CLOSED hides MailFrame only; SendMailFrame keeps its own shown flag
    uses = 0
    win:Hide()
    PG.fireEvent("MAIL_CLOSED"); mf:Hide(); tickSeconds(0.2)
    check(sf:IsShown() and not panel:IsShown(), "Mail helper shown after the mailbox closed")
    local onClick = panel.lines[1]:GetScript("OnClick")
    if onClick then onClick(panel.lines[1], "LeftButton") end
    check(MH.Fill(1) == nil and uses == 0, string.format("a closed mailbox still used %d bag items", uses))
    sf:Hide()
    MH.SetAlt(1, "")
  end
  GetSendMailItem, C_Container.UseContainerItem = savedGet, savedUse
  checkNoErrors("mail helper")
end
-- Take gold (FAL-283): the button beside the Inbox shows on that tab only, takes only gold, moves and turns off
do
  local MH, U_ = A.MailHelper, A.UI
  local mf, sf = MailFrame, SendMailFrame
  local inboxF = CreateFrame("Frame", "InboxFrame", mf)
  inboxF:SetAllPoints()
  local saved = { GetInboxNumItems, GetInboxHeaderInfo, TakeInboxMoney, TakeInboxItem, AutoLootMailItem }
  local inbox = { { subject = "Auction successful: Silk Cloth", money = 50000 }, { subject = "storage", item = true } }
  local takes, itemTakes = {}, 0
  GetInboxNumItems = function() return #inbox end
  GetInboxHeaderInfo = function(i) local m = inbox[i]; return nil, nil, "Auction House", m.subject, m.money or 0, 0, 29, m.item, false end
  TakeInboxMoney = function(i) takes[#takes + 1] = i; table.remove(inbox, i) end
  TakeInboxItem = function() itemTakes = itemTakes + 1 end
  AutoLootMailItem = TakeInboxItem
  sf:Hide(); inboxF:Show(); mf:Show()
  PG.fireEvent("MAIL_SHOW"); tickSeconds(0.3)
  local b = U_.MailGoldButton()
  check(b and b:IsShown(), "Take gold button not shown on the Inbox tab")
  if b then
    local ml, _, mw = mf:GetRect()
    check(b:GetLeft() >= ml + mw and b:GetLeft() - (ml + mw) <= 8, "Take gold button is not beside the mail frame")
    check(b:GetText() == "Take gold (1)", "Take gold button label: " .. tostring(b:GetText()))
    local fs = b:GetFontString()
    check(fs:GetLeft() >= b:GetLeft() and fs:GetRight() <= b:GetRight(), "Take gold label overflows its button")
    PG.fire(b, "OnEnter")
    check(tipText():find("stay in your inbox", 1, true), "Take gold tooltip does not say what stays")
    GameTooltip:Hide()
    win:Hide()
    click(b, "Take gold button")
    PG.fireEvent("MAIL_INBOX_UPDATE"); tickSeconds(1)
    check(#takes == 1 and takes[1] == 1 and itemTakes == 0, string.format("Take gold took %d mails, %d items", #takes, itemTakes))
    check(#inbox == 1 and not MH.GoldRunning(), "Take gold did not finish with the stored mail left")
    -- FAL-351: no gold left, the button greys out and reads Take gold; it stays enabled, so hover and drag work
    local function greyed()
      local desat = false
      for _, r in ipairs({ b:GetRegions() }) do if r:GetObjectType() == "Texture" and r:IsDesaturated() then desat = true end end
      return b:IsEnabled() and desat and b:GetFontString():GetFontObject() == U_.Skin.Fonts.disable
    end
    check(b:GetText() == "Take gold" and greyed(), "Take gold after taking: greyed-out Take gold, got " .. tostring(b:GetText()))
    do -- the pointer over the greyed-out button still shows its tooltip
      local gx, gy = b:GetCenter()
      PG.mouseMove(4, 4); GameTooltip:Hide() -- the press above left the pointer on it
      PG.mouseMove(gx, PG.SH - gy); PG.tick(0)
      check(GameTooltip:IsShown() and GameTooltip:GetOwner() == b and tipText():find("No gold in your mail", 1, true),
        "hovering the greyed-out Take gold button shows no tooltip saying there is no gold")
      PG.mouseMove(4, 4); PG.tick(0); GameTooltip:Hide()
    end
    local chatN = #PG.chat
    click(b, "greyed-out Take gold button")
    check(not MH.GoldRunning() and #takes == 1 and #PG.chat == chatN, "a press on the greyed-out Take gold button did something")
    do -- a real drag of the greyed-out button saves its spot
      local gx, gy = b:GetCenter()
      PG.mouseDown(gx, PG.SH - gy, 1); PG.mouseMove(gx + 20, PG.SH - gy + 15); PG.mouseMove(gx + 40, PG.SH - gy + 30)
      PG.mouseUp(gx + 40, PG.SH - gy + 30, 1); tickSeconds(0.2)
      local p = U_.Settings().mailGoldPos
      check(p and p.point and greyed(), "dragging the greyed-out Take gold button did not save its spot")
      U_.ResetMailGoldPosition()
    end
    inbox[#inbox + 1] = { subject = "Auction successful: Linen Cloth", money = 1200 }
    PG.fireEvent("MAIL_INBOX_UPDATE"); tickSeconds(0.5)
    check(b:GetText() == "Take gold (1)" and not greyed() and b:GetFontString():GetFontObject() == U_.Skin.Fonts.normal,
      "gold arriving should bring back Take gold (1), not greyed out: " .. tostring(b:GetText()))
    table.remove(inbox); PG.fireEvent("MAIL_INBOX_UPDATE"); tickSeconds(0.5)
    -- the Send Mail tab hides it; dragged away, the spot is saved and comes back
    inboxF:Hide(); sf:Show(); tickSeconds(0.2)
    check(not b:IsShown(), "Take gold button shown on the Send Mail tab")
    sf:Hide(); inboxF:Show(); tickSeconds(0.2)
    check(b:IsShown(), "Take gold button not back on the Inbox tab")
    b:ClearAllPoints(); b:SetPoint("CENTER", UIParent, "CENTER", -80, 30)
    b:GetScript("OnDragStop")(b)
    local p = U_.Settings().mailGoldPos
    check(p and p.point == "CENTER" and p.x == -80 and p.y == 30, "Take gold position not saved")
    U_.UpdateMailHelper()
    local point, rel, _, x, y = b:GetPoint(1)
    check(point == "CENTER" and rel == UIParent and x == -80 and y == 30, "Take gold position not restored")
    U_.ResetMailGoldPosition()
    local _, rel2 = b:GetPoint(1)
    check(U_.Settings().mailGoldPos == nil and rel2 == mf, "Take gold reset does not put it back beside the mail frame")
    MH.SetGoldOn(false); U_.UpdateMailHelper()
    check(not b:IsShown(), "Take gold button shown with its setting off")
    MH.SetGoldOn(true); U_.UpdateMailHelper()
    check(b:IsShown(), "Take gold button not back with its setting on")
    PG.fireEvent("MAIL_CLOSED"); mf:Hide(); tickSeconds(0.2)
    check(not b:IsShown(), "Take gold button shown after the mailbox closed")
  end
  inboxF:Hide()
  GetInboxNumItems, GetInboxHeaderInfo, TakeInboxMoney, TakeInboxItem, AutoLootMailItem = unpack(saved, 1, 5)
  checkNoErrors("gold only")
end
-- FAL-329: at the gold cap the server keeps a mail's gold, so Other Activity books none of it, in either mode; with
-- room, the same press takes it and books it once
do
  local MH, pro0 = A.MailHelper, A.Mode.Pro()
  local win0 = win:IsShown()
  local view0 = ap.view
  local mf, sf, inboxF = MailFrame, SendMailFrame, InboxFrame
  local saved = { GetInboxNumItems, GetInboxHeaderInfo, GetMoney }
  -- the mail toast stays off here: the toast block below checks it on its first show
  local st = A.DB.Get().settings
  local summary0 = st.mailSummary
  st.mailSummary = false
  local cap = MH.GoldCap()
  local wallet = cap - 100
  local inbox = { { sender = "Goldbank", subject = "Tip", money = 200 } }
  GetInboxNumItems = function() return #inbox end
  GetInboxHeaderInfo = function(i) local m = inbox[i]; return nil, nil, m.sender, m.subject, m.money, 0, 29, false, true end
  GetMoney = function() return wallet end
  -- the server, a moment after the take: a take past the cap is refused whole; else the gold moves, the emptied
  -- mail goes and the inbox updates. Until then the mail stays listed, as in the client.
  PG.mailTake = function(what, i)
    local m = inbox[i]
    if what == "item" or not m or m.money <= 0 or wallet + m.money > cap then return end
    C_Timer.After(0.2, function()
      for k, x in ipairs(inbox) do if x == m then table.remove(inbox, k) end end
      wallet = wallet + m.money
      PG.fireEvent("MAIL_INBOX_UPDATE")
    end)
  end
  local function press(where)
    win:Hide()
    sf:Hide(); inboxF:Show(); mf:Show()
    PG.fireEvent("MAIL_SHOW"); tickSeconds(0.3)
    local b = A.UI.MailGoldButton()
    check(b and b:IsShown(), where .. ": Take gold button not shown")
    if b then click(b, where .. ": Take gold button") end
    tickSeconds(MH.GOLD_WAIT * (MH.GOLD_TRIES + 1) + 1)
    PG.fireEvent("MAIL_CLOSED"); mf:Hide(); inboxF:Hide(); tickSeconds(0.2)
    win:Show(); tickSeconds(0.2)
  end
  -- the Goldbank rows the Other view lists, in each mode
  local function tips(where)
    local seen
    for _, pro in ipairs({ true, false }) do
      A.Mode.Set(pro); tickSeconds(0.3)
      click(visibleButton("Activity"), where .. ": Activity tab"); tickSeconds(0.3)
      click(ap.viewButtons.other, where .. ": Other view"); tickSeconds(0.3)
      local n, shown = 0, visibleTexts():find("Goldbank", 1, true) ~= nil
      for _, r in ipairs(ap.other:Rows()) do
        if r.kind == "mail" and tostring(r.source):find("Goldbank", 1, true) then n = n + 1 end
      end
      check(seen == nil or seen == n, where .. ": the modes list different Goldbank rows")
      seen = n
      check(shown == (n > 0), where .. (pro and ", Goblinomics" or ", Ledger") .. ": the Goldbank row is "
        .. (shown and "drawn" or "not drawn") .. " with " .. n .. " listed")
    end
    return seen
  end
  press("at the cap")
  check(MH.goldLast and MH.goldLast.why == "cap", "at the cap: Take gold should stop at the gold cap, stopped: "
    .. tostring(MH.goldLast and MH.goldLast.why))
  check(#inbox == 1 and wallet == cap - 100, "at the cap: the gold should stay in the mail")
  local n = tips("at the cap")
  check(n == 0, "at the cap: Other Activity books the refused gold (" .. n .. " rows)")
  wallet = cap - 300
  press("with room")
  check(MH.goldLast and MH.goldLast.why == "done" and #inbox == 0, "with room: Take gold should take the gold")
  n = tips("with room")
  check(n == 1, "with room: Other Activity should book the gold once, has " .. n .. " rows")
  PG.mailTake = nil
  GetInboxNumItems, GetInboxHeaderInfo, GetMoney = unpack(saved, 1, 3)
  A.Mode.Set(pro0); A.MailSummary.Reset(); st.mailSummary = summary0
  if view0 and ap.view ~= view0 then click(ap.viewButtons[view0], "Activity view back"); tickSeconds(0.3) end
  if not win0 then win:Hide() end -- the next block clicks the mail frame under it
  tickSeconds(0.3)
  checkNoErrors("FAL-329 gold cap")
end
-- FAL-306: a sale mail read days after a 2 h auction shows on Activity at the auction's end, not "now"
do
  local saved = { GetInboxNumItems, GetInboxHeaderInfo, GetInboxInvoiceInfo }
  local name, fl = "Fadeleaf", "|cff1eff00|Hitem:3818::::::::|h[Fadeleaf]|h|r"
  local p = A.Posting.Add({ itemID = 3818, link = fl, qty = 1, unit = 4000, duration = 1, deposit = 10 })
  A.Posting.OnCreated(880306)
  p.t = time() - 3 * 86400 -- posted three days ago, for 2 h
  local inbox = { { subject = "Auction successful: " .. name, money = 3810,
    invoice = { "seller", name, "Bob", 4000, 1, 10, 200, 0, 0, 0, 1, false } } }
  GetInboxNumItems = function() return #inbox end
  GetInboxHeaderInfo = function(i) local m = inbox[i]; return nil, nil, "Auction House", m.subject, m.money, 0, 30, nil, true end
  GetInboxInvoiceInfo = function(i) return unpack(inbox[i].invoice, 1, 12) end
  MailFrame:Show(); PG.fireEvent("MAIL_SHOW"); tickSeconds(0.3)
  PG.fireEvent("MAIL_INBOX_UPDATE"); tickSeconds(0.3)
  inbox = {}; PG.fireEvent("MAIL_CLOSED"); MailFrame:Hide(); tickSeconds(0.3)
  GetInboxNumItems, GetInboxHeaderInfo, GetInboxInvoiceInfo = saved[1], saved[2], saved[3]
  checkNoErrors("late sale mail")
  local winShown = win:IsShown()
  if not winShown then click(AHLedgerMinimapButton, "minimap button (open the window)"); tickSeconds(0.3) end
  -- both modes, through the Activity tab (Goblinomics has it right of Ledger)
  for _, pro in ipairs({ false, true }) do
    A.Mode.Set(pro); tickSeconds(0.3)
    click(visibleButton("Activity"), "Activity tab (pro=" .. tostring(pro) .. ")"); tickSeconds(0.5)
    check(view.page == "activity", "the Activity tab did not open Activity (pro=" .. tostring(pro) .. ")")
    local apx = view.pages.activity
    click(apx.viewButtons.ah, "Auction House view")
    click(apx.searchBox.edit, "activity search")
    for ch in name:gmatch(".") do PG.char(ch) end
    tickSeconds(0.3)
    local row = rowWhere(function(d) return d.itemName == name and d.kind == "sold" end)
    check(row, "the late sale is not on the Activity list (pro=" .. tostring(pro) .. ")")
    if row then
      local when
      for i, col in ipairs(apx.feed.columns) do if col.key == "t" then when = row.cells[i].fs:GetText() end end
      when = when and when:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
      check(when == A.Util.Ago(time() - (p.t + 2 * 3600)) and when ~= A.L["now"],
        "the late sale's When should be the auction's end (2d ago), shows " .. tostring(when) .. " (pro=" .. tostring(pro) .. ")")
    end
    for _ in name:gmatch(".") do PG.key("Backspace") end
    PG.key("Escape"); tickSeconds(0.3)
  end
  A.Mode.Set(false); tickSeconds(0.3)
  if not winShown then win:Hide(); tickSeconds(0.2) end -- the next block clicks the mail frame under it
  checkNoErrors("late sale on Activity")
end
-- Take gold end to end (FAL-303): the real button, MAIL_INBOX_UPDATE and the timer ticks, no direct step calls. An
-- unread AH sale whose invoice reaches the client only with the update after it is read: the gold is taken after that
-- update, so Activity shows the full sale (buyer, cut) and no estimate.
do
  local MH, U_ = A.MailHelper, A.UI
  local mf, sf, inboxF = MailFrame, SendMailFrame, InboxFrame
  local saved = { GetInboxNumItems, GetInboxHeaderInfo, GetInboxInvoiceInfo, GetInboxText, TakeInboxMoney }
  local inbox = {
    { subject = "Auction successful: Copper Ore (2)", money = 195, daysLeft = 29.5,
      sale = { "seller", "Copper Ore", "Bob", 200, 1, 0, 5, 0, 0, 0, 2, false } },
    { subject = "storage", item = true },
  }
  local takes, invoiceOut = {}, false
  GetInboxNumItems = function() return #inbox end
  GetInboxHeaderInfo = function(i)
    local m = inbox[i]
    return nil, nil, "Auction House", m.subject, m.money or 0, 0, m.daysLeft or 29, m.item, m.opened
  end
  GetInboxText = function(i) inbox[i].opened = true; return "", nil, nil, false, inbox[i].sale ~= nil end
  GetInboxInvoiceInfo = function(i)
    local m = inbox[i]
    if m and m.sale and m.opened and invoiceOut then return unpack(m.sale, 1, 12) end
  end
  TakeInboxMoney = function(i) takes[#takes + 1] = i; table.remove(inbox, i) end
  A.Mail.InstallHooks() -- the recorder's take hooks on the mocks above
  local chat0 = #PG.chat
  sf:Hide(); inboxF:Show(); mf:Show()
  PG.fireEvent("MAIL_SHOW"); tickSeconds(0.3)
  local b = U_.MailGoldButton()
  check(b and b:IsShown() and b:IsEnabled() and b:GetText() == "Take gold (1)", "gold e2e: the button before the press: " .. tostring(b and b:GetText()))
  if b then
    PG.fire(b, "OnEnter") -- keep hovering through the entire sweep
    click(b, "Take gold button (e2e)")
    check(b:GetText() == "Stop" and b:IsEnabled() and MH.GoldRunning(), "gold e2e: the button while taking: " .. tostring(b:GetText()))
    check(#takes == 0, "gold e2e: the unread sale's gold was taken in the press, before its invoice could load")
    PG.tick(0.1) -- shorter than the step: still waiting
    check(#takes == 0 and MH.GoldRunning(), "gold e2e: the gold was taken before the step after the read")
    invoiceOut = true -- the invoice comes with the next update, before the step runs
    PG.fireEvent("MAIL_INBOX_UPDATE"); tickSeconds(1)
    check(#takes == 1 and takes[1] == 1, "gold e2e: the sale's gold taken once, after the invoice: " .. #takes)
    check(tipText():find("Taking gold: 1 mail", 1, true), "gold e2e: the status does not count the sale once")
    PG.fireEvent("MAIL_INBOX_UPDATE"); tickSeconds(1)
    check(not MH.GoldRunning() and MH.goldLast.why == "done", "gold e2e: the sweep did not finish")
    check(b:GetText() == "Take gold" and b:IsEnabled() and b:GetFontString():GetFontObject() == U_.Skin.Fonts.disable, "gold e2e: the button after taking: " .. tostring(b:GetText()))
    check(#inbox == 1 and inbox[1].subject == "storage", "gold e2e: the stored mail is not the only one left")
    check(tipText():find("No gold in your mail", 1, true), "gold e2e: the tooltip after taking does not say no gold is left")
    GameTooltip:Hide()
    -- the pointer leaves for another frame: a refresh of the button must not take over that frame's tooltip
    PG.fire(b, "OnLeave")
    GameTooltip:SetOwner(mf, "ANCHOR_RIGHT"); GameTooltip:SetText("Another frame's tip"); GameTooltip:Show()
    PG.fireEvent("MAIL_INBOX_UPDATE"); tickSeconds(0.5)
    U_.RefreshMailGold()
    check(GameTooltip:IsShown() and tipText():find("Another frame's tip", 1, true) and not tipText():find("Take gold", 1, true),
      "gold e2e: a button refresh replaced another frame's tooltip: " .. tipText())
    GameTooltip:Hide()
    check(#PG.chat == chat0, "gold e2e: a chat line appeared: " .. tostring(PG.chat[#PG.chat]))
    -- Activity: the full sale, from the invoice
    win:Show(); goTo("Activity", "activity"); tickSeconds(0.5)
    local asrch = visibleSearch()
    check(asrch, "gold e2e: the Activity search box is not on screen")
    if asrch then
      click(asrch, "activity search (gold e2e)")
      for ch in ("Copper Ore"):gmatch(".") do PG.char(ch) end
      tickSeconds(0.5)
    end
    local row = rowWhere(function(d) return d.kind == "sold" and d.itemName == "Copper Ore" and d.qty == 2 end)
    check(row, "gold e2e: Activity shows no row for the sale")
    if row then
      local shown = {}
      for _, c in ipairs(row.cells) do if c.fs and c.fs:IsVisible() then shown[#shown + 1] = c.fs:GetText() or "" end end
      shown = table.concat(shown, " ")
      check(shown:find("Copper Ore", 1, true), "gold e2e: Activity row lacks the item name: " .. shown)
      check(not shown:lower():find("estimated", 1, true), "gold e2e: the row reads as estimated: " .. shown)
      PG.fire(row, "OnEnter")
      local tip = tipText()
      check(tip:find("Buyer: Bob", 1, true) and tip:find("AH cut " .. A.Util.Coins(5, true), 1, true),
        "gold e2e: the row's tooltip lacks buyer or cut: " .. tip)
      check(not tip:lower():find("estimated", 1, true), "gold e2e: the row's tooltip says estimated: " .. tip)
      GameTooltip:Hide()
    end
    for _ in ("Copper Ore"):gmatch(".") do PG.key("Backspace") end
    tickSeconds(0.3)
    PG.fireEvent("MAIL_CLOSED"); mf:Hide(); tickSeconds(0.2)
  end
  inboxF:Hide()
  GetInboxNumItems, GetInboxHeaderInfo, GetInboxInvoiceInfo, GetInboxText, TakeInboxMoney = unpack(saved, 1, 5)
  checkNoErrors("gold e2e")
end
-- FAL-339: an expiry mail read at the mailbox closes the Journalator post that ran out, not a native post of the same
-- item and quantity still running; Activity shows the imported post's lost deposit.
do
  local mf, sf, inboxF = MailFrame, SendMailFrame, InboxFrame
  local saved = { GetInboxNumItems, GetInboxHeaderInfo, GetInboxInvoiceInfo }
  local item = "Plausible Smoke Pearl"
  local db, char, now = A.DB.Get(), A.Util.Char(), time()
  local runID, impID = A.DB.NextId(), A.DB.NextId()
  db.postings[runID] = { id = runID, t = now - 2 * 3600, state = "open", itemName = item, qty = 4, remaining = 4, unit = 30,
    deposit = 12, duration = 3, char = char, house = "Normal-Alliance" } -- 24 hours: still running
  db.postings[impID] = { id = impID, t = now - 30 * 3600, state = "imported", remaining = 0, src = "journalator",
    itemName = item, qty = 4, unit = 30, deposit = 8, char = char, house = "Normal-Alliance" }
  local inbox = { { subject = "Auction expired: " .. item .. " (4)", daysLeft = 29.99 } }
  GetInboxNumItems = function() return #inbox end
  GetInboxHeaderInfo = function(i)
    local m = inbox[i]
    return nil, nil, "Auction House", m.subject, 0, 0, m.daysLeft, true, false
  end
  GetInboxInvoiceInfo = function() return nil end
  sf:Hide(); inboxF:Show(); mf:Show()
  PG.fireEvent("MAIL_SHOW"); tickSeconds(0.3)
  PG.fireEvent("MAIL_INBOX_UPDATE"); tickSeconds(0.5)
  PG.fireEvent("MAIL_CLOSED"); mf:Hide(); inboxF:Hide(); tickSeconds(0.2)
  GetInboxNumItems, GetInboxHeaderInfo, GetInboxInvoiceInfo = unpack(saved, 1, 3)
  check(db.postings[runID].state == "open" and db.postings[runID].remaining == 4,
    "expiry e2e: the expiry mail closed the native post still running")
  check(db.postings[impID].state == "expired", "expiry e2e: the imported post that ran out did not expire")
  win:Show(); goTo("Activity", "activity"); tickSeconds(0.5)
  local asrch = visibleSearch()
  check(asrch, "expiry e2e: the Activity search box is not on screen")
  if asrch then
    click(asrch, "activity search (expiry e2e)")
    for ch in item:gmatch(".") do PG.char(ch) end
    tickSeconds(0.5)
  end
  local row = rowWhere(function(d) return d.kind == "expired" and d.itemName == item end)
  check(row, "expiry e2e: Activity shows no row for the expiry")
  if row then
    local x, y = row:GetCenter()
    PG.mouseMove(2, 2); PG.mouseMove(x, PG.SH - y); tickSeconds(0.3)
    local tip = tipText()
    check(tip:find("Deposit lost " .. A.Util.Coins(8, true), 1, true),
      "expiry e2e: the tooltip should show the imported post's lost deposit (8c): " .. tip)
    check(not tip:find("Deposit lost " .. A.Util.Coins(12, true), 1, true), "expiry e2e: the tooltip shows the running post's deposit")
    PG.mouseMove(2, 2); GameTooltip:Hide()
  end
  if asrch then
    click(asrch, "clear activity search (expiry e2e)")
    for _ in item:gmatch(".") do PG.key("Backspace") end
    PG.key("Escape"); tickSeconds(0.3)
  end
  checkNoErrors("expiry e2e")
end
-- Mail summary toast (AHL-186): the closed line, a click opens the card, every skin and the largest text keep the
-- rows inside it, it fades unless hovered, right-click closes, a drag moves it and saves the spot.
do
  local MS, MT, Sk = A.MailSummary, A.UI.MailToast, A.UI.Skin
  local theme0 = Sk.theme.name
  local AH = "Auction House"
  PG.closeSpecialWindows() -- dialogs left open above (the bug report) sit over the toast
  local function fill()
    MS.Reset()
    local function take(what, key, h) MS.Note(what, key, h) end
    take("money", "1", { sender = AH, subject = "Auction successful: Linen Cloth (20)", money = 500000 })
    take("money", "2", { sender = AH, subject = "Auction successful: Elementium Ore of Remarkably Long Naming (200)", money = 41990000 })
    take("money", "3", { sender = AH, subject = "Auction successful: Rosecap", money = 12345 })
    take("all", "4", { sender = "Altcharacter", subject = "gold", money = 10000000 })
    take("item", "5", { sender = "Vendor", subject = "ore", cod = 300000, item = "Thorium Ore", itemCount = 20 })
    take("all", "6", { sender = AH, subject = "Auction won: Silk Cloth (5)" })
    take("all", "7", { sender = AH, subject = "Auction expired: Peacebloom" })
    take("all", "8", { sender = AH, subject = "Auction canceled: Earthroot" })
  end
  local function inside(child, f, what)
    local l, b, w, h = child:GetRect()
    local L, B, W, H = f:GetRect()
    check(l and l >= L - 0.5 and l + w <= L + W + 0.5 and b >= B - 0.5 and b + h <= B + H + 0.5, what .. " stays inside the toast")
  end
  PG.mouseMove(2, 2)
  fill(); MS.Fire(); tickSeconds(0.5)
  local f = MT.Frame()
  check(f and f:IsShown(), "mail toast: shown after a visit")
  check(f:GetWidth() <= 320, "mail toast: the collapsed strip takes more than 320 units at default text size")
  check(f:GetAlpha() > 0.99, "mail toast: faded in")
  check(not f.open, "mail toast: starts closed")
  local full = MT.CountsText(MS.Summary())
  check(f.counts:IsShown() and full:find("back"), "mail toast: the counts merge expired and cancelled into back")
  check(full:find("COD") and not full:find("COD paid"), "mail toast: the counts say COD")
  -- FAL-340: the closed line is one line, the counts that do not fit folded into "+N more"; the same on a reused
  -- toast (a later show re-measures what the first one laid out), at the default and the largest text size
  local function oneLine(where)
    local _, size = f.counts:GetFont()
    check(f.counts:IsShown() and f.counts:GetStringHeight() < 2 * size, where .. ": the closed line wraps: "
      .. f.counts:GetStringHeight() .. " for a " .. size .. " font")
    check(f:GetHeight() <= 40, where .. ": the collapsed strip is taller than one line needs: " .. f:GetHeight())
    inside(f.counts, f, where .. ": collapsed counts")
    check(f:GetRight() - f.counts:GetRight() <= 4, where .. ": the invisible frame runs past its text and catches clicks")
  end
  oneLine("mail toast")
  check(f.counts:GetText():find(" more", 1, true), "mail toast: five kinds at the widest fold the last into +N more")
  for _, ts in ipairs({ A.Settings.TEXT_SIZES[#A.Settings.TEXT_SIZES], A.Settings.TEXT_SIZES[1] }) do
    PG.clickFrame(f, 2); tickSeconds(0.1)
    Sk.ApplyTextSize(ts.offset); fill(); MS.Fire(); tickSeconds(0.5)
    check(MT.Frame() == f and f:IsShown(), "mail toast: a second visit reuses the toast")
    oneLine(string.format("mail toast reused, text %+d", ts.offset))
  end
  PG.clickFrame(f, 2); tickSeconds(0.1)
  Sk.ApplyTextSize(0); fill(); MS.Fire(); tickSeconds(0.5)
  oneLine("mail toast reused, text +0")
  local closedH = f:GetHeight()
  PG.clickFrame(f); tickSeconds(0.5)
  check(f.open, "mail toast: a click opens the card")
  check(f:GetWidth() <= 320, "mail toast: opening widens the panel past 320 units at default text size")
  check(f:GetHeight() > closedH + 6 * 10, "mail toast: card grew for its rows")
  check(not f.counts:IsShown() and f.mails:IsShown(), "mail toast: open header shows the mail count, not the counts")
  check(not f.bar:IsShown(), "mail toast: no time bar while open")
  tickSeconds(10)
  check(f:IsShown(), "mail toast: open card stays")
  local rows = MT.Rows(MS.Summary())
  check(#rows == 6, "mail toast: one row per kind")
  check(rows[1][3] ~= "", "mail toast: money rows show values when there are several")
  check(rows[4][3]:find("in bags") and rows[5][3]:find("to relist"), "mail toast: item rows say where the items went")
  check(rows[1][2]:find("+1 more"), "mail toast: names past two fold into +N more")
  local classicTotal = f.total:GetText()
  for _, ts in ipairs({ A.Settings.TEXT_SIZES[1], A.Settings.TEXT_SIZES[#A.Settings.TEXT_SIZES] }) do
    Sk.ApplyTextSize(ts.offset)
    for _, skin in ipairs({ "stone", "blizzard", "terminal" }) do
      Sk.SetTheme(skin); tickSeconds(0.5)
      local where = string.format("mail toast %s text %+d", skin, ts.offset)
      check(f.total:GetText() == classicTotal, where .. ": another skin recolored the money total")
      for i = 1, #rows do
        local w = f.rows[i]
        inside(w.l, f, where .. " row " .. i .. " label"); inside(w.v, f, where .. " row " .. i .. " value")
        inside(w.d, f, where .. " row " .. i .. " detail")
        check(w.d:GetTop() <= w.v:GetBottom() + 0.5, where .. ": item names overlap the value")
      end
      inside(f.hint, f, where .. " click hint")
      checkNoErrors(where)
    end
  end
  Sk.ApplyTextSize(0); Sk.SetTheme(theme0); tickSeconds(0.5)
  PG.clickAt(f.label:GetCenter()); tickSeconds(0.5)
  check(not f.open and f.counts:IsShown(), "mail toast: a click on the top line closes the rows")
  PG.clickFrame(f, 2); tickSeconds(0.1)
  check(not f:IsShown(), "mail toast: right-click closes")

  -- fades after its time unless the mouse is over it
  PG.mouseMove(2, 2)
  MS.Fire(); tickSeconds(MT.SHOW + 1)
  check(not f:IsShown(), "mail toast: closed line fades out")
  MS.Fire(); tickSeconds(0.3)
  local cx, cy = f:GetCenter()
  PG.mouseMove(cx, PG.SH - cy); tickSeconds(MT.SHOW + 1)
  check(f:IsShown(), "mail toast: hover keeps it")

  -- drag: moves without opening, the spot is saved and used next time
  local l0, t0 = f:GetLeft(), f:GetTop()
  -- the drag starts past the threshold (5 px); the frame then follows the cursor from there
  PG.mouseDown(cx, PG.SH - cy, 1); PG.mouseMove(cx + 5, PG.SH - cy); PG.mouseMove(cx + 105, PG.SH - cy + 50)
  PG.mouseUp(cx + 105, PG.SH - cy + 50, 1); tickSeconds(0.3)
  check(not f.open, "mail toast: a drag does not open it")
  local pos = A.UI.Settings().mailToastPos
  check(pos and math.abs(f:GetLeft() - l0 - 100) < 1 and math.abs(f:GetTop() - t0 + 50) < 1, "mail toast: dragged by the cursor")
  check(pos and math.abs(pos.x - f:GetLeft()) < 1 and math.abs(pos.y - (f:GetTop() - UIParent:GetTop())) < 1, "mail toast: spot saved from the top left")
  PG.clickFrame(f, 2); MS.Fire(); tickSeconds(0.3)
  check(math.abs(f:GetLeft() - l0 - 100) < 1, "mail toast: shows again at the saved spot")
  MT.ResetPosition()
  check(A.UI.Settings().mailToastPos == nil and math.abs(f:GetLeft() - l0) < 1, "mail toast: reset position")

  -- one money row: no second copy of the total
  MS.Reset()
  MS.Note("money", "a", { sender = AH, subject = "Auction successful: Mageroyal", money = 5000 })
  MS.Note("all", "b", { sender = AH, subject = "Auction won: Swiftthistle" })
  rows = MT.Rows(MS.Summary())
  check(rows[1][3] == "", "mail toast: the only money row leaves its value to the total")

  -- Open Activity
  MS.Fire(); tickSeconds(0.3)
  PG.clickFrame(f); tickSeconds(0.5)
  PG.clickFrame(f); tickSeconds(0.3)
  check(not f:IsShown() and win:IsShown() and view.page == A.UI.PageKey("activity"), "mail toast: Open Activity opens the Activity page")

  -- A single won row with two names and a remainder must still be readable at the narrower width.
  MS.Reset()
  for i, item in ipairs({ "Basic Campfire Kit (13)", "Flint and Tinder", "Peacebloom", "Silk Cloth", "Light Feather", "Maple Seed" }) do
    MS.Note("item", tostring(i), { sender = AH, subject = "Auction won: " .. item })
  end
  MS.Fire(); tickSeconds(0.3)
  PG.clickFrame(f); tickSeconds(0.5)
  local d = f.rows[1].d
  check(f.open and f:GetWidth() <= 320 and d:GetText():find("+4 more", 1, true), "mail toast: compact won-items card loses the remainder")
  check(d:GetStringHeight() <= d:GetHeight() + 1 and (d:CanWordWrap() or d:GetStringWidth() <= d:GetWidth() + 1),
    "mail toast: won-item names clipped at the narrower width")
  inside(d, f, "mail toast: won-item detail")
  f:Hide()
  checkNoErrors("mail toast")
  MS.Reset()
end

-- Sold, won and undercut cards (FAL-297): the AH notification shows a card with the item, its count and the money
-- after the cut; in every skin and at the default and largest text the text stays inside its card and the cards do
-- not overlap; they fade unless hovered, a click closes one and the rest move up, a drag moves the stack and saves it.
do
  local AL, AC, Sk, U = A.Alerts, A.UI.AlertCard, A.UI.Skin, A.Util
  local EV = "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION"
  local db, char = A.DB.Get(), U.Char()
  local owned0 = db.owned[char]
  db.owned[char] = { t = time(), list = {
    { auctionID = 9101, itemID = 4306, qty = 20, buyout = 40200, status = 0 },
    { auctionID = 9103, itemID = 2589, ilvl = 5, suffix = 0, qty = 10, buyout = 3000, status = 0,
      link = "|cffffffff|Hitem:2589::::::::|h[Linen Cloth]|h|r" } } }
  AL.Reset()
  PG.closeSpecialWindows()
  PG.mouseMove(2, 2)
  A.Events.Dispatch(EV, 4, "Silk Cloth", 9101); tickSeconds(0.5)
  local f = AC.Shown()[1]
  check(f and f:IsShown() and f:GetAlpha() > 0.99, "alert card: a sale shows a card")
  check(f and f.title:GetText():find("Silk Cloth", 1, true) and f.title:GetText():find("x20", 1, true),
    "alert card: the item and its count in the title")
  check(f and f.detail:GetText():find(U.Coins(38190), 1, true) and f.detail:GetText():find("mail in ~1h", 1, true),
    "alert card: the money and when it arrives")
  AL.OnBid(9102, 15000)
  A.Events.Dispatch(EV, 2, "Formula: Enchant Two-Handed Weapon - Major Intellect of the Long Name", 9102)
  AL.CheckUndercuts(function(r) return { status = "undercut", under = 120, ahead = 3, cheapest = r.unit - 120, t = time() } end)
  tickSeconds(0.5)
  local cards = AC.Shown()
  check(#cards == 3, "alert card: sold, won and undercut stack: " .. #cards)
  check(cards[3] and cards[3].title:GetText():find("Linen Cloth", 1, true), "alert card: the undercut card names the item")

  local function inside(child, card, what)
    local l, b, w, h = child:GetRect()
    local cl, cb, cw, ch = card:GetRect()
    check(l and l >= cl - 0.5 and l + w <= cl + cw + 0.5 and b >= cb - 0.5 and b + h <= cb + ch + 0.5, what .. " stays inside the card")
  end
  for _, ts in ipairs({ 0, 4 }) do
    Sk.ApplyTextSize(ts)
    for _, skin in ipairs({ "stone", "blizzard", "classicdark", "terminal", "ellesmere" }) do
      Sk.SetTheme(skin); tickSeconds(0.1)
      local where = "alert card " .. skin .. " text +" .. ts
      for i, c in ipairs(AC.Shown()) do
        inside(c.icon, c, where .. " card " .. i .. " icon"); inside(c.title, c, where .. " card " .. i .. " title")
        inside(c.detail, c, where .. " card " .. i .. " detail")
        check(c.detail:GetStringHeight() <= c.detail:GetHeight() + 1, where .. " card " .. i .. ": the detail is clipped")
        check(c:GetWidth() <= AC.W + 0.5, where .. " card " .. i .. ": wider than AC.W")
        local nx = AC.Shown()[i + 1]
        if nx then check(nx:GetTop() <= c:GetBottom() + 0.5, where .. ": card " .. (i + 1) .. " overlaps card " .. i) end
      end
      checkNoErrors(where)
    end
  end
  Sk.ApplyTextSize(0); Sk.SetTheme("stone"); tickSeconds(0.1)

  -- the mouse over a card keeps it and holds the stack still; the others fade, and the stack closes up once the mouse
  -- leaves. A click closes it.
  local won = cards[2]
  local cx, cy = won:GetCenter()
  local top1, top2 = cards[1]:GetTop(), won:GetTop()
  PG.mouseMove(cx, PG.SH - cy); tickSeconds(AC.SHOW + 1)
  check(won:IsShown() and #AC.Shown() == 1 and AC.Shown()[1] == won, "alert card: hover keeps the card, the rest fade")
  check(math.abs(won:GetTop() - top2) < 1, "alert card: the hovered card stays under the cursor")
  PG.mouseMove(2, 2); tickSeconds(0.25)
  check(math.abs(won:GetTop() - top1) < 1, "alert card: the stack closes up once the mouse leaves")
  cx, cy = won:GetCenter()
  PG.mouseMove(cx, PG.SH - cy)
  PG.clickFrame(won); tickSeconds(0.3)
  check(not won:IsShown() and #AC.Shown() == 0, "alert card: a click closes the card")

  -- the next card moves up; right-click closes too
  PG.mouseMove(2, 2)
  A.Events.Dispatch(EV, 4, "Silk Cloth", 9101); A.Events.Dispatch(EV, 4, "Linen Cloth", 1); tickSeconds(0.3)
  local a, b = AC.Shown()[1], AC.Shown()[2]
  local top = a:GetTop()
  PG.clickFrame(a); tickSeconds(0.3)
  check(not a:IsShown() and AC.Shown()[1] == b and math.abs(b:GetTop() - top) < 1, "alert card: the next card moves up")
  PG.clickFrame(b, 2); tickSeconds(0.3)
  check(not b:IsShown() and #AC.Shown() == 0, "alert card: right-click closes")

  -- at most AC.MAX: the oldest go
  for i = 1, AC.MAX + 2 do A.Events.Dispatch(EV, 4, "Item " .. i, 1) end
  tickSeconds(0.3)
  check(#AC.Shown() == AC.MAX and AC.Shown()[1].title:GetText():find("Item 3", 1, true), "alert card: at most AC.MAX, the oldest go")
  for i = #AC.Shown(), 1, -1 do AC.Close(AC.Shown()[i]) end

  -- a drag moves the stack and saves the spot; the next card shows there; reset puts it back
  A.Events.Dispatch(EV, 4, "Silk Cloth", 9101); tickSeconds(0.3)
  f = AC.Shown()[1]
  local l0, t0 = f:GetLeft(), f:GetTop()
  cx, cy = f:GetCenter()
  PG.mouseDown(cx, PG.SH - cy, 1); PG.mouseMove(cx + 5, PG.SH - cy); PG.mouseMove(cx + 105, PG.SH - cy + 50)
  PG.mouseUp(cx + 105, PG.SH - cy + 50, 1); tickSeconds(0.3)
  check(f:IsShown(), "alert card: a drag does not close it")
  check(math.abs(f:GetLeft() - l0 - 100) < 1 and math.abs(f:GetTop() - t0 + 50) < 1, "alert card: dragged by the cursor")
  check(A.UI.Settings().alertPos ~= nil, "alert card: spot saved")
  AC.Close(f)
  A.Events.Dispatch(EV, 4, "Silk Cloth", 9101); tickSeconds(0.3)
  f = AC.Shown()[1]
  check(f and math.abs(f:GetLeft() - l0 - 100) < 1, "alert card: shows again at the saved spot")
  AC.ResetPosition()
  check(A.UI.Settings().alertPos == nil and f and math.abs(f:GetLeft() - l0) < 1, "alert card: reset position")
  if f then AC.Close(f) end
  checkNoErrors("alert card")
  db.owned[char] = owned0
  AL.Reset()
end

-- The layout scan sees each kind of defect on a frame set built to have exactly those, and none on a clean one.
do
  local Scan = dofile("tests/layout_scan.lua")
  local function frame(w, h, x, y, parent)
    local f = CreateFrame("Frame", nil, parent or UIParent)
    f:SetSize(w, h); f:SetPoint("TOPLEFT", parent or UIParent, "TOPLEFT", x, -y)
    return f
  end
  local function text(parent, s, x, y, w)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y); fs:SetWidth(w); fs:SetWordWrap(false); fs:SetText(s)
    return fs
  end
  local function button(parent, s, x, y)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(80, 20); b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
    b:SetNormalFontObject("GameFontNormal"); b:SetText(s)
    return b
  end
  local function kinds(host)
    local seen = {}
    for _, f in ipairs(Scan.findings(PG, { host }, {}, false)) do seen[f[1]] = f[1] end
    return seen
  end

  local clean = frame(400, 300, 20, 20)
  text(clean, "First line of text", 10, 10, 200)
  text(clean, "Second line of text", 10, 40, 200)
  button(clean, "Left", 10, 80); button(clean, "Right", 120, 80)
  local none = kinds(clean)
  check(next(none) == nil, "layout scan: a clean frame set reports " .. tostring(next(none)))
  clean:Hide()

  local bad = frame(400, 300, 20, 20)
  text(bad, "Same place one", 10, 10, 200)
  text(bad, "Same place two", 10, 12, 200)                -- text over text
  text(bad, "A long label that cannot fit its box", 10, 50, 40) -- truncated
  local covered = text(bad, "Hidden under a panel", 10, 80, 200)
  local panel = frame(200, 30, 0, 70, bad)
  panel:SetFrameLevel(bad:GetFrameLevel() + 5)
  local solid = panel:CreateTexture(nil, "ARTWORK")
  solid:SetAllPoints(panel); solid:SetColorTexture(0, 0, 0, 1) -- covered by another frame
  button(bad, "One", 10, 140); button(bad, "Two", 50, 140)  -- control over control
  text(bad, "Label across a button", 10, 190, 200)
  button(bad, "Button", 60, 185)                              -- text vs control
  local got = kinds(bad)
  for _, kind in ipairs({ "text-overlap", "truncated", "covered", "control-overlap", "text-control" }) do
    check(got[kind], "layout scan misses " .. kind)
  end
  bad:Hide()
  checkNoErrors("layout scan self-test")
end

do -- AHL-221: Settings search, the Help page, its ? button, its links and /fal help | new
  local Sk = A.UI.Skin
  local w0, h0 = win:GetSize()
  A.Mode.Set(false); A.UI.OpenPage("ledger"); tickSeconds(0.3)
  A.UI.ToggleSettings(); tickSeconds(0.3)
  local sp = view.pages.settings
  local found
  for _, r in ipairs(sp.index) do if r.text == "Text size" and r.section == "look" then found = r end end
  check(found, "the settings search index has no 'Text size' under Look")
  sp:Select("general"); tickSeconds(0.2)
  -- a hit row by "Place: label", the place being the bar it sits under
  local function hit(label)
    local place, text = label:match("^(.-): (.*)$")
    for _, r in ipairs(sp.hits.rows) do
      if r:IsShown() and r.rec.text == text and SE.SearchPlace(r.rec) == place then return r end
    end
  end
  click(sp.search.edit, "settings search box")
  check(PG.focus == sp.search.edit, "clicking the settings search box did not focus it")
  for ch in ("text size"):gmatch(".") do PG.char(ch) end
  tickSeconds(0.3)
  check(sp.hits:IsShown() and not sp.scroll:IsShown(), "typing in the settings search did not show the hits")
  click(hit("Look: Text size"), "search hit Look: Text size"); tickSeconds(0.3)
  check(sp.section == "look", "a search hit did not open Look")
  check(sp.search:GetText() == "" and not sp.hits:IsShown() and sp.scroll:IsShown(), "opening a hit did not clear the search")
  -- a row on another tab of its section opens that tab
  sp.search:SetText("undo last import"); tickSeconds(0.2)
  click(hit("Data & backups > Import: Undo last import"), "search hit Undo last import"); tickSeconds(0.3)
  check(sp.section == "data" and sp:TabOf("data") == "import", "a hit on Data & backups > Import did not open that tab")
  local undo = visibleButton("Undo last import")
  check(undo and undo:GetTop() <= sp.scroll:GetTop() + 0.5 and undo:GetBottom() >= sp.scroll:GetBottom() - 0.5,
    "the row a hit opens is not inside the visible area")
  -- Goblinomics rows only in that mode; a hit there opens its tab
  sp.search:SetText("sniper budget"); tickSeconds(0.2)
  check(sp.hits.more:GetText() == "No setting matches.", "Ledger mode searched the Goblinomics rows")
  A.Mode.Set(true); tickSeconds(0.3)
  sp.search:SetText("sniper budget"); tickSeconds(0.2)
  click(hit("Goblinomics > Sniper: Sniper budget"), "search hit Sniper budget"); tickSeconds(0.3)
  check(sp.section == "goblinomics" and SE.GoblinTab(A.UI.Settings().settingsGoblinTab) == "sniper",
    "a Goblinomics hit did not open its tab (section " .. tostring(sp.section) .. ", tab " .. tostring(A.UI.Settings().settingsGoblinTab) .. ")")
  A.Mode.Set(false); tickSeconds(0.3)
  -- Escape clears
  sp.search:SetText("scale"); tickSeconds(0.1)
  click(sp.search.edit, "settings search box (Escape)")
  PG.key("Escape"); tickSeconds(0.1)
  check(sp.search:GetText() == "" and not sp.hits:IsShown() and PG.focus ~= sp.search.edit, "Escape did not clear the settings search")
  -- the hits stay inside the panel at the smallest window and the largest text, with the rest counted
  win:SetSize(840, 498)
  Sk.ApplyTextSize(SE.TextOffset({ textSize = "large" }))
  for _, skin in ipairs({ "blizzard", "stone", "terminal" }) do
    Sk.SetTheme(skin); sp.search:SetText("s"); tickSeconds(0.3)
    local shown = 0
    for _, list in ipairs({ sp.hits.rows, sp.hits.bars }) do
      for _, r in ipairs(list) do
        if r:IsShown() then
          if list == sp.hits.rows or r.place.sec then shown = shown + 1 end
          check(r:GetBottom() >= sp.hits:GetBottom() - 0.5 and r:GetRight() <= sp.hits:GetRight() + 0.5, skin .. ": a search hit spills out of the panel")
        end
      end
    end
    check(shown > 0 and sp.hits.more:GetText():find("^Showing " .. shown .. " of "), skin .. ": the cut hits are not counted")
    check(sp.hits.more:GetBottom() >= sp.hits:GetBottom() - 0.5, skin .. ": the hits count spills out of the panel")
  end
  sp:ClearSearch()
  checkNoErrors("settings search")

  -- ## FAL-299: the sidebar under its headings, the Jump to row of a long section, the search grouped by place
  do
    local left = sp.rows.general:GetParent()
    local function plain(s) return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
    -- the sidebar top to bottom, headings in brackets; every item inside the panel and clear of the next
    local function sidebar(where)
      local items = {}
      for _, g in ipairs(SE.SECTION_GROUPS) do
        local h = sp.groupHeads[g.key].text
        if h:IsVisible() then items[#items + 1] = { "[" .. h:GetText() .. "]", h } end
      end
      for k, row in pairs(sp.rows) do if row:IsVisible() then items[#items + 1] = { k, row } end end
      table.sort(items, function(a, b) return a[2]:GetTop() > b[2]:GetTop() end)
      local keys = {}
      for i, it in ipairs(items) do
        keys[i] = it[1]
        local f, nx = it[2], items[i + 1]
        check(f:GetBottom() >= left:GetBottom() - 0.5 and f:GetTop() <= left:GetTop() + 0.5, where .. ": sidebar " .. it[1] .. " is outside its panel")
        if nx then check(f:GetBottom() >= nx[2]:GetTop() - 0.5, where .. ": sidebar " .. it[1] .. " overlaps " .. nx[1]) end
      end
      return table.concat(keys, ",")
    end
    local ledgerList = "[Set up],general,look,home,modules,keys,[Alerts & info],tooltips,chat,[Data],people,data,integrations,about"
    local goblinList = "[Set up],general,look,home,modules,keys,[Tools],goblinomics,[Alerts & info],tooltips,chat,[Data],people,data,integrations,about"
    for _, size in ipairs({ { 840, 498, "large" }, { 1200, 800, "normal" } }) do
      win:SetSize(size[1], size[2])
      Sk.ApplyTextSize(SE.TextOffset({ textSize = size[3] })); tickSeconds(0.2)
      local where = size[1] .. "x" .. size[2] .. " " .. size[3]
      local got = sidebar(where)
      check(got == ledgerList, where .. ": the Ledger sidebar reads " .. got)
      A.Mode.Set(true); tickSeconds(0.3)
      got = sidebar(where .. " Goblinomics")
      check(got == goblinList, where .. ": the Goblinomics sidebar reads " .. got)
      click(sp.rows.goblinomics, "sidebar Goblinomics"); tickSeconds(0.2)
      check(sp.section == "goblinomics" and not sp.jump:IsVisible(), where .. ": Goblinomics (it has tabs) should open with no Jump to row")
      A.Mode.Set(false); tickSeconds(0.3)
      check(size[3] == "large" or sp.rows.general:GetHeight() == 32, where .. ": the sidebar rows shrank with room to spare")
    end
    win:SetSize(840, 498)
    Sk.ApplyTextSize(SE.TextOffset({ textSize = "large" })); tickSeconds(0.2)
    click(sp.rows.integrations, "sidebar Integrations"); tickSeconds(0.2)
    check(sp.section == "integrations" and sp.rows.integrations.sel:IsVisible(), "the Integrations row did not open its section")

    -- Jump to: a long section shows its sub-headings as chips above the controls; a chip brings its heading to the top
    local jump = sp.jump
    local function chips()
      local t = {}
      for _, c in ipairs(jump.chips) do if c:IsVisible() then t[#t + 1] = c end end
      return t
    end
    for _, key in ipairs({ "chat", "tooltips" }) do
      click(sp.rows[key], "sidebar " .. key); tickSeconds(0.2)
      if sp.tabBars[key] then click(sp.tabBars[key].buttons.alerts, "Chat & alerts > Alerts tab"); tickSeconds(0.2) end
      local cs = chips()
      check(jump:IsVisible() and jump.label:IsVisible() and jump.label:GetText() == "Jump to" and #cs >= 3, key .. ": a long section shows no Jump to row")
      check(sp.scroll:GetTop() <= jump:GetBottom() + 0.5, key .. ": the controls run under the Jump to row")
      for i, c in ipairs(cs) do
        check(c:GetText() == c.rec.text and c.rec.fs:GetText() == c.rec.text:upper(), key .. ": a chip does not name its small-caps sub-heading")
        check(c:GetLeft() >= jump.label:GetRight() and c:GetRight() <= jump:GetRight() + 0.5 and c:IsEnabled(), key .. ": chip " .. c:GetText() .. " is out of its row")
        if i > 1 then
          local p = cs[i - 1]
          check(p.rec.fs:GetTop() > c.rec.fs:GetTop(), key .. ": the chips are not in page order")
          check(p:GetRight() <= c:GetLeft() + 0.5 or p:GetBottom() >= c:GetTop() - 0.5, key .. ": chips " .. p:GetText() .. " and " .. c:GetText() .. " overlap")
        end
      end
      for _, i in ipairs({ #cs, 2 }) do
        local c = cs[i]
        click(c, key .. " chip " .. c:GetText()); tickSeconds(0.1)
        local atTop = c.rec.fs:GetTop() >= sp.scroll:GetTop() - 30 or sp.scroll:GetVerticalScroll() >= sp.scroll:GetVerticalScrollRange() - 0.5
        check(sp.scroll:GetVerticalScroll() > 0 and inSettingsScroll(c.rec.fs) and atTop, key .. ": chip " .. c:GetText() .. " did not bring its heading to the top")
      end
      -- a search hides the row; clearing it brings it back
      sp.search:SetText("a"); tickSeconds(0.1)
      check(not jump:IsVisible() and sp.hits:IsVisible(), key .. ": the Jump to row shows over the search hits")
      sp:ClearSearch(); tickSeconds(0.1)
      check(jump:IsVisible() and sp.scroll:IsVisible() and sp.scroll:GetTop() <= jump:GetBottom() + 0.5, key .. ": the Jump to row did not come back after the search")
    end
    click(sp.rows.about, "sidebar About"); tickSeconds(0.2)
    check(not jump:IsVisible() and sp.scroll:GetTop() >= jump:GetTop() - 2.5, "About (short) shows a Jump to row or leaves its room empty")

    -- the search: a bar per place with its sidebar heading and count, the rows under it with the match in gold and
    -- their sub-heading; a row lands on its control, a bar opens its place
    local gold = A.UI.Skin.Color("x", "gold"):match("^|c%x%x(%x%x%x%x%x%x)"):lower()
    click(sp.search.edit, "settings search box")
    for ch in ("undo last import"):gmatch(".") do PG.char(ch) end
    tickSeconds(0.3)
    local bar, row = sp.hits.bars[1], hit("Data & backups > Import: Undo last import")
    check(bar:IsVisible() and plain(bar.text:GetText()) == "Data & backups > Import  Data" and bar.count:GetText() == tostring(bar.place.count),
      "the hit bar does not read its place, heading and count: " .. plain(bar.text:GetText()) .. " / " .. tostring(bar.count:GetText()))
    check(row and plain(row.text:GetText()) == "Undo last import" .. (row.rec.under and ("  " .. row.rec.under) or ""), "the hit row does not read its label and sub-heading")
    check(row and row:GetTop() <= bar:GetBottom() + 0.5 and row.text:GetLeft() >= bar.text:GetLeft() + 8, "the hit row is not indented under its bar")
    local golden = {}
    for _, p in ipairs(PG.drawList(true)) do
      if p.k == "t" and row and p.o == row.text and (p.c or ""):lower() == gold then golden[#golden + 1] = p.s:match("^%s*(.-)%s*$") end
    end
    check(table.concat(golden, ",") == "Undo,last,import", "the match is not drawn in gold: " .. table.concat(golden, ","))
    click(row, "hit Undo last import"); tickSeconds(0.3)
    check(sp.section == "data" and inSettingsScroll(visibleButton("Undo last import")), "the hit did not land on Undo last import")
    -- a row inside a module's block (it dims with the module) is under its tab's bar
    sp.search:SetText("take gold button beside")
    local goldRow = hit("Chat & alerts > Mail helper: Take gold button beside the Inbox")
    check(goldRow, "a Mail helper row is not under the Chat & alerts > Mail helper bar")
    sp:ClearSearch()
    sp.search:SetText("undo last import"); tickSeconds(0.2)
    click(sp.hits.bars[1], "hit bar Data & backups"); tickSeconds(0.3)
    check(sp.section == "data" and sp:TabOf("data") == "import" and not sp.hits:IsVisible() and sp.scroll:GetVerticalScroll() == 0, "the hit bar did not open Data & backups > Import at its top")
    -- several places: each row sits under the bar of its own place, the bars in sidebar order
    sp.search:SetText("price"); tickSeconds(0.2)
    local items = {}
    for _, list in ipairs({ sp.hits.bars, sp.hits.rows }) do
      for _, r in ipairs(list) do if r:IsVisible() then items[#items + 1] = r end end
    end
    table.sort(items, function(a, b) return a:GetTop() > b:GetTop() end)
    local place, bars, order = nil, 0, {}
    for i, d in ipairs(SE.SECTIONS) do order[d.key] = i end
    local lastOrder = 0
    for _, r in ipairs(items) do
      if r.place then
        bars = bars + 1
        place = r.place.place
        check(order[r.place.section] >= lastOrder, "the hit bars are not in sidebar order")
        lastOrder = order[r.place.section]
        local g = SE.SectionGroup(r.place.section)
        check(plain(r.text:GetText()) == r.place.place .. (g and ("  " .. g) or ""), "bar " .. r.place.place .. " does not name its sidebar heading")
      else
        check(place and SE.SearchPlace(r.rec) == place, "hit " .. r.rec.text .. " sits under another place's bar")
      end
    end
    check(bars >= 2, "a query over several places drew " .. bars .. " bar(s)")
    -- a bar counts every match in its place, also those past the twelve hits kept
    local beyond = false
    for _, q in ipairs({ "s", "e", "a" }) do -- the twelve kept hits can end exactly at a place's last row: try another letter then
      sp.search:SetText(q); tickSeconds(0.1)
      local all = {}
      for _, rec in ipairs((SE.Search(sp.index, q, 100000))) do local k = SE.SearchPlace(rec); all[k] = (all[k] or 0) + 1 end
      for _, b in ipairs(sp.hits.bars) do
        if b:IsVisible() then
          local want = all[b.place.place]
          check(b.count:GetText() == tostring(want), "bar " .. b.place.place .. " counts " .. tostring(b.count:GetText()) .. ", not its " .. tostring(want) .. " matches")
          if want and want > #b.place.rows + (b.place.sec and 1 or 0) then beyond = true end
        end
      end
      if beyond then break end
    end
    check(beyond, "a one-letter query should leave some place with more matches than hits kept")
    sp.search:SetText("s"); tickSeconds(0.1)
    -- a '|' in a label is drawn as it is, not taken for an escape code
    local fake = { section = "look", text = "Fake|hold row" }
    sp.index[#sp.index + 1] = fake
    sp.search:SetText("fake|hold"); tickSeconds(0.1)
    local drawn = {}
    for _, h in ipairs(sp.hits.rows) do
      if h:IsVisible() and h.rec == fake then
        for _, p in ipairs(PG.drawList(true)) do if p.k == "t" and p.o == h.text then drawn[#drawn + 1] = p.s end end
      end
    end
    check(table.concat(drawn) == "Fake|hold row", "a '|' in a label is drawn as: " .. table.concat(drawn))
    for i = #sp.index, 1, -1 do if sp.index[i] == fake then table.remove(sp.index, i) end end
    sp:ClearSearch()

    -- every indexed setting: searching its words finds it, and the hit lands with it on screen
    local function onScreen(text)
      local top, bottom = PG.SH - sp.scroll:GetTop(), PG.SH - sp.scroll:GetBottom()
      for _, p in ipairs(PG.drawList(true)) do
        local drawn = p.k == "t" and p.o and p.o.GetText and plain(p.o:GetText())
        if (drawn == text or drawn == text:upper()) and p.y >= top and p.y <= bottom then -- a sub-heading is drawn in small caps
          local f = p.o
          while f and f ~= sp.scroll do f = f:GetParent() end
          if f then return true end
        end
      end
      return false
    end
    for _, pro in ipairs({ false, true }) do
      A.Mode.Set(pro); tickSeconds(0.3)
      sp.search:SetText("s"); tickSeconds(0.1) -- builds every section
      local recs = {}
      for _, rec in ipairs(sp.index) do if rec.kind ~= "section" and (rec.section == "goblinomics") == pro then recs[#recs + 1] = rec end end
      for _, rec in ipairs(recs) do
        sp.search:SetText(rec.text) -- the hits follow each keystroke
        local r
        for _, h in ipairs(sp.hits.rows) do if h:IsVisible() and h.rec == rec then r = h end end
        check(r, "searching \"" .. rec.text .. "\" does not show its hit")
        if r then
          click(r, "hit " .. rec.text)
          check(sp.section == rec.section and onScreen(rec.text), "the hit for \"" .. rec.text .. "\" (" .. rec.section .. ") did not land on it")
        end
      end
    end
    A.Mode.Set(false); tickSeconds(0.3)
    sp:ClearSearch()

    -- the links elsewhere land on their tab
    A.UI.OpenSettings("profiles"); tickSeconds(0.3)
    check(sp.section == "general" and sp:TabOf("general") == "profiles" and inSettingsScroll(sp.profileList.frame), "OpenSettings(profiles) does not land on General > Profiles")
    A.UI.OpenSettings("mail"); tickSeconds(0.3)
    check(sp.section == "chat" and sp:TabOf("chat") == "mail" and inSettingsScroll(sp.keys.mailRoutes.control), "OpenSettings(mail) does not land on Chat & alerts > Mail helper")
    checkNoErrors("settings groups")
  end

  -- Help: the ? opens it and closes it again
  A.UI.OpenPage("ledger"); tickSeconds(0.3)
  click(view.helpBtn, "help button"); tickSeconds(0.3)
  local hp = view.pages.help
  check(view.page == "help" and hp.frame:IsShown() and not view.pages.ledger.frame:IsShown(), "the ? did not open Help")
  check(view.helpBtn.selected and not view.gear.selected, "the ? is not lit on Help")
  -- every topic fits at the smallest window and the largest text
  for _, skin in ipairs({ "blizzard", "stone", "terminal" }) do
    Sk.SetTheme(skin); tickSeconds(0.3)
    for _, t in ipairs(A.Help.Topics()) do
      click(hp.rows[t.key], "help topic " .. t.key); tickSeconds(0.1)
      check(hp.topic == t.key and hp.title:GetText() == t.title, skin .. ": help topic " .. t.key .. " not selected")
      local row = hp.rows[t.key]
      check(row:GetBottom() >= hp.frame:GetBottom() and row.name:GetStringWidth() <= row.name:GetWidth() + 0.5, skin .. ": help topic row " .. t.key .. " does not fit")
      for _, e in ipairs(hp.bodies[t.key].entries) do
        check(e.a:GetRight() <= hp.scroll:GetRight() + 0.5, skin .. ": a " .. t.key .. " answer runs past the panel")
        if e.btn and e.btn:IsShown() then check(e.btn:GetRight() <= hp.scroll:GetRight() + 0.5, skin .. ": a " .. t.key .. " link runs past the panel") end
      end
      if hp.scroll:GetVerticalScrollRange() > 0 then
        local x, y = hp.scroll:GetCenter()
        PG.wheel(x, PG.SH - y, -50)
        check(hp.scroll:GetVerticalScroll() > 0, skin .. ": help topic " .. t.key .. " does not scroll")
        -- a sale or a scan while the player reads does not jump back to the top
        local at = hp.scroll:GetVerticalScroll()
        A.Data.Changed(); tickSeconds(0.3)
        check(hp.topic == t.key and hp.scroll:GetVerticalScroll() == at, skin .. ": a data change moved help topic " .. t.key .. " back to the top")
      end
    end
  end
  Sk.ApplyTextSize(0); Sk.SetTheme("stone"); win:SetSize(w0, h0); tickSeconds(0.3)
  -- every link button goes where it says
  for _, t in ipairs(A.Help.Topics()) do
    for _, e in ipairs(hp.bodies[t.key].entries) do
      if e.btn then
        A.UI.OpenHelp(t.key); tickSeconds(0.1)
        if e.btn:IsShown() then
          e.btn:Click(); tickSeconds(0.1)
          if e.link.page then check(view.page == e.link.page, "help link '" .. e.q:GetText() .. "' did not open " .. e.link.page)
          else check(view.page == "settings" and sp.section == e.link.settings, "help link '" .. e.q:GetText() .. "' did not open Settings > " .. e.link.settings) end
        end
      end
    end
  end
  A.UI.OpenHelp("start"); tickSeconds(0.1)
  click(view.helpBtn, "help button (close)"); tickSeconds(0.3)
  check(view.page ~= "help" and view.page ~= "settings", "a second press on the ? did not leave Help")
  -- Settings > General has a way in; /fal help and /fal new open it
  A.UI.OpenSettings("general", "general"); tickSeconds(0.3)
  clickReveal(sp, "Help and what's new"); tickSeconds(0.3)
  check(view.page == "help", "Settings > General > Help and what's new did not open Help")
  A.UI.OpenPage("ledger"); A.SlashHandler("new"); tickSeconds(0.3)
  check(view.page == "help" and hp.topic == A.Help.NEW, "/fal new did not open What's new")
  check(A.DB.Get().whatsNewSeen == A.Version(), "/fal new did not mark the version seen")
  A.UI.OpenPage("ledger"); A.SlashHandler("help"); tickSeconds(0.3)
  check(view.page == "help", "/fal help did not open Help")
  A.UI.OpenPage("ledger"); tickSeconds(0.3)
  checkNoErrors("help page")
end

-- FAL-255: a row whose item the client does not know asks the client once (by id, then by name), not on every
-- draw; a posting of the name found later (a trade record: Data.Changed) still gives the icon an id
do
  local S, db = A.UI.Skin, A.DB.Get()
  local calls, realInfo, realIcon = 0, C_Item.GetItemInfoInstant, C_Item.GetItemIconByID
  local function counted(fn) return function(x, ...) if type(x) == "string" then calls = calls + 1 end return fn(x, ...) end end
  C_Item.GetItemInfoInstant, C_Item.GetItemIconByID = counted(realInfo), counted(realIcon)
  for _ = 1, 5 do S.IconFor(nil, "Nameless Wonder") end
  local first = calls
  check(first >= 1 and first <= 3, "the first draw of an unknown item name asked the client " .. first .. " times")
  for _ = 1, 5 do S.IconFor(nil, "Nameless Wonder") end
  check(calls == first, "five more draws asked the client " .. (calls - first) .. " more times")
  A.Data.OtherChanged()
  S.IconFor(nil, "Nameless Wonder")
  check(calls == first, "a loot or other-gold record made the unknown name ask again")
  local id = A.DB.NextId()
  db.postings[id] = { id = id, t = time(), itemID = 2589, itemName = "Nameless Wonder", qty = 1, state = "open", char = A.Util.Char(), house = "Realm-Alliance" }
  A.Data.Changed()
  local icon = S.IconFor(nil, "Nameless Wonder")
  check(icon == S.IconFor(2589), "a posting of the name did not give its icon (" .. tostring(icon) .. ")")
  db.postings[id] = nil
  A.Data.Changed()
  C_Item.GetItemInfoInstant, C_Item.GetItemIconByID = realInfo, realIcon
end

do -- FAL-307: Data & backups > Import Journalator history pairs each sale and expiry with the posting it closed, by
  -- deposit, quantity and price: the cheaper later post sold, the older one expired (oldest-first would swap them)
  local U, L, now = A.Util, A.L, time()
  local name = "Pairing Smoke Cloth"
  local link = "|cffffffff|Hitem:90011::::::::|h[" .. name .. "]|h|r"
  local T0, H = now - 30 * 3600, 3600
  local function src() return { character = "Aldric", realm = "Normal", faction = "Alliance" } end
  local function plain(s) return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
  JOURNALATOR_LOGS = {
    Posting = {
      { itemName = name, itemLink = link, buyout = 100, count = 5, deposit = 20, time = T0, source = src() },
      { itemName = name, itemLink = link, buyout = 80, count = 5, deposit = 16, time = T0 + 600, source = src() },
    },
    Invoices = { { invoiceType = "seller", itemName = name, count = 5, value = 400, deposit = 16, consignment = 20,
      time = T0 + H, source = src(), playerName = "Buyer" } },
    Failures = { { failedType = "expired", itemName = name, count = 5, time = T0 + 25 * H, source = src() } },
  }
  check(win:IsShown(), "the window should still be open for the Journalator import")
  if A.Mode.Pro() then click(view.gob, "return to Ledger"); tickSeconds(0.3) end
  click(view.gear, "cog"); tickSeconds(0.3)
  local sp = view.pages.settings
  click(sp.rows.data, "settings Data & backups"); tickSeconds(0.3)
  local jb = visibleButton("Import Journalator history")
  check(jb and jb:IsEnabled(), "Import Journalator history should be enabled with Journalator's logs")
  if jb then click(reveal(sp, jb), "Import Journalator history") end
  for _ = 1, 40 do
    if not A.JImport.running then break end
    PG.tick(0.25)
  end
  tickSeconds(0.5); checkNoErrors("Journalator import")
  check(not A.JImport.running, "the Journalator import did not finish")

  for _, pro in ipairs({ false, true }) do
    local mode = pro and "Goblinomics" or "Ledger"
    if A.Mode.Pro() ~= pro then click(view.gob, "Goblinomics toggle"); tickSeconds(0.3) end
    click(visibleButton("Ledger"), "Ledger tab"); tickSeconds(0.5)
    click(view.pages.ledger.allActivity, "All activity >"); tickSeconds(0.5)
    check(view.page == "activity", mode .. ": All activity > did not open Activity")
    click(visibleSearch(), "Activity search")
    for ch in name:gmatch(".") do PG.char(ch) end
    tickSeconds(0.3)
    local sold = rowWhere(function(d) return d.kind == "sold" and d.itemName == name end)
    local expiry = rowWhere(function(d) return d.kind == "expired" and d.itemName == name end)
    check(sold and expiry, mode .. ": the imported sale and expiry must be visible in Activity")
    if sold and expiry then
      local cells = {}
      for _, c in ipairs(sold.cells or {}) do cells[#cells + 1] = c.fs and c.fs:GetText() or "" end
      local row = plain(table.concat(cells, " "))
      for _, want in ipairs({ name, " 5 ", plain(U.CoinsShort(80)) }) do
        check(row:find(want, 1, true), mode .. ": the sale row should show " .. want .. ": " .. row)
      end
      local x, y = sold:GetCenter()
      PG.mouseMove(2, 2); PG.mouseMove(x, PG.SH - y); tickSeconds(0.3)
      local tip = tipText()
      check(tip:find(name, 1, true) and tip:find(L["Received %s, AH cut %s"]:format(U.Coins(416, true), U.Coins(20, true)), 1, true),
        mode .. ": the sale tooltip should show its item and the 16c deposit refunded with the gross: " .. tip)
      x, y = expiry:GetCenter()
      PG.mouseMove(2, 2); PG.mouseMove(x, PG.SH - y); tickSeconds(0.3)
      tip = tipText()
      check(tip:find(L["Deposit lost %s"]:format(U.Coins(20, true)), 1, true),
        mode .. ": the expiry should lose the 20c deposit of the older post it closed: " .. tip)
      PG.clickFrame(sold, 2); tickSeconds(0.3)
      check(visibleTexts():find("Keep this item", 1, true), mode .. ": the paired sale should take its post's item (item actions)")
      PG.key("Escape")
    end
    click(visibleSearch(), "clear Activity search")
    for _ = 1, #name do PG.key("Backspace") end
    PG.key("Escape"); tickSeconds(0.3)
    checkNoErrors(mode .. ": imported Journalator records in Activity")
  end

  -- Stats > By item: the post hint counts the sold post at or below the sale price and the expired one above it
  goItems()
  click(ip.searchBox.edit, "By item search box")
  for ch in name:gmatch(".") do PG.char(ch) end
  tickSeconds(0.5)
  local irow = rowWhere(function(d) return d.itemName == name end)
  check(irow, "Stats > By item should list the imported item")
  if irow then
    local x, y = irow:GetCenter()
    PG.mouseMove(2, 2); PG.mouseMove(x, PG.SH - y); tickSeconds(0.3)
    local tip = plain(tipText()):gsub("%s+", " ")
    for _, want in ipairs({ L["~%s to sell"]:format(L["<1h"]), L["at or below"] .. " 100%", L["above"] .. " 0%" }) do
      check(tip:find(want, 1, true), "the By item post hint should say " .. want .. ": " .. tip)
    end
  end
  click(ip.searchBox.edit, "By item search box")
  for _ = 1, #name do PG.key("Backspace") end
  tickSeconds(0.3)
  JOURNALATOR_LOGS = nil
  checkNoErrors("Journalator import in the UI")
end

-- FAL-396: a range with under two priced days (Today, 24 hours) widens the Market chart to the last 7 days and says so;
-- the plot runs to the chart's right edge unless a value axis is drawn there, with no empty 0 / 1 axis; a note instead of
-- the price panel spans the whole chart, the axis column included, and wraps evenly and uncut
do -- last, because it moves the mock clock past events that sit at the edge of a range
  A.Mode.Set(false); goTo("Market", "market")
  local firstItem = rowWhere(function(d) return d.kind == "item" end)
  if firstItem then mv:Select(firstItem._pgData.key) end
  tickSeconds(0.3)
  local det, ch = mv.detail, mv.detail.chart
  local range0 = A.UI.Settings().range -- nil when never picked: the default follows the mode
  local names = { ["1d"] = "24 hours", ["7d"] = "7 days", ["30d"] = "30 days", ["90d"] = "90 days", all = "All time" }
  local Sk, w0, h0 = A.UI.Skin, win:GetSize()
  -- what the chart drew: where the plot ends and starts, and its texts
  local function drawn(where)
    local plotRight, plotTop, tags = 0, -1e9, {}
    for _, r in ipairs({ ch.canvas:GetRegions() }) do
      if r:IsShown() then
        if r._cname == "FontString" then
          local t = r:GetText()
          if t and t ~= "" then tags[#tags + 1] = r end
        elseif (r:GetWidth() or 0) > 100 then
          plotRight = math.max(plotRight, r:GetRight()); plotTop = math.max(plotTop, r:GetTop())
        end
      end
    end
    check(plotRight > 0, where .. ": the chart drew no plot")
    local axis = {}
    for _, r in ipairs(tags) do
      if r:GetLeft() >= plotRight - 1 then axis[#axis + 1] = r:GetText() end
    end
    return plotRight, plotTop, tags, axis
  end
  local function textOf(tags, text) for _, r in ipairs(tags) do if r:GetText() == text then return r end end end
  local function plotEdge(where)
    local plotRight, _, _, axis = drawn(where)
    if #axis == 0 then
      check(ch.frame:GetRight() - plotRight <= 12, where .. ": an empty strip of " .. math.floor(ch.frame:GetRight() - plotRight) .. " px at the right of the plot")
    end
  end
  -- the note instead of the price panel: across the whole chart (or wrapped evenly), uncut, and no axis without data
  local function messageEdge(where, bars)
    local plotRight, _, tags, axis = drawn(where)
    local right = ch.frame:GetRight()
    local r = textOf(tags, ch.spec.message)
    check(r, where .. ": the note is not drawn")
    if r then
      local lay = PG.textLayout(r, r:GetWidth())
      check(r:GetLeft() >= ch.frame:GetLeft() and r:GetRight() <= right + 0.5, where .. ": the note leaves the chart")
      check(not lay.cut, where .. ": the note is cut off")
      if #lay.lines == 1 then
        check(r:GetRight() >= right - 12, where .. ": the note does not span the chart (" .. r:GetLeft() .. "-" .. r:GetRight() .. " of " .. ch.frame:GetLeft() .. "-" .. right .. ")")
      else
        check(lay.lines[#lay.lines].w >= lay.lines[1].w * 0.4, where .. ": the note wraps unevenly (" .. lay.lines[#lay.lines].w .. " after " .. lay.lines[1].w .. ")")
      end
    end
    if bars then check(#axis > 0, where .. ": the volume scale is missing")
    else
      check(#axis == 0, where .. ": an axis with no data beside the note: " .. table.concat(axis, " "))
      check(right - plotRight <= 12, where .. ": an empty strip of " .. math.floor(right - plotRight) .. " px beside the note")
    end
  end

  -- the real UI: every range, Supply on and off
  for _, supply in ipairs({ true, false }) do
    if A.Indicators.Config(A.DB.Get().settings).supply ~= supply then click(visibleButton("Supply"), "Supply toggle") end
    for _, r in ipairs({ "1d", "7d", "30d", "90d", "all" }) do
      click(menuEntry(openMenu(view.rangeDrop, "range menu"), names[r]), "range " .. names[r]); tickSeconds(0.4)
      plotEdge("market range " .. r .. " supply " .. tostring(supply))
    end
  end

  -- one day of range, many days of history: the chart widens, says why, and the header keeps the range
  click(menuEntry(openMenu(view.rangeDrop, "range menu"), names["1d"]), "range 24 hours"); tickSeconds(0.3)
  local sel0, widened = mv.sel, 0
  for _, small in ipairs({ false, true }) do -- and at the smallest window with the largest text
    if small then Sk.ApplyTextSize(4); win:SetSize(840, 498); tickSeconds(0.3) end
    for _, row in ipairs(mv.results.rows or {}) do
      if row.kind == "item" then
        local where = "market item " .. tostring(row.key) .. " 1d" .. (small and " smallest window" or "")
        mv:Select(row.key); tickSeconds(0.3)
        plotEdge(where)
        if #(A.History.History(row.key) or {}) >= 2 then
          widened = widened + 1
          local spec = ch.spec
          check(not spec.message, where .. ": a range with days of history beyond it draws no chart: " .. tostring(spec.message))
          check(spec.price and #spec.price.pts >= 2, where .. ": the chart has under two price points")
          check(spec.note and spec.note:find(view.rangeDrop:GetText(), 1, true) and not spec.note:find("Auctionator", 1, true),
            where .. ": the note does not name the range: " .. tostring(spec.note))
          local plotRight, plotTop, tags = drawn(where)
          local r = spec.note and textOf(tags, spec.note)
          check(r, where .. ": the range note is not drawn")
          if r then
            check(r:GetLeft() >= ch.frame:GetLeft() and r:GetRight() <= ch.frame:GetRight() + 0.5 and not PG.textLayout(r, r:GetWidth()).cut,
              where .. ": the range note leaves the chart or is cut off")
            check(r:GetBottom() >= plotTop - 0.5, where .. ": the range note covers the plot")
          end
        end
      end
    end
  end
  check(widened > 0, "no item with days of history to check the widened chart on")

  -- a note instead of the price panel (the whole history has under two days): across the chart, no stray axis
  local hint = A.L["Not enough history \226\128\148 raise Auctionator's price history days"] .. " " .. A.L["(now %s)"]:format(21)
  local none = { { day = 1, a = 0, b = 0 } }
  for _, small in ipairs({ false, true }) do
    if small then Sk.ApplyTextSize(4); win:SetSize(840, 498) else Sk.ApplyTextSize(0); win:SetSize(w0, h0) end
    tickSeconds(0.3)
    local where = "the Auctionator hint" .. (small and " at the smallest window" or "")
    ch:SetData({ xmin = 1, xmax = 1, points = { { day = 1 } }, formatX = tostring, message = hint,
      bars = { mode = "stack", ymin = 0, ymax = 1, pts = none, labels = { "1", "0" } } })
    tickSeconds(0.3); messageEdge(where .. ", empty volume")
    ch:SetData({ xmin = 1, xmax = 1, points = { { day = 1 } }, formatX = tostring, message = hint,
      bars = { mode = "stack", ymin = 0, ymax = 5, pts = { { day = 1, a = 5, b = 0 } }, labels = { "5", "0" } } })
    tickSeconds(0.3); messageEdge(where .. ", with sales", true)
  end
  Sk.ApplyTextSize(0); win:SetSize(w0, h0)
  mv:Select(sel0)
  A.UI.Settings().range = range0; view:Refresh(); tickSeconds(0.4)
  det:Refresh(); tickSeconds(0.3); checkNoErrors("FAL-396 chart edge")
end
do -- Ledger page Settings can link the picks; the header button uses the same preference.
  A.Mode.Set(false)
  A.UI.OpenPage("ledger"); tickSeconds(0.3)
  local function homeSettings()
    click(view.gear, "Settings"); tickSeconds(0.3)
    local sp = view.pages.settings
    click(sp.rows.home, "Settings > Ledger page"); tickSeconds(0.3)
    return sp
  end
  -- FAL-420: an open Other or fold row fades its Net (the rows under it repeat the amount), full again when closed
  local function parentFade(where)
    local n = 0
    local flowPanel = lp.flow.panel -- the rows are 21 px: scroll the list until an Other or fold row shows
    local wheel = flowPanel:GetScript("OnMouseWheel")
    for _ = 0, 12 do
      for _, r in ipairs(lp.flow.rows) do
        local d = visible(r) and r.d
        if d and (d.fold or (d.kids and #d.kids > 0)) then
          -- the same frame after each click: the rows above it do not move (a fold row's d is rebuilt on each fill)
          n = n + 1
          local name = where .. ": " .. tostring(d.label or "the fold row")
          click(r, name .. " open"); tickSeconds(0.2)
          check(r.net:GetAlpha() == 0.25 and r.label:GetText():find(" -", 1, true), name .. ": the open row's Net should fade to 0.25")
          click(r, name .. " close"); tickSeconds(0.2)
          check(r.net:GetAlpha() == 1 and r.label:GetText():find(" +", 1, true), name .. ": the closed row's Net should be back to full")
        end
      end
      if n > 0 then break end
      wheel(flowPanel, -1)
    end
    for _ = 1, 12 do wheel(flowPanel, 1) end
    check(n > 0, where .. ": no Other or fold row to open")
  end
  local sp = homeSettings()
  click(sp.homePicks.homeLedger.detailed, "Detailed in Ledger mode")
  A.UI.OpenPage("ledger"); tickSeconds(0.3)
  check(#lp.tiles == 5 and visible(lp.wealth.panel) and not visible(lp.ribbon.frame),
    "Detailed in Ledger mode has five tiles and Wealth without the ribbon")
  parentFade("Detailed, Ledger mode")
  local source
  for _, r in ipairs(lp.flow.rows) do
    if visible(r) and r.d.key == "ah" then source = r; break end
  end
  if source then
    local x, y = source:GetCenter()
    PG.mouseMove(x, PG.SH - y); tickSeconds(0.3)
    local lit, dimmed = false, false
    for _, bar in ipairs(lp.chart.bars) do
      lit = lit or bar.key == "ah" and bar.tex:GetAlpha() == 1
      dimmed = dimmed or bar.key ~= "ah" and bar.tex:GetAlpha() < 1
    end
    check(lit and dimmed, "hovering Auction house lights its bars and dims other sources")
    PG.mouseMove(1, 1); tickSeconds(0.3)
  else fail("no Auction house source to hover in Detailed") end
  -- the Gold view leaves Wealth and the flow list as they are; Profit brings the link between the list and the bars back
  click(lp.chartButtons.gold, "Detailed chart: Gold"); tickSeconds(0.3); checkNoErrors("Detailed chart: Gold")
  check(visible(lp.goldChart.frame) and not visible(lp.chart.frame) and visible(lp.wealth.panel) and visible(lp.flow.panel)
    and lp.chart.onHover == nil, "Detailed: the Gold view should replace the chart only")
  click(lp.chartButtons.profit, "Detailed chart: Profit"); tickSeconds(0.3); checkNoErrors("Detailed chart: Profit")
  check(visible(lp.chart.frame) and not visible(lp.goldChart.frame) and lp.chart.onHover ~= nil and #lp.chart.bars > 0,
    "Detailed: Profit should bring the profit chart and its link back")
  if source then
    local x, y = source:GetCenter()
    PG.mouseMove(x, PG.SH - y); tickSeconds(0.3)
    local lit, dimmed = false, false
    for _, bar in ipairs(lp.chart.bars) do
      lit = lit or bar.key == "ah" and bar.tex:GetAlpha() == 1
      dimmed = dimmed or bar.key ~= "ah" and bar.tex:GetAlpha() < 1
    end
    check(lit and dimmed, "after Gold and back, hovering Auction house still lights its bars")
    PG.mouseMove(1, 1); tickSeconds(0.3)
  end
  click(lp.wealth.stashLink, "Bags > Stash"); tickSeconds(0.3)
  check(view.page == "bags" and view.pages.bags.columns:View() == "stash", "Held stock opens the Bags Stash view")
  sp = homeSettings()
  click(sp.homePicks.homeGob.simple, "Simple in Goblinomics")
  click(view.gob, "Goblinomics switch"); tickSeconds(0.3)
  A.UI.OpenPage("ledger"); tickSeconds(0.3)
  check(#lp.tiles == 3 and visible(lp.ribbon.frame), "Simple still gets the Goblinomics ribbon")
  sp = homeSettings()
  click(sp.homeSame, "Same layout in both modes")
  click(sp.homePicks.homeGob.detailed, "Detailed shared layout")
  A.UI.OpenPage("ledger"); tickSeconds(0.3)
  parentFade("Detailed, Goblinomics mode")
  click(view.gob, "Ledger mode switch"); tickSeconds(0.3)
  A.UI.OpenPage("ledger"); tickSeconds(0.3)
  check(#lp.tiles == 5 and not visible(lp.ribbon.frame), "shared pick reaches the other mode without its ribbon")
  click(lp.layoutButtons.simple, "Simple from the page header"); tickSeconds(0.3)
  check(#lp.tiles == 3 and not visible(lp.wealth.panel), "the header switch restores Simple's Net worth")
  checkNoErrors("home layout picks")
end
do -- a wrapped tooltip line takes all its lines' height: the line under it starts below it
  GameTooltip:SetOwner(UIParent, "ANCHOR_CURSOR")
  GameTooltip:SetText("Wrapped tooltip")
  GameTooltip:AddLine(("a long reason that has to wrap over several lines "):rep(4), 1, 1, 1, true)
  GameTooltip:AddLine("the line under it")
  GameTooltip:Show(); tickSeconds(0.1)
  local long, under = GameTooltip._fs[2], GameTooltip._fs[3]
  check(long:GetStringHeight() > under:GetStringHeight() * 2, "wrapped tooltip: the long line did not wrap: " .. long:GetStringHeight())
  check(under:GetTop() <= long:GetBottom() + 0.5,
    ("wrapped tooltip: the next line overlaps the wrapped one (top %.1f, wrapped bottom %.1f)"):format(under:GetTop(), long:GetBottom()))
  check(GameTooltip:GetBottom() <= math.min(long:GetBottom(), under:GetBottom()), "wrapped tooltip: a line hangs below the tooltip")
  GameTooltip:Hide()
end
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
