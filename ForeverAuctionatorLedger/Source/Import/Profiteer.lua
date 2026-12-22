-- Imports the ledger of Forever Profiteer (another WoW: Forever gold add-on) from its saved data: AH sales, purchases,
-- deposits (as past postings), expiries and cancels, and its other gold (vendors, repairs, mail, quests, loot, trades,
-- flights, training). Format notes: docs/profiteer-format.md.
--
-- Pure mapping (offline tests), applied through the Journalator importer's batch writer, so every import shares dedupe
-- keys and the undo log. Re-running imports nothing new: every record carries src = "profiteer" and a key (a hash of
-- the fields Profiteer never rewrites after it logs an entry), kept in AHLEDGER_DB.importedKeys.
local A = FAL
local L = A.L
local J = A.JImport
local P = {}
A.ProfiteerImport = P

P.running = false

-- Profiteer logs a sale, expiry or cancel when its mail is read: later than our record by up to the mail's life, and
-- earlier by little. A purchase is logged when it is made (or from its mail), a deposit when its gold leaves.
local BEFORE, AFTER = 2 * 3600, 31 * 86400
local POST_WINDOW = 300
-- Profiteer folds looted gold into one entry per character while loots come within 15 minutes of each other.
local LOOT_FOLD = 900

local AH_OF = { f = "faction", bw = "blackwater" }
local DURATION_OF = { [2] = 1, [8] = 2, [24] = 3 } -- Profiteer's hours -> our posting duration (Query.DURATION_HOURS)

-- Profiteer's other gold types -> our other-activity kind and the sign of its amount.
local OTHER = {
  vsale = { "vendor", 1 }, vbuy = { "vendor", -1 }, repair = { "repair", -1 },
  mailin = { "mail", 1 }, mailout = { "mail", -1 }, quest = { "quest", 1 }, loot = { "loot", 1 },
  tradein = { "trade", 1 }, tradeout = { "trade", -1 }, flight = { "taxi", -1 }, train = { "trainer", -1 },
  otherin = { "other", 1 }, otherout = { "other", -1 },
}

local function num(v) return type(v) == "number" and v or nil end
local function str(v) return type(v) == "string" and v ~= "" and v or nil end

---------------------------------------------------------------- characters

