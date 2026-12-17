local A = FAL
local L = A.L
local DB = { ready = false }
A.DB = DB

local VERSION = 5
DB.VERSION = VERSION -- the schema version: 2 added the Goblinomics mode, goldTab and watch groups; 3 dropped 0 gold snapshots;
-- 4 added profiles (Core/Profiles.lua) and marked existing saves as set up; 5 moved craft stocks, raid prep and the
-- Sniper's stock cap into one Targets store (DB.MigrateTargets)

local function defaults()
  return {
    version = VERSION,
    nextId = 1,
    postings = {},     -- [id] = posting
    sales = {},
    purchases = {},
    failures = {},
    costOverrides = {},
    settings = {},
    soldNotices = {},  -- {itemName, t, char}
    seenMail = {},     -- ["<char>|<mail content>"] = { send times }: AH mail already recorded, see Recorder/Mail
    pendingPurchase = {}, -- {t, event, char}
    candles = {},      -- [itemKey][day] = {o, h, l, c, n, a} (n = 1: only c, n, a), see Recorder/Prices
    candlesBW = {},    -- same shape, samples taken at a Blackwater AH
    weeks = {},        -- [itemKey][weekStartDay] = {o, h, l, c, n, a}: candles past candleDays rolled up weekly
    weeksBW = {},      -- same for candlesBW
    scanDiff = {},     -- [house][itemID] = { {t, units, lowest price, own units}, ... } last scans, see Recorder/ScanDiff
    scanRows = {},     -- [house][scan family] = row counts of the last scans, to spot a cut-short scan (Recorder/ScanDiff)
    importedKeys = {}, -- [key] = true, records imported from Journalator
    recipes = {},      -- [recipeID] = { n, o, q, r = {{itemID, count}}, p, d, th, su, cd }, see Ledger/Crafting, Ledger/LevelUp
    profSkill = {},    -- [char][profession] = { cur, max, t }: last seen profession skill, see Ledger/LevelUp
    levelUpPlans = {}, -- [char][profession] = { t, steps = { { id, from, to } } }: the route whose materials went on the list, see Ledger/LevelUp
    knownRecipes = {}, -- [char][recipeID] = true: recipes the character learned, see Ledger/RecipeSources
    recipeSeen = {},   -- [recipe itemID][npcID] = { n, z, c, cur, amt, t }: recipes seen at vendors, see Ledger/RecipeSources
    placePoints = {},  -- [zone][subzone] = { t, { uiMapID, x, y }, ... }: where gathers and kills happened, at most 4 points a place, see Ledger/PlacePoints
    reputation = {},   -- [char][factionID] = standing id (1 Hated .. 8 Exalted) of the factions recipe items need, see Ledger/RecipeSources
    tags = {},         -- [tagName] = { [itemKey] = true }, see Ledger/Tags
    inv = {},          -- [char] = { bags, bank, mail = {[itemID]=n}, t }, see Ledger/Inventory
    worth = {},        -- [char][unixDay] = copper value of holdings
    gold = {},         -- [char][unixDay] = copper held at the end of that day, see Recorder/Gold
    other = {},        -- non-AH gold: { t, char, kind = Other.KINDS key, amount, source, itemCount, itemID }, see Recorder/OtherGold
    loot = {},         -- { t, char, itemID, qty, source = "mob"|"node"|"container"|"item", sourceName }, see Ledger/Capture
    sessions = {},     -- { start, stop, seen, char, zones, played }, see Ledger/Capture
    crafts = {},       -- { t, char, recipeID, itemID, qty, reagents = {{itemID, qty}} }, see Ledger/Capture
    ahVisits = {},     -- { t, stop, char, house, ah }: auction house open to close, see Ledger/Capture
    destroys = {},     -- { t, method = "de"|"mill"|"prospect", srcItemID, srcQty, results = {{itemID, qty}}, q?, il? }, see Ledger/Destroy
    owned = {},        -- [char] = { t, list = {{auctionID, itemID, qty, buyout, timeLeftSeconds, status}} }: last AH visit
    canDE = {},        -- [char] = true/false: knows Disenchanting, see Ledger/SellAdvisor
    classes = {},      -- [char] = class file ("MAGE"), recorded at login: names in class colours, see Recorder/Gold
    serviceSpells = {}, -- [char][spellID] = true: the conjure, portal, summon and Pick Lock spells it knows, see Recorder/Services
    lockpicking = {},  -- [char] = Lockpicking skill of a character that knows Pick Lock, see Recorder/Services
    mailExpiry = {},   -- [char] = { t, mails = {{ s, f, n, m, x }} } inbox mail with items or gold, see Recorder/MailExpiry
    sniper = {},       -- snipe list: { itemID, mode = "pct"|"max", pct, max }, see Ledger/Sniper
    archive = {},      -- [YYYY-MM] = { sales, purchases, failures, postings }, see Ledger/Archive
    targets = { items = {}, sets = {} }, -- { cap, items = { [itemID] = { keep, set, recipe, extra, extraT, t } }, sets, migrated }, see Ledger/Targets
    away = {},         -- [char] = time of the last logout, see Ledger/AwayReport
    kept = {},         -- [itemID] = t: items the sell advice never suggests selling, see Ledger/Kept
    ignoredItems = {}, -- [itemID] = t: items left out of every list, see Ledger/IgnoredItems
    shopping = {},     -- { { itemID, name, qty } }: the Ledger Shopping list, see Ledger/Shopping
    -- shoppingMirrorGone = true: the old Auctionator list "Ledger Shopping" has been deleted (once), see Ledger/Shopping
    -- shoppingPending = true: that list is the Ledger's (written before FAL-373) and its delete has not run yet, see Ledger/Shopping
    -- shoppingLists = { [list name] = specs }: other Auctionator lists (a Market watch group) whose push waits the same way
    -- shoppingSent = { [list name] = true }: the lists S.SendList has written, so a list of that name is the Ledger's, see Ledger/Shopping
    bagSlots = {},     -- [itemID] = slots: size of every bag seen on a tooltip or worn, account-wide, see Ledger/BagSlots
    trade = {},        -- learned crate and writ facts: { favor = {[sealedCrateID] = n}, favorSeen = {[sealedCrateID] = {[n] = times}}, bundles = {[crateID] = {{itemID?, qty, name}}}, writs = {[questID] = qty} }, see Ledger/Favor
  }
end

-- One global range for every page, seven pages. Old keys map to the closest new one. The saved names are the
-- new ones (ledger, goldmaking); UI.PAGE_ALIAS keeps the old names opening their pages.
DB.PAGE_KEYS = { "ledger", "activity", "farming", "market", "helpers", "levelup", "bags", "goldmaking", "stats" }
local RANGE_OK = { session = true, today = true, ["1d"] = true, ["7d"] = true, ["30d"] = true, ["90d"] = true, reset = true, all = true }
local PAGE_MAP = { summary = "ledger", desk = "ledger", sales = "activity", purchases = "activity", postings = "activity",
  failures = "activity", items = "stats", deals = "goldmaking", sniper = "goldmaking" }

-- Skins (UI/Themes.lua): settings.skin names one; missing or unknown becomes the default. A removed skin becomes the
-- closest one left (REMOVED_SKINS), else the default.
DB.SKIN_KEYS = { "stone", "blizzard", "terminal", "ellesmere" }
local REMOVED_SKINS = { classicdark = "blizzard" } -- also removed: "tritone" and "midnight", which become stone
DB.DEFAULT_SKIN = "stone"

