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
    other = {},        -- non-AH gold: { t, char, kind = quest|loot|mail|trade, amount, source, itemCount }, see Recorder/OtherGold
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
  if s.activityView ~= "other" then s.activityView = nil end -- Activity page view: AH (default) or Other
end

local function migrate(db)
  -- Future schema changes: if db.version < 2 then ... end
  DB.MigrateSettings(db.settings)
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
