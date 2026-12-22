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

-- Groups of the Settings page (FAL-605), in sidebar order: seven by what they are for, then About at the foot. Icon
-- file and the one-line description under the title. tabs: the group's places, in order: the sidebar lists them under
-- the open group and the page shows them as folder tabs; each holds feature cards (SE.CARDS keys). essentials: the
-- settings keys of the starred Essentials tab that opens first, each a live copy of its home row. Every group shows in
-- both modes; a card or a block inside one can be Goblinomics only.
SE.SECTIONS = {
  { key = "everyday", label = L["General"], icon = "Interface\\Icons\\INV_Misc_Gear_01",
    desc = L["How the window opens and looks, its keys, and help."],
    tabs = {
      { key = "window", label = L["Window"], cards = { "mode", "window" } },
      { key = "look", label = L["Look"], cards = { "look" } },
      { key = "keys", label = L["Minimap and keys"], cards = { "minimap", "keys" } },
      { key = "help", label = L["Help"], cards = { "help" } },
    },
    essentials = { "defaultTab", "range", "skin", "scale", "textSize", "fadeMoving", "whatsNewPopup" } },
  { key = "selling", label = L["Selling"], icon = "Interface\\Icons\\INV_Misc_Coin_02",
    desc = L["The cards when things sell, undercuts, the sell verdict, vendor and disenchant."],
    tabs = {
      { key = "ah", label = L["At the Auction House"], cards = { "cards", "ahpanel", "sellguard", "scanspeed" } },
      { key = "verdict", label = L["Sell verdict"], cards = { "verdict", "vendor", "disenchant" } },
    },
    essentials = { "alertSold", "alertUndercut", "alertSound", "verdictMargin", "verdictPriceNow", "verdictJunk",
      "deAfterMail" } },
  { key = "mail", label = L["Mail"], icon = "Interface\\Icons\\INV_Misc_Bell_01",
    desc = L["Expiring mail, the summary and the mail helper."],
    tabs = {
      { key = "mailbox", label = L["Mailbox"], cards = { "mailexpiry", "summary", "awayreport" } },
      { key = "mailhelper", cards = { "mailhelper" } },
    } },
  { key = "bags", label = L["Bags and loot"], icon = "Interface\\Icons\\INV_Misc_Bag_08",
    desc = L["The Bags page, sell badges, drops and the shopping list."],
    tabs = {
      { key = "bags", cards = { "bags" } },
      { key = "farming", cards = { "farming" } },
      { key = "shopping", cards = { "shopping" } },
    } },
  { key = "market", label = L["Prices and deals"], icon = "Interface\\Icons\\INV_Misc_Eye_01",
    desc = L["The Market page, price history, deals and price checks."],
    tabs = {
      { key = "market", label = L["Market and price history"], cards = { "market", "history" } },
      { key = "sniper", label = L["Deals and the Sniper"], cards = { "sniper", "safety" } },
      { key = "pc", label = L["Price checks"], cards = { "pc" } },
    },
    essentials = { "recordAllPrices", "dealMinProfit", "dealChime", "sniperDefaultPct", "sniperBudget", "sniperAsk" } },
  { key = "tooltips", label = L["Tooltips"], icon = "Interface\\Icons\\INV_Scroll_03",
    desc = L["The lines on item tooltips and the Tooltip Editor."],
    tabs = {
      { key = "tooltip", label = L["Tooltip Editor"], cards = { "tooltip" } },
    } },
  { key = "crafting", label = L["Crafting"], icon = "Interface\\Icons\\Trade_BlackSmithing",
    desc = L["Crafts, recipes, cooldowns, crates and services."],
    tabs = {
      { key = "crafts", cards = { "crafts" } },
      { key = "recipes", cards = { "recipes" } },
      { key = "cooldowns", cards = { "cooldowns" } },
      { key = "crates", cards = { "crates" } },
      { key = "helpers", cards = { "helpers" } },
    } },
  { key = "yours", label = L["Your data"], icon = "Interface\\Icons\\INV_Misc_Note_02",
    desc = L["Characters, lists, gold counting, profiles, backups and the addons around it."],
    tabs = {
      { key = "chars", label = L["Characters and lists"], cards = { "chars", "lists" } },
      { key = "gold", label = L["Gold and Stats"], cards = { "gold", "stats" } },
      { key = "profiles", label = L["Profiles"], cards = { "profiles" } },
      { key = "backup", label = L["Backups"], cards = { "backup" } },
      { key = "integrations", label = L["Integrations"], cards = { "integrations", "debug" } },
      { key = "danger", label = L["Danger"], cards = { "danger" } },
    },
    essentials = { "includeTransfers", "flipsSameChar", "useSkillUp", "usePolestar" } },
  { key = "about", label = L["About"], icon = "Interface\\Icons\\INV_Misc_Book_09",
    desc = L["Version, how to report a bug or ask for help, and the Discord."] },
}

