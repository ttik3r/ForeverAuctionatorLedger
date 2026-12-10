-- Imports AH history (invoices, postings, failures) and non-AH gold (quests, loot, mail, trades,
-- vendoring, taxis, training costs)
-- from Journalator's saved data.
-- Format notes: docs/journalator-format.md.
--
-- Pipeline: decode one archive store per frame -> Map (pure: normalise, dedupe,
-- pair postings with sales and failures) -> insert in batches per frame.
-- Re-running imports nothing new: every record carries src = "journalator" and a
-- stable key, and the keys are kept in AHLEDGER_DB.importedKeys.
local A = AHLedger
local L = A.L
local J = {}
A.JImport = J

local BATCH = 250
-- Invoices, failures: Journalator logs the time the mail was closed, we log its send time (or the sold
-- notice), so their time is later than ours by up to the mail's lifetime, and earlier by little.
local NATIVE_BEFORE = 2 * 3600       -- Journalator time up to this much before our record
local NATIVE_AFTER = 31 * 86400      -- and up to this much after it (AH mail is kept 30 days)
local NATIVE_POST_WINDOW = 300   -- postings: both addons hook the same call
local OTHER_WINDOW = 60          -- other activity: same char, kind and amount within a minute

-- Journalator log lists that are not other activity we track: counted as skipped.
local AH_LISTS = { Invoices = true, Posting = true, Failures = true }
local OTHER_LISTS = { Questing = true, LootContainers = true, BasicMailSent = true,
  BasicMailReceived = true, Trades = true, Vendoring = true, TrainingCosts = true, Taxis = true,
  VendorRepairs = true }
local OTHER_ORDER = { "Questing", "LootContainers", "BasicMailReceived", "BasicMailSent", "Trades",
  "Vendoring", "TrainingCosts", "Taxis", "VendorRepairs" }

J.running = false

---------------------------------------------------------------- helpers

local function say(msg) A.Print(msg) end

-- Two independent 32-bit string hashes, as 16 hex chars.
function J.Hash(s)
  local h1, h2 = 5381, 52711
  for i = 1, #s do
    local b = s:byte(i)
    h1 = (h1 * 33 + b) % 4294967296
    h2 = (h2 * 131 + b) % 4294967291
  end
  return string.format("%08x%08x", h1, h2)
end

local function defer(fn)
  if C_Timer and C_Timer.After then C_Timer.After(0, fn) else fn() end
end

local function num(v, default)
  if type(v) == "number" then return v end
  return default
end

-- Journalator source {character, realm, faction} -> char, house.
local function sourceOf(r)
  local s = r.source
  if type(s) ~= "table" or type(s.character) ~= "string" then return nil end
  local realm = type(s.realm) == "string" and s.realm or "Unknown"
  realm = A.Util.RulesetName(realm) or realm
  return s.character .. "-" .. realm, realm .. "-" .. (type(s.faction) == "string" and s.faction or "Neutral"), s
end

---------------------------------------------------------------- native lookup

