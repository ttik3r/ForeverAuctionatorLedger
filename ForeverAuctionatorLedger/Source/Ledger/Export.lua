-- Export / import strings and the saved-data size estimate. Pure Lua, offline testable.
--   AHLX1:<adler32 hex>:<payload length>:<base64 payload>
-- The payload is a compact text serialisation of the record lists, archive, settings, tags, sniper list,
-- targets, kept and ignored items, AH visits, cost overrides and import keys (not candles, inventory, gold or recipes).
-- Repeated strings (field names, item names, characters) go into a dictionary once. Parsing is hand written:
-- a pasted string is never run as code.
local A = FAL
local L = A.L
local X = {}
A.Export = X

X.VERSION = 1
X.PREFIX = "AHLX"
X.KEYS = { "nextId", "postings", "sales", "purchases", "failures", "other", "loot", "sessions", "crafts", "archive",
  "costOverrides", "settings", "tags", "sniper", "importedKeys", "imports", "targets", "kept", "ignoredItems", "shopping", "ahVisits",
  "destroys", "restrictedFixed", "restrictedGoldFixed", "twinsFixed", "version" }
local LISTS = { "sales", "purchases", "failures", "other", "loot", "sessions", "crafts" } -- time-ordered record lists

-- ## Serialisation ----------------------------------------------------------------

local function isSeq(t, n)
  if n == 0 then return false end
  return #t == n and t[1] ~= nil
end

local function count(t) local n = 0; for _ in pairs(t) do n = n + 1 end; return n end

local function tally(v, freq)
  local tv = type(v)
  if tv == "string" then
    if #v >= 3 then freq[v] = (freq[v] or 0) + 1 end
  elseif tv == "table" then
    for k, x in pairs(v) do tally(k, freq); tally(x, freq) end
  end
end

local function numStr(v)
  if v ~= v or v == math.huge or v == -math.huge then return "0" end
  if v == math.floor(v) and v > -1e15 and v < 1e15 then return string.format("%d", v) end
  return string.format("%.17g", v)
end

