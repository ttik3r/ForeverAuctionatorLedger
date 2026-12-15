-- Extra capture, pure logic (no frames, no Blizzard calls); Recorder/Capture.lua feeds it. Unverified on Forever.
--   db.loot     = { {t, char, itemID, qty, source = "mob"|"node"|"container"|"item", sourceName? (a mob's name; a herb or ore node's from FAL-545 on),
--                    zone?, subzone?, guid? (source GUID), gather? = "herb"|"ore"|"skin"|"fish"|"cloth"|"chest",
--                    vk? (History.VersionKey of the link: random-suffix gear)} }
--                 (zone, subzone, guid and gather are on records from FAL-289 on, vk from FAL-358 on; older ones have none)
--   db.sessions = { {start, stop, seen, char, zones = {names}, played?, playedLevel?} }
--   db.crafts   = { {t, char, recipeID, itemID, qty, reagents = { {itemID, qty} }} }
--   db.owned    = { [char] = { t, list = { {auctionID, itemID, qty, buyout, timeLeftSeconds, status} } } }
--   db.ahVisits = { {t, stop, char, house, ah} }  -- auction house open (AUCTION_HOUSE_SHOW) to close
local A = AHLedger
local U = A.Util

-- ## Loot ------------------------------------------------------------------------------------

local Loot = {}
A.Loot = Loot

Loot.KEEP_DAYS = 90
Loot.WINDOW = 3 -- seconds: a chat line and a loot slot of the same item and quantity are one loot
local CHEST = { "chest", "strongbox", "cache", "crate", "barrel", "lockbox", "coffer", "footlocker", "trunk", "treasure" }

-- Source kind from a loot source GUID ("Creature-0-...", "GameObject-0-...", "Item-...") and its name.
-- GameObject is a node unless its name reads like a container (English words only). nil when unknown.
function Loot.SourceKind(guid, name)
  guid = U.ReadableString(guid, "loot source")
  local t = guid and guid:match("^(%a+)%-")
  if t == "Creature" or t == "Vehicle" or t == "Pet" then return "mob" end
  if t == "Item" then return "item" end
  if t == "GameObject" then
    local n = type(name) == "string" and name:lower() or ""
    for _, w in ipairs(CHEST) do if n:find(w, 1, true) then return "container" end end
    return "node"
  end
end

-- ## Gather kind -----------------------------------------------------------------------------
-- What a loot came from by the player's trade: herb, ore, skin, fish, cloth or chest. Decided per record.

Loot.GATHER_WINDOW = 3 -- seconds: a gather cast this soon before the loot window opened is that window's cast
-- Spell IDs by kind (every rank). Any other rank is found by name: it equals the name of the reference ID.
Loot.GATHER_SPELLS = {
  herb = { 2366, 2368, 3570, 11993 },
  ore = { 2575, 2576, 3564, 10248 },
  skin = { 8613, 8617, 8618, 10768 },
  fish = { 7620, 7731, 7732, 18248, 131474 },
}
local GATHER_REF = { herb = 2366, ore = 2575, skin = 8613, fish = 7620 }
local gatherIDs
local refNames = {} -- [nameOf] = { [spell name] = kind }

-- "herb" | "ore" | "skin" | "fish" for a cast spell, nil when it is no gather spell. nameOf(id) -> localized
-- spell name or nil (injected; the names of the reference IDs are read once per nameOf).
function Loot.GatherCast(spellID, nameOf)
  if type(spellID) ~= "number" then return nil end
  if not gatherIDs then
    gatherIDs = {}
    for kind, ids in pairs(Loot.GATHER_SPELLS) do for _, id in ipairs(ids) do gatherIDs[id] = kind end end
  end
  if gatherIDs[spellID] then return gatherIDs[spellID] end
  if type(nameOf) ~= "function" then return nil end
  local names = refNames[nameOf]
  if not names then
    names = {}
    for kind, id in pairs(GATHER_REF) do
      local n = nameOf(id)
      if type(n) == "string" and n ~= "" then names[n] = kind end
    end
    if next(names) then refNames[nameOf] = names end -- not cached while the client knows no name yet
  end
  local n = nameOf(spellID)
  return type(n) == "string" and names[n] or nil
