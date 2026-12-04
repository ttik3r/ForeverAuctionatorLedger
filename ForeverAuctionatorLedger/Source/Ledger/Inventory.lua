-- Per-character holdings and net worth. Pure Lua (offline tests); Recorder/Inventory.lua fills it.
-- Saved data stays small: counts by itemID only.
--   AHLEDGER_DB.inv[char]   = { bags = {[itemID]=n}, bank = {...}, mail = {...}, free = n (free general bag
--                             slots), t = { bags=, bank=, mail=, free= }, worth = parts of the last
--                             recorded value (see I.Value) plus t }
--   AHLEDGER_DB.worth[char] = { [unixDay] = copper }  value of those holdings (and of the open
--                             auctions) at Auctionator's price when it was last computed that day
-- Owned auctions are not stored: they come from the open postings the ledger already keeps.
local A = AHLedger
local I = {}
A.Inventory = I

I.LOCS = { "bags", "bank", "mail" }
I.LOC_LABEL = { bags = "bags", bank = "bank", mail = "mail", ah = "AH" }

-- Net worth categories by item class (GetItemInfoInstant classID); unknown classes are Other.
I.CATS = { "mat", "gear", "cons", "other" }
I.CAT_LABEL = { mat = "Materials", gear = "Gear", cons = "Consumables", other = "Other" }
local CAT_OF_CLASS = { [0] = "cons", [6] = "cons", [1] = "gear", [2] = "gear", [4] = "gear", [11] = "gear",
  [3] = "mat", [5] = "mat", [7] = "mat" }
function I.Category(classID) return CAT_OF_CLASS[classID] or "other" end

-- Inventory stamp: bumped when a snapshot's counts or free slots actually change (not when an identical
-- snapshot is taken again). Caches that read db.inv key on I.Stamp() next to the data version.
I.rev = 0
function I.Stamp() return I.rev end

local function same(a, b)
  if type(a) ~= "table" then return false end
  for id, n in pairs(a) do if b[id] ~= n then return false end end
  for id in pairs(b) do if a[id] == nil then return false end end
  return true
end

-- Replace one location's counts for a character ({[itemID] = n}, zero counts dropped).
function I.Set(db, char, loc, counts, t)
  if not (db and char and I.LOC_LABEL[loc] and loc ~= "ah") then return end
  db.inv = db.inv or {}
  local c = db.inv[char] or { t = {} }
  db.inv[char] = c
  c.t = c.t or {}
  local clean = {}
  for id, n in pairs(counts or {}) do
    if type(id) == "number" and type(n) == "number" and n > 0 then clean[id] = n end
  end
  if not same(c[loc], clean) then I.rev = I.rev + 1 end
  c[loc] = clean
  c.t[loc] = t
end

-- Free general bag slots of a character at time t (Recorder/Inventory.R.FreeSlots); the Plan's bag cap.
function I.SetFree(db, char, free, t)
  if not (db and char and type(free) == "number") then return end
  db.inv = db.inv or {}
  local c = db.inv[char] or { t = {} }
  db.inv[char] = c
  c.t = c.t or {}
  free = math.max(0, math.floor(free))
  if c.free ~= free then I.rev = I.rev + 1 end
  c.free, c.t.free = free, t
end

-- Units on the AH per character: { [char] = { [itemID] = n } } from open, unexpired postings.
function I.ListedByChar(db, now)
  local out = {}
  local Q = A.Query
  for _, p in ipairs(Q.OpenPostings(db)) do
    if p.char then
      local hours = Q.DURATION_HOURS[p.duration]
      if not (hours and (p.t or 0) + hours * 3600 <= now) then
        local id = p.itemID or A.Util.ItemIDFromLink(p.link)
        if id then
          local m = out[p.char] or {}
          out[p.char] = m
          m[id] = (m[id] or 0) + (p.remaining or p.qty or 0)
        end
      end
    end
  end
  return out
end

