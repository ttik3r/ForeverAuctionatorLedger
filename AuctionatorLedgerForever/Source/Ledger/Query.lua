-- Pure query functions over AHLEDGER_DB tables: filters, totals, sorted rows.
-- No frames, no globals except date() so they can be tested offline.
local A = AHLedger
local Q = {}
A.Query = Q

Q.RANGES = {
  { key = "today", label = "Today" },
  { key = "7d", label = "Last week" },
  { key = "30d", label = "Last month" },
  { key = "90d", label = "Last 3 months" },
  { key = "all", label = "All time" },
}

-- Start timestamp (inclusive) for a range key, or nil for no lower bound.
function Q.RangeStart(range, now)
  if range == "today" then
    local d = date("*t", now)
    return now - (d.hour * 3600 + d.min * 60 + d.sec)
  elseif range == "7d" then return now - 7 * 86400
  elseif range == "30d" then return now - 30 * 86400
  elseif range == "90d" then return now - 90 * 86400 end
  return nil
end

-- Characters hidden from totals and lists (settings.ignoredChars = { [char] = true }).
function Q.IsIgnored(char)
  local db = A.DB and A.DB.ready and A.DB.Get()
  local ig = db and db.settings and db.settings.ignoredChars
  return ig ~= nil and char ~= nil and ig[char] == true
end

-- Ignore (on = true) or stop ignoring a character in settings.ignoredChars.
function Q.SetIgnored(settings, char, on)
  settings.ignoredChars = settings.ignoredChars or {}
  settings.ignoredChars[char] = on and true or nil
end

-- extra (optional): { search = "text", house = "Realm-Faction" }.
local function matches(r, extra)
  if not extra then return true end
  if extra.house and r.house ~= extra.house then return false end
  if extra.search and extra.search ~= "" then
    if not (r.itemName or ""):lower():find(extra.search:lower(), 1, true) then return false end
  end
  return true
end