-- The ruleset a Profiteer realm ends with ("CAMWOWUS2Realm8PvP": the game's realm name without spaces), longest first.
local RULESET_TAILS = { "RPPvP", "Hardcore", "Normal", "PvP", "PvE", "RP" }

-- Profiteer's character key ("First Surname-<realm>") -> our key ("First Surname-<ruleset>") and the ruleset; nil for a
-- key with no name.
function P.Char(key)
  if type(key) ~= "string" then return nil end
  local name, realm = key:match("^(.-)%-([^%-]*)$")
  if not name then name, realm = key, "" end
  name = name:gsub("^%s+", ""):gsub("%s+$", "")
  if name == "" or name == "?" then return nil end
  local U = A.Util
  local rs = U.RulesetName(realm)
  if not rs then
    for _, tail in ipairs(RULESET_TAILS) do
      if realm:sub(-#tail) == tail then rs = U.RulesetName(tail); break end
    end
  end
  rs = rs or U.KnownRuleset() or ((realm ~= "" and realm ~= "?") and realm) or "Unknown"
  return name .. "-" .. rs, rs
end

---------------------------------------------------------------- amounts

-- "AH cut 1g 2s 3c" (a sale's note) -> 10203; nil without one.
function P.Cut(note)
  local text = type(note) == "string" and note:match("^AH cut (.+)$")
  if not text then return nil end
  local total, found = 0, false
  for n, unit in text:gmatch("(%d+)([gsc])") do
    total = total + tonumber(n) * (unit == "g" and 10000 or unit == "s" and 100 or 1)
    found = true
  end
  return found and total or nil
end

-- The AH cut of a sale whose mail brought net (gross - cut, deposit back taken off) and whose cut is not noted: the
-- learned cut (faction AH: the AH is not known either), rounded. nil for no gold.
function P.EstimatedCut(net)
  if not (type(net) == "number" and net > 0) then return nil end
  return math.floor(net / (1 - A.Util.Cut(nil)) + 0.5) - net
end

-- A purchase whose price Profiteer never had: read from its mail alone, which gives a stackable's count as its cost.
local function noPrice(tx, qty)
  if tx.note == "price not in the mail" then return true end
  return qty > 1 and tx.amount == qty and tx.await == nil
end

-- A purchase's parts: one per price tier when its tiers add up to what it cost, else the whole.
local function buyParts(tx, qty)
  local tiers, parts, total, units = tx.tiers, {}, 0, 0
  if type(tiers) == "table" and #tiers > 1 then
    for _, tier in ipairs(tiers) do
      local each, n = type(tier) == "table" and num(tier[1]), type(tier) == "table" and num(tier[2])
      if not (each and n and n > 0 and each >= 0) then parts = nil; break end
      parts[#parts + 1] = { qty = n, price = each * n }
      total, units = total + each * n, units + n
    end
    if parts and total == tx.amount and units == qty then return parts end
  end
  return { { qty = qty, price = tx.amount } }
end

local function itemName(tx)
  if str(tx.name) then return tx.name end
  local id = num(tx.itemID)
  if not id then return nil end
  local n
  if C_Item and C_Item.GetItemNameByID then
    local ok, r = pcall(C_Item.GetItemNameByID, id)
    if ok and type(r) == "string" and r ~= "" then n = r end
    if not n and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
  end
  return n or ("Item " .. id)
end

-- An other-gold entry's source text, in the forms A.Other stores (Other.SourceText shows them).
local function otherSource(tx)
  local O, ty = A.Other, tx.type
  local who = str(tx.other) or "Unknown"
  if ty == "vsale" or ty == "vbuy" then return O.ItemSource(itemName(tx), tx.qty) or "Vendor" end
  if ty == "repair" then return "Repair" end
  if ty == "mailin" then return who end
  if ty == "mailout" then
    -- Profiteer keeps postage and gold sent apart only by amount: a whole number of postages is postage
    local postage = tx.amount <= O.POSTAGE * O.MAIL_ATTACHMENTS and tx.amount % O.POSTAGE == 0
    return (postage and "Postage to " or "To ") .. who
  end
  if ty == "quest" then return str(tx.note) or "Quest" end
  if ty == "loot" then return str(tx.other) or "Loot" end
  if ty == "tradein" or ty == "tradeout" then return who end
  if ty == "flight" then return "Flight" end
  if ty == "train" then return "Training" end
  return "Unattributed"
end

---------------------------------------------------------------- native lookup

-- Times of the looted gold already in the save, per character, ascending.
local function lootTimes(db)
  local by = {}
  for _, r in ipairs(A.Archive.OtherList(db)) do
    if r.kind == "loot" and type(r.t) == "number" then
      local l = by[tostring(r.char)]
      if not l then l = {}; by[tostring(r.char)] = l end
      l[#l + 1] = r.t
    end
  end
  for _, l in pairs(by) do table.sort(l) end
  return by
end

-- Any loot of char in [from, to]?
local function lootIn(times, from, to)
  if not times then return false end
  local lo, hi = 1, #times
  while lo <= hi do -- first time >= from
    local mid = math.floor((lo + hi) / 2)
    if times[mid] < from then lo = mid + 1 else hi = mid - 1 end
  end
  return times[lo] ~= nil and times[lo] <= to
end

---------------------------------------------------------------- mapping

-- ledger: Profiteer's ledger table ({ tx = { entries }, chars = { [key] = { faction } } }).
-- Returns a plan: { postings, sales, purchases, failures, other (arrays, time ascending), stats = { sales, purchases,
-- postings, failures, other = { [kind] = n }, dup, native, invalid, xeDays } }. Does not touch the database.
function P.Map(ledger)
  local db = A.DB.Get()
  local known = db.importedKeys or {}
  -- Ours and other imports' records; not earlier Profiteer ones, which its keys already skip (claiming them would drop
  -- a new sale identical to one imported before)
  local function notProfiteer(src) return src ~= "profiteer" end
  local native = J.NativeIndex(db, notProfiteer)
  local nativeOther = J.OtherIndex(db, notProfiteer)
  local loots = lootTimes(db)
  local stats = { sales = 0, purchases = 0, postings = 0, failures = 0, dup = 0, native = 0, invalid = 0, xeDays = 0,
    other = {} }
  local out = { postings = {}, sales = {}, purchases = {}, failures = {}, other = {} }
  local chars = type(ledger) == "table" and type(ledger.chars) == "table" and ledger.chars or {}
  local txs = type(ledger) == "table" and type(ledger.tx) == "table" and ledger.tx or {}
  local seen, occ, occOld, aliases, now = {}, {}, {}, {}, time()

  -- Key = hash of what Profiteer never rewrites (type, time, character, item, a purchase's tier) plus an occurrence
  -- number, so identical entries (three of one item sold to a vendor in the same second) stay distinct. Not the
  -- amount or count: Profiteer settles a purchase at the gold that left (dropping its tiers), joins a stack part bought
  -- a moment later, cuts an old group of non-stacking auctions to one, and folds loot into its last entry (imported
  -- only once it can no longer grow, below). The character is ours: Profiteer respells realms in its keys.
  -- Second value: the key 0.1.7 saved (amount and count in it), so what it imported still counts as imported; such a
  -- hit hands its new key to J.Apply (plan.keys), so the entry stays known once Profiteer rewrites it.
  -- The occurrence number counts only entries that reach a key: an unusable purchase (price not known) settled later
  -- shifts a same-time sibling of the same item to #2. Rare (two purchases of one item in one second); left as is.
  -- (from the checked values: a field of the wrong type must not stop the whole import)
  local function newKey(tx, t, char, amount, part)
    local base = table.concat({ "profiteer2", tx.type, t, char, num(tx.itemID) or str(tx.name) or "", part or "" }, "|")
    local old = table.concat({ "profiteer", tx.type, t, tx.char, amount, num(tx.itemID) or "",
      str(tx.name) or "", num(tx.qty) or "", part or "" }, "|")
    occ[base], occOld[old] = (occ[base] or 0) + 1, (occOld[old] or 0) + 1
    return J.Hash(base .. "#" .. occ[base]), J.Hash(old .. "#" .. occOld[old])
  end
  local function fresh(key, old)
    if known[key] or seen[key] then stats.dup = stats.dup + 1; return false end
    seen[key] = true
    if known[old] then aliases[#aliases + 1] = key; stats.dup = stats.dup + 1; return false end
    return true
  end
  -- by item id first: a name the client has not loaded yet is "Item <id>", which no native name matches
  local function claim(kind, rec, window, pred, after)
    local ok = (rec.itemID and J.ClaimNative(native, kind, rec.itemID, rec.t, window, pred, after))
      or J.ClaimNative(native, kind, rec.itemName, rec.t, window, pred, after)
    if ok then stats.native = stats.native + 1 end
    return ok
  end

  for _, tx in ipairs(txs) do
    local char, rs, ty, t, amount
    if type(tx) == "table" then
      char, rs = P.Char(tx.char)
      ty, t, amount = tx.type, num(tx.t), num(tx.amount) or 0
    end
    local other = char and OTHER[ty]
    local name = char and not other and itemName(tx)
    if not (char and t and amount >= 0 and (other or name)) then
      stats.invalid = stats.invalid + 1
    else
      local info = chars[tx.char]
      local faction = type(info) == "table" and str(info.faction) or "Neutral"
      local base = { itemName = name, itemID = num(tx.itemID), char = char, house = rs .. "-" .. faction, t = t,
        src = "profiteer" }
      local function rec(fields)
        local r = {}
        for k, v in pairs(base) do r[k] = v end
        for k, v in pairs(fields) do r[k] = v end
        return r
      end
      local qty = math.floor(num(tx.qty) or 1)
      if tx.xe and type(tx.note) == "string" and tx.note:find("day total$") then
        -- XE's older days, which Profiteer's /fp importxe brought in as one sum per source and item at noon: not
        -- single events (a "sale" of a day's units at their summed gold)
        stats.xeDays = stats.xeDays + 1
      elseif ty == "sale" then
        local refund = num(tx.refund) or 0
        local cut = P.Cut(tx.note)
        -- (Profiteer's sync drops the cut note: the learned cut of what reached the mail, never 0)
        local est = not cut and tx.synced and P.EstimatedCut(amount - refund) or nil
        cut = cut or est or 0
        local gross = amount - refund + cut
        local key, old = newKey(tx, t, char, amount)
        if qty <= 0 or gross <= 0 then stats.invalid = stats.invalid + 1
        elseif fresh(key, old) then
          -- (_ah false: no AH logged and no cut noted to tell it by, so the sale keeps none)
          local ah = AH_OF[tx.ah]
          if ah == nil and (cut == 0 or est) then ah = false end
          local r = rec({ qty = qty, gross = gross, cut = cut, depositBack = refund, buyer = str(tx.other), key = key,
            _ah = ah })
          if not claim("sale", r, BEFORE, function(n)
            return n.qty == qty and (n.gross == gross or (n.gross or 0) - (n.cut or 0) == gross - cut) end, AFTER) then
            out.sales[#out.sales + 1] = r
            stats.sales = stats.sales + 1
          end
        end
      elseif ty == "buy" then
        if qty <= 0 or amount <= 0 or noPrice(tx, qty) then stats.invalid = stats.invalid + 1
        else
          for i, part in ipairs(buyParts(tx, qty)) do
            local key, old = newKey(tx, t, char, amount, i)
            if fresh(key, old) then
              local q, price = part.qty, part.price
              local r = rec({ qty = q, price = price, unit = math.floor(price / q), seller = str(tx.other),
                ah = AH_OF[tx.ah], key = key })
              if not claim("buy", r, BEFORE, function(n) return n.qty == q and n.price == price end, AFTER) then
                out.purchases[#out.purchases + 1] = r
                stats.purchases = stats.purchases + 1
              end
            end
          end
        end
      elseif ty == "deposit" then
        -- (deposits saved before Profiteer 0.5.5 have no count: they can't be told apart or paired)
        local key, old = newKey(tx, t, char, amount)
        if not num(tx.qty) or qty <= 0 or not num(tx.itemID) then stats.invalid = stats.invalid + 1
        elseif fresh(key, old) then
          local r = rec({ qty = qty, deposit = amount, duration = DURATION_OF[tx.hours], state = "imported",
            remaining = 0, key = key, _ah = AH_OF[tx.ah] })
          if not claim("post", r, POST_WINDOW, function(n) return n.qty == qty and n.deposit == amount end) then
            out.postings[#out.postings + 1] = r
            stats.postings = stats.postings + 1
          end
        end
      elseif ty == "expired" or ty == "cancelled" then
        local key, old = newKey(tx, t, char, amount)
        if qty <= 0 then stats.invalid = stats.invalid + 1
        elseif fresh(key, old) then
          local r = rec({ qty = qty, kind = ty, key = key, _ah = AH_OF[tx.ah] })
          if not claim("fail", r, BEFORE, function(n) return n.qty == qty and n.kind == ty end, AFTER) then
            out.failures[#out.failures + 1] = r
            stats.failures = stats.failures + 1
          end
        end
      elseif ty == "loot" and tx == txs[#txs] and not tx.synced and now - t < LOOT_FOLD then
        -- Profiteer still folds loot into its last entry (not one from another computer): left for a later import,
        -- so the entry is final when it comes in
      elseif other then
        local key, old = newKey(tx, t, char, amount)
        if amount <= 0 then stats.invalid = stats.invalid + 1
        elseif fresh(key, old) then
          local kind, signed, source = other[1], other[2] * amount, otherSource(tx)
          local folded = kind == "loot" and (num(tx.n) or 1) > 1
          if J.ClaimOther(nativeOther, char, kind, signed, t)
            or (folded and lootIn(loots[char], t - LOOT_FOLD, t + 60)) then
            stats.native = stats.native + 1
          else
            -- Gold between your own characters, as Profiteer's sync marks it without the name: a transfer (postage
            -- stays a cost)
            if tx.own == true and kind == "mail" and not source:find("^Postage to ") then kind = "transfer" end
            local vendor = kind == "vendor" and num(tx.itemID)
            out.other[#out.other + 1] = { kind = kind, amount = signed, source = source, char = char,
              house = base.house, t = t, src = "profiteer", key = key, itemID = vendor or nil,
              itemCount = vendor and num(tx.qty) or nil }
            stats.other[kind] = (stats.other[kind] or 0) + 1
          end
        end
      else
        stats.invalid = stats.invalid + 1
      end
    end
  end

  local function byTime(a, b) return a.t < b.t end
  for _, list in pairs(out) do table.sort(list, byTime) end

  -- Imported postings are always closed (sold, expired, cancelled or imported), never open. The AH Profiteer logged
  -- (its mail's sender, or the AH open at the post) wins over the one J.Pair reads from a sale's cut; a sale with no cut
  -- noted (0, or estimated) has none to read, so J.Pair does not see it.
  local cuts = {}
  for _, r in ipairs(out.sales) do
    if r._ah == false then cuts[r] = r.cut; r.cut = nil end
  end
  local links = J.Pair(out.postings, out.sales, out.failures)
  for r, cut in pairs(cuts) do r.cut = cut end
  for _, list in ipairs({ out.postings, out.sales }) do
    for _, r in ipairs(list) do
      if r._ah ~= nil then r.ah = r._ah or nil end
      r._ah = nil
    end
  end
  for _, r in ipairs(out.failures) do
    r._post = links[r]
    if r._ah then r.ah = r._ah elseif r._post then r.ah = r._post.ah end
    r._ah = nil
  end
  for _, r in ipairs(out.sales) do r._post = links[r] end

  out.stats, out.keys = stats, aliases
  return out
end

---------------------------------------------------------------- reading Profiteer

-- Profiteer's ledger from its saved data, or nil.
function P.Ledger()
  local sv = rawget(_G, "ForeverProfiteerDB")
  local l = type(sv) == "table" and sv.ledger
  if type(l) == "table" and type(l.tx) == "table" then return l end
end

-- Returns true, or false and a reason for the player.
function P.Available()
  if not P.Ledger() then
    return false, L["Forever Profiteer's ledger is not loaded. Enable Forever Profiteer for this character and /reload."]
  end
  if not A.DB.ready then return false, L["Forever Auctionator Ledger is not ready yet."] end
  return true
end

-- Records a plan adds.
function P.NewRecords(st)
  local n = st.sales + st.purchases + st.postings + st.failures
  for _, v in pairs(st.other) do n = n + v end
  return n
end

function P.Summary(st)
  local o = 0
  for _, v in pairs(st.other) do o = o + v end
  local s = L["%d sales, %d purchases, %d postings, %d failures, %d other gold added. Skipped %d already imported, %d already recorded, %d unusable."]:format(
    st.sales, st.purchases, st.postings, st.failures, o, st.dup, st.native, st.invalid)
  if (st.xeDays or 0) > 0 then
    s = s .. " " .. L["Skipped %d day totals from XE (a sum per day, not single entries)."]:format(st.xeDays)
  end
  return s
end

-- Maps ledger and applies it. done(stats) afterwards; done(nil) when it stopped.
function P.Import(ledger, done)
  local plan = P.Map(ledger)
  J.Apply(plan, function(ok)
    if ok ~= false then A.Print(L["Forever Profiteer import done: %s"]:format(P.Summary(plan.stats))) end
    if done then done(ok ~= false and plan.stats or nil) end
  end, "profiteer")
end

-- Entry point for /fal import profiteer, the Settings button and setup. done(stats) afterwards; done(nil) when it did
-- not run or stopped (the reason is in chat).
function P.Run(done)
  local function refuse(why)
    A.Print(why)
    if done then done(nil) end
  end
  if P.running then return refuse(L["Forever Profiteer import is already running."]) end
  local ok, why = P.Available()
  if not ok then return refuse(why) end
  P.running = true
  local okI, err = pcall(P.Import, P.Ledger(), function(stats)
    P.running = false
    A.Data.Changed() -- refreshes the button state
    if done then done(stats) end
  end)
  if not okI then
    P.running = false
    refuse(L["Forever Profiteer import failed: %s"]:format(tostring(err)))
  end
end

-- Dry run for setup's count: P.Map's plan stats, nothing applied. stats, or nil and why.
function P.Preview()
  local ok, why = P.Available()
  if not ok then return nil, why end
  local okM, plan = pcall(P.Map, P.Ledger())
  if not okM then return nil, tostring(plan) end
  return plan.stats
end
