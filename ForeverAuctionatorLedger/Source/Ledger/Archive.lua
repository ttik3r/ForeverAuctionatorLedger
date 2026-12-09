-- Archive: old records move out of the live lists into AHLEDGER_DB.archive[month], so the
-- lists the recorder works on (matching, mail dedupe) stay short. Archived records stay
-- queryable: View(db, startT) returns db itself unless the query reaches into the archive,
-- and then a table with the archived and live records merged (other fields read through).
--   archive[YYYY-MM] = { sales = {}, purchases = {}, failures = {}, postings = { [id] = rec } }
-- Postings that are still open or pending are never archived; lost ones (state "lost") are. Pure Lua, offline testable.
local A = AHLedger
local AR = {}
A.Archive = AR

AR.LISTS = { "sales", "purchases", "failures" }
AR.CHOICES = { 0, 3, 6, 12 } -- months; 0 = never archive automatically
local MONTH = 30 * 86400

local version = 0 -- bumped whenever an archive changes, invalidates cached views

local function monthKey(t) return date("%Y-%m", t) end

local function bucket(db, key)
  db.archive = db.archive or {}
  local m = db.archive[key]
  if not m then
    m = { sales = {}, purchases = {}, failures = {}, postings = {} }
    db.archive[key] = m
  end
  return m
end

local newestCache = setmetatable({}, { __mode = "k" })

-- Newest record time in the archive, 0 when empty (cached until the archive changes).
local function newestT(db)
  local nc = newestCache[db]
  if nc and nc.version == version then return nc.t end
  local newest = 0
  for _, m in pairs(db.archive or {}) do
    for _, name in ipairs(AR.LISTS) do
      for _, r in ipairs(m[name]) do if (r.t or 0) > newest then newest = r.t end end
    end
    for _, p in pairs(m.postings) do if (p.t or 0) > newest then newest = p.t end end
  end
  newestCache[db] = { version = version, t = newest }
  return newest
end

