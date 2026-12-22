-- Other activity (not the auction house): quest gold, looted gold, mail money, trade gold, vendor
-- sales/purchases/repairs, flight costs and trainer costs.
-- Pure helpers (no frames, no Blizzard calls) so they test offline; Recorder/OtherGold.lua feeds them.
-- Records: AHLEDGER_DB.other = { {id, t, char, house, kind, amount (+in / -out), source, itemCount?, itemID?} }
-- kind = "quest" | "loot" | "mail" | "trade" | "vendor" | "repair" | "taxi" | "trainer" | "respec" | "transfer" | "other"
-- ("other": unexplained change after an addon restriction, or "Unattributed": a change no recorder explains, with
-- `detail` = what was open: a facility ("Bank", "Guild bank", "Barber", "Stable master") or the NPC's name; or a big
-- spend with its own name: "Dual spec", "Mount: <item>").
-- "transfer": Kind() reports it for a mail or trade whose counterparty is one of your own characters (gold moving
-- between your characters is not income); stored only by the Forever Profiteer import, for mail its sync marks as
-- between your characters without the name. Net worth is unaffected.
local A = FAL
local L = A.L
local U = A.Util
local O = {}
A.Other = O

-- chip: the Activity filter chip the kind shows under (default: its own); the row keeps its own type badge.
-- color: the kind's category colour token (UI/Themes.lua cat*); spending (repairs, taxis, trainers, respecs) shares one.
O.KINDS = {
  { key = "quest", label = L["Questing"], color = "catQuest" },
  { key = "loot", label = L["Looting"], color = "catLoot" },
  { key = "mail", label = L["Mail"], color = "catMail", chip = "other" },
  { key = "trade", label = L["Trades"], color = "catTrade" },
  { key = "vendor", label = L["Vendors"], color = "catVendor" },
  { key = "repair", label = L["Repairs"], color = "catSpend" },
  { key = "taxi", label = L["Taxis"], color = "catSpend", chip = "other" },
  { key = "trainer", label = L["Trainers"], color = "catSpend" },
  { key = "respec", label = L["Respecs"], color = "catSpend", chip = "other" },
  { key = "transfer", label = L["Transfers"], color = "catOther" },
  { key = "other", label = L["Other"], color = "catOther" },
}
-- KIND_LABEL: the label shown; KIND_NAME: the same in English, for CSV exports.
O.KIND_NAME = { quest = "Questing", loot = "Looting", mail = "Mail", trade = "Trades", vendor = "Vendors",
  repair = "Repairs", taxi = "Taxis", trainer = "Trainers", respec = "Respecs", transfer = "Transfers", other = "Other" }
O.KIND_LABEL = {}
for _, k in ipairs(O.KINDS) do O.KIND_LABEL[k.key] = k.label end

O.WINDOW = 10 -- seconds: quest fallback attribution, trade complete/close pairing, dedupe memory
O.LOOT_WINDOW = 1.5 -- seconds: chat money line vs loot slot of the same amount

-- ## Own characters --------------------------------------------------------------------------

-- Bare lowercase name of a character key or sender ("Name-Realm", "Name-", "Name" -> "name").
local function bare(name)
  if type(name) ~= "string" then return nil end
  local n = name:match("^([^%-]*)") or name
  return n ~= "" and n:lower() or nil
end

-- Set of your own characters' bare lowercase names, from db.gold / inv / worth keys and the ignored list. Forever names
-- can have two parts, and a character can be keyed without its surname (the client answers "Aldric" / "Stonehand", the
-- surname as the realm, and no record has the full name yet), so a key also stands for the other forms of its name:
--   "Aldric-Stonehand" -> "aldric stonehand" (a realm part that is no ruleset, "" or Unknown is the surname);
--   "Aldric-PvP", "Aldric-" -> " aldric" (the leading space): "Aldric" with any surname, but only while no key carries
--   a full name starting with Aldric: once the full name is known, a stranger "Aldric Other" stays a stranger;
--   "Aldric Stonehand-PvP" -> "aldric" = "first": the first name alone.
function O.OwnSet(db)
  local set, full, any = {}, {}, {}
  local function add(c)
    if U.Unreachable(c) then return end -- no mail or trade can come from it (Hardcore, Self-Found: FAL-649)
    local n = bare(c)
    if not n then return end
    set[n] = true
    local first = n:match("^(%S+) ")
    if first then
      full[first] = true
      if not set[first] then set[first] = "first" end
      return
    end
    local realm = c:match("%-(.*)$") or ""
    if realm == "" or realm == "Unknown" or U.RulesetName(realm) then any[n] = true
    else
      full[n] = true
      set[n .. " " .. realm:lower()] = true
    end
  end
  for _, t in ipairs({ "gold", "inv", "worth" }) do
    for c in pairs((db and db[t]) or {}) do add(c) end
  end
  for c in pairs(((db and db.settings) or {}).ignoredChars or {}) do add(c) end
  for n in pairs(any) do
    if not full[n] then set[" " .. n] = true end
  end
  return set
end

-- True when name (bare or Name-Realm, any case) is one of your own characters. `set` = a prebuilt OwnSet.
function O.IsOwn(name, set)
  local n = bare(name)
  if not n then return false end
  set = set or O.OwnSet(A.DB.Get())
  if set[n] then return true end
  local first = n:match("^(%S+) ")
  return first ~= nil and set[" " .. first] == true
end

-- Name behind a mail or trade record's source: "Bob: subject", "COD to Bob: s", "To Bob: s", "Bob".
-- Postage ("Postage to Bob") has none: it stays mail.
local function counterparty(source)
  if type(source) ~= "string" or source:find("^Postage to ") then return nil end
  -- Forever names can have two parts ("Aldric Stonehand"), so take everything up to the colon.
  local n = source:match("^COD to ([^:]+)") or source:match("^To ([^:]+)") or source:match("^([^:]+)")
  return n and (n:gsub("^%s+", ""):gsub("%s+$", "")) or nil
end

-- Effective kind of a record (pure, idempotent): "transfer" for own-character mail and trades, else its kind.
function O.Kind(r, set)
  if r.kind == "transfer" then return "transfer" end
  if r.kind ~= "mail" and r.kind ~= "trade" then return r.kind end
  return O.IsOwn(counterparty(r.source), set) and "transfer" or r.kind
end

-- The fallback sources a record stores in English (the stored text is never changed), by the player's language.
local SOURCE_TEXT = { Unknown = L["Unknown"], Quest = L["Quest"], Loot = L["Loot"], Vendor = L["Vendor"], Repair = L["Repair"],
  ["Talent respec"] = L["Talent respec"], Riding = L["Riding"], ["group share"] = L["group share"],
  Buyback = L["Buyback"], ["Unexplained (restricted)"] = L["Unexplained (restricted)"], Unattributed = L["Unattributed"],
  ["Dual spec"] = L["Dual spec"], Mount = L["Mount"] }
-- The facilities an Unattributed line names (stored in English as its detail; an NPC's name is shown as it is).
local DETAIL_TEXT = { Bank = L["Bank"], ["Guild bank"] = L["Guild bank"], Barber = L["Barber"], ["Stable master"] = L["Stable master"] }
-- A folded row's label (Fold: "Looted × 12"), by the kind of its rows.
local FOLD_TEXT = { loot = { Looted = L["Looted × %s"], ["Group share"] = L["Group share × %s"] },
  vendor = { Sold = L["Sold × %s"] },
  trainer = { Trained = L["Trained × %s"] }, repair = { Repair = L["Repair × %s"] },
  other = { ["Unexplained (restricted)"] = L["Unexplained (restricted) × %s"] } }

-- A record's source as shown: the stored English fallback or form ("Buyback: item", a folded "Looted \195\151 3", and for
-- mail "To Bob: subject", "COD to Bob: subject", "Postage to Bob") in the player's language; anything else (an item, a
-- quest or character name, a mail subject) is returned as it is.
function O.SourceText(source, kind)
  if type(source) ~= "string" then return source end
  local direct = SOURCE_TEXT[source]
  if direct then return direct end
  local detail = source:match("^Unattributed: (.+)$")
  if detail then return L["Unattributed"] .. ": " .. (DETAIL_TEXT[detail] or detail) end
  local item = kind == "vendor" and source:match("^Buyback: (.+)$")
  if item then return L["Buyback: %s"]:format(item) end
  item = kind == "other" and source:match("^Mount: (.+)$")
  if item then return L["Mount: %s"]:format(item) end
  local head, n = source:match("^(.-) \195\151 (%d+)$")
  local fmt = head and FOLD_TEXT[kind] and FOLD_TEXT[kind][head]
  if fmt then return fmt:format(n) end
  if kind == "mail" or kind == "transfer" then
    local who = source:match("^Postage to (.+)$")
    if who then return L["Postage to %s"]:format(who == "Unknown" and L["Unknown"] or who) end
    local rest
    who, rest = source:match("^COD to ([^:]+)(.*)$")
    if who then return L["COD to %s"]:format(who == "Unknown" and L["Unknown"] or who) .. rest end
    who, rest = source:match("^To ([^:]+)(.*)$")
    if who then return L["To %s"]:format(who == "Unknown" and L["Unknown"] or who) .. rest end
    who, rest = source:match("^(Unknown)(.*)$")
    if who and (rest == "" or rest:sub(1, 2) == ": ") then return L["Unknown"] .. rest end
  elseif kind == "trade" and source == "Unknown" then
    return L["Unknown"]
  end
  return source
