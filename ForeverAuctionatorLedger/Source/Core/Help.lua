-- Help topics (the Help page, UI/HelpPage.lua) and the What's new line after an update.
-- A topic is { key, title, q = { { q, a, link } } }. A link opens a place: { settings = section[, tab = tab] }
-- (a Goblinomics tab or a block of SE.BLOCK_ALIAS) or { page = page key } (A.DB.PAGE_KEYS).
-- The What's new topic is filled from A.WhatsNew (Core/WhatsNew.lua, generated from CHANGELOG.md).
local A = AHLedger
local H = {}
A.Help = H

H.NEW = "new" -- the What's new topic

H.TOPICS = {
  { key = "start", title = "Getting started", q = {
    { q = "What does the addon do?",
      a = "It records what you post, sell, buy, cancel and let expire at the auction house, with the real AH cut and deposits, so you see what you really earned." },
    { q = "Ledger or Goblinomics?",
      a = "Ledger is the default: your records, Activity, Market, Bags and Stats. Goblinomics adds trading tools: Plan, Sniper, Crafts, Disenchant and Vendor. Click the goblin logo to switch. Both use the same records.",
      link = { settings = "general" } },
    { q = "Where do I start?",
      a = "Open the window with the minimap button or /fal. Post and sell as usual: the addon records it. The Ledger page shows what came in and went out.",
      link = { page = "ledger" } },
    { q = "Can I turn parts off?",
      a = "Yes. Modules turns pages, tools, tooltip lines and alerts on or off, with no reload.",
      link = { settings = "modules" } },
    { q = "How do I run setup again?",
      a = "Profiles in Settings > General has Run setup again, or type /fal setup.",
      link = { settings = "general", tab = "profiles" } },
  } },
  { key = "prices", title = "Where prices come from", q = {
    { q = "Where do prices come from?",
      a = "From Auctionator only. The addon never scans the auction house itself. Scan with Auctionator and the prices here update." },
    { q = "Why is a price missing or old?",
      a = "Auctionator has not seen that item lately. Scan at the auction house, then look again." },
    { q = "Is price history kept?",
      a = "After each Auctionator scan the addon keeps daily prices, then weekly ones, for the Market chart. Data & backups sets how long.",
      link = { settings = "data" } },
    { q = "Does anything leave my game?",
      a = "No. Everything stays in your saved variables. Nothing is sent anywhere." },
  } },
  { key = "mail", title = "Opening the mailbox", q = {
    { q = "Why open the mailbox?",
      a = "Sales, expired and cancelled auctions arrive by mail. They are recorded when you open the mailbox, so open it after you post or sell." },
    { q = "I use a mail opener addon.",
      a = "That works. If a mail is taken before its invoice loads, the row is marked (estimated) in Activity and fixed once the invoice can be read.",
      link = { page = "activity" } },
    { q = "What is the mail helper?",
      a = "At the mailbox, a panel beside Send Mail fills a mail to an alt with items from your bags. You still press Send yourself.",
      link = { settings = "chat", tab = "mail" } },
  } },
  { key = "chance", title = "Sell chance badges", q = {
    { q = "What is sell chance?",
      a = "The chance a listed unit sells within 24 hours, from the hours you listed the item and its sales in the last 30 days. The same number shows everywhere." },
    { q = "What does low confidence mean?",
      a = "Under 3 sales or under 2 hours listed. Treat the number as a rough guess until you have more history." },
    { q = "What does stale mean?",
      a = "Nothing was posted or sold for over 3 days, so the number may be out of date." },
    { q = "What do AH, VENDOR and DISENCHANT mean in tooltips?",
      a = "The way to sell the item that pays the most after fees and your sell chance.",
      link = { settings = "tooltips" } },
  } },
  { key = "sniper", title = "Sniper buying", q = {
    { q = "Where is the Sniper?",
      a = "Turn on Goblinomics mode. At the auction house, the panel has a Sniper tab.",
      link = { settings = "goblinomics", tab = "sniper" } },
    { q = "Does it buy on its own?",
      a = "Never. Each press does one thing: Scan runs one search, Buy checks the listing again, Confirm buys it." },
    { q = "What does it suggest?",
      a = "Items seen today at or below your buy share of the usual price, that sell often and make a profit after the AH cut.",
      link = { settings = "goblinomics", tab = "picks" } },
    { q = "Can I use keys or the mouse wheel?",
      a = "Set the Scan and Buy keys in Key bindings. With the mouse over the results, wheel up buys or confirms and wheel down skips.",
      link = { settings = "keys" } },
  } },
  { key = "data", title = "Import and backups", q = {
    { q = "Can I bring in my old history?",
      a = "Yes: from Journalator, Auctionator and TSM. Undo last import removes what an import added.",
      link = { settings = "data" } },
    { q = "Are my records backed up?",
      a = "Two copies are kept: the state at login, and a safety copy before a reset, erase, import or restore. Data & backups can restore them." },
    { q = "What do backups leave out?",
      a = "Price history, inventory, gold and recipes. Records, settings and the import log are kept." },
    { q = "Can I move my data?",
      a = "Export gives your records and settings as text. Import string reads it back: it keeps a safety copy first, then merges or replaces." },
  } },
  { key = "bugs", title = "Reporting a bug", q = {
    { q = "How do I report a bug?",
      a = "Type /fal bug. A window shows a plain report. Copy it and paste it into a GitHub issue." },
    { q = "What is in the report?",
      a = "Addon and game version, a few settings, record counts and the last errors. Names, realms and gold amounts are left out. Read it before you post it." },
    { q = "Is anything sent?",
      a = "No. You copy the report yourself." },
  } },
  { key = "commands", title = "Commands", q = {
    { q = "Opening things",
      a = "/fal opens the window. /fal ledger, activity, market, bags and stats open a page. /fal options opens Settings. /fal help opens this page." },
    { q = "Goblinomics",
      a = "/fal pro on or off switches the mode. /fal plan and /fal sniper open those pages." },
    { q = "Your data",
      a = "/fal export, /fal import string, /fal restore and /fal size." },
    { q = "Everything else",
      a = "/fal bug for a bug report, /fal new for what changed, /fal setup to run setup again. /fal with any other word lists every command." },
  } },
  { key = H.NEW, title = "What's new", q = {} },
}