SE.DEFAULT_SECTION = "everyday"
SE.ESSENTIALS = "essentials" -- the key of a group's Essentials tab

-- Section keys an older version stored in settings.settingsSection, and the group that holds most of it now.
SE.SECTION_ALIAS = { general = "everyday", look = "everyday", home = "everyday", modules = "everyday", keys = "everyday",
  display = "everyday", goblinomics = "market", chat = "mail", alerts = "mail", de = "selling",
  people = "yours", characters = "yours", tags = "yours", data = "yours", recorder = "yours", integrations = "yours",
  profiles = "yours" }

-- Every feature card, by key. A card is one feature: a header with its title, a line on what it does now and an on/off
-- switch, and its settings under it. module: the module (A.Modules) the switch turns on and off; the card's key is the
-- module's and its title the module's label. sw: the settings key the switch stands for, on a card that is no module.
-- pro: shown only in Goblinomics mode. SE.CARDS[section] lists a group's cards in tab order; each def knows its
-- section and tab (filled below from SE.SECTIONS).
local CARD_DEFS = {
  mode = { label = L["Goblinomics"], sw = "goblinomics" },
  window = { label = L["Window"] },
  look = { label = L["Look"] },
  minimap = { module = "minimap" },
  keys = { label = L["Key bindings"] },
  help = { label = L["Help and what's new"] },
  cards = { label = L["Auction cards"] },
  ahpanel = { module = "ahpanel" },
  sellguard = { module = "sellguard" },
  scanspeed = { module = "scanspeed" },
  verdict = { label = L["Sell verdict"] },
  vendor = { module = "vendor" },
  disenchant = { module = "disenchant" },
  mailexpiry = { module = "mailexpiry" },
  summary = { label = L["Summary after collecting mail"], sw = "mailSummary" },
  awayreport = { module = "awayreport" },
  mailhelper = { module = "mailhelper" },
  bags = { module = "bags" },
  farming = { module = "farming" },
  shopping = { module = "shopping" },
  tooltip = { module = "tooltip" },
  market = { module = "market" },
  history = { label = L["Price history"], sw = "recordPrices" },
  sniper = { label = L["Deals and the Sniper"], module = "sniper" },
  safety = { label = L["Buy safety"], pro = true },
  pc = { label = L["Price checks"], sw = "priceCheck" },
  crafts = { module = "crafts" },
  recipes = { module = "recipes" },
  cooldowns = { module = "cooldowns" },
  crates = { module = "crates" },
  helpers = { module = "helpers" },
  chars = { label = L["Characters"] },
  lists = { label = L["Tags, groups, kept and ignored"] },
  gold = { label = L["Gold counting"] },
  stats = { module = "stats" },
  profiles = { label = L["Profiles"] },
  backup = { label = L["Export, import and backups"] },
  integrations = { label = L["Integrations"] },
  debug = { label = L["Debug messages"], sw = "debug" },
  danger = { label = L["Danger"] },
}