local function write(v, dict, out)
  local tv = type(v)
  if tv == "number" then out[#out + 1] = "n" .. numStr(v) .. ";"
  elseif tv == "boolean" then out[#out + 1] = v and "T" or "F"
  elseif tv == "string" then
    local i = dict[v]
    if i then out[#out + 1] = "r" .. i .. ";" else out[#out + 1] = "s" .. #v .. ":" .. v end
  elseif tv == "table" then
    local n = count(v)
    if isSeq(v, n) then
      out[#out + 1] = "["
      for i = 1, n do write(v[i], dict, out) end
      out[#out + 1] = "]"
    else
      out[#out + 1] = "{"
      for k, x in pairs(v) do
        local tk, tx = type(k), type(x)
        if (tk == "number" or tk == "string") and (tx == "number" or tx == "string" or tx == "boolean" or tx == "table") then
          write(k, dict, out); write(x, dict, out)
        end
      end
      out[#out + 1] = "}"
    end
  end
end

-- value -> payload text
function X.Serialize(value)
  local freq, dict, list = {}, {}, {}
  tally(value, freq)
  for s, n in pairs(freq) do if n >= 2 then list[#list + 1] = s end end
  table.sort(list, function(a, b) if freq[a] ~= freq[b] then return freq[a] > freq[b] end; return a < b end)
  local out = { "D" .. #list .. ";" }
  for i, s in ipairs(list) do dict[s] = i; out[#out + 1] = "s" .. #s .. ":" .. s end
  write(value, dict, out)
  return table.concat(out)
end

local MAX_DEPTH = 40

-- payload text -> value, or nil, reason
function X.Deserialize(text)
  local pos, dict = 1, {}
  local function fail(why) error({ why = why }, 0) end
  local function num(stop)
    local e = text:find(stop, pos, true)
    if not e then fail("truncated data") end
    local v = tonumber(text:sub(pos, e - 1))
    if not v then fail("bad number") end
    pos = e + 1
    return v
  end
  local read
  local function str()
    local e = text:find(":", pos, true)
    if not e then fail("truncated data") end
    local len = tonumber(text:sub(pos, e - 1))
    if not len or len < 0 or len ~= math.floor(len) or e + len > #text then fail("bad string length") end
    local s = text:sub(e + 1, e + len)
    pos = e + len + 1
    return s
  end
  function read(depth)
    if depth > MAX_DEPTH then fail("nested too deep") end
    local c = text:sub(pos, pos)
    pos = pos + 1
    if c == "n" then return num(";")
    elseif c == "T" then return true
    elseif c == "F" then return false
    elseif c == "s" then return str()
    elseif c == "r" then
      local i = num(";")
      if not dict[i] then fail("bad dictionary reference") end
      return dict[i]
    elseif c == "[" then
      local t, n = {}, 0
      while text:sub(pos, pos) ~= "]" do
        if pos > #text then fail("truncated data") end
        n = n + 1; t[n] = read(depth + 1)
      end
      pos = pos + 1
      return t
    elseif c == "{" then
      local t = {}
      while text:sub(pos, pos) ~= "}" do
        if pos > #text then fail("truncated data") end
        local k = read(depth + 1)
        if type(k) ~= "number" and type(k) ~= "string" then fail("bad key") end
        t[k] = read(depth + 1)
      end
      pos = pos + 1
      return t
    end
    fail("unexpected character at " .. (pos - 1))
  end
  local ok, res = pcall(function()
    if text:sub(1, 1) ~= "D" then fail("not an export payload") end
    pos = 2
    local n = num(";")
    for i = 1, n do
      if text:sub(pos, pos) ~= "s" then fail("bad dictionary") end
      pos = pos + 1
      dict[i] = str()
    end
    local v = read(0)
    if pos <= #text then fail("trailing data") end
    return v
  end)
  if ok then return res end
  return nil, type(res) == "table" and res.why or tostring(res)
end

-- ## Checksum and base64 ----------------------------------------------------------

function X.Adler32(s)
  local a, b = 1, 0
  for i = 1, #s do
    a = (a + s:byte(i)) % 65521
    b = (b + a) % 65521
  end
  return b * 65536 + a
end

local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local B64CHARS, B64REV = {}, {}
for i = 1, 64 do B64CHARS[i - 1] = B64:sub(i, i); B64REV[B64:byte(i)] = i - 1 end

function X.Base64Encode(s)
  local out, n = {}, 0
  for i = 1, #s, 3 do
    local b1, b2, b3 = s:byte(i, i + 2)
    local v = b1 * 65536 + (b2 or 0) * 256 + (b3 or 0)
    local c1, c2 = math.floor(v / 262144), math.floor(v / 4096) % 64
    local c3, c4 = math.floor(v / 64) % 64, v % 64
    n = n + 1
    out[n] = B64CHARS[c1] .. B64CHARS[c2] .. (b2 and B64CHARS[c3] or "=") .. (b3 and B64CHARS[c4] or "=")
  end
  return table.concat(out)
end

function X.Base64Decode(s)
  s = s:gsub("%s", "")
  if #s % 4 ~= 0 or s:find("[^%w%+/=]") or s:find("=", 1, true) and not s:find("^[^=]*=?=?$") then return nil, "bad base64" end
  local out, n = {}, 0
  for i = 1, #s, 4 do
    local a, b, c, d = s:byte(i, i + 3)
    local v1, v2 = B64REV[a], B64REV[b]
    local v3, v4 = c ~= 61 and B64REV[c] or 0, d ~= 61 and B64REV[d] or 0
    if not (v1 and v2 and v3 and v4) then return nil, "bad base64" end
    local v = v1 * 262144 + v2 * 4096 + v3 * 64 + v4
    local chunk = string.char(math.floor(v / 65536), math.floor(v / 256) % 256, v % 256)
    if d == 61 then chunk = c == 61 and chunk:sub(1, 1) or chunk:sub(1, 2) end
    n = n + 1; out[n] = chunk
  end
  return table.concat(out)
end

-- ## Export -----------------------------------------------------------------------

-- The export string of a db, and the data table it holds.
function X.Build(db, now)
  local data = {}
  for _, k in ipairs(X.KEYS) do if db[k] ~= nil then data[k] = db[k] end end
  local counts = A.DB.Counts(db)
  local payload = X.Serialize({ v = X.VERSION, t = now or time(), counts = counts, data = data })
  return string.format("%s%d:%08x:%d:%s", X.PREFIX, X.VERSION, X.Adler32(payload), #payload, X.Base64Encode(payload)), counts
end

-- Check an export string. Returns { t, counts, data } or nil, reason.
function X.Parse(str)
  if type(str) ~= "string" then return nil, L["nothing to import"] end
  str = str:gsub("%s", "")
  local ver, sum, len, body = str:match("^" .. X.PREFIX .. "(%d+):(%x+):(%d+):(.*)$")
  if not ver then return nil, L["this is not a Forever Auctionator Ledger export string"] end
  ver = tonumber(ver)
  if ver ~= X.VERSION then
    return nil, L["export version %d is not supported (this addon reads version %d)"]:format(ver, X.VERSION)
  end
  local payload, why = X.Base64Decode(body)
  if not payload then return nil, L["the string is damaged (%s)"]:format(why) end
  if #payload ~= tonumber(len) or string.format("%08x", X.Adler32(payload)) ~= sum:lower() then
    return nil, L["the checksum does not match: the string is cut off or changed"]
  end
  local v, err = X.Deserialize(payload)
  if type(v) ~= "table" or type(v.data) ~= "table" then return nil, L["the string is damaged (%s)"]:format(tostring(err or "no data")) end
  return v
end

-- ## Merge ------------------------------------------------------------------------

-- Canonical text of a record without its local links (id, postingId, import log id, posting state),
-- the identity two copies of one record share.
local function canon(v, out)
  local tv = type(v)
  if tv == "table" then
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b)
      local ta, tb = type(a), type(b)
      if ta ~= tb then return ta < tb end
      return a < b
    end)
    out[#out + 1] = "{"
    for _, k in ipairs(keys) do out[#out + 1] = tostring(k) .. "="; canon(v[k], out); out[#out + 1] = "," end
    out[#out + 1] = "}"
  else
    out[#out + 1] = tostring(v)
  end
end
-- ah and vk are derived (DB.MigrateAH fills a missing ah at the next migration, Versions.Pass a missing vk), so a
-- record from an export taken before they were filled matches the filled copy. inMail and takenT (a sale's money
-- in the mail, then taken, Recorder/Mail.lua) are set after the sale is booked, so an export taken between matches.
-- noPosting marks a sale the sale links repair left without a posting (Match.RelinkSales), after it is booked too.
local SKIP = { id = true, postingId = true, imp = true, mailT = true, ah = true, vk = true, inMail = true, takenT = true,
  noPosting = true }
-- What happens to a posting after it is made (remaining, soldQty, state, endT, the auction id and fee, reopened by the
-- sale links repair) never makes two copies of it differ: an export taken while it was open matches the sold one.
local POSTING_SKIP = { remaining = true, soldQty = true, state = true, endT = true, auctionID = true, cancelFee = true,
  reopened = true }
-- A Journalator record is its import key (a hash of what Journalator logged: time, item, count, amounts,
-- character, occurrence), so the fields the importer and its relink derive (state, ah, soldQty, endT, depositLost,
-- the links) never make two copies of it differ.
-- The FAL-306 clamp is read the same way on both sides, so an export from before it matches the clamped save and
-- the other way round: a sale by its mail time (mailT, else t).
local function identity(rec, isPosting)
  if rec.src == "journalator" and type(rec.key) == "string" then return "src=journalator,key=" .. rec.key end
  local out = {}
  local keys = {}
  for k in pairs(rec) do if not SKIP[k] and not (isPosting and POSTING_SKIP[k]) then keys[#keys + 1] = k end end
  table.sort(keys)
  for _, k in ipairs(keys) do
    local v = rec[k]
    if k == "t" and not isPosting and rec.mailT ~= nil then v = rec.mailT end
    out[#out + 1] = k .. "="; canon(v, out); out[#out + 1] = ","
  end
  return table.concat(out)
end

-- ## Record checks ------------------------------------------------------------------
-- A record from an import string is used only when its fields have the types every query relies on: the time (a
-- session's start) a number, the amounts and counts numbers when present, the character, house and item name text.
local NUMBER_FIELDS = { "t", "qty", "gross", "cut", "depositBack", "price", "unit", "deposit", "remaining", "soldQty", "endT",
  "mailT", "inMail", "takenT", "amount", "depositLost", "cancelFee", "start", "stop", "itemID" }
local TEXT_FIELDS = { "char", "house", "itemName", "vk" }
local function wellTyped(r, name)
  if type(r) ~= "table" or type(r[name == "sessions" and "start" or "t"]) ~= "number" then return false end
  for _, k in ipairs(NUMBER_FIELDS) do if r[k] ~= nil and type(r[k]) ~= "number" then return false end end
  for _, k in ipairs(TEXT_FIELDS) do if r[k] ~= nil and type(r[k]) ~= "string" then return false end end
  return true
end

-- Drops the badly typed records from parsed data, live and archived. Returns how many it dropped.
local function dropBadRecords(data)
  local n = 0
  local function filter(t, name)
    if type(t) ~= "table" then return end
    if name == "postings" then
      for k, r in pairs(t) do if not wellTyped(r, name) then t[k] = nil; n = n + 1 end end
      return
    end
    local keep = {}
    for _, r in ipairs(t) do if wellTyped(r, name) then keep[#keep + 1] = r else n = n + 1 end end
    for i = #t, 1, -1 do t[i] = nil end
    for i, r in ipairs(keep) do t[i] = r end
  end
  for _, name in ipairs({ "postings", "sales", "purchases", "failures", "other", "loot", "sessions", "crafts" }) do
    filter(data[name], name)
    for _, m in pairs(type(data.archive) == "table" and data.archive or {}) do
      if type(m) == "table" then filter(m[name], name) end
    end
  end
  return n
end

-- every record of one kind in a db, live then each archive month: fn(rec, month or nil)
local function eachOf(db, name, fn)
  local live = db[name]
  if name == "postings" then
    for _, r in pairs(live or {}) do fn(r) end
    for key, m in pairs(db.archive or {}) do for _, r in pairs(m.postings or {}) do fn(r, key) end end
    return
  end
  for _, r in ipairs(live or {}) do fn(r) end
  for key, m in pairs(db.archive or {}) do for _, r in ipairs(m[name] or {}) do fn(r, key) end end
end

local function bucket(db, key)
  db.archive = db.archive or {}
  local m = db.archive[key]
  if not m then
    m = { sales = {}, purchases = {}, failures = {}, postings = {} }
    db.archive[key] = m
  end
  return m
end

-- Merge imported data into the live db. A record already present (same fields apart from its local id and
-- links) is skipped; the rest are added with fresh ids when theirs are taken, and posting links follow.
-- Settings, cost overrides, tags, sniper entries and import keys only add what is missing. Targets merge per item,
-- the newer row (t) winning; sets join by id (an id taken by another set gets a new one) and a set with rows is
-- made only when one of its rows wins, and the cap fills only when unset. An export from before Targets (version < 5) is migrated first
-- (DB.MigrateTargets, without the built-in raid list the db already got; its raid rows are stamped 0, so they only
-- fill items with no row). AH visits merge by start time and character,
-- deduplicated and capped at AHVisits.MAX_KEEP (newest kept).
-- Returns { added = { [list] = n }, skipped = n, total = n }.
function X.Merge(db, data)
  local res = { added = {}, skipped = 0, total = 0 }
  local used, maxId = {}, 0
  for _, name in ipairs({ "postings", "sales", "purchases", "failures", "other", "loot", "sessions", "crafts" }) do
    eachOf(db, name, function(r) if type(r.id) == "number" then used[r.id] = true; if r.id > maxId then maxId = r.id end end end)
  end
  db.nextId = math.max(tonumber(db.nextId) or 1, maxId + 1)
  local function alloc(id)
    if type(id) == "number" and not used[id] then
      used[id] = true
      if id >= db.nextId then db.nextId = id + 1 end
      return id
    end
    local n
    repeat n = A.DB.NextId() until not used[n]
    used[n] = true
    return n
  end

  local arch = type(data.archive) == "table" and data.archive or {}
  local months = {}
  for key in pairs(arch) do months[#months + 1] = key end
  table.sort(months)
  -- incoming records of one kind, archive months first: fn(rec, month or nil)
  local function incoming(name, fn)
    for _, key in ipairs(months) do
      local m = arch[key]
      if type(m) == "table" then
        if name == "postings" then
          for _, r in pairs(type(m.postings) == "table" and m.postings or {}) do if type(r) == "table" then fn(r, key) end end
        else
          for _, r in ipairs(type(m[name]) == "table" and m[name] or {}) do if type(r) == "table" then fn(r, key) end end
        end
      end
    end
    local live = data[name]
    if type(live) == "table" then
      if name == "postings" then for _, r in pairs(live) do if type(r) == "table" then fn(r) end end
      else for _, r in ipairs(live) do if type(r) == "table" then fn(r) end end end
    end
  end
  local function tally(name, n) res.added[name] = (res.added[name] or 0) + n; res.total = res.total + n end

  -- postings first: their new ids map the links of sales and failures
  local idmap = {}
  do
    local have = {}
    eachOf(db, "postings", function(r)
      local base = identity(r, true)
      have[base] = have[base] or {}
      table.insert(have[base], r.id)
    end)
    local occ = {}
    local order = {}
    incoming("postings", function(r, key) order[#order + 1] = { r = r, key = key } end)
    table.sort(order, function(a, b) -- deterministic: by time, then old id
      if (a.r.t or 0) ~= (b.r.t or 0) then return (a.r.t or 0) < (b.r.t or 0) end
      return (tonumber(a.r.id) or 0) < (tonumber(b.r.id) or 0)
    end)
    for _, e in ipairs(order) do
      local r = e.r
      local base = identity(r, true)
      occ[base] = (occ[base] or 0) + 1
      local existing = have[base] and have[base][occ[base]]
      if existing then
        if r.id ~= nil then idmap[r.id] = existing end
        res.skipped = res.skipped + 1
      else
        local old = r.id
        r.imp = nil
        r.id = alloc(old)
        if old ~= nil then idmap[old] = r.id end
        if e.key then bucket(db, e.key).postings[r.id] = r else db.postings[r.id] = r end
        tally("postings", 1)
      end
    end
  end

  local touched = {}
  for _, name in ipairs(LISTS) do
    local have, occ = {}, {}
    eachOf(db, name, function(r) local b = identity(r); have[b] = (have[b] or 0) + 1 end)
    incoming(name, function(r, key)
      local base = identity(r)
      occ[base] = (occ[base] or 0) + 1
      if occ[base] <= (have[base] or 0) then res.skipped = res.skipped + 1; return end
      r.imp = nil
      if r.id ~= nil then r.id = alloc(r.id) end
      if r.postingId ~= nil then r.postingId = idmap[r.postingId] end
      local dest
      if key and (name == "sales" or name == "purchases" or name == "failures" or name == "other" or name == "loot") then
        local m = bucket(db, key)
        m[name] = m[name] or {}
        dest = m[name]
      else
        db[name] = db[name] or {}
        dest = db[name]
        touched[name] = true
      end
      dest[#dest + 1] = r
      tally(name, 1)
    end)
  end
  if A.Query then for name in pairs(touched) do A.Query.SortByTime(db[name]) end end
  for key, m in pairs(db.archive or {}) do
    if A.Query and type(m) == "table" then for _, name in ipairs(LISTS) do if m[name] then A.Query.SortByTime(m[name]) end end end
  end

  -- keyed extras: only what is missing
  if (tonumber(data.version) or 1) < 5 then A.DB.MigrateTargets(data, false) end
  local function fill(name, skip)
    if type(data[name]) ~= "table" then return end
    db[name] = db[name] or {}
    for k, v in pairs(data[name]) do if db[name][k] == nil and k ~= skip then db[name][k] = v end end
  end
  -- watch groups union by name (A.Watch.Merge), so they are not filled as a keyed extra
  local incomingGroups = type(data.settings) == "table" and data.settings.watchGroups
  fill("settings", "watchGroups"); fill("costOverrides"); fill("importedKeys"); fill("kept"); fill("ignoredItems")
  -- the shopping list is an array: entries of items not on it yet are appended
  if type(data.shopping) == "table" then
    db.shopping = db.shopping or {}
    local have = {}
    for _, e in ipairs(db.shopping) do have[e.itemID] = true end
    for _, e in ipairs(data.shopping) do
      if type(e) == "table" and type(e.itemID) == "number" and type(e.name) == "string" and not have[e.itemID] then
        have[e.itemID] = true
        db.shopping[#db.shopping + 1] = { itemID = e.itemID, name = e.name }
      end
    end
  end
  -- Separate saves can mark the same item differently. Preserve Ignore if they disagree.
  if db.kept and db.ignoredItems then for id in pairs(db.ignoredItems) do db.kept[id] = nil end end
  if type(db.settings) == "table" then
    if type(incomingGroups) == "table" then A.Watch.Merge(db.settings, incomingGroups) end
    A.DB.MigrateSettings(db.settings) -- keys of an older export string (watchlist, sniperMode, desk/sniper pages)
  end
  if type(data.tags) == "table" then
    db.tags = db.tags or {}
    for tag, items in pairs(data.tags) do
      if type(items) == "table" then
        db.tags[tag] = db.tags[tag] or {}
        for k, v in pairs(items) do if db.tags[tag][k] == nil then db.tags[tag][k] = v end end
      end
    end
  end
  if type(data.sniper) == "table" then
    db.sniper = db.sniper or {}
    local seen = {}
    for _, e in ipairs(db.sniper) do seen[tostring(e.itemID) .. "|" .. tostring(e.mode)] = true end
    for _, e in ipairs(data.sniper) do
      local k = type(e) == "table" and (tostring(e.itemID) .. "|" .. tostring(e.mode))
      if k and not seen[k] then seen[k] = true; db.sniper[#db.sniper + 1] = e end
    end
  end
  if type(data.targets) == "table" then
    local mine, tg = A.Targets.Store(db), data.targets
    -- a set whose id is taken by another set gets a new id; an incoming set with rows is made only when one of
    -- its rows wins (no empty copy), one with none (made, not filled yet) as it is
    local items = type(tg.items) == "table" and tg.items or {}
    local setID, incoming, taken, hasRows = {}, {}, {}, {}
    for _, e in pairs(items) do if type(e) == "table" and e.set then hasRows[e.set] = true end end
    for id in pairs(type(tg.sets) == "table" and tg.sets or {}) do taken[id] = true end -- a new id never takes an incoming one
    for id, set in pairs(type(tg.sets) == "table" and tg.sets or {}) do
      if type(set) == "table" and type(set.day) == "string" then
        local have = mine.sets[id]
        if have and (have.name ~= set.name or have.day ~= set.day) then
          local i = 1
          while mine.sets["s" .. i] or taken["s" .. i] do i = i + 1 end
          setID[id], have = "s" .. i, nil
          taken[setID[id]] = true
        else
          setID[id] = id
        end
        if not have then
          if hasRows[id] then incoming[setID[id]] = set else mine.sets[setID[id]] = set end
        end
      end
    end
    for id, e in pairs(items) do
      local have = mine.items[id]
      if type(e) == "table" and (type(have) ~= "table" or (tonumber(e.t) or 0) > (tonumber(have.t) or 0)) then
        e.set = e.set and setID[e.set]
        if e.set and not mine.sets[e.set] then mine.sets[e.set] = incoming[e.set] end
        mine.items[id] = e
      end
    end
    if mine.cap == nil and type(tg.cap) == "number" then mine.cap = tg.cap end
  end
  if type(data.ahVisits) == "table" then
    db.ahVisits = type(db.ahVisits) == "table" and db.ahVisits or {}
    local list, seen, n = db.ahVisits, {}, 0
    for _, v in ipairs(list) do seen[tostring(v.t) .. "|" .. tostring(v.char)] = true end
    for _, v in ipairs(data.ahVisits) do
      local k = type(v) == "table" and type(v.t) == "number" and (v.t .. "|" .. tostring(v.char))
      if k and not seen[k] then seen[k] = true; list[#list + 1] = v; n = n + 1
      elseif k then res.skipped = res.skipped + 1 end
    end
    if n > 0 then
      table.sort(list, function(a, b) return (tonumber(a.t) or 0) < (tonumber(b.t) or 0) end)
      tally("ahVisits", n)
      local cap = A.AHVisits and A.AHVisits.MAX_KEEP or 1000
      while #list > cap do table.remove(list, 1) end
    end
  end
  if type(data.destroys) == "table" then
    local n, dup = X.MergeDestroys(db, data.destroys)
    res.skipped = res.skipped + dup
    if n > 0 then tally("destroys", n) end
  end
  return res
end

-- Adds the measured destroy results (db.destroys, Ledger/Destroy.lua) of `list` that db lacks (same fields), keeping
-- them oldest first. Returns how many it added and how many were there already.
function X.MergeDestroys(db, list)
  db.destroys = type(db.destroys) == "table" and db.destroys or {}
  local mine, seen, n, dup = db.destroys, {}, 0, 0
  local function key(v) local out = {}; canon(v, out); return table.concat(out) end
  for _, v in ipairs(mine) do seen[key(v)] = true end
  for _, v in ipairs(list) do
    if type(v) == "table" and type(v.t) == "number" and type(v.srcItemID) == "number" and type(v.results) == "table" then
      local k = key(v)
      if not seen[k] then seen[k] = true; mine[#mine + 1] = v; n = n + 1 else dup = dup + 1 end
    end
  end
  if n > 0 then table.sort(mine, function(a, b) return (tonumber(a.t) or 0) < (tonumber(b.t) or 0) end) end
  return n, dup
end

-- Import a string. mode "merge" adds what is missing, "replace" swaps the records and settings for the
-- string's, keeping the destroy results measured here. Records whose fields have the wrong types are left out
-- (res.dropped). A safety copy is taken first (`/fal restore safety` undoes it). Returns a result table or nil, reason.
function X.Import(str, mode)
  local p, why = X.Parse(str)
  if not p then return nil, why end
  A.DB.Safety("before import")
  local bad = dropBadRecords(p.data)
  local res
  if mode == "replace" then
    local measured = A.DB.Get().destroys
    A.DB.ApplyData(p.data)
    if type(measured) == "table" then X.MergeDestroys(A.DB.Get(), measured) end
    res = { replaced = true, counts = A.DB.Counts(A.DB.Get()) }
  else
    local db = A.DB.Get()
    res = X.Merge(db, p.data)
    A.DB.Remigrate() -- the merged records get the key repairs at the next login
    db.versionsPending = true -- and their versions (Ledger/Versions) a little after this
    A.Versions.Schedule()
  end
  res.dropped = bad
  if A.Archive and A.Archive.Invalidate then A.Archive.Invalidate() end
  if A.Data and A.Data.Changed then A.Data.Changed() end
  return res
end

function X.Describe(res)
  if res.replaced then return L["replaced the Ledger: %d records now"]:format(res.counts.total) end
  local parts = {}
  local NAMES = { postings = L["%s postings"], sales = L["%s sales"], purchases = L["%s purchases"], failures = L["%s failures"],
    other = L["%s other"], loot = L["%s loot"], sessions = L["%s sessions"], crafts = L["%s crafts"] }
  for _, name in ipairs({ "postings", "sales", "purchases", "failures", "other", "loot", "sessions", "crafts" }) do
    if res.added[name] then parts[#parts + 1] = NAMES[name]:format(res.added[name]) end
  end
  return L["added %s; %d already present"]:format(#parts > 0 and table.concat(parts, ", ") or L["nothing"], res.skipped)
end

-- ## Size estimate ----------------------------------------------------------------

-- Bytes the SavedVariables file spends on a value, estimated from a sample of each table's entries
-- (at most SAMPLE per table, spread evenly through arrays) times its size. Cheap: no serialisation.
local SAMPLE = 12

local function estimate(v, depth)
  local tv = type(v)
  if tv == "string" then return #v + 2 end
  if tv == "number" then return 6 end
  if tv == "boolean" then return 5 end
  if tv ~= "table" then return 0 end
  local n = count(v)
  if n == 0 then return 2 end
  local k = math.min(n, SAMPLE)
  local sum = 0
  local function one(key, val)
    local ksize = type(key) == "string" and (#key + 6) or 0 -- ["key"] =
    sum = sum + depth + 3 + ksize + estimate(val, depth + 1)
  end
  if isSeq(v, n) then
    for j = 1, k do local i = math.floor(1 + (j - 1) * n / k); one(i, v[i]) end
  else
    local j = 0
    for key, val in pairs(v) do
      one(key, val); j = j + 1
      if j >= k then break end
    end
  end
  return math.floor(sum / k * n) + depth + 4
end
X.Estimate = estimate

local RECORD_KEYS = { "postings", "sales", "purchases", "failures", "other", "loot", "sessions", "crafts", "soldNotices",
  "seenMail", "seenMailOld", "importedKeys", "imports", "pendingPurchase" }
local PART_KEYS = { candles = true, candlesBW = true, archive = true, scanDiff = true, scanRows = true }
for _, k in ipairs(RECORD_KEYS) do PART_KEYS[k] = true end

-- Estimated bytes per part: { records, candles, candlesBW, scans (the sell speed's scan rings), archive, backups,
-- rest, total }.
function X.Size(db, bak)
  db = db or {}
  local s = { records = 0, candles = estimate(db.candles, 1), candlesBW = estimate(db.candlesBW, 1),
    scans = estimate(db.scanDiff, 1) + estimate(db.scanRows, 1),
    archive = estimate(db.archive, 1), backups = estimate(bak or {}, 1), rest = 0 }
  for _, k in ipairs(RECORD_KEYS) do if db[k] ~= nil then s.records = s.records + estimate(db[k], 1) end end
  for k, v in pairs(db) do if not PART_KEYS[k] then s.rest = s.rest + estimate(v, 1) + #tostring(k) + 8 end end
  s.total = s.records + s.candles + s.candlesBW + s.scans + s.archive + s.backups + s.rest
  return s
end

function X.Bytes(n)
  if n >= 1048576 then return string.format("%.1f MB", n / 1048576) end
  if n >= 1024 then return string.format("%.0f KB", n / 1024) end
  return n .. " B"
end

-- Lines for the Settings readout and /fal size.
function X.SizeLines(s)
  return {
    L["Records: ~%s"]:format(X.Bytes(s.records)),
    L["Price candles: ~%s"]:format(X.Bytes(s.candles)),
    L["Blackwater candles: ~%s"]:format(X.Bytes(s.candlesBW)),
    L["Sell speed scans: ~%s"]:format(X.Bytes(s.scans)),
    L["Archive: ~%s"]:format(X.Bytes(s.archive)),
    L["Backups: ~%s"]:format(X.Bytes(s.backups)),
    L["Other (settings, inventory, gold, recipes): ~%s"]:format(X.Bytes(s.rest)),
    L["Total: ~%s"]:format(X.Bytes(s.total)),
  }
end