-- Who owns an item: { total, chars = { { char, bags, bank, mail, ah, total } } }, current character
-- first (cur), then the most units; ignored characters left out. Nil when nobody owns it.
function I.Owned(db, itemID, now, cur)
  if not itemID then return nil end
  local listed = I.ListedByChar(db, now)
  local names, seen = {}, {}
  for c in pairs(db.inv or {}) do names[#names + 1] = c; seen[c] = true end
  for c in pairs(listed) do if not seen[c] then names[#names + 1] = c end end
  local R = { total = 0, chars = {} }
  for _, c in ipairs(names) do
    if not A.Query.IsIgnored(c) then
      local inv = db.inv and db.inv[c] or {}
      local e = { char = c, bags = (inv.bags or {})[itemID] or 0, bank = (inv.bank or {})[itemID] or 0,
        mail = (inv.mail or {})[itemID] or 0, ah = (listed[c] or {})[itemID] or 0 }
      e.total = e.bags + e.bank + e.mail + e.ah
      if e.total > 0 then R.chars[#R.chars + 1] = e; R.total = R.total + e.total end
    end
  end
  if R.total == 0 then return nil end
  table.sort(R.chars, function(a, b)
    if (a.char == cur) ~= (b.char == cur) then return a.char == cur end
    if a.total ~= b.total then return a.total > b.total end
    return a.char < b.char
  end)
  return R
end

-- Value of one character's holdings: bags, bank, mail and open auctions at priceOf(itemID) (copper
-- or nil). classOf(itemID) -> classID (default StatsMore.ClassOf). Returns value, unpriced (items
-- without a price), parts = { bags, bank, mail, ah, mat, gear, cons, other } (copper per place and per
-- category; each set sums to value).
function I.Value(db, char, priceOf, now, classOf)
  classOf = classOf or (A.StatsMore and A.StatsMore.ClassOf) or function() return nil end
  local inv = db.inv and db.inv[char] or {}
  local listed = I.ListedByChar(db, now)[char] or {}
  local total, unpriced, cache = 0, 0, {}
  local parts = { bags = 0, bank = 0, mail = 0, ah = 0, mat = 0, gear = 0, cons = 0, other = 0 }
  local function add(id, n, loc)
    local p = cache[id]
    if p == nil then p = priceOf(id) or false; cache[id] = p end
    if p and p > 0 then
      local v = p * n
      total = total + v
      parts[loc] = parts[loc] + v
      local cat = I.Category(classOf(id))
      parts[cat] = parts[cat] + v
    else
      unpriced = unpriced + 1
    end
  end
  for _, loc in ipairs(I.LOCS) do
    for id, n in pairs(inv[loc] or {}) do add(id, n, loc) end
  end
  for id, n in pairs(listed) do add(id, n, "ah") end
  return total, unpriced, parts
end

-- Store a value for the day (the last of the day wins). parts (I.Value) and unpriced are kept as
-- db.inv[char].worth, the breakdown of the latest value.
function I.RecordWorth(db, char, value, t, parts, unpriced)
  if not (db and char and type(value) == "number") then return end
  db.worth = db.worth or {}
  db.worth[char] = db.worth[char] or {}
  db.worth[char][math.floor(t / 86400)] = math.floor(value)
  if type(parts) == "table" then
    db.inv = db.inv or {}
    db.inv[char] = db.inv[char] or { t = {} }
    local w = { t = t, unpriced = unpriced or 0 }
    for k, v in pairs(parts) do w[k] = math.floor(v) end
    db.inv[char].worth = w
  end
end

-- Short name for lists: "Aldric" when every character is on one realm, else "Aldric-Realm".
function I.ShortName(char, allChars)
  local name, realm = char:match("^(.-)%-(.+)$")
  if not name then return char end
  for _, c in ipairs(allChars or {}) do
    local r = c:match("%-(.+)$")
    if r and r ~= realm then return char end
  end
  return name
end
