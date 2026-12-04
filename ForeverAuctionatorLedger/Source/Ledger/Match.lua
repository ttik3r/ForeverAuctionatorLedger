-- Records sales and failures and ties them to open postings.
local A = AHLedger
local M = {}
A.Match = M

local NOTICE_WINDOW = 2 * 3600

local function postingName(p)
  if p.itemName then return p.itemName end
  if p.link then return A.Util.NameFromLink(p.link) end
  if p.itemID and C_Item and C_Item.GetItemNameByID then
    local ok, n = pcall(C_Item.GetItemNameByID, p.itemID)
    if ok then return n end
  end
end

-- Oldest open posting of the same item and character with enough remaining.
function M.FindOpen(itemName, char, qty)
  local best
  for _, p in pairs(A.DB.Get().postings) do
    if p.state == "open" and p.char == char and (p.remaining or 0) >= qty
       and postingName(p) == itemName then
      if not best or p.id < best.id then best = p end
    end
  end
  return best
end

-- t: when the units went (sale or mail time). A posting that runs out closes at t (endT).
local function consume(p, qty, doneState, t)
  p.remaining = p.remaining - qty
  if doneState == "sold" then p.soldQty = (p.soldQty or 0) + qty end
  if p.remaining <= 0 then
    p.remaining = 0
    p.state = doneState
    p.endT = t
  end
end

-- Takes qty from open postings of this item, oldest first. A commodity sale can
-- span several postings. Returns the first posting used and the deposit share
-- of the quantity taken (nil if no posting matched).
local function take(itemName, char, qty, doneState, t)
  local p = M.FindOpen(itemName, char, qty)
  local list = {}
  if p then
    list[1] = p
  else
    for _, q in pairs(A.DB.Get().postings) do
      if q.state == "open" and q.char == char and postingName(q) == itemName then
        list[#list + 1] = q
      end
    end
    table.sort(list, function(a, b) return a.id < b.id end)
  end
  local first, share, left = list[1], nil, qty
  for _, q in ipairs(list) do
    if left <= 0 then break end
    local n = math.min(left, q.remaining or 0)
    if n > 0 then
      if q.deposit and q.qty and q.qty > 0 then
        share = (share or 0) + q.deposit * n / q.qty
      end
      consume(q, n, doneState, t)
      left = left - n
    end
  end
  return first, share and A.Util.Round(share)
end

-- Closest unused "buyer found" chat notice within the window; removes it.
local function takeNotice(itemName, char, t)
  local list = A.DB.Get().soldNotices
  local bi, bd
  for i, n in ipairs(list) do
    if n.itemName == itemName and n.char == char then
      local d = math.abs(n.t - t)
      if d <= NOTICE_WINDOW and (not bd or d < bd) then bi, bd = i, d end
    end
  end
  if bi then return table.remove(list, bi).t end
end

-- info: itemName, itemID?, link?, qty, gross, cut, depositBack, buyer?, t (mail-derived)
function M.RecordSale(info)
  local db = A.DB.Get()
  local char = info.char or A.Util.Char()
  local t = takeNotice(info.itemName, char, info.t) or info.t
  local p = take(info.itemName, char, info.qty, "sold", t)
  local rec = {
    itemName = info.itemName, itemID = info.itemID or (p and p.itemID) or A.Purchase.IDForName(info.itemName),
    link = info.link or (p and p.link),
    qty = info.qty, gross = info.gross, cut = info.cut,
    depositBack = info.depositBack, buyer = info.buyer,
    postingId = p and p.id, char = char, house = p and p.house, t = t,
    ah = (p and p.ah) or A.Util.AHFromCut(info.gross, info.cut),
    moneyMismatch = info.moneyMismatch,
  }
  A.DB.Stamp(rec)
  table.insert(db.sales, rec)
  A.Debug("sale recorded: " .. tostring(rec.itemName) .. " x" .. tostring(rec.qty))
  A.Data.Changed()
  return rec
end

-- kind: "expired" | "cancelled". info: itemName, qty, t
function M.RecordFailure(kind, info)
  local db = A.DB.Get()
  local char = info.char or A.Util.Char()
  local p, lost = take(info.itemName, char, info.qty, kind, info.t)
  local rec = {
    itemName = info.itemName, itemID = (p and p.itemID) or A.Purchase.IDForName(info.itemName), link = p and p.link,
    qty = info.qty, kind = kind, depositLost = lost, fee = kind == "cancelled" and p and p.cancelFee or nil,
    postingId = p and p.id, char = char, house = p and p.house, t = info.t,
    ah = p and p.ah,
  }
  A.DB.Stamp(rec)
  table.insert(db.failures, rec)
  A.Data.Changed()
  return rec
end

-- An open posting whose duration + 30 days have passed can no longer produce mail (mail is kept
-- 30 days). It becomes state "lost": no longer on the AH, and an expiry record (lost = true,
-- outcome unknown) holds its deposit as lost, since the deposit only comes back on a sale.
-- Postings without a known duration are left alone. Returns how many were marked.
M.LOST_GRACE = 30 * 86400

function M.MarkLost(now)
  local db = A.DB.Get()
  local n = 0
  local DH = A.Query and A.Query.DURATION_HOURS or { [1] = 2, [2] = 8, [3] = 24 }
  for _, p in pairs(db.postings) do
    local hours = p.state == "open" and DH[p.duration]
    if hours and (p.t or 0) + hours * 3600 + M.LOST_GRACE <= now then
      local left = p.remaining or p.qty or 0
      local share = p.deposit and p.qty and p.qty > 0 and A.Util.Round(p.deposit * left / p.qty) or p.deposit
      p.state = "lost"
      p.endT = (p.t or 0) + hours * 3600
      local rec = {
        itemName = postingName(p), itemID = p.itemID, link = p.link, qty = left, kind = "expired",
        lost = true, depositLost = share, postingId = p.id, char = p.char, house = p.house, ah = p.ah,
        t = (p.t or 0) + hours * 3600,
      }
      A.DB.Stamp(rec)
      table.insert(db.failures, rec)
      n = n + 1
    end
  end
  if n > 0 then A.Data.Changed() end
  return n
end

A.OnReady(function() M.MarkLost(time()) end)
