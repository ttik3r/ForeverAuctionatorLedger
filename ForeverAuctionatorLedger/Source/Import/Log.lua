-- Log of imports so the last one can be undone. Every record an import adds carries imp = the log
-- id (Import/Journalator.lua Apply); undo removes those records from the live lists and the month
-- archive and forgets their dedupe keys. Records imported before this log existed have no imp and
-- stay. Pure Lua.
--   AHLEDGER_DB.imports = { { id, source, t, n }, ... }   oldest first, at most KEEP entries
local A = FAL
local L = {}
A.ImportLog = L

L.KEEP = 20
L.LABEL = { journalator = "Journalator", tsm = "TSM", auctionator = "Auctionator", profiteer = "Forever Profiteer" }

-- Start a log entry; returns its id. Ids come from the record id counter (nextId), so an id is never used
-- twice: not after an undo, and not after a restore or a replace import, whose data brings a nextId past
-- every id (and imp) it holds.
function L.Begin(db, source, n, t)
  db.imports = db.imports or {}
  A.DB.Remigrate(db) -- the imported records get the key repairs at the next login
  local last = db.imports[#db.imports]
  local id = math.max(tonumber(db.nextId) or 1, (last and last.id or 0) + 1)
  db.nextId = id + 1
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
  return A.L["%s, %d records, %s"]:format(L.LABEL[entry.source] or entry.source, entry.n or 0,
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

-- What Undo would remove, without removing it: { sales, purchases, failures, postings, other, entry } or nil.
function L.Preview(db)
  local entry = L.Last(db)
  if not entry then return nil end
  local id = entry.id
  local c = { sales = 0, purchases = 0, failures = 0, postings = 0, other = 0, entry = entry }
  local function count(list, name)
    for _, r in ipairs(list or {}) do if r.imp == id then c[name] = c[name] + 1 end end
  end
  local function countPostings(map)
    for _, r in pairs(map or {}) do if r.imp == id then c.postings = c.postings + 1 end end
  end
  for _, name in ipairs({ "sales", "purchases", "failures" }) do count(db[name], name) end
  countPostings(db.postings)
  count(db.other, "other")
  for _, m in pairs(db.archive or {}) do
    count(m.other, "other")
    for _, name in ipairs({ "sales", "purchases", "failures" }) do count(m[name], name) end
    countPostings(m.postings)
  end
  return c
end

-- "312 sales, 4 purchases, ..." for the counts of Preview / Undo (only the kinds that have any).
function L.CountsText(c)
  local parts = {}
  for _, p in ipairs({ { "sales", A.L["%s sales"] }, { "purchases", A.L["%s purchases"] }, { "failures", A.L["%s failures"] },
    { "postings", A.L["%s postings"] }, { "other", A.L["%s other activity records"] } }) do
    if c[p[1]] > 0 then parts[#parts + 1] = p[2]:format(c[p[1]]) end
  end
  return #parts > 0 and table.concat(parts, ", ") or A.L["no records"]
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

-- Undo the last import and say so in chat; returns the counts (nil when there is nothing to undo).
function L.UndoAndReport(db)
  local c = L.Undo(db)
  if c then
    A.Print(A.L["undid the last import (%s): %d sales, %d purchases, %d failures, %d postings, %d other activity records removed"]:format(
      L.Describe(c.entry), c.sales, c.purchases, c.failures, c.postings, c.other))
  else
    A.Print(A.L["no import to undo"])
  end
  return c
end

-- The Undo buttons call this: ask first, naming the source and what would go. onDone() runs after an undo.
L.POPUP = "FAL_UNDO_IMPORT"
function L.RequestUndo(onDone)
  local db = A.DB.Get()
  local c = L.Preview(db)
  if not c then return A.Print(A.L["no import to undo"]) end
  local text = A.L["Undo the last import (%s)? This removes %s that import added. This cannot be undone."]:format(
    L.Describe(c.entry), L.CountsText(c))
  if StaticPopup_Show and StaticPopupDialogs and StaticPopupDialogs[L.POPUP] then
    StaticPopup_Show(L.POPUP, text, nil, { onDone = onDone })
  else
    L.UndoAndReport(db)
    if onDone then onDone() end
  end
end

if StaticPopupDialogs then
  StaticPopupDialogs[L.POPUP] = {
    text = "%s",
    button1 = ACCEPT or "Accept",
    button2 = CANCEL or "Cancel",
    OnAccept = function(_, data)
      L.UndoAndReport(A.DB.Get())
      if type(data) == "table" and data.onDone then data.onDone() end
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }
end
