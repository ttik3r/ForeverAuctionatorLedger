-- Versions of an item in our trade records (FAL-540). Each random-suffix version of gear ("Boots of the Owl") is an
-- item of its own, so sales, purchases, failures and postings keep the version they trade: rec.vk, Auctionator's key
-- for it ("gr:<id>:<suffix>"). A record without vk trades the item itself. DB.Stamp stamps new records; the pass
-- below fills old ones and those whose version could not be told yet.
local A = AHLedger
local V = {}
A.Versions = V

local U = A.Util

-- The version a record trades: Auctionator's key for it (a string), false for the item itself, nil while it can't tell
-- yet (the item's own name not loaded). From the record's link when the link names the same item as the record (a sale
-- matched to another version's posting carries that posting's link), else by its name (History.SuffixKey).
function V.Of(r)
  local link, name = r.link, r.itemName
  local id = r.itemID or (link and U.ItemIDFromLink(link))
  if not id then return false end
  if type(link) == "string" and (not name or U.NameFromLink(link) == name) then
    local vk = A.History.VersionKey(link)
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
  local out = { db.sales, db.purchases, db.failures, db.postings }
  for _, m in pairs(type(db.archive) == "table" and db.archive or {}) do
    out[#out + 1] = m.sales; out[#out + 1] = m.purchases; out[#out + 1] = m.failures; out[#out + 1] = m.postings
  end
  return out
end

-- Fills the version of every record without one, live and archived (postings are a map). Returns how many it gave
-- one, and the item ids of the records it can't tell yet ({ [itemID] = true }).
function V.Backfill(db)
  local given, waiting = 0, {}
  for _, list in ipairs(lists(db)) do
    for _, r in pairs(list) do
      if type(r) == "table" and r.vk == nil and (r.itemID or r.link) then
        local vk = V.Of(r)
        if vk then
          r.vk, given = vk, given + 1
        elseif vk == nil then
          waiting[r.itemID or U.ItemIDFromLink(r.link)] = true
        end
      end
    end
  end
  return given, waiting
end

V.TRIES = 5 -- logins a record's version is looked for before it counts as the item itself
V.DELAY = 20 -- seconds after login: Auctionator builds its suffix table and the client loads names meanwhile
V.RETRY = 30 -- seconds to a second look in the same session, for the names asked for

-- The pass while db.versionsPending (a migration, an import or a new record that couldn't tell): fills what it can,
-- asks the client for the item names it lacks and looks once more. It gives up after V.TRIES logins.
function V.Pass(db, again)
  if not db.versionsPending then return end
  local given, waiting = V.Backfill(db)
  if given > 0 then A.Data.Changed() end
  if next(waiting) == nil then
    db.versionsPending, db.versionsTries = nil, nil
    return
  end
  if again then
    db.versionsTries = (db.versionsTries or 0) + 1
    if db.versionsTries >= V.TRIES then db.versionsPending, db.versionsTries = nil, nil end
    return
  end
  if C_Item and C_Item.RequestLoadItemDataByID then
    for id in pairs(waiting) do pcall(C_Item.RequestLoadItemDataByID, id) end
  end
  if C_Timer and C_Timer.After then C_Timer.After(V.RETRY, function() V.Pass(db, true) end) end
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
