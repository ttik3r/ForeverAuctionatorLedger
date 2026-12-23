-- Imports AH history (invoices, postings, failures) and non-AH gold (quests, loot, mail, trades,
-- vendoring, taxis, training costs)
-- from Journalator's saved data.
-- Format notes: docs/journalator-format.md.
--
-- Pipeline: decode one archive store per frame -> Map (pure: normalise, dedupe,
-- pair postings with sales and failures) -> insert in batches per frame.
-- Re-running imports nothing new: every record carries src = "journalator" and a
-- stable key, and the keys are kept in AHLEDGER_DB.importedKeys.
local A = FAL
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

-- Journalator source {character, realm, faction} -> char, house. The realm is the ruleset ("HC" is Hardcore); before
-- 20 Nov 2026 it was the realm's full name, which ends with its ruleset ("CAMWOWUS2Realm8PvP", Util.RealmRuleset). A
-- blank or missing one is "Unknown", the key the repairs fix (never "Name-").
local function sourceOf(r)
  local s = r.source
  if type(s) ~= "table" or type(s.character) ~= "string" then return nil end
  local realm = type(s.realm) == "string" and s.realm ~= "" and s.realm or "Unknown"
  realm = A.Util.RealmRuleset(realm) or realm
  return s.character .. "-" .. realm, realm .. "-" .. (type(s.faction) == "string" and s.faction or "Neutral"), s
end

---------------------------------------------------------------- native lookup

