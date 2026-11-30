-- Data behind the AH side panel's two extras (UI/AHPanel.lua); no frames in here.
--   PH.Hint(db, item, now, home) -> nil (no sales in the last 90 days) or
--     { price (median recent sale unit price), n (sales used), low, high, home (market price or nil),
--       ratio (price / home or nil), sold, days (unit-days listed), rate (sold per unit-day, shrunk to the
--       prior), perDay, chance (P(sell within PH.TARGET_H hours) at the recent price), targetH,
--       conf = "high"|"medium"|"low"|"stale", lastSold }
--   Exposure model (docs/research-next.md, "Sale rate and sell chance"): a unit is exposed from its
--   posting until its sale; an expiry exposes it for the full duration; a cancel for the time it was
--   up and counts as no failure; units still open are exposed until now (at most the duration).
--   rate = (sold + k * prior) / (days + k) with k = PH.PRIOR_DAYS; prior = the all-item sale rate.
--   chance = 1 - (b / (b + T)) ^ a, a = sold + 0.5, b = days + k, T = target in days.
--   conf: stale = last sale more than 3 days ago, low = under 3 sales or under 2 h exposed, high = 10+
--   sales, medium otherwise.
-- PH.Undercuts(db, char, now, lowestFn) -> list of own auctions, undercut ones first:
--   { itemID, link, qty, unit, lowest, under (unit - lowest when undercut), status = "undercut"|
--     "lowest"|"unknown", left (seconds, nil when unknown), soon (left <= 2 h) }
--   Source: the own-auction snapshot db.owned[char] (sold entries skipped, time left aged by the
--   snapshot's age), else the character's open postings. lowestFn(itemID) -> copper or nil.
local A = AHLedger
local Q, M, IS = A.Query, A.Market, A.ItemStats
local PH = {}
A.PanelHints = PH

PH.TARGET_H = 24
PH.PRIOR_DAYS = 4
PH.DAYS = 90
PH.MAX_ROWS = 60
local SOLD_STATUS = 1 -- Enum.AuctionStatus.Sold

local function hoursOf(p) return Q.DURATION_HOURS[p.duration] or 24 end

-- Units sold per unit-day across every posting of the window (the shrink prior); nil without data.
local function globalPrior(db, startT, now)
  local sold, days = 0, 0
  local postings = Q.PostingList(db, startT)
  local soldBy = {}
  for _, s in ipairs(db.sales or {}) do
    if s.postingId and (s.t or 0) >= startT then soldBy[s.postingId] = (soldBy[s.postingId] or 0) + (s.qty or 0) end
  end
  for _, p in ipairs(postings) do
    if (p.t or 0) >= startT and p.qty then
      sold = sold + math.min(p.qty, soldBy[p.id] or 0)
      days = days + p.qty * math.min(hoursOf(p) * 3600, math.max(0, now - (p.t or now))) / 86400
    end
  end
  if days <= 0 or sold <= 0 then return nil end
  return sold / days
end

function PH.Hint(db, item, now, home)
  local startT = now - PH.DAYS * 86400
  local recs = M.ItemRecords(db, item, startT, item.name)
  if #recs.sales == 0 then return nil end
  local base = IS.Hint(db, item, now)
  if not base then return nil end
  local posts, byId = {}, {}
  for _, p in ipairs(Q.PostingList(db, startT)) do
    if (p.t or 0) >= startT and not Q.IsIgnored(p.char) and M.RecMatches(p, item, item.name) then
      posts[#posts + 1] = p; byId[p.id] = p
    end
  end
  local sold, days, soldQty = 0, 0, 0
  local lastSold = 0
  local closed = {} -- postingId -> units accounted for
  for _, s in ipairs(recs.sales) do
    local p = s.postingId and byId[s.postingId]
    local q = s.qty or 0
    soldQty = soldQty + q
    if (s.t or 0) > lastSold then lastSold = s.t end
    if p and s.t and s.t >= p.t then
      days = days + q * (s.t - p.t) / 86400
      closed[p.id] = (closed[p.id] or 0) + q
      sold = sold + q
    end
  end
  for _, f in ipairs(recs.failures) do
    local p = f.postingId and byId[f.postingId]
    local q = f.qty or 0
    if p then
      closed[p.id] = (closed[p.id] or 0) + q
      if f.kind == "cancelled" then
        days = days + q * math.max(0, (f.t or p.t) - p.t) / 86400
      else
        days = days + q * hoursOf(p) / 24
      end
    end
  end
  for _, p in ipairs(posts) do
    if p.state == "open" then
      local left = (p.remaining or p.qty or 0)
      days = days + left * math.min(hoursOf(p) * 3600, math.max(0, now - p.t)) / 86400
    end
  end
  local k = PH.PRIOR_DAYS
  local prior = IS.Cached("ph0", now, function() return globalPrior(db, startT, now) or false end) or 0
  local rate = (sold + k * prior) / (days + k)
  local T = PH.TARGET_H / 24
  local a, b = sold + 0.5, days + k
  local chance = 1 - (b / (b + T)) ^ a
  local conf
  if now - lastSold > 3 * 86400 then conf = "stale"
  elseif sold < 3 or days * 24 < 2 then conf = "low"
  elseif sold >= 10 then conf = "high"
  else conf = "medium" end
  local ratio = (home and home > 0) and base.price / home or nil
  return { price = base.price, n = base.n, low = base.low, high = base.high, home = home, ratio = ratio,
    sold = sold, days = days, rate = rate, perDay = rate, chance = chance, targetH = PH.TARGET_H,
    conf = conf, lastSold = lastSold }
end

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
        rows[#rows + 1] = { itemID = o.itemID, link = p and p.link, qty = qty, unit = unit, left = left }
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

function PH.Undercuts(db, char, now, lowestFn)
  local rows = ownedRows(db, char, now) or postingRows(db, char, now)
  for _, r in ipairs(rows) do
    local low = r.itemID and lowestFn and lowestFn(r.itemID) or nil
    r.lowest = low
    if r.unit and low then
      if low < r.unit then r.status, r.under = "undercut", r.unit - low else r.status = "lowest" end
    else
      r.status = "unknown"
    end
    r.soon = r.left ~= nil and r.left <= Q.SOON_SECONDS
  end
  local rank = { undercut = 1, lowest = 2, unknown = 3 }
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
