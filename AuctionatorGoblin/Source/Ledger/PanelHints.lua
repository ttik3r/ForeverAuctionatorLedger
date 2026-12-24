-- Data behind the AH side panel's Undercut tab (UI/AHPanel.lua); no frames in here. The post price hint above it
-- is ItemStats.Hint, the one the tooltip shows.
-- PH.Undercuts(db, char, now, verdictFn) -> list of own auctions, undercut ones first:
--   { auctionID, itemID, ilvl, suffix, link, qty, unit, buyout (the snapshot's, for the live check before a cancel), bid,
--     left (seconds, nil when unknown), soon (left <= 2 h),
--     status = "undercut"|"matched"|"lowest"|"unchecked", under (unit - the cheapest other seller's), ahead (units
--     cheaper from other sellers), tied (matched: their units at the same unit price), cheapest (their unit price),
--     checked (when the scan saw them);
--     an undercut row also has depositLost (copper a cancel loses: the posting's recorded deposit, else estimated from
--     the learned rate or the formula; nil when neither is known), depositSource ("recorded"|"estimated") and advice
--     (PH.Advise's result: nil while the item has no sell chance, price or deposit to judge by) }
--   Source: the own-auction snapshot db.owned[char] (sold entries skipped, time left aged by the
--   snapshot's age), else the character's open postings (never checked: no variant to search).
--   verdictFn(row) -> UndercutScan.Verdict's { status, under, ahead, tied, t } or nil; default UndercutScan.Verdict.
local A = AGB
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
        local row = { auctionID = o.auctionID, itemID = o.itemID, ilvl = o.ilvl, suffix = o.suffix,
          link = p and p.link or o.link, qty = qty, unit = unit, buyout = o.buyout, bid = o.bid, left = left }
        if p then
          row.duration = p.duration
          -- the posting's deposit, for the units still on the auction (a part sold: the rest's share)
          if type(p.deposit) == "number" and p.deposit >= 0 and (p.qty or 0) > 0 then
            row.recorded = p.deposit * math.min(qty, p.qty) / p.qty
          end
        end
        rows[#rows + 1] = row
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

-- ## Cancel advice (AGB-564) ---------------------------------------------------------------------------------------
-- Is cancelling an undercut auction and posting it again at the new lowest worth it? A cancel loses the deposit paid
-- for the auction, and the new post pays another; the repost has to earn more than leaving the auction up by more
-- than both deposits. The sell chance c of a unit posted first in the queue (SellChance, 24 h) is the one number
-- both ways are judged by: reposted at one copper under the cheapest, a 24 h post is first in the queue and each of
-- its units sells with chance c. Left up, the auction waits behind the `ahead` cheaper units (counted in auctions of
-- its own size, ceil(ahead / qty), so a stack and a single unit read alike) for what is left of its time, at most
-- 24 h: its units sell when the market has taken more than that many units, which at m = -ln(1 - c) units a day (c at most
-- MAX_CHANCE) is a Poisson tail. Units unsold at the horizon are worth nothing (DealMath.EV's reading); the deposits
-- come back with a sale, but the rule counts both in full, so a close call stays up.
PH.MAX_CHANCE = 0.999

-- P(Poisson(m) >= k): the chance that k units or more are taken.
local function tail(m, k)
  if m <= 0 then return 0 end
  local pmf = math.exp(-m) -- P(N = j)
  local cdf = pmf
  for j = 1, k - 1 do
    if j > m and pmf < 1e-15 then break end -- the rest of the sum is out of reach
    pmf = pmf * m / j
    cdf = cdf + pmf
  end
  return math.max(0, 1 - cdf)
end

local function netOf(unit, cut) return unit - math.floor(unit * cut) end

-- inp: { unit (copper per unit now), qty, ahead (units cheaper from other sellers), cheapest (their unit price), cut
-- (fraction), chance (0-1: nil while unknown or only a prior), left (seconds on the auction; nil = a full 24 h),
-- depositLost (copper a cancel loses), newDeposit (copper the repost pays) }. Returns nil when any of it is unknown, else
-- { action = "repost" | "leave", gain (copper the repost is expected to earn over leaving it up, deposits aside), cost
-- (depositLost + newDeposit), depositLost, newDeposit, newUnit (the repost's unit price), stay, repost (expected net
-- of the cut of each way), soldStay, soldRepost (expected units) }. Repost only when gain > cost.
function PH.Advise(inp)
  local unit, cheapest, chance = inp.unit, inp.cheapest, inp.chance
  local qty = inp.qty or 1
  if not (type(unit) == "number" and unit > 0 and type(cheapest) == "number" and cheapest >= 1
    and type(chance) == "number" and type(inp.depositLost) == "number" and type(inp.newDeposit) == "number"
    and type(inp.cut) == "number" and qty >= 1) then return nil end
  local newUnit = cheapest - A.DealMath.UNDERCUT
  if newUnit < 1 then return nil end
  local m = -math.log(1 - math.max(0, math.min(PH.MAX_CHANCE, chance)))
  local hours = math.min(24, inp.left and inp.left / 3600 or 24)
  local soldStay = qty * tail(m * hours / 24, math.ceil((inp.ahead or 0) / qty) + 1)
  local soldRepost = qty * tail(m, 1)
  local stay, repost = soldStay * netOf(unit, inp.cut), soldRepost * netOf(newUnit, inp.cut)
  local gain, cost = repost - stay, inp.depositLost + inp.newDeposit
  return { action = gain > cost and "repost" or "leave", gain = gain, cost = cost, depositLost = inp.depositLost,
    newDeposit = inp.newDeposit, newUnit = newUnit, stay = stay, repost = repost, soldStay = soldStay, soldRepost = soldRepost }
end

-- Shared by the undercut rows of one pass: the AH, its cut, the learned deposits and the sell chance build.
local function adviceContext(db, now)
  local U = A.Util
  local ah = U.AH()
  return { db = db, now = now, ah = ah, cut = U.Cut(ah), learned = A.Verdict.LearnedDeposits(db.postings),
    build = A.SellChance.Build(db, now, ah) }
end

-- Adds depositLost, depositSource and advice to an undercut row.
local function annotate(r, ctx)
  local V, SC, U, H = A.Verdict, A.SellChance, A.Util, A.History
  local id, qty = r.itemID, r.qty or 1
  local vendor = H and H.VendorPrice and H.VendorPrice(id, r.link) or nil
  if r.recorded then
    r.depositLost, r.depositSource = U.Round(r.recorded), "recorded"
  else
    local per = V.Deposit(ctx.learned[id], vendor, r.duration or SC.HORIZON_DURATION, ctx.ah, qty)
    if per then r.depositLost, r.depositSource = U.Round(per * qty), "estimated" end
  end
  local newDeposit
  local game = U.GameDeposit(id, SC.HORIZON_DURATION)
  local per = game or V.Deposit(ctx.learned[id], vendor, SC.HORIZON_DURATION, ctx.ah, qty)
  if per then newDeposit = U.Round(per * qty) end
  local key = H and H.DBKeyForItem and H.DBKeyForItem(r.link or id)
  local c = SC.Chance(id, { db = ctx.db, now = ctx.now, build = ctx.build, ah = ctx.ah,
    vk = type(key) == "string" and key:sub(1, 3) == "gr:" and key or nil })
  r.advice = PH.Advise({ unit = r.unit, qty = qty, ahead = r.ahead, cheapest = r.cheapest, cut = ctx.cut,
    chance = not c.noData and c.chance or nil, left = r.left, depositLost = r.depositLost, newDeposit = newDeposit })
end

function PH.Undercuts(db, char, now, verdictFn)
  verdictFn = verdictFn or A.UndercutScan.Verdict
  local rows = ownedRows(db, char, now) or postingRows(db, char, now)
  local ctx
  for _, r in ipairs(rows) do
    local v = r.ilvl and r.unit and verdictFn(r) or nil
    if v then
      r.status, r.under, r.ahead, r.tied, r.cheapest, r.checked = v.status, v.under, v.ahead, v.tied, v.cheapest, v.t
    else
      r.status = "unchecked"
    end
    r.soon = r.left ~= nil and r.left <= Q.SOON_SECONDS
    if r.status == "undercut" and r.auctionID then
      ctx = ctx or adviceContext(db, now)
      annotate(r, ctx)
    end
  end
  local rank = { undercut = 1, matched = 2, lowest = 3, unchecked = 4 }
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