local function monthKeys(db)
  local keys = {}
  for key in pairs(db.archive or {}) do keys[#keys + 1] = key end
  table.sort(keys)
  return keys
end

local function isEmpty(db)
  return db.archive == nil or next(db.archive) == nil
end

-- Sorted list of { key = "YYYY-MM", sales, purchases, failures, postings } counts, oldest first.
function AR.Months(db)
  local out = {}
  for key, m in pairs(db.archive or {}) do
    local np = 0
    for _ in pairs(m.postings) do np = np + 1 end
    out[#out + 1] = { key = key, sales = #m.sales, purchases = #m.purchases, failures = #m.failures, postings = np,
      other = #(m.other or {}), loot = #(m.loot or {}) }
  end
  table.sort(out, function(a, b) return a.key < b.key end)
  return out
end

-- Total archived record counts: { sales, purchases, failures, postings }.
function AR.Counts(db)
  local c = { sales = 0, purchases = 0, failures = 0, postings = 0, other = 0, loot = 0 }
  for _, m in ipairs(AR.Months(db)) do
    for k in pairs(c) do c[k] = c[k] + m[k] end
  end
  return c
end

-- Other activity (db.other, see Ledger/Other.lua) archives into bucket.other the same way.
local function archiveOther(db, cutoff)
  local keep, n = {}, 0
  for _, r in ipairs(db.other or {}) do
    if r.t and r.t < cutoff then
      local b = bucket(db, monthKey(r.t))
      b.other = b.other or {}
      table.insert(b.other, r)
      n = n + 1
    else
      keep[#keep + 1] = r
    end
  end
  if db.other then db.other = keep end
  return n
end

-- Loot (db.loot, see Ledger/Capture.lua) archives into bucket.loot; Loot.Prune calls this every login.
function AR.ArchiveLoot(db, cutoff)
  local keep, n = {}, 0
  for _, r in ipairs(db.loot or {}) do
    if r.t and r.t < cutoff then
      local b = bucket(db, monthKey(r.t))
      b.loot = b.loot or {}
      table.insert(b.loot, r)
      n = n + 1
    else
      keep[#keep + 1] = r
    end
  end
  if db.loot and n > 0 then db.loot = keep; AR.Invalidate() end
  return n
end

-- Live and archived loot records, oldest first. With an archive the merged list is cached for the data version and
-- the live count (loot records carry no id) and shared: callers must not modify it.
local lootMerged -- { db, v, n, out }
function AR.LootList(db)
  local live = db.loot or {}
  if isEmpty(db) then return live end
  local c = lootMerged
  if c and c.db == db and c.v == A.Data.version and c.n == #live then return c.out end
  local out = {}
  for _, m in pairs(db.archive) do
    for _, r in ipairs(m.loot or {}) do out[#out + 1] = r end
  end
  for _, r in ipairs(live) do out[#out + 1] = r end
  lootMerged = { db = db, v = A.Data.version, n = #live, out = out }
  return out
end

-- Live and archived other-activity records, oldest first (ties by id). With an archive the merged list is cached for
-- the data version and shared: callers must not modify it.
function AR.OtherList(db)
  local live = db.other or {}
  if isEmpty(db) then return live end
  return A.Data.Memo(db, "otherList", function()
    local out = {}
    for _, m in pairs(db.archive) do
      for _, r in ipairs(m.other or {}) do out[#out + 1] = r end
    end
    for _, r in ipairs(live) do out[#out + 1] = r end
    table.sort(out, function(a, b)
      local x, y = a.t or 0, b.t or 0
      if x ~= y then return x < y end
      return (a.id or 0) < (b.id or 0)
    end)
    return out
  end)
end

-- Moves records older than `months` months (30 days each) into the archive. Returns the counts moved.
function AR.Run(db, months, now)
  local moved = { sales = 0, purchases = 0, failures = 0, postings = 0, other = 0 }
  months = tonumber(months)
  if not months or months <= 0 then return moved end
  local cutoff = now - months * MONTH
  for _, name in ipairs(AR.LISTS) do
    local keep = {}
    for _, r in ipairs(db[name]) do
      if r.t and r.t < cutoff then
        table.insert(bucket(db, monthKey(r.t))[name], r)
        moved[name] = moved[name] + 1
      else
        keep[#keep + 1] = r
      end
    end
    db[name] = keep
  end
  for id, p in pairs(db.postings) do
    if p.t and p.t < cutoff and p.state ~= "open" and p.state ~= "pending" then
      bucket(db, monthKey(p.t)).postings[id] = p
      db.postings[id] = nil
      moved.postings = moved.postings + 1
    end
  end
  moved.other = archiveOther(db, cutoff)
  if moved.sales + moved.purchases + moved.failures + moved.postings + moved.other > 0 then
    AR.Invalidate()
    if A.Data and A.Data.Changed then A.Data.Changed() end
  end
  return moved
end

-- Moves the records of one month ("YYYY-MM"), or of every month when key is nil, back into the
-- live lists. Returns the counts moved.
function AR.Restore(db, key)
  local moved = { sales = 0, purchases = 0, failures = 0, postings = 0, other = 0, loot = 0 }
  for k, m in pairs(db.archive or {}) do
    if key == nil or key == k then
      for _, name in ipairs(AR.LISTS) do
        for _, r in ipairs(m[name]) do table.insert(db[name], r); moved[name] = moved[name] + 1 end
      end
      for id, p in pairs(m.postings) do db.postings[id] = p; moved.postings = moved.postings + 1 end
      db.other = db.other or {}
      for _, r in ipairs(m.other or {}) do table.insert(db.other, r); moved.other = moved.other + 1 end
      db.loot = db.loot or {}
      for _, r in ipairs(m.loot or {}) do table.insert(db.loot, r); moved.loot = moved.loot + 1 end
      db.archive[k] = nil
    end
  end
  if A.Query then
    for _, name in ipairs(AR.LISTS) do A.Query.SortByTime(db[name]) end -- restored records are older
  end
  if moved.sales + moved.purchases + moved.failures + moved.postings + moved.other + moved.loot > 0 then
    AR.Invalidate()
    if A.Data and A.Data.Changed then A.Data.Changed() end
  end
  return moved
end

local cache = setmetatable({}, { __mode = "k" })

-- Call after records were removed from or added to archive buckets directly (import undo).
function AR.Invalidate()
  version = version + 1
  if A.Data and A.Data.Invalidate then A.Data.Invalidate() end
end

-- db, or a merged view of db when a query starting at startT (nil = all time) can reach archived
-- records. A view has sales, purchases and failures merged; everything else reads through to db.
-- Archived postings are reached with Postings / PostingByID.
function AR.View(db, startT)
  if db._merged or isEmpty(db) then return db end
  if startT and newestT(db) < startT then return db end
  local c = cache[db]
  local n1, n2, n3 = #db.sales, #db.purchases, #db.failures
  if c and c.version == version and c.n1 == n1 and c.n2 == n2 and c.n3 == n3 then return c.view end
  local view = setmetatable({ _merged = true }, { __index = db })
  for _, name in ipairs(AR.LISTS) do
    local out = {}
    for _, key in ipairs(monthKeys(db)) do -- oldest month first keeps the merged list time-sorted
      for _, r in ipairs(db.archive[key][name]) do out[#out + 1] = r end
    end
    for _, r in ipairs(db[name]) do out[#out + 1] = r end
    view[name] = out
  end
  cache[db] = { version = version, n1 = n1, n2 = n2, n3 = n3, view = view }
  return view
end

-- Can a query starting at startT (nil = all time) reach archived records?
function AR.Reaches(db, startT)
  if isEmpty(db) then return false end
  return startT == nil or newestT(db) >= startT
end

-- All postings (live and archived) keyed by id.
function AR.Postings(db)
  if isEmpty(db) then return db.postings end
  local out = {}
  for id, p in pairs(db.postings) do out[id] = p end
  for _, m in pairs(db.archive) do
    for id, p in pairs(m.postings) do out[id] = p end
  end
  return out
end

function AR.PostingByID(db, id)
  if not id then return nil end
  local p = db.postings and db.postings[id]
  if p then return p end
  for _, m in pairs(db.archive or {}) do
    if m.postings[id] then return m.postings[id] end
  end
end

-- Months from settings.archiveMonths (0 = off).
function AR.Setting(settings)
  local v = tonumber(settings and settings.archiveMonths) or 0
  for _, c in ipairs(AR.CHOICES) do if c == v then return v end end
  return 0
end

-- Once per login: archive by the setting.
local function onReady()
  local db = A.DB.Get()
  local months = AR.Setting(db.settings)
  if months > 0 then AR.Run(db, months, time()) end
end
A.OnReady(onReady)
