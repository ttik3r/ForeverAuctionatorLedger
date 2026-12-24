-- Help topics (the Help page, UI/HelpPage.lua) and the news after an update (UI/WhatsNew.lua, or a chat line).
-- A topic is { key, title, q = { { q, a, link } } }. A link opens a place: { settings = section[, tab = card] }
-- (a card of SE.CARDS, opened) or { page = page key } (A.DB.PAGE_KEYS).
-- The What's new topic is filled from A.WhatsNew (Core/WhatsNew.lua, generated from CHANGELOG.md).
local A = AGB
local L = A.L
local H = {}
A.Help = H

H.NEW = "new" -- the What's new topic

H.TOPICS = {
  { key = "start", title = L["Getting started"], q = {
    { q = L["What does the addon do?"],
      a = L["It records your AH posts, sales, buys, cancels and expiries.\nProfit counts the real AH cut and deposits."] },
    { q = L["Ledger mode or Goblinomics?"],
      a = L["Ledger mode (default): your records, Activity, Market, Bags and Stats."] .. "\nGoblinomics: " .. A.Mode.ABOUT,
      link = { settings = "everyday", tab = "mode" } },
    { q = L["Where do I start?"],
      a = L["Post and sell as usual. Open the Ledger page (minimap button or /agb) to see what came in and went out."],
      link = { page = "ledger" } },
    { q = L["Can I turn parts off?"],
      a = L["Yes. Each card in Settings has a switch for its page, tool, tooltip lines or alert, with no reload."],
      link = { settings = "everyday" } },
    { q = L["How do I run setup again?"],
      a = L["Profiles in Settings > Your data has Run setup again, or type /agb setup."],
      link = { settings = "yours", tab = "profiles" } },
  } },
  { key = "prices", title = L["Where prices come from"], q = {
    { q = L["Where do prices come from?"],
      a = L["From Auctionator only; the addon never scans the AH itself.\nScan with Auctionator to update them."] },
    { q = L["Why is a price missing or old?"],
      a = L["Auctionator has not seen that item lately. Scan at the AH, then look again."] },
    { q = L["Is price history kept?"],
      a = L["Yes: daily, then weekly, for the Market chart.\nPrice history in Settings sets how long."],
      link = { settings = "market", tab = "history" } },
    { q = L["Does anything leave my game?"],
      a = L["No. Everything stays in your saved variables. Nothing is sent anywhere."] },
  } },
  { key = "mail", title = L["Opening the mailbox"], q = {
    { q = L["Why open the mailbox?"],
      a = L["Sales, expired and cancelled postings arrive by mail.\nThey are recorded when you open the mailbox."] },
    { q = L["I use a mail opener addon."],
      a = L["That works.\nA mail taken before its invoice loads shows as (estimated) in Activity until the invoice can be read."],
      link = { page = "activity" } },
    { q = L["What is the mail helper?"],
      a = L["A panel beside Send Mail fills a mail to an alt with items from your bags.\nYou press Send."],
      link = { settings = "mail", tab = "mailhelper" } },
  } },
  { key = "chance", title = L["Sell chance badges"], q = {
    { q = L["What is sell chance?"],
      a = L["The chance a posted unit sells within 24 hours.\nIt comes from your postings and sales of the last 30 days."] },
    { q = L["What does low confidence mean?"],
      a = L["Under 3 sales or under 2 hours posted.\nTreat it as a rough guess."] },
    { q = L["What does stale mean?"],
      a = L["Nothing was posted or sold for over 3 days, so the number may be out of date."] },
    { q = L["What do AH, VENDOR and DISENCHANT mean in tooltips?"],
      a = L["The way to sell the item that nets the most, given your sell chance."],
      link = { settings = "tooltips", tab = "tooltip" } },
  } },
  { key = "sniper", title = L["Sniper buying"], q = {
    { q = L["Where is the Sniper?"],
      a = L["Turn on Goblinomics. At the AH, the panel has a Sniper tab."],
      link = { settings = "market", tab = "sniper" } },
    { q = L["Does it buy on its own?"],
      a = L["Never. Each press does one thing: Scan runs one search, Buy checks the listing again, Confirm buys it."] },
    { q = L["What stops a buy that costs too much?"],
      a = L["Buy safety checks your gold, your per-purchase cap and your bag space.\nA higher price needs another press of Buy in the confirmation window."],
      link = { settings = "market", tab = "safety" } },
    { q = L["What does it suggest?"],
      a = L["Items seen today at or under your buy share of the market value.\nThey sell often and make a profit net of the AH cut."],
      link = { settings = "market", tab = "sniper" } },
    { q = L["Can I use keys or the mouse wheel?"],
      a = L["Set the Scan and Buy keys in Key bindings.\nOver the results: wheel up buys or confirms, wheel down skips."],
      link = { settings = "everyday", tab = "keys" } },
  } },
  { key = "data", title = L["Import and backups"], q = {
    { q = L["Can I bring in my old history?"],
      a = L["Yes: from Journalator, Forever Profiteer, Auctionator and TSM. Undo last import removes what an import added."],
      link = { settings = "yours", tab = "backup" } },
    { q = L["Are my records backed up?"],
      a = L["Two copies: one from login, and a safety copy before a reset, erase, import or restore.\nRestore them in Export, import and backups."] },
    { q = L["What do backups leave out?"],
      a = L["Price history, inventory, gold and recipes. Records, settings and the import log are kept."] },
    { q = L["Can I move my data?"],
      a = L["Export gives your records and settings as text.\nImport string merges or replaces them, after a safety copy."] },
  } },
  { key = "bugs", title = L["Reporting a bug"], q = {
    { q = L["How do I report a bug?"],
      a = L["Type /agb bug. Pick where it happens and what, add a few words, then copy the line for Discord #bugs or the GitHub link."] },
    { q = L["What is in the report?"],
      a = L["Versions, your other auction, mail and bag addons, a few settings, record counts and the last errors. No names, realms or gold amounts. Read it before you post it."] },
    { q = L["Is anything sent?"],
      a = L["No. You copy the report yourself."] },
    { q = L["Is there a Discord?"],
      a = L["Yes: discord.gg/ah7rYrht85. Bugs go in #bugs, questions in #help and ideas in #suggestions."] },
  } },
  { key = "commands", title = L["Commands"], q = {
    { q = L["Opening things"],
      a = L["/agb opens the window.\n/agb ledger, activity, market, bags or stats opens that page.\n/agb options opens Settings, /agb help this page."] },
    { q = L["Goblinomics"],
      a = L["/agb pro on or off switches Goblinomics. /agb plan and /agb sniper open those pages."] },
    { q = L["Your data"],
      a = L["/agb export, /agb import string, /agb restore and /agb size."] },
    { q = L["Everything else"],
      a = L["/agb bug: report a bug.\n/agb new: what changed.\n/agb setup: run setup again.\n/agb with any other word lists every command."] },
  } },
  { key = H.NEW, title = L["What's new"], q = {} },
}

