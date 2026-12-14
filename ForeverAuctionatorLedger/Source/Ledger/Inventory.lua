-- Per-character holdings and net worth. Pure Lua (offline tests); Recorder/Inventory.lua fills it.
-- Saved data stays small: counts by itemID, and version keys only for gear that has a version of its own.
--   AHLEDGER_DB.inv[char]   = { bags = {[itemID]=n}, bank = {...}, mail = {...}, free = n (free general bag
--                             slots), mailGold = { [unixDay] = copper } waiting in the inbox when last read that day
--                             (money of its mails, COD ignored; FAL-435; Wallet counts it in net worth),
--                             t = { bags=, bank=, mail=, free= }, worth = parts of the last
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

-- Units of an item by what they are priced by: fn(key, m, id, a, b) for the units of each version (key: Market.PriceKey,
-- a "gr:<id>:<suffix>" string) and once for the rest (key: the item id). n units in all;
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

-- The gold waiting in a character's inbox (copper, Recorder/Inventory.R.CountMail) at time t, one reading per day like
-- db.gold (the last of the day wins; Wallet.Prune drops old days). Taking the gold from the mail is the next reading,
-- so the same copper is never in the mailbox and in the cash of Wallet. Returns true when the day's reading changed.
-- It does not bump I.rev: no stock cache reads it.
function I.SetMailGold(db, char, copper, t)
  if not (db and char and type(copper) == "number" and type(t) == "number") then return false end
  db.inv = db.inv or {}
  local c = db.inv[char] or { t = {} }
  db.inv[char] = c
  if type(c.mailGold) ~= "table" then c.mailGold = {} end
  local day, v = math.floor(t / 86400), math.max(0, math.floor(copper))
  local changed = c.mailGold[day] ~= v
  c.mailGold[day] = v
  A.Wallet.version = A.Wallet.version + 1
  return changed
end

-- Units on the AH per character: { [char] = { [itemID] = n } } from open, unexpired postings. With withVersions, also
-- { [char] = { [itemID] = { [versionKey] = n } } }: the units of random-suffix gear (the posting's vk, else the
-- "gr:" History.VersionKey of its link). Kept per db, now and data version: Owned asks once per item. Read-only.
local listedMemo = {}
function I.ListedByChar(db, now, withVersions)
  local m = listedMemo
  if m.db == db and m.now == now and m.v == A.Data.version then
    if withVersions then return m.out, m.vers end
    return m.out
  end
  local out, vers = {}, {}
  local Q, H, V = A.Query, A.History, A.Versions
  for _, p in ipairs(Q.OpenPostings(db)) do
    if p.char then
      local hours = Q.DURATION_HOURS[p.duration]
      if not (hours and (p.t or 0) + hours * 3600 <= now) then
        local id = p.itemID or A.Util.ItemIDFromLink(p.link)
        if id then
          local c = out[p.char] or {}
          out[p.char] = c
          local n = p.remaining or p.qty or 0
          c[id] = (c[id] or 0) + n
          local vk = n > 0 and (p.vk or (p.link and H and H.VersionKey and V.Key(H.VersionKey(p.link))))
          if vk then
            local cv = vers[p.char] or {}
            vers[p.char] = cv
            local v = cv[id] or {}
            cv[id] = v
            v[vk] = (v[vk] or 0) + n
          end
        end
      end
    end
  end
  listedMemo = { db = db, now = now, v = A.Data.version, out = out, vers = vers }
  if withVersions then return out, vers end
  return out
end

-- Who owns an item: { total, chars = { { char, bags, bank, mail, ah, total } } }, current character
-- first (cur), then the most units; ignored characters left out. Nil when nobody owns it. vk: a random-suffix
-- version's units only, an item of its own (FAL-540); nil: the units at the item id (I.Split), no version's.
function I.Owned(db, itemID, now, cur, vk)
  if not itemID then return nil end
  local want = vk and A.Market.PriceKey(itemID, vk) or itemID
  local listed, lvers = I.ListedByChar(db, now, true)
  local got = 0
  local function add(key, m) if key == want then got = got + m end end
  local function units(counts, vers)
    got = 0
    I.Split(itemID, counts and counts[itemID], vers and vers[itemID], add)
    return got
  end
  local names, seen = {}, {}
  for c in pairs(db.inv or {}) do names[#names + 1] = c; seen[c] = true end
  for c in pairs(listed) do if not seen[c] then names[#names + 1] = c end end
  local R = { total = 0, chars = {} }
  for _, c in ipairs(names) do
    if not A.Query.IsIgnored(c) then
      local inv = db.inv and db.inv[c] or {}
      local e = { char = c, bags = units(inv.bags, I.VersionsAt(inv, "bags")),
        bank = units(inv.bank, I.VersionsAt(inv, "bank")), mail = units(inv.mail, I.VersionsAt(inv, "mail")),
        ah = units(listed[c], lvers[c]) }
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
-- is unpriced). classOf(itemID) -> classID (default StatsMore.ClassOf). Returns value, unpriced (items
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
  A.Wallet.version = A.Wallet.version + 1
end

-- What chars hold, by place, valued now and N days ago (Bags page, Storage view; the Ledger home's held stock).
-- chars: the character names to count (the caller leaves ignored ones out). priceOf(key) and priceThenOf(key, days):
-- copper per unit after the AH cut, or nil; key as I.Split gives it (a version without a price of its own is unpriced).
-- windows: days, e.g. { 1, 3, 7 }. Every win[d] = { now, before } counts only the units with a price both now and
-- d days ago, so now - before is what holding them gained or lost; win[d].missing (top level) counts the items left out
-- for want of an old price. Items without a price now count in unpriced and stay listed in locs at value 0.
-- R = { value, unpriced, win = { [d] = { now, before, missing } }, chars = { [c] = { value, win } },
--   items = { [itemID] = { count, value, win } } (every char and place), unread = { [c] = { bank = true, mail = true } }
--   (that place never read), locs = { [loc] = { count, value, win, items = { { itemID, count, value, chars = { [c] = n },
--   win } } (value desc, then itemID) } } }
function I.Storage(db, chars, priceOf, priceThenOf, windows)
  local function newWin(missing)
    local w = {}
    for _, d in ipairs(windows) do w[d] = { now = 0, before = 0, missing = missing and 0 or nil } end
    return w
  end
  local R = { value = 0, unpriced = 0, win = newWin(true), chars = {}, items = {}, unread = {}, locs = {} }
  local nowCache, thenCache = {}, {}
  -- the price now of a key and the key, never another key's: a version without a price of its own is unpriced
  local function nowOf(key)
    local p = nowCache[key]
    if p == nil then p = priceOf(key) or false; nowCache[key] = p end
    if p and p > 0 then return p, key end
  end
  -- the price d days ago of that same key (never another key's: a version priced today against the item id's old
  -- price would show a change that never happened)
  local function thenOf(key, d)
    local c = thenCache[d]
    if not c then c = {}; thenCache[d] = c end
    local p = c[key]
    if p == nil then p = priceThenOf(key, d) or false; c[key] = p end
    return p and p > 0 and p or nil
  end
  local function addWin(w, d, now, before) w[d].now = w[d].now + now; w[d].before = w[d].before + before end
  -- the current row (one item in one place), its char, item and place totals, and what its units lacked a price for
  local row, cw, iw, lw, short
  local function add(key, n, id)
    local p, used = nowOf(key)
    if not p then short.unpriced = true; return end
    local v = p * n
    row.value, cw.value, iw.value, lw.value, R.value = row.value + v, cw.value + v, iw.value + v, lw.value + v, R.value + v
    for _, d in ipairs(windows) do
      local q = thenOf(used, d)
      if q then
        local b = q * n
        addWin(row.win, d, v, b); addWin(cw.win, d, v, b); addWin(iw.win, d, v, b); addWin(lw.win, d, v, b); addWin(R.win, d, v, b)
      else
        short[d] = true
      end
    end
  end
  local rows = {}
  for _, loc in ipairs(I.LOCS) do
    R.locs[loc] = { count = 0, value = 0, win = newWin(), items = {} }
    rows[loc] = {}
  end
  local unpricedSeen, missingSeen = {}, {}
  for _, c in ipairs(chars) do
    local inv = db.inv and db.inv[c]
    if type(inv) == "table" then
      cw = R.chars[c] or { value = 0, win = newWin() }
      R.chars[c] = cw
      local t = inv.t or {}
      for _, loc in ipairs(I.LOCS) do
        if loc ~= "bags" and not t[loc] then
          R.unread[c] = R.unread[c] or {}
          R.unread[c][loc] = true
        end
        lw = R.locs[loc]
        local vers = I.VersionsAt(inv, loc) or {}
        for id, n in pairs(inv[loc] or {}) do
          row = rows[loc][id]
          if not row then
            row = { itemID = id, count = 0, value = 0, chars = {}, win = newWin() }
            rows[loc][id] = row
            lw.items[#lw.items + 1] = row
          end
          iw = R.items[id] or { count = 0, value = 0, win = newWin() }
          R.items[id] = iw
          row.count, row.chars[c], iw.count, lw.count = row.count + n, (row.chars[c] or 0) + n, iw.count + n, lw.count + n
          short = {}
          I.Split(id, n, vers[id], add)
          if short.unpriced then unpricedSeen[id] = true end
          for _, d in ipairs(windows) do
            if short[d] then missingSeen[d] = missingSeen[d] or {}; missingSeen[d][id] = true end
          end
        end
      end
    end
  end
  for _ in pairs(unpricedSeen) do R.unpriced = R.unpriced + 1 end
  for d, ids in pairs(missingSeen) do
    for _ in pairs(ids) do R.win[d].missing = R.win[d].missing + 1 end
  end
  for _, loc in ipairs(I.LOCS) do
    table.sort(R.locs[loc].items, function(x, y)
      if x.value ~= y.value then return x.value > y.value end
      return x.itemID < y.itemID
    end)
  end
  return R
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
