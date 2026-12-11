-- Per-character holdings and net worth. Pure Lua (offline tests); Recorder/Inventory.lua fills it.
-- Saved data stays small: counts by itemID, and version keys only for gear that has a version of its own.
--   AHLEDGER_DB.inv[char]   = { bags = {[itemID]=n}, bank = {...}, mail = {...}, free = n (free general bag
--                             slots), t = { bags=, bank=, mail=, free= }, worth = parts of the last
--                             recorded value (see I.Value) plus t and unpriced (items without a price),
--                             versions = { bags = {[itemID] = {[versionKey] = n}}, bank =, mail = } (FAL-358:
--                             units of random-suffix gear by History.VersionKey; a location without any is absent,
--                             and snapshots from before it have none) }
--   AHLEDGER_DB.worth[char] = { [unixDay] = copper }  value of those holdings (and of the open
--                             auctions) after the AH cut (Market.HeldValue) when last computed that day
-- Owned auctions are not stored: they come from the open postings the ledger already keeps.
local A = AHLedger
local L = A.L
local I = {}
A.Inventory = I

I.LOCS = { "bags", "bank", "mail" }
I.LOC_LABEL = { bags = L["bags"], bank = L["bank"], mail = L["mail"], ah = L["AH"] }

-- Net worth categories by item class (GetItemInfoInstant classID); unknown classes are Other.
I.CATS = { "mat", "gear", "cons", "other" }
I.CAT_LABEL = { mat = L["Materials"], gear = L["Gear"], cons = L["Consumables"], other = L["Other"] }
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

local function sameVersions(a, b)
  if a == nil or b == nil then return a == b end
  for id, v in pairs(a) do if not same(b[id], v) then return false end end
  for id in pairs(b) do if a[id] == nil then return false end end
  return true
end

-- Replace one location's counts for a character ({[itemID] = n}, zero counts dropped). versions ({[itemID] =
-- {[versionKey] = n}}, Recorder/Inventory.R.Count) replaces that location's versions; nil or empty clears them.
function I.Set(db, char, loc, counts, t, versions)
  if not (db and char and I.LOC_LABEL[loc] and loc ~= "ah") then return end
  db.inv = db.inv or {}
  local c = db.inv[char] or { t = {} }
  db.inv[char] = c
  c.t = c.t or {}
  local clean = {}
  for id, n in pairs(counts or {}) do
    if type(id) == "number" and type(n) == "number" and n > 0 then clean[id] = n end
  end
  local vers
  for id, v in pairs(type(versions) == "table" and versions or {}) do
    if clean[id] and type(v) == "table" then
      local cv
      for vk, n in pairs(v) do
        if type(vk) == "string" and type(n) == "number" and n > 0 then cv = cv or {}; cv[vk] = n end
      end
      if cv then vers = vers or {}; vers[id] = cv end
    end
  end
  if not same(c[loc], clean) or not sameVersions(c.versions and c.versions[loc], vers) then I.rev = I.rev + 1 end
  c[loc] = clean
  c.t[loc] = t
  if vers then
    c.versions = c.versions or {}
    c.versions[loc] = vers
  elseif c.versions then
    c.versions[loc] = nil
    if next(c.versions) == nil then c.versions = nil end
  end
end

-- The versions of one location of a character's snapshot ({[itemID] = {[versionKey] = n}}), nil when it has none.
function I.VersionsAt(inv, loc)
  local v = type(inv) == "table" and inv.versions
  return type(v) == "table" and v[loc] or nil
end

-- Units of an item by what they are priced by: fn(key, m, id, a, b) for the units of each version with a price of its
-- own (key: Market.PriceKey, a "gr:<id>:<suffix>" string) and once for the rest (key: the item id). n units in all;
-- vers {[versionKey] = m} or nil (old snapshots and records, items without versions: all n at the item id).
function I.Split(id, n, vers, fn, a, b)
  if type(n) ~= "number" then return end
  if type(vers) == "table" then
    local M = A.Market
    for vk, m in pairs(vers) do
      local key = M.PriceKey(id, vk)
      if key ~= id and type(m) == "number" and m > 0 and n > 0 then
        m = math.min(m, n)
        fn(key, m, id, a, b)
        n = n - m
      end
    end
  end
  if n > 0 then fn(id, n, id, a, b) end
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