SE.CARDS = {}
for _, d in ipairs(SE.SECTIONS) do
  local list = {}
  for _, t in ipairs(d.tabs or {}) do
    for _, k in ipairs(t.cards) do
      local def = CARD_DEFS[k]
      def.key, def.section, def.tab = k, d.key, t.key
      list[#list + 1] = def
    end
  end
  if d.tabs then SE.CARDS[d.key] = list end
end

-- The card of section named key, or nil.
function SE.CardDef(section, key)
  local def = CARD_DEFS[key]
  return def and def.section == section and def or nil
end

-- A card's title: its own label, else its module's.
function SE.CardLabel(def) return def.label or A.Modules.Label(def.module) end

-- Whether a card is shown now: a Goblinomics-only one only while that mode is on.
function SE.CardShown(def) return not def.pro or (A.Mode and A.Mode.Pro()) or false end

-- The section and card that hold a module's switch, or nil.
function SE.ModuleCard(mod)
  for k, def in pairs(CARD_DEFS) do if def.module == mod then return def.section, k end end
end

-- The group named key, or nil.
function SE.SectionDef(key)
  for _, d in ipairs(SE.SECTIONS) do if d.key == key then return d end end
end

local function sectionLabel(key)
  local d = SE.SectionDef(key)
  return d and d.label or key
end

-- A tab's name: its own label, else its first card's title.
function SE.TabLabel(t)
  if t.key == SE.ESSENTIALS then return L["Essentials"] end
  return t.label or SE.CardLabel(CARD_DEFS[t.cards[1]])
end

-- Whether a tab is shown now: it holds a card shown now (Essentials always is).
local function tabShown(t)
  if t.key == SE.ESSENTIALS then return true end
  for _, k in ipairs(t.cards) do if SE.CardShown(CARD_DEFS[k]) then return true end end
  return false
end

-- The tabs of a group shown now, in order: Essentials first when the group has some, then its own. Empty for About.
function SE.Tabs(section)
  local d = SE.SectionDef(section)
  local out = {}
  if not (d and d.tabs) then return out end
  if d.essentials then out[1] = { key = SE.ESSENTIALS } end
  for _, t in ipairs(d.tabs) do if tabShown(t) then out[#out + 1] = t end end
  return out
end

-- A group's tab named key (Essentials too), or nil.
function SE.TabDef(section, key)
  local d = SE.SectionDef(section)
  if not (d and d.tabs) then return end
  if key == SE.ESSENTIALS then return d.essentials and { key = SE.ESSENTIALS } or nil end
  for _, t in ipairs(d.tabs) do if t.key == key then return t end end
end

-- The tab a group opens on: a valid tab shown now, else its first.
function SE.TabKey(section, key)
  local tabs = SE.Tabs(section)
  for _, t in ipairs(tabs) do if t.key == key then return key end end
  return tabs[1] and tabs[1].key or nil
end

-- Where a card is, as a player reads it: "Group > Tab", and the card after it when the tab holds others before it
-- ("Group" alone without a card).
function SE.Place(section, card)
  local def = card and SE.CardDef(section, card)
  if not def then return sectionLabel(section) end
  local t = SE.TabDef(section, def.tab)
  local place = L["%s > %s"]:format(sectionLabel(section), SE.TabLabel(t))
  local title = SE.CardLabel(def)
  if title ~= SE.TabLabel(t) then place = L["%s > %s"]:format(place, title) end
  return place
end

-- Where the player changes every settings key the addon reads: { section, card }. The Settings page tags the
-- control it builds for each key; tests check that the page and this table agree and that the source reads no
-- key that is in neither this table nor SE.NO_CONTROL.
SE.WHERE = {
  goblinomics = { "everyday", "mode" }, ahGoblinomics = { "everyday", "mode" },
  defaultTab = { "everyday", "window" }, range = { "everyday", "window" }, homeSame = { "everyday", "window" },
  homeLedger = { "everyday", "window" }, homeGob = { "everyday", "window" }, fadeMoving = { "everyday", "window" },
  fadeMovingPct = { "everyday", "window" },
  skin = { "everyday", "look" }, font = { "everyday", "look" }, scale = { "everyday", "look" }, textSize = { "everyday", "look" },
  whatsNewPopup = { "everyday", "help" },
  alertSold = { "selling", "cards" }, alertWon = { "selling", "cards" }, alertUndercut = { "selling", "cards" },
  alertSound = { "selling", "cards" }, alertPos = { "selling", "cards" },
  cancelSkipsLeave = { "selling", "ahpanel" },
  sellGuardPaid = { "selling", "sellguard" },
  verdictMargin = { "selling", "verdict" }, verdictPriceNow = { "selling", "verdict" }, verdictDEMargin = { "selling", "verdict" },
  verdictRelist = { "selling", "verdict" }, verdictStackChance = { "selling", "verdict" }, verdictJunk = { "selling", "verdict" },
  trendSmooth = { "selling", "verdict" }, bagsWaitMark = { "selling", "verdict" },
  vendorMargin = { "selling", "vendor" }, vendorGear = { "selling", "vendor" },
  deEpics = { "selling", "disenchant" }, deSoulUnusable = { "selling", "disenchant" }, deSkipSold = { "selling", "disenchant" },
  deAfterMail = { "selling", "disenchant" },
  mailExpiryDays = { "mail", "mailexpiry" },
  mailSummary = { "mail", "summary" }, mailToastPos = { "mail", "summary" },
  mailRoutes = { "mail", "mailhelper" }, mailNoFallback = { "mail", "mailhelper" }, mailGold = { "mail", "mailhelper" },
  bagBadges = { "bags", "bags" }, bagBadgeCorner = { "bags", "bags" },
  alertDrop = { "bags", "farming" }, alertDropMin = { "bags", "farming" },
  plateWorth = { "bags", "farming" }, plateWorthMin = { "bags", "farming" }, plateWorthAt = { "bags", "farming" },
  plateWorthSize = { "bags", "farming" }, plateWorthX = { "bags", "farming" }, plateWorthY = { "bags", "farming" },
  tooltip = { "tooltips", "tooltip" },
  recordPrices = { "market", "history" }, recordAllPrices = { "market", "history" }, candleDays = { "market", "history" },
  candleWeeks = { "market", "history" },
  dealChime = { "market", "sniper" }, flashOnDeal = { "market", "sniper" }, dealMinProfit = { "market", "sniper" },
  sniperDefaultPct = { "market", "sniper" }, sniperBudget = { "market", "sniper" }, sniperMaxAgeDays = { "market", "sniper" },
  sniperShowRisky = { "market", "sniper" }, sniperWheel = { "market", "sniper" }, sniperMinVolume = { "market", "sniper" },
  sniperScanTop = { "market", "sniper" },
  sniperAfford = { "market", "safety" }, sniperReserve = { "market", "safety" }, sniperSpendCap = { "market", "safety" },
  sniperBagCheck = { "market", "safety" }, sniperAsk = { "market", "safety" }, sniperAskAbove = { "market", "safety" },
  priceCheck = { "market", "pc" }, priceCheckChannels = { "market", "pc" },
  craftBatch = { "crafting", "crafts" }, craftMinProfit = { "crafting", "crafts" },
  ignoredChars = { "yours", "chars" },
  includeTransfers = { "yours", "gold" }, flipsSameChar = { "yours", "gold" },
  watchGroups = { "yours", "lists" },
  archiveMonths = { "yours", "backup" },
  debug = { "yours", "debug" },
  useSkillUp = { "yours", "integrations" }, usePolestar = { "yours", "integrations" },
}

-- Keys with no control on the Settings page, and why: state a page keeps for itself, a place on screen, or
-- something edited where it is used.
SE.NO_CONTROL = {
  settingsSection = "the Settings page's own selection (the group)",
  settingsTab = "the Settings page's own selection (the open group's tab)",
  settingsGoblinTab = "the old Settings page's Goblinomics tab: Mode.Used reads it as a sign Goblinomics was used",
  goblinHintSeen = "first-run pointer flag",
  watchKindsV = "one-time migration mark (DB.MigrateSettings): groups made by Watch these carry their kind",
  goldTab = "the Goblinomics page's last tool",
  sniperView = "the Sniper page's own view switch",
  vendorView = "the Vendor list's own view switch",
  cratesView = "the Crates list's own view switch",
  transmutesView = "the Transmutes list's own view switch (All, My timers)",
  learnScope = "the Can learn list's own scope switch (Can learn now, All recipes)",
  learnProf = "the Can learn list's own profession filter",
  learnSkillMin = "the Skill boxes of the Can learn list's filter bar",
  learnSkillMax = "the Skill boxes of the Can learn list's filter bar",
  learnMaxCost = "the Max craft cost box of the Can learn list's filter bar",
  learnMaxPrice = "the Max recipe price box of the Can learn list's filter bar",
  learnMinProfit = "the Min profit box of the Can learn list's filter bar",
  learnPayback = "the Pays back box of the Can learn list's filter bar",
  learnSource = "the source menu of the Can learn list's filter bar",
  craftUnlearned = "the Crafts list's own Known recipes only switch (on unless true)",
  activityView = "the Activity page's own view switch",
  farmingView = "the Farming page's own view switch",
  bagsView = "the Bags page's own view switch (Sell action, Stash)",
  serviceTips = "edited where it is used: the Services helper's Your tip column (the amount of a Gold row)",
  serviceTipMode = "edited where it is used: the Services helper's Your tip menu (Gold, Free, Their choice; Average is no entry)",
  servicePost = "edited where it is used: the Services helper's ticks (what Post to Trade posts)",
  servicePostTemplate = "edited where it is used: the Services helper's Trade message window (the wording around the rows)",
  bagsWindow = "the Bags page's own change window switch (24h, 72h, 7d)",
  bagsNoPct = "the Bags page's own % chip",
  bagsNoNames = "the Bags page's own person chip (Stash character names)",
  columns = "list column widths, hidden columns and column order (drag a header edge, right-click a header; Reset columns there)",
  statsSection = "the Stats page's own section",
  planInvest = "typed on the Plan page, with Quick and Week",
  planHorizon = "Quick and Week on the Plan page",
  planMinProfit = "the Min profit box on the Plan page, right of Invest",
  levelUpWaysOff = "the Level up page's own Recipes switch: the ways a route may not learn recipes by",
  levelUpMine = "the Level up page's own All characters / This character switch",
  planKindsOff = "the tool chips (Buy, Craft, Disenchant, Vendor) of the Plan page's filter row",
  planRisk = "the confidence menu of the Plan page's filter row",
  sniperMinProfit = "the Min profit box on the Sniper tab, Recommended view (profit per unit after the AH cut)",
  sniperMaxPrice = "the Max price box on the Sniper tab, Recommended view (price now per unit)",
  vendorMinProfit = "the Min profit box on the Vendor tab (profit per item, per craft for Craft for vendor)",
  vendorMaxPrice = "the Max price box on the Vendor tab (AH price per item, materials per craft for Craft for vendor)",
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
  window = "window position (General > Window > Reset window)",
  windowSize = "window size (General > Window > Reset window)",
  minimap = "minimap button position (drag it)",
  phaseMarkers = "Stats > Before & after: the Add date... and Remove buttons (not a Settings control)",
  raidTargets = "key of the removed Targets (raid prep counts), dropped by DB.MigrateSettings",
  sniperStockCap = "key of the removed Targets (the Sniper's stock cap), dropped by DB.MigrateSettings",
  quietV1 = "one-time upgrade flag",
  setupDone = "the first-run setup page marks it",
  mailPanel = "the Mail helper panel's position (drag it; Mail > Mail helper puts it back)",
  dePos = "the Disenchant helper's position (drag it; it opens where you left it)",
  shoppingPos = "the Ledger Shopping List window's position (drag it; it opens where you left it)",
  helpersTab = "the old Helpers tab's switch: moved into servicesPage when the Services tab first builds",
  servicesPage = "the Services tab's own page row (the page it shows)",
  helperWin = "each helper window's position and size (drag it, drag its corner; it opens where you left it)",
  tipEditorWin = "the Tooltip Editor window's position and size (drag it, drag its corner; it opens where you left it)",
  mailGoldPos = "the Take gold button's position (drag it; Mail > Mail helper puts it back)",
  mailToastDock = "where the mail summary sits at the mailbox, as an offset from under Take gold (drag it; Mail > Mail summary puts it back)",
  modules = "each module's switch is the on/off switch of its feature card (SE.CARDS module)",
}

-- Valid section and card for a link target: an older section key goes to its group (SE.SECTION_ALIAS); a card that
-- is not in that section, or is Goblinomics only in Ledger mode, comes back nil (the section opens at its top).
function SE.Target(section, card)
  section = SE.SectionKey(SE.MovedTab(section, card))
  local def = card and SE.CardDef(section, card)
  return section, (def and SE.CardShown(def)) and card or nil
end

-- ## Search
-- The Settings page keeps a search index, a list of { section, tab (the card), text, kind, under, pro } built with the
-- page (UI/SettingsPage.lua): one record per labelled row (under: the sub-heading it sits below; head: it is one), plus
-- one per section (kind "section": its name and description) and per card (kind "section": its title). SE.Search keeps
-- the records whose text holds every word of the query, ignoring case (SE.Fold), in index order, and skips the records
-- of Goblinomics-only cards and blocks while that mode is off (rec.pro) and of rows hidden now (a record's optional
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

-- The key of the place a record sits in: its section, and its card.
function SE.SearchPlaceKey(rec)
  return rec.section .. "\0" .. (rec.tab or "")
end

-- Whether a record is on the page now: not in a Goblinomics-only card or block in Ledger mode (rec.pro), and its
-- optional shown() is not false.
local function recShown(rec)
  if rec.pro and not (A.Mode and A.Mode.Pro()) then return false end
  return not (rec.shown and not rec.shown())
end

function SE.Search(index, query, max)
  local words = SE.SearchWords(query)
  local hits, n, counts = {}, 0, {}
  if #words == 0 then return hits, 0, counts end
  max = max or SE.SEARCH_MAX
  local seen = {}
  for _, rec in ipairs(index) do
    if type(rec.text) == "string" and recShown(rec) then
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

-- The place a record sits in: "Section", or "Section > Card".
function SE.SearchPlace(rec) return SE.Place(rec.section, rec.tab) end

-- Hits grouped by place (section, or a section's card), in the order each place first comes: { section, tab (the
-- card), place (SE.SearchPlace), sec (the place's own record when it matched), rows (the row records, in order),
-- count (every match there, from SE.Search's counts, kept or not) }.
function SE.SearchPlaces(hits, counts)
  local out, byKey = {}, {}
  for _, rec in ipairs(hits) do
    local key = SE.SearchPlaceKey(rec)
    local p = byKey[key]
    if not p then
      p = { section = rec.section, tab = rec.tab, place = SE.SearchPlace(rec), rows = {}, count = counts and counts[key] }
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

-- FAL-623: the Item tooltip lines tab moved from Prices and deals to the Tooltips group; a saved or linked
-- (market, tooltip) lands there.
function SE.MovedTab(section, tab)
  if section == "market" and tab == "tooltip" then return "tooltips", "tooltip" end
  return section, tab
end

-- Valid section key for a stored value: an older key goes to its group, an unknown one to the first section.
function SE.SectionKey(key)
  key = SE.SECTION_ALIAS[key] or key
  for _, d in ipairs(SE.SECTIONS) do if d.key == key then return key end end
  return SE.DEFAULT_SECTION
end

-- Page state that survives both resets and a profile switch, and the first-run pointer's flag (Mode.Used).
SE.KEEP = { settingsSection = true, settingsTab = true, settingsGoblinTab = true, goblinHintSeen = true }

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
-- clearing it changes every total, which a fresh look should not. Tags, the snipe list
-- and kept and ignored items (db.kept, db.ignoredItems) live outside settings (shared by every profile), so neither reset touches them. setupDone goes with them: setup asks
-- for the mode and what you made, so clearing those runs it again (gone: the line when it is cleared).
SE.MADE = {
  { key = "watchGroups", label = L["Watch groups and their items"] },
  { key = "phaseMarkers", label = L["Before & after dates"] },
  { key = "ignoredChars", label = L["Ignored characters"] },
  { key = "goblinomics", label = L["Goblinomics"] },
  { key = "setupDone", label = L["First-time setup done"], gone = L["First-time setup runs again"] },
}

-- What both resets keep that is not made of settings (SHARED_LINE: the settings that trim shared data, SE.SHARED),
-- for the dialogs' Kept column.
local SHARED_LINE = L["Price history and archive limits"]
SE.RESET_ALWAYS = { L["Profiles"], SHARED_LINE, L["Records, price history, tags, My list, kept and ignored items"] }

-- The dialog line that names a cleared setting: a section's settings (SE.WHERE), the module switches, a place on
-- screen, or what a page remembers (SE.NO_CONTROL).
local RESET_WHAT = {
  everyday = L["General: what opens first, time range, window, look"],
  selling = L["Selling: auction cards, undercuts, sell verdict, vendor and disenchant"],
  mail = L["Mail: warning, summary and the mail helper"],
  bags = L["Bags and loot: sell badges and drop cards"],
  market = L["Prices and deals: price recording, deals, Sniper and price checks"],
  tooltips = L["Tooltips: the item tooltip lines switch and the lines' settings"],
  crafting = L["Crafting: crafts per list and min profit"],
  yours = L["Your data: gold counting, debug messages and Use SkillUp Forever and Polestar"],
}
local MODULES = L["Feature switches: all back on"]
local POSITIONS = L["Window size and position, minimap button, Mail helper panel and Take gold button positions"]
local POSITION_KEYS = { window = true, windowSize = true, minimap = true, mailPanel = true, mailGoldPos = true, mailToastDock = true, dePos = true, shoppingPos = true, helperWin = true, tipEditorWin = true }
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
  if k == "modules" then return MODULES end
  local where = SE.WHERE[k]
  local section = where and where[1] or (k == "quietV1" and "yours") -- the quiet-chat flag only sets debug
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
  rank[MODULES], rank[POSITIONS], rank[VIEWS] = #SE.SECTIONS + 1, #SE.SECTIONS + 2, #SE.SECTIONS + 3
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

-- The modules whose switch is a card of the section, in card order.
function SE.SectionModules(section)
  local out = {}
  for _, c in ipairs(SE.CARDS[section] or {}) do if c.module then out[#out + 1] = c.module end end
  return out
end

-- Back to defaults for one section, in place; the other sections keep their settings.
function SE.ResetSection(s, section)
  for _, k in ipairs(SE.SectionResetKeys(section)) do s[k] = nil end
  A.DB.MigrateSettings(s)
  return s
end

-- A section's reset, live, with the same undo copy as the Danger block's (Restore settings from before the reset).
-- The modules of its cards go back on too, their default.
function SE.ResetSectionNow(section)
  local d = A.DB.Get()
  d.resetUndo = { t = time(), profile = A.Profiles.Active(), settings = copy(d.settings) }
  SE.ResetSection(d.settings, section)
  for _, mod in ipairs(SE.SectionModules(section)) do A.Modules.Set(mod, true) end
  if A.UI and A.UI.ApplyAll then A.UI.ApplyAll()
  else A.Mode.Notify(); A.Modules.Notify() end
  A.Data.Changed()
end

-- The keys a card's own reset (its header's Reset, a row's reset arrow) can clear: those SE.WHERE puts on the card,
-- less what Reset settings keeps.
function SE.CardResetKeys(section, card)
  local out = {}
  for k, w in pairs(SE.WHERE) do
    if w[1] == section and w[2] == card and not SE.ResetKeeps(k, false) then out[#out + 1] = k end
  end
  table.sort(out)
  return out
end

-- The settings as they are right after a reset: a fresh table the migration filled. The Settings page reads a
-- control's default through it (what get() shows with these settings).
function SE.Defaults()
  local s = {}
  A.DB.MigrateSettings(s)
  return s
end

-- Back to defaults for a few keys (a row's reset, a card's), live, the given modules back on. No undo copy: that
-- stays the one of the last section or full reset.
function SE.ResetKeysNow(keys, mods)
  local s = A.DB.Get().settings
  for _, k in ipairs(keys) do s[k] = nil end
  A.DB.MigrateSettings(s)
  for _, mod in ipairs(mods or {}) do A.Modules.Set(mod, true) end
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
    return nil, L["Those settings belong to the profile %s. Switch back to it in Settings > Your data > Profiles to restore them."]:format(tostring(u.profile))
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
    text = L["Erase ALL records (postings, sales, purchases, failures)? Settings and price history are kept. A safety copy is kept; restore it from Settings > Your data > Export, import and backups."],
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
    EditBoxOnEnterPressed = function(box) A.Util.PopupEnter(box) end,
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
    EditBoxOnEnterPressed = function(box) A.Util.PopupEnter(box) end,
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
    EditBoxOnEnterPressed = function(box) A.Util.PopupEnter(box) end,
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

  -- Clear all kept / ignored items (Settings > Your data > Tags, groups, kept and ignored); the text names how many.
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
    EditBoxOnEnterPressed = function(box) A.Util.PopupEnter(box) end,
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
    EditBoxOnEnterPressed = function(box) A.Util.PopupEnter(box) end,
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
