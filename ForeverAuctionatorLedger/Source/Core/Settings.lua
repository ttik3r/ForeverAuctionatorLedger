-- Settings logic shared by the docked settings panel and the Blizzard Options page: UI scale and
-- text size choices, section state, the two resets, key-binding strings and the confirm popups.
-- Pure data and helpers; the UI lives in UI/SettingsPage.lua and UI/Options.lua.
local A = FAL
local L = A.L
local SE = {}
A.Settings = SE

SE.ACTION = "FAL_TOGGLE" -- the binding in Bindings.xml

-- Window and Auction House panel scale choices (1 = 100%).
SE.SCALES = { 0.8, 0.9, 1.0, 1.1, 1.2 }

-- Text size: a point offset added to every addon font (UI/Skin.lua S.ApplyTextSize).
SE.TEXT_SIZES = {
  { key = "smaller", label = L["Smaller"], offset = -2 },
  { key = "small", label = L["Small"], offset = -1 },
  { key = "normal", label = L["Normal"], offset = 0 },
  { key = "large", label = L["Large"], offset = 2 },
}
SE.DEFAULT_TEXT_SIZE = "normal"

-- Font: the face of every addon font. "ellesmere" is EllesmereUI's UI font while EllesmereUI is loaded
-- (Integration/Ellesmere.lua), "game" the game's fonts. Missing means EllesmereUI; the choice shows only while
-- EllesmereUI is loaded.
SE.FONTS = { { key = "game", label = L["Game default"] }, { key = "ellesmere", label = "EllesmereUI" } }

-- Sidebar headings of the Settings page, grouped by task, in list order (FAL-299). A section names its heading in
-- `group`; About has none and sits on its own under a rule at the end.
SE.SECTION_GROUPS = {
  { key = "setup", label = L["Set up"] },
  { key = "tools", label = L["Tools"] },
  { key = "alerts", label = L["Alerts & info"] },
  { key = "data", label = L["Data"] },
}

-- Sections of the Settings page, in list order (grouped under SE.SECTION_GROUPS): icon file and the one-line
-- description under the title. Goblinomics is listed only in Goblinomics mode, so Ledger mode shows eleven of the twelve.
SE.SECTIONS = {
  { key = "general", group = "setup", label = L["General"], icon = "Interface\\Icons\\INV_Misc_Gear_01",
    desc = L["Goblinomics, what opens first, the time range, how gold is counted and profiles."] },
  { key = "look", group = "setup", label = L["Look"], icon = "Interface\\Icons\\INV_Misc_Eye_01",
    desc = L["Skin, font, window scale and text size."] },
  { key = "home", group = "setup", label = L["Ledger page"], icon = "Interface\\Icons\\INV_Misc_Map_01",
    desc = L["The Ledger page's layout in each mode: Simple or Detailed."] },
  { key = "modules", group = "setup", label = L["Modules"], icon = "Interface\\Icons\\INV_Misc_Rune_01",
    desc = L["Turn pages, Goblinomics tools and the add-ons around the game on or off."] },
  { key = "keys", group = "setup", label = L["Key bindings"], icon = "Interface\\Icons\\INV_Misc_Key_03",
    desc = L["Keys for the window and the Sniper."] },
  { key = "goblinomics", group = "tools", label = L["Goblinomics"], icon = "Interface\\Icons\\INV_Misc_Coin_02", pro = true,
    desc = L["Sniper, Deals, Crafts, Plan, Vendor and the AH panel."] },
  { key = "tooltips", group = "alerts", label = L["Tooltips"], icon = "Interface\\Icons\\INV_Misc_Note_01", module = "tooltip",
    desc = L["Build the Ledger block on item tooltips."] },
  { key = "verdict", group = "alerts", label = L["Sell verdict"], icon = "Interface\\Icons\\INV_Misc_Coin_01",
    desc = L["How the AH, vendor and disenchant advice is worked out, on item tooltips and in My Bags."] },
  { key = "chat", group = "alerts", label = L["Chat & alerts"], icon = "Interface\\Icons\\INV_Misc_Bell_01",
    desc = L["Mail warning and summary, price checks and debug messages."] },
  { key = "people", group = "data", label = L["Characters & tags"], icon = "Interface\\Icons\\INV_Misc_GroupNeedMore",
    desc = L["Characters left out of totals, item tags, Watchlist groups, and kept and ignored items."] },
  { key = "data", group = "data", label = L["Data & backups"], icon = "Interface\\Icons\\INV_Misc_Bag_08",
    desc = L["Export, import, backups, archive, price history and erasing your records."] },
  { key = "integrations", group = "data", label = L["Integrations"], icon = "Interface\\Icons\\INV_Misc_Wrench_01",
    desc = L["The addons the Ledger works with while you play."] },
  { key = "about", label = L["About"], icon = "Interface\\Icons\\INV_Misc_Book_09",
    desc = L["Version, how to report a bug or ask for help, and the Discord."] },
}

-- The sidebar heading a section sits under, or nil (About).
function SE.SectionGroup(key)
  for _, d in ipairs(SE.SECTIONS) do
    if d.key == key then
      for _, g in ipairs(SE.SECTION_GROUPS) do if g.key == d.group then return g.label end end
    end
  end
end

SE.DEFAULT_SECTION = "general"

-- Section keys an older version stored in settings.settingsSection, and the section that holds them now.
SE.SECTION_ALIAS = { display = "look", alerts = "chat", recorder = "data", characters = "people", tags = "people", mail = "chat", de = "chat", profiles = "general" }

