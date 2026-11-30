local A = AHLedger
local DB = { ready = false }
A.DB = DB

local VERSION = 1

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
    seenMail = {},     -- [key] = t
    pendingPurchase = {}, -- {t, event, char}
    candles = {},      -- [itemKey][day] = {o, h, l, c, n, a}, see Recorder/Prices
    importedKeys = {}, -- [key] = true, records imported from Journalator
    recipes = {},      -- [recipeID] = { n, o, q, r = {{itemID, count}}, p }, see Ledger/Crafting
    tags = {},         -- [tagName] = { [itemKey] = true }, see Ledger/Tags
    inv = {},          -- [char] = { bags, bank, mail = {[itemID]=n}, t }, see Ledger/Inventory
    worth = {},        -- [char][unixDay] = copper value of holdings
    gold = {},         -- [char][unixDay] = copper held at the end of that day, see Recorder/Gold
    other = {},        -- non-AH gold: { t, char, kind = Other.KINDS key, amount, source, itemCount }, see Recorder/OtherGold
    sniper = {},       -- snipe list: { itemID, mode = "pct"|"max", pct, max }, see Ledger/Sniper
    archive = {},      -- [YYYY-MM] = { sales, purchases, failures, postings }, see Ledger/Archive
  }
end

-- One global range for every page, five pages. Old keys map to the closest new one.
DB.PAGE_KEYS = { "desk", "activity", "market", "sniper", "stats" }
local RANGE_OK = { session = true, today = true, ["7d"] = true, ["30d"] = true, ["90d"] = true, reset = true, all = true }
local PAGE_MAP = { summary = "desk", sales = "activity", purchases = "activity", postings = "activity",
  failures = "activity", items = "stats", deals = "sniper" }

-- Skins (UI/Themes.lua): settings.skin names one; missing or unknown becomes the default.
DB.SKIN_KEYS = { "stone", "blizzard", "midnight" } -- Tri-tone was removed: a saved "tritone" becomes stone
DB.DEFAULT_SKIN = "stone"

-- Idempotent: safe to run on every login.
function DB.MigrateSettings(s)
  local skin = DB.DEFAULT_SKIN
  for _, k in ipairs(DB.SKIN_KEYS) do if k == s.skin then skin = k end end
  s.skin = skin
  s.settingsOpen, s.settingsSections = nil, nil -- the docked panel is gone; Settings is a page
  local r = s.range
  if not RANGE_OK[r] then r = RANGE_OK[s.marketRange] and s.marketRange or nil end
  s.range, s.marketRange = r, nil
  if s.defaultTab == "items" then s.statsSection = "items" end -- Items became Stats > By item
  local tab = PAGE_MAP[s.defaultTab] or s.defaultTab
  local valid = false
  for _, k in ipairs(DB.PAGE_KEYS) do if k == tab then valid = true end end
  s.defaultTab = valid and tab or nil
  -- Flips are gone; Deals modes became Sniper modes (restock / crafts).
  if s.sniperMode == nil and s.dealsMode == "crafts" then s.sniperMode = "crafts" end
  s.dealsMode, s.flipMargin = nil, nil
  if s.showTab ~= nil then -- the Auction House tab became a side panel
    if s.showTab == false and s.ahPanel == nil then s.ahPanel = false end
    s.showTab = nil
  end
  if s.activityView ~= "other" then s.activityView = nil end -- Activity page view: AH (default) or Other
end

-- Repair keys recorded while the client returned an empty realm ("Aldric-", "-Alliance"). A bad
-- char key maps to the one known character whose name is that first name (or "First Surname") on a
-- real realm; a bad house maps to the one known house of that faction. Ambiguous or unknown keys
-- stay. Idempotent. Returns counts: { [list] = { char = n, house = n } }.
local RECORD_LISTS = { "sales", "purchases", "failures", "other", "soldNotices", "pendingPurchase" }

local function splitChar(k)
  if type(k) ~= "string" then return end
  return k:match("^([^%-]*)%-(.*)$")
end
local function badRealm(r) return r == "" or r == "Unknown" end
local function badChar(k) local n, r = splitChar(k); return n ~= nil and badRealm(r) end
-- "First-Surname": the surname answered as the realm. Bad when "First Surname-<realm>" is known.
local function splitName(k, chars)
  local n, r = splitChar(k)
  if not n or n == "" or n:find(" ", 1, true) or badRealm(r) then return end
  for c in pairs(chars) do
    local cn = splitChar(c)
    if cn == n .. " " .. r then return c end
  end
end
local function badHouse(k) local r = type(k) == "string" and k:match("^([^%-]*)%-.+$"); return r and badRealm(r) end

