-- Bug report for /fal bug. The player picks the area (a module or a core page) and the kind of problem and may say
-- what happened; BR.Build(db, env) turns that into one report in three shapes: the text shown in the dialog, one line
-- to paste in Discord, and a GitHub new-issue link with the form filled in. It reads only db, env and side-effect-free
-- addon functions (each fact under pcall), and nothing is sent anywhere. The debug log is left out (its lines carry
-- item names and amounts). Facts are counts, switches and ages; gold settings say only "set". Error text is scrubbed:
-- file paths reduced to file:line, Name-Realm, money amounts, coin textures and item links replaced. The report stays
-- English, for the maintainer; only the dialog is translated.
local A = FAL
local L = A.L
local BR = {}
A.BugReport = BR

BR.HEADER = "No names, realms or gold amounts are included. Review before posting."
BR.ISSUE_URL = "https://github.com/ttik3r/ForeverAuctionatorLedger/issues/new?template=bug-report.yml"
BR.DISCORD_MAX = 1900 -- a Discord message holds 2000 characters
BR.URL_MAX = 3500 -- GitHub drops longer links; this one also survives the sign-in redirect, which grows it by 2/3
BR.TEXT_MAX = 300 -- what the player types
BR.ERROR_KINDS = 5
local LISTS = { "sales", "purchases", "failures", "other", "crafts", "loot", "sessions" }
-- Addons that change what the Ledger sees (auctions, mail, bags, the UI); a loaded one is named with its version.
BR.ADDONS = { "Journalator", "TradeSkillMaster", "AuctionMaster", "Mastercraft", "Midas", "AHledger", "GoldCap",
  "Craftonomics", "ForeverTrading", "AuctionCharts", "Postal", "TradeSkillMaster_Mailing", "Baganator", "BetterBags",
  "BetterBags_Forever", "Bagnon", "BagBrother", "BagSync", "Syndicator", "ElvUI", "EllesmereUI", "Blackthornes_UI",
  "BugSack" }

-- The kinds of problem: key, the dialog's label, and the English name in the report.
BR.PROBLEMS = {
  { key = "error", label = L["A Lua error popped up"], en = "Lua error" },
  { key = "wrong", label = L["A number, price or profit looks wrong"], en = "Wrong number" },
  { key = "missing", label = L["A sale, purchase, posting or mail was not recorded"], en = "Not recorded" },
  { key = "layout", label = L["Text or a window looks wrong"], en = "Looks wrong" },
  { key = "nothing", label = L["A button, key or menu does nothing"], en = "Does nothing" },
  { key = "slow", label = L["Slow, or the game freezes"], en = "Slow" },
  { key = "other", label = L["Something else"], en = "Other" },
}

-- The core areas, before the modules (A.Modules.LIST, by key) in the area menu.
local CORE = {
  { key = "general", label = L["Not sure"] },
  { key = "ledger", label = L["Ledger"] },
  { key = "activity", label = L["Activity"] },
  { key = "plan", label = L["Plan"] },
  { key = "recording", label = L["Recording sales, purchases and mail"] },
  { key = "prices", label = L["Prices from Auctionator"] },
  { key = "importexport", label = L["Import and export"] },
  { key = "settings", label = L["Settings"] },
}

