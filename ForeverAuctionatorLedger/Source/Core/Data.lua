-- Tiny callback hub: recorders call A.Data.Changed() after touching records,
-- views subscribe to refresh. Changed bumps D.version at once, the data version every query cache
-- (Query / Market / ItemStats indexes, see docs/design.md "Caching") is valid for, so a read right after a
-- change is fresh. The listeners run once on the next frame however many changes came in that frame (a loot
-- window of ten items is one refresh); without C_Timer (offline tests) they run at once.
-- D.tradeVersion moves with D.version except for a change that touches no trade record (OtherChanged: a loot
-- or other-gold record). The caches of the sales, purchases, failures and postings (and of what is read from
-- them) key on it, so a coin loot leaves them warm; a cache that also reads other gold, loot or sessions keys
-- on D.version.
local A = AHLedger
local D = {}
A.Data = D

local listeners = {}

D.version = 0
D.tradeVersion = 0

-- fn() runs after the records change, at most once per frame. Caches key on D.version instead.
function D.Subscribe(fn) table.insert(listeners, fn) end

-- Drop every cache without telling the views (a bulk edit that calls Changed itself right after).
function D.Invalidate() D.version = D.version + 1; D.tradeVersion = D.tradeVersion + 1 end

-- Per-db memo valid for one data version: D.Memo(db, key, build) returns build(db) computed once
-- until Changed / Invalidate runs or db.nextId moves (every new record takes an id). The result is
-- shared: callers treat it as read-only.
local memos = setmetatable({}, { __mode = "k" })
function D.Memo(db, key, build)
  local m = memos[db]
  local nid = db.nextId
  if not m or m.v ~= D.version or m.nid ~= nid then
    m = { v = D.version, nid = nid, vals = {} }
    memos[db] = m
  end
  local v = m.vals[key]
  if v == nil then v = build(db); m.vals[key] = v end
  return v
end

-- Like D.Memo for a value built from the trade records only: valid until D.tradeVersion moves, so a loot
-- or other-gold record (which takes an id and moves D.version) leaves it in place. A writer of a trade
-- record must call Changed or Invalidate, which move it; the record id is not consulted.
local tradeMemos = setmetatable({}, { __mode = "k" })
function D.TradeMemo(db, key, build)
  local m = tradeMemos[db]
  if not m or m.v ~= D.tradeVersion then
    m = { v = D.tradeVersion, vals = {} }
    tradeMemos[db] = m
  end
  local v = m.vals[key]
  if v == nil then v = build(db); m.vals[key] = v end
  return v
end

-- The value D.TradeMemo holds for key this trade version, or nil; builds nothing.
function D.TradePeek(db, key)
  local m = tradeMemos[db]
  return m and m.v == D.tradeVersion and m.vals[key] or nil
end

-- Run the listeners now (the frame's coalesced call).
local pending = false
function D.Flush()
  pending = false
  for _, fn in ipairs(listeners) do
    local ok, err = pcall(fn)
    if not ok then A.Debug("view error: " .. tostring(err)) end
  end
end

local function notify()
  if pending then return end
  if C_Timer and C_Timer.After then
    pending = true
    C_Timer.After(0, D.Flush)
  else
    D.Flush()
  end
end

-- Records or settings changed, any of them a trade record: every cache drops.
function D.Changed()
  D.version = D.version + 1
  D.tradeVersion = D.tradeVersion + 1
  notify()
end

-- A record that no trade cache reads changed (a loot or other-gold record): the trade caches stay warm, the
-- caches that read it (D.version) and the views refresh. Never for a sale, purchase, failure, posting, craft
-- or anything that edits one.
function D.OtherChanged()
  D.version = D.version + 1
  notify()
end