-- The topics, the What's new one filled from A.WhatsNew (newest release first) on first use.
local filled = false
function H.Topics()
  if not filled then
    filled = true
    local q = H.Topic(H.NEW).q
    q[#q + 1] = { q = "Seeing this again", a = "Type /fal new, or click ? beside the cog." }
    local notes = type(A.WhatsNew) == "table" and A.WhatsNew or {}
    for _, r in ipairs(notes) do
      local lines = {}
      for _, item in ipairs(r.items or {}) do lines[#lines + 1] = "- " .. item end
      q[#q + 1] = { q = "Version " .. tostring(r.version) .. (r.date and r.date ~= "" and (" (" .. r.date .. ")") or ""),
        a = table.concat(lines, "\n") }
    end
    if #notes == 0 then q[#q + 1] = { q = "No release notes yet", a = "Notes show here after an update." } end
  end
  return H.TOPICS
end

function H.Topic(key)
  for _, t in ipairs(H.TOPICS) do if t.key == key then return t end end
end

-- Whether a link names a real place (a Settings section, with a tab it has, or a page).
function H.LinkValid(link)
  if type(link) ~= "table" then return false end
  local SE = A.Settings
  if link.settings then
    local known = false
    for _, d in ipairs(SE.SECTIONS) do if d.key == link.settings then known = true end end
    if not known then return false end
    if link.tab == nil then return true end
    if link.settings == "goblinomics" then
      for _, t in ipairs(SE.GOBLIN_TABS) do if t.key == link.tab then return true end end
      return false
    end
    return SE.BLOCK_ALIAS[link.tab] ~= nil
  end
  if link.page then
    for _, k in ipairs(A.DB.PAGE_KEYS) do if k == link.page then return true end end
  end
  return false
end

-- Whether a Settings link can be followed in the current mode (Goblinomics sections are hidden in Ledger mode).
function H.SettingsShown(link)
  return A.Settings.SectionKey(link.settings) == link.settings
end

-- ## What's new after an update ------------------------------------------------------
-- db.whatsNewSeen (DB root, not a setting) holds the version whose notes the player has been told about.
-- None yet (a fresh install, or a save from before this): the current version is written, silently.
-- A different one with player notes in `notes` (default A.WhatsNew): one chat line, then the new version is
-- written; while setup is still to do, nothing (the line waits for a later login). A different one without
-- notes (a contributors-only release, which /fal new would not list): written, silently. The same one, or no
-- version from the client: nothing. Returns the line to print, or nil.
function H.CheckNews(db, version, needsSetup, notes)
  if type(db) ~= "table" or type(version) ~= "string" or version == "" then return nil end
  local seen = db.whatsNewSeen
  if seen == version then return nil end
  local listed = false
  for _, r in ipairs(type(notes or A.WhatsNew) == "table" and (notes or A.WhatsNew) or {}) do
    if r.version == version and type(r.items) == "table" and #r.items > 0 then listed = true end
  end
  if type(seen) ~= "string" or not listed then db.whatsNewSeen = version; return nil end
  if needsSetup then return nil end
  db.whatsNewSeen = version
  return "Updated to " .. version .. ". /fal new shows what changed."
end

-- The player opened What's new: no line for this version.
function H.MarkSeen()
  local v = A.Version()
  if v and A.DB.ready then A.DB.Get().whatsNewSeen = v end
end

-- 3 s after login (out of combat), the line if there is one.
local afterCombat = false
local function notice()
  if not A.DB.ready then return end
  if InCombatLockdown and InCombatLockdown() then afterCombat = true; return end
  local line = H.CheckNews(A.DB.Get(), A.Version(), A.Profiles.NeedsSetup())
  if line then A.Print(line) end
end
H.Notice = notice

A.Events.Register("PLAYER_LOGIN", function()
  if C_Timer and C_Timer.After then C_Timer.After(3, notice) else notice() end
end)
A.Events.Register("PLAYER_REGEN_ENABLED", function()
  if afterCombat then afterCombat = false; notice() end
end)
