-- Pure query functions over AHLEDGER_DB tables: filters, totals, sorted rows.
-- No frames, no globals except date() so they can be tested offline.
local A = AHLedger
local Q = {}
A.Query = Q

Q.RANGES = {
  { key = "today", label = "Today" },
  { key = "7d", label = "7 days" },
  { key = "30d", label = "30 days" },
  { key = "all", label = "All time" },
}

-- Start timestamp (inclusive) for a range key, or nil for no lower bound.
function Q.RangeStart(range, now)
  if range == "today" then
    local d = date("*t", now)
    return now - (d.hour * 3600 + d.min * 60 + d.sec)
  elseif range == "7d" then return now - 7 * 86400
  elseif range == "30d" then return now - 30 * 86400 end
  return nil
end

-- Records of list within the range, for char (nil = all characters).
function Q.Filter(list, range, char, now)
  local start, out = Q.RangeStart(range, now), {}
  for _, r in ipairs(list or {}) do
    if (not start or (r.t or 0) >= start) and (not char or r.char == char) then
      out[#out + 1] = r
    end
  end
  return out
end

-- Sorted list of characters seen in any record.
function Q.Chars(db)
  local seen, out = {}, {}
  for _, list in ipairs({ db.sales or {}, db.purchases or {}, db.failures or {} }) do
    for _, r in ipairs(list) do
      if r.char and not seen[r.char] then seen[r.char] = true; out[#out + 1] = r.char end
    end
  end
  table.sort(out)
  return out
end

function Q.Totals(db, range, char, now)
  local T = { gross = 0, cut = 0, depositBack = 0, depositLost = 0, spent = 0,
    soldQty = 0, expiredQty = 0, cancelledQty = 0, soldCount = 0, expiredCount = 0,
    cancelledCount = 0, purchaseCount = 0 }
  for _, r in ipairs(Q.Filter(db.sales, range, char, now)) do
    T.gross = T.gross + (r.gross or 0)
    T.cut = T.cut + (r.cut or 0)
    T.depositBack = T.depositBack + (r.depositBack or 0)
    T.soldQty = T.soldQty + (r.qty or 0)
    T.soldCount = T.soldCount + 1
  end
  for _, r in ipairs(Q.Filter(db.failures, range, char, now)) do
    T.depositLost = T.depositLost + (r.depositLost or 0)
    if r.kind == "expired" then
      T.expiredQty = T.expiredQty + (r.qty or 0); T.expiredCount = T.expiredCount + 1
    elseif r.kind == "cancelled" then
      T.cancelledQty = T.cancelledQty + (r.qty or 0); T.cancelledCount = T.cancelledCount + 1
    end
  end
  for _, r in ipairs(Q.Filter(db.purchases, range, char, now)) do
    T.spent = T.spent + (r.price or 0)
    T.purchaseCount = T.purchaseCount + 1
  end
  T.netSales = T.gross - T.cut
  T.netCash = T.netSales - T.depositLost - T.spent
  local total = T.soldQty + T.expiredQty + T.cancelledQty
  T.saleRate = total > 0 and T.soldQty / total or nil
  return T
end

local function saleRow(r)
  local gross, qty = r.gross or 0, r.qty or 0
  return { id = r.id, t = r.t, itemName = r.itemName or "?", link = r.link, qty = qty,
    unit = qty > 0 and math.floor(gross / qty) or gross, gross = gross, cut = r.cut or 0,
    net = gross - (r.cut or 0), char = r.char or "" }
end
local function buyRow(r)
  return { id = r.id, t = r.t, itemName = r.itemName or "?", link = r.link, qty = r.qty or 0,
    unit = r.unit or 0, total = r.price or 0, seller = r.seller or "", char = r.char or "" }
end
local function failRow(r)
  return { id = r.id, t = r.t, itemName = r.itemName or "?", link = r.link, qty = r.qty or 0,
    kind = r.kind or "", depositLost = r.depositLost, char = r.char or "" }
end

local KINDS = { sales = { "sales", saleRow }, purchases = { "purchases", buyRow }, failures = { "failures", failRow } }

local function sortValue(v)
  if type(v) == "string" then return v:lower() end
  return v
end

-- Sort rows in place by key. Missing values go last; ties break newest first.
function Q.Sort(rows, key, asc)
  table.sort(rows, function(a, b)
    local x, y = sortValue(a[key]), sortValue(b[key])
    if x == nil or y == nil then
      if x ~= y then return x ~= nil end
    elseif x ~= y then
      if asc then return x < y else return x > y end
    end
    return (a.id or 0) > (b.id or 0)
  end)
  return rows
end

-- kind: "sales" | "purchases" | "failures". Returns display rows, sorted.
function Q.Rows(kind, db, range, char, sortKey, asc, now)
  local k = KINDS[kind]
  local rows = {}
  for _, r in ipairs(Q.Filter(db[k[1]], range, char, now)) do rows[#rows + 1] = k[2](r) end
  return Q.Sort(rows, sortKey or "t", asc)
end
