-- Log of imports so the last one can be undone. Every record an import adds carries imp = the log
-- id (Import/Journalator.lua Apply); undo removes those records from the live lists and the month
-- archive and forgets their dedupe keys. Records imported before this log existed have no imp and
-- stay. Pure Lua.
--   AHLEDGER_DB.imports = { { id, source, t, n }, ... }   oldest first, at most KEEP entries
local A = AHLedger
local L = {}
A.ImportLog = L

L.KEEP = 20
L.LABEL = { journalator = "Journalator", tsm = "TSM", auctionator = "Auctionator" }

-- Start a log entry; returns its id.
function L.Begin(db, source, n, t)
  db.imports = db.imports or {}
  local last = db.imports[#db.imports]
  local id = (last and last.id or 0) + 1
  db.imports[#db.imports + 1] = { id = id, source = source, t = t, n = n }
  while #db.imports > L.KEEP do table.remove(db.imports, 1) end
  return id
end

function L.Last(db)
  return db.imports and db.imports[#db.imports] or nil
end

-- Text for the undo button / message: "Journalator, 312 records, 2026-11-29".
function L.Describe(entry)
  if not entry then return nil end
  return string.format("%s, %d records, %s", L.LABEL[entry.source] or entry.source, entry.n or 0,
    date("%Y-%m-%d", entry.t or 0))
end

local function strip(list, id, db, counts, name)
  local keep = {}
  for _, r in ipairs(list) do
    if r.imp == id then
      if r.key then db.importedKeys[r.key] = nil end
      counts[name] = counts[name] + 1
    else
      keep[#keep + 1] = r
    end
  end
  for i = 1, #list do list[i] = keep[i] end -- in place: other code holds the table
end

local function stripPostings(map, id, db, counts)
  for pid, r in pairs(map) do
    if r.imp == id then
      if r.key then db.importedKeys[r.key] = nil end
      map[pid] = nil
      counts.postings = counts.postings + 1
    end
  end
end

-- Remove everything the last logged import added. Returns { sales, purchases, failures, postings, other,
-- entry } or nil when there is nothing to undo.
function L.Undo(db)
  local entry = L.Last(db)
  if not entry then return nil end
  db.importedKeys = db.importedKeys or {}
  local counts = { sales = 0, purchases = 0, failures = 0, postings = 0, other = 0, entry = entry }
  for _, name in ipairs({ "sales", "purchases", "failures" }) do strip(db[name], entry.id, db, counts, name) end
  stripPostings(db.postings, entry.id, db, counts)
  strip(db.other or {}, entry.id, db, counts, "other")
  for _, m in pairs(db.archive or {}) do
    if m.other then strip(m.other, entry.id, db, counts, "other") end
    for _, name in ipairs({ "sales", "purchases", "failures" }) do strip(m[name], entry.id, db, counts, name) end
    stripPostings(m.postings, entry.id, db, counts)
  end
  table.remove(db.imports)
  A.Archive.Invalidate()
  if A.Data then A.Data.Changed() end
  return counts
end