-- Units on the AH per character: { [char] = { [itemID] = n } } from open, unexpired postings. With withVersions, also
-- { [char] = { [itemID] = { [versionKey] = n } } }: the units of gear with a version of its own (History.VersionKey of
-- the posting's link).
function I.ListedByChar(db, now, withVersions)
  local out, vers = {}, withVersions and {} or nil
  local Q = A.Query
  local H = withVersions and A.History
  for _, p in ipairs(Q.OpenPostings(db)) do
    if p.char then
      local hours = Q.DURATION_HOURS[p.duration]
      if not (hours and (p.t or 0) + hours * 3600 <= now) then
        local id = p.itemID or A.Util.ItemIDFromLink(p.link)
        if id then
          local m = out[p.char] or {}
          out[p.char] = m
          local n = p.remaining or p.qty or 0
          m[id] = (m[id] or 0) + n
          local vk = H and H.VersionKey and n > 0 and H.VersionKey(p.link)
          if vk then
            local c = vers[p.char] or {}
            vers[p.char] = c
            local v = c[id] or {}
            c[id] = v
            v[vk] = (v[vk] or 0) + n
          end
        end
      end
    end
  end
  return out, vers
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

-- Value of one character's holdings: bags, bank, mail and open auctions at priceOf(key) (copper or nil), key the item
-- id, or a version's own price key for the units of random-suffix gear (I.Split; a version without a price of its own
-- takes the item id's). classOf(itemID) -> classID (default StatsMore.ClassOf). Returns value, unpriced (items
-- without a price), parts = { mat, gear, cons, other } (copper per category, summing to value).
function I.Value(db, char, priceOf, now, classOf)
  classOf = classOf or (A.StatsMore and A.StatsMore.ClassOf) or function() return nil end
  local inv = db.inv and db.inv[char] or {}
  local listedAll, versAll = I.ListedByChar(db, now, true)
  local listed, listedVers = listedAll[char] or {}, versAll[char] or {}
  local total, unpriced, cache, missed = 0, 0, {}, false
  local parts = { mat = 0, gear = 0, cons = 0, other = 0 }
  local function price(key)
    local p = cache[key]
    if p == nil then p = priceOf(key) or false; cache[key] = p end
    return p
  end
  local function add(key, n, id)
    local p = price(key)
    if not (p and p > 0) and key ~= id then p = price(id) end
    if p and p > 0 then
      local cat = I.Category(classOf(id))
      total = total + p * n
      parts[cat] = parts[cat] + p * n
    elseif not missed then -- one count per item and place, however many versions it is split into
      missed = true
      unpriced = unpriced + 1
    end
  end
  local function split(id, n, vers)
    missed = false
    I.Split(id, n, vers, add)
  end
  for _, loc in ipairs(I.LOCS) do
    local vers = I.VersionsAt(inv, loc) or {}
    for id, n in pairs(inv[loc] or {}) do split(id, n, vers[id]) end
  end
  for id, n in pairs(listed) do split(id, n, listedVers[id]) end
  return total, unpriced, parts
end

-- Store a value for the day (the last of the day wins). parts (I.Value) is kept as db.inv[char].worth,
-- the category breakdown of the latest value.
function I.RecordWorth(db, char, value, t, parts)
  if not (db and char and type(value) == "number") then return end
  db.worth = db.worth or {}
  db.worth[char] = db.worth[char] or {}
  db.worth[char][math.floor(t / 86400)] = math.floor(value)
  if type(parts) == "table" then
    db.inv = db.inv or {}
    db.inv[char] = db.inv[char] or { t = {} }
    local w = { t = t }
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