-- A section name that also names a tab inside its section: the page opens that tab.
SE.BLOCK_ALIAS = { mail = "mail", de = "de", profiles = "profiles" }

-- Sub-tabs of the Goblinomics section, in order; the chosen one is settings.settingsGoblinTab. module: the module
-- (A.Modules) the tab's settings belong to; they grey out, with a banner, while it is off.
SE.GOBLIN_TABS = {
  { key = "sniper", label = L["Sniper"], module = "sniper" },
  { key = "picks", label = L["Deals"], module = "sniper" },
  { key = "crafts", label = L["Crafts"], module = "crafts" },
  { key = "vendor", label = L["Vendor"], module = "vendor" },
}
SE.DEFAULT_GOBLIN_TAB = "sniper"

-- Tabs of the long sections, in order (the first is the default). Goblinomics keeps its tab in settings.settingsGoblinTab,
-- the others for the session. module: as in SE.GOBLIN_TABS.
SE.TABS = {
  general = { { key = "general", label = L["General"] }, { key = "profiles", label = L["Profiles"] } },
  goblinomics = SE.GOBLIN_TABS,
  chat = { { key = "alerts", label = L["Alerts"] }, { key = "mail", label = L["Mail helper"], module = "mailhelper" },
    { key = "de", label = L["Disenchant helper"], module = "disenchant" } },
  people = { { key = "chars", label = L["Characters"] }, { key = "tags", label = L["Tags"] },
    { key = "groups", label = L["Watchlist groups"] }, { key = "kept", label = L["Kept items"] },
    { key = "ignored", label = L["Ignored items"] } },
  data = { { key = "export", label = L["Export"] }, { key = "import", label = L["Import"] }, { key = "backups", label = L["Backups"] },
    { key = "prices", label = L["Price history"] }, { key = "danger", label = L["Danger"] } },
}

-- The tab of section to show for key: key when the section has it, else its first tab (nil: no tabs).
function SE.Tab(section, key)
  if section == "goblinomics" then return SE.GoblinTab(key) end
  local tabs = SE.TABS[section]
  if not tabs then return nil end
  for _, t in ipairs(tabs) do if t.key == key then return key end end
  return tabs[1].key
end

-- The tab entry of section named key, or nil.
function SE.TabDef(section, key)
  for _, t in ipairs(SE.TABS[section] or {}) do if t.key == key then return t end end
end

function SE.GoblinTab(key)
  for _, t in ipairs(SE.GOBLIN_TABS) do if t.key == key then return key end end
  return SE.DEFAULT_GOBLIN_TAB
end

-- Where the player changes every settings key the addon reads: { section, tab } (no tab: above the tabs of a section
-- that has them, or a section with none). The Settings page tags the
-- control it builds for each key; tests check that the page and this table agree and that the source reads no
-- key that is in neither this table nor SE.NO_CONTROL.
SE.WHERE = {
  skin = { "look" }, font = { "look" }, scale = { "look" }, textSize = { "look" },
  homeLedger = { "home" }, homeGob = { "home" }, homeSame = { "home" },
  goblinomics = { "general", "general" }, ahGoblinomics = { "general", "general" }, defaultTab = { "general", "general" },
  range = { "general", "general" }, includeTransfers = { "general", "general" }, flipsSameChar = { "general", "general" },
  settingsExpand = { "general", "general" },
  whatsNewPopup = { "general", "general" },
  modules = { "modules" },
  tooltip = { "tooltips" },
  verdictMargin = { "verdict" }, verdictPriceNow = { "verdict" }, verdictDEMargin = { "verdict" }, verdictRelist = { "verdict" },
  verdictStackChance = { "verdict" }, verdictJunk = { "verdict" }, trendSmooth = { "verdict" }, bagsWaitMark = { "verdict" },
  mailExpiryDays = { "chat", "alerts" }, deEpics = { "chat", "de" }, deSoulUnusable = { "chat", "de" }, deSkipSold = { "chat", "de" }, deAfterMail = { "chat", "de" }, mailRoutes = { "chat", "mail" }, mailNoFallback = { "chat", "mail" }, mailGold = { "chat", "mail" }, mailSummary = { "chat", "alerts" }, mailToastPos = { "chat", "alerts" }, priceCheck = { "chat", "alerts" }, dealChime = { "chat", "alerts" }, flashOnDeal = { "chat", "alerts" }, fadeMoving = { "chat", "alerts" }, fadeMovingPct = { "chat", "alerts" }, bagBadges = { "chat", "alerts" }, bagBadgeCorner = { "chat", "alerts" },
  priceCheckChannels = { "chat", "alerts" }, debug = { "chat", "alerts" },
  alertSold = { "chat", "alerts" }, alertWon = { "chat", "alerts" }, alertUndercut = { "chat", "alerts" },
  alertSound = { "chat", "alerts" }, alertPos = { "chat", "alerts" }, alertDrop = { "chat", "alerts" },
  alertDropMin = { "chat", "alerts" }, cancelSkipsLeave = { "chat", "alerts" },
  sniperDefaultPct = { "goblinomics", "sniper" }, sniperBudget = { "goblinomics", "sniper" },
  sniperMaxAgeDays = { "goblinomics", "sniper" }, sniperShowRisky = { "goblinomics", "sniper" },
  sniperWheel = { "goblinomics", "sniper" }, dealMinProfit = { "goblinomics" },
  sniperAfford = { "goblinomics", "sniper" }, sniperReserve = { "goblinomics", "sniper" },
  sniperSpendCap = { "goblinomics", "sniper" }, sniperBagCheck = { "goblinomics", "sniper" },
  sniperAsk = { "goblinomics", "sniper" }, sniperAskAbove = { "goblinomics", "sniper" },
  sniperMinVolume = { "goblinomics", "picks" },
  sniperScanTop = { "goblinomics", "picks" },
  craftBatch = { "goblinomics", "crafts" }, craftMinProfit = { "goblinomics", "crafts" },
  vendorMargin = { "goblinomics", "vendor" }, vendorGear = { "goblinomics", "vendor" },
  ignoredChars = { "people", "chars" }, watchGroups = { "people", "groups" },
  recordPrices = { "data", "prices" }, recordAllPrices = { "data", "prices" }, candleDays = { "data", "prices" }, candleWeeks = { "data", "prices" },
  archiveMonths = { "data", "backups" },
  useSkillUp = { "integrations" }, usePolestar = { "integrations" },
}

