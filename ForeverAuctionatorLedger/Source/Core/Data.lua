-- Tiny callback hub: recorders call A.Data.Changed() after touching records,
-- views subscribe to refresh. Changed bumps D.version at once, the data version every query cache
-- (Query / Market / ItemStats indexes, see docs/design.md "Caching") is valid for, so a read right after a
-- change is fresh. The listeners run once on the next frame however many changes came in that frame (a loot
-- window of ten items is one refresh); without C_Timer (offline tests) they run at once.
local A = AHLedger
local D = {}
A.Data = D

local listeners = {}

D.version = 0

-- db.edits counts the changes to the save, so the login backup can keep a record list it did not compare when
-- nothing changed since its copy (Core/DB.lua, snapshot).
local function edited()
  local db = A.DB and A.DB.Get()
  if type(db) == "table" then db.edits = (tonumber(db.edits) or 0) + 1 end
end

-- fn() runs after the records change, at most once per frame. Caches key on D.version instead.
function D.Subscribe(fn) table.insert(listeners, fn) end

-- Drop every cache without telling the views (a bulk edit that calls Changed itself right after).
function D.Invalidate() D.version = D.version + 1; edited() end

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

-- Run the listeners now (the frame's coalesced call).
local pending = false
function D.Flush()
  pending = false
  for _, fn in ipairs(listeners) do
    local ok, err = pcall(fn)
    if not ok then A.Debug("view error: " .. tostring(err)) end
  end
end

function D.Changed()
  D.version = D.version + 1
  edited()
  if pending then return end
  if C_Timer and C_Timer.After then
    pending = true
    C_Timer.After(0, D.Flush)
  else
    D.Flush()
  end
end