end

-- The item a vendor or mount line is about, read from its source text: name, count (1 when the text has none) and prefix
-- ("Buyback", "Mount", else nil). nil for a line that names no item: the generic fallbacks ("Vendor", "Buyback", "Mount"),
-- the label of a folded run, any other kind. A line recorded since FAL-601 also keeps the item's id and count in
-- itemID / itemCount (the text stays as it was); an older line has only this text.
function O.VendorItem(source, kind)
  if type(source) ~= "string" or SOURCE_TEXT[source] then return nil end
  local prefix
  if kind == "vendor" then
    local rest = source:match("^Buyback: (.+)$")
    if rest then source, prefix = rest, "Buyback" end
  elseif kind == "other" then
    local rest = source:match("^Mount: (.+)$")
    if not rest then return nil end
    source, prefix = rest, "Mount"
  else
    return nil
  end
  local name, n = source:match("^(.-) \195\151 (%d+)$")
  if not name then return source, 1, prefix end
  if not prefix and FOLD_TEXT[kind] and FOLD_TEXT[kind][name] then return nil end
  return name, tonumber(n), prefix
end

-- A row's item line: name, count, prefix (VendorItem) and item id, or nil when the row is no item line. The id is the
-- record's own; an older line has none, so idFor(name) may give it (the id the trade history or the client knows for that
-- name), else it is nil and the row shows the item by its name alone. A count edited by hand (itemCount) wins over the
-- one in the text. A folded run (parts) stands for several items and has none.
function O.RowItem(row, idFor)
  if row.parts then return nil end
  local name, count, prefix = O.VendorItem(row.source, row.kind)
  if not name then return nil end
  return name, row.itemCount or count, prefix, row.itemID or (idFor and idFor(name))
end

-- settings.includeTransfers: count transfers in totals and gold flow (default off).
function O.IncludeTransfers(db)
  return (((db or A.DB.Get()) or {}).settings or {}).includeTransfers == true
end

-- ## Coin strings -----------------------------------------------------------------------------

-- A number with thousands separators: comma, dot, space, no-break space (U+00A0) or narrow no-break space
-- (U+202F). Non-digits are stripped after the match.
local NUMBER = "(%d[%d,%.%s\194\160\226\128\175]*)"

-- "%d Gold" (GOLD_AMOUNT) -> unanchored pattern capturing the number, thousands separators allowed.
local function coinPattern(name, default)
  local fmt = U.Global(name, default)
  if not fmt:find("%%%d?%$?d") then fmt = default end
  local s = fmt:gsub("%%%d%$d", "\1"):gsub("%%d", "\1")
  s = s:gsub("%p", "%%%0")
  return (s:gsub("\1", function() return NUMBER end))
end

local coinPats
local function coins()
  if not coinPats then
    coinPats = { coinPattern("GOLD_AMOUNT", "%d Gold"), coinPattern("SILVER_AMOUNT", "%d Silver"),
      coinPattern("COPPER_AMOUNT", "%d Copper") }
  end
  return coinPats
end

-- "1 Gold, 20 Silver, 5 Copper" -> 12005; nil when the text has no coin.
function O.ParseMoney(text)
  text = U.ReadableString(text, "money text")
  if not text then return nil end
  local total, found = 0, false
  for i, pat in ipairs(coins()) do
    local n = text:match(pat)
    n = n and tonumber((n:gsub("%D", "")))
    if n then
      found = true
      total = total + n * (i == 1 and 10000 or i == 2 and 100 or 1)
    end
  end
  return found and total or nil
end

-- ## Loot lines -------------------------------------------------------------------------------

local lootPats
local function getLootPats()
  if not lootPats then
    local P = U.PatternFromGlobal
    lootPats = {
      split = P(U.Global("LOOT_MONEY_SPLIT", "Your share of the loot is %s.")),
      solo = P(U.Global("YOU_LOOT_MONEY", "You loot %s")),
    }
  end
  return lootPats
end

-- Forget the cached patterns (after the Blizzard globals change; tests).
function O.ResetPatterns() coinPats, lootPats = nil, nil end

-- A CHAT_MSG_MONEY line -> copper, split (true when a group share). nil for other players' loot.
function O.ParseLoot(msg)
  msg = U.ReadableString(msg, "loot line")
  if not msg then return nil end
  local p = getLootPats()
  local rest = msg:match(p.split)
  if rest then
    local c = O.ParseMoney(rest)
    return c, true
  end
  rest = msg:match(p.solo)
  if rest then
    local c = O.ParseMoney(rest)
    return c, false
  end
end

-- ## Mail -------------------------------------------------------------------------------------

-- AH mail is recorded by Recorder/Mail.lua: skip it here (subject or invoice). A player's mail (canReply set, see
-- Mail.AHSubject) is never AH mail, whatever its subject. An outbid mail returns the player's own bid: no income either.
local outbidPat
function O.IsAHMail(subject, invoiceType, canReply)
  if invoiceType == "seller" or invoiceType == "buyer" then return true end
  if U.Readable(canReply) and canReply then return false end
  if A.Mail and A.Mail.ParseSubject(subject) ~= nil then return true end
  outbidPat = outbidPat or U.PatternFromGlobal(U.Global("AUCTION_OUTBID_MAIL_SUBJECT", "Outbid on %s"))
  subject = U.ReadableString(subject, "mail subject")
  return subject ~= nil and subject:match(outbidPat) ~= nil
end

local function mailSource(m, prefix)
  local who = (m.sender and m.sender ~= "") and m.sender or "Unknown"
  local subj = (m.subject and m.subject ~= "") and m.subject or ""
  local s = prefix and (prefix .. who) or who
  if subj ~= "" then s = s .. ": " .. subj end
  return s
end