end

-- The kind of the last gather cast ({kind, t}) when it is at most GATHER_WINDOW seconds before now, else nil.
function Loot.RecentCast(last, now)
  if type(last) == "table" and type(last.t) == "number" and type(now) == "number"
    and now >= last.t and now - last.t <= Loot.GATHER_WINDOW then
    return last.kind
  end
end

-- Item class numbers (Enum when the client has it): Trade Goods, and its Herb / Metal & Stone / Cloth subclasses.
local function tradeGoods()
  local class, sub = Enum and Enum.ItemClass, Enum and Enum.ItemTradeGoodsSubclass
  return (class and class.Tradegoods) or 7, (sub and sub.Herb) or 9, (sub and sub.MetalStone) or 7, (sub and sub.Cloth) or 5
end

-- Gather kind of one loot. ctx = { fishing = bool, cast = "herb"|"ore"|"skin"|"fish"|nil,
-- source = "mob"|"node"|"container"|"item"|nil, classID?, subclassID? }. First match wins: fishing loot, the
-- gather cast, a container, the item class (herb, ore, cloth); else nil.
function Loot.GatherKind(ctx)
  if type(ctx) ~= "table" then return nil end
  if ctx.fishing then return "fish" end
  if ctx.cast then return ctx.cast end
  if ctx.source == "container" then return "chest" end
  local goods, herb, ore, cloth = tradeGoods()
  if ctx.classID == goods then
    if ctx.subclassID == herb then return "herb" end
    if ctx.subclassID == ore then return "ore" end
    if ctx.subclassID == cloth then return "cloth" end
  end
  return nil
end

local lootPats
function Loot.ResetPatterns() lootPats = nil end
local function patterns()
  if not lootPats then
    lootPats = {
      multi = U.PatternFromGlobal(U.Global("LOOT_ITEM_SELF_MULTIPLE", "You receive loot: %sx%d.")),
      solo = U.PatternFromGlobal(U.Global("LOOT_ITEM_SELF", "You receive loot: %s.")),
      otherMulti = U.PatternFromGlobal(U.Global("LOOT_ITEM_MULTIPLE", "%s receives loot: %sx%d.")),
      otherSolo = U.PatternFromGlobal(U.Global("LOOT_ITEM", "%s receives loot: %s.")),
    }
  end
  return lootPats
end

-- CHAT_MSG_LOOT line of your own loot -> itemID, qty, link. nil for other players' loot and secret values.
function Loot.ParseChat(msg)
  msg = U.ReadableString(msg, "loot item line")
  if not msg then return nil end
  local pats = patterns()
  local a, b = msg:match(pats.multi)
  if a then
    local id, n, link = U.ItemIDFromLink(a), tonumber(b), a
    if not id then id, n, link = U.ItemIDFromLink(b), tonumber(a), b end -- swapped argument order in a locale
    if id and n then return id, n, link end
  end
  local link = msg:match(pats.solo)
  local id = link and U.ItemIDFromLink(link)
  if id then return id, 1, link end
end

-- CHAT_MSG_LOOT line of another player's loot ("Bob receives loot: [item]x2.") -> itemID, qty. nil for the player's own
-- lines and secret values. The player's own line is ParseChat's.
function Loot.ParseOther(msg)
  msg = U.ReadableString(msg, "loot item line")
  if not msg then return nil end
  local pats = patterns()
  local a, b, c = msg:match(pats.otherMulti)
  if a then
    for _, link in ipairs({ a, b, c }) do -- the link and the count, whatever order the locale gives them in
      local id = U.ItemIDFromLink(link)
      if id then
        for _, n in ipairs({ a, b, c }) do
          if n ~= link and n:match("^%d+$") then return id, tonumber(n) end
        end
      end
    end
  end
  a, b = msg:match(pats.otherSolo)
  for _, link in ipairs({ a or "", b or "" }) do
    local id = U.ItemIDFromLink(link)
    if id then return id, 1 end
  end