-- Keys with no control on the Settings page, and why: state a page keeps for itself, a place on screen, or
-- something edited where it is used.
SE.NO_CONTROL = {
  settingsSection = "the Settings page's own selection",
  settingsGoblinTab = "the Settings page's own selection",
  goblinHintSeen = "first-run pointer flag",
  watchKindsV = "one-time migration mark (DB.MigrateSettings): groups made by Watch these carry their kind",
  goldTab = "the Goblinomics page's last tool",
  sniperView = "the Sniper page's own view switch",
  vendorView = "the Vendor list's own view switch",
  cratesView = "the Crates list's own view switch",
  learnScope = "the Can learn list's own scope switch (Can learn now, All recipes)",
  learnProf = "the Can learn list's own profession filter",
  craftUnlearned = "the Crafts list's own Known recipes only switch (on unless true)",
  activityView = "the Activity page's own view switch",
  farmingView = "the Farming page's own view switch",
  bagsView = "the Bags page's own view switch (Sell action, Stash)",
  serviceTips = "edited where it is used: the Services helper's Your tip column",
  servicePost = "edited where it is used: the Services helper's ticks (what Post to Trade posts)",
  bagsWindow = "the Bags page's own change window switch (24h, 72h, 7d)",
  bagsNoPct = "the Bags page's own % chip",
  bagsNoNames = "the Bags page's own person chip (Stash character names)",
  columns = "list column widths, hidden columns and column order (drag a header edge, right-click a header; Reset columns there)",
  statsSection = "the Stats page's own section",
  planInvest = "typed on the Plan page, with Quick and Week",
  planHorizon = "Quick and Week on the Plan page",
  planMinProfit = "the Min profit box on the Plan page, right of Invest",
  planKindsOff = "the tool chips (Buy, Craft, Disenchant, Vendor) of the Plan page's filter row",
  planRisk = "the confidence menu of the Plan page's filter row",
  sniperMinProfit = "the Min profit box on the Sniper tab, Recommended view (profit per unit after the AH cut)",
  sniperMaxPrice = "the Max price box on the Sniper tab, Recommended view (price now per unit)",
  marketInd = "the Market chart's own toggles",
  marketGroup = "the Market page's own view state",
  marketCat = "the Market page's own view state",
  marketSub = "the Market page's own view state",
  marketQuality = "the Market page's own view state",
  marketReqMin = "the Market page's own view state",
  marketReqMax = "the Market page's own view state",
  marketIlvlMin = "the Market page's own view state",
  marketIlvlMax = "the Market page's own view state",
  marketUsable = "the Market page's own view state",
  marketExact = "the Market page's own view state",
  marketOwned = "the Market page's own view state",
  marketSold = "the Market page's own view state",
  marketMode = "the Market page's own view state",
  marketQuery = "the Market page's own view state",
  marketSel = "the Market page's own view state",
  marketSort = "the Market page's own view state",
  marketSortAsc = "the Market page's own view state",
  marketAH = "the AH switch at the top of the Market list (faction AH or Blackwater)",
  window = "window position (Look > Reset window)",
  windowSize = "window size (Look > Reset window)",
  minimap = "minimap button position (drag it)",
  phaseMarkers = "Stats > Phases: the Add marker and Remove marker buttons (not a Settings control)",
  raidTargets = "pre-v5 key: raid prep counts, moved into db.targets by DB.MigrateTargets and dropped",
  sniperStockCap = "pre-v5 key: the Sniper's stock cap, moved into db.targets by DB.MigrateTargets and dropped",
  quietV1 = "one-time upgrade flag",
  setupDone = "the first-run setup page marks it",
  mailPanel = "the Mail helper panel's position (drag it; Chat & alerts > Mail helper puts it back)",
  dePos = "the Disenchant helper's position (drag it; it opens where you left it)",
  shoppingPos = "the Ledger Shopping List window's position (drag it; it opens where you left it)",
  helpersTab = "the old Helpers tab's switch: moved into servicesPage when the Services tab first builds",
  servicesPage = "the Services tab's own page row (the page it shows)",
  helperWin = "each helper window's position and size (drag it, drag its corner; it opens where you left it)",
  tipEditorWin = "the Tooltip Editor window's position and size (drag it, drag its corner; it opens where you left it)",
  mailGoldPos = "the Take gold button's position (drag it; Chat & alerts > Mail helper puts it back)",
}

-- Valid section and tab for a link target: a Goblinomics-only section is not offered in Ledger mode. A tab (or a section
-- name that names one, SE.BLOCK_ALIAS) comes back valid for its section; none keeps the tab the page shows.
function SE.Target(section, tab)
  local block = SE.BLOCK_ALIAS[section]
  section = SE.SectionKey(section)
  if section == "goblinomics" then return section, SE.GoblinTab(tab) end
  tab = tab or block
  return section, tab and SE.Tab(section, tab) or nil
