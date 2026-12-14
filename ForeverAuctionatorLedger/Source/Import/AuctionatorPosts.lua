-- Imports Auctionator's own posting history (AUCTIONATOR_POSTING_HISTORY) so someone who installs
-- the Ledger later still gets past data. The variable is read only through History.PostingHistory.
--   AUCTIONATOR_POSTING_HISTORY = { [itemKey] = { { price = unit copper, quantity, time }, ... } }
-- It holds only what the player posted: no sales, purchases, expiries, cancels, cut or deposits,
-- and it is account-wide. Each post becomes a posting record with imported = "auctionator" and
-- state = "imported". Such a post has NO known outcome, so Query.PostingList leaves it out of
-- everything that measures outcomes (see Q.NoOutcome); only price history and post hints read it.
-- Item keys: a plain item id ("1210"), or a group key ("gr:1234:of the Boar", "g:1234", "i:1234",
-- "item:1234"): the leading item id is used. Anything else (pets, unreadable keys) is unusable.
-- Pure mapping (offline tests) + applying through the Journalator importer's batch writer, so
-- the import shares dedupe keys and the undo log.
local A = AHLedger
local L = A.L
local J = A.JImport
local P = {}
A.AuctionatorPosts = P

P.CHAR = "Auctionator (account)" -- the history is not per character
P.HOUSE = "Unknown"
local OWN_WINDOW = 60 -- seconds: a post we recorded ourselves counts as the same post

-- Item id from an Auctionator item key, or nil.
function P.ParseKey(k)
  if type(k) == "number" then return k > 0 and math.floor(k) or nil end
  if type(k) ~= "string" then return nil end
  local id = k:match("^(%d+)$") or k:match("^[gG][rR]?:(%d+)") or k:match("^[iI]:(%d+)") or k:match("^[iI][tT][eE][mM]:(%d+)")
  id = id and tonumber(id)
  return id and id > 0 and id or nil
end

local function itemName(id)
  if not (id and C_Item and C_Item.GetItemNameByID) then return nil end
  local ok, n = pcall(C_Item.GetItemNameByID, id)
  if ok and type(n) == "string" and n ~= "" then return n end
  if C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
  return nil
end

-- Our own postings (not imported by this importer), by item id, each absorbing one post.
local function ownIndex(db)
  db = A.Archive.View(db, nil)
  local idx = {}
  for _, r in pairs(A.Archive.Postings(db) or {}) do
    if r.state ~= "pending" and r.imported ~= "auctionator" and r.itemID then
      local l = idx[r.itemID]
      if not l then l = {}; idx[r.itemID] = l end
      l[#l + 1] = { r = r }
    end
  end
  return idx
end

local function claimOwn(idx, id, t, qty, unit)
  for _, e in ipairs(idx[id] or {}) do
    local r = e.r
    -- an item post of several recorded on 0.1.0 has unit = buyout / qty, so it misses its entry here (a duplicate post)
    if not e.used and r.qty == qty and r.unit == unit and math.abs((r.t or 0) - t) <= OWN_WINDOW then
      e.used = true
      return true
    end
  end
  return false
end

-- history: the AUCTIONATOR_POSTING_HISTORY table. Returns plan { postings = {...time ascending},
-- sales = {}, purchases = {}, failures = {}, stats = { postings, dup, native, invalid } }.
-- Does not touch the database.
function P.Map(history)
  local db = A.DB.Get()
  local known = db.importedKeys or {}
  local own = ownIndex(db)
  local stats = { postings = 0, dup = 0, native = 0, invalid = 0 }
  local out = { postings = {}, sales = {}, purchases = {}, failures = {}, stats = stats }
  local seen = {}
  local keys = {}
  for k in pairs(type(history) == "table" and history or {}) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  for _, k in ipairs(keys) do
    local list = history[k]
    local id = P.ParseKey(k)
    if type(list) ~= "table" then
      -- not a posts list (a version marker or the like): not a post, not counted
    elseif not id then
      stats.invalid = stats.invalid + #list
    else
      local name = itemName(id)
      local occ = {}
      for _, e in ipairs(list) do
        local t, qty, unit = type(e) == "table" and e.time, type(e) == "table" and e.quantity, type(e) == "table" and e.price
        if not (type(t) == "number" and t > 0 and type(qty) == "number" and qty > 0 and type(unit) == "number" and unit >= 0) then
          stats.invalid = stats.invalid + 1
        else
          local base = table.concat({ "ahp", tostring(k), t, qty, unit }, "|")
          occ[base] = (occ[base] or 0) + 1
          local key = J.Hash(base .. "#" .. occ[base])
          if known[key] or seen[key] then
            stats.dup = stats.dup + 1
          elseif claimOwn(own, id, t, qty, unit) then
            seen[key] = true
            stats.native = stats.native + 1
          else
            seen[key] = true
            out.postings[#out.postings + 1] = {
              itemID = id, itemName = name, qty = qty, unit = unit, state = "imported", remaining = 0,
              char = P.CHAR, house = P.HOUSE, t = t, src = "auctionator", imported = "auctionator", key = key,
            }
            stats.postings = stats.postings + 1
          end
        end
      end
    end
  end
  table.sort(out.postings, function(a, b)
    if a.t ~= b.t then return a.t < b.t end
    return a.key < b.key
  end)
  return out
end

local function summary(st)
  return L["Auctionator posting history import done: %d postings added, %d already present, %d unusable."]:format(
    st.postings, st.dup + st.native, st.invalid)
end

-- Returns true, or false and a reason for the player.
function P.Available()
  if not A.History.PostingHistory() then
    return false, L["Auctionator's posting history is not available. Enable Auctionator for this character and /reload."]
  end
  if not A.DB.ready then return false, L["Forever Auctionator Ledger is not ready yet."] end
  return true
end

-- Maps history (default: Auctionator's table) and applies it. done(stats) afterwards.
function P.Import(history, done)
  local plan = P.Map(history)
  J.Apply(plan, function(ok)
    if ok ~= false then A.Print(summary(plan.stats)) end
    if done then done(ok ~= false and plan.stats or nil) end
  end, "auctionator")
end

-- Entry point for the Settings button, /fal import auctionator and setup. done(stats) afterwards; done(nil) when it
-- did not run (the reason is in chat).
function P.Run(done)
  local function refuse(why)
    A.Print(why)
    if done then done(nil) end
  end
  if P.running then return refuse(L["Auctionator import is already running."]) end
  local ok, why = P.Available()
  if not ok then return refuse(why) end
  P.running = true
  P.Import(A.History.PostingHistory(), function(stats)
    P.running = false
    A.Data.Changed()
    if done then done(stats) end
  end)
end
