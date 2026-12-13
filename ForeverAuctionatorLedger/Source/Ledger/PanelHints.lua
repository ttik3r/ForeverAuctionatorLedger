-- Data behind the AH side panel's Undercut tab (UI/AHPanel.lua); no frames in here. The post price hint above it
-- is ItemStats.Hint, the one the tooltip shows.
-- PH.Undercuts(db, char, now, verdictFn) -> list of own auctions, undercut ones first:
--   { auctionID, itemID, ilvl, suffix, link, qty, unit, buyout (the snapshot's, for the live check before a cancel), bid,
--     left (seconds, nil when unknown), soon (left <= 2 h),
--     status = "undercut"|"lowest"|"unchecked", under (unit - the cheapest other seller's), ahead (units cheaper
--     from other sellers), checked (when the scan saw them) }
--   Source: the own-auction snapshot db.owned[char] (sold entries skipped, time left aged by the
--   snapshot's age), else the character's open postings (never checked: no variant to search).
--   verdictFn(row) -> UndercutScan.Verdict's { status, under, ahead, t } or nil; default UndercutScan.Verdict.
local A = AHLedger
local Q = A.Query
local PH = {}
A.PanelHints = PH

PH.MAX_ROWS = 60
local SOLD_STATUS = 1 -- Enum.AuctionStatus.Sold

local function hoursOf(p) return Q.DURATION_HOURS[p.duration] or 24 end

local function ownedRows(db, char, now)
  local snap = db.owned and db.owned[char]
  if type(snap) ~= "table" or type(snap.list) ~= "table" then return nil end
  local openBy = {}
  for _, p in ipairs(Q.OpenPostings(db)) do
    if p.char == char and p.auctionID then openBy[p.auctionID] = p end
  end
  local rows, age = {}, math.max(0, now - (snap.t or now))
  for _, o in ipairs(snap.list) do
    if o.status ~= SOLD_STATUS and o.itemID then
      local qty = o.qty or 1
      local p = o.auctionID and openBy[o.auctionID]
      local unit = p and p.unit or (o.buyout and o.buyout > 0 and math.floor(o.buyout / math.max(1, qty))) or nil
      local left = o.timeLeftSeconds and (o.timeLeftSeconds - age) or nil
      if not (left and left <= 0) then
        rows[#rows + 1] = { auctionID = o.auctionID, itemID = o.itemID, ilvl = o.ilvl, suffix = o.suffix,
          link = p and p.link or o.link, qty = qty, unit = unit, buyout = o.buyout, bid = o.bid, left = left }
      end
    end
  end
  return rows
end

local function postingRows(db, char, now)
  local rows = {}
  for _, p in ipairs(Q.OpenPostings(db)) do
    if p.char == char and p.unit then
      local left = (p.t or 0) + hoursOf(p) * 3600 - now
      if left > 0 then
        rows[#rows + 1] = { itemID = p.itemID, link = p.link, qty = p.remaining or p.qty or 1, unit = p.unit, left = left }
      end
    end
  end
  return rows
end

function PH.Undercuts(db, char, now, verdictFn)
  verdictFn = verdictFn or A.UndercutScan.Verdict
  local rows = ownedRows(db, char, now) or postingRows(db, char, now)
  for _, r in ipairs(rows) do
    local v = r.ilvl and r.unit and verdictFn(r) or nil
    if v then
      r.status, r.under, r.ahead, r.checked = v.status, v.under, v.ahead, v.t
    else
      r.status = "unchecked"
    end
    r.soon = r.left ~= nil and r.left <= Q.SOON_SECONDS
  end
  local rank = { undercut = 1, lowest = 2, unchecked = 3 }
  table.sort(rows, function(a, b)
    if a.status ~= b.status then return rank[a.status] < rank[b.status] end
    if a.status == "undercut" and a.under ~= b.under then return a.under > b.under end
    local x, y = a.left or math.huge, b.left or math.huge
    if x ~= y then return x < y end
    return (a.itemID or 0) < (b.itemID or 0)
  end)
  while #rows > PH.MAX_ROWS do rows[#rows] = nil end
  return rows
end