end

-- Sections shown in the list now: the Goblinomics one only while that mode is on.
function SE.VisibleSections()
  local pro = A.Mode and A.Mode.Pro()
  local list = {}
  for _, d in ipairs(SE.SECTIONS) do
    if pro or not d.pro then list[#list + 1] = d end
  end
  return list
end

-- ## Search
-- The Settings page keeps a search index, a list of { section, tab, text, kind, under } built with the page
-- (UI/SettingsPage.lua): one record per labelled row (under: the sub-heading it sits below; head: it is one), plus one
-- per section (kind "section": its name and description), per Goblinomics tab and per module. SE.Search keeps the
-- records whose text holds every word of the query, ignoring case (SE.Fold), in index order, and skips the sections
-- the current mode hides (Goblinomics while that mode is off) and the records of rows hidden now (a record's optional
-- shown() returns false). The same text in the same place counts once. Returns at most max hits (default
-- SE.SEARCH_MAX), how many matched, and how many matched per place (SE.SearchPlaceKey).
SE.SEARCH_MAX = 12

-- Case folding for the search: string.lower (ASCII) plus the Cyrillic capitals, А-Я (U+0410-042F) to а-я and
-- Ё (U+0401) to ё. string.lower leaves UTF-8 alone, so ruRU labels would not match a query typed in lower case. Both
-- forms are two bytes, so byte positions in the folded text fit the original (SE.SearchMarks).
local CYR_PATTERN, CYR_LOWER = "\208[\129\144-\175]", { ["\208\129"] = "\209\145" }
for b = 144, 175 do -- U+0410-041F to U+0430-043F (D0 B0-BF), U+0420-042F to U+0440-044F (D1 80-8F)
  CYR_LOWER["\208" .. string.char(b)] = b < 160 and "\208" .. string.char(b + 32) or "\209" .. string.char(b - 32)
end
function SE.Fold(s)
  return (s:lower():gsub(CYR_PATTERN, CYR_LOWER))
end

-- The query's words, folded.
function SE.SearchWords(query)
  local words = {}
  for w in SE.Fold(tostring(query or "")):gmatch("%S+") do words[#words + 1] = w end
  return words
end

-- The tab a record names a place by: its tab inside a section that has tabs (SE.TABS), else none.
local function placeTab(rec) return SE.TABS[rec.section] and rec.tab or nil end

-- The key of the place a record sits in: its section, and its tab in a section that has tabs.
function SE.SearchPlaceKey(rec)
  return rec.section .. "\0" .. (placeTab(rec) or "")
end

function SE.Search(index, query, max)
  local words = SE.SearchWords(query)
  local hits, n, counts = {}, 0, {}
  if #words == 0 then return hits, 0, counts end
  max = max or SE.SEARCH_MAX
  local shown, seen = {}, {}
  for _, d in ipairs(SE.VisibleSections()) do shown[d.key] = true end
  for _, rec in ipairs(index) do
    if shown[rec.section] and type(rec.text) == "string" and not (rec.shown and not rec.shown()) then
      rec.lower = rec.lower or SE.Fold(rec.text) -- folded once per record, on its first search
      local all = true
      for _, w in ipairs(words) do
        if not rec.lower:find(w, 1, true) then all = false; break end
      end
      local key = rec.section .. "\0" .. (rec.tab or "") .. "\0" .. rec.lower
      if all and not seen[key] then
        seen[key] = true
        n = n + 1
        local pk = SE.SearchPlaceKey(rec)
        counts[pk] = (counts[pk] or 0) + 1
        if #hits < max then hits[#hits + 1] = rec end
      end
    end
  end
  return hits, n, counts
end

-- The place a record sits in: "Section", or "Section > Tab".
function SE.SearchPlace(rec)
  local where = rec.section
  for _, d in ipairs(SE.SECTIONS) do if d.key == rec.section then where = d.label end end
  local t = placeTab(rec) and SE.TabDef(rec.section, rec.tab)
  if t then where = where .. " > " .. t.label end
  return where
end

-- Hits grouped by place (section, or a section's tab), in the order each place first comes: { section, tab, place
-- (SE.SearchPlace), group (the sidebar heading or nil), sec (the place's own record when it matched), rows (the
-- row records, in order), count (every match there, from SE.Search's counts, kept or not) }.
function SE.SearchPlaces(hits, counts)
  local out, byKey = {}, {}
  for _, rec in ipairs(hits) do
    local key = SE.SearchPlaceKey(rec)
    local p = byKey[key]
    if not p then
      p = { section = rec.section, tab = placeTab(rec), place = SE.SearchPlace(rec),
        group = SE.SectionGroup(rec.section), rows = {}, count = counts and counts[key] }
      byKey[key] = p
      out[#out + 1] = p
    end
    if rec.kind == "section" then p.sec = p.sec or rec else p.rows[#p.rows + 1] = rec end
  end
  for _, p in ipairs(out) do p.count = p.count or #p.rows + (p.sec and 1 or 0) end
  return out
end

-- Where each word of the query is in text, as runs: { { from, to }, ... } in order, overlaps merged. Byte positions:
-- SE.Fold keeps the length, so the runs fit the original text.
function SE.SearchMarks(text, words)
  local lower, on = SE.Fold(text), {}
  for _, w in ipairs(words) do
    local i = 1
    while true do
      local s, e = lower:find(w, i, true)
      if not s then break end
      for p = s, e do on[p] = true end
      i = s + 1
    end
  end
  local runs, from = {}, nil
  for p = 1, #text + 1 do
    if on[p] and not from then from = p
    elseif not on[p] and from then runs[#runs + 1] = { from, p - 1 }; from = nil end
  end
  return runs
end

-- Install state of an addon by folder name, guarded for clients with either addon API.
-- Returns "loaded" | "installed" | "missing", and the Version field when loaded.
function SE.AddonStatus(name, loadedExtra)
  local loaded = false
  if C_AddOns and C_AddOns.IsAddOnLoaded then
    local ok, v = pcall(C_AddOns.IsAddOnLoaded, name)
    loaded = ok and v and true or false
  end
  if not loaded and IsAddOnLoaded then
    local ok, v = pcall(IsAddOnLoaded, name)
    loaded = ok and v and true or false
  end
  if not loaded and loadedExtra then
    local ok, v = pcall(loadedExtra)
    loaded = ok and v and true or false
  end
  if loaded then return "loaded", A.Version(name) end
  for _, fn in ipairs({ C_AddOns and C_AddOns.GetAddOnInfo, GetAddOnInfo }) do
    local ok, n, _, _, _, reason = pcall(fn, name)
    if ok and n and reason ~= "MISSING" then return "installed" end
  end
  return "missing"
end

-- Valid, shown section key for a stored value. A mode-only section that is hidden falls back to General.
function SE.SectionKey(key)
  key = SE.SECTION_ALIAS[key] or key
  for _, d in ipairs(SE.VisibleSections()) do if d.key == key then return key end end
  for _, d in ipairs(SE.SECTIONS) do if d.key == key then return "general" end end
  return SE.DEFAULT_SECTION
end

-- Page state that survives both resets and a profile switch, and the first-run pointer's flag (Mode.Used).
SE.KEEP = { settingsSection = true, settingsGoblinTab = true, goblinHintSeen = true }

-- Settings that govern data every profile shares: how long price candles stay daily and weekly, and when records
-- are archived. Login prunes the shared tables with the active values, so a profile switch carries them over
-- unchanged (a smaller value in one profile would delete history for all). Both resets keep them, for the same reason.
SE.SHARED = { candleDays = true, candleWeeks = true, archiveMonths = true }

-- Keys a profile does not own: the page memory and the shared data settings.
function SE.AccountWide(k) return SE.KEEP[k] or SE.SHARED[k] or false end

function SE.Scale(s)
  local v = tonumber(s and s.scale)
  if not v then return 1 end
  local best = 1
  for _, c in ipairs(SE.SCALES) do
    if math.abs(c - v) < math.abs(best - v) then best = c end
  end
  return best
end

function SE.SetScale(s, v)
  s.scale = (v and v ~= 1) and v or nil
end

function SE.TextSize(s)
  local key = s and s.textSize
  for _, t in ipairs(SE.TEXT_SIZES) do if t.key == key then return t end end
  for _, t in ipairs(SE.TEXT_SIZES) do if t.key == SE.DEFAULT_TEXT_SIZE then return t end end
end

function SE.TextOffset(s) return SE.TextSize(s).offset end

function SE.SetTextSize(s, key)
  s.textSize = (key and key ~= SE.DEFAULT_TEXT_SIZE) and key or nil
end

function SE.Font(s) return s and s.font == "game" and "game" or "ellesmere" end

function SE.SetFont(s, key) s.font = key == "game" and "game" or nil end

-- ## Resets

-- Things you made by hand, kept in settings, in the order the reset dialogs list them. "Reset settings" keeps them;
-- "Reset everything I made" clears them too. A new store in settings is one more line here: the resets, both
-- dialogs and the tests read this list. Ignored characters are here: a list you build character by character, and
-- clearing it changes every total, which a fresh look should not. Tags, the snipe list, Targets with the stock cap (db.targets)
-- and kept and ignored items (db.kept, db.ignoredItems) live outside settings (shared by every profile), so neither reset touches them. setupDone goes with them: setup asks
-- for the mode and what you made, so clearing those runs it again (gone: the line when it is cleared).
SE.MADE = {
  { key = "watchGroups", label = L["Watch groups and their items"] },
  { key = "phaseMarkers", label = L["Phase markers"] },
  { key = "ignoredChars", label = L["Ignored characters"] },
  { key = "goblinomics", label = L["Goblinomics"] },
  { key = "setupDone", label = L["First-time setup done"], gone = L["First-time setup runs again"] },
}

-- What both resets keep that is not made of settings (SHARED_LINE: the settings that trim shared data, SE.SHARED),
-- for the dialogs' Kept column.
local SHARED_LINE = L["Price history and archive limits"]
SE.RESET_ALWAYS = { L["Profiles"], SHARED_LINE, L["Records, price history, tags, My list, kept and ignored items, Targets and the default target"] }

-- The dialog line that names a cleared setting: a section's settings (SE.WHERE), a place on screen, or what a page
-- remembers (SE.NO_CONTROL).
local RESET_WHAT = {
  general = L["General: what opens first, time range, how gold is counted"],
  look = L["Look: skin, scale, text size"],
  modules = L["Modules: all back on"],
  tooltips = L["Tooltips: lines, period, thresholds"],
  chat = L["Chat & alerts: mail warning, summary and routes, deal chime and taskbar flash, fade while moving, price checks, debug"],
  goblinomics = L["Goblinomics: Min profit, Sniper, Deals (not the default target), Crafts, Plan, Vendor, AH panel"],
  data = L["Data & backups: price recording"],
}
local POSITIONS = L["Window size and position, minimap button, Mail helper panel and Take gold button positions"]
local POSITION_KEYS = { window = true, windowSize = true, minimap = true, mailPanel = true, mailGoldPos = true, dePos = true, shoppingPos = true, helperWin = true, tipEditorWin = true }
local VIEWS = L["What the pages remember: views, sorts, Market selection, Plan amount"]

-- The marks of what you made (they go and stay with it: watchKindsV says the watch groups were migrated, so without it
-- a kept hand-made group named like a material kind would be marked a default group).
local MADE_MARK = { watchKindsV = "watchGroups" }

local function made(k)
  k = MADE_MARK[k] or k
  for _, m in ipairs(SE.MADE) do if m.key == k then return m end end
end

-- Whether a reset keeps key k (everything: "Reset everything I made"): the page memory and the shared data settings
-- always, what you made (and its marks) only for Reset settings.
function SE.ResetKeeps(k, everything)
  return SE.AccountWide(k) or (not everything and made(k) ~= nil) or false
end

-- The dialog line for key k, as that reset lists it.
function SE.ResetLine(k, everything)
  if SE.SHARED[k] then return SHARED_LINE end
  local m = made(k)
  if m then return everything and m.gone or m.label end
  local where = SE.WHERE[k]
  local section = where and where[1] or (k == "quietV1" and "chat") -- the quiet-chat flag only sets debug
  if section then
    if RESET_WHAT[section] then return RESET_WHAT[section] end
    for _, d in ipairs(SE.SECTIONS) do if d.key == section then return d.label end end
  end
  return POSITION_KEYS[k] and POSITIONS or VIEWS
end

-- The dialog's lists: { clear = settings lines, made = things you made that go too, keep = lines }, from every
-- settings key the page knows (SE.WHERE, SE.NO_CONTROL) and SE.MADE, through the same SE.ResetKeeps the reset uses.
-- Cleared lines follow the section order.
function SE.ResetLines(everything)
  local rank = {}
  for i, d in ipairs(SE.SECTIONS) do rank[RESET_WHAT[d.key] or d.label] = i end
  rank[POSITIONS], rank[VIEWS] = #SE.SECTIONS + 1, #SE.SECTIONS + 2
  local seen, clear = {}, {}
  local function add(k)
    if SE.ResetKeeps(k, everything) or made(k) then return end
    local line = SE.ResetLine(k)
    if not seen[line] then seen[line] = true; clear[#clear + 1] = line end
  end
  for k in pairs(SE.WHERE) do add(k) end
  for k in pairs(SE.NO_CONTROL) do add(k) end
  table.sort(clear, function(a, b) return (rank[a] or 0) < (rank[b] or 0) end)
  local gone, keep = {}, {}
  for _, m in ipairs(SE.MADE) do
    if SE.ResetKeeps(m.key, everything) then keep[#keep + 1] = m.label else gone[#gone + 1] = m.gone or m.label end
  end
  for _, line in ipairs(SE.RESET_ALWAYS) do keep[#keep + 1] = line end
  return { clear = clear, made = gone, keep = keep }
end

-- Back to defaults, in place (other code holds the table): every setting the reset does not keep is cleared, then
-- the migration refills what must always exist. Records and price candles live outside settings and are untouched.
function SE.Reset(s, everything)
  local drop = {}
  for k in pairs(s) do if not SE.ResetKeeps(k, everything) then drop[#drop + 1] = k end end
  for _, k in ipairs(drop) do s[k] = nil end
  A.DB.MigrateSettings(s)
  return s
end

local function copy(v)
  if type(v) ~= "table" then return v end
  local t = {}
  for k, x in pairs(v) do t[k] = copy(x) end
  return t
end

-- The Danger block's resets: the settings as they are go to db.resetUndo (a copy, with the profile name and the
-- time; saved with the db, so it survives a /reload, and not part of backups, exports or profile copies), then the
-- reset runs and applies live. "Reset everything I made" cleared setupDone, so setup opens. The reset touches
-- settings only: the safety slot of DB.Safety is left to the Backups section, and records are never replaced.
function SE.ResetNow(everything)
  local d = A.DB.Get()
  d.resetUndo = { t = time(), profile = A.Profiles.Active(), settings = copy(d.settings) }
  SE.Reset(d.settings, everything)
  if A.UI and A.UI.ApplyAll then A.UI.ApplyAll()
  else A.Mode.Notify(); A.Modules.Notify() end
  A.Data.Changed()
  if everything then A.Profiles.CheckSetup() end
end

-- The keys a page's own reset (the Reset button under a Settings section) clears: those SE.WHERE puts in the section,
-- less what Reset settings keeps (what you made, the page memory, the shared data settings).
function SE.SectionResetKeys(section)
  local out = {}
  for k, w in pairs(SE.WHERE) do
    if w[1] == section and not SE.ResetKeeps(k, false) then out[#out + 1] = k end
  end
  table.sort(out)
  return out
end

-- Back to defaults for one section, in place; the other sections keep their settings.
function SE.ResetSection(s, section)
  for _, k in ipairs(SE.SectionResetKeys(section)) do s[k] = nil end
  A.DB.MigrateSettings(s)
  return s
end

-- A section's reset, live, with the same undo copy as the Danger block's (Restore settings from before the reset).
-- A section that is a module (its power switch in the sidebar, Tooltips) also turns that module back on, its default.
function SE.ResetSectionNow(section)
  local d = A.DB.Get()
  d.resetUndo = { t = time(), profile = A.Profiles.Active(), settings = copy(d.settings) }
  SE.ResetSection(d.settings, section)
  for _, def in ipairs(SE.SECTIONS) do
    if def.key == section and def.module then A.Modules.Set(def.module, true) end
  end
  if A.UI and A.UI.ApplyAll then A.UI.ApplyAll()
  else A.Mode.Notify(); A.Modules.Notify() end
  A.Data.Changed()
end

-- The copy the last reset kept, or nil.
function SE.UndoInfo()
  local u = A.DB.Get().resetUndo
  return type(u) == "table" and type(u.settings) == "table" and u or nil
end

-- Put the settings from before the last reset back, in the profile that was active then. Returns true, or nil and
-- why not (nothing kept, or another profile is active now). Records and every other profile stay as they are.
function SE.UndoReset()
  local u = SE.UndoInfo()
  if not u then return nil, L["There are no settings to restore."] end
  if A.Profiles.Active() ~= u.profile then
    return nil, L["Those settings belong to the profile %s. Switch back to it in Settings > General to restore them."]:format(tostring(u.profile))
  end
  A.Profiles.Refill(u.settings)
  A.DB.Get().resetUndo = nil
  return true
end

-- ## Key bindings

local MODIFIERS = { LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true, LALT = true, RALT = true,
  LMETA = true, RMETA = true, SHIFT = true, CTRL = true, ALT = true }

-- Binding string for a key press, in the client's order (ALT-CTRL-SHIFT-KEY). nil for a bare
-- modifier (keep waiting for the real key).
function SE.KeyString(key, shift, ctrl, alt)
  if not key or key == "" then return nil end
  key = key:upper()
  if MODIFIERS[key] then return nil end
  return (alt and "ALT-" or "") .. (ctrl and "CTRL-" or "") .. (shift and "SHIFT-" or "") .. key
end

-- Keys currently bound to an action (array of binding strings); the toggle action by default.
function SE.BoundKeys(action)
  local out = {}
  if not GetBindingKey then return out end
  local keys = { GetBindingKey(action or SE.ACTION) }
  for _, k in ipairs(keys) do out[#out + 1] = k end
  return out
end

-- Bind key to the action (the toggle by default), replacing the keys it had. Returns ok, message.
function SE.Bind(key, action)
  action = action or SE.ACTION
  if InCombatLockdown and InCombatLockdown() then return false, L["key bindings cannot change in combat"] end
  if not (SetBinding and SaveBindings and GetCurrentBindingSet) then return false, L["key bindings not available"] end
  for _, k in ipairs(SE.BoundKeys(action)) do SetBinding(k) end
  local ok = SetBinding(key, action)
  SaveBindings(GetCurrentBindingSet())
  if ok == false then return false, L["could not bind %s"]:format(key) end
  return true
end

-- Unbind every key of the action (the toggle by default). Returns ok, message.
function SE.Unbind(action)
  if InCombatLockdown and InCombatLockdown() then return false, L["key bindings cannot change in combat"] end
  if not (SetBinding and SaveBindings and GetCurrentBindingSet) then return false, L["key bindings not available"] end
  for _, k in ipairs(SE.BoundKeys(action)) do SetBinding(k) end
  SaveBindings(GetCurrentBindingSet())
  return true
end

-- Key capture for one binding (the toggle by default), shared by the Settings page and the Blizzard options page.
-- `frame` is the button that shows the key: its click calls cap:Toggle(), its OnKeyDown calls cap:Key(frame, key)
-- while it captures. onChange() redraws the button after every start, stop and binding. `name` is what the action
-- is called in the message about a key taken from another action. One capture at a time: starting one stops the other.
local activeCap
function SE.Capture(frame, onChange, action, name)
  action = action or SE.ACTION
  name = name or L["Toggle window"]
  local cap = { active = false, action = action }
  function cap:Stop()
    self.active = false
    if activeCap == self then activeCap = nil end
    frame:EnableKeyboard(false)
    onChange()
  end
  function cap:Toggle()
    if self.active then return self:Stop() end
    if InCombatLockdown and InCombatLockdown() then A.Print(L["key bindings cannot change in combat"]); return end
    if activeCap then activeCap:Stop() end
    self.active = true
    activeCap = self
    frame:EnableKeyboard(true)
    frame:SetPropagateKeyboardInput(false)
    onChange()
  end
  function cap:Key(owner, k)
    if not self.active then A.UI.SetPropagate(owner, true); return end
    A.UI.SetPropagate(owner, false)
    if k == "ESCAPE" then return self:Stop() end
    local str = SE.KeyString(k, IsShiftKeyDown(), IsControlKeyDown(), IsAltKeyDown())
    if not str then return end -- a modifier on its own: wait for the key
    local prev = GetBindingAction and GetBindingAction(str)
    local ok, why = SE.Bind(str, action)
    if not ok then A.Print(why)
    elseif prev and prev ~= "" and prev ~= action then A.Print(L["%s was bound to %s, now it is %s"]:format(str, prev, name)) end
    self:Stop()
  end
  function cap:Clear()
    local ok, why = SE.Unbind(action)
    if not ok then A.Print(why) end
    self:Stop()
  end
  -- capture ends when the button is hidden (page closed, section changed, panel closed) and in combat
  frame:SetScript("OnHide", function() if cap.active then cap:Stop() end end)
  A.Events.Register("PLAYER_REGEN_DISABLED", function() if cap.active then cap:Stop() end end)
  return cap
end

-- ## Popups

if StaticPopupDialogs then
  StaticPopupDialogs["FAL_ERASE_ALL"] = {
    text = L["Erase ALL records (postings, sales, purchases, failures)? Settings and price history are kept. A safety copy is kept; restore it from Data & backups > Backups."],
    button1 = ACCEPT or "Accept",
    button2 = CANCEL or "Cancel",
    OnAccept = function() A.DB.EraseRecords(); A.Print(L["all records erased"]) end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }

  -- Manual cost basis of one item; data = { itemID, name }. Empty text clears the override.
  StaticPopupDialogs["FAL_SET_COST"] = {
    text = L["Cost per unit of %s (for example 12g 5s, or 12.5 for gold). Leave empty to use your purchases."],
    button1 = ACCEPT or "Accept",
    button2 = CANCEL or "Cancel",
    hasEditBox = true,
    OnAccept = function(self, data)
      if type(data) ~= "table" then return end
      local box = self and (self.editBox or self.EditBox or (self.GetEditBox and self:GetEditBox()))
      local text = box and box:GetText() or ""
      local value = A.Cost.ParseMoney(text)
      if text:match("%S") and not value then A.Print(L["not an amount: %s"]:format(text)); return end
      A.Cost.SetOverride(A.DB.Get(), data, value)
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }

  -- New tag; data = { itemID, name } of an item to put in it (optional).
  StaticPopupDialogs["FAL_NEW_TAG"] = {
    text = L["Name of the new tag (for example Herbs or Flips):"],
    button1 = ACCEPT or "Accept",
    button2 = CANCEL or "Cancel",
    hasEditBox = true,
    OnAccept = function(self, data)
      local box = self and (self.editBox or self.EditBox or (self.GetEditBox and self:GetEditBox()))
      local name, why = A.Tags.Create(A.DB.Get(), box and box:GetText() or "")
      if not name then A.Print(why); return end
      if type(data) == "table" then A.Tags.Set(A.DB.Get(), name, data, true) end
      A.Data.Changed()
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }

  -- Rename a tag; data = the old name.
  StaticPopupDialogs["FAL_RENAME_TAG"] = {
    text = L["New name for the tag %s:"],
    button1 = ACCEPT or "Accept",
    button2 = CANCEL or "Cancel",
    hasEditBox = true,
    OnAccept = function(self, data)
      local box = self and (self.editBox or self.EditBox or (self.GetEditBox and self:GetEditBox()))
      local new, why = A.Tags.Rename(A.DB.Get(), data, box and box:GetText() or "")
      if not new then A.Print(why); return end
      A.Data.Changed()
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }

  -- Delete a tag (the items stay); data = the tag name.
  StaticPopupDialogs["FAL_DELETE_TAG"] = {
    text = L["Delete the tag %s? The items and their records stay."],
    button1 = ACCEPT or "Accept",
    button2 = CANCEL or "Cancel",
    OnAccept = function(_, data)
      A.Tags.Delete(A.DB.Get(), data)
      A.Data.Changed()
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }

  -- Clear all kept / ignored items (Settings > Characters & tags); the text names how many.
  StaticPopupDialogs["FAL_CLEAR_KEPT"] = {
    text = L["Stop keeping these items (%s)? The sell advice may suggest selling them again."],
    button1 = ACCEPT or L["Accept"],
    button2 = CANCEL or L["Cancel"],
    OnAccept = function() A.Kept.Clear(A.DB.Get()) end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }
  StaticPopupDialogs["FAL_CLEAR_IGNORED"] = {
    text = L["Stop ignoring these items (%s)? They show up in the lists again."],
    button1 = ACCEPT or L["Accept"],
    button2 = CANCEL or L["Cancel"],
    OnAccept = function() A.IgnoredItems.Clear(A.DB.Get()) end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }

  -- Profiles (Core/Profiles.lua). New: data = "blank" | "copy"; the new profile becomes the active one.
  local function boxText(self)
    local box = self and (self.editBox or self.EditBox or (self.GetEditBox and self:GetEditBox()))
    return box and box:GetText() or ""
  end
  StaticPopupDialogs["FAL_NEW_PROFILE"] = {
    text = L["Name of the new profile:"],
    button1 = ACCEPT or "Accept",
    button2 = CANCEL or "Cancel",
    hasEditBox = true,
    OnAccept = function(self, data)
      local ok, res = A.Profiles.Create(boxText(self), data == "copy" and "copy" or "blank")
      if not ok then A.Print(res); return end
      if A.UI and A.UI.SwitchProfile then A.UI.SwitchProfile(res) else A.Profiles.Switch(res) end
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }

  -- data = the old name.
  StaticPopupDialogs["FAL_RENAME_PROFILE"] = {
    text = L["New name for the profile %s:"],
    button1 = ACCEPT or "Accept",
    button2 = CANCEL or "Cancel",
    hasEditBox = true,
    OnAccept = function(self, data)
      local ok, why = A.Profiles.Rename(data, boxText(self))
      if not ok then A.Print(why); return end
      A.Data.Changed()
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }

  -- data = the profile name.
  StaticPopupDialogs["FAL_DELETE_PROFILE"] = {
    text = L["Delete the profile %s? Its settings are lost. Records and prices stay."],
    button1 = ACCEPT or "Accept",
    button2 = CANCEL or "Cancel",
    OnAccept = function(_, data)
      local ok, why = A.Profiles.Delete(data)
      if not ok then A.Print(why); return end
      A.Data.Changed()
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }
end
