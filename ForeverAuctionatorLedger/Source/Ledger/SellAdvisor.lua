-- Bag sell advisor (AHL-63): gathers the inputs of the sell verdict (Ledger/Verdict.lua: AH, vendor or
-- disenchant, net per unit) for the item tooltip and for the bag list of the Auction House panel. Never
-- posts, sells or destroys anything.
-- One AH per pass (ctx.ah: the one you are at, faction when none is open); every input is read at it.
--   market   Market.ValueOf at that AH (home: Auctionator and our candles; Blackwater: our Blackwater candles)
--   cut      U.Cut of that AH (learned from your sale invoices, else the known rate)
--   vendor   History.VendorPrice (the client's sell price, else Auctionator); none when the bag slot has hasNoValue
--   deposit  for a 24 h post (SellChance.HORIZON_DURATION, the post the chance is for): the client's own
--            (Util.GameDeposit) while that AH is open, else learned from your newest posting of the item
--            (Verdict.LearnedDeposits) scaled to the AH and 24 h, else the formula at that AH's rate
--   chance   SellChance.Chance at that AH within 24 h (the item tooltip's sell chance line); its prior
--            estimate when you never posted the item
--   de       ItemStats.Destroy (measured disenchants, else Auctionator's value); a candidate only when
--            a character is known to disenchant (db.canDE[char])
-- Soulbound, quest and openable items (lockboxes, junkboxes, clams) are skipped. Kept items (Ledger/Kept.lua) are
-- priced like the rest but listed in a Keep group after the sell ways, outside the totals. The bag list is
-- built in batches across frames and rebuilt debounced. TooltipFlags, SkipReason, CanDisenchant and
-- Group are pure (tested offline).
local A = AHLedger
local U = A.Util
local SA = {}
A.SellAdvisor = SA

SA.DISENCHANT_SPELL = 13262
SA.QUEST_CLASS = 12 -- Enum.ItemClass.Questitem
SA.BATCH = 4        -- bag slots read or items priced per frame (pricing reads the item's records)
SA.DEBOUNCE = 1.0   -- seconds of bag quiet before the list is rebuilt

SA.ACTIONS = { "ah", "vendor", "de" } -- list order
SA.KEEP = "keep" -- the group of kept items, after the ways (not a way: nothing is sold)
SA.LABEL = { ah = "AH", vendor = "Vendor", de = "Disenchant" }
SA.SHORT = { ah = "AH", vendor = "vendor", de = "DE" }
SA.GROUP_LABEL = { ah = "Post on the AH", vendor = "Sell to a vendor", de = "Disenchant", keep = "Keep" }
SA.COLOR = { ah = "|cffffd100", vendor = "|cffd0d0d0", de = "|cffa335ee", keep = "|cff80c0ff" }

-- ## Item filters -----------------------------------------------------------------------

local function readable(v) return not issecretvalue or not issecretvalue(v) end

-- Flags from an item tooltip's text lines (TooltipData { lines = { { leftText } } } or an array of
-- strings): { bound, quest, openable }. Secret strings are skipped.
function SA.TooltipFlags(data)
  local f = {}
  local lines = type(data) == "table" and (data.lines or data) or nil
  if type(lines) ~= "table" then return f end
  local bound = { [ITEM_SOULBOUND or "Soulbound"] = true, [ITEM_ACCOUNTBOUND or "Account Bound"] = true,
    [ITEM_BNETACCOUNTBOUND or "Battle.net Account Bound"] = true }
  local quest = ITEM_BIND_QUEST or "Quest Item"
  local open, locked = ITEM_OPENABLE or "<Right Click to Open>", LOCKED or "Locked"
  for _, l in ipairs(lines) do
    local t = type(l) == "table" and l.leftText or l
    if readable(t) and type(t) == "string" then
      if bound[t] then f.bound = true
      elseif t == quest then f.quest = true
      elseif t == open or t == locked then f.openable = true end
    end
  end
  return f
end

-- Why an item is left out ("soulbound" | "quest" | "openable") or nil.
-- it = { bound, quest, openable, classID }.
function SA.SkipReason(it)
  if it.bound then return "soulbound" end
  if it.quest or it.classID == SA.QUEST_CLASS then return "quest" end
  if it.openable then return "openable" end
  return nil
end

-- classID, subClassID of an item (StatsMore.ClassOf, GetItemInfoInstant), nil when unknown.
local function classOf(itemID)
  local SM = A.StatsMore
  if SM and SM.ClassOf then return SM.ClassOf(itemID) end
  return nil
end

-- ## Who can disenchant -------------------------------------------------------------------

-- Can the current character disenchant? true / false, nil when the spell API is missing.
function SA.KnowsDisenchant()
  for _, fn in ipairs({ IsPlayerSpell, IsSpellKnown }) do
    if type(fn) == "function" then
      local ok, v = pcall(fn, SA.DISENCHANT_SPELL)
      if ok and type(v) == "boolean" then return v end
    end
  end
  return nil
end

-- Store the current character's ability in db.canDE[char].
function SA.RecordAbility()
  if not A.DB.ready then return end
  local v = SA.KnowsDisenchant()
  if v == nil then return end
  local db = A.DB.Get()
  db.canDE = db.canDE or {}
  db.canDE[U.Char()] = v
end

-- Some character can disenchant: true; every known character checked and none can: false; else nil.
-- Ignored characters count for neither.
function SA.CanDisenchant(db)
  local Q = A.Query
  local known = db.canDE or {}
  local any = false
  for c, v in pairs(known) do
    if not Q.IsIgnored(c) then
      if v then return true end
      any = true
    end
  end
  if not any then return nil end
  for c in pairs(db.inv or {}) do if known[c] == nil and not Q.IsIgnored(c) then return nil end end
  return false
end

-- ## Verdict inputs -----------------------------------------------------------------------

-- Shared inputs of one pass: { db, now, ah, cut, canDE, deposits }. ah defaults to the open AH.
function SA.Context(db, now, ah)
  if ah == nil then ah = U.AH() end
  local V = A.Verdict
  local deposits = A.ItemStats.Cached("sa|dep", now, function() return V.LearnedDeposits(db.postings) end)
  return { db = db, now = now, ah = ah, cut = U.Cut(ah), canDE = SA.CanDisenchant(db), deposits = deposits }
end

-- Verdict.Compute result for one item = { itemID, link, name } (plus canDE and duration, and `inexact` = true
-- when the market value it used is not Auctionator's price for this exact version: History.IsExact == false), or nil.
function SA.Evaluate(item, ctx)
  local H, V = A.History, A.Verdict
  local id = item.itemID
  -- hasNoValue in the bag slot: no vendor will buy it, whatever price a source reports
  local vendor = not item.noValue and H and H.VendorPrice(id, item.link) or nil
  local key = (H and H.DBKeyForItem(item.link or id)) or (id and tostring(id))
  local value = key and A.Market.ValueOf(key, ctx.now, ctx.db, ctx.ah)
  local learned = id and ctx.deposits[id]
  -- the deposit of the post the chance is for: SellChance's 24 h horizon
  local duration = A.SellChance.HORIZON_DURATION
  -- item.count (the bag list's copies of the item) priced as one auction; the tooltip has none: one unit
  local deposit, dsrc = V.Deposit(learned, vendor, duration, ctx.ah, item.count)
  local game = ctx.ah == U.AH() and U.GameDeposit(id, duration)
  if game then deposit, dsrc = game, "game" end
  local c = A.SellChance.Chance(id, { db = ctx.db, now = ctx.now, name = item.name, ah = ctx.ah })
  local M = A.Modules
  -- the Vendor and Disenchant ways are those modules' work: with one off, the item is not priced that way
  local d = M.On("disenchant") and A.ItemStats.Destroy({ itemID = id, link = item.link, name = item.name }, ctx.now) or nil
  local r = V.Compute({ market = value and value.value, vendor = M.On("vendor") and vendor or nil, de = d and d.de, canDE = ctx.canDE,
    deposit = deposit, depositSource = dsrc, duration = duration, ah = ctx.ah, chance = c.chance,
    confidence = c.confidence, hours = c.horizon, cut = ctx.cut })
  if r then
    r.canDE, r.duration = ctx.canDE, duration
    if value and H and H.IsExact(item.link or id) == false then r.inexact = true end
  end
  return r
end

-- Tooltip verdict for an item (cached a few seconds), or nil when skipped or worthless.
-- item = { itemID, link, name, flags = SA.TooltipFlags result }.
function SA.ForItem(item, now)
  if not item.itemID then return nil end
  local f = item.flags or {}
  if SA.SkipReason({ bound = f.bound, quest = f.quest, openable = f.openable, classID = classOf(item.itemID) }) then
    return nil
  end
  local db = A.DB.Get()
  local ah = U.AH()
  local key = "sa|" .. A.ItemStats.ItemKey(item) .. "|" .. tostring(ah)
  return A.ItemStats.Cached(key, now, function() return SA.Evaluate(item, SA.Context(db, now, ah)) or false end) or nil
end

-- ## Bag list ---------------------------------------------------------------------------

-- ### Item types
-- Inside a sell-way group the items fall in types from the item's classID and subClassID. Trade Goods split by
-- subclass (Cloth, Herb, Metal & Stone ...), Consumables by Potion, Elixir, Flask, Scroll and Food & Drink (the other
-- consumables stay "Consumable"), Quest and Miscellaneous items and items whose class is not known are "Other", every other
-- class is one type of its own (Weapon, Armor, Recipe ...). Names come from the client (GetItemClassInfo /
-- GetItemSubClassInfo through StatsMore), the English ones below only when it has none.
SA.TYPE_MIN = 5 -- a group of this many items or fewer is drawn without type sub-headers
local TRADE_GOODS, CONSUMABLE, MISC = 7, 0, 15
local TRADE_SUB = { [1] = "Parts", [2] = "Explosives", [3] = "Devices", [4] = "Jewelcrafting", [5] = "Cloth", [6] = "Leather",
  [7] = "Metal & Stone", [8] = "Cooking", [9] = "Herb", [10] = "Elemental", [12] = "Enchanting", [13] = "Materials" }
local CONSUMABLE_SUB = { [1] = "Potion", [2] = "Elixir", [3] = "Flask", [4] = "Scroll", [5] = "Food & Drink" }
local CLASS_NAME = { [0] = "Consumable", "Container", "Weapon", "Gem", "Armor", "Reagent", "Projectile", "Trade Goods",
  "Item Enhancement", "Recipe", "Money", "Quiver", "Quest", "Key", "Permanent", "Miscellaneous", "Glyph" }

local function clientName(isSub, classID, subClassID)
  local SM = A.StatsMore
  if not SM then return nil end
  local n = isSub and SM.SubClassName(classID, subClassID) or SM.ClassName(classID)
  if n ~= SM.UNKNOWN then return n end
end

-- key, label of the type of an item with this class and subclass (both nil = unknown: "Other").
function SA.TypeOf(classID, subClassID)
  if type(classID) ~= "number" or classID == 12 or classID == MISC then return "other", "Other" end
  if classID == TRADE_GOODS and TRADE_SUB[subClassID] then
    return "7:" .. subClassID, clientName(true, classID, subClassID) or TRADE_SUB[subClassID]
  end
  if classID == CONSUMABLE and CONSUMABLE_SUB[subClassID] then
    return "0:" .. subClassID, clientName(true, classID, subClassID) or CONSUMABLE_SUB[subClassID]
  end
  return tostring(classID), clientName(false, classID) or CLASS_NAME[classID] or "Other"
end

local function byTotal(x, y)
  if x.total ~= y.total then return x.total > y.total end
  return (x.label or "") < (y.label or "")
end

-- The types of a group's items (items already by total desc): { { key, label, items, total, count } } by
-- subtotal desc, items inside a type keep the group's order.
local function typesOf(items)
  local by, list = {}, {}
  for _, it in ipairs(items) do
    local key, label = SA.TypeOf(it.classID, it.subClassID)
    local t = by[key]
    if not t then
      t = { key = key, label = label, items = {}, total = 0, count = 0 }
      by[key] = t
      list[#list + 1] = t
    end
    t.items[#t.items + 1] = it
    t.total, t.count = t.total + it.total, t.count + (it.count or 1)
  end
  table.sort(list, byTotal)
  return list
end

-- The sub-headed types of a sell-way group for the list, or nil: more than SA.TYPE_MIN items and at least two
-- types (one type would only repeat the group header).
function SA.Types(g)
  if #g.items > SA.TYPE_MIN and #g.types > 1 then return g.types end
  return nil
end

-- items: array of { itemID, count, verdict, kept, classID, subClassID }. Returns { groups = { { action, label, items,
-- total, count, types } } in SA.ACTIONS order, then the Keep group (action SA.KEEP: the kept items, priced or not;
-- its total is what they are worth at their best way, left out of R.total). Empty groups are left out, items by
-- total desc, types = typesOf the items. R = { groups, total, unpriced (not kept, no verdict) }. item.total = net x
-- count (0 for a kept item without a verdict).
function SA.Group(items)
  local by = {}
  for _, a in ipairs(SA.ACTIONS) do by[a] = { action = a, label = SA.GROUP_LABEL[a], items = {}, total = 0, count = 0 } end
  local keep = { action = SA.KEEP, label = SA.GROUP_LABEL.keep, items = {}, total = 0, count = 0 }
  local R = { groups = {}, total = 0, unpriced = 0 }
  for _, it in ipairs(items) do
    local v = it.verdict
    if it.kept then
      it.total = v and v.net * (it.count or 1) or 0
      keep.items[#keep.items + 1] = it
      keep.total, keep.count = keep.total + it.total, keep.count + (it.count or 1)
    elseif v then
      local g = by[v.best]
      it.total = v.net * (it.count or 1)
      g.items[#g.items + 1] = it
      g.total, g.count = g.total + it.total, g.count + (it.count or 1)
      R.total = R.total + it.total
    else
      R.unpriced = R.unpriced + 1
    end
  end
  by[SA.KEEP] = keep
  for _, a in ipairs({ "ah", "vendor", "de", SA.KEEP }) do
    local g = by[a]
    if #g.items > 0 then
      table.sort(g.items, function(x, y)
        if x.total ~= y.total then return x.total > y.total end
        return (x.itemID or 0) < (y.itemID or 0)
      end)
      g.types = typesOf(g.items)
      R.groups[#R.groups + 1] = g
    end
  end
  return R
end

-- The Keep group of a result, or nil.
function SA.KeepGroup(R)
  for _, g in ipairs(R and R.groups or {}) do
    if g.action == SA.KEEP then return g end
  end
end

-- Regroup the last pass after keep marks changed (Kept.Set), without reading the bags again, and tell the listeners.
function SA.Regroup(db)
  local R = SA.state.result
  if not (R and R.items) then return end
  for _, it in ipairs(R.items) do it.kept = A.Kept.Is(db, it.itemID) end
  local N = SA.Group(R.items)
  N.items, N.skipped, N.t, N.ah = R.items, R.skipped, R.t, R.ah
  SA.state.result = N
  for _, fn in ipairs(SA.listeners) do pcall(fn, N) end
end

-- Container API: modern C_Container, else the old globals (positional returns).
local function containerApi()
  local C = C_Container
  if C and C.GetContainerNumSlots and C.GetContainerItemInfo then
    return { numSlots = C.GetContainerNumSlots, info = C.GetContainerItemInfo, modern = true,
      quest = C.GetContainerItemQuestInfo }
  end
  if GetContainerNumSlots and GetContainerItemInfo then
    return { numSlots = GetContainerNumSlots, info = GetContainerItemInfo, quest = GetContainerItemQuestInfo }
  end
  return nil
end
SA.ContainerApi = containerApi -- the Mail helper reads the bags the same way

-- One bag slot: { itemID, link, count, bound, quest, openable, noValue, locked, classID, subClassID, bag, slot } or nil.
-- locked: the client holds the item (attached to the mail being written, on the cursor, being traded).
function SA.ReadSlot(api, bag, slot)
  local e
  if api.modern then
    local ok, v = pcall(api.info, bag, slot)
    if not ok or type(v) ~= "table" then return nil end
    e = { itemID = v.itemID, link = v.hyperlink, count = v.stackCount or 1, bound = v.isBound == true,
      openable = v.hasLoot == true, noValue = v.hasNoValue == true, locked = v.isLocked == true }
  else
    local ok, tex, count, locked, _, _, lootable, link, _, noValue, itemID = pcall(api.info, bag, slot)
    if not ok or (tex == nil and link == nil) then return nil end
    e = { itemID = itemID or (type(link) == "string" and U.ItemIDFromLink(link)) or nil, link = link,
      count = count or 1, openable = lootable == true, noValue = noValue == true, locked = locked and true or false }
  end
  if type(e.itemID) ~= "number" then return nil end
  if type(e.link) ~= "string" or not readable(e.link) then e.link = nil end
  if api.quest then
    local ok, q = pcall(api.quest, bag, slot)
    if ok then
      if type(q) == "table" then e.quest = q.isQuestItem == true or q.questID ~= nil
      elseif q then e.quest = true end
    end
  end
  if C_TooltipInfo and C_TooltipInfo.GetBagItem then
    local ok, data = pcall(C_TooltipInfo.GetBagItem, bag, slot)
    if ok then
      local f = SA.TooltipFlags(data)
      e.bound = e.bound or f.bound
      e.quest = e.quest or f.quest
      e.openable = e.openable or f.openable
    end
  end
  e.classID, e.subClassID = classOf(e.itemID)
  e.bag, e.slot = bag, slot
  return e
end

SA.state = { running = false, pending = false, timer = false, result = nil }
SA.listeners = {}

function SA.after(sec, fn)
  if C_Timer and C_Timer.After then C_Timer.After(sec, fn) else fn() end
end

-- fn(result) after every finished bag pass.
function SA.Subscribe(fn) SA.listeners[#SA.listeners + 1] = fn end

-- Read and price the current character's bags, SA.BATCH slots or items per frame. A request while a
-- pass runs queues exactly one more pass. Result (SA.state.result): SA.Group plus items (every priced or unpriced
-- item, for SA.Regroup), skipped = { count, soulbound, quest, openable }, t, ah. Returns false when it cannot run.
function SA.Scan()
  local st = SA.state
  if not A.DB.ready or not A.Modules.On("bags") then return false end -- the bag list belongs to Bags: off, nothing reads the bags
  if st.running then st.pending = true; return true end
  local api = containerApi()
  if not api then return false end
  st.running = true
  local slots = {}
  local bags = A.InventoryRecorder and A.InventoryRecorder.BagIDs() or { 0, 1, 2, 3, 4 }
  for _, bag in ipairs(bags) do
    local ok, n = pcall(api.numSlots, bag)
    if ok and type(n) == "number" then for s = 1, n do slots[#slots + 1] = { bag, s } end end
  end
  local db, now = A.DB.Get(), time()
  local ctx = SA.Context(db, now)
  local byId, order, skipped = {}, {}, { count = 0 }
  local i, j = 1, 1
  local function finish()
    local R = SA.Group(order)
    R.items, R.skipped, R.t, R.ah = order, skipped, now, ctx.ah
    st.result, st.running = R, false
    for _, fn in ipairs(SA.listeners) do pcall(fn, R) end
    if st.pending then st.pending = false; SA.Scan() end
  end
  local function step()
    if not A.Modules.On("bags") then st.running, st.pending = false, false; return end
    local n = 0
    while n < SA.BATCH and i <= #slots do
      local e = SA.ReadSlot(api, slots[i][1], slots[i][2])
      i, n = i + 1, n + 1
      if e then
        local why = SA.SkipReason(e)
        if why then
          skipped[why] = (skipped[why] or 0) + 1
          skipped.count = skipped.count + 1
        elseif byId[e.itemID] then
          byId[e.itemID].count = byId[e.itemID].count + e.count
          byId[e.itemID].slots = byId[e.itemID].slots + 1
        else
          local it = { itemID = e.itemID, link = e.link, count = e.count, bag = e.bag, slot = e.slot, noValue = e.noValue, slots = 1,
            classID = e.classID, subClassID = e.subClassID, kept = A.Kept.Is(db, e.itemID) }
          byId[e.itemID] = it
          order[#order + 1] = it
        end
      end
    end
    while n < SA.BATCH and i > #slots and j <= #order do
      local it = order[j]
      j, n = j + 1, n + 1
      local ok, v = pcall(SA.Evaluate, it, ctx)
      it.verdict = ok and v or nil
    end
    if i > #slots and j > #order then finish() else SA.after(0, step) end
  end
  SA.after(0, step)
  return true
end

-- Debounced rebuild: one pass SA.DEBOUNCE seconds after the last request of a burst.
function SA.Request()
  local st = SA.state
  if not A.Modules.On("bags") then return end
  st.dirty = true
  if st.timer then return end
  st.timer = true
  local function fire()
    if not A.Modules.On("bags") then st.timer, st.dirty = false, false; return end
    if st.dirty then
      st.dirty = false
      SA.after(SA.DEBOUNCE, fire)
      return
    end
    st.timer = false
    SA.Scan()
  end
  st.dirty = false
  SA.after(SA.DEBOUNCE, fire)
end

A.Events.Register("PLAYER_LOGIN", function() SA.RecordAbility() end)
A.Events.Register("SPELLS_CHANGED", function() SA.RecordAbility() end)
A.Events.Register("SKILL_LINES_CHANGED", function() SA.RecordAbility() end)
A.OnReady(SA.RecordAbility)

A.Modules.Subscribe(function(key)
  if key == nil or key == "bags" or key == "vendor" or key == "disenchant" then SA.Request() end
end)