function DB.RepairKeys(db)
  local counts = {}
  local function bump(list, what) counts[list] = counts[list] or { char = 0, house = 0 }; counts[list][what] = counts[list][what] + 1 end
  -- every record list, live and archived: { name, list } with each posting map flattened
  local function eachRecord(fn)
    for _, name in ipairs(RECORD_LISTS) do
      for _, r in ipairs(db[name] or {}) do fn(name, r) end
    end
    for _, r in pairs(db.postings or {}) do fn("postings", r) end
    for _, m in pairs(db.archive or {}) do
      for _, name in ipairs({ "sales", "purchases", "failures" }) do
        for _, r in ipairs(m[name] or {}) do fn("archive." .. name, r) end
      end
      for _, r in pairs(m.postings or {}) do fn("archive.postings", r) end
    end
  end
  local chars, houses = {}, {}
  local function know(c, h)
    if type(c) == "string" and splitChar(c) and not badChar(c) then chars[c] = true end
    if type(h) == "string" and h:find("-", 1, true) and not badHouse(h) then houses[h] = true end
  end
  eachRecord(function(_, r) know(r.char, r.house) end)
  for _, t in ipairs({ "inv", "worth", "gold" }) do for c in pairs(db[t] or {}) do know(c) end end
  for c in pairs((db.settings or {}).ignoredChars or {}) do know(c) end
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
  eachRecord(function(list, r)
    if badChar(r.char) then local m = mapChar(r.char); if m then r.char = m; bump(list, "char") end
    else local m = splitName(r.char, chars); if m then r.char = m; bump(list, "char") end end
    if badHouse(r.house) then local m = mapHouse(r.house); if m then r.house = m; bump(list, "house") end end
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
  local function byDayMax(dst, src)
    for d, v in pairs(src) do if dst[d] == nil or (tonumber(v) or 0) > (tonumber(dst[d]) or 0) then dst[d] = v end end
    return dst
  end
  merge("worth", byDayMax)
  merge("gold", byDayMax)
  merge("inv", function(dst, src)
    -- per location, keep the snapshot with the newer time
    dst.t = dst.t or {}
    for _, loc in ipairs({ "bags", "bank", "mail" }) do
      if src[loc] and (dst[loc] == nil or ((src.t or {})[loc] or 0) > (dst.t[loc] or 0)) then
        dst[loc], dst.t[loc] = src[loc], (src.t or {})[loc]
      end
    end
    return dst
  end)
  -- the saved session key (Util.Refresh reads it back at login)
  local last = type(db.lastChar) == "string" and splitName(db.lastChar, chars)
  if last then db.lastChar, db.lastRealm = last, select(2, splitChar(last)); bump("lastChar", "char") end
  local ig = (db.settings or {}).ignoredChars
  if type(ig) == "table" then
    local bad = {}
    for k in pairs(ig) do if badChar(k) or splitName(k, chars) then bad[#bad + 1] = k end end
    for _, k in ipairs(bad) do
      local m = badChar(k) and mapChar(k) or splitName(k, chars)
      if m then ig[m] = ig[m] or ig[k]; ig[k] = nil; bump("ignoredChars", "char") end
    end
  end
  return counts
end

local function migrate(db)
  -- Future schema changes: if db.version < 2 then ... end
  DB.MigrateSettings(db.settings)
  DB.RepairKeys(db)
  -- repairs got their own Other kind (were vendor lines with source "Repair")
  for _, r in ipairs(db.other or {}) do
    if r.kind == "vendor" and r.source == "Repair" then r.kind = "repair" end
  end
  db.version = VERSION
end

function DB.Init()
  AHLEDGER_DB = AHLEDGER_DB or {}
  for k, v in pairs(defaults()) do
    if AHLEDGER_DB[k] == nil then AHLEDGER_DB[k] = v end
  end
  migrate(AHLEDGER_DB)
  DB.ready = true
end

function DB.Get() return AHLEDGER_DB end

function DB.NextId()
  local db = AHLEDGER_DB
  local id = db.nextId
  db.nextId = id + 1
  return id
end

-- Stamp the fields every record carries.
function DB.Stamp(rec, t)
  rec.id = DB.NextId()
  rec.char = rec.char or A.Util.Char()
  rec.house = rec.house or A.Util.House()
  rec.t = rec.t or t or time()
  return rec
end

-- Erase every record but keep settings and recorded price candles.
function DB.EraseRecords()
  local old = AHLEDGER_DB or {}
  AHLEDGER_DB = defaults()
  AHLEDGER_DB.settings = old.settings or AHLEDGER_DB.settings
  AHLEDGER_DB.candles = old.candles or AHLEDGER_DB.candles
  AHLEDGER_DB.gold = old.gold or AHLEDGER_DB.gold
  AHLEDGER_DB.inv = old.inv or AHLEDGER_DB.inv
  AHLEDGER_DB.tags = old.tags or AHLEDGER_DB.tags
  AHLEDGER_DB.recipes = old.recipes or AHLEDGER_DB.recipes
  AHLEDGER_DB.worth = old.worth or AHLEDGER_DB.worth
  AHLEDGER_DB.sniper = old.sniper or AHLEDGER_DB.sniper
  AHLEDGER_DB.sessionStart = old.sessionStart
  DB.ready = true
  if A.Data then A.Data.Changed() end
end

function DB.Reset()
  AHLEDGER_DB = defaults()
  DB.ready = true
  if A.Data then A.Data.Changed() end
end