-- The watchlist lives in groups (settings.watchGroups = { {id, name, items} }); "ungrouped" always exists.
-- A pre-v2 flat settings.watchlist moves into it (merged without duplicates when groups already exist, as
-- after an import of an old export string).
DB.UNGROUPED = "ungrouped"
-- The toggles that became modules (their cards' switches in Settings): each old setting that said "off" is now settings.modules[key] = false
-- and the old key is gone. An old "on" (or no key) is the default, so it needs nothing.
local function migrateModules(s)
  local function off(key)
    if type(s.modules) ~= "table" then s.modules = {} end
    s.modules[key] = false
  end
  if type(s.minimap) == "table" then
    if s.minimap.hide == true then off("minimap") end
    s.minimap.hide = nil
  end
  if type(s.tooltip) == "table" then
    if s.tooltip.enabled == false then off("tooltip") end
    s.tooltip.enabled = nil
  end
  if s.ahPanel == false then off("ahpanel") end
  if s.mailExpiryWarn == false then off("mailexpiry") end
  if s.cooldownNotice == false then off("cooldowns") end
  s.ahPanel, s.mailExpiryWarn, s.cooldownNotice = nil, nil, nil
  if type(s.modules) == "table" then
    for k, v in pairs(s.modules) do if v ~= false then s.modules[k] = nil end end -- only "off" is stored
  elseif s.modules ~= nil then
    s.modules = nil
  end
end

-- v1 of the tooltip lines (FAL-493), once (the linesV mark). T.Config used to write every default into the save, so a saved
-- value equal to its old default is a line the player never touched: it takes the new default. A key the player changed stays.
-- A line split into several keys (the market's volatility and volume, the rate's speed and stop, the AH lowest line that
-- became a sub-row of the market value) gives each part the new default when its parent was untouched, else the parent's mode.
local TOOLTIP_V1 = {
  keys = { disenchant = { old = "shift", new = "always" } },
  split = {
    marketVolume = { "market", "always" }, marketVolatility = { "market", "always" },
    rateSpeed = { "rate", "always" }, rateStop = { "rate", "always" }, marketLowest = { "ahLowest", "shift" },
  },
  newDefault = "shift", -- every part of a split line
}
-- v2 (FAL-537): the minimal defaults. Same rule: a line still at its v1 default takes the v2 one, a line the player changed
-- stays, and so does Last sold / Last bought turned off. A saved Ctrl line waits for Alt (Ctrl is no mode any more).
local TOOLTIP_V2 = {
  runnerUp = { "shift", "off" }, disenchant = { "always", "shift" }, convert = { "shift", "off" }, rate = { "always", "off" },
  rateSpeed = { "shift", "off" }, market = { "always", "shift" }, marketLowest = { "shift", "off" }, otherAH = { "shift", "off" },
  sparks = { "shift", "off" }, sellThrough = { "always", "off" }, sold = { "shift", "off" }, failed = { "shift", "off" },
  bought = { "shift", "off" }, paid = { "shift", "off" }, flips = { "shift", "off" }, postHint = { "shift", "off" },
  owned = { "shift", "off" }, stack = { "shift", "off" }, vendorPrice = { "shift", "off" }, craftCost = { "shift", "alt" },
  bagSlot = { "shift", "off" }, recipeWhere = { "always", "alt" }, recipeWho = { "always", "alt" },
  recipeProfit = { "shift", "alt" }, crate = { "always", "alt" },
}
DB.TOOLTIP_LINES_V = 3 -- the mark a fresh settings.tooltip gets (T.Config): it holds the newest defaults
-- v3 (FAL-592): the Trader and Full presets turned Convert first from Shift to On. A save that is one of them but for a
-- Convert first still at Shift had the preset applied before: it takes On, so the editor names its preset again.
local function migrateConvertPreset(t)
  local T = A.Tooltip
  if not (T and T.PresetOf) or t.lines.convert ~= "shift" then return end
  t.lines.convert = "always"
  local p = T.PresetOf(t)
  if p ~= "trader" and p ~= "full" then t.lines.convert = "shift" end
end
local function migrateTooltipLines(s)
  local t = s.tooltip
  if type(t) ~= "table" then s.tooltip = { linesV = DB.TOOLTIP_LINES_V }; return end -- a fresh table (new profile, reset)
  if type(t.lines) == "table" then
    t.lines.exact = nil -- the removed "price from another version" line (FAL-539)
    -- the herb and ore node lines became one (FAL-590): the one the player changed from On, Herbs first
    local l = t.lines
    local function changed(m) return m == "shift" or m == "alt" or m == "off" end
    if l.node == nil and (l.nodeHerb ~= nil or l.nodeOre ~= nil) then
      l.node = changed(l.nodeHerb) and l.nodeHerb or changed(l.nodeOre) and l.nodeOre or l.nodeHerb or l.nodeOre
    end
    l.nodeHerb, l.nodeOre = nil, nil
  end
  if type(t.order) == "table" and type(t.order.mobs) == "table" then -- the merged line keeps the herb line's place
    for i, k in ipairs(t.order.mobs) do if k == "nodeHerb" then t.order.mobs[i] = "node" end end
  end
  if t.linesV == DB.TOOLTIP_LINES_V then return end
  local v = type(t.linesV) == "number" and t.linesV or 0
  t.linesV = DB.TOOLTIP_LINES_V
  local lines = type(t.lines) == "table" and t.lines or nil
  if v < 1 and lines then
    for key, d in pairs(TOOLTIP_V1.keys) do
      if lines[key] == d.old then lines[key] = d.new end
    end
    for child, p in pairs(TOOLTIP_V1.split) do
      local saved = lines[p[1]]
      if lines[child] == nil and type(saved) == "string" then
        lines[child] = saved == p[2] and TOOLTIP_V1.newDefault or saved
      end
    end
    lines.ahLowest = nil
  end
  if v < 2 then
    if t.lastTrades == true then t.lastTrades = false end
    if lines then
      for key, mode in pairs(lines) do
        if mode == "ctrl" then lines[key] = "alt" end
      end
      for key, d in pairs(TOOLTIP_V2) do
        if lines[key] == d[1] then lines[key] = d[2] end
      end
    end
  end
  if lines then migrateConvertPreset(t) end
end

local function migrateWatch(s)
  if type(s.watchGroups) ~= "table" then s.watchGroups = {} end
  local groups, ungrouped = s.watchGroups, nil
  for _, g in ipairs(groups) do
    if type(g) == "table" and g.id == DB.UNGROUPED then ungrouped = g; break end
  end
  local old = s.watchlist
  s.watchlist = nil
  if not ungrouped then
    ungrouped = { id = DB.UNGROUPED, name = "Ungrouped", items = type(old) == "table" and old or {} }
    table.insert(groups, 1, ungrouped)
  elseif type(old) == "table" then
    local have = {}
    for _, g in ipairs(groups) do
      if type(g) == "table" and type(g.items) == "table" then for _, k in ipairs(g.items) do have[tostring(k)] = true end end
    end
    if type(ungrouped.items) ~= "table" then ungrouped.items = {} end
    for _, k in ipairs(old) do
      if not have[tostring(k)] then have[tostring(k)] = true; ungrouped.items[#ungrouped.items + 1] = k end
    end
  end
  if type(ungrouped.items) ~= "table" then ungrouped.items = {} end
  -- v1 of the group kinds (FAL-481): the groups Watch these made before they carried a kind are marked, once
  if not s.watchKindsV then
    A.Watch.MarkKinds(s)
    s.watchKindsV = 1
  end
end

-- Idempotent: also used after a settings reset and when merging settings from an old export.
-- It never sets goblinomics (that needs the whole db: see migrate); a reset leaves it nil, which reads as off.
function DB.MigrateSettings(s)
  local skin = REMOVED_SKINS[s.skin] or DB.DEFAULT_SKIN
  for _, k in ipairs(DB.SKIN_KEYS) do if k == s.skin then skin = k end end
  s.skin = skin
  s.settingsOpen, s.settingsSections = nil, nil -- the docked panel is gone; Settings is a page
  local r = s.range
  if not RANGE_OK[r] then r = RANGE_OK[s.marketRange] and s.marketRange or nil end
  s.range, s.marketRange = r, nil
  if s.defaultTab == "items" then s.statsSection = "items" end -- Items became Stats > By item
  if s.statsSection == "perday" then s.statsSection = nil end -- Items per day was cut
  local tab = PAGE_MAP[s.defaultTab] or s.defaultTab
  local valid = false
  for _, k in ipairs(DB.PAGE_KEYS) do if k == tab then valid = true end end
  s.defaultTab = valid and tab or nil
  -- Flips are gone; Deals modes became Sniper modes (crafts); sniperMode became goldTab (snipe is sniper).
  if s.sniperMode ~= nil then
    if s.goldTab == nil then s.goldTab = s.sniperMode == "snipe" and "sniper" or s.sniperMode end
    s.sniperMode = nil
  end
  if s.goldTab == nil and s.dealsMode == "crafts" then s.goldTab = "crafts" end
  if s.goldTab == "restock" then s.goldTab = "sniper" end -- the Restock tool was removed; the Sniper took over
  if s.settingsGoblinTab == "restock" then s.settingsGoblinTab = "crafts" end -- its settings tab is now Crafts
  s.restockBelow, s.restockLevel = nil, nil
  if type(s.modules) == "table" then
    s.modules.restock = nil
    if next(s.modules) == nil then s.modules = nil end
  end
  if s.goldTab == "bags" then s.goldTab = nil end -- Bags is a page of its own now, not a Goldmaking tool
  if s.goblinomics == true then s.goblinHintSeen = true end -- already in Goblinomics: no first-run pointer (Mode.Used)
  s.dealsMode, s.flipMargin = nil, nil
  s.planMinutes = nil -- Plan has no minutes cap any more
  s.verdictMinGain = nil -- the min gain became the verdictMargin percent (never released)
  s.planReserve = nil -- nor a reserve: an empty Invest box is all the gold on hand
  if s.planHorizon ~= "week" then s.planHorizon = nil end
  if s.planRisk ~= "medium" and s.planRisk ~= "high" then s.planRisk = nil end -- Plan filter: lowest Confidence (nil = any)
  if type(s.planKindsOff) ~= "table" or next(s.planKindsOff) == nil then s.planKindsOff = nil end -- Plan filter: tools turned off
  if s.showTab ~= nil then -- the Auction House tab became a side panel
    if s.showTab == false and s.ahPanel == nil then s.ahPanel = false end
    s.showTab = nil
  end
  if s.activityView ~= "other" then s.activityView = nil end -- Activity page view: AH (default) or Other
  if s.farmingView ~= "mobs" and s.farmingView ~= "materials" then s.farmingView = nil end -- Farming page view: Gathering (default), Mobs & Drops or Materials
  if s.bagsView ~= "stash" then s.bagsView = nil end -- Bags page view: Sell action (default) or Stash
  if s.bagsWindow ~= 1 and s.bagsWindow ~= 3 then s.bagsWindow = nil end -- Bags change window in days: 7 (default), 1 or 3
  if s.bagsNoPct ~= true then s.bagsNoPct = nil end -- Bags % change: shown (default) or hidden by the % chip
  -- Stash holder names: shown (default) or hidden by the person chip
  if s.bagsNoNames ~= true then s.bagsNoNames = nil end
  s.bagsChar = nil -- the Bags Stash character is session-only now
  -- the Ledger home layout per mode (DeskData.Layout): nil = the mode's default
  if s.homeLedger ~= "simple" and s.homeLedger ~= "detailed" then s.homeLedger = nil end
  if s.homeGob ~= "simple" and s.homeGob ~= "detailed" then s.homeGob = nil end
  if s.homeSame ~= true or s.homeLedger == nil or s.homeLedger ~= s.homeGob then s.homeSame = nil end
  s.raidTargets, s.sniperStockCap = nil, nil -- raid prep and the stock cap live in db.targets (DB.MigrateTargets)
  s.useMastercraft = nil -- Mastercraft is no longer read
  s.priceAdvice = nil -- the AH panel's price points are gone with the per-item header
  if s.settingsGoblinTab == "ah" then s.settingsGoblinTab = "sniper" end -- and the AH panel settings tab with them
  s.settingsExpand = nil -- the Settings page has no cogs to expand: each card opens on a click
  migrateWatch(s)
  migrateModules(s)
  migrateTooltipLines(s)
  if not s.quietV1 then s.debug, s.quietV1 = false, true end -- chat is quiet by default; debug messages are opt-in
end

-- Repair keys recorded while the client returned an empty realm ("Aldric-", "-Alliance") or the surname as the
-- realm ("Aldric-Stonehand", "Stonehand-Alliance"). A bad char key maps to the one known character whose name is
-- that first name (or "First Surname") on a real realm; a bad house maps to the one known house of that faction;
-- a surname house maps to the realm of the record's character with that surname (a record without a character:
-- of the one known character with it, when no real character is on that realm). Ambiguous or unknown keys stay.
-- Idempotent. Returns counts: { [list] = { char = n, house = n } }.
local RECORD_LISTS = { "sales", "purchases", "failures", "other", "soldNotices", "pendingPurchase", "loot", "sessions", "crafts", "ahVisits" }

local function splitChar(k)
  if type(k) ~= "string" then return end
  return k:match("^([^%-]*)%-(.*)$")
end
local function badRealm(r) return r == "" or r == "Unknown" end
local function badChar(k) local n, r = splitChar(k); return n ~= nil and badRealm(r) end
-- "First-Surname": the surname answered as the realm. Bad when exactly one "First Surname-<realm>" is known
-- (two, say PvP and Hardcore, stay: no guess).
local function splitName(k, chars)
  local n, r = splitChar(k)
  if not n or n == "" or n:find(" ", 1, true) or badRealm(r) then return end
  local full, found = n .. " " .. r
  for c in pairs(chars) do
    if splitChar(c) == full then
      if found then return nil end
      found = c
    end
  end
  return found
end
local function badHouse(k) local r = type(k) == "string" and k:match("^([^%-]*)%-.+$"); return r and badRealm(r) end

-- every record list, live and archived: fn(listName, record), each posting map flattened
local function eachRecordOf(db, fn)
  for _, name in ipairs(RECORD_LISTS) do
    for _, r in ipairs(db[name] or {}) do fn(name, r) end
  end
  for _, r in pairs(db.postings or {}) do fn("postings", r) end
  for _, m in pairs(db.archive or {}) do
    for _, name in ipairs({ "sales", "purchases", "failures", "other", "loot" }) do
      for _, r in ipairs(m[name] or {}) do fn("archive." .. name, r) end
    end
    for _, r in pairs(m.postings or {}) do fn("archive.postings", r) end
  end
end

-- Every profile's ignoredChars table: the active one (db.settings) and each stored one (db.profiles[name]).
-- Character keys are rewritten in all of them, or a switch would bring back the old key.
local function eachIgnored(db, fn)
  local ig = (db.settings or {}).ignoredChars
  if type(ig) == "table" then fn(ig) end
  for _, s in pairs(type(db.profiles) == "table" and db.profiles or {}) do
    if type(s) == "table" and type(s.ignoredChars) == "table" then fn(s.ignoredChars) end
  end
end

-- Combiners for per-character tables when two keys become one.
local function byDayMax(dst, src)
  for d, v in pairs(src) do if dst[d] == nil or (tonumber(v) or 0) > (tonumber(dst[d]) or 0) then dst[d] = v end end
  return dst
end
local function newerSnapshot(dst, src) return (src.t or 0) > (dst.t or 0) and src or dst end
local function eitherTrue(dst, src) return dst or src end
local function unionTrue(dst, src) -- [char][key] = true sets (knownRecipes): known on either
  for k, v in pairs(src) do if v then dst[k] = true end end
  return dst
end
local function laterTime(dst, src) return math.max(tonumber(dst) or 0, tonumber(src) or 0) end
-- keyed entries (profession, cooldown id): the one with the larger `field` wins
local function byKeyNewer(field)
  return function(dst, src)
    for k, v in pairs(src) do
      local d = dst[k]
      if type(v) == "table" and (type(d) ~= "table" or (tonumber(v[field]) or 0) > (tonumber(d[field]) or 0)) then dst[k] = v end
    end
    return dst
  end
end
local newerSkill = byKeyNewer("t")
local function skillCombine(dst, src) -- profSkill[char]: the newer reading, scanned (kb) when either was
  local scanned = {}
  for _, t in ipairs({ dst, src }) do for p, e in pairs(t) do if type(e) == "table" and e.kb then scanned[p] = true end end end
  newerSkill(dst, src)
  for p in pairs(scanned) do if type(dst[p]) == "table" then dst[p].kb = true end end
  return dst
end
local function invCombine(dst, src)
  -- per location (and the free bag-slot count), keep the snapshot with the newer time
  dst.t = dst.t or {}
  local st = src.t or {}
  for _, loc in ipairs({ "bags", "bank", "mail" }) do
    if src[loc] and (dst[loc] == nil or (st[loc] or 0) > (dst.t[loc] or 0)) then
      dst[loc], dst.t[loc] = src[loc], st[loc]
    end
  end
  if src.free ~= nil and (dst.free == nil or (st.free or 0) > (dst.t.free or 0)) then
    dst.free, dst.t.free = src.free, st.free
  end
  if type(src.mailGold) == "table" then -- the inbox gold per day: the bigger reading of a day
    if type(dst.mailGold) ~= "table" then dst.mailGold = {} end
    for d, v in pairs(src.mailGold) do
      if type(v) == "number" and (dst.mailGold[d] or -1) < v then dst.mailGold[d] = v end
    end
  end
  if type(src.worth) == "table" and (type(dst.worth) ~= "table" or (src.worth.t or 0) > (dst.worth.t or 0)) then
    dst.worth = src.worth -- net worth categories: the newer breakdown
  end
  return dst
end
-- rec.kb (who knows each recipe) of every cached recipe and enchant (Services): to(key) -> the new key or nil.
-- Returns keys moved.
local function renameKb(db, to)
  local n = 0
  for _, field in ipairs({ "recipes", "enchants" }) do
    for _, rec in pairs(type(db[field]) == "table" and db[field] or {}) do
      local kb = type(rec) == "table" and rec.kb
      if type(kb) == "table" then
        local moves = {}
        for k in pairs(kb) do local m = to(k); if m and m ~= k then moves[#moves + 1] = { k, m } end end
        for _, m in ipairs(moves) do kb[m[2]] = kb[m[2]] or kb[m[1]]; kb[m[1]] = nil; n = n + 1 end
      end
    end
  end
  return n
end

-- seenMail["<char>|<content>"] = { send times } (Recorder/Mail), and its "gone|<char>|<content>" list: the keys of
-- characters that change key move with them, so a mail still in the inbox is not recorded again under the new key. Lists of two keys that become one are joined.
-- to(char) -> the new key or nil. Returns keys moved.
local function renameSeenMail(db, to)
  local sm, n = db.seenMail, 0
  if type(sm) ~= "table" then return 0 end
  local moves = {}
  for gk in pairs(sm) do
    -- "gone|<char>|<content>" holds the send times of that key's mails a scan found gone (Recorder/Mail)
    local pre = gk:sub(1, 5) == "gone|" and "gone|" or ""
    local c, rest = gk:sub(#pre + 1):match("^([^|]*)|(.*)$")
    local m = c and to(c)
    if m and m ~= c then moves[#moves + 1] = { gk, pre .. m .. "|" .. rest } end
  end
  for _, mv in ipairs(moves) do
    local src, dst = sm[mv[1]], sm[mv[2]]
    sm[mv[1]] = nil
    if type(dst) == "table" and type(src) == "table" then
      for _, t in ipairs(src) do dst[#dst + 1] = t end
      table.sort(dst, function(a, b) return (tonumber(a) or 0) < (tonumber(b) or 0) end)
    elseif dst == nil then
      sm[mv[2]] = src
    end
    n = n + 1
  end
  return n
end

-- The per-character tables and how two keys' entries become one (RepairKeys, MergeCharKeys). A third field marks the
-- tables of readings by day, where MergeCharKeys keeps the later key's reading of a day both wrote.
local function byDayLater(dst, src, srcLater)
  for d, v in pairs(src) do if dst[d] == nil or srcLater then dst[d] = v end end
  return dst
end
local CHAR_STORES = {
  { "worth", byDayMax, true }, { "gold", byDayMax, true }, { "inv", invCombine }, { "owned", newerSnapshot },
  { "canDE", eitherTrue }, { "classes", eitherTrue }, { "serviceSpells", unionTrue },
  { "lockpicking", laterTime }, -- the higher skill
  { "away", laterTime },
  { "mailExpiry", newerSnapshot }, -- the newer inbox read wins
  { "profSkill", skillCombine },
  { "levelUpPlans", byKeyNewer("t") }, -- [profession] = route: the newer one
  { "knownRecipes", unionTrue },
  { "reputation", byDayMax }, -- [faction] = standing: the higher one
  { "cooldowns", byKeyNewer("readyAt") },
}

function DB.RepairKeys(db)
  local counts = {}
  local function bump(list, what, by)
    if by == 0 then return end
    counts[list] = counts[list] or { char = 0, house = 0 }; counts[list][what] = counts[list][what] + (by or 1)
  end
  local function eachRecord(fn) eachRecordOf(db, fn) end
  local chars, houses = {}, {}
  local function know(c, h)
    if type(c) == "string" and splitChar(c) and not badChar(c) then chars[c] = true end
    if type(h) == "string" and h:find("-", 1, true) and not badHouse(h) then houses[h] = true end
  end
  eachRecord(function(_, r) know(r.char, r.house) end)
  for _, t in ipairs({ "inv", "worth", "gold" }) do for c in pairs(db[t] or {}) do know(c) end end
  eachIgnored(db, function(ig) for c in pairs(ig) do know(c) end end)
  local function uniq(set, match)
    local found
    for k in pairs(set) do
      if match(k) then
        if found then return nil end
        found = k
      end
    end
    return found
  end
  local charMap, houseMap = {}, {}
  local function mapChar(k)
    if charMap[k] == nil then
      local n = splitChar(k)
      charMap[k] = (n ~= "" and n ~= "Unknown") and uniq(chars, function(c)
        local cn = splitChar(c); return cn == n or cn:sub(1, #n + 1) == n .. " "
      end) or false
    end
    return charMap[k]
  end
  local function mapHouse(k)
    if houseMap[k] == nil then
      local suffix = k:match("^[^%-]*(%-.+)$")
      houseMap[k] = uniq(houses, function(h) return h:sub(-#suffix) == suffix end) or false
    end
    return houseMap[k]
  end
  -- "Stonehand-Alliance": the realm of the record's character when its surname is the house's realm part; a
  -- record without a character takes the realm of the one known character with that surname. A house on the
  -- realm of its own character, or on a realm a real character is on ("Bob-Stonehand"), stays.
  local function surnameHouse(h, char)
    if type(h) ~= "string" then return nil end
    local hr, f = h:match("^([^%-]+)%-(%a+)$")
    if not hr or A.Util.RulesetName(hr) or hr == "Unknown" then return nil end
    local function realmOf(c)
      local cn, cr = splitChar(c)
      if cn and cn:match(" (.+)$") == hr and not badRealm(cr) then return cr end
    end
    local r
    if char ~= nil then
      if select(2, splitChar(char)) == hr then return nil end
      r = realmOf(char)
    else
      for c in pairs(chars) do
        if select(2, splitChar(c)) == hr and not splitName(c, chars) then return nil end
      end
      local c = uniq(chars, function(c) return realmOf(c) ~= nil end)
      r = c and realmOf(c)
    end
    return r and (r .. "-" .. f) or nil
  end
  for h in pairs(houses) do if surnameHouse(h) then houses[h] = nil end end -- not a real house to map onto
  eachRecord(function(list, r)
    if badChar(r.char) then local m = mapChar(r.char); if m then r.char = m; bump(list, "char") end
    else local m = splitName(r.char, chars); if m then r.char = m; bump(list, "char") end end
    if badHouse(r.house) then local m = mapHouse(r.house); if m then r.house = m; bump(list, "house") end
    else local m = surnameHouse(r.house, r.char); if m then r.house = m; bump(list, "house") end end
  end)
  -- per-character tables
  local function merge(name, combine)
    local t = db[name]
    if type(t) ~= "table" then return end
    local bad = {}
    for k in pairs(t) do if badChar(k) or splitName(k, chars) then bad[#bad + 1] = k end end
    for _, k in ipairs(bad) do
      local m = badChar(k) and mapChar(k) or splitName(k, chars)
      if m then
        local src, dst = t[k], t[m]
        t[k] = nil
        t[m] = dst == nil and src or combine(dst, src)
        bump(name, "char")
      end
    end
  end
  for _, s in ipairs(CHAR_STORES) do merge(s[1], s[2]) end
  -- who knows each recipe (Crafting.Knower)
  bump("recipes", "char", renameKb(db, function(k) return badChar(k) and mapChar(k) or splitName(k, chars) end))
  bump("seenMail", "char", renameSeenMail(db, function(k) return badChar(k) and mapChar(k) or splitName(k, chars) end))
  -- the saved session key (Util.Refresh reads it back at login)
  local last = type(db.lastChar) == "string" and splitName(db.lastChar, chars)
  if last then db.lastChar, db.lastRealm = last, select(2, splitChar(last)); bump("lastChar", "char") end
  eachIgnored(db, function(ig)
    local bad = {}
    for k in pairs(ig) do if badChar(k) or splitName(k, chars) then bad[#bad + 1] = k end end
    for _, k in ipairs(bad) do
      local m = badChar(k) and mapChar(k) or splitName(k, chars)
      if m then ig[m] = ig[m] or ig[k]; ig[k] = nil; bump("ignoredChars", "char") end
    end
  end)
  return counts
end

local CHANGEOVER_DAYS = 2
local function copyTable(v)
  if type(v) ~= "table" then return v end
  local t = {}
  for k, x in pairs(v) do t[k] = copyTable(x) end
  return t
end
-- One character under two keys: "First-PvP", from the client's answer of the first name alone (the surname unknown at the
-- time), and "First Surname-PvP" once it knew the full name. Net worth would count the character twice, and Mail and
-- the other pages list it twice. (The surname answered as the realm, "First-Surname", is DB.RepairKeys'.) A bare key
-- joins the full key of its realm only when the evidence says they are one character, all of:
--   - exactly one full key "First <surname>-<realm>" passes the rest (two do: no guess);
--   - both keys have a class (db.classes, recorded at login) and it is the same;
--   - both have a gold or net worth snapshot, and one key's newest day is not after the other's oldest (a day both
--     wrote is the day the client changed its answer) and the gap between them is at most CHANGEOVER_DAYS: a
--     changeover, not weeks apart. Two characters played in turn interleave, and a deleted "Anna" and a later
--     "Anna Smith" of the same class are weeks apart, so both stay apart.
-- Everything per character (the stores, records and postings, recipe knowers, ignored characters, the saved session key)
-- moves to the full key. Where both keys wrote the same day, the later key's reading stays. Idempotent; returns
-- the number of keys and fields moved. A move that touched records clears the relink mark (the postings and records
-- that shared a key now do).
local function dayRange(db, c)
  local lo, hi
  for _, store in ipairs({ "gold", "worth" }) do
    local days = type(db[store]) == "table" and db[store][c]
    if type(days) == "table" then
      for d in pairs(days) do
        if type(d) == "number" then lo, hi = math.min(lo or d, d), math.max(hi or d, d) end
      end
    end
  end
  return lo, hi
end

local applyKeyMap
function DB.MergeCharKeys(db, copy)
  local classes = type(db.classes) == "table" and db.classes or {}
  local bare, fulls = {}, {}
  for _, t in ipairs({ "gold", "worth", "inv", "classes" }) do
    for c in pairs(type(db[t]) == "table" and db[t] or {}) do
      local n, r = splitChar(c)
      if n and n ~= "" and not badRealm(r) then
        local first = n:match("^([^ ]+) .")
        if first then
          local k = first .. "-" .. r
          fulls[k] = fulls[k] or {}
          if not fulls[k][c] then fulls[k][c] = true; fulls[k][#fulls[k] + 1] = c end
        else
          bare[c] = true
        end
      end
    end
  end
  local map, bareLater = {}, {}
  for b in pairs(bare) do
    local passing, later = {}, nil
    local bc, blo, bhi = classes[b], dayRange(db, b)
    for _, f in ipairs(fulls[b] or {}) do
      local flo, fhi = dayRange(db, f)
      if type(bc) == "string" and bc ~= "" and bc == classes[f] and blo and flo then
        if bhi <= flo and flo - bhi <= CHANGEOVER_DAYS then passing[#passing + 1], later = f, false
        elseif fhi <= blo and blo - fhi <= CHANGEOVER_DAYS then passing[#passing + 1], later = f, true end
      end
    end
    if #passing == 1 then map[b], bareLater[b] = passing[1], later end
  end
  return applyKeyMap(db, map, bareLater, copy)
end

-- Moves every per-character thing of the keys in map (from -> to) to the other key: the stores, records and postings,
-- recipe knowers, ignored characters, seenMail and the saved session key. laterOf[from] says the moved key's readings
-- are the later ones. Returns the number of keys and fields moved.
applyKeyMap = function(db, map, laterOf, copy)
  local n = 0
  if next(map) == nil then return 0 end
  -- a merge cannot be undone from the usual backups (they hold no per-character stores): the records and settings get
  -- the migration copy, and the stores' entries of both keys stay in the save as they were (the last 3 merges)
  if copy then DB.MigrationCopy() end
  local saved = { t = time(), map = {}, stores = {} }
  for from, to in pairs(map) do saved.map[from] = to end
  for _, s in ipairs(CHAR_STORES) do
    local t = db[s[1]]
    if type(t) == "table" then
      for from, to in pairs(map) do
        for _, k in ipairs({ from, to }) do
          if t[k] ~= nil then
            saved.stores[s[1]] = saved.stores[s[1]] or {}
            saved.stores[s[1]][k] = copyTable(t[k])
          end
        end
      end
    end
  end
  db.charKeyBackups = db.charKeyBackups or {}
  table.insert(db.charKeyBackups, saved)
  while #db.charKeyBackups > 3 do table.remove(db.charKeyBackups, 1) end
  local function moveStore(name, combine, dayStore)
    local t = db[name]
    if type(t) ~= "table" then return end
    for from, to in pairs(map) do
      local src = t[from]
      if src ~= nil then
        local dst = t[to]
        t[from] = nil
        if dst == nil then t[to] = src
        elseif dayStore then t[to] = byDayLater(dst, src, laterOf[from])
        else t[to] = combine(dst, src) end
        n = n + 1
      end
    end
  end
  for _, s in ipairs(CHAR_STORES) do moveStore(s[1], s[2], s[3]) end
  local records = 0
  eachRecordOf(db, function(_, r)
    local to = type(r.char) == "string" and map[r.char]
    if to then r.char = to; records = records + 1 end
  end)
  n = n + records + renameKb(db, function(k) return map[k] end)
  local to = type(db.lastChar) == "string" and map[db.lastChar]
  if to then db.lastChar, db.lastRealm = to, select(2, splitChar(to)); n = n + 1 end
  eachIgnored(db, function(ig)
    for from, dst in pairs(map) do
      if ig[from] ~= nil then ig[dst] = ig[dst] or ig[from]; ig[from] = nil; n = n + 1 end
    end
  end)
  n = n + renameSeenMail(db, function(k) return map[k] end)
  if records > 0 and type(db.applied) == "table" then db.applied.relink, db.applied.saleLinks = nil, nil end
  if A.Data and A.Data.Invalidate then A.Data.Invalidate() end
  if A.Wallet then A.Wallet.version = A.Wallet.version + 1 end
  return n
end

-- The surname answered as the realm, "First-Surname" (FAL-593): Forever has no realm names, so that realm part is the
-- surname of "First Surname-<ruleset>", and the live key is built that way now (Util.Refresh). A save from before has
-- the old key; it becomes the full key. All of:
--   - the key is a character this addon played: it has a store entry (gold, worth, holdings, class, ...). Keys that only
--     records carry (an import of another game's realm names) stay as they are;
--   - the name part has no space, the realm part is no ruleset, "" or "Unknown";
--   - the ruleset is the one every house of its own records names ("Hardcore-Alliance"); no record names one: the saved
--     last ruleset; records naming two, or nothing known: no guess, the key stays.
-- Where the full key exists already, both are one character only on the evidence MergeCharKeys asks (same class, days
-- that do not overlap, at most CHANGEOVER_DAYS apart); otherwise both stay. Idempotent; returns what it moved.
function DB.RenameSurnameKeys(db, copy)
  local played = {}
  for _, s in ipairs(CHAR_STORES) do
    for c in pairs(type(db[s[1]]) == "table" and db[s[1]] or {}) do played[c] = true end
  end
  local cand = {}
  for c in pairs(played) do
    local n, r = splitChar(c)
    if n and n ~= "" and not n:find(" ", 1, true) and not badRealm(r) and not A.Util.RulesetName(r) then cand[c] = true end
  end
  if next(cand) == nil then return 0 end
  local seen, conflict = {}, {}
  eachRecordOf(db, function(_, r)
    if type(r.char) == "string" and cand[r.char] and type(r.house) == "string" then
      local rs = A.Util.RulesetName(r.house:match("^(.*)%-%a+$") or "") -- greedy: "RP-PvP-Alliance" is RP-PvP
      if rs then
        if seen[r.char] and seen[r.char] ~= rs then conflict[r.char] = true end
        seen[r.char] = seen[r.char] or rs
      end
    end
  end)
  local saved = A.Util.RulesetName(db.lastRuleset)
  local classes = type(db.classes) == "table" and db.classes or {}
  local map, later = {}, {}
  for c in pairs(cand) do
    local n, r = splitChar(c)
    local rs = not conflict[c] and (seen[c] or saved)
    if rs then
      local to = n .. " " .. r .. "-" .. rs
      local ok = not played[to]
      if not ok then
        local lo, hi = dayRange(db, c)
        local tlo, thi = dayRange(db, to)
        local cls = classes[c]
        if type(cls) == "string" and cls ~= "" and cls == classes[to] and lo and tlo then
          if hi <= tlo and tlo - hi <= CHANGEOVER_DAYS then ok = true
          elseif thi <= lo and lo - thi <= CHANGEOVER_DAYS then ok, later[c] = true, true end
        end
      end
      if ok then map[c] = to end
    end
  end
  local n = applyKeyMap(db, map, later, copy)
  -- the houses of its records read "Surname-Alliance" until now, and the earlier steps skipped them (the character was
  -- no full key yet): the key and ruleset repairs see them as "<ruleset>-<faction>" now
  if n > 0 then DB.RepairKeys(db); DB.MigrateRuleset(db) end
  return n
end

-- Ruleset names in keys. Character keys ("Name-Realm") and houses ("Realm-Faction") whose realm part is a
-- ruleset synonym (PvE, Normal, RP-PvP, ...) get the canonical name (Util.RulesetName): "PvE-Alliance"
-- becomes "Normal-Alliance". A blank or "Unknown" realm becomes the cached ruleset (db.lastRuleset) only when
-- that is unambiguous: every known ruleset in the data is the cached one. Other realms stay. Idempotent.
-- Returns the number of keys and fields rewritten.
local FACTIONS = { Alliance = true, Horde = true, Neutral = true }

function DB.MigrateRuleset(db)
  local U = A.Util
  local n = 0
  local cached = U.RulesetName(db.lastRuleset)
  -- houses and characters already on a real realm: the rulesets in play
  local seen = {}
  local function realmOfHouse(h)
    if type(h) ~= "string" then return end
    local r, f = h:match("^(.*)%-(%a+)$")
    if r and FACTIONS[f] then return r, f end
  end
  local function look(c, h)
    local _, r = splitChar(c)
    if r and not badRealm(r) then seen[U.RulesetName(r) or r] = true end
    local hr = realmOfHouse(h)
    if hr and not badRealm(hr) then seen[U.RulesetName(hr) or hr] = true end
  end
  eachRecordOf(db, function(_, r) look(r.char, r.house) end)
  for _, t in ipairs({ "inv", "worth", "gold" }) do for c in pairs(db[t] or {}) do look(c) end end
  local fill = cached
  for k in pairs(seen) do if k ~= cached then fill = nil end end
  local function canonRealm(r)
    if badRealm(r) then return fill end
    local c = U.RulesetName(r)
    return c ~= r and c or nil
  end
  local function newChar(c)
    local name, r = splitChar(c)
    if not name or name == "" or name == "Unknown" then return end
    local to = canonRealm(r)
    return to and (name .. "-" .. to) or nil
  end
  local function newHouse(h)
    local r, f = realmOfHouse(h)
    local to = r and canonRealm(r)
    return to and (to .. "-" .. f) or nil
  end
  eachRecordOf(db, function(_, r)
    local c = type(r.char) == "string" and newChar(r.char)
    if c then r.char = c; n = n + 1 end
    local h = type(r.house) == "string" and newHouse(r.house)
    if h then r.house = h; n = n + 1 end
  end)
  local function rename(name, combine)
    local t = db[name]
    if type(t) ~= "table" then return end
    local moves = {}
    for k in pairs(t) do local to = newChar(k); if to then moves[#moves + 1] = { k, to } end end
    for _, m in ipairs(moves) do
      local src, dst = t[m[1]], t[m[2]]
      t[m[1]] = nil
      t[m[2]] = dst == nil and src or combine(dst, src)
      n = n + 1
    end
  end
  rename("worth", byDayMax); rename("gold", byDayMax); rename("inv", invCombine); rename("owned", newerSnapshot)
  rename("canDE", eitherTrue); rename("classes", eitherTrue); rename("mailExpiry", newerSnapshot); rename("away", laterTime)
  rename("serviceSpells", unionTrue); rename("lockpicking", laterTime)
  rename("profSkill", skillCombine); rename("cooldowns", byKeyNewer("readyAt")); rename("knownRecipes", unionTrue)
  rename("levelUpPlans", byKeyNewer("t"))
  rename("reputation", byDayMax)
  n = n + renameKb(db, function(k) return type(k) == "string" and newChar(k) or nil end)
  eachIgnored(db, function(ig)
    local moves = {}
    for k in pairs(ig) do local to = newChar(k); if to then moves[#moves + 1] = { k, to } end end
    for _, m in ipairs(moves) do ig[m[2]] = ig[m[2]] or ig[m[1]]; ig[m[1]] = nil; n = n + 1 end
  end)
  if type(db.lastChar) == "string" then
    local c = newChar(db.lastChar)
    if c then db.lastChar = c; n = n + 1 end
  end
  local lr = U.RulesetName(db.lastRealm)
  if lr and lr ~= db.lastRealm then db.lastRealm = lr; n = n + 1 end
  return n
end

-- Tag records with the auction house they went through (ah = "faction" | "blackwater"). Sales take it from
-- cut/gross; postings from a sale linked to them; failures from their posting. Only fills a missing ah, so
-- it is idempotent; records without evidence stay nil (unknown).
function DB.MigrateAH(db)
  local sales, postings, failures = {}, {}, {}
  local function add(list, t) for _, r in ipairs(t or {}) do list[#list + 1] = r end end
  local function addMap(list, t) for _, r in pairs(t or {}) do list[#list + 1] = r end end
  add(sales, db.sales); add(failures, db.failures); addMap(postings, db.postings)
  for _, m in pairs(db.archive or {}) do
    add(sales, m.sales); add(failures, m.failures); addMap(postings, m.postings)
  end
  local byId = {}
  for _, p in ipairs(postings) do if p.id then byId[p.id] = p end end
  for _, s in ipairs(sales) do
    if s.ah == nil then s.ah = A.Util.AHFromCut(s.gross, s.cut) end
    local p = s.postingId and byId[s.postingId]
    if p and p.ah == nil and s.ah then p.ah = s.ah end
  end
  for _, f in ipairs(failures) do
    local p = f.postingId and byId[f.postingId]
    if f.ah == nil and p then f.ah = p.ah end
  end
end

-- One-sample candles (n = 1) have o = h = l = c; only c and n are stored (Recorder/Prices keeps new
-- ones that way and restores the fields when a second sample arrives). Returns candles compacted.
-- Idempotent; db.candlesCompact marks the pass done so later loads skip the scan.
function DB.CompactCandles(candles)
  local n = 0
  for _, byDay in pairs(candles or {}) do
    for _, c in pairs(byDay) do
      if c.n == 1 and c.o == c.c and c.h == c.c and c.l == c.c then c.o, c.h, c.l = nil, nil, nil; n = n + 1 end
    end
  end
  return n
end

-- A save that already uses goldmaking starts in Goblinomics mode (plan-modes.md, decisions). Read before the
-- settings are migrated, from the old key names.
local function usesGoldmaking(db)
  local s = type(db.settings) == "table" and db.settings or {}
  if type(db.sniper) == "table" and #db.sniper > 0 then return true end
  if type(db.craftStock) == "table" and next(db.craftStock) ~= nil then return true end
  return s.defaultTab == "sniper" or s.defaultTab == "goldmaking" or s.sniperMode ~= nil or s.goldTab ~= nil
end

-- seenMail entries are lists of send times keyed "<char>|<mail content>". A number value is a key of the old
-- account-wide format ("<content>|<send hour>:<occurrence>" = time first seen): it moves to seenMailOld, which
-- Recorder/Mail still honours until it ages out (31 days). Idempotent.
local function migrateSeenMail(db)
  for k, v in pairs(db.seenMail) do
    if type(v) ~= "table" then
      if type(v) == "number" then
        db.seenMailOld = type(db.seenMailOld) == "table" and db.seenMailOld or {}
        db.seenMailOld[k] = v
      end
      db.seenMail[k] = nil
    end
  end
end

-- What the code held before v5, written into the save once by DB.MigrateTargets: the built-in raid prep list
-- Ledger/Phases.lua had, with its default counts, and the raid unlock phase marker.
local LEGACY_RAID = { id = "raid", name = "Raid", day = "2026-12-09", items = {
  [13457] = 20, [6049] = 10, [13510] = 2, [13511] = 2, [13512] = 2, [13452] = 10, [13454] = 10, [9264] = 10,
  [13442] = 10, [13446] = 20, [13444] = 20, [13468] = 2, [7068] = 10, [13463] = 20, [4402] = 10 } }
local LEGACY_MARKER = { day = "2026-12-09", label = "Raids open (Onyxia, Hyjal, Barrow Deeps)", short = "Raids open" }

-- v5 (AHL-177): d is a db or an export string's data. d.craftStock becomes d.targets.items (an item that already
-- has a row keeps it). Raid prep becomes the set "Raid" dated 9 Dec 2026, only for a save that used it (raid
-- counts set in some profile, or the "Raid prep" watch group): the built-in counts when builtin, the active
-- profile's counts over them and the larger count of any other profile (0 was "no target"). Its rows only fill
-- items with no row (a craft row keeps its keep) and are stamped now when builtin, else 0, so a merged old export
-- never beats a row you have. settings.sniperStockCap of the active profile becomes the targets' cap. builtin
-- also turns the built-in phase marker into a marker of the active settings and of every profile. A save whose
-- targets are marked migrated (a v5 build ran on it, then an older one wrote version 4 back) only takes the craft
-- rows. The old keys are dropped from every profile, so it runs once.
local RAID_WATCH_GROUP = "Raid prep"
function DB.MigrateTargets(d, builtin)
  local s = type(d.settings) == "table" and d.settings or {}
  local profiles = {}
  for _, p in pairs(type(d.profiles) == "table" and d.profiles or {}) do
    if type(p) == "table" and p ~= s then profiles[#profiles + 1] = p end
  end
  local tg = type(d.targets) == "table" and d.targets or {}
  d.targets = tg
  tg.items = type(tg.items) == "table" and tg.items or {}
  tg.sets = type(tg.sets) == "table" and tg.sets or {}
  local moved = tg.migrated == true
  for id, e in pairs(type(d.craftStock) == "table" and d.craftStock or {}) do
    if type(e) == "table" and tg.items[id] == nil then tg.items[id] = e end
  end
  d.craftStock = nil
  local function counts(st)
    local out = {}
    for id, n in pairs(type(st.raidTargets) == "table" and st.raidTargets or {}) do
      if type(id) == "number" and type(n) == "number" then out[id] = math.floor(n) end
    end
    return out
  end
  local function usedRaidPrep(st)
    if type(st.raidTargets) == "table" then return true end
    for _, g in ipairs(type(st.watchGroups) == "table" and st.watchGroups or {}) do
      if type(g) == "table" and g.name == RAID_WATCH_GROUP then return true end
    end
    return false
  end
  local used = usedRaidPrep(s)
  for _, p in ipairs(profiles) do used = used or usedRaidPrep(p) end
  if not moved then
    local cap = s.sniperStockCap
    if type(cap) == "number" and cap >= 0 then tg.cap = math.floor(cap) end
  end
  if used and not moved then
    local keep = {}
    if builtin then for id, n in pairs(LEGACY_RAID.items) do keep[id] = n end end
    for id, n in pairs(counts(s)) do keep[id] = n end
    for _, p in ipairs(profiles) do
      for id, n in pairs(counts(p)) do keep[id] = math.max(keep[id] or 0, n) end
    end
    local stamp = builtin and time() or 0
    for id, n in pairs(keep) do
      if n >= 1 and tg.items[id] == nil then
        tg.items[id] = { keep = n, set = LEGACY_RAID.id, t = stamp }
        tg.sets[LEGACY_RAID.id] = tg.sets[LEGACY_RAID.id] or { name = LEGACY_RAID.name, day = LEGACY_RAID.day }
      end
    end
  end
  s.raidTargets, s.sniperStockCap = nil, nil
  for _, p in ipairs(profiles) do p.raidTargets, p.sniperStockCap = nil, nil end
  if not builtin or moved then return end
  local function addMarker(st)
    for _, m in ipairs(type(st.phaseMarkers) == "table" and st.phaseMarkers or {}) do
      if type(m) == "table" and m.label == LEGACY_MARKER.label then return end
    end
    A.Phases.Add(st, LEGACY_MARKER.day, LEGACY_MARKER.label, LEGACY_MARKER.short)
  end
  if type(d.settings) == "table" then addMarker(d.settings) end
  for _, p in ipairs(profiles) do addMarker(p) end
end

-- repairs got their own Other kind (were vendor lines with source "Repair"), live and archived
local function repairKind(db)
  local lists = { db.other }
  for _, m in pairs(type(db.archive) == "table" and db.archive or {}) do
    if type(m) == "table" then lists[#lists + 1] = m.other end
  end
  for _, list in pairs(lists) do
    for _, r in ipairs(type(list) == "table" and list or {}) do
      if r.kind == "vendor" and r.source == "Repair" then r.kind = "repair" end
    end
  end
end

-- A postage line that held the gold sent with it (the recorder, and Journalator imports, took a price that can count the
-- gold in as the postage): the postage alone, live and archived together (Other.RepairSendPostage). Idempotent.
local function sendPostage(db)
  local lists = { type(db.other) == "table" and db.other or nil }
  for _, m in pairs(type(db.archive) == "table" and db.archive or {}) do
    if type(m) == "table" and type(m.other) == "table" then lists[#lists + 1] = m.other end
  end
  A.Other.RepairSendPostage(lists)
end

-- A cancel fee that is a purchase's price (FAL-305): the recorder took the money drop of an AH purchase made within
-- seconds of a cancel as the fee. A failure whose fee equals the price of one purchase within FEE_BUY_WINDOW seconds,
-- or the sum of a run of one character's purchases of one item in that window, in time order (a commodity buy over
-- several price tiers records one purchase per tier; mail is read in any order), loses the fee, and so does its
-- posting's cancelFee. Idempotent: a cleared fee is not looked at again.
local FEE_BUY_WINDOW = 60
local function boughtFee(f, purchases)
  local groups = {}
  for _, b in ipairs(type(purchases) == "table" and purchases or {}) do
    if type(b) == "table" and type(b.price) == "number" and math.abs((b.t or 0) - (f.t or 0)) <= FEE_BUY_WINDOW then
      if b.price == f.fee then return true end
      if b.itemID then
        local k = tostring(b.char) .. "/" .. b.itemID
        local g = groups[k] or {}
        groups[k] = g
        g[#g + 1] = b
      end
    end
  end
  for _, g in pairs(groups) do
    table.sort(g, function(x, y) return (x.t or 0) < (y.t or 0) end)
    for first = 1, #g do
      local sum = 0
      for last = first, #g do
        sum = sum + g[last].price
        if sum == f.fee then return true end
        if sum > f.fee then break end
      end
    end
  end
  return false
end

local function clearBuyFees(db)
  local function fix(failures, purchases, postings)
    for _, f in ipairs(type(failures) == "table" and failures or {}) do
      if type(f) == "table" and f.kind == "cancelled" and type(f.fee) == "number" and f.fee > 0
         and boughtFee(f, purchases) then
        f.fee = nil
        local p = f.postingId and type(postings) == "table" and postings[f.postingId]
        if type(p) == "table" then p.cancelFee = nil end
      end
    end
  end
  fix(db.failures, db.purchases, db.postings)
  for _, m in pairs(type(db.archive) == "table" and db.archive or {}) do
    if type(m) == "table" then fix(m.failures, m.purchases, m.postings) end
  end
end

-- "Unexplained (restricted)" lines in ± pairs (FAL-288): a 0 balance read at a loading screen booked the whole balance
-- out at one restriction's end, and the next end booked it back plus whatever changed in between. A pair is a
-- character's next such line, within 10 minutes, that gives back at least what the one before took and at most a
-- tenth more: both go, and what is left over stays as one line. Returns the plan (index -> false to drop, or the
-- amount left), or nil when there is nothing to do.
local RESTRICTED = "Unexplained (restricted)"
local function restrictedPlan(list)
  local last, plan = {}, nil
  for i, r in ipairs(type(list) == "table" and list or {}) do
    if type(r) == "table" and r.kind == "other" and r.source == RESTRICTED and type(r.amount) == "number" then
      local c = r.char or ""
      local j = last[c]
      local p = j and list[j]
      local left = p and p.amount < 0 and r.amount + p.amount -- what the second line gives back beyond the first
      if left and left >= 0 and left * 10 <= -p.amount and (r.t or 0) - (p.t or 0) <= 600 then
        plan = plan or {}
        plan[j], plan[i] = false, left ~= 0 and left or false
        last[c] = nil
      else
        last[c] = i
      end
    end
  end
  return plan
end

local function applyPlan(list, plan)
  local count, n = #list, 0
  for i = 1, count do
    local left = plan[i]
    if left == nil or left then
      if left then list[i].amount = left end
      n = n + 1; list[n] = list[i]
    end
  end
  for i = count, n + 1, -1 do list[i] = nil end
  return count - n
end

-- Applies the fix to one list; returns how many lines went.
function DB.DropRestrictedPairs(list)
  local plan = restrictedPlan(list)
  return plan and applyPlan(list, plan) or 0
end

-- One "before migration" safety copy per migrate run, for any step that deletes records (Match.Relink,
-- restrictedPairs): the first to ask takes it, before it drops anything, so it holds what every later step of the
-- run drops too; a second copy would replace it with a state that already lacks the first step's records.
local migrationCopied = false
function DB.MigrationCopy()
  if migrationCopied then return end
  migrationCopied = true
  DB.Safety("before migration")
end

-- Once per save (db.restrictedFixed, not a STEPS mark: DB.Remigrate after an import or merge would run it again over
-- lines the fixed recorder wrote). It deletes records, so at login a safety copy comes first when there is something
-- to drop; a restore or replace-import (DB.ApplyData) took its own copy of the data before it, which this must keep.
local function restrictedPairs(db, copy)
  local lists = { db.other }
  for _, m in pairs(type(db.archive) == "table" and db.archive or {}) do
    if type(m) == "table" and type(m.other) == "table" then lists[#lists + 1] = m.other end
  end
  local plans, any = {}, false
  for i, list in ipairs(lists) do
    plans[i] = restrictedPlan(list)
    any = any or plans[i] ~= nil
  end
  if any then
    if copy then DB.MigrationCopy() end
    for i, list in ipairs(lists) do
      if plans[i] then applyPlan(list, plans[i]) end
    end
  end
  db.restrictedFixed = true
end

-- Persist a mark for each completed migration. Imports can bring older records back into the save;
-- merge clears the marks, and restore and replace-import start with fresh defaults.
local STEPS = {
  { "repairKeys", function(db) DB.RepairKeys(db) end },
  { "ruleset", function(db) DB.MigrateRuleset(db) end },
  -- "First-Surname" (the surname the client answered as the realm) becomes "First Surname-<ruleset>" (FAL-593); before the
  -- key merge, which then sees the full key
  { "surnameRealmKeys", function(db, copy) DB.RenameSurnameKeys(db, copy) end },
  -- one character under a first-name key and a full-name key (DB.MergeCharKeys); a new good key clears the mark
  -- (Util.persist), and then the merge runs at once as well. After ruleset (the realms are canonical) and before relink,
  -- so the records it moves are linked in this pass
  { "charKeyMerge", function(db, copy) DB.MergeCharKeys(db, copy) end },
  { "ah", function(db) DB.MigrateAH(db) end },
  { "seenMail", function(db) migrateSeenMail(db) end },
  { "repairKind", function(db) repairKind(db) end },
  { "sendPostage2", function(db) sendPostage(db) end }, -- was sendPostage: reruns to fix sends under 3.6g too
  { "cancelFeeBuyRuns", function(db) clearBuyFees(db) end }, -- was cancelFeeBuy: the runs from any start rerun it
  -- before relink: Journalator outcomes pair their own imported posts first, so the native relink only takes the
  -- imported posts left open. After "ah": it redoes the tags of what it pairs.
  { "journalatorPairs", function(db) A.JImport.Relink(db) end },
  -- after repairKeys: a repaired key is what a record and its posting share (copy: the login load). A cancel it links
  -- copies its posting's cancelFee, which may be a purchase's price (FAL-305): the buy-fee check runs on it again.
  -- Nothing may assume this is the last step: another step can come before or after it.
  { "relink", function(db, copy) A.Match.Relink(db, copy); clearBuyFees(db) end },
  -- FAL-306: linked sales recorded at their mail time move back to their auction's end, once (Relink clamps the
  -- sales it links itself, so a relink run after this mark needs no rerun of it)
  { "saleClamp", function(db) A.Match.ClampSales(db) end },
  -- FAL-540: the version of the item each trade record trades (Ledger/Versions), filled by a pass a little later: the
  -- names it reads are not loaded yet at login. After relink: a record it links takes its posting's link. A manual cost
  -- set on suffix gear before its versions were apart goes to each version the pass finds (versionsCosts).
  { "versions", function(db) db.versionsPending, db.versionsCosts = true, true; A.Versions.Schedule() end },
  -- Restricted gold: the loot twins of a reconcile line, then a whole-balance phantom line (Other.RepairRestricted). Once
  -- per save (db.restrictedGoldFixed): a run after an import, merge or restore would shrink the lines the fixed recorder
  -- writes on purpose (a reconcile line with loot chat lines booked just after it). Must run after the character key
  -- merge (#540's charKeyMerge) once that step exists: the phantom check reads db.gold per key. The pair repair comes
  -- first, as at the login, so a pair is gone before a phantom is measured. Takes the safety copy before an edit.
  { "restrictedGold", function(db, copy)
    if db.restrictedGoldFixed then return end
    if not db.restrictedFixed then restrictedPairs(db, copy) end
    A.Other.RepairRestricted(db, copy and DB.MigrationCopy or nil)
    db.restrictedGoldFixed = true
  end },
  -- Sales on a posting that is not theirs (a posting with more sale units than it holds, a sale at another price than
  -- its posting's with a posting at its price free) move to the posting they came from, live and archived; the gold of
  -- a sale is never touched (Match.RelinkSales; nor its inMail and takenT marks). Last: it needs the character key
  -- merge and the relink before it, and dates a sale by its new posting itself. It unlinks and reopens, so it takes the
  -- safety copy first. Util clears its mark with the relink's: a run again after an import or a merge finds nothing to
  -- do on what it repaired (a sale it left without a posting says so, noPosting, and Relink skips it).
  { "saleLinks", function(db, copy) A.Match.RelinkSales(db, copy) end },
}

function DB.Remigrate(db)
  db = db or AHLEDGER_DB
  if type(db) == "table" then db.applied = nil end
end

-- init: the login load (DB.Init), not DB.ApplyData
local function migrate(db, from, init)
  from = from or db.version or VERSION
  migrationCopied = false
  if from < 2 then -- v2: Ledger and Goblinomics modes, goldTab, watch groups (the last two in MigrateSettings)
    if db.settings.goblinomics == nil then db.settings.goblinomics = usesGoldmaking(db) end
  end
  if from < 4 then db.settings.setupDone = true end -- v4: saves from before the setup page never see it
  if from < 5 then DB.MigrateTargets(db, true) end -- v5: once, by version (a step would run again after a merge)
  db.targets.migrated = true -- a v5 build ran: an older build's version 4 write-back is not migrated again
  -- settings are small and their rules grow without a version bump, so they migrate on every login
  DB.MigrateSettings(db.settings)
  for _, s in pairs(type(db.profiles) == "table" and db.profiles or {}) do
    if type(s) == "table" then DB.MigrateSettings(s) end
  end
  if type(db.seenMail) ~= "table" then db.seenMail = {} end
  if type(db.away) ~= "table" then db.away = {} end
  if type(db.destroys) ~= "table" then db.destroys = {} end -- measured destroy yields
  if type(db.profSkill) ~= "table" then db.profSkill = {} end -- last seen profession skills (level up planner)
  if type(db.levelUpPlans) ~= "table" then db.levelUpPlans = {} end -- the routes the level up planner keeps
  if type(db.knownRecipes) ~= "table" then db.knownRecipes = {} end -- recipes each character learned (recipe sources)
  if type(db.serviceSpells) ~= "table" then db.serviceSpells = {} end -- service spells each character knows (Services)
  if type(db.lockpicking) ~= "table" then db.lockpicking = {} end -- each rogue's Lockpicking skill (Services)
  if type(db.recipeSeen) ~= "table" then db.recipeSeen = {} end -- recipes seen at vendors (recipe sources)
  if type(db.reputation) ~= "table" then db.reputation = {} end -- standings with the factions recipes need (recipe sources)
  if type(db.placePoints) ~= "table" then db.placePoints = {} end -- map points of the Farming places (Ledger/PlacePoints)
  if type(db.scanDiff) ~= "table" then db.scanDiff = {} end -- scan rings for the sell speed (Recorder/ScanDiff)
  if type(db.scanRows) ~= "table" then db.scanRows = {} end -- recent scan sizes (Recorder/ScanDiff)
  if type(db.bagSlots) ~= "table" then db.bagSlots = {} end -- bag sizes (tooltip price per slot)
  if type(db.ignoredItems) ~= "table" then db.ignoredItems = {} end -- items left out of every list (Ledger/IgnoredItems)
  if type(db.shopping) ~= "table" then db.shopping = {} end -- the Ledger Shopping list (Ledger/Shopping)
  if type(db.trade) ~= "table" then db.trade = {} end -- learned crate Favor, crate bundles, writ quantities (Ledger/Favor)
  if type(db.applied) ~= "table" or from < VERSION then db.applied = {} end -- an older build's save re-runs every step
  for _, step in ipairs(STEPS) do
    if not db.applied[step[1]] then step[2](db, init); db.applied[step[1]] = true end
  end
  if not db.restrictedFixed then restrictedPairs(db, init) end
  if not db.candlesCompact then
    DB.CompactCandles(db.candles)
    DB.CompactCandles(db.candlesBW)
    db.candlesCompact = true
  end
  migrationCopied = false -- the run is over: a copy asked for outside migrate() is its own
  db.version = VERSION
end


-- ## Saved-data safety
-- AHLEDGER_META = { t, counts } describes the last good state, so a blank load (the client wrote the
-- file but loaded nothing) is told apart from a new install. AHLEDGER_BAK = { prev, safety }, each
-- { t, reason, counts, data }: at most two copies, each replaced by the next of its kind.
-- prev is the state loaded at login. An unchanged login keeps the existing copy.
-- safety is taken before Reset, EraseRecords, an import, a restore or a schema migration;
-- the migration copy stays 7 days (keepUntil, or its t for a copy from before keepUntil), then a login drops it.
-- Backups hold the record lists and settings, not price candles, inventory, gold or recipe caches. Each adds about
-- the size of the records.
-- craftStock is the pre-v5 name of targets: the login and "before migration" copies of a v4 save are taken before
-- DB.MigrateTargets runs, and a restore migrates them again.
local MIGRATION_KEEP = 7 * 86400 -- how long the before-migration copy stays (seconds)
local BACKUP_KEYS = { "nextId", "postings", "sales", "purchases", "failures", "other", "archive", "costOverrides",
  "settings", "profile", "profiles", "soldNotices", "seenMail", "seenMailOld", "importedKeys", "imports", "tags", "sniper", "targets", "kept", "ignoredItems", "shopping", "craftStock",
  "loot", "sessions", "crafts", "destroys", "ahVisits", "restrictedFixed", "restrictedGoldFixed", "twinsFixed", "version" }
local COUNT_LISTS = { "sales", "purchases", "failures", "other" }

local function deepCopy(v)
  if type(v) ~= "table" then return v end
  local t = {}
  for k, x in pairs(v) do
    if type(x) == "table" then t[k] = deepCopy(x) else t[k] = x end -- a call per record field is most of the cost
  end
  return t
end

-- A day of record-all candles measured 2.39 MB for 58,525 Auctionator keys. Scale that
-- measurement to the local price list, or show the measured example if it isn't loaded.
function DB.RecordAllWarning()
  local keys = 0
  for key in A.History.Keys() do if key:sub(1, 2) ~= "n:" then keys = keys + 1 end end
  if keys == 0 then keys = 58525 end
  local daily = keys * (2.39 / 58525)
  local days = A.Prices.DEFAULT_DAYS
  return L["Recording every item can add about %.2f MB per day for %d Auctionator items: about %.0f MB at the default %d days, before weekly history. Larger saves slow login."]:format(
    daily, keys, daily * days, days)
end

local function tcount(t) local n = 0; for _ in pairs(t) do n = n + 1 end; return n end

-- Record counts of a db (live and archived). counts.total is what the blank check compares.
function DB.Counts(db)
  local c = { total = 0 }
  if type(db) ~= "table" then return c end
  for _, name in ipairs(COUNT_LISTS) do
    c[name] = type(db[name]) == "table" and #db[name] or 0
  end
  c.postings = type(db.postings) == "table" and tcount(db.postings) or 0
  c.archive = 0
  for _, m in pairs(type(db.archive) == "table" and db.archive or {}) do
    for _, name in ipairs({ "sales", "purchases", "failures", "postings" }) do
      c.archive = c.archive + (type(m) == "table" and type(m[name]) == "table" and tcount(m[name]) or 0)
    end
  end
  for _, name in ipairs({ "sales", "purchases", "failures", "other", "postings", "archive" }) do c.total = c.total + c[name] end
  return c
end

local function same(a, b)
  if a == b then return true end
  if type(a) ~= "table" or type(b) ~= "table" then return false end
  for k, v in pairs(a) do
    local w = b[k]
    if v ~= w and (type(v) ~= "table" or not same(v, w)) then return false end
  end
  for k in pairs(b) do if a[k] == nil then return false end end
  return true
end

-- Compare one subtree at a time so even an in-place edit is backed up, but a new play session
-- doesn't copy the whole ledger. Reused tables belong solely to backups; ApplyData copies on restore.
local function snapshot(db, reason, counts, previous)
  local old = previous and previous.data
  local data
  for i, k in ipairs(BACKUP_KEYS) do
    local value = db[k]
    local saved = old and old[k]
    if not old or not same(value, saved) then
      if not data then
        data = {}
        for j = 1, i - 1 do local key = BACKUP_KEYS[j]; data[key] = old[key] end
      end
      data[k] = deepCopy(value)
    elseif data then
      data[k] = saved
    end
  end
  if not data then return previous end
  return { t = time(), reason = reason, counts = counts or DB.Counts(db), data = data }
end

-- Keep a safety copy of the live data, unless it holds no records (an empty copy would replace a useful one).
function DB.Safety(reason)
  local db = AHLEDGER_DB
  if type(db) ~= "table" or DB.Counts(db).total == 0 then return false end
  AHLEDGER_BAK = type(AHLEDGER_BAK) == "table" and AHLEDGER_BAK or {}
  AHLEDGER_BAK.safety = snapshot(db, reason)
  return true
end

local function writeMeta(db)
  AHLEDGER_META = { t = time(), counts = DB.Counts(db), version = VERSION }
end

-- Record the live state in AHLEDGER_META (login, logout, Reset, EraseRecords). An unrecovered blank load
-- keeps the old meta until real records exist again.
function DB.SaveMeta()
  local db = AHLEDGER_DB
  if type(db) ~= "table" then return end
  if DB.blank and DB.Counts(db).total == 0 then return end
  DB.blank = nil
  writeMeta(db)
end

-- The copies that hold records: { prev = {t, reason, counts, data}, safety = ... }.
function DB.BackupInfo()
  local out = {}
  local b = type(AHLEDGER_BAK) == "table" and AHLEDGER_BAK or {}
  for _, which in ipairs({ "prev", "safety" }) do
    local e = b[which]
    if type(e) == "table" and type(e.data) == "table" and DB.Counts(e.data).total > 0 then out[which] = e end
  end
  return out
end

-- Replace the ledger's records and settings with a data table (a backup's data, an import string's data).
-- Price candles, inventory, gold and recipes stay. Data without mail dedupe state (an export string) keeps
-- this machine's (seenMail, seenMailOld, soldNotices), so AH mail still in the inbox is not recorded again.
-- The caller takes the safety copy first.
function DB.ApplyData(data)
  local old = AHLEDGER_DB or {}
  AHLEDGER_DB = defaults()
  -- this machine's state, not the ledger's: own auctions, cooldowns, and which Auctionator lists the Ledger made or
  -- still has to push
  for _, k in ipairs({ "candles", "candlesBW", "weeks", "weeksBW", "scanDiff", "scanRows", "gold", "inv", "worth", "recipes", "enchants", "profSkill", "levelUpPlans", "knownRecipes", "recipeSeen", "reputation", "placePoints", "canDE", "classes", "serviceSpells", "lockpicking", "mailExpiry", "away", "bagSlots", "trade", "sessionStart", "lastChar", "lastRealm", "lastRuleset",
    "owned", "cooldowns", "shoppingMirrorGone", "shoppingPending", "shoppingLists", "shoppingSent", "listsRenamed" }) do
    if old[k] ~= nil then AHLEDGER_DB[k] = old[k] end
  end
  if data.seenMail == nil then
    AHLEDGER_DB.seenMail, AHLEDGER_DB.seenMailOld = old.seenMail or AHLEDGER_DB.seenMail, old.seenMailOld
  end
  if data.soldNotices == nil and old.soldNotices ~= nil then AHLEDGER_DB.soldNotices = old.soldNotices end
  -- data without profiles (an export string, a backup from before profiles or with only Default) replaces only the
  -- active settings and keeps the profiles; an empty table with Default active is the same as none
  local p = data.profiles
  local keepProfiles = p == nil or (type(p) == "table" and next(p) == nil and data.profile == nil)
  if keepProfiles then AHLEDGER_DB.profile, AHLEDGER_DB.profiles = old.profile, old.profiles end
  for k, v in pairs(data) do
    if not (keepProfiles and (k == "profile" or k == "profiles")) then AHLEDGER_DB[k] = deepCopy(v) end
  end
  migrate(AHLEDGER_DB, tonumber(data.version) or 1)
  DB.blank = nil
  DB.ready = true
  writeMeta(AHLEDGER_DB)
  -- the replaced settings apply live (skin, scale, text size, window, mode, modules) without a /reload
  if A.UI and A.UI.ApplyAll then A.UI.ApplyAll()
  else
    if A.Mode then A.Mode.Notify() end
    if A.Modules then A.Modules.Notify() end
  end
  if A.Data then A.Data.Changed() end
end

-- Replace the ledger's records and settings with a backup. Current data goes to the safety slot first
-- (when restoring the previous-session copy).
function DB.Restore(which)
  local e = DB.BackupInfo()[which]
  if not e then return false end
  if which ~= "safety" then DB.Safety("before restore") end
  DB.ApplyData(e.data)
  return true
end

local function warn(msg)
  DB.notice = msg -- printed once at login (PLAYER_LOGIN), not when the load runs
end

-- Run before the defaults are filled in. Detects a blank load (empty AHLEDGER_DB while AHLEDGER_META
-- says records were saved), restores the previous-session backup when it holds records and warns.
local function checkBlank()
  local meta = type(AHLEDGER_META) == "table" and AHLEDGER_META or nil
  local before = meta and type(meta.counts) == "table" and tonumber(meta.counts.total) or 0
  if before <= 0 then return end
  if type(AHLEDGER_DB) == "table" and DB.Counts(AHLEDGER_DB).total > 0 then return end
  local prev = DB.BackupInfo().prev
  if prev then
    DB.Restore("prev")
    warn(L["Saved data was empty at login (it held %d records). Restored %d records from the backup taken %s."]:format(
      before, prev.counts.total, date("%Y-%m-%d %H:%M", prev.t or 0)))
  else
    DB.blank = true
    warn(L["Saved data is empty but it held %d records last session, and there is no backup. Check the SavedVariables file (see the README) before logging out."]:format(before))
  end
end

-- v3: builds before #32 wrote 0 gold snapshots while loading or logging out. Drop the 0 days of a character
-- that has real gold on another day; an all-0 history (an item mule) stays. Runs once per save, from Init
-- only: restores and imports go through migrate on the live db.gold, whose 0s are real by then.
local function dropZeroGold(db)
  for _, days in pairs(type(db.gold) == "table" and db.gold or {}) do
    local real = false
    for _, v in pairs(days) do if v ~= 0 then real = true; break end end
    if real then
      for d, v in pairs(days) do if v == 0 then days[d] = nil end end
    end
  end
end

-- When a login drops a safety copy: its keepUntil, or MIGRATION_KEEP after a "before migration" copy from a build
-- before keepUntil; other copies stay until the next of their kind replaces them.
local function expiry(e)
  return e.keepUntil or (e.reason == "before migration" and (tonumber(e.t) or 0) + MIGRATION_KEEP) or math.huge
end

function DB.Init()
  DB.blank, DB.notice = nil, nil
  checkBlank()
  AHLEDGER_DB = AHLEDGER_DB or {}
  local from = tonumber(AHLEDGER_DB.version)
  if not from and next(AHLEDGER_DB) ~= nil then from = 1 end -- a save from before versions, records or not
  local counts = DB.Counts(AHLEDGER_DB)
  if counts.total > 0 then -- the loaded state is the last session's end state: it becomes the rotating backup
    AHLEDGER_BAK = type(AHLEDGER_BAK) == "table" and AHLEDGER_BAK or {}
    local bak = AHLEDGER_BAK
    bak.prev = snapshot(AHLEDGER_DB, "login", counts, from >= VERSION and bak.prev or nil)
    local now = time()
    if from < VERSION then
      -- The pre-upgrade state lives in the safety slot for MIGRATION_KEEP. It shares data tables with prev, but
      -- snapshot builds a new data table for each change and nothing writes to a backup, so prev rotating at
      -- later logins leaves this copy as it was.
      bak.safety = { t = now, reason = "before migration", counts = counts, data = bak.prev.data,
        keepUntil = now + MIGRATION_KEEP }
    elseif type(bak.safety) == "table" and now >= expiry(bak.safety) and not DB.notice then
      bak.safety = nil -- the upgrade copy has had its week
    end
  end
  for k, v in pairs(defaults()) do
    if AHLEDGER_DB[k] == nil then AHLEDGER_DB[k] = v end
  end
  if (from or VERSION) < 3 then dropZeroGold(AHLEDGER_DB) end
  migrate(AHLEDGER_DB, from or VERSION, true)
  DB.ready = true
  DB.SaveMeta()
  if A.Data then A.Data.Invalidate() end -- the migration edited records in place
end

A.Events.Register("PLAYER_LOGOUT", function() if DB.ready then DB.SaveMeta() end end)
A.Events.Register("PLAYER_LOGIN", function() if DB.notice then A.Print("|cffff4040" .. DB.notice .. "|r") end end)

function DB.Get() return AHLEDGER_DB end

function DB.NextId()
  local db = AHLEDGER_DB
  local id = db.nextId
  db.nextId = id + 1
  return id
end

-- Stamp the fields every record carries, and the version of the item an item record trades (Ledger/Versions).
function DB.Stamp(rec, t)
  rec.id = DB.NextId()
  rec.char = rec.char or A.Util.Char()
  rec.house = rec.house or A.Util.House()
  rec.t = rec.t or t or time()
  if A.Versions then A.Versions.Stamp(rec, AHLEDGER_DB) end
  return rec
end

-- Erase every record but keep settings and recorded price candles.
function DB.EraseRecords()
  DB.Safety("before erasing records")
  local old = AHLEDGER_DB or {}
  AHLEDGER_DB = defaults()
  AHLEDGER_DB.settings = old.settings or AHLEDGER_DB.settings
  AHLEDGER_DB.candles = old.candles or AHLEDGER_DB.candles
  AHLEDGER_DB.candlesBW = old.candlesBW or AHLEDGER_DB.candlesBW
  AHLEDGER_DB.weeks = old.weeks or AHLEDGER_DB.weeks
  AHLEDGER_DB.weeksBW = old.weeksBW or AHLEDGER_DB.weeksBW
  AHLEDGER_DB.scanDiff = old.scanDiff or AHLEDGER_DB.scanDiff
  AHLEDGER_DB.scanRows = old.scanRows or AHLEDGER_DB.scanRows
  AHLEDGER_DB.gold = old.gold or AHLEDGER_DB.gold
  AHLEDGER_DB.inv = old.inv or AHLEDGER_DB.inv
  AHLEDGER_DB.tags = old.tags or AHLEDGER_DB.tags
  AHLEDGER_DB.recipes = old.recipes or AHLEDGER_DB.recipes
  AHLEDGER_DB.enchants = old.enchants or AHLEDGER_DB.enchants
  AHLEDGER_DB.profSkill = old.profSkill or AHLEDGER_DB.profSkill
  AHLEDGER_DB.levelUpPlans = old.levelUpPlans or AHLEDGER_DB.levelUpPlans
  AHLEDGER_DB.knownRecipes = old.knownRecipes or AHLEDGER_DB.knownRecipes
  AHLEDGER_DB.recipeSeen = old.recipeSeen or AHLEDGER_DB.recipeSeen
  AHLEDGER_DB.reputation = old.reputation or AHLEDGER_DB.reputation
  AHLEDGER_DB.placePoints = old.placePoints or AHLEDGER_DB.placePoints
  AHLEDGER_DB.worth = old.worth or AHLEDGER_DB.worth
  AHLEDGER_DB.sniper = old.sniper or AHLEDGER_DB.sniper
  AHLEDGER_DB.canDE = old.canDE or AHLEDGER_DB.canDE
  AHLEDGER_DB.classes = old.classes or AHLEDGER_DB.classes
  AHLEDGER_DB.serviceSpells = old.serviceSpells or AHLEDGER_DB.serviceSpells
  AHLEDGER_DB.lockpicking = old.lockpicking or AHLEDGER_DB.lockpicking
  AHLEDGER_DB.mailExpiry = old.mailExpiry or AHLEDGER_DB.mailExpiry
  AHLEDGER_DB.away = old.away or AHLEDGER_DB.away
  AHLEDGER_DB.targets = old.targets or AHLEDGER_DB.targets
  AHLEDGER_DB.kept = old.kept or AHLEDGER_DB.kept
  AHLEDGER_DB.ignoredItems = old.ignoredItems or AHLEDGER_DB.ignoredItems
  AHLEDGER_DB.shopping = old.shopping or AHLEDGER_DB.shopping
  AHLEDGER_DB.shoppingMirrorGone = old.shoppingMirrorGone
  AHLEDGER_DB.shoppingPending = old.shoppingPending
  AHLEDGER_DB.shoppingLists = old.shoppingLists
  AHLEDGER_DB.shoppingSent = old.shoppingSent
  AHLEDGER_DB.listsRenamed = old.listsRenamed
  AHLEDGER_DB.bagSlots = old.bagSlots or AHLEDGER_DB.bagSlots
  AHLEDGER_DB.trade = old.trade or AHLEDGER_DB.trade
  AHLEDGER_DB.sessionStart = old.sessionStart
  AHLEDGER_DB.profile, AHLEDGER_DB.profiles = old.profile, old.profiles
  -- new records come from the fixed recorder: the once-per-save cleanups must not run over them
  AHLEDGER_DB.restrictedFixed, AHLEDGER_DB.twinsFixed = true, true
  AHLEDGER_DB.restrictedGoldFixed = true
  DB.ready = true
  DB.blank = nil
  writeMeta(AHLEDGER_DB)
  if A.Data then A.Data.Changed() end
end

function DB.Reset() -- true when a safety copy was made (a save without records gets none)
  local copied = DB.Safety("before reset")
  AHLEDGER_DB = defaults()
  AHLEDGER_DB.restrictedFixed, AHLEDGER_DB.twinsFixed = true, true -- nothing for the once-per-save cleanups to fix
  AHLEDGER_DB.restrictedGoldFixed = true
  DB.ready = true
  DB.blank = nil
  writeMeta(AHLEDGER_DB)
  if A.Mode then A.Mode.Notify() end
  if A.Modules then A.Modules.Notify() end
  if A.Data then A.Data.Changed() end
  return copied
end