-- Our own records (no src) by item name, so an imported record can be skipped
-- when the recorder already logged the same mail or posting. Each native record
-- absorbs at most one imported record.
local function nativeIndex(db, includeImported)
  db = A.Archive.View(db, nil)
  local idx = { sale = {}, buy = {}, fail = {}, post = {} }
  local function add(kind, r)
    if (r.src and not includeImported) or not r.itemName then return end
    local l = idx[kind][r.itemName]
    if not l then l = {}; idx[kind][r.itemName] = l end
    l[#l + 1] = { r = r }
  end
  for _, r in ipairs(db.sales or {}) do add("sale", r) end
  for _, r in ipairs(db.purchases or {}) do add("buy", r) end
  for _, r in ipairs(db.failures or {}) do add("fail", r) end
  for _, r in pairs(A.Archive.Postings(db) or {}) do
    if r.state ~= "pending" then add("post", r) end
  end
  return idx
end

-- Claims the closest unclaimed native record of this kind and name that pred accepts and whose time is
-- within window seconds of t, or, when after is given, from window seconds after t to after seconds before it.
-- A native sale moved back to its posting's end is matched by its mail time (mailT), the time importers saw.
local function claimNative(idx, kind, name, t, window, pred, after)
  local best, bd
  for _, e in ipairs(idx[kind][name] or {}) do
    if not e.used and pred(e.r) then
      local delta = t - (e.r.mailT or e.r.t or 0)
      local d = math.abs(delta)
      if delta >= -window and delta <= (after or window) and (not bd or d < bd) then best, bd = e, d end
    end
  end
  if best then best.used = true; return true end
  return false
end

-- Shared with the TSM import: index of existing records (includeImported = also earlier imports)
-- and the claim step.
J.NativeIndex, J.ClaimNative = nativeIndex, claimNative

-- Our own other-activity records (no src) by char|kind|amount; each absorbs one imported record.
local function otherIndex(db)
  local idx = {}
  for _, r in ipairs(A.Archive.OtherList(db)) do
    if not r.src and r.kind and r.amount then
      local k = tostring(r.char) .. "|" .. r.kind .. "|" .. r.amount
      idx[k] = idx[k] or {}
      table.insert(idx[k], { r = r })
    end
  end
  return idx
end

local function claimOther(idx, char, kind, amount, t)
  local best, bd
  for _, e in ipairs(idx[char .. "|" .. kind .. "|" .. amount] or {}) do
    local d = math.abs((e.r.t or 0) - t)
    if not e.used and d <= OTHER_WINDOW and (not bd or d < bd) then best, bd = e, d end
  end
  if best then best.used = true; return true end
  return false
end

-- One Journalator entry -> list of { kind, amount, source, itemCount? } (A.Other mapping rules).
local function otherRecords(list, r)
  local O = A.Other
  local function str(v) return type(v) == "string" and v or nil end
  local function cnt(t) return type(t) == "table" and #t or nil end
  if list == "Questing" then
    local m = num(r.rewardMoney, 0)
    return m > 0 and { { kind = "quest", amount = m, source = str(r.questName) or "Quest" } } or {}
  elseif list == "LootContainers" then
    local m = num(r.money, 0)
    return m > 0 and { { kind = "loot", amount = m, source = str(r.name) or "Loot" } } or {}
  elseif list == "BasicMailReceived" then
    return O.MailTake({ sender = str(r.sender), subject = str(r.subject), money = num(r.money, 0), cod = num(r.cod, 0) }, "all")
  elseif list == "BasicMailSent" then
    return O.MailSend(str(r.recipient), str(r.subject), num(r.money, 0), num(r.cod, 0), num(r.sendCost, 0))
  elseif list == "Trades" then
    local out, who = {}, str(r.player) or "Unknown"
    if num(r.moneyIn, 0) > 0 then out[#out + 1] = { kind = "trade", amount = r.moneyIn, source = who, itemCount = cnt(r.itemsIn) } end
    if num(r.moneyOut, 0) > 0 then out[#out + 1] = { kind = "trade", amount = -r.moneyOut, source = who, itemCount = cnt(r.itemsOut) } end
    return out
  elseif list == "Vendoring" then
    local total = num(r.count, 1) * num(r.unitPrice, 0)
    local name = str(r.itemName)
    local vt = r.vendorType
    if total <= 0 then return {} end
    if vt == "sell" then
      return { { kind = "vendor", amount = total, source = O.ItemSource(name, r.count) or "Vendor" } }
    elseif vt == "purchase" then
      return { { kind = "vendor", amount = -total, source = O.ItemSource(name, r.count) or "Vendor" } }
    elseif vt == "buyback" then
      local src = O.ItemSource(name, r.count)
      return { { kind = "vendor", amount = -total, source = src and ("Buyback: " .. src) or "Buyback" } }
    end
    return {}
  elseif list == "TrainingCosts" then
    local m = num(r.money, 0)
    return m > 0 and { { kind = "trainer", amount = -m, source = str(r.item) or str(r.group) or "Training" } } or {}
  elseif list == "Taxis" then
    local m = num(r.money, 0)
    return m > 0 and { { kind = "taxi", amount = -m, source = str(r.target) or "Flight" } } or {}
  elseif list == "VendorRepairs" then
    local m = num(r.money, num(r.cost, 0))
    return m > 0 and { { kind = "repair", amount = -m, source = "Repair" } } or {}
  end
  return {}
end

---------------------------------------------------------------- mapping

-- stores: ordered array of { id = "...", logs = { Invoices, Posting, Failures } }.
-- Returns a plan: { postings, sales, purchases, failures, other (arrays, time ascending),
-- stats = { sales, purchases, postings, failures, other = { quest, loot, mail, trade, vendor, repair, taxi, trainer }, otherSkipped,
-- dup, native, invalid } }.
-- Does not touch the database.
function J.Map(stores)
  local db = A.DB.Get()
  local known = db.importedKeys or {}
  local native = nativeIndex(db)
  local nativeOther = otherIndex(db)
  local stats = { sales = 0, purchases = 0, postings = 0, failures = 0, dup = 0, native = 0, invalid = 0,
    other = { quest = 0, loot = 0, mail = 0, trade = 0, vendor = 0, repair = 0, taxi = 0, trainer = 0 }, otherSkipped = 0 }
  local out = { postings = {}, sales = {}, purchases = {}, failures = {}, other = {} }
  local seen = {}

  -- Key = hash of the identifying fields plus an occurrence number per store, so
  -- identical entries in one store stay distinct and a store re-read keeps its keys.
  local function newKey(occ, parts)
    local base = table.concat(parts, "|")
    occ[base] = (occ[base] or 0) + 1
    return J.Hash(base .. "#" .. occ[base])
  end

  local function accept(key, nkind, name, t, window, pred, after)
    if known[key] or seen[key] then stats.dup = stats.dup + 1; return false end
    seen[key] = true
    if claimNative(native, nkind, name, t, window, pred, after) then
      stats.native = stats.native + 1
      return false
    end
    return true
  end

  local events = {}  -- sales and failures, for pairing with postings

  for _, store in ipairs(stores) do
    local logs, occ = store.logs or {}, {}

    for _, r in ipairs(logs.Posting or {}) do
      local char, house, s = sourceOf(r)
      local t, name = num(r.time), r.itemName
      if not (char and t and type(name) == "string") then
        stats.invalid = stats.invalid + 1
      else
        local count = num(r.count, 1)
        local key = newKey(occ, { "post", t, name, count, num(r.buyout, ""), num(r.bid, ""),
          num(r.deposit, ""), s.character, s.realm or "", s.faction or "" })
        local deposit = num(r.deposit)
        if accept(key, "post", name, t, NATIVE_POST_WINDOW, function(n)
          return n.qty == count and n.deposit == deposit end) then
          -- buyout (else bid) is the unit price: PostItem's arguments are per unit, PostCommodity's is the unit price
          local unit = num(r.buyout, 0) > 0 and r.buyout or num(r.bid, 0)
          local rec = {
            itemName = name, link = type(r.itemLink) == "string" and r.itemLink or nil,
            qty = count, unit = unit, deposit = deposit, state = "imported", remaining = 0,
            char = char, house = house, t = t, src = "journalator", key = key,
          }
          rec.itemID = A.Util.ItemIDFromLink(rec.link)
          out.postings[#out.postings + 1] = rec
          stats.postings = stats.postings + 1
        end
      end
    end

    for _, r in ipairs(logs.Invoices or {}) do
      local char, house, s = sourceOf(r)
      local t, name = num(r.time), r.itemName
      local isSale, isBuy = r.invoiceType == "seller", r.invoiceType == "buyer"
      if not (char and t and type(name) == "string" and (isSale or isBuy)) then
        stats.invalid = stats.invalid + 1
      else
        local count, value = num(r.count, 1), num(r.value, 0)
        local key = newKey(occ, { r.invoiceType, t, name, count, value, num(r.deposit, 0),
          num(r.consignment, 0), s.character, s.realm or "", s.faction or "" })
        local link = type(r.itemLink) == "string" and r.itemLink or nil
        local who = type(r.playerName) == "string" and r.playerName or nil
        if isSale then
          if accept(key, "sale", name, t, NATIVE_BEFORE, function(n)
            return n.qty == count and n.gross == value end, NATIVE_AFTER) then
            local rec = {
              itemName = name, link = link, qty = count, gross = value,
              cut = num(r.consignment, 0), depositBack = num(r.deposit, 0), buyer = who,
              char = char, house = house, t = t, src = "journalator", key = key,
            }
            rec.itemID = A.Util.ItemIDFromLink(link)
            out.sales[#out.sales + 1] = rec
            events[#events + 1] = { kind = "sale", rec = rec }
            stats.sales = stats.sales + 1
          end
        else
          if accept(key, "buy", name, t, NATIVE_BEFORE, function(n)
            return n.qty == count and n.price == value end, NATIVE_AFTER) then
            out.purchases[#out.purchases + 1] = {
              itemName = name, link = link, qty = count, price = value,
              unit = count > 0 and math.floor(value / count) or value, seller = who,
              char = char, house = house, t = t, src = "journalator", key = key,
            }
            stats.purchases = stats.purchases + 1
          end
        end
      end
    end

    for _, r in ipairs(logs.Failures or {}) do
      local char, house, s = sourceOf(r)
      local t, name, kind = num(r.time), r.itemName, r.failedType
      if not (char and t and type(name) == "string" and (kind == "expired" or kind == "cancelled")) then
        stats.invalid = stats.invalid + 1
      else
        local count = num(r.count, 1)
        local key = newKey(occ, { kind, t, name, count, s.character, s.realm or "", s.faction or "" })
        if accept(key, "fail", name, t, NATIVE_BEFORE, function(n)
          return n.qty == count and n.kind == kind end, NATIVE_AFTER) then
          local rec = {
            itemName = name, link = type(r.itemLink) == "string" and r.itemLink or nil,
            qty = count, kind = kind, char = char, house = house, t = t,
            src = "journalator", key = key,
          }
          rec.itemID = A.Util.ItemIDFromLink(rec.link)
          out.failures[#out.failures + 1] = rec
          events[#events + 1] = { kind = kind, rec = rec }
          stats.failures = stats.failures + 1
        end
      end
    end
    for list, entries in pairs(logs) do
      if type(entries) == "table" and not AH_LISTS[list] and type(list) == "string" and #entries > 0 and list ~= "Version" then
        if not OTHER_LISTS[list] then
          stats.otherSkipped = stats.otherSkipped + #entries
        end
      end
    end
    for _, list in ipairs(OTHER_ORDER) do
      for _, r in ipairs(logs[list] or {}) do
        local char, house, s
        if type(r) == "table" then char, house, s = sourceOf(r) end
        local t = char and num(r.time)
        if not t then
          stats.invalid = stats.invalid + 1
        else
          for _, o in ipairs(otherRecords(list, r)) do
            -- repairs were imported as "vendor" before they had their own kind: same key, no duplicates
            local keyKind = o.kind == "repair" and "vendor" or o.kind
            local key = newKey(occ, { "other", keyKind, t, o.amount, o.source, s.character, s.realm or "", s.faction or "" })
            if known[key] or seen[key] then
              stats.dup = stats.dup + 1
            else
              seen[key] = true
              if claimOther(nativeOther, char, o.kind, o.amount, t) then
                stats.native = stats.native + 1
              else
                o.char, o.house, o.t, o.src, o.key = char, house, t, "journalator", key
                out.other[#out.other + 1] = o
                stats.other[o.kind] = stats.other[o.kind] + 1
              end
            end
          end
        end
      end
    end
  end

  local function byTime(a, b) return a.t < b.t end
  for _, list in pairs(out) do table.sort(list, byTime) end
  table.sort(events, function(a, b) return a.rec.t < b.rec.t end)

  -- Pair imported postings with imported sales and failures. Imported postings are
  -- always closed ("sold" / "expired" / "cancelled" / "imported"), never "open",
  -- so they cannot take part in matching of future mail.
  local buckets = {}
  for _, p in ipairs(out.postings) do
    local k = p.char .. "|" .. p.itemName
    buckets[k] = buckets[k] or {}
    table.insert(buckets[k], { rec = p, rem = p.qty })
  end
  for _, e in ipairs(events) do
    local r = e.rec
    local list = buckets[r.char .. "|" .. r.itemName]
    if list then
      local picks, left = {}, r.qty
      for _, b in ipairs(list) do
        if b.rem >= r.qty and b.rec.t <= r.t then picks = { b }; left = 0; break end
      end
      if left > 0 then
        for _, b in ipairs(list) do
          if left <= 0 then break end
          if b.rem > 0 and b.rec.t <= r.t then picks[#picks + 1] = b; left = left - b.rem end
        end
      end
      local need, share = r.qty, nil
      for _, b in ipairs(picks) do
        local n = math.min(need, b.rem)
        if n > 0 then
          if b.rec.deposit and b.rec.qty > 0 then
            share = (share or 0) + b.rec.deposit * n / b.rec.qty
          end
          b.rem = b.rem - n
          need = need - n
          b.rec.state = e.kind == "sale" and "sold" or e.kind
        end
      end
      if picks[1] then
        r._post = picks[1].rec
        if e.kind ~= "sale" and need == 0 and share then r.depositLost = A.Util.Round(share) end
        if e.kind == "sale" and not r.link then r.link = picks[1].rec.link; r.itemID = picks[1].rec.itemID end
      end
    end
  end

  out.stats = stats
  return out
end

---------------------------------------------------------------- applying

local function insert(db, list, rec, importId)
  if rec._post then rec.postingId = rec._post.id; rec._post = nil end
  rec.imp = importId
  A.DB.Stamp(rec, rec.t)
  db.importedKeys[rec.key] = true
  if list == "postings" then db.postings[rec.id] = rec else table.insert(db[list], rec) end
end

-- Inserts a plan in batches of BATCH records, one batch per frame. source names the import in the
-- undo log ("journalator" | "tsm"); every inserted record carries imp = the log id.
function J.Apply(plan, done, source)
  local db = A.DB.Get()
  db.importedKeys = db.importedKeys or {}
  local queue = {}
  for _, name in ipairs({ "postings", "sales", "purchases", "failures", "other" }) do
    for _, rec in ipairs(plan[name] or {}) do queue[#queue + 1] = { name, rec } end
  end
  local i, total = 1, #queue
  if total > 0 then
    -- /fal restore safety undoes the import. Running again after a stopped import keeps the first copy,
    -- which holds the records from before it; a new copy would hold the half-imported state.
    local previous = A.ImportLog.Last(db)
    if previous and previous.partial then previous.partial = nil else A.DB.Safety("before import") end
  end
  local importId = total > 0 and A.ImportLog.Begin(db, source or "journalator", total, time()) or nil
  local nextReport = 0.25
  local function step()
    local last = math.min(i + BATCH - 1, total)
    local ok, err = pcall(function()
      for n = i, last do insert(db, queue[n][1], queue[n][2], importId) end
    end)
    A.Data.Invalidate() -- the batch's records are in: caches built between batches drop (no view refresh until the end)
    if not ok then
      local entry = importId and A.ImportLog.Last(db)
      if entry and entry.id == importId then entry.partial = true end
      say(L["Journalator import stopped: %s (records added so far are kept; run it again to continue)"]:format(tostring(err)))
      A.Data.Changed()
      return done(false)
    end
    i = last + 1
    if i <= total then
      if i / total >= nextReport then
        say(L["Importing... %d%%"]:format(math.floor(i / total * 100)))
        nextReport = nextReport + 0.25
      end
      defer(step)
    else
      if A.Query then for _, name in ipairs({ "sales", "purchases", "failures" }) do A.Query.SortByTime(db[name]) end end
      A.Data.Changed()
      done()
    end
  end
  if total == 0 then A.Data.Changed(); done() else step() end
end

local function summary(st)
  local o = st.other or {}
  return L["Journalator import done: %d sales, %d purchases, %d postings, %d failures added. Other activity added: %d questing, %d looting, %d mail, %d trades, %d vendor, %d repairs, %d taxis, %d trainers. Skipped %d already imported, %d already recorded by AHLedger, %d unusable, %d other activity not tracked."]:format(
    st.sales, st.purchases, st.postings, st.failures, o.quest or 0, o.loot or 0, o.mail or 0, o.trade or 0,
    o.vendor or 0, o.repair or 0, o.taxi or 0, o.trainer or 0,
    st.dup, st.native, st.invalid, st.otherSkipped or 0)
end

-- stores: already decoded (see J.Map). Maps, then applies in batches.
function J.Import(stores, done)
  local plan = J.Map(stores)
  J.Apply(plan, function(ok)
    if ok ~= false then say(summary(plan.stats)) end
    if done then done(ok ~= false and plan.stats or nil) end
  end)
end

---------------------------------------------------------------- reading Journalator

-- Returns true, or false and a reason for the player.
function J.Available()
  if not (type(JOURNALATOR_ARCHIVE) == "table" or type(JOURNALATOR_LOGS) == "table") then
    return false, L["Journalator is not loaded. Enable Journalator for this character and /reload; the saved data of a disabled addon is not available."]
  end
  if not A.DB.ready then return false, L["Forever Auctionator Ledger is not ready yet."] end
  return true
end

-- Decoder from Journalator's embedded libraries: encoded -> table, or nil, err.
local function decoder()
  local stub = LibStub
  local deflate = stub and stub("LibDeflate", true)
  local serialize = stub and stub("LibSerialize", true)
  if not (deflate and serialize) then return nil end
  return function(encoded)
    local compressed = deflate:DecodeForPrint(encoded)
    if not compressed then return nil, L["bad encoding"] end
    local raw = deflate:DecompressDeflate(compressed)
    if not raw then return nil, L["bad compression"] end
    local ok, data = serialize:Deserialize(raw)
    if not ok then return nil, tostring(data) end
    return data
  end
end

-- Archived stores as { id, encoded } (to decode) or { id, logs } (already tables).
local function listStores()
  local list = {}
  local sv = type(JOURNALATOR_ARCHIVE) == "table" and JOURNALATOR_ARCHIVE.stores
  local locked = sv and sv.SometimesLocked
  local liveId, live
  if type(JOURNALATOR_ARCHIVE_TIMES) == "table" and #JOURNALATOR_ARCHIVE_TIMES > 0 then
    liveId = "Logs-" .. JOURNALATOR_ARCHIVE_TIMES[#JOURNALATOR_ARCHIVE_TIMES]
    live = type(Journalator) == "table" and type(Journalator.State) == "table" and Journalator.State.Logs
  end
  if type(locked) == "table" then
    for id, st in pairs(locked) do
      if type(id) == "string" and id:match("^Logs%-") and type(st) == "table" then
        if id == liveId and type(live) == "table" then
          list[#list + 1] = { id = id, logs = live }  -- this session's entries are only in memory
        elseif type(st.data) == "string" then
          list[#list + 1] = { id = id, encoded = st.data }
        end
      end
    end
  end
  if type(JOURNALATOR_LOGS) == "table" then   -- pre-2021 format, plain tables
    list[#list + 1] = { id = "legacy", logs = JOURNALATOR_LOGS }
  end
  table.sort(list, function(a, b) return a.id < b.id end)
  return list
end

-- Decodes every store, one per frame: done(stores) or done(nil, why). quiet: no progress lines in chat.
local function readStores(done, quiet)
  local ok, why = J.Available()
  if not ok then return done(nil, why) end
  local list = listStores()
  if #list == 0 then return done(nil, L["No Journalator history found."]) end
  local decode
  for _, s in ipairs(list) do
    if s.encoded then
      decode = decoder()
      if not decode then
        return done(nil, L["Journalator's libraries (LibDeflate, LibSerialize) not found. Import needs Journalator loaded."])
      end
      break
    end
  end
  if not quiet then say(L["Reading Journalator history (%d archives)..."]:format(#list)) end
  local stores, i = {}, 0
  local function step()
    i = i + 1
    local s = list[i]
    if s.encoded then
      local okd, data, err = pcall(decode, s.encoded)
      if okd and type(data) == "table" then
        stores[#stores + 1] = { id = s.id, logs = data }
      elseif not quiet then
        say(L["Could not read archive %s: %s"]:format(s.id, tostring(okd and err or data)))
      end
    else
      stores[#stores + 1] = s
    end
    if i < #list then
      if not quiet then say(L["Reading archive %d of %d..."]:format(i, #list)) end
      defer(step)
    else
      done(stores)
    end
  end
  defer(step)
end

-- Entry point for /fal import journalator, the button and setup. done(stats) afterwards; done(nil) when it did not
-- run or stopped (the reason is in chat).
function J.Run(done)
  local function refuse(why)
    say(why)
    if done then done(nil) end
  end
  if J.running then return refuse(L["Journalator import is already running."]) end
  J.running = true
  readStores(function(stores, why)
    if not stores then J.running = false; return refuse(why) end
    local function finish(stats)
      J.running = false
      A.Data.Changed()  -- refreshes the button state
      if done then done(stats) end
    end
    local okI, err = pcall(J.Import, stores, finish)
    if not okI then
      J.running = false
      refuse(L["Journalator import failed: %s"]:format(tostring(err)))
    end
  end)
end

-- Dry run of J.Run for setup's count: the same reading and J.Map, nothing applied. done(stats) or done(nil, why).
function J.Preview(done)
  if J.running then return done(nil, L["Journalator import is running."]) end
  readStores(function(stores, why)
    if not stores then return done(nil, why) end
    local ok, plan = pcall(J.Map, stores)
    if not ok then return done(nil, tostring(plan)) end
    done(plan.stats)
  end, true)
end
