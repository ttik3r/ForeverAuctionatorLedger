-- Modules: the features the user can switch off (the switch on each feature card in Settings, A.Settings.CARDS). Every module is on until
-- AHLEDGER_DB.settings.modules[key] = false. This file is the only reader and writer of that table; the rest of
-- the addon asks A.Modules.On(key) at the point where it would start the module's work (a page tab, an event
-- handler, a scan) and reacts to A.Modules.Subscribe for what must change at once (tabs, the Auction House panel,
-- the minimap button). Core stays on whatever is switched: the Ledger and Activity pages, Plan and Settings, the
-- recorders for sales, purchases and prices, and the price history. See docs/design.md "Modules".
--
-- A module can lean on another (`uses`). Its note says what it loses while that one is off, and the code does exactly
-- that: the dependent's own surface is dropped (a tab, a row kind, a column's way), the shared work stops only when no
-- module that needs it is left on.
local A = FAL
local L = A.L
local M = {}
A.Modules = M

M.GROUPS = {
  { key = "pages", label = L["Pages"] },
  { key = "tools", label = L["Goblinomics tools"] },
  { key = "around", label = L["Around the game"] },
}

-- key: the setting. page: the nav page the module is. tool: the Goblinomics tool (UI.GOLD_MODES key) it is.
-- note: shown at the top of the module's Settings card. uses: { { key, lost } } what this module loses while `key` is off
-- (lost reads after "<module> is off:" on the dependent's card and after "<dependent>:" on the card of the module that is off).
M.LIST = {
  { key = "farming", group = "pages", label = L["Farming"], page = "farming",
    note = L["The Farming page: gold per hour and mob drops, from your loot.\nOff still records loot."],
    uses = { { "market", L["no Market button and no Add to Watchlist"] } } },
  { key = "market", group = "pages", label = L["Market"], page = "market",
    note = L["The Market page and every link into it.\nOff still records prices."] },
  { key = "helpers", group = "pages", label = L["Services"], page = "helpers",
    note = L["The Services tab and its pages' own windows."],
    uses = { { "disenchant", L["no Disenchanting helper"] } } },
  { key = "bags", group = "pages", label = L["Bags"], page = "bags",
    note = L["The Bags page, Bags on the AH panel and Plan's bag rows.\nOff stops the sell advice for bags."] },
  { key = "stats", group = "pages", label = L["Stats"], page = "stats",
    note = L["The Stats page and the Ledger tiles that open it. Records are still kept."],
    uses = { { "market", L["no Market button"] } } },

  { key = "sniper", group = "tools", label = L["Sniper"], tool = "snipe",
    note = L["The Sniper tab, its keys and Plan's buy rows.\nDisenchant and Vendor use it to search the AH."] },
  { key = "crafts", group = "tools", label = L["Crafts"], tool = "crafts", page = "levelup",
    note = L["The Crafts tab, the Level up tab, Plan's craft rows, its Auctionator List and the \"worth more as\" tooltip line."] },
  { key = "disenchant", group = "tools", label = L["Disenchant"], tool = "de",
    note = L["The Disenchant tab and disenchanting as a way to sell in Bags, on Plan and in item tooltips."],
    uses = { { "sniper", L["rows go to the Ledger Shopping List instead of searching the AH"] } } },
  { key = "vendor", group = "tools", label = L["Vendor"], tool = "vendor",
    note = L["The Vendor tab and selling to a vendor as a way to sell in Bags, on Plan and in item tooltips."],
    uses = { { "sniper", L["rows go to the Ledger Shopping List instead of searching the AH"] },
             { "crafts", L["no \"Craft for vendor\" list"] } } },
  { key = "crates", group = "tools", label = L["Crates and writs"], tool = "crates",
    note = L["The Crates tab and its tooltip line: cheapest crate fills and writs (WoW: Forever)."],
    uses = { { "crafts", L["writs use the AH price only, no craft cost"] } } },

  { key = "ahpanel", group = "around", label = L["AH panel"],
    note = L["The AH panel: bags, recent posts, undercuts and the tool tabs."],
    uses = { { "bags", L["no Bags tab"] } } },
  { key = "shopping", group = "around", label = L["Ledger Shopping List"],
    note = L["The Ledger Shopping List window and its item menu entry.\nOff keeps the list."] },
  { key = "sellguard", group = "around", label = L["Sell protection"],
    note = L["Blocks Post when a vendor pays more.\nAlt-click Post to post anyway."] },
  { key = "minimap", group = "around", label = L["Minimap button"],
    note = L["The button on the minimap. /fal still opens the window."] },
  { key = "tooltip", group = "around", label = L["Item tooltip lines"],
    note = L["The Ledger lines on item tooltips."],
    uses = { { "vendor", L["the verdict has no vendor way"] }, { "disenchant", L["the verdict has no disenchant way"] },
             { "crafts", L["no \"worth more as\" line"] }, { "crates", L["no crate or writ line"] } } },
  { key = "cooldowns", group = "around", label = L["Profession cooldown alerts"],
    note = L["Records cooldowns and says what's ready at login (/fal cd).\nPrices them per day in Crafts."],
    uses = { { "crafts", L["no Cooldowns list"] } } },
  { key = "recipes", group = "around", label = L["Recipe sources"],
    note = L["Where to learn each recipe, and who knows it or can learn it.\nComes with the vendors, drops and trainer fees players saw in Forever; vendors you open add to it."],
    uses = { { "crafts", L["no Can learn list"] }, { "tooltip", L["no recipe lines on item tooltips"] } } },
  { key = "scanspeed", group = "around", label = L["Sell speed from scans"],
    note = L["Rates how fast your items sell from Auctionator's scans.\nFeeds the sell chance. Never scans the AH itself."] },
  { key = "awayreport", group = "around", label = L["While you were away"],
    note = L["One chat line at login: sales in your mailbox and postings that ended.\nMailbox sales need Expiring mail alerts."] },
  { key = "mailexpiry", group = "around", label = L["Expiring mail alerts"],
    note = L["The warning when mail is about to expire, and the mail rows on Plan."],
    uses = { { "minimap", L["no mail lines on the button's tooltip"] } } },
  { key = "mailhelper", group = "around", label = L["Mail helper"],
    note = L["The Send Mail panel that fills a mail for an alt, and the Take gold button.\nIt never sends: you press Send."],
    uses = { { "disenchant", L["with no bag addon, nothing goes to the enchanter"] } } },
}

local BY_KEY = {}
for _, m in ipairs(M.LIST) do BY_KEY[m.key] = m end

local subscribers = {}

local function settings()
  local db = A.DB and A.DB.ready and A.DB.Get()
  return db and db.settings
end

function M.Def(key) return BY_KEY[key] end
function M.Label(key) return BY_KEY[key] and BY_KEY[key].label or tostring(key) end

-- What a Self-Found character cannot do (FAL-649: no AH, no mail to or from players, no trade): these modules read as
-- off on it, whatever the account's switch says, and the switch is left as it is for the other characters.
local SELF_FOUND_OFF = { sniper = true, ahpanel = true, sellguard = true, shopping = true, mailhelper = true }

-- The account's switch: true unless settings.modules[key] is false.
local function switchedOn(s, key)
  local t = s and s.modules
  return not (type(t) == "table" and t[key] == false)
end

-- True unless the module is switched off, or this character cannot use it (M.Blocked). A missing setting (fresh save,
-- reset), a key that is not a module and a database that is not ready all read as on.
function M.On(key)
  if SELF_FOUND_OFF[key] and A.Util.SelfFound() then return false end
  return switchedOn(settings(), key)
end

-- Why this character cannot use the module (its Settings card says so), or nil.
function M.Blocked(key)
  if SELF_FOUND_OFF[key] and A.Util.SelfFound() then
    return L["Off: this character is Self-Found and cannot use the auction house, mail or trade."]
  end
end

-- True when at least one of the modules is on: the test of work several modules share (it runs while any needs it).
function M.AnyOn(...)
  for i = 1, select("#", ...) do
    if M.On((select(i, ...))) then return true end
  end
  return false
end

-- The module that is the nav page / Goblinomics tool, or nil (Ledger, Activity, Plan and Settings are core).
function M.ForPage(page)
  for _, m in ipairs(M.LIST) do if m.page == page then return m.key end end
end
function M.ForTool(tool)
  for _, m in ipairs(M.LIST) do if m.tool == tool then return m.key end end
end
function M.PageOn(page)
  local k = M.ForPage(page)
  return k == nil or M.On(k)
end
function M.ToolOn(tool)
  local k = M.ForTool(tool)
  return k == nil or M.On(k)
end

-- A string of the on/off state of every module: a cache key that must change with a switch.
function M.Sig()
  local t = {}
  for i, m in ipairs(M.LIST) do t[i] = M.On(m.key) and "1" or "0" end
  return table.concat(t)
end

-- fn(key) after every change; key is nil when the whole table may have changed (reset, restore, import).
function M.Subscribe(fn) subscribers[#subscribers + 1] = fn end

function M.Notify(key)
  for _, fn in ipairs(subscribers) do
    local ok, err = pcall(fn, key)
    if not ok and A.UI and A.UI.LogOnce then A.UI.LogOnce("modules-sub", "a module switch handler failed: " .. tostring(err)) end
  end
  -- What the modules feed (the sell verdicts, the Plan, every cached price line) is recomputed.
  if A.ItemStats and A.ItemStats.Invalidate then A.ItemStats.Invalidate() end
  if A.Data and A.DB and A.DB.ready then A.Data.Changed() end
end

local told = {} -- TellOnce: modules already announced as off; a switch clears it

-- Switch a module for the account. Off is saved as settings.modules[key] = false, on drops the key. Returns false for an
-- unknown key or without a database.
function M.Set(key, on)
  if not BY_KEY[key] then return false end
  local s = settings()
  if not s then return false end
  on = on and true or false
  if on == switchedOn(s, key) then return true end
  if on then
    if s.modules then s.modules[key] = nil end
  else
    s.modules = type(s.modules) == "table" and s.modules or {}
    s.modules[key] = false
  end
  told[key] = nil
  M.Notify(key)
  return true
end

-- The one chat line for a way in (a slash command, a link, a saved tab) that lands on a module that is off.
function M.Tell(key)
  A.Print(L["%s is off. Turn it on in Settings > %s."]:format(M.Label(key), A.Settings.Place(A.Settings.ModuleCard(key))))
end

-- Tell, for a click that repeats (row clicks): once per module until the module has been on again.
function M.TellOnce(key)
  if told[key] then return end
  told[key] = true
  M.Tell(key)
end

-- What a module that is on loses to the modules it uses that are off: "Bags is off: no Bags tab." or nil.
function M.Lost(key)
  local m = BY_KEY[key]
  if not (m and m.uses and M.On(key)) then return nil end
  local parts = {}
  for _, u in ipairs(m.uses) do
    if not M.On(u[1]) then parts[#parts + 1] = L["%s is off: %s."]:format(M.Label(u[1]), u[2]) end
  end
  return #parts > 0 and table.concat(parts, " ") or nil
end

-- What the modules that are on lose to this one while it is off: "Auction House panel: no Bags tab." or nil.
function M.Effects(key)
  if M.On(key) then return nil end
  local parts = {}
  for _, m in ipairs(M.LIST) do
    if m.uses and M.On(m.key) then
      for _, u in ipairs(m.uses) do
        if u[1] == key then parts[#parts + 1] = L["%s: %s."]:format(m.label, u[2]) end
      end
    end
  end
  return #parts > 0 and (L["Off. %s"]:format(table.concat(parts, " "))) or nil
end
