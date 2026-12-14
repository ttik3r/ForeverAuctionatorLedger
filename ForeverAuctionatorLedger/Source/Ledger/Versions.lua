-- Versions of an item in our trade records (FAL-540). Each random-suffix version of gear ("Boots of the Owl") is an
-- item of its own, so sales, purchases, failures and postings keep the version they trade: rec.vk, Auctionator's key
-- for it ("gr:<id>:<suffix>"). A record without vk trades the item itself. DB.Stamp stamps new records; the pass
-- below fills old ones and those whose version could not be told yet.
local A = AHLedger
local V = {}
A.Versions = V

local U = A.Util

-- A trade version's key: Auctionator's "gr:" key of a random-suffix version. Any other key (an item level's "g:") is
-- the item itself.
function V.Key(k) return type(k) == "string" and k:find("^gr:") and k or nil end

-- The version a record trades: Auctionator's key for it (a string), false for the item itself, nil while it can't tell
-- yet (the item's own name not loaded). From the record's link when the link names the same item as the record (a sale
-- matched to another version's posting carries that posting's link), else by its name (History.SuffixKey).
function V.Of(r)
  local link, name = r.link, r.itemName
  local id = r.itemID or (link and U.ItemIDFromLink(link))
  if not id then return false end
  if type(link) == "string" and (not name or U.NameFromLink(link) == name) then
    local vk = V.Key(A.History.VersionKey(link))
    if vk then return vk end
  end
  name = name or (link and U.NameFromLink(link))
  if not name then return false end
  return A.History.SuffixKey(id, name)
end

-- Gives a new record its version (DB.Stamp). One it can't tell yet is left to the pass.
function V.Stamp(rec, db)
  if rec.vk ~= nil or not (rec.itemID or rec.link) then return end
  local vk = V.Of(rec)
  if vk then
    rec.vk = vk
  elseif vk == nil and db then
    db.versionsPending = true
    V.Schedule()
  end
end

local function lists(db)
  local out = {}
  local function add(t) if type(t) == "table" then out[#out + 1] = t end end
  add(db.sales); add(db.purchases); add(db.failures); add(db.postings)
  for _, m in pairs(type(db.archive) == "table" and db.archive or {}) do
    if type(m) == "table" then add(m.sales); add(m.purchases); add(m.failures); add(m.postings) end
  end
  return out
end

V.TRIES = 5 -- logins a record's version is looked for before it counts as the item itself
V.DELAY = 20 -- seconds after login: Auctionator builds its suffix table and the client loads names meanwhile
V.RETRY = 30 -- seconds to a second look in the same session, for the names asked for
V.FRAME_MS = 4 -- profiler time (debugprofilestop) a pass takes per frame; the rest goes on next frame

-- One record: its version when it has none yet. Items that aren't gear have none (one look per item id, w.gear).
-- While w.costs, a manual cost set on the item before its versions were apart (Cost.Key: the item id) also goes to
-- each version that has none of its own.
local function look(w, r)
  if type(r) ~= "table" then return end
  local id = r.itemID or (r.link and U.ItemIDFromLink(r.link))
  if not id then return end
  if r.vk == nil then
    local gear = w.gear[id]
    if gear == nil then gear = A.History.IsGear(id); w.gear[id] = gear end
    if not gear then return end
    local vk = V.Of(r)
    if vk then
      r.vk, w.given = vk, w.given + 1
    elseif vk == nil then
      w.left[#w.left + 1] = r
      w.ids[id] = true
    end
  end
  local costs = w.costs
  if costs and r.vk and costs[r.vk] == nil then costs[r.vk] = costs[tostring(id)] end
end

-- Walks w.queue (lists of records; each copied when reached, so records that move to the archive meanwhile are seen
-- once) until V.FRAME_MS of profiler time has gone since from, the rest next frame from the same list and index.
-- Without timers or the profiler clock (tests) it runs to the end at once. Returns true when the walk is over.
local walk -- the pass under way
local function advance(w, from)
  local clock = C_Timer and C_Timer.After and debugprofilestop
  local stop = clock and (from or clock()) + V.FRAME_MS
  while true do
    if not w.recs then
      w.q = w.q + 1
      local src = w.queue[w.q]
      if src == nil then return true end
      local recs = {}
      for _, r in pairs(src) do recs[#recs + 1] = r end
      w.recs, w.i = recs, 0
    end
    local recs, i, n = w.recs, w.i, #w.recs
    while i < n do
      i = i + 1
      look(w, recs[i])
      if stop and clock() >= stop then break end
    end
    w.i = i
    if i >= n then w.recs = nil end
    if stop and clock() >= stop then
      C_Timer.After(0, function() w.go() end) -- a timer may pass its callback an argument: never a start time
      return false
    end
  end
end

-- The end of a walk: what it filled tells the caches; with nothing left the pass is no longer due. Else, after the
-- first walk of a login, it asks the client for the names it lacks and looks again at only the records it left; after
-- that second look a login counts as a try, and after V.TRIES of them what's left counts as the item itself.
local function finish(w)
  walk = nil
  local db = w.db
  if w.given > 0 then A.Data.Changed() end
  if w.more then V.Schedule(); return end -- a record came in during the walk that it couldn't tell
  if #w.left == 0 then
    db.versionsPending, db.versionsTries, db.versionsCosts = nil, nil, nil
    return
  end
  if w.again then
    db.versionsTries = (db.versionsTries or 0) + 1
    if db.versionsTries >= V.TRIES then db.versionsPending, db.versionsTries, db.versionsCosts = nil, nil, nil end
    return
  end
  if C_Item and C_Item.RequestLoadItemDataByID then
    for id in pairs(w.ids) do pcall(C_Item.RequestLoadItemDataByID, id) end
  end
  local left = w.left
  if C_Timer and C_Timer.After then C_Timer.After(V.RETRY, function() V.Pass(db, true, left) end) end
end

-- The pass while db.versionsPending (a migration, an import or a new record that couldn't tell): fills what it can in
-- slices of V.FRAME_MS a frame, asks the client for the item names it lacks and looks once more. again: a second look
-- (counts as a try), at recs only when given (the records the first look left), else at every record.
function V.Pass(db, again, recs)
  if not (db and db.versionsPending) then return end
  if walk then walk.more = true; return end
  local w = { db = db, queue = recs and { recs } or lists(db), q = 0, given = 0, left = {}, ids = {}, gear = {},
    again = again, costs = db.versionsCosts and type(db.costOverrides) == "table" and next(db.costOverrides) ~= nil
      and db.costOverrides or nil }
  walk = w
  local function go(from)
    if walk ~= w then return end
    if advance(w, from) then finish(w) end
  end
  w.go = go
  go(debugprofilestop and debugprofilestop())
end

-- A pass V.DELAY seconds from now, unless one is already waiting.
local scheduled
function V.Schedule()
  if scheduled or not (C_Timer and C_Timer.After) then return end
  scheduled = true
  C_Timer.After(V.DELAY, function() scheduled = false; V.Pass(A.DB.Get()) end)
end

A.OnReady(function()
  local db = A.DB.Get()
  if db and db.versionsPending then V.Schedule() end
end)
