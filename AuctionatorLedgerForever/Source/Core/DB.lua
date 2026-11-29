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
  }
end

local function migrate(db)
  -- Future schema changes: if db.version < 2 then ... end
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
  DB.ready = true
  if A.Data then A.Data.Changed() end
end

function DB.Reset()
  AHLEDGER_DB = defaults()
  DB.ready = true
  if A.Data then A.Data.Changed() end
end