-- A release's heading: "Version 1.2.0 (2027-01-01)".
local function versionTitle(r)
  return L["Version "] .. tostring(r.version) .. (r.date and r.date ~= "" and (" (" .. r.date .. ")") or "")
end

-- The whole entry: its subject, then the rest (no space before a rest that goes on with punctuation: "**Mail**, too"),
-- then its tooltip rows (docs/tooltip-style.md), one per line: a heading, then "- row" or "- Term: text".
function H.Full(item)
  local out = item.subject
  if item.text ~= "" then out = out .. (item.text:find("^[,.;:!?)]") and "" or " ") .. item.text end
  for _, sec in ipairs(item.sections or {}) do
    if sec.heading then out = out .. "\n  " .. sec.heading end
    for _, row in ipairs(sec.rows) do
      local text = type(row) == "string" and row or row.formula or (row.term .. ": " .. row.text)
      out = out .. "\n  - " .. text
    end
  end
  if item.foot then out = out .. "\n  " .. item.foot end
  return out
end

-- The topics, the What's new one filled from A.WhatsNew (newest release first) on first use.
local filled = false
function H.Topics()
  if not filled then
    filled = true
    local q = H.Topic(H.NEW).q
    q[#q + 1] = { q = L["Seeing this again"], a = L["Type /agb new, or click ? beside the cog."] }
    local notes = type(A.WhatsNew) == "table" and A.WhatsNew or {}
    for _, r in ipairs(notes) do
      local lines = {}
      for _, item in ipairs(r.items or {}) do lines[#lines + 1] = "- " .. H.Full(item) end
      q[#q + 1] = { q = versionTitle(r), a = table.concat(lines, "\n") }
    end
    if #notes == 0 then q[#q + 1] = { q = L["No release notes yet"], a = L["Notes show here after an update."] } end
  end
  return H.TOPICS
end

function H.Topic(key)
  for _, t in ipairs(H.TOPICS) do if t.key == key then return t end end
end

-- Whether a link names a real place (a Settings section, with a card it has, or a page).
function H.LinkValid(link)
  if type(link) ~= "table" then return false end
  local SE = A.Settings
  if link.settings then
    local known = false
    for _, d in ipairs(SE.SECTIONS) do if d.key == link.settings then known = true end end
    if not known then return false end
    if link.tab == nil then return true end
    return SE.CardDef(link.settings, link.tab) ~= nil
  end
  if link.page then
    for _, k in ipairs(A.DB.PAGE_KEYS) do if k == link.page then return true end end
  end
  return false
end

-- Whether a Settings link can be followed in the current mode (Goblinomics-only cards are hidden in Ledger mode).
function H.SettingsShown(link)
  local section, card = A.Settings.Target(link.settings, link.tab)
  return section == link.settings and card == link.tab
end

-- ## What's new after an update ------------------------------------------------------
-- Compare two dotted versions number by number, a missing part as 0 (0.1.6 < 0.1.6.1 < 0.1.10): -1, 0 or 1.
local function compareVersions(a, b)
  local pa, pb = {}, {}
  for n in a:gmatch("%d+") do pa[#pa + 1] = tonumber(n) end
  for n in b:gmatch("%d+") do pb[#pb + 1] = tonumber(n) end
  for i = 1, math.max(#pa, #pb) do
    local x, y = pa[i] or 0, pb[i] or 0
    if x ~= y then return x < y and -1 or 1 end
  end
  return 0
end

-- The releases in notes (newest first) newer than the version `seen` and up to `current`: none after a downgrade, and
-- a seen version the notes leave out (a contributors-only release) still bounds them.
function H.Since(seen, notes, current)
  local out = {}
  for _, r in ipairs(notes) do
    if compareVersions(r.version, seen) > 0 and (not current or compareVersions(r.version, current) <= 0) then
      out[#out + 1] = r
    end
  end
  return out
end

-- What the What's new window lists (UI/WhatsNew.lua), one release after another: its version, then its Added, Changed
-- and Removed entries under a heading each, one row per entry (the window shows its subject, the whole entry on hover),
-- then its fixes as one row that counts them. Rows: { kind = "version", text }, { kind = "group", text },
-- { kind = "item", item }, { kind = "fixes", text, items }.
local LISTED = { { "added", L["New features"] }, { "changed", L["Changes"] }, { "removed", L["Removed"] } }
function H.NewsRows(releases)
  local rows = {}
  for _, r in ipairs(releases) do
    rows[#rows + 1] = { kind = "version", text = versionTitle(r) }
    for _, g in ipairs(LISTED) do
      local head = false
      for _, item in ipairs(r.items) do
        if item.group == g[1] then
          if not head then head = true; rows[#rows + 1] = { kind = "group", text = g[2] } end
          rows[#rows + 1] = { kind = "item", item = item }
        end
      end
    end
    local fixes = {}
    for _, item in ipairs(r.items) do if item.group == "fixed" then fixes[#fixes + 1] = item end end
    if #fixes > 0 then
      rows[#rows + 1] = { kind = "fixes", items = fixes,
        text = #fixes == 1 and L["Plus 1 fix."] or L["Plus %d fixes."]:format(#fixes) }
    end
  end
  return rows
end

-- db.whatsNewSeen (DB root, not a setting) holds the version whose notes the player has been told about.
-- None yet (a fresh install, or a save from before this): the current version is written, silently.
-- A different one with player notes in `notes` (default A.WhatsNew): the new version is written and the chat line
-- returned, with the releases since the one seen (for the What's new window); while setup is still to do, nothing
-- (the news waits for a later login). A different one without notes (a contributors-only release, which /agb new
-- would not list), or with no release since the one seen (a downgrade): written, silently. The same one, or no
-- version from the client: nothing.
-- Returns the line to print and the releases to show, or nil.
function H.CheckNews(db, version, needsSetup, notes)
  if type(db) ~= "table" or type(version) ~= "string" or version == "" then return nil end
  local seen = db.whatsNewSeen
  if seen == version then return nil end
  notes = notes or A.WhatsNew
  if type(notes) ~= "table" then notes = {} end
  local listed = false
  for _, r in ipairs(notes) do
    if r.version == version and type(r.items) == "table" and #r.items > 0 then listed = true end
  end
  if type(seen) ~= "string" or not listed then db.whatsNewSeen = version; return nil end
  if needsSetup then return nil end
  db.whatsNewSeen = version
  local since = H.Since(seen, notes, version)
  if #since == 0 then return nil end
  return L["Updated to %s. /agb new shows what changed."]:format(version), since
end

-- The player opened What's new: no news for this version.
function H.MarkSeen()
  local v = A.Version()
  if v and A.DB.ready then A.DB.Get().whatsNewSeen = v end
end

-- 3 s after login (out of combat), the news if there is some: the What's new window, or the chat line when the
-- player turned the window off (settings.whatsNewPopup = false) or there is no window.
local afterCombat = false
local function notice()
  if not A.DB.ready then return end
  if InCombatLockdown and InCombatLockdown() then afterCombat = true; return end
  local db = A.DB.Get()
  local line, since = H.CheckNews(db, A.Version(), A.Profiles.NeedsSetup())
  if not line then return end
  if (db.settings or {}).whatsNewPopup ~= false and A.UI and A.UI.ShowWhatsNew and A.UI.ShowWhatsNew(since) then return end
  A.Print(line)
end
H.Notice = notice

A.Events.Register("PLAYER_LOGIN", function()
  if C_Timer and C_Timer.After then C_Timer.After(3, notice) else notice() end
end)
A.Events.Register("PLAYER_REGEN_ENABLED", function()
  if afterCombat then afterCombat = false; notice() end
end)