end

-- Optional fields of a loot record (old records have none): copied only when set.
local EXTRA = { "zone", "subzone", "guid", "gather", "vk", "level", "inst" }
local function withExtra(rec, extra)
  if type(extra) == "table" then
    for _, k in ipairs(EXTRA) do if extra[k] ~= nil then rec[k] = extra[k] end end
  end
  return rec
end

-- Merges the capture paths. Slot(): the loot window (has the source); Chat(): the player's own chat line (fallback).
-- A chat line waits WINDOW seconds for a slot of the same item and quantity; Flush() returns the unmatched.
-- The chat line is the player's own loot (LOOT_ITEM_SELF), so it confirms a slot. In a group the window also clears a
-- slot someone else won, so there the slot is not recorded when it clears: Hold() keeps it WINDOW seconds for the
-- player's own line (Chat() then returns it to be recorded) or another player's line (Other() drops it), and drops it
-- when neither comes. Solo, Slot() records at once. Slot() and Hold() return a record (nil: bad input, or held) and
-- true when its own chat line came first; Chat() returns the record of the slot it confirms (second value true: that
-- slot was held, so it is not recorded yet), else nothing.
function Loot.NewTracker()
  local l = { chat = {}, slots = {}, held = {}, others = {} }
  local function prune(list, now, closed) -- closed: an entry exactly WINDOW old goes too
    for i = #list, 1, -1 do
      local age = now - list[i].t
      if age > Loot.WINDOW or (closed and age >= Loot.WINDOW) then table.remove(list, i) end
    end
  end
  -- The player's chat lines are not pruned here: only Flush() expires them, so each one is recorded (Slot() prunes them,
  -- as it always did).
  local function pruneAll(self, now)
    prune(self.slots, now); prune(self.held, now); prune(self.others, now)
  end
  local function take(list, itemID, qty)
    for i, e in ipairs(list) do
      if e.itemID == itemID and e.qty == qty then table.remove(list, i); return e end
    end
  end
  local function valid(itemID, qty) return type(itemID) == "number" and type(qty) == "number" and qty > 0 end
  function l:Slot(itemID, qty, source, sourceName, now, extra)
    if not valid(itemID, qty) then return nil end
    pruneAll(self, now); prune(self.chat, now)
    local rec = withExtra({ t = now, itemID = itemID, qty = qty, source = source, sourceName = sourceName }, extra)
    if take(self.chat, itemID, qty) then return rec, true end -- the chat line of this slot came first
    self.slots[#self.slots + 1] = { itemID = itemID, qty = qty, t = now, rec = rec }
    return rec, false
  end
  function l:Hold(itemID, qty, source, sourceName, now, extra)
    if not valid(itemID, qty) then return nil end
    pruneAll(self, now)
    local rec = withExtra({ t = now, itemID = itemID, qty = qty, source = source, sourceName = sourceName }, extra)
    if take(self.chat, itemID, qty) then return rec, true end -- the player's line came first: theirs
    if take(self.others, itemID, qty) then return nil end -- another player's line came first: theirs
    self.held[#self.held + 1] = { itemID = itemID, qty = qty, t = now, rec = rec }
  end
  function l:Chat(itemID, qty, source, sourceName, now, extra)
    if not valid(itemID, qty) then return end
    pruneAll(self, now)
    local slot = take(self.slots, itemID, qty)
    if slot then return slot.rec end -- the slot already recorded it
    slot = take(self.held, itemID, qty)
    if slot then return slot.rec, true end
    self.chat[#self.chat + 1] = { itemID = itemID, qty = qty, source = source, sourceName = sourceName, t = now, extra = extra }
  end
  -- Another player's loot line: drops the held slot it is for, or waits for the slot.
  function l:Other(itemID, qty, now)
    if not valid(itemID, qty) then return end
    pruneAll(self, now)
    if take(self.held, itemID, qty) then return end
    self.others[#self.others + 1] = { itemID = itemID, qty = qty, t = now }
  end
  function l:Flush(now)
    local out = {}
    prune(self.held, now, true); prune(self.others, now, true)
    for i = #self.chat, 1, -1 do
      local e = self.chat[i]
      if now - e.t >= Loot.WINDOW then
        table.insert(out, 1, withExtra({ t = e.t, itemID = e.itemID, qty = e.qty, source = e.source, sourceName = e.sourceName }, e.extra))
        table.remove(self.chat, i)
      end
    end
    return out
  end
  return l
end

-- Moves loot older than KEEP_DAYS into the archive (Archive.ArchiveLoot). Returns the count moved.
function Loot.Prune(db, now)
  if type(db.loot) ~= "table" then return 0 end
  return A.Archive.ArchiveLoot(db, (now or time()) - Loot.KEEP_DAYS * 86400)
end

-- ## Sessions --------------------------------------------------------------------------------

local Sessions = {}
A.Sessions = Sessions

Sessions.MAX_ZONES = 6
Sessions.MAX_KEEP = 200
Sessions.RESUME = 120 -- seconds: a login this soon after a logout of the same character (a reload) continues it
Sessions.SHOW = 10

-- Adds a zone name to the session's distinct list (capped). True when added.
function Sessions.AddZone(rec, zone)
  zone = U.ReadableString(zone, "zone")
  if not zone or zone == "" then return false end
  rec.zones = rec.zones or {}
  for _, z in ipairs(rec.zones) do if z == zone then return false end end
  if #rec.zones >= Sessions.MAX_ZONES then return false end
  rec.zones[#rec.zones + 1] = zone
  return true
end

-- Starts a session for char (or continues the last one of that character when it ended within RESUME seconds),
-- closes sessions a crash left open (stop = last time seen), caps the list. Returns the live session record.
function Sessions.Start(db, char, now, zone)
  db.sessions = db.sessions or {}
  local list = db.sessions
  for _, s in ipairs(list) do
    if not s.stop then s.stop = math.max(s.seen or s.start or 0, s.start or 0) end
  end
  local last = list[#list]
  if last and last.char == char and now >= (last.stop or 0) and now - (last.stop or 0) <= Sessions.RESUME then
    last.stop, last.seen = nil, now
    Sessions.AddZone(last, zone)
    return last
  end
  local rec = { start = now, seen = now, char = char, zones = {} }
  Sessions.AddZone(rec, zone)
  list[#list + 1] = rec
  while #list > Sessions.MAX_KEEP do table.remove(list, 1) end
  return rec
end

function Sessions.Touch(rec, now) if rec and not rec.stop then rec.seen = now end end
function Sessions.Stop(rec, now) if rec and not rec.stop then rec.stop, rec.seen = now, now end end

function Sessions.SetPlayed(rec, total, level)
  if not rec then return end
  if type(total) == "number" and U.Readable(total) then rec.played = total end
  if type(level) == "number" and U.Readable(level) then rec.playedLevel = level end
end

-- Price in copper of an item id, of its version vk (History.VersionKey) when given: Auctionator's home price, else the
-- market value; nil when unknown. A version without a price of its own has none, never the item id's (Market.PriceKey).
function Sessions.DefaultPrice(itemID, vk)
  local H, M = A.History, A.Market
  local key = M and M.PriceKey and M.PriceKey(itemID, vk) or itemID
  local ok, p = false, nil
  if H and H.HomePrice then
    if key ~= itemID then ok, p = pcall(H.HomePrice, nil, key) else ok, p = pcall(H.HomePrice, itemID) end
  end
  if ok and type(p) == "number" then return p end
  if M and M.ValueOf then
    local ok2, v = pcall(M.ValueOf, tostring(key))
    if ok2 and type(v) == "table" and type(v.value) == "number" then return v.value end
  end
end

-- Fills the results of several sessions in one pass over the other-activity and loot records (not one pass per
-- session). list: { { s = session, r = result } }. Only a session's character and time span count. Items looted from
-- an item (source "item": disenchant, prospect, mill, an opened box) are left out: what went in was already loot or
-- bought, so counting what came out would count it twice.
local function fillSessions(db, list, priceFn, now)
  if #list == 0 then return end
  priceFn = priceFn or Sessions.DefaultPrice
  now = now or time()
  local lo, hi = math.huge, -math.huge
  for _, e in ipairs(list) do
    local s = e.s
    e.from, e.to = s.start or 0, s.stop or now
    e.r = { hours = math.max(0, e.to - e.from) / 3600, gold = 0, items = 0, itemValue = 0, repairs = 0 }
    if e.from < lo then lo = e.from end
    if e.to > hi then hi = e.to end
  end
  for _, o in ipairs(A.Archive.OtherList(db)) do
    local t = o.t or 0
    if t >= lo and t <= hi and (o.kind == "loot" or o.kind == "repair") then
      local amount = o.amount or 0
      for _, e in ipairs(list) do
        if o.char == e.s.char and t >= e.from and t <= e.to then
          if o.kind == "loot" and amount > 0 then e.r.gold = e.r.gold + amount
          elseif o.kind == "repair" and amount < 0 then e.r.repairs = e.r.repairs - amount end
        end
      end
    end
  end
  local cache, M = {}, A.Market
  for _, l in ipairs(A.Archive.LootList(db)) do
    local t = l.t or 0
    if t >= lo and t <= hi and l.source ~= "item" then
      for _, e in ipairs(list) do
        if l.char == e.s.char and t >= e.from and t <= e.to then
          local qty = l.qty or 1
          e.r.items = e.r.items + qty
          -- one price per price key: a random-suffix version priced of its own apart from the item id
          local key = l.vk and M and M.PriceKey(l.itemID, l.vk) or l.itemID
          if cache[key] == nil then
            local ok, p
            if key ~= l.itemID then ok, p = pcall(priceFn, l.itemID, l.vk) else ok, p = pcall(priceFn, l.itemID) end
            cache[key] = (ok and type(p) == "number") and p or false
          end
          if cache[key] then e.r.itemValue = e.r.itemValue + cache[key] * qty end
        end
      end
    end
  end
  for _, e in ipairs(list) do
    local r = e.r
    r.net = r.gold + r.itemValue - r.repairs
    r.gph = r.hours >= 1 / 60 and r.net / r.hours or nil
  end
end

-- Gold per hour of one session. priceFn(itemID, vk) -> copper or nil (default: DefaultPrice; vk: the loot's
-- History.VersionKey, when it has one).
-- Returns { hours, gold (looted money), items (quantity), itemValue, repairs, net, gph (nil under a minute) }.
-- net = gold + itemValue - repairs; only the session's character and time span count.
function Sessions.GoldPerHour(db, s, priceFn, now)
  local list = { { s = s } }
  fillSessions(db, list, priceFn, now)
  return list[1].r
end

-- The last n sessions, newest first, each { start, stop, char, zones (text), played, open, hours, gold, items,
-- itemValue, repairs, net, gph }.
function Sessions.Rows(db, n, priceFn, now)
  now = now or time()
  local out, list = {}, db.sessions or {}
  local entries = {}
  for i = #list, math.max(1, #list - (n or Sessions.SHOW) + 1), -1 do entries[#entries + 1] = { s = list[i] } end
  fillSessions(db, entries, priceFn, now)
  for _, e in ipairs(entries) do
    local s, r = e.s, e.r
    r.start, r.stop, r.char, r.open, r.played = s.start, s.stop, s.char, s.stop == nil, s.played
    r.zones = table.concat(s.zones or {}, ", ")
    out[#out + 1] = r
  end
  return out
end

-- ## AH visits -------------------------------------------------------------------------------
-- One record per auction house visit: opened (AUCTION_HOUSE_SHOW) to closed (AUCTION_HOUSE_CLOSED or logout).
-- Recorded from AHL-78 on; Results reads them as hours of AH time.

local Visits = {}
A.AHVisits = Visits

Visits.MAX_KEEP = 1000
Visits.MAX_SECONDS = 3 * 3600 -- one visit counts at most this long (left open at the auctioneer)
Visits.RESUME = 60            -- seconds: reopening the same character's AH this soon continues the visit

-- Starts a visit (or continues the character's last one when it closed within RESUME seconds). A visit a
-- crash left open is closed at its start (it counts nothing). Caps the list. Returns the live record.
function Visits.Open(db, char, now, house, ah)
  db.ahVisits = type(db.ahVisits) == "table" and db.ahVisits or {}
  local list = db.ahVisits
  Visits.CloseStale(db)
  local last = list[#list]
  if last and last.char == char and last.stop and now >= last.stop and now - last.stop <= Visits.RESUME
    and last.house == house and last.ah == ah then
    last.stop = nil
    return last
  end
  local rec = { t = now, char = char, house = house, ah = ah }
  list[#list + 1] = rec
  while #list > Visits.MAX_KEEP do table.remove(list, 1) end
  return rec
end

function Visits.Close(rec, now) if rec and not rec.stop then rec.stop = math.max(rec.t, now) end end

-- A visit still open when no AH is (left by a crash) ends at its start. Only the newest can be open: every
-- Open closes it before adding one.
function Visits.CloseStale(db)
  local list = type(db.ahVisits) == "table" and db.ahVisits or {}
  local last = list[#list]
  if last and not last.stop then last.stop = last.t end
end

-- End time a visit counts to: its close (now while open), at most MAX_SECONDS after it opened.
function Visits.End(v, now)
  return math.min(v.stop or now, v.t + Visits.MAX_SECONDS)
end

-- ## Crafts ----------------------------------------------------------------------------------

local Crafts = {}
A.Crafts = Crafts

Crafts.MAX_KEEP = 5000

-- Count change per item id between two { [itemID] = count } bag snapshots.
-- Returns gained, spent: lists of { itemID, qty }, biggest first.
function Crafts.DiffBags(before, after)
  local gained, spent = {}, {}
  for id, n in pairs(after or {}) do
    local d = n - ((before or {})[id] or 0)
    if d > 0 then gained[#gained + 1] = { id, d } end
  end
  for id, n in pairs(before or {}) do
    local d = n - ((after or {})[id] or 0)
    if d > 0 then spent[#spent + 1] = { id, d } end
  end
  local function by(a, b) if a[2] ~= b[2] then return a[2] > b[2] end return a[1] < b[1] end
  table.sort(gained, by); table.sort(spent, by)
  return gained, spent
end

-- Builds a craft record. out = { itemID, qty }, reagents = { {itemID, qty} }. nil without an output item.
function Crafts.Record(char, recipeID, out, reagents, now)
  if type(out) ~= "table" or type(out[1]) ~= "number" then return nil end
  local list = {}
  for _, e in ipairs(reagents or {}) do
    if type(e[1]) == "number" and type(e[2]) == "number" and e[2] > 0 then list[#list + 1] = { e[1], e[2] } end
  end
  return { t = now, char = char, recipeID = recipeID, itemID = out[1],
    qty = (type(out[2]) == "number" and out[2] > 0) and out[2] or 1, reagents = list }
end

function Crafts.Add(db, rec)
  if not rec then return nil end
  db.crafts = db.crafts or {}
  table.insert(db.crafts, rec)
  while #db.crafts > Crafts.MAX_KEEP do table.remove(db.crafts, 1) end
  return rec
end

-- Crafts by output item id, one pass per data version and list length (weak, per list).
local craftIndex = setmetatable({}, { __mode = "k" })
local function craftsOf(list)
  local n, v = #list, A.Data.version
  local ix = craftIndex[list]
  if ix and ix.v == v and ix.n == n then return ix.by end
  local by = {}
  for i = 1, n do
    local c = list[i]
    if type(c) == "table" and c.itemID then
      local l = by[c.itemID]
      if l then l[#l + 1] = c else by[c.itemID] = { c } end
    end
  end
  craftIndex[list] = { v = v, n = n, by = by }
  return by
end

-- What the reagents of one craft cost when it was made (copper, the record's `cost`): each reagent at its cost
-- basis (Cost.Basis: what you paid, your crafts of it), else at its price then (priceFn, default
-- Sessions.DefaultPrice). nil when a reagent has neither, or without reagents.
function Crafts.CostAtCraft(reagents, db, priceFn)
  if not (reagents and reagents[1]) then return nil end
  priceFn = priceFn or Sessions.DefaultPrice
  local total = 0
  for _, e in ipairs(reagents or {}) do
    local p = A.Cost and db and A.Cost.Basis(db, { itemID = e[1] })
    if not p then
      local ok, v = pcall(priceFn, e[1])
      p = ok and type(v) == "number" and v or nil
    end
    if not p then return nil end
    total = total + p * e[2]
  end
  return math.floor(total + 0.5)
end

-- Average reagent cost of one unit of itemID over every recorded craft of it (copper), or nil when there is no
-- craft or a craft has neither a recorded cost nor a price for every reagent. A craft's recorded `cost`
-- (CostAtCraft, stored when it was made) is used as is; crafts recorded without one are priced at today's
-- market (priceFn, default Sessions.DefaultPrice). Second result: true when any craft was priced that way
-- (an estimate). Feeds the "crafted" cost basis (Cost.FromCrafts).
function Crafts.CostOf(itemID, db, priceFn)
  db = db or A.DB.Get()
  priceFn = priceFn or Sessions.DefaultPrice
  local total, units, estimated = 0, 0, false
  for _, c in ipairs(craftsOf((db and db.crafts) or {})[itemID] or {}) do
    if (c.qty or 0) > 0 and type(c.cost) == "number" then
      total, units = total + c.cost, units + c.qty
    elseif (c.qty or 0) > 0 and #(c.reagents or {}) > 0 then
      local cost, known = 0, true
      for _, e in ipairs(c.reagents) do
        local ok, p = pcall(priceFn, e[1])
        if ok and type(p) == "number" then cost = cost + p * e[2] else known = false; break end
      end
      if known then total, units, estimated = total + cost, units + c.qty, true end
    end
  end
  if units == 0 then return nil end
  return total / units, estimated
end

-- ## Own auctions ----------------------------------------------------------------------------

local Owned = {}
A.Owned = Owned

Owned.MAX = 300

-- GetOwnedAuctions() entries -> list { auctionID, itemID, ilvl, suffix (the item key's variant: what the undercut scan
-- searches), link, qty, buyout, timeLeftSeconds, status, bid (true when someone bid: it can't be cancelled) }.
function Owned.Snapshot(owned)
  local out = {}
  for _, info in ipairs(type(owned) == "table" and owned or {}) do
    if type(info) == "table" and #out < Owned.MAX then
      local key = type(info.itemKey) == "table" and info.itemKey or {}
      out[#out + 1] = { auctionID = info.auctionID, itemID = key.itemID, ilvl = key.itemLevel, suffix = key.itemSuffix,
        link = info.itemLink, qty = info.quantity, buyout = info.buyoutAmount, timeLeftSeconds = info.timeLeftSeconds,
        status = info.status, bid = info.bidder ~= nil or nil }
    end
  end
  return out
end

-- Replaces the character's snapshot; no history.
function Owned.Store(db, char, owned, now)
  db.owned = db.owned or {}
  db.owned[char] = { t = now, list = Owned.Snapshot(owned) }
  return db.owned[char]
end