-- Our own records (no src) by item name and by item id, so an imported record can be skipped
-- when the recorder already logged the same mail or posting. Each native record
-- absorbs at most one imported record. keep(src), when given, also indexes the imported records it accepts.
local function nativeIndex(db, keep)
  db = A.Archive.View(db, nil)
  local idx = { sale = {}, buy = {}, fail = {}, post = {} }
  local function put(kind, key, e)
    local l = idx[kind][key]
    if not l then l = {}; idx[kind][key] = l end
    l[#l + 1] = e
  end
  local function add(kind, r)
    if r.src and not (keep and keep(r.src)) then return end
    local e = { r = r } -- one entry under both keys: claimed by name is claimed by id
    if r.itemName then put(kind, r.itemName, e) end
    if type(r.itemID) == "number" then put(kind, r.itemID, e) end
  end
  for _, r in ipairs(db.sales or {}) do add("sale", r) end
  for _, r in ipairs(db.purchases or {}) do add("buy", r) end
  for _, r in ipairs(db.failures or {}) do add("fail", r) end
  for _, r in pairs(A.Archive.Postings(db) or {}) do
    if r.state ~= "pending" then add("post", r) end
  end
  return idx
end

-- Claims the closest unclaimed native record of this kind and name (or item id) that pred accepts and whose time is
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

-- Shared with the TSM and Forever Profiteer imports: index of existing records (keep(src) = also those imports) and
-- the claim step.
J.NativeIndex, J.ClaimNative = nativeIndex, claimNative

-- Our own other-activity records (no src; keep(src) = also those imports) by char|kind|amount; each absorbs one
-- imported record.
local function otherIndex(db, keep)
  local idx = {}
  for _, r in ipairs(A.Archive.OtherList(db)) do
    if (not r.src or (keep and keep(r.src))) and r.kind and r.amount then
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

-- Shared with the Forever Profiteer import.
J.OtherIndex, J.ClaimOther = otherIndex, claimOther

-- One Journalator entry -> list of { kind, amount, source, itemCount?, itemID? } (A.Other mapping rules).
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
    -- The postage line keeps the raw sendCost in its import key (keyAmount): keys saved by imports before the postage was
    -- worked out from it, and by imports of lines the load repair fixed since, still match, so a re-import adds nothing.
    local money, cost = num(r.money, 0), num(r.sendCost, 0)
    local out = O.MailSend(str(r.recipient), str(r.subject), money, num(r.cod, 0), O.SendPostage(cost, money))
    for _, o in ipairs(out) do
      if o.source:find("^Postage to ") then o.keyAmount = -cost end
    end
    return out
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
    -- the item the line is about: its id from the link, and the count (the line's text keeps the name and count as before)
    local id = name and A.Util.ItemIDFromLink(str(r.itemLink)) or nil
    local function line(amount, source)
      return { { kind = "vendor", amount = amount, source = source, itemID = id, itemCount = id and num(r.count, 1) or nil } }
    end
    if vt == "sell" then
      return line(total, O.ItemSource(name, r.count) or "Vendor")
    elseif vt == "purchase" then
      return line(-total, O.ItemSource(name, r.count) or "Vendor")
    elseif vt == "buyback" then
      local src = O.ItemSource(name, r.count)
      return line(-total, src and ("Buyback: " .. src) or "Buyback")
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

---------------------------------------------------------------- pairing

-- Journalator stores no auction duration and no link from an outcome to its posting. An auction runs 24 h at
-- most (Query.DURATION_HOURS) and its mail is logged when it is closed, up to NATIVE_AFTER later.
local MAX_DURATION = 24 * 3600
local PAIR_SPAN = MAX_DURATION + NATIVE_AFTER
local DEPOSIT_SLACK = 1          -- copper: the share of a deposit is rounded
local DEPOSIT_DRIFT = 0.05       -- and the deposit refunded can differ a few percent from the one posted (far below the
                                 -- 4x between two durations, so it still tells them apart)
local TIME_STEP = 1e7            -- above the largest time rank (PAIR_SPAN - MAX_DURATION)

local function byTimeKey(a, b)
  if a.t ~= b.t then return a.t < b.t end
  return (a.key or "") < (b.key or "")
end

-- Rank of posting b for outcome r of q units (lower is better; ranks compare as: deposit, fit, quantity, unit
-- price, time). Deposit: a sale's refunded deposit is the deposit of the units it took (a failure has none to
-- compare). Fit: the posting still holds q units. Quantity: it holds exactly q. Unit price: a sale's gross is
-- unit x q (a failure has no price). Time: how far past a 24 h run the outcome is, so the posting closest before
-- it wins; within the run the oldest wins (the caller scans oldest first and keeps the first of equals).
local function rank(r, sale, q, b)
  local p = b.rec
  local fits = b.rem >= q
  local dep = fits and 0 or 1
  if fits and sale and p.deposit and (p.qty or 0) > 0 then
    local share = p.deposit * q / p.qty
    if math.abs(share - (r.depositBack or 0)) > math.max(DEPOSIT_SLACK, share * DEPOSIT_DRIFT) then dep = 1 end
  end
  local price = (sale and not (p.unit and r.gross == p.unit * q)) and 1 or 0
  local score = ((dep * 2 + (fits and 0 or 1)) * 2 + (b.rem == q and 0 or 1)) * 2 + price
  return score * TIME_STEP + math.max(0, r.t - p.t - MAX_DURATION), fits
end

-- Pairs imported sales and failures with the imported postings they closed, each by character and item, then by
-- deposit, quantity, unit price and time (the posting before the outcome, within an auction's run plus the mail's
-- life). A sale or failure that no single posting holds enough units for takes the best ranked postings until its
-- units are covered; one that even all of them cannot cover stays unpaired. Rebuilds from scratch what the pairing
-- decides, so it can run again over records it paired before:
--   postings: state ("sold" | "expired" | "cancelled" of the last outcome, else "imported"), soldQty, endT (when
--     the last units went) and ah (from a sale of theirs); remaining stays 0 (never open, nothing to match).
--   sales: ah (from their cut); failures: ah (from their postings) and depositLost (the deposit share of the
--     units, as Match does, when a posting gives it, else cleared); both: link and itemID from the posting when
--     they have none.
-- postings, sales, failures: record arrays, any order; failures carry kind. Returns { [outcome] = its first
-- posting }; an outcome holds one link, so a sale that drew on several postings links the first and sets the state
-- of them all.
function J.Pair(postings, sales, failures)
  local links, events, buckets, order = {}, {}, {}, {}
  for _, p in ipairs(postings) do order[#order + 1] = p end
  table.sort(order, byTimeKey)
  for i, p in ipairs(order) do
    p.state, p.soldQty, p.endT, p.ah = "imported", nil, nil, nil
    local k = tostring(p.char) .. "|" .. tostring(p.itemName)
    local bk = buckets[k]
    if not bk then bk = { posts = {}, nextAdd = 1, avail = 0 }; buckets[k] = bk end
    bk.posts[#bk.posts + 1] = { rec = p, rem = p.qty or 0, i = i }
  end
  for _, r in ipairs(sales) do events[#events + 1] = { rec = r, sale = true, kind = "sold", picks = {} } end
  for _, r in ipairs(failures) do
    r.depositLost = nil -- set again below where the pairing covers the units
    events[#events + 1] = { rec = r, kind = r.kind, picks = {} }
  end
  table.sort(events, function(a, b) return byTimeKey(a.rec, b.rec) end)

  -- Per char+item the postings still open and in reach of the outcome form a time-ordered linked list (bk.head ..
  -- bk.tail) with the units they hold (bk.avail). Outcomes come oldest first, so a posting enters the list when it
  -- is not after the outcome, and leaves it for good when it is used up or too old: each posting is touched a few
  -- times in all, and an outcome scans only the open postings in reach (none at all when they cannot cover it).
  local function unlink(bk, e)
    if e.prv then e.prv.nxt = e.nxt else bk.head = e.nxt end
    if e.nxt then e.nxt.prv = e.prv else bk.tail = e.prv end
    e.nxt, e.prv = nil, nil
  end

  for _, e in ipairs(events) do
    local r, q = e.rec, e.rec.qty or 0
    local bk = buckets[tostring(r.char) .. "|" .. tostring(r.itemName)]
    if bk and q > 0 then
      local ps = bk.posts
      while ps[bk.nextAdd] and ps[bk.nextAdd].rec.t <= r.t do
        local b = ps[bk.nextAdd]
        bk.nextAdd = bk.nextAdd + 1
        if b.rem > 0 then
          b.prv = bk.tail
          if bk.tail then bk.tail.nxt = b else bk.head = b end
          bk.tail = b
          bk.avail = bk.avail + b.rem
        end
      end
      while bk.head and r.t - bk.head.rec.t > PAIR_SPAN do
        bk.avail = bk.avail - bk.head.rem
        unlink(bk, bk.head)
      end
      local picks
      if bk.avail >= q then
        local best, bestScore, bestFits
        local b = bk.head
        while b do
          local score, fits = rank(r, e.sale, q, b)
          if not bestScore or score < bestScore then best, bestScore, bestFits = b, score, fits end
          if score == 0 then break end -- nothing ranks above this (the scan is oldest first)
          b = b.nxt
        end
        if bestFits then
          picks = { best }
        else -- no single posting holds q units, but all of them together do: the best ranked first
          local cand = {}
          b = bk.head
          while b do cand[#cand + 1] = { b = b, score = rank(r, e.sale, q, b) }; b = b.nxt end
          table.sort(cand, function(x, y) if x.score ~= y.score then return x.score < y.score end return x.b.i < y.b.i end)
          picks = {}
          for _, c in ipairs(cand) do picks[#picks + 1] = c.b end
        end
      end
      local need, share = q, nil
      for _, b in ipairs(picks or {}) do
        local n = math.min(need, b.rem)
        if n > 0 then
          local p = b.rec
          if p.deposit and (p.qty or 0) > 0 then share = (share or 0) + p.deposit * n / p.qty end
          b.rem, need = b.rem - n, need - n
          bk.avail = bk.avail - n
          p.state = e.kind
          if e.sale then p.soldQty = (p.soldQty or 0) + n end
          if b.rem == 0 then p.endT = r.t; unlink(bk, b) end
          e.picks[#e.picks + 1] = p
        end
      end
      if not e.sale and share and e.picks[1] then r.depositLost = A.Util.Round(share) end
    end
  end

  -- the AH: a sale tells it by its cut, its postings and the failures of those take it from the sale
  for _, e in ipairs(events) do
    if e.sale then
      e.rec.ah = A.Util.AHFromCut(e.rec.gross, e.rec.cut)
      for _, p in ipairs(e.picks) do p.ah = p.ah or e.rec.ah end
    end
  end
  for _, e in ipairs(events) do
    local r, first = e.rec, e.picks[1]
    if not e.sale then
      r.ah = nil
      for _, p in ipairs(e.picks) do r.ah = r.ah or p.ah end
    end
    if first then
      links[r] = first
      if not r.link then r.link = first.link end
      r.itemID = r.itemID or first.itemID
    end
  end
  return links
end

-- Pairs again the imported records already in the save (DB STEPS "journalatorPairs"): earlier imports paired the
-- oldest posting first and linked a sale to its first posting only, which left sales and failures on the wrong post
-- (a different deposit, quantity or price), posts with no outcome and no AH tag, and posts marked sold or expired
-- with nothing linked to them. Only records with src = "journalator" are read or changed, live and archived; ours
-- are never touched, and neither is a posting that a record of another origin closed (a recorded sale or failure
-- of ours can close an imported post that was still up when it was imported): it keeps its state and its tags and
-- no imported outcome is paired with it. Also puts the other-activity lists in time order (an import left them out
-- of it). Running it again changes nothing.
function J.Relink(db)
  db = db or A.DB.Get()
  local cand, sales, fails, claimed = {}, {}, {}, {}
  local function gather(m)
    for _, p in pairs(type(m.postings) == "table" and m.postings or {}) do
      if type(p) == "table" and p.src == "journalator" then cand[#cand + 1] = p end
    end
    for _, r in ipairs(type(m.sales) == "table" and m.sales or {}) do
      if r.src == "journalator" then sales[#sales + 1] = r elseif r.postingId then claimed[r.postingId] = true end
    end
    for _, r in ipairs(type(m.failures) == "table" and m.failures or {}) do
      if r.src == "journalator" then fails[#fails + 1] = r elseif r.postingId then claimed[r.postingId] = true end
    end
  end
  gather(db)
  local months = type(db.archive) == "table" and db.archive or {}
  for _, m in pairs(months) do if type(m) == "table" then gather(m) end end
  local posts = {}
  for _, p in ipairs(cand) do
    if not claimed[p.id] then posts[#posts + 1] = p end
  end
  if #posts + #sales + #fails > 0 then
    local links = J.Pair(posts, sales, fails)
    for _, list in ipairs({ sales, fails }) do
      for _, r in ipairs(list) do
        local p = links[r]
        r.postingId = p and p.id or nil
      end
    end
  end
  if A.Query then
    A.Query.SortByTime(db.other)
    for _, m in pairs(months) do
      if type(m) == "table" and type(m.other) == "table" then A.Query.SortByTime(m.other) end
    end
  end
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
  -- Forever Profiteer records too: their keys are not ours, so the same mail or quest would count twice
  local function profiteer(src) return src == "profiteer" end
  local native = nativeIndex(db, profiteer)
  local nativeOther = otherIndex(db, profiteer)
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
            local keyKind, keyAmount = o.kind == "repair" and "vendor" or o.kind, o.keyAmount or o.amount
            o.keyAmount = nil
            local key = newKey(occ, { "other", keyKind, t, keyAmount, o.source, s.character, s.realm or "", s.faction or "" })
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

  -- Imported postings are always closed ("sold" / "expired" / "cancelled" / "imported"), never "open",
  -- so they cannot take part in matching of future mail.
  local links = J.Pair(out.postings, out.sales, out.failures)
  for _, list in ipairs({ out.sales, out.failures }) do
    for _, r in ipairs(list) do r._post = links[r] end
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
-- undo log ("journalator" | "tsm"); every inserted record carries imp = the log id. plan.keys: more keys to keep as
-- imported, for records already in the save (the Forever Profiteer import's new key for one an older key matched).
function J.Apply(plan, done, source)
  local db = A.DB.Get()
  db.importedKeys = db.importedKeys or {}
  for _, key in ipairs(plan.keys or {}) do db.importedKeys[key] = true end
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
      -- sales, purchases, failures and other activity are read in time order (Query.Filter skips the old
      -- records of a sorted list); an import that brings older records leaves a list out of order
      if A.Query then for _, name in ipairs({ "sales", "purchases", "failures", "other" }) do A.Query.SortByTime(db[name]) end end
      A.Data.Changed()
      done()
    end
  end
  if total == 0 then A.Data.Changed(); done() else step() end
end

local function summary(st)
  local o = st.other or {}
  return L["Journalator import done: %d sales, %d purchases, %d postings, %d failures added. Other activity added: %d questing, %d looting, %d mail, %d trades, %d vendor, %d repairs, %d taxis, %d trainers. Skipped %d already imported, %d already recorded by FAL, %d unusable, %d other activity not tracked."]:format(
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
