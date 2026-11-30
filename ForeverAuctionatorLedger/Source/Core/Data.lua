-- Tiny callback hub: recorders call A.Data.Changed() after touching records,
-- views subscribe to refresh. Changed also bumps D.version, the data version every query cache
-- (Query / Market / ItemStats indexes, see docs/design.md "Caching") is valid for.
local A = AHLedger
local D = {}
A.Data = D

local listeners = {}

D.version = 0

function D.Subscribe(fn) table.insert(listeners, fn) end

-- Drop every cache without telling the views (a bulk edit that calls Changed itself right after).
function D.Invalidate() D.version = D.version + 1 end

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

function D.Changed()
  D.version = D.version + 1
  for _, fn in ipairs(listeners) do
    local ok, err = pcall(fn)
    if not ok and A.debug then print("|cffff5555AHLedger view error:|r " .. tostring(err)) end
  end
end