-- m: { sender, subject, money, cod, invoiceType, canReply }; what = "money" (TakeInboxMoney), "item" (TakeInboxItem:
-- pays the COD) or "all" (AutoLootMailItem: money and items). Returns a list of records (kind, amount, source).
function O.MailTake(m, what)
  local out = {}
  if O.IsAHMail(m.subject, m.invoiceType, m.canReply) then return out end
  if (what == "money" or what == "all") and (m.money or 0) > 0 then
    out[#out + 1] = { kind = "mail", amount = m.money, source = mailSource(m) }
  end
  if (what == "item" or what == "all") and (m.cod or 0) > 0 then
    out[#out + 1] = { kind = "mail", amount = -m.cod, source = mailSource(m, "COD to ") }
  end
  return out
end

-- Sent mail: gold (a COD mail sends none: the buyer pays you) and postage, both outgoing.
function O.MailSend(recipient, subject, money, cod, postage)
  local out = {}
  local who = (recipient and recipient ~= "") and recipient or "Unknown"
  if (cod or 0) <= 0 and (money or 0) > 0 then
    out[#out + 1] = { kind = "mail", amount = -money, source = "To " .. who .. ((subject and subject ~= "") and (": " .. subject) or "") }
  end
  if (postage or 0) > 0 then
    out[#out + 1] = { kind = "mail", amount = -postage, source = "Postage to " .. who }
  end
  return out
end

-- Postage on Forever: 30 copper per mail, per attachment (12 at most).
O.POSTAGE, O.MAIL_ATTACHMENTS = 30, 12

-- The postage of a send from the client's price (GetSendMailPrice), the gold attached and the attachment count (nil:
-- unknown). The price can count the gold in (it came back as the gold sent alone): a price that covers the gold and is
-- not the standard postage for the attachments (with no count: above any mail's postage) has the gold taken out, and
-- with gold attached, what is left outside one mail's postage (nothing, or more than 12 attachments cost) is the
-- standard postage. With no gold the price is kept (a Journalator sendCost). A price of 0 (unreadable) stays 0.
function O.SendPostage(price, money, items)
  price, money = price or 0, money or 0
  if price <= 0 then return 0 end
  if money <= 0 then return price end
  local cap = O.POSTAGE * O.MAIL_ATTACHMENTS
  local std = O.POSTAGE * math.max(1, math.min(items or 1, O.MAIL_ATTACHMENTS))
  local counted = (items and price ~= std) or price > cap
  if counted and price >= money then price = price - money end
  if price <= 0 or price > cap then price = std end
  return price
end

-- A send's postage line and its gold line carry the same second (one recorder call, or one Journalator entry).
O.SEND_PAIR = 2

-- The postage a saved postage line of P copper should hold, beside a gold line of S copper sent to the same recipient
-- (nil: leave it). Above one mail's postage (12 x 30c) it held the gold: Other.SendPostage. Within it:
--   P == S: the old recorder's mark (the price came back as the gold alone), so the standard postage. A real postage
--     equal to the gold needs exactly 30c per attachment sent with that many attachments; the pairing is strict (same
--     character and recipient, within SEND_PAIR seconds), and the cost of a wrong guess is at most 11 x 30c, against
--     the gold sent counted twice for every small transfer;
--   P > S, P - S a multiple of 30c and P itself not one: the gold plus the postage, so P - S (no postage is a P that
--     is not a multiple of 30c). A P that is a multiple of 30c could be the postage of more attachments: left.
local function repairedPostage(P, S)
  local cap = O.POSTAGE * O.MAIL_ATTACHMENTS
  if P > cap then return O.SendPostage(P, S) end
  if P == S then return O.POSTAGE end
  if P > S and (P - S) % O.POSTAGE == 0 and P % O.POSTAGE ~= 0 then return P - S end
  return nil
end

-- One-time repair of the other records (`lists`: the live list and each archive month's, taken together so a send at a
-- month's edge still pairs): a "Postage to X" line beside a "To X" or "To X: subject" gold line of the same character
-- within SEND_PAIR seconds, anywhere in the lists, that held the gold (the old recorder, and Journalator imports, took
-- a price that counts the gold in as the postage) gets the postage alone (repairedPostage). Each postage line takes the
-- nearest gold line not taken yet, one that needs the repair first on a tie. A postage line with no gold line beside
-- it (items only, COD) is left. Idempotent: a repaired line is the postage, which repairedPostage keeps. Returns the
-- count changed.
function O.RepairSendPostage(lists)
  local sends, posts = {}, {}
  for _, list in ipairs(lists) do
    for _, r in ipairs(list) do
      if type(r) == "table" and r.kind == "mail" and type(r.source) == "string" and type(r.amount) == "number" and r.amount < 0 then
        local who = r.source:match("^Postage to (.+)$")
        if who then
          posts[#posts + 1] = { r = r, k = tostring(r.char) .. "|" .. who }
        else
          who = r.source:match("^To ([^:]+)")
          if who then
            local k = tostring(r.char) .. "|" .. who
            sends[k] = sends[k] or {}
            table.insert(sends[k], r)
          end
        end
      end
    end
  end
  local used, fixed = {}, 0
  for _, b in ipairs(posts) do
    local p, best, bestNew, bestD = b.r, nil, nil, nil
    for _, s in ipairs(sends[b.k] or {}) do
      local d = math.abs((s.t or 0) - (p.t or 0))
      if not used[s] and d <= O.SEND_PAIR then
        local new = repairedPostage(-p.amount, -s.amount)
        if not best or d < bestD or (d == bestD and new and not bestNew) then best, bestNew, bestD = s, new, d end
      end
    end
    if best then
      used[best] = true
      if bestNew and -bestNew ~= p.amount then
        p.amount = -bestNew
        fixed = fixed + 1
      end
    end
  end
  return fixed
end

-- ## Restricted gold repairs (FAL-restricted-gold) --------------------------------------------------------------------
-- Two load repairs of "Unexplained (restricted)" lines (the reconcile at a restriction's end, Recorder/OtherGold.lua),
-- over the live list and every archive month taken together. RepairRestricted runs both, twins first: the day's flows
-- the phantom line is measured against then no longer hold a loot coin twice.
local UNEXPLAINED = "Unexplained (restricted)"
O.TWIN_EXACT, O.TWIN_PARTIAL = 1, 2 -- seconds after a restricted line a loot record can be its twin
O.PHANTOM_NEAR, O.PHANTOM_AFTER = 60, 600 -- seconds: a phantom is this near a logout; no give-back line follows within AFTER

local function restrictedLine(r)
  return type(r) == "table" and r.kind == "other" and r.source == UNEXPLAINED and type(r.amount) == "number"
    and type(r.t) == "number" and type(r.id) == "number" and type(r.char) == "string"
end

-- Removes the records in `drop` from each list in place; returns how many went.
local function dropRecords(lists, drop)
  local gone = 0
  for _, list in ipairs(lists) do
    local count, n = #list, 0
    for i = 1, count do
      local r = list[i]
      if drop[r] then gone = gone + 1 else n = n + 1; list[n] = r end
    end
    for i = count, n + 1, -1 do list[i] = nil end
  end
  return gone
end

local function byTimeId(a, b)
  if a.t ~= b.t then return a.t < b.t end
  return a.id < b.id
end

-- Loot twins. The reconcile at a restriction's end books the coin whose PLAYER_MONEY came inside the restriction; a
-- coin chat line that arrives after the reconcile was booked again as loot. A restricted line with positive gold and
-- loot records of the same character that follow it (higher id) within TWIN_EXACT seconds whose first records sum to
-- exactly its amount is that coin twice: it goes. Each loot record settles one line. When no such sum exists, the loot
-- records within TWIN_PARTIAL seconds that this line is the closest one before (no restricted line of the character
-- between) and that sum to less than the line shrink it by that sum, once (the line keeps a `twinned` mark, so a
-- second run does not take the same loot again). `before` is called once, before the first edit. Returns the lines
-- dropped and the lines shrunk.
local function repairTwins(lists, before)
  local loots, lines = {}, {}
  for _, list in ipairs(lists) do
    for _, r in ipairs(list) do
      if type(r) == "table" and type(r.t) == "number" and type(r.id) == "number" and type(r.char) == "string" then
        if r.kind == "loot" and type(r.amount) == "number" and r.amount > 0 then
          local l = loots[r.char] or {}; loots[r.char] = l; l[#l + 1] = r
        elseif restrictedLine(r) then
          local l = lines[r.char] or {}; lines[r.char] = l; l[#l + 1] = r
        end
      end
    end
  end
  local drop, dropped, shrinks = {}, 0, {}
  for char, ls in pairs(lines) do
    table.sort(ls, byTimeId)
    local ps = loots[char] or {}
    table.sort(ps, byTimeId)
    local claimed, lo = {}, 1
    -- records of loot that follow line L within `span` seconds, higher id, not settled by another line yet; `stop`: the
    -- next restricted line (any sign) after L, past which a record belongs to that line
    local function follow(L, span, stop)
      local out = {}
      while lo <= #ps and ps[lo].t < L.t do lo = lo + 1 end
      for i = lo, #ps do
        local p = ps[i]
        if p.t - L.t > span then break end
        if p.id > L.id and not claimed[p] and not (stop and (p.t > stop.t or p.id > stop.id)) then out[#out + 1] = p end
      end
      return out
    end
    local exact = {}
    for i, L in ipairs(ls) do
      if L.amount > 0 then
        local sum, take = 0, follow(L, O.TWIN_EXACT)
        for _, p in ipairs(take) do sum = sum + p.amount end
        if #take > 0 and sum == L.amount then
          drop[L], exact[L] = true, true
          dropped = dropped + 1
          for _, p in ipairs(take) do claimed[p] = true end
        end
      end
    end
    lo = 1
    for i, L in ipairs(ls) do
      if L.amount > 0 and not exact[L] and not L.twinned then
        local take, sum = follow(L, O.TWIN_PARTIAL, ls[i + 1]), 0
        for _, p in ipairs(take) do sum = sum + p.amount end
        if sum > 0 and sum < L.amount then
          shrinks[#shrinks + 1] = { L, L.amount - sum }
          for _, p in ipairs(take) do claimed[p] = true end
        end
      end
    end
  end
  if dropped == 0 and #shrinks == 0 then return 0, 0 end
  if before then before() end
  for _, s in ipairs(shrinks) do s[1].amount, s[1].twinned = s[2], true end
  dropRecords(lists, drop)
  return dropped, #shrinks
end

-- The cash an interval moved for char, from every record but the one in `skip`: AH sales (gross, deposit back, less the
-- cut, at their mail estimate), purchases, deposits, cancel fees, and every other record (transfers included): the
-- wallet's change over the interval when nothing is missing. t0 <= t < t1. The save is scanned once (live and archive):
-- per character the flows sorted by time with running sums, so a query is two binary searches.
local function flowIndex(db)
  local by = {}
  local function add(r, t, delta)
    if type(r) == "table" and type(r.char) == "string" and type(t) == "number" and delta ~= 0 then
      local c = by[r.char]
      if not c then c = {}; by[r.char] = c end
      c[#c + 1] = { t = t, d = delta }
    end
  end
  local function scan(m)
    for _, s in ipairs(type(m.sales) == "table" and m.sales or {}) do
      if type(s) == "table" then add(s, s.mailT or s.t, (s.gross or 0) - (s.cut or 0) + (s.depositBack or 0)) end
    end
    for _, b in ipairs(type(m.purchases) == "table" and m.purchases or {}) do
      if type(b) == "table" then add(b, b.t, -(b.price or 0)) end
    end
    for _, f in ipairs(type(m.failures) == "table" and m.failures or {}) do
      if type(f) == "table" then add(f, f.t, -(f.fee or 0)) end
    end
    for _, p in pairs(type(m.postings) == "table" and m.postings or {}) do
      if type(p) == "table" and p.state ~= "pending" and p.imported ~= "auctionator" then add(p, p.t, -(p.deposit or 0)) end
    end
    for _, r in ipairs(type(m.other) == "table" and m.other or {}) do
      if type(r) == "table" and type(r.amount) == "number" then add(r, r.t, r.amount) end
    end
  end
  scan(db)
  for _, m in pairs(type(db.archive) == "table" and db.archive or {}) do
    if type(m) == "table" then scan(m) end
  end
  for _, c in pairs(by) do
    table.sort(c, function(x, y) return x.t < y.t end)
    local run = 0
    for _, e in ipairs(c) do run = run + e.d; e.sum = run end
  end
  return by
end

-- The sum of the flows with t < t, from the running sums.
local function flowsBefore(c, t)
  local lo, hi = 1, #c + 1
  while lo < hi do
    local mid = math.floor((lo + hi) / 2)
    if c[mid].t < t then lo = mid + 1 else hi = mid end
  end
  return lo > 1 and c[lo - 1].sum or 0
end

local function intervalFlows(index, char, t0, t1, skip)
  local c = index[char]
  local sum = c and flowsBefore(c, t1) - flowsBefore(c, t0) or 0
  if skip and skip.char == char and type(skip.t) == "number" and skip.t >= t0 and skip.t < t1 and type(skip.amount) == "number" then
    sum = sum - skip.amount
  end
  return sum
end

-- Phantom lines. Before 3f0ab229 the reconcile had no guard for a balance read as 0 at a logout or loading screen: it
-- booked the character's whole balance out as one restricted line, and nothing back (the next login read the balance
-- again). A line is such a phantom when
--   - it is negative, and about the character's whole balance just before it (0.9 to 1.1 times the previous gold
--     snapshot plus the records since), and
--   - no positive restricted line of the character follows within PHANTOM_AFTER seconds (a give-back belongs to the pair
--     repair), and
--   - either it was written within PHANTOM_NEAR seconds before a session of the character ended (a logout), or the
--     gold was seen to be there: the first snapshot at or after its day, less what was recorded after the line, still
--     holds a quarter of the balance (the line leaves at most a tenth).
-- Its amount becomes the day's wallet change (day snapshot less the previous snapshot) less every other flow of the
-- interval, but only when that is still a loss and at least a tenth smaller than the line: a real spend of the whole
-- balance shows in the wallet and stays as it is. With no snapshot of the line's day, or a wallet change that is no
-- loss, there is nothing to rebase to: the line goes when the gold is proven intact (four fifths of the balance still
-- there at that snapshot), else it stays. Returns the lines rebased and the lines dropped.
local function repairPhantoms(db, lists, before)
  local gold = type(db.gold) == "table" and db.gold or {}
  local stops = {}
  for _, s in ipairs(type(db.sessions) == "table" and db.sessions or {}) do
    if type(s) == "table" and type(s.char) == "string" then
      local stop = s.stop or s.seen
      if type(stop) == "number" then
        local l = stops[s.char] or {}; stops[s.char] = l; l[#l + 1] = stop
      end
    end
  end
  local positives = {}
  for _, list in ipairs(lists) do
    for _, r in ipairs(list) do
      if restrictedLine(r) and r.amount > 0 then
        local l = positives[r.char] or {}; positives[r.char] = l; l[#l + 1] = r.t
      end
    end
  end
  local drop, changes = {}, {}
  local DAY = 86400
  local index
  for _, list in ipairs(lists) do
    for _, r in ipairs(list) do
      local snaps = restrictedLine(r) and r.amount < 0 and gold[r.char]
      if type(snaps) == "table" then
        local d = math.floor(r.t / DAY)
        local pd
        for k, v in pairs(snaps) do
          if type(k) == "number" and type(v) == "number" and k < d and (not pd or k > pd) then pd = k end
        end
        local prev = pd and snaps[pd]
        local follows = false
        for _, t in ipairs(positives[r.char] or {}) do
          if t > r.t and t - r.t <= O.PHANTOM_AFTER then follows = true; break end
        end
        if prev and prev > 0 and not follows then
          index = index or flowIndex(db)
          local t0 = (pd + 1) * DAY
          local bal = prev + intervalFlows(index, r.char, t0, r.t, r)
          local ratio = bal > 0 and -r.amount / bal
          if ratio and ratio >= 0.9 and ratio <= 1.1 then
            -- the first snapshot at or after the line's day, and the flows between the line and its end
            local nd
            for k, v in pairs(snaps) do
              if type(k) == "number" and type(v) == "number" and k >= d and (not nd or k < nd) then nd = k end
            end
            local after = nd and snaps[nd] - intervalFlows(index, r.char, r.t, (nd + 1) * DAY, r)
            local seen = after and after * 4 >= bal -- the gold is there: a quarter of the balance the line says went
            local proven = after and after * 5 >= bal * 4 -- and a line to drop: four fifths of it
            local near = false
            for _, stop in ipairs(stops[r.char] or {}) do
              if stop >= r.t and stop - r.t <= O.PHANTOM_NEAR then near = true; break end
            end
            if near or seen then
              local x = snaps[d] and snaps[d] - prev - intervalFlows(index, r.char, t0, (d + 1) * DAY, r)
              if x and x < 0 and -x * 10 <= -r.amount * 9 then
                changes[#changes + 1] = { r, x }
              elseif proven and (x == nil or x >= 0) then
                drop[r] = true
              end
            end
          end
        end
      end
    end
  end
  if #changes == 0 and next(drop) == nil then return 0, 0 end
  if before then before() end
  for _, c in ipairs(changes) do c[1].amount = c[2] end
  return #changes, dropRecords(lists, drop)
end

-- The lists of other records of a save: the live one and each archive month's.
local function otherLists(db)
  local lists = { type(db.other) == "table" and db.other or nil }
  for _, m in pairs(type(db.archive) == "table" and db.archive or {}) do
    if type(m) == "table" and type(m.other) == "table" then lists[#lists + 1] = m.other end
  end
  return lists
end

-- Both repairs over a save. `before` is called once, before the first edit (the safety copy). Returns the counts.
function O.RepairRestricted(db, before)
  local lists = otherLists(db)
  local any = false
  for _, list in ipairs(lists) do
    for _, r in ipairs(list) do if restrictedLine(r) then any = true; break end end
    if any then break end
  end
  if not any then return { twins = 0, shrunk = 0, rebased = 0, dropped = 0 } end
  local out = {}
  out.twins, out.shrunk = repairTwins(lists, before)
  out.rebased, out.dropped = repairPhantoms(db, lists, before)
  return out
end

-- Remembers keys for `window` seconds: Seen(key, now) is true when the key was seen recently.
function O.NewDedupe(window)
  local d, seen = {}, {}
  window = window or O.WINDOW
  function d:Seen(key, now)
    for k, t in pairs(seen) do if now - t > window then seen[k] = nil end end
    if seen[key] then return true end
    seen[key] = now
    return false
  end
  function d:Clear() seen = {} end
  return d
end

-- ## Quests -----------------------------------------------------------------------------------

-- QUEST_TURNED_IN carries the money; the fallback is QUEST_COMPLETE (reward money and title) followed by
-- a PLAYER_MONEY gain of exactly that amount inside the window. Either path records a turn-in once.
function O.NewQuestTracker()
  local q = { pending = nil, recent = {} }
  local function prune(now)
    for i = #q.recent, 1, -1 do
      if now - q.recent[i].t > O.WINDOW then table.remove(q.recent, i) end
    end
  end
  local function take(amount, by, now)
    for i, r in ipairs(q.recent) do
      if r.amount == amount and r.by == by then table.remove(q.recent, i); return true end
    end
    return false
  end
  function q:Complete(title, reward, now)
    self.pending = (reward or 0) > 0 and { title = title, reward = reward, t = now } or nil
  end
  -- title: from the quest log when known. Returns a record or nil.
  function q:TurnedIn(title, money, now)
    prune(now)
    local pend = self.pending
    self.pending = nil
    if (money or 0) <= 0 then return nil end
    if take(money, "fallback", now) then return nil end -- PLAYER_MONEY already recorded it
    q.recent[#q.recent + 1] = { amount = money, by = "turned", t = now }
    return { kind = "quest", amount = money, source = title or (pend and pend.title) or "Quest" }
  end
  function q:Money(gain, now)
    prune(now)
    local pend = self.pending
    if not pend or now - pend.t > O.WINDOW or gain ~= pend.reward then return nil end
    self.pending = nil
    q.recent[#q.recent + 1] = { amount = gain, by = "fallback", t = now }
    return { kind = "quest", amount = gain, source = pend.title or "Quest" }
  end
  return q
end

-- ## Looting ----------------------------------------------------------------------------------

-- CHAT_MSG_MONEY is the source; a money loot slot (LOOT_SLOT_CLEARED) is the fallback and only records
-- when no chat line of the same amount shows up within LOOT_WINDOW. In a group the slot holds the corpse's whole coin
-- and the line ("Your share of the loot is ...") the player's split share, so a split line confirms a slot of any
-- amount. Chat(): record or nil. Slot(): remembered; Flush() returns the slot records nobody confirmed.
function O.NewLootTracker()
  local l = { chat = {}, slots = {} }
  local function prune(now)
    for i = #l.chat, 1, -1 do if now - l.chat[i].t > O.LOOT_WINDOW then table.remove(l.chat, i) end end
  end
  -- the entry of list that amount confirms: the same amount first, else (split) the oldest one
  local function match(list, amount, split, ok)
    local any
    for i, e in ipairs(list) do
      if ok(e) then
        if e.amount == amount then return i end
        if split or e.split then any = any or i end
      end
    end
    return any
  end
  local function always() return true end
  function l:Chat(amount, split, source, now)
    if (amount or 0) <= 0 then return nil end
    prune(now)
    -- a line confirms one slot: the one it came after, else the one that follows it
    local i = match(self.slots, amount, split, function(s) return now - s.t <= O.LOOT_WINDOW end)
    if i then table.remove(self.slots, i)
    else self.chat[#self.chat + 1] = { amount = amount, split = split or nil, t = now } end
    return { kind = "loot", amount = amount, source = split and "group share" or (source or "Loot") }
  end
  function l:Slot(amount, source, now)
    if (amount or 0) <= 0 then return end
    prune(now)
    local i = match(self.chat, amount, false, always)
    if i then table.remove(self.chat, i); return end
    self.slots[#self.slots + 1] = { amount = amount, source = source, t = now }
  end
  function l:Flush(now)
    local out = {}
    for i = #self.slots, 1, -1 do
      local s = self.slots[i]
      if now - s.t >= O.LOOT_WINDOW then
        table.insert(out, 1, { kind = "loot", amount = s.amount, source = s.source or "Loot" })
        table.remove(self.slots, i)
      end
    end
    return out
  end
  return l
end

-- What the open loot window is looting, for the gold lines: Open(name) when a window opens (nil name: the client
-- gave none, the earlier window's name is gone), Close(now) when it closes. Get(now) answers while the window is open
-- and for LOOT_WINDOW seconds after it closes (the chat line can follow the close), never longer.
function O.NewLootSource()
  local s = { name = nil, open = false, closedAt = nil }
  function s:Open(name) self.name, self.open, self.closedAt = name, true, nil end
  function s:Close(now) if self.open then self.open, self.closedAt = false, now end end
  function s:Get(now)
    if self.name and (self.open or (self.closedAt and now - self.closedAt <= O.LOOT_WINDOW)) then return self.name end
  end
  return s
end

-- ## Trades -----------------------------------------------------------------------------------

O.SERVICE_WINDOW = 60 -- seconds after a trade completed in which a portal, summon or lockpick cast still counts
-- Mage portals (Classic to Wrath ranks): a cast tags the portal service, and the Services page lists them.
O.PORTAL_IDS = { [10059] = true, [11416] = true, [11417] = true, [11418] = true, [11419] = true, [11420] = true,
  [32266] = true, [32267] = true, [33691] = true, [35717] = true, [49360] = true, [49361] = true, [53142] = true }
O.LOCKPICK_ID, O.SUMMON_ID = 1804, 698 -- Pick Lock, Ritual of Summoning
local PORTAL_IDS, LOCKPICK_ID, SUMMON_ID, PORTAL_REF = O.PORTAL_IDS, O.LOCKPICK_ID, O.SUMMON_ID, 10059

-- The length of the prefix every portal spell's name shares, up to and including the colon ("Portal: Stormwind" ->
-- "Portal:", read from Portal: Stormwind in the client's language), and that name; nil without a colon.
local function portalPrefix(nameOf)
  local ref = nameOf(PORTAL_REF)
  local colon = type(ref) == "string" and (ref:find(":", 1, true) or ref:find("\239\188\154", 1, true))
  if not colon then return nil end
  return ref:sub(colon, colon) == ":" and colon or colon + 2, ref -- a fullwidth colon is 3 bytes
end

-- Service of a cast spell: "lockpick" (Pick Lock), "summon" (Ritual of Summoning) or "portal" (a mage portal),
-- nil for any other spell. Matches by spell ID, else by name (a rank not in the list): the name of the lockpick
-- or summon spell, or the portal prefix. nameOf(id) -> localized spell name or nil (injected).
function O.ServiceCast(spellID, nameOf)
  if type(spellID) ~= "number" then return nil end
  if spellID == LOCKPICK_ID then return "lockpick" end
  if spellID == SUMMON_ID then return "summon" end
  if PORTAL_IDS[spellID] then return "portal" end
  if type(nameOf) ~= "function" then return nil end
  local name = nameOf(spellID)
  if type(name) ~= "string" or name == "" then return nil end
  if name == nameOf(LOCKPICK_ID) then return "lockpick" end
  if name == nameOf(SUMMON_ID) then return "summon" end
  local last, ref = portalPrefix(nameOf)
  if last and name:sub(1, last) == ref:sub(1, last) then return "portal" end
  return nil
end

-- The place a portal spell's name opens to ("Portal: Stormwind" -> "Stormwind"); the name itself when it has no
-- portal prefix. nameOf as in ServiceCast.
function O.PortalPlace(name, nameOf)
  local last, ref = portalPrefix(nameOf)
  if last and name:sub(1, last) == ref:sub(1, last) then
    local place = name:sub(last + 1):gsub("^%s+", "")
    if place ~= "" then return place end
  end
  return name
end

-- Mage-conjured food and water: handing them over in a trade is the "conjure" service. Every rank from Classic to
-- Wrath; Forever, a Classic-era realm, has the Classic ones and Cinnamon Rolls (22895), and the later IDs never match.
O.CONJURED = { [5350] = true, [2288] = true, [2136] = true, [3772] = true, [8077] = true, [8078] = true, [8079] = true,
  [5349] = true, [1113] = true, [1114] = true, [1487] = true, [8075] = true, [8076] = true, [22895] = true, [22018] = true,
  [22019] = true, [30703] = true, [34062] = true, [43518] = true, [43523] = true }

-- [spellID] = the item it conjures: Conjure Water, Conjure Food and Conjure Refreshment, every rank (Classic to Wrath;
-- Forever, a Classic-era realm, stops at Crystal Water and Cinnamon Rolls).
O.CONJURE_SPELLS = {
  [5504] = 5350, [5505] = 2288, [5506] = 2136, [6127] = 3772, [10138] = 8077, [10139] = 8078, [10140] = 8079,
  [37420] = 30703, [27090] = 22018,
  [587] = 5349, [597] = 1113, [990] = 1114, [6129] = 1487, [10144] = 8075, [10145] = 8076, [28612] = 22895,
  [33717] = 22019,
  [42955] = 43518, [42956] = 43523,
}

-- The lockboxes on Forever a rogue opens for others, { itemID, Lockpicking skill }, by skill (junkboxes are
-- pickpocketed, not brought to a trade).
O.LOCKBOXES = {
  { 4632, 1 }, { 4633, 25 }, { 4634, 70 }, { 4636, 125 }, { 4637, 175 },
  { 4638, 225 }, { 5758, 225 }, { 5759, 225 }, { 5760, 225 },
}

-- Service of a trade: "enchant" when the trade window showed an enchantment, else the cast service, else
-- "conjure" when the player handed over conjured food or water (conjured: { [itemID] = count } or nil), else nil.
function O.TradeService(enchant, cast, conjured)
  if enchant then return "enchant" end
  if cast then return cast end
  if conjured then return "conjure" end
  return nil
end

-- Show(partner) opens a trade; Money()/Items() cache the offers (they are gone by the time the window
-- closes); Complete() (ERR_TRADE_COMPLETE) and Closed() (TRADE_CLOSED) arrive in either order and a
-- trade records once, only when completed. Both return a list of records or nil.
function O.NewTradeTracker()
  local t = { active = nil, snap = nil }
  local function finalize(tr, now)
    tr.done = true
    -- the cast was this trade's, not the last one's
    for _, rec in ipairs(tr.tentative or {}) do rec.service, rec.spell, rec.item = nil, nil, nil end
    local out, who = {}, tr.partner or "Unknown"
    local service = O.TradeService(tr.enchant, tr.cast, tr.conjured)
    -- what the service was: an enchant's spell (cast during the trade) and the slot's text (either may be missing), a
    -- portal's spell, the lockbox picked, the conjured items handed over
    local spell, ench, item, conjured
    if service == "enchant" then spell, ench = tr.spell, type(tr.enchant) == "string" and tr.enchant or nil
    elseif service == "portal" then spell = tr.castSpell
    elseif service == "lockpick" then item = tr.lock
    elseif service == "conjure" then conjured = tr.conjured end
    local function record(amount, itemCount)
      local c
      if conjured then c = {}; for id, n in pairs(conjured) do c[id] = n end end
      out[#out + 1] = { kind = "trade", amount = amount, source = who, itemCount = itemCount, service = service,
        spell = spell, enchant = ench, item = item, conjured = c }
    end
    if (tr.target or 0) > 0 then record(tr.target, tr.targetItems) end
    if (tr.player or 0) > 0 then record(-tr.player, tr.playerItems) end
    t.last = #out > 0 and { recs = out, t = now, lock = tr.lock } or nil
    return #out > 0 and out or nil
  end
  function t:Show(partner)
    self.active, self.snap = { partner = partner, player = 0, target = 0 }, nil
  end
  function t:Money(player, target)
    local a = self.active
    if not a then return end
    if type(player) == "number" then a.player = player end
    if type(target) == "number" then a.target = target end
  end
  -- conjured: { [itemID] = count } of the conjured food and water (O.CONJURED) on the player's side, nil for none; the
  -- last reading with some stays for the trade (the window clears its slots before it closes).
  function t:Items(playerItems, targetItems, conjured)
    local a = self.active
    if not a then return end
    a.playerItems, a.targetItems = playerItems, targetItems
    if conjured then a.conjured = conjured end
  end
  -- The item in the partner's "will not be traded" slot (a lockbox to pick); kept when the service is Pick Lock.
  function t:Lock(itemID)
    local a = self.active
    if a and not a.done and type(itemID) == "number" then a.lock = itemID end
  end
  function t:Complete(now)
    local snap = self.snap
    if snap and not snap.done and now - snap.closedAt <= O.WINDOW then
      self.snap = nil
      return finalize(snap, now)
    end
    local a = self.active
    if a and not a.done then return finalize(a, now) end
  end
  -- The trade window showed an enchantment in the "will not be traded" slot (stays set for the trade). name: the
  -- slot's enchantment text when readable, kept as the record's `enchant`.
  function t:Enchant(name)
    local a = self.active
    if a and not a.done then
      if type(name) == "string" and name ~= "" then a.enchant = name elseif not a.enchant then a.enchant = true end
    end
  end
  -- An enchanting spell the player cast while the trade was open: the enchant of an enchant service (the last wins).
  function t:Spell(id)
    local a = self.active
    if a and not a.done and type(id) == "number" then a.spell = id end
  end
  -- A service spell succeeded for the player ("lockpick", "portal" or "summon"; spellID: the spell cast, kept for a
  -- portal): counts from Show() to O.SERVICE_WINDOW seconds after the trade completed. Tags the open trade, else the
  -- records of the last completed one (first service wins). A trade closed but not yet completed takes the cast, and
  -- the last completed trade's records are tagged meanwhile: if that trade does complete the tag is taken back from
  -- them (a cancelled one never completes). Returns the records it tagged, else nil.
  function t:Cast(kind, now, spellID)
    local a = self.active
    if a and not a.done then
      if not a.cast then a.cast, a.castSpell = kind, spellID end
      return nil
    end
    local s = self.snap
    local pending = s and not s.done and now - s.closedAt <= O.WINDOW
    if pending and not s.cast then s.cast, s.castSpell = kind, spellID end
    local last = self.last
    if not (last and now - last.t <= O.SERVICE_WINDOW) then return nil end
    local tagged
    for _, rec in ipairs(last.recs) do
      if rec.service == nil then
        rec.service = kind; tagged = tagged or {}; tagged[#tagged + 1] = rec
        if kind == "portal" then rec.spell = spellID elseif kind == "lockpick" then rec.item = last.lock end
        if pending then s.tentative = s.tentative or {}; s.tentative[#s.tentative + 1] = rec end
      end
    end
    return tagged
  end
  function t:Closed(now)
    local a = self.active
    self.active = nil
    if not a or a.done then return nil end
    a.closedAt = now
    self.snap = a
    return nil
  end
  return t
end

-- ## Vendors, taxis, trainers -------------------------------------------------------------------

O.PENDING = 6 -- seconds a declared action waits for its PLAYER_MONEY change
O.MERCHANT_GRACE = 1.5 -- seconds after MERCHANT_CLOSED that a money change still counts as vendor gold

-- "Linen Cloth x 5" (plain name for one); nil name -> nil.
function O.ItemSource(name, qty)
  if type(name) ~= "string" or name == "" then return nil end
  qty = tonumber(qty)
  if qty and qty > 1 then return name .. " \195\151 " .. qty end
  return name
end

-- A mount bought from a vendor: "Mount: <item>", "Mount" with no name. IsMountItem(classID, subclassID): the item class
-- of a mount (Miscellaneous, Mount; GetItemInfoInstant's 6th and 7th values).
function O.MountSource(name)
  if type(name) ~= "string" or name == "" then return "Mount" end
  return "Mount: " .. name
end

function O.IsMountItem(classID, subclassID)
  local E = rawget(_G, "Enum")
  local misc = E and E.ItemClass and E.ItemClass.Miscellaneous or 15
  local mount = E and E.ItemMiscellaneousSubclass and E.ItemMiscellaneousSubclass.Mount or 5
  return classID == misc and subclassID == mount
end

local function prunePending(list, now)
  for i = #list, 1, -1 do
    if now - list[i].t > O.PENDING then table.remove(list, i) end
  end
end

-- Declared actions of one direction (`cands`: indexes, oldest first) whose expected amounts add up to the
-- change. Money events come in the order of the actions, so a change that covers several (quick sales can
-- reach one PLAYER_MONEY) starts at the oldest: that run is tried first, then one action of exactly that
-- amount, then a run that starts later. Returns the first and last position in `cands`, or nil.
local function findRun(list, cands, amount)
  for first = 1, #cands do
    local sum = 0
    for last = first, #cands do
      local e = list[cands[last]].expected
      if not e then break end
      sum = sum + e
      if sum > amount then break end
      if sum == amount then return first, last end
    end
    if first == 1 then
      for k, i in ipairs(cands) do
        if list[i].expected == amount then return k, k end
      end
    end
  end
end

local function vendorRecord(p, amount)
  if p.what == "repair" then return { kind = "repair", amount = amount, source = p.source or "Repair" } end
  local rec
  if p.what == "mount" then
    rec = { kind = "other", amount = amount, source = p.source or "Mount" }
  else
    rec = { kind = "vendor", amount = amount, source = p.source or "Vendor" }
  end
  rec.itemID, rec.itemCount = p.itemID, p.itemCount
  return rec
end

-- No declared action or run explains the change. One candidate takes the real change (its price can differ
-- a little). With several, the actions up to the first one with no expected amount are taken at their expected
-- amounts (vendor price x quantity) while they fit under the change, and that one takes the rest; with none
-- of those, the rest is a generic Vendor line. An action is never handed a change its amount does not explain.
-- Returns the records and the entries they used.
local function splitChange(list, cands, amount, sign)
  if #cands == 1 then return { vendorRecord(list[cands[1]], sign * amount) }, { cands[1] } end
  local out, used, sum = {}, {}, 0
  for _, i in ipairs(cands) do
    local p = list[i]
    if not p.expected then
      out[#out + 1] = vendorRecord(p, sign * (amount - sum))
      used[#used + 1] = i
      return out, used
    end
    if sum + p.expected >= amount then break end
    sum = sum + p.expected
    out[#out + 1] = vendorRecord(p, sign * p.expected)
    used[#used + 1] = i
  end
  out[#out + 1] = { kind = "vendor", amount = sign * (amount - sum), source = "Vendor" }
  return out, used
end

-- Removes the entries at `idx` (ascending) from the list.
local function removeAll(list, idx)
  for k = #idx, 1, -1 do table.remove(list, idx[k]) end
end

-- Merchant window: actions are declared by the hooks (what was sold/bought/repaired) and confirmed by the
-- PLAYER_MONEY change that follows; the recorded amount is the real change. A change that is the sum of
-- several declared actions records one line per action, each at its expected amount (findRun); one that no
-- action or run explains is split by the expected amounts (splitChange), the rest a generic "Vendor" line.
-- Money changes inside the window with nothing pending are a generic "Vendor" line, or a "Repair" when the
-- merchant repairs and the drop is within the repair-all cost it showed. Money() returns a list or nil.
function O.NewVendorTracker()
  local v = { open = false, closedAt = nil, pending = {}, repairLeft = 0, repaired = false }
  function v:Open(now) self.open, self.closedAt, self.repairLeft, self.repaired = true, nil, 0, false end
  function v:Close(now) if self.open then self.open, self.closedAt = false, now end end
  -- The repair-all cost the merchant showed (GetRepairAllCost; 0 when it cannot repair or nothing is damaged).
  -- Read while the window is open and before any repair was booked in it: later readings can be stale or
  -- already lowered by the repair. A reading of 0 clears what is left (a repair paid from guild funds books
  -- nothing here, and the cost falls to 0).
  function v:RepairCost(cost)
    if self.open and not self.repaired and type(cost) == "number" then self.repairLeft = math.max(cost, 0) end
  end
  function v:Active(now)
    return self.open or (self.closedAt ~= nil and now - self.closedAt <= O.MERCHANT_GRACE)
  end
  -- what: "sell" (money in) | "buy" | "mount" (a mount bought: kind other) | "buyback" | "repair" (money out); expected: copper or nil.
  -- itemID and count: the item and how many of it, kept on the record the action becomes (nil for a line with no item).
  function v:Declare(what, source, expected, now, itemID, count)
    if not self:Active(now) then return end
    if expected ~= nil and (type(expected) ~= "number" or expected <= 0) then
      if what ~= "sell" then return end
      expected = nil
    end
    self.pending[#self.pending + 1] = { what = what, source = source, expected = expected, t = now,
      sign = what == "sell" and 1 or -1, itemID = itemID, itemCount = itemID and count or nil }
  end
  -- declaredOnly: only declared actions whose amounts add up to the change take it (no split, no generic line), as
  -- inside an addon restriction, where a change can be loot the loot slot records.
  function v:Money(delta, now, declaredOnly)
    local out = self:Records(delta, now, declaredOnly)
    for _, r in ipairs(out or {}) do
      if r.kind == "repair" then
        self.repaired = true
        self.repairLeft = math.max(0, self.repairLeft + r.amount)
      end
    end
    return out
  end
  function v:Records(delta, now, declaredOnly)
    if type(delta) ~= "number" or delta == 0 then return nil end
    prunePending(self.pending, now)
    local sign, cands = delta > 0 and 1 or -1, {}
    for i, p in ipairs(self.pending) do if p.sign == sign then cands[#cands + 1] = i end end
    if #cands > 0 then
      local amount = math.abs(delta)
      local first, last = findRun(self.pending, cands, amount)
      local out, used = {}, {}
      if first then
        for k = first, last do
          local p = self.pending[cands[k]]
          out[#out + 1] = vendorRecord(p, sign * p.expected)
          used[#used + 1] = cands[k]
        end
      elseif declaredOnly then
        return nil
      else
        out, used = splitChange(self.pending, cands, amount, sign)
      end
      removeAll(self.pending, used)
      return out
    end
    if declaredOnly or not self:Active(now) then return nil end
    if delta < 0 and -delta <= self.repairLeft then return { { kind = "repair", amount = delta, source = "Repair" } } end
    return { { kind = "vendor", amount = delta, source = "Vendor" } }
  end
  return v
end

-- Taxi flights and trainer services: Declare(source, cost) from the hook, confirmed by the next money
-- drop of exactly that cost (anything else is not ours). Money() returns a list or nil.
function O.NewCostTracker(kind, fallback)
  local c = { pending = {} }
  function c:Declare(source, cost, now)
    if type(cost) ~= "number" or cost <= 0 then return end
    self.pending[#self.pending + 1] = { source = source, expected = cost, t = now }
  end
  function c:Money(delta, now)
    if type(delta) ~= "number" or delta >= 0 then return nil end
    prunePending(self.pending, now)
    for i, p in ipairs(self.pending) do
      if p.expected == -delta then
        table.remove(self.pending, i)
        return { { kind = kind, amount = delta, source = p.source or fallback } }
      end
    end
    return nil
  end
  return c
end

-- Talent respec: CONFIRM_TALENT_WIPE (cost = its first payload value when readable) opens a RESPEC_WINDOW wait
-- (the player answers a dialog); the next money drop of exactly that cost is the respec. With no known cost
-- the first drop inside RESPEC_BLIND seconds counts. Confirm(cost, now); Money(delta, now) returns a record list or nil.
O.RESPEC_WINDOW = 120
O.RESPEC_BLIND = 30 -- seconds, when the cost is unknown
function O.NewRespecTracker()
  local r = { pending = nil }
  function r:Confirm(cost, now)
    cost = (type(cost) == "number" and cost > 0) and cost or nil
    self.pending = { cost = cost, t = now }
  end
  function r:Money(delta, now)
    local p = self.pending
    if not p or type(delta) ~= "number" or delta >= 0 then return nil end
    if now - p.t > (p.cost and O.RESPEC_WINDOW or O.RESPEC_BLIND) then self.pending = nil; return nil end
    if p.cost and p.cost ~= -delta then return nil end
    self.pending = nil
    return { { kind = "respec", amount = delta, source = "Talent respec" } }
  end
  return r
end

-- Paid gossip: GOSSIP_CONFIRM carries a cost (on Classic clients the dual spec a class trainer sells, FAL-416).
-- Confirm(cost, now) waits RESPEC_WINDOW (the player answers a dialog) for the drop of exactly that cost; Money(delta,
-- now) books it as Unattributed with what was open (detail(): read when it books, nil = none), the same line as before.
-- Grew(now): the player's talent groups grew, so a second spec was learned. The gossip spend booked up to DUAL_WINDOW
-- before is renamed "Dual spec" (returned, so the caller can redraw); one still waiting is booked as "Dual spec".
O.DUAL_WINDOW = 10 -- seconds between the gold leaving and the second talent group showing, in either order
function O.NewGossipTracker(detail)
  local g = { pending = nil, booked = nil, grew = nil }
  function g:Confirm(cost, now)
    if type(cost) == "number" and cost > 0 then self.pending = { cost = cost, t = now } end
  end
  function g:Cancel() self.pending = nil end -- the dialog was declined, or the player moved on to a merchant
  function g:Grew(now)
    local b = self.booked
    self.booked = nil
    if b and now - b.t <= O.DUAL_WINDOW then
      b.rec.source, b.rec.detail = "Dual spec", nil
      return b.rec
    end
    self.grew = now
  end
  function g:Money(delta, now)
    local p = self.pending
    if not p or type(delta) ~= "number" or delta >= 0 then return nil end
    if now - p.t > O.RESPEC_WINDOW then self.pending = nil; return nil end
    if p.cost ~= -delta then return nil end
    self.pending = nil
    if self.grew and now - self.grew <= O.DUAL_WINDOW then
      self.grew = nil
      return { { kind = "other", amount = delta, source = "Dual spec" } }
    end
    local rec = { kind = "other", amount = delta, source = "Unattributed", detail = detail and detail() or nil }
    self.booked = { rec = rec, t = now }
    return { rec }
  end
  return g
end

-- Money no tracker explains (a dual spec bought from a trainer, a bank or bag slot, a barber, a stable, a guild bank
-- fee...). Money(delta, now, detail, wall) takes a change nothing declared (wall: its time() for the record); Claim(amount, now) is what another recorder
-- booked (loot, quest, mail, trade, an AH mail). The two meet in either order: a claim made up to O.PENDING seconds
-- before the change, or up to O.UNATTRIBUTED_HOLD after it, takes the same amount off it. Settle(now) returns the
-- records for what nobody claimed once the hold is over, at or above O.UNATTRIBUTED_MIN copper. `detail` (a value,
-- or a function read only when a change is kept) is what the player had open.
O.UNATTRIBUTED_MIN = 10000 -- copper: a smaller change is rounding or timing noise and never shows
O.UNATTRIBUTED_HOLD = O.LOOT_WINDOW + 0.5 -- seconds, as the restricted reconcile waits past the loot window

-- Takes up to |amount| of the same sign off the entries, oldest first; returns what is left of amount.
local function takeSame(list, amount)
  local sign, i = amount > 0 and 1 or -1, 1
  while i <= #list and amount ~= 0 do
    local e = list[i]
    if (e.amount > 0) == (sign > 0) then
      local n = math.min(math.abs(e.amount), math.abs(amount))
      e.amount, amount = e.amount - sign * n, amount - sign * n
    end
    if e.amount == 0 then table.remove(list, i) else i = i + 1 end
  end
  return amount
end

function O.NewUnattributedTracker()
  local u = { pending = {}, claims = {} }
  local function pruneClaims(now) prunePending(u.claims, now) end
  -- Every change waits, however small: a claim for it (the loot chat line after its PLAYER_MONEY) must find it,
  -- not linger and eat the next change. Settle applies the threshold. True when the change is kept.
  function u:Money(delta, now, detail, wall)
    if type(delta) ~= "number" or delta == 0 then return false end
    pruneClaims(now)
    local rest = takeSame(self.claims, delta)
    if rest == 0 then return false end
    if type(detail) == "function" then detail = detail() end
    self.pending[#self.pending + 1] = { amount = rest, t = now, detail = detail, wall = wall }
    return true
  end
  function u:Claim(amount, now)
    if type(amount) ~= "number" or amount == 0 then return end
    pruneClaims(now)
    local rest = takeSame(self.pending, amount)
    if rest ~= 0 then self.claims[#self.claims + 1] = { amount = rest, t = now } end
  end
  -- A claim taken back (a mail send that failed): it no longer waits for a change. Only claims still waiting are
  -- dropped; one that already met a change stays met (no money moved for a failed send, so it met none).
  function u:Unclaim(amount, now)
    if type(amount) ~= "number" or amount == 0 then return end
    pruneClaims(now)
    takeSame(self.claims, amount)
  end
  -- Name(source, now): the largest drop still waiting (of at least UNATTRIBUTED_MIN) is booked under that name: a dual
  -- spec whose gossip confirm the client did not send. Only while it waits, so the growth has to come within the hold.
  function u:Name(source, now)
    local best
    for _, e in ipairs(self.pending) do
      local big = e.amount <= -O.UNATTRIBUTED_MIN and now - e.t <= O.DUAL_WINDOW
      if big and (not best or e.amount < best.amount) then best = e end
    end
    if best then best.source, best.detail = source, nil end
    return best ~= nil
  end
  function u:Settle(now)
    local out
    for i = #self.pending, 1, -1 do
      local e = self.pending[i]
      if now - e.t >= O.UNATTRIBUTED_HOLD then
        table.remove(self.pending, i)
        if math.abs(e.amount) >= O.UNATTRIBUTED_MIN then
          out = out or {}
          table.insert(out, 1, { kind = "other", amount = e.amount, source = e.source or "Unattributed", detail = e.detail, t = e.wall })
        end
      end
    end
    return out
  end
  return u
end

-- What the player has open that can take their gold: the NPC's gossip window, the bank, the guild bank, the barber,
-- the stable. Open(key, name, now) / Close(key, now); Get(now) answers the newest one still open, or closed within
-- O.OPEN_GRACE seconds (a service closes its window as it charges), as { name = ... } (name nil when unreadable), or nil.
O.OPEN_GRACE = 2 -- seconds
function O.NewOpenTracker()
  local o = { list = {} }
  function o:Open(key, name, now)
    for i = #self.list, 1, -1 do if self.list[i].key == key then table.remove(self.list, i) end end
    self.list[#self.list + 1] = { key = key, name = name, t = now }
  end
  function o:Close(key, now)
    for _, e in ipairs(self.list) do if e.key == key and not e.closedAt then e.closedAt = now end end
  end
  function o:Get(now)
    for i = #self.list, 1, -1 do
      local e = self.list[i]
      if e.closedAt and now - e.closedAt > O.OPEN_GRACE then table.remove(self.list, i)
      else return e end
    end
  end
  return o
end

-- Trainer purchase label: "Riding" for riding skills (the name holds the word Riding, from the Blizzard
-- global RIDING when the client has it), else the service name.
function O.TrainerSource(name)
  name = U.ReadableString(name, "trainer service")
  if not name or name == "" then return nil end
  local word = rawget(_G, "RIDING")
  word = type(word) == "string" and word ~= "" and word or "Riding"
  if name:lower():find(word:lower(), 1, true) or name:lower():find("riding", 1, true) then return "Riding" end
  return name
end

-- ## Queries ----------------------------------------------------------------------------------

-- The records' rows, newest first (kinds: as Rows).
local function toRows(recs, own, kinds)
  local out = {}
  for _, r in ipairs(recs) do
    local kind = O.Kind(r, own)
    if not kinds or kinds[kind] then
      local amt = r.amount or 0
      out[#out + 1] = { id = r.id, kind = kind, t = r.t, char = r.char or "",
        source = (r.source == "Unattributed" and r.detail) and ("Unattributed: " .. r.detail) or r.source or "",
        amount = amt, inn = amt > 0 and amt or 0, out = amt < 0 and -amt or 0, itemCount = r.itemCount, itemID = r.itemID,
        manual = r.manual, edited = r.edited, orig = r.orig }
    end
  end
  return A.Query.Sort(out, "t", false)
end

-- Rows in the range for char (nil = everyone), newest first, one per record: id, kind, t, char, source, amount, inn,
-- out, itemCount, itemID. kinds ({ quest = true, ... }, nil = all) filters by type. Archived records are included.
-- extra: only its realm applies (Query.RealmScope). Totals, CSV and the selection sum read these; a list shows Fold(rows).
function O.Rows(db, range, char, now, kinds, extra)
  local Q = A.Query
  return toRows(Q.Filter(A.Archive.OtherList(db), range, char, now, Q.RealmScope(extra)), O.OwnSet(db), kinds)
end

-- ## Folded runs (display only) ------------------------------------------------------------------
-- One character's run of FOLD_MIN or more rows of one fold group, each within the group's gap of the next older one,
-- shows as one row; rows of other groups or characters in between stay where they are and do not break the run.
-- Only vendor sales fold; every purchase and buyback stays its own row. Mail, quests, trades and taxis never fold, nor
-- a line entered or edited by hand.
O.FOLD_MIN = 3
O.FOLD = {
  looted = { gap = 1800, label = "Looted" }, -- coin looted from corpses, chests and containers
  share = { gap = 1800, label = "Group share" }, -- your share of a group's loot
  unexplained = { gap = 300, label = "Unexplained (restricted)" },
  sold = { gap = 300, label = "Sold" }, -- vendor sales (a merchant visit)
  trainer = { gap = 300, label = "Trained" },
  repair = { gap = 300, label = "Repair" },
}

-- The fold group of a row (a key of O.FOLD), nil when it never folds.
local function foldGroup(r)
  if r.manual or r.edited then return nil end
  local k = r.kind
  if k == "loot" then return r.source == "group share" and "share" or "looted" end
  if k == "vendor" then return r.amount > 0 and "sold" or nil end
  if k == "trainer" or k == "repair" then return k end
  if k == "other" and r.source == "Unexplained (restricted)" then return "unexplained" end
end

-- rows newest first -> the shown rows, and for each shown row that belongs to a run (folded or not) the time an older
-- record must reach to still join that run (O.Recent reads on until none is left open).
local function fold(rows)
  local runOf, open = {}, {}
  for i, r in ipairs(rows) do
    local g = foldGroup(r)
    if g then
      local key = r.char .. "\0" .. g
      local run = open[key]
      if not run or run.first - (r.t or 0) > O.FOLD[g].gap then
        run = { group = g, parts = {} }
        open[key] = run
      end
      run.parts[#run.parts + 1] = r
      run.first = r.t or 0
      runOf[i] = run
    end
  end
  local out, reach = {}, {}
  for i, r in ipairs(rows) do
    local run, shown = runOf[i], r
    if run and #run.parts >= O.FOLD_MIN then
      shown = nil
      if run.parts[1] == r then
        shown = { kind = r.kind, char = r.char, t = r.t, first = run.first, n = #run.parts, amount = 0, inn = 0, out = 0,
          source = O.FOLD[run.group].label .. " \195\151 " .. #run.parts, parts = run.parts, ids = {} }
        for k, p in ipairs(run.parts) do
          shown.amount, shown.inn, shown.out = shown.amount + p.amount, shown.inn + p.inn, shown.out + p.out
          shown.ids[k] = p.id
        end
      end
    end
    if shown then
      out[#out + 1] = shown
      if run then reach[#out] = run.first - O.FOLD[run.group].gap end
    end
  end
  return out, reach
end

-- Rows newest first (O.Rows) -> the rows a list shows: each run folded into one row "Looted × n", "Sold × n"...
-- (t = newest, first = oldest, n = how many, amount/inn/out summed, parts = its rows newest first, ids = their ids;
-- no id, so no single record is edited or selected through it). The records and the totals stay as they are.
function O.Fold(rows)
  return (fold(rows))
end

-- The newest `limit` rows of every time for char, folded (Fold), for the Recent activity list. Reads only the records
-- they need: more until every run a kept row belongs to is whole, or every record is read. extra: only its realm applies.
function O.Recent(db, char, now, limit, extra)
  local Q = A.Query
  local list = A.Archive.OtherList(db)
  local own = O.OwnSet(db)
  local scope = Q.RealmScope(extra)
  local n = math.max(limit, 1)
  while true do
    local recs, all = Q.FilterNewest(list, "all", char, now, scope, n)
    local out, reach = fold(toRows(recs, own))
    -- the records not read are older than the oldest read one: a run is whole when none of them can join it
    local oldest, whole = recs[1] and (recs[1].t or 0), #out >= limit
    for i = 1, math.min(limit, #out) do
      if reach[i] and oldest > reach[i] then whole = false end
    end
    if all or whole then
      for i = #out, limit + 1, -1 do out[i] = nil end
      return out
    end
    n = n * 2
  end
end

-- Transfers are left out unless settings.includeTransfers is on.
function O.Totals(rows)
  local inn, out, n = 0, 0, 0
  local with = O.IncludeTransfers()
  for _, r in ipairs(rows) do
    if with or r.kind ~= "transfer" then inn = inn + r.inn; out = out + r.out; n = n + 1 end
  end
  return { count = n, inn = inn, out = out, net = inn - out }
end

function O.CSV(rows)
  local lines = {}
  for _, r in ipairs(rows) do
    lines[#lines + 1] = { date("%Y-%m-%d %H:%M:%S", r.t or 0), O.KIND_NAME[r.kind] or r.kind, r.source, r.amount, r.char }
  end
  return A.Query.CSV({ "Time", "Type", "Source", "Amount", "Character" }, lines)
end