-- { { key, label, group } } for the area menu: the core areas (group "core"), then every module (its M.GROUPS key).
function BR.Areas()
  local out = {}
  for _, a in ipairs(CORE) do out[#out + 1] = { key = a.key, label = a.label, group = "core" } end
  for _, m in ipairs(A.Modules.LIST) do out[#out + 1] = { key = m.key, label = m.label, group = m.group } end
  return out
end

-- The area of the open page (view.page) and Goblinomics tool (view.trade); "general" when nothing fits.
function BR.AreaFor(page, trade)
  if page == "goldmaking" then
    if trade == "plan" then return "plan" end
    return trade and A.Modules.ForTool(trade) or "general"
  end
  if page == "ledger" or page == "activity" or page == "settings" then return page end
  return page and A.Modules.ForPage(page) or "general"
end

-- The first n bytes of s or fewer, never ending inside a UTF-8 character (a continuation byte, 0x80-0xBF, would
-- start what is left).
function BR.Cut(s, n)
  if #s <= n then return s end
  while n > 0 do
    local b = s:byte(n + 1)
    if b < 0x80 or b > 0xBF then break end
    n = n - 1
  end
  return s:sub(1, n)
end

-- Scrubs error text: item links and coin textures become <item>/<money>, money amounts become <money>, file paths
-- reduce to file:line, and Name-Realm pairs become <char>.
function BR.Scrub(text)
  text = tostring(text)
  text = text:gsub("|H.-|h.-|h", "<item>")
  text = text:gsub("|T.-|t", "<money>")
  text = text:gsub("|c%x%x%x%x%x%x%x%x", "")
  text = text:gsub("|r", "")
  text = text:gsub("[^%s]*[\\/]([%w_%-%.]+%.lua):(%d+)", "%1:%2")
  text = text:gsub("%d+%s*[gsc]%f[%A]", "<money>")
  return (text:gsub("%a[%a']*%-%a[%w']*", "<char>"))
end

-- What the player typed, on one line: an item they linked reads "[Name] (item 1234)", other codes go, and it is
-- capped at BR.TEXT_MAX bytes.
function BR.Clean(text)
  text = tostring(text or "")
  text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  text = text:gsub("|Hitem:(%d+)[^|]*|h(.-)|h", "%2 (item %1)")
  text = text:gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", "")
  text = text:gsub("||", "|"):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
  if #text > BR.TEXT_MAX then text = BR.Cut(text, BR.TEXT_MAX) .. "..." end
  return text
end

local function count(t)
  local n = 0
  if type(t) == "table" then for _ in pairs(t) do n = n + 1 end end
  return n
end
local function len(t) return type(t) == "table" and #t or 0 end
local function onoff(v) return v and "on" or "off" end
local function isset(v) return v and "set" or "unset" end
-- A function's value, or nil when it is missing or throws.
local function try(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, v = pcall(fn, ...)
  if ok then return v end
end
local function ago(t, now)
  t = tonumber(t)
  if not t then return nil end
  local d = math.max(0, now - t)
  if d < 3600 then return math.floor(d / 60) .. "m ago" end
  if d < 172800 then return math.floor(d / 3600) .. "h ago" end
  return math.floor(d / 86400) .. "d ago"
end
local function ahOpen()
  return try(function() return AuctionHouseFrame ~= nil and AuctionHouseFrame:IsShown() and true or false end)
end
local function char() return try(A.Util and A.Util.Char) end
local function mine(t)
  local c = char()
  return c and type(t) == "table" and t[c] or nil
end
local function module(f, key) f("module", onoff(A.Modules.On(key))) end

-- Facts per area. Each is fn(f, db, s, now); f(label, value) adds "label value" and skips a nil value. Counts,
-- switches and ages only: no names, item names or gold amounts.
local FACTS = {}
FACTS.ledger = function(f, db, s)
  f("range", s.range or "default")
  f("default tab", s.defaultTab or "default")
  f("ignored characters", count(s.ignoredChars))
  f("gold snapshots", count(db.gold))
  f("transfers counted", onoff(s.includeTransfers == true))
end
FACTS.activity = function(f, db, s)
  f("view", s.activityView or "ah")
  f("postings", count(db.postings))
  f("pending purchases", len(db.pendingPurchase))
  f("sold notices", len(db.soldNotices))
  f("columns changed", onoff(s.columns ~= nil))
end
FACTS.farming = function(f, db, s)
  f("view", s.farmingView or "gathering")
  f("loot records", len(db.loot))
  f("with loot archive", len(A.Archive.LootList(db)))
end
FACTS.plan = function(f, db, s)
  local P = A.Plan or {}
  f("horizon", try(P.Horizon, s))
  f("invest", isset(try(P.Invest, s) ~= nil))
  f("min profit", isset(try(P.MinProfit, s) ~= nil))
  f("free slots known", onoff(try(P.FreeSlots, db, char()) ~= nil))
  for _, k in ipairs({ "sniper", "crafts", "disenchant", "vendor", "bags", "cooldowns", "crates", "recipes" }) do f(k, onoff(A.Modules.On(k))) end
end
FACTS.recording = function(f, db, s, now)
  for _, k in ipairs({ "sales", "purchases", "failures" }) do
    local list = db[k]
    f("last " .. k:sub(1, -2), type(list) == "table" and list[#list] and ago(list[#list].t, now) or "never")
  end
  f("pending purchases", len(db.pendingPurchase))
  f("sold notices", len(db.soldNotices))
  f("mail seen", count(db.seenMail))
  f("AH visits", len(db.ahVisits))
  f("record prices", onoff(s.recordPrices ~= false))
  f("mailbox API", onoff(GetInboxNumItems ~= nil))
end
FACTS.prices = function(f, db, s)
  local H = A.History or {}
  f("Auctionator data", onoff(try(H.Available)))
  f("history days", try(H.HistoryDays))
  f("can sell", onoff(try(H.CanSell)))
  f("own price days", count(db.candles))
  f("own price weeks", count(db.weeks))
  f("record all items", onoff(s.recordAllPrices == true))
  f("keep days", s.candleDays or "default")
end
FACTS.importexport = function(f, db, s, now)
  local last = try(A.ImportLog and A.ImportLog.Last, db)
  f("last import", last and (tostring(last.source) .. " " .. tostring(last.n) .. " records " .. (ago(last.t, now) or "")) or "none")
  f("imports logged", len(db.imports))
  f("imported keys", count(db.importedKeys))
  local bak = try(A.DB.BackupInfo)
  f("backup", bak and bak.prev and ((bak.prev.reason or "?") .. " " .. (ago(bak.prev.t, now) or "")) or "none")
  f("archive months", s.archiveMonths or "default")
  f("Journalator", A.Settings.AddonStatus("Journalator"))
end
FACTS.settings = function(f, db, s)
  f("section", s.settingsSection or "default")
  f("profiles", len(try(A.Profiles and A.Profiles.List)))
  f("setup done", onoff(s.setupDone == true))
  f("debug", onoff(s.debug == true))
  f("price check", onoff(s.priceCheck == true))
end
FACTS.market = function(f, db, s)
  module(f, "market")
  f("watch groups", len(s.watchGroups))
  f("price days", count(db.candles))
  f("Auctionator data", onoff(try(A.History and A.History.Available)))
  f("view", s.marketMode or "default")
end
FACTS.bags = function(f, db, s, now)
  module(f, "bags")
  local inv = mine(db.inv)
  f("characters seen", count(db.inv))
  f("bags seen", inv and type(inv.t) == "table" and ago(inv.t.bags, now) or "never")
  f("free slots known", onoff(inv ~= nil and inv.free ~= nil))
  f("kept", count(db.kept))
  f("ignored", try(A.IgnoredItems and A.IgnoredItems.Count, db))
  for _, k in ipairs({ "disenchant", "vendor" }) do f(k, onoff(A.Modules.On(k))) end
end
FACTS.stats = function(f, db, s)
  module(f, "stats")
  f("section", s.statsSection or "default")
  f("range", s.range or "default")
  f("phase markers", len(s.phaseMarkers))
  f("transfers counted", onoff(s.includeTransfers == true))
end
FACTS.sniper = function(f, db, s)
  module(f, "sniper")
  local S = A.Sniper or {}
  local st = try(S.Status)
  if st then
    f("scan", (st.running and "running" or st.done and "done" or "idle") .. " " .. st.index .. "/" .. st.total)
    f("hits", st.hits)
    f("stale", st.stale)
    f("failed", st.failed)
    f("throttled", onoff(st.throttled))
  end
  f("AH open", onoff(try(S.Ready)))
  f("list", len(db.sniper))
  local pct = try(S.DefaultPct)
  f("buy at", pct and (math.floor(pct * 100 + 0.5) .. "%"))
  f("max price age", try(S.MaxAgeDays))
  f("afford check", onoff(try(S.AffordOn)))
  f("bag check", onoff(try(S.BagCheckOn)))
  f("ask", try(S.AskMode))
  f("show risky", onoff(s.sniperShowRisky == true))
  f("reserve", isset((try(S.Reserve) or 0) > 0))
  f("spend cap", isset(try(S.SpendCap) ~= nil))
end
FACTS.crafts = function(f, db, s)
  module(f, "crafts")
  local C = A.Crafting or {}
  f("recipes", try(C.Count, db))
  f("batch", try(C.Batch, s))
  f("min profit", isset((try(C.MinProfit, s) or 0) > 0))
  f("crafts recorded", len(db.crafts))
  f("characters with professions", count(db.profSkill))
end
FACTS.disenchant = function(f, db, s)
  module(f, "disenchant")
  local D = A.DEHelper or {}
  f("epics", onoff(try(D.Epics)))
  f("skip sold", onoff(try(D.SkipSold)))
  f("can disenchant", tostring(mine(db.canDE)))
  f("destroys", len(db.destroys))
  f("sniper", onoff(A.Modules.On("sniper")))
end
FACTS.vendor = function(f, db, s)
  module(f, "vendor")
  local m = try(A.VendorDeals and A.VendorDeals.Margin)
  f("margin", m and (math.floor(m * 100 + 0.5) .. "%"))
  f("gear", onoff(s.vendorGear == true)) -- VendorDeals.GearOn: off by default
  f("view", s.vendorView or "default")
  for _, k in ipairs({ "sniper", "crafts" }) do f(k, onoff(A.Modules.On(k))) end
end
FACTS.crates = function(f, db, s)
  module(f, "crates")
  local t = type(db.trade) == "table" and db.trade or {}
  f("favor learned", count(t.favor))
  f("bundles", count(t.bundles))
  f("writs", count(t.writs))
  f("crate data", onoff(A.CrateData ~= nil))
  f("crafts", onoff(A.Modules.On("crafts")))
end
FACTS.ahpanel = function(f, db, s, now)
  module(f, "ahpanel")
  f("AH open", onoff(ahOpen()))
  local own = mine(db.owned)
  f("own auctions", own and len(own.list) or "none")
  f("own auctions seen", own and ago(own.t, now) or "never")
  f("switch to Goblinomics at AH", onoff(s.ahGoblinomics == true))
end
FACTS.sellguard = function(f)
  module(f, "sellguard")
  f("AH open", onoff(ahOpen()))
  f("Auctionator sell tab", onoff(try(A.History and A.History.CanSell)))
end
FACTS.minimap = function(f, db, s)
  module(f, "minimap")
  f("moved", onoff(type(s.minimap) == "table"))
end
FACTS.tooltip = function(f, db, s)
  module(f, "tooltip")
  local t = type(s.tooltip) == "table" and s.tooltip or {}
  local modes = {}
  for _, mode in pairs(type(t.lines) == "table" and t.lines or {}) do modes[mode] = (modes[mode] or 0) + 1 end
  local parts = {}
  for _, mode in ipairs({ "always", "shift", "alt", "off" }) do
    if modes[mode] then parts[#parts + 1] = mode .. " " .. modes[mode] end
  end
  f("lines changed", #parts > 0 and table.concat(parts, " ") or "none")
  f("period", t.period or "default")
  f("hide vendor price", onoff(t.hideSellPrice == true))
  for _, k in ipairs({ "vendor", "disenchant", "crafts", "crates", "recipes" }) do f(k, onoff(A.Modules.On(k))) end
end
FACTS.cooldowns = function(f, db, s, now)
  module(f, "cooldowns")
  local list = try(A.Cooldowns and A.Cooldowns.List, db, now) or {}
  local ready = 0
  for _, c in ipairs(list) do if c.ready then ready = ready + 1 end end
  f("recorded", #list)
  f("ready", ready)
end
FACTS.recipes = function(f, db)
  module(f, "recipes")
  f("recipes", try(A.Crafting and A.Crafting.Count, db))
  f("characters with known recipes", count(db.knownRecipes))
  f("seen at vendors", count(db.recipeSeen))
  for _, k in ipairs({ "crafts", "tooltip" }) do f(k, onoff(A.Modules.On(k))) end
end
FACTS.scanspeed = function(f, db, s, now)
  module(f, "scanspeed")
  local st = A.ScanDiff and A.ScanDiff.state or {}
  f("passes", st.passes)
  f("last pass", st.lastT and ago(st.lastT, now) or "never")
  f("running", onoff(st.running))
  local items = 0
  for _, h in pairs(type(db.scanDiff) == "table" and db.scanDiff or {}) do items = items + count(h) end
  f("houses", count(db.scanDiff))
  f("items", items)
end
FACTS.awayreport = function(f, db, s, now)
  module(f, "awayreport")
  f("characters", count(db.away))
  f("away", ago(mine(db.away), now) or "unknown")
  f("mailexpiry", onoff(A.Modules.On("mailexpiry")))
end
FACTS.mailexpiry = function(f, db, s, now)
  module(f, "mailexpiry")
  f("warn days", try(A.MailExpiry and A.MailExpiry.Days, s))
  f("characters", count(db.mailExpiry))
  local snap = mine(db.mailExpiry)
  f("mails", snap and len(snap.mails) or "none")
  f("mailbox seen", snap and ago(snap.t, now) or "never")
end
FACTS.mailhelper = function(f, db, s)
  module(f, "mailhelper")
  local M = A.MailHelper or {}
  f("alt 1", isset(try(M.Alt, 1) ~= nil))
  f("alt 2", isset(try(M.Alt, 2) ~= nil))
  f("fallback", onoff(try(M.Fallback)))
  f("gold only button", onoff(try(M.GoldOn)))
  f("disenchant", onoff(A.Modules.On("disenchant")))
end

-- Extra facts per kind of problem, whatever the area.
local PROBLEM_FACTS = {
  missing = FACTS.recording,
  wrong = function(f, db, s)
    f("Auctionator data", onoff(try(A.History and A.History.Available)))
    f("transfers counted", onoff(s.includeTransfers == true))
    f("flips on same character", onoff(s.flipsSameChar == true))
  end,
  layout = function(f, db, s)
    local sz = s.windowSize
    f("window", type(sz) == "table" and (tostring(sz[1]) .. "x" .. tostring(sz[2])) or "default")
    f("font", s.font or "default")
    local ui = try(function() return UIParent:GetEffectiveScale() end)
    f("UI scale", ui and string.format("%.2f", ui))
    local w, h = try(GetScreenWidth), try(GetScreenHeight)
    f("screen", w and h and (math.floor(w) .. "x" .. math.floor(h)))
  end,
  slow = function(f, db)
    local size = try(A.Export and A.Export.Size, db, AHLEDGER_BAK)
    local bytes = A.Export and A.Export.Bytes
    if size and bytes then
      f("saved data", bytes(size.total or 0))
      f("prices", bytes((size.candles or 0) + (size.candlesBW or 0)))
      f("scans", bytes(size.scans or 0))
    end
    f("record all items", onoff(db.settings and db.settings.recordAllPrices == true))
  end,
  nothing = function(f)
    f("in combat", onoff(try(InCombatLockdown)))
    f("AH open", onoff(ahOpen()))
  end,
}

-- "label value, label value" from one facts function, or nil when it adds none.
local function factLine(name, fn, db, s, now)
  local out = {}
  local function f(label, v) if v ~= nil then out[#out + 1] = label .. " " .. tostring(v) end end
  local ok, err = pcall(fn, f, db, s, now)
  if not ok then out[#out + 1] = "failed: " .. BR.Scrub(err) end
  return #out > 0 and (name .. ": " .. table.concat(out, ", ")) or nil
end

-- The errors grouped by their scrubbed text, newest first: "Foo.lua:42: boom (x25, 3m ago, EVENT) < Bar.lua:10".
local function errorLines(errors, now, max)
  local seen, order = {}, {}
  for i = #errors, 1, -1 do
    local e = errors[i]
    local msg = BR.Scrub(e.msg)
    if #msg > 240 then msg = BR.Cut(msg, 240) .. "..." end
    local g = seen[msg]
    if g then g.n = g.n + 1 else
      g = { msg = msg, n = 1, t = e.t, event = e.event }
      seen[msg] = g
      order[#order + 1] = g
    end
  end
  local out = {}
  for i = 1, math.min(max, #order) do
    local g = order[i]
    local line = g.msg .. " (x" .. g.n .. ", " .. (ago(g.t, now) or "?") .. ", " .. tostring(g.event) .. ")"
    out[#out + 1] = line
  end
  return out, #order
end

local function find(list, key)
  for _, it in ipairs(list) do if it.key == key then return it end end
end

local function enc(s)
  return (tostring(s):gsub("[^%w%-%._~]", function(c) return string.format("%%%02X", c:byte()) end))
end

-- The GitHub link: the form's title, steps, version, report and error fields. Until it fits BR.URL_MAX, report lines
-- go in the order of drop (the generic ones), then error lines from the end, then the report lines of later (the
-- picked area's own facts last). With them all gone the link is far below the limit: the typed text is capped.
local function issueURL(title, steps, version, report, errors, drop, later)
  local gone, errs = {}, { unpack(errors) }
  local function build()
    local lines = {}
    for i, l in ipairs(report) do if not gone[i] then lines[#lines + 1] = l end end
    local parts = { BR.ISSUE_URL, "&title=", enc(title), "&version=", enc(version) }
    if steps ~= "" then parts[#parts + 1] = "&steps=" .. enc(steps) end
    parts[#parts + 1] = "&report=" .. enc(table.concat(lines, "\n"))
    if #errs > 0 then parts[#parts + 1] = "&error=" .. enc(table.concat(errs, "\n")) end
    return table.concat(parts)
  end
  local url, d, l = build(), 1, 1
  while #url > BR.URL_MAX do
    if drop[d] then gone[drop[d]] = true; d = d + 1
    elseif #errs > 0 then errs[#errs] = nil
    elseif later[l] then gone[later[l]] = true; l = l + 1
    else break end
    url = build()
  end
  return url
end

-- env: version, build, locale, auctionator (true when loaded), auctionatorVersion, addons ({ "Name 1.2" }), page,
-- area, problem, text (what the player typed), now; errors defaults to A.ErrorLog. The Skin and text size come from
-- db.settings. Returns { text, discord, url, title }.
function BR.Build(db, env)
  env = env or {}
  local s = db.settings or {}
  local now = env.now or time()
  local area = env.area or "general"
  local areaDef = find(BR.Areas(), area)
  local problem = find(BR.PROBLEMS, env.problem) or BR.PROBLEMS[#BR.PROBLEMS]
  local said = BR.Clean(env.text)

  -- generic[i]: fact i says nothing about the picked area or problem, so a too-long link drops it first.
  local facts, generic = {}, {}
  local function add(line, isGeneric)
    if line then facts[#facts + 1] = line; generic[#facts] = isGeneric end
  end
  local game = "Game " .. (env.build or "unknown") .. " " .. (env.locale or "unknown")
  add("Addon " .. (env.version or "unknown") .. " | " .. game .. " | " .. (s.goblinomics and "Goblinomics" or "Ledger mode")
    .. " | open " .. (env.page or "none"))
  local addons = env.auctionator and ("Auctionator " .. (env.auctionatorVersion or "unknown")) or "Auctionator not loaded"
  if env.addons and #env.addons > 0 then addons = addons .. " | " .. table.concat(env.addons, ", ") end
  add(addons, true)
  add("Look: skin " .. (s.skin or "default") .. ", text size " .. (s.textSize or "normal") .. ", scale "
    .. tostring(s.scale or 1), true)
  local off = {}
  for _, m in ipairs(A.Modules.LIST) do if not A.Modules.On(m.key) then off[#off + 1] = m.key end end
  add("Modules off: " .. (#off > 0 and table.concat(off, ", ") or "none"), true)
  local counts = {}
  for _, k in ipairs(LISTS) do counts[#counts + 1] = k .. " " .. #(db[k] or {}) end
  add("Schema " .. tostring(db.version) .. " | Records: " .. table.concat(counts, ", "), true)
  if FACTS[area] then add(factLine(area, FACTS[area], db, s, now)) end
  if PROBLEM_FACTS[problem.key] and PROBLEM_FACTS[problem.key] ~= FACTS[area] then
    add(factLine(problem.en, PROBLEM_FACTS[problem.key], db, s, now))
  end
  local errs, kinds = errorLines(env.errors or A.ErrorLog or {}, now, BR.ERROR_KINDS)

  local where = "Area: " .. area .. " | Problem: " .. problem.en
  local text = { "Forever Auctionator Ledger bug report", BR.HEADER, "", where }
  if said ~= "" then text[#text + 1] = "What happened: " .. said end
  for _, line in ipairs(facts) do text[#text + 1] = line end
  text[#text + 1] = kinds == 0 and "Errors: none" or ("Errors (" .. kinds .. " kinds):")
  for _, e in ipairs(errs) do text[#text + 1] = "  " .. e end

  local discord = { "FAL bug", where }
  if said ~= "" then discord[#discord + 1] = "What happened: " .. said end
  for _, line in ipairs(facts) do discord[#discord + 1] = line end
  discord[#discord + 1] = "Errors: " .. (kinds == 0 and "none" or table.concat(errs, " ; ", 1, math.min(3, #errs)))
  local line = table.concat(discord, " | ")
  if #line > BR.DISCORD_MAX then line = BR.Cut(line, BR.DISCORD_MAX - 3) .. "..." end

  local title = "[" .. (areaDef and area or "general") .. "] " .. problem.en
  if said ~= "" then title = title .. ": " .. (#said > 70 and (BR.Cut(said, 70) .. "...") or said) end
  -- The report field: where, then the facts (fact i is line i + 1); the drop orders for a too-long link.
  local report, drop, later = { where }, {}, {}
  for i, l in ipairs(facts) do
    report[i + 1] = l
    if generic[i] then drop[#drop + 1] = i + 1 end
  end
  for i = #facts, 1, -1 do if not generic[i] then later[#later + 1] = i + 1 end end
  return {
    text = table.concat(text, "\n"),
    discord = line,
    title = title,
    url = issueURL(title, said, env.version or "", report, errs, drop, later),
  }
end

-- Live values for the report; each lookup is pcall-wrapped so a missing API leaves "unknown".
function BR.Env()
  local env = { version = A.Version(), addons = {} }
  local ok, v, b = pcall(GetBuildInfo)
  if ok and v then env.build = tostring(v) .. " (" .. tostring(b) .. ")" end
  local okL, loc = pcall(GetLocale)
  if okL then env.locale = loc end
  local state, aver = A.Settings.AddonStatus("Auctionator")
  env.auctionator = state == "loaded"
  env.auctionatorVersion = aver
  for _, name in ipairs(BR.ADDONS) do
    local st, ver = A.Settings.AddonStatus(name)
    if st == "loaded" then env.addons[#env.addons + 1] = name .. " " .. (ver or "") end
  end
  local view = A.UI and A.UI.ActiveView and A.UI.ActiveView()
  if view and view.page then
    env.page = view.page .. (view.page == "goldmaking" and view.trade and ("/" .. view.trade) or "")
    env.area = BR.AreaFor(view.page, view.trade)
  end
  return env
end