-- Records of list within the range, for char (nil = all characters).
function Q.Filter(list, range, char, now, extra)
  local start, out = Q.RangeStart(range, now), {}
  for _, r in ipairs(list or {}) do
    if (not start or (r.t or 0) >= start) and (not char or r.char == char) and (char or not Q.IsIgnored(r.char))
      and matches(r, extra) then
      out[#out + 1] = r
    end
  end
  return out
end

-- Postings as a list (db.postings is keyed by id). Unconfirmed "pending" ones
-- are left out: they were never created on the AH.
function Q.PostingList(db)
  local out = {}
  for _, p in pairs(db.postings or {}) do
    if p.state ~= "pending" then out[#out + 1] = p end
  end
  table.sort(out, function(a, b) return (a.id or 0) < (b.id or 0) end)
  return out
end

-- Sorted list of auction houses (realm-faction) seen in any record.
function Q.Houses(db)
  local seen, out = {}, {}
  for _, list in ipairs({ db.sales or {}, db.purchases or {}, db.failures or {}, Q.PostingList(db) }) do
    for _, r in ipairs(list) do
      if r.house and not seen[r.house] then seen[r.house] = true; out[#out + 1] = r.house end
    end
  end
  table.sort(out)
  return out
end

-- Sorted list of characters seen in any record.
function Q.Chars(db)
  local seen, out = {}, {}
  for _, list in ipairs({ db.sales or {}, db.purchases or {}, db.failures or {}, Q.PostingList(db) }) do
    for _, r in ipairs(list) do
      if r.char and not seen[r.char] then seen[r.char] = true; out[#out + 1] = r.char end
    end
  end
  table.sort(out)
  return out
end

-- Cash flow definitions (net = real AH cash flow):
--   In  = gross sales + deposits refunded
--   Out = AH cut + deposits paid when posting + purchases
-- Deposits lost on expiry/cancel are NOT a separate outflow: they are part of
-- the deposits paid (the refund never came back). They are reported as
-- informational numbers only (depositLostExpired / depositLostCancelled) and
-- must never be added to Out.
function Q.Totals(db, range, char, now, extra)
  local T = { gross = 0, cut = 0, depositBack = 0, depositLost = 0, depositPaid = 0, spent = 0,
    depositLostExpired = 0, depositLostCancelled = 0,
    soldQty = 0, expiredQty = 0, cancelledQty = 0, soldCount = 0, expiredCount = 0,
    cancelledCount = 0, purchaseCount = 0, postCount = 0 }
  for _, r in ipairs(Q.Filter(db.sales, range, char, now, extra)) do
    T.gross = T.gross + (r.gross or 0)
    T.cut = T.cut + (r.cut or 0)
    T.depositBack = T.depositBack + (r.depositBack or 0)
    T.soldQty = T.soldQty + (r.qty or 0)
    T.soldCount = T.soldCount + 1
  end
  for _, r in ipairs(Q.Filter(Q.PostingList(db), range, char, now, extra)) do
    T.depositPaid = T.depositPaid + (r.deposit or 0)
    T.postCount = T.postCount + 1
  end
  for _, r in ipairs(Q.Filter(db.failures, range, char, now, extra)) do
    local lost = r.depositLost or 0
    T.depositLost = T.depositLost + lost
    if r.kind == "expired" then
      T.expiredQty = T.expiredQty + (r.qty or 0); T.expiredCount = T.expiredCount + 1
      T.depositLostExpired = T.depositLostExpired + lost
    elseif r.kind == "cancelled" then
      T.cancelledQty = T.cancelledQty + (r.qty or 0); T.cancelledCount = T.cancelledCount + 1
      T.depositLostCancelled = T.depositLostCancelled + lost
    end
  end
  for _, r in ipairs(Q.Filter(db.purchases, range, char, now, extra)) do
    T.spent = T.spent + (r.price or 0)
    T.purchaseCount = T.purchaseCount + 1
  end
  T.netSales = T.gross - T.cut
  T.netCash = T.netSales - T.depositLost - T.spent
  T.inflow = T.gross + T.depositBack
  T.outflow = T.cut + T.depositPaid + T.spent
  T.net = T.inflow - T.outflow
  local total = T.soldQty + T.expiredQty + T.cancelledQty
  T.saleRate = total > 0 and T.soldQty / total or nil
  return T
end

-- Summary rows for the "By Type" tab. Rows with muted = true are informational
-- (already inside "Deposits paid on posts") and excluded from In/Out sums.
function Q.SummaryByType(db, range, char, now, extra)
  local T = Q.Totals(db, range, char, now, extra)
  return {
    { name = "Sales", inn = T.gross },
    { name = "AH cut", out = T.cut },
    { name = "Deposits refunded", inn = T.depositBack },
    { name = "Deposits paid on posts", out = T.depositPaid },
    { name = "Deposits lost on expiry (included above)", out = T.depositLostExpired, muted = true },
    { name = "Deposits lost on cancel (included above)", out = T.depositLostCancelled, muted = true },
    { name = "Purchases", out = T.spent },
  }, T
end

-- mode: "char" | "day" | "month". One row per bucket with inn/out (same
-- definitions as Totals). Chars sorted by name, days and months newest first.
function Q.Breakdown(db, range, char, now, extra, mode)
  local function keyOf(r)
    if mode == "char" then return r.char or "?" end
    return date(mode == "day" and "%Y-%m-%d" or "%Y-%m", r.t or 0)
  end
  local buckets, order = {}, {}
  local function add(r, inn, out)
    local k = keyOf(r)
    local b = buckets[k]
    if not b then b = { name = k, inn = 0, out = 0 }; buckets[k] = b; order[#order + 1] = b end
    b.inn = b.inn + inn; b.out = b.out + out
  end
  for _, r in ipairs(Q.Filter(db.sales, range, char, now, extra)) do
    add(r, (r.gross or 0) + (r.depositBack or 0), r.cut or 0)
  end
  for _, r in ipairs(Q.Filter(Q.PostingList(db), range, char, now, extra)) do add(r, 0, r.deposit or 0) end
  for _, r in ipairs(Q.Filter(db.purchases, range, char, now, extra)) do add(r, 0, r.price or 0) end
  table.sort(order, function(a, b)
    if mode == "char" then return a.name:lower() < b.name:lower() end
    return a.name > b.name
  end)
  return order
end

-- Per-item aggregate rows (one per item name).
function Q.Items(db, range, char, now, extra, sortKey, asc)
  local by, rows = {}, {}
  local function get(r)
    local name = r.itemName or "?"
    local it = by[name]
    if not it then
      it = { itemName = name, link = r.link, soldQty = 0, gross = 0, cut = 0, depositLost = 0,
        expiredQty = 0, cancelledQty = 0, boughtQty = 0, spent = 0 }
      by[name] = it; rows[#rows + 1] = it
    end
    it.link = it.link or r.link
    return it
  end
  for _, r in ipairs(Q.Filter(db.sales, range, char, now, extra)) do
    local it = get(r)
    it.soldQty = it.soldQty + (r.qty or 0); it.gross = it.gross + (r.gross or 0); it.cut = it.cut + (r.cut or 0)
  end
  for _, r in ipairs(Q.Filter(db.failures, range, char, now, extra)) do
    local it = get(r)
    it.depositLost = it.depositLost + (r.depositLost or 0)
    if r.kind == "expired" then it.expiredQty = it.expiredQty + (r.qty or 0)
    elseif r.kind == "cancelled" then it.cancelledQty = it.cancelledQty + (r.qty or 0) end
  end
  for _, r in ipairs(Q.Filter(db.purchases, range, char, now, extra)) do
    local it = get(r)
    it.boughtQty = it.boughtQty + (r.qty or 0); it.spent = it.spent + (r.price or 0)
  end
  for _, it in ipairs(rows) do
    it.avgPrice = it.soldQty > 0 and math.floor(it.gross / it.soldQty) or nil
    it.net = it.gross - it.cut - it.depositLost
    local total = it.soldQty + it.expiredQty + it.cancelledQty
    it.saleRate = total > 0 and it.soldQty / total or nil
    it.avgBuy = it.boughtQty > 0 and math.floor(it.spent / it.boughtQty) or nil
  end
  return Q.Sort(rows, sortKey or "net", asc)
end

-- CSV text from a header array and an array of value arrays.
function Q.CSV(headers, lines)
  local function cell(v)
    v = v == nil and "" or tostring(v)
    if v:find('[,"\n]') then v = '"' .. v:gsub('"', '""') .. '"' end
    return v
  end
  local out = {}
  for _, line in ipairs({ headers, unpack(lines) }) do
    local cells = {}
    for i = 1, #headers do cells[i] = cell(line[i]) end
    out[#out + 1] = table.concat(cells, ",")
  end
  return table.concat(out, "\n")
end

local function saleRow(r)
  local gross, qty = r.gross or 0, r.qty or 0
  return { id = r.id, t = r.t, itemName = r.itemName or "?", link = r.link, qty = qty,
    unit = qty > 0 and math.floor(gross / qty) or gross, gross = gross, cut = r.cut or 0,
    net = gross - (r.cut or 0), buyer = r.buyer, char = r.char or "" }
end
local function buyRow(r)
  return { id = r.id, t = r.t, itemName = r.itemName or "?", link = r.link, qty = r.qty or 0,
    unit = r.unit or 0, total = r.price or 0, seller = r.seller or "", char = r.char or "" }
end
local function postRow(r)
  return { id = r.id, t = r.t, itemName = r.itemName or "?", link = r.link, qty = r.qty or 0,
    unit = r.unit or 0, deposit = r.deposit or 0, state = r.state or "", char = r.char or "" }
end
local function failRow(r)
  return { id = r.id, t = r.t, itemName = r.itemName or "?", link = r.link, qty = r.qty or 0,
    kind = r.kind or "", depositLost = r.depositLost, char = r.char or "" }
end

local KINDS = { sales = { "sales", saleRow }, purchases = { "purchases", buyRow },
  failures = { "failures", failRow }, postings = { "postings", postRow } }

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

-- kind: "sales" | "purchases" | "failures" | "postings". Returns display rows, sorted.
function Q.Rows(kind, db, range, char, sortKey, asc, now, extra)
  local k = KINDS[kind]
  local rows = {}
  local source = kind == "postings" and Q.PostingList(db) or db[k[1]]
  for _, r in ipairs(Q.Filter(source, range, char, now, extra)) do rows[#rows + 1] = k[2](r) end
  return Q.Sort(rows, sortKey or "t", asc)
end
