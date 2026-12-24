-- Disenchant helper (AGB-291): which bag item the "Disenchant next" button targets, and the list behind it. It lists
-- what the Bags page lists under Disenchant (Ledger/SellAdvisor.lua's last pass, so both agree), one entry per bag slot
-- read live, and picks the next one. Never casts, uses or equips anything: the button (UI/DEHelper.lua) is the
-- player's own press and this file only decides what it points at.
-- An item is skipped when it is: locked; kept (Ledger/Kept.lua, a profession tool, an item Polestar says a quest or
-- guide step needs, units a SkillUp route holds back) or ignored
-- (A.IgnoredItems, when this build has it); in an Equipment Manager set; soulbound (unless settings.deSoulUnusable and
-- the client says this character cannot use it); account-bound; an epic (unless settings.deEpics); worth more sold than
-- disenchanted (unless settings.deSkipSold is off); or beyond this character's Enchanting skill or Disenchant.
-- Equipped gear is never in the bags, so it is never picked. Order: most worth disenchanting first, then bag and slot.
-- Pick and Quality are pure (tested offline); Build reads the bags, the sets and the sell advisor's last pass.
--   settings.deEpics, deSoulUnusable (default off), deSkipSold (default on), deAfterMail (default off)
local A = AGB
local U = A.Util
local DH = {}
A.DEHelper = DH

DH.EPIC = 4
DH.SPELL = 13262 -- Disenchant
DH.sessionStart = time()

local function settings() return A.DB.ready and A.DB.Get().settings or {} end

function DH.Epics() return settings().deEpics == true end
function DH.SetEpics(on) settings().deEpics = on and true or nil end
function DH.SoulUnusable() return settings().deSoulUnusable == true end
function DH.SetSoulUnusable(on) settings().deSoulUnusable = on and true or nil end
function DH.SkipSold() return settings().deSkipSold ~= false end
function DH.SetSkipSold(on) if on then settings().deSkipSold = nil else settings().deSkipSold = false end end
function DH.AfterMail() return settings().deAfterMail == true end
function DH.SetAfterMail(on) settings().deAfterMail = on and true or nil end

function DH.Options()
  return { epics = DH.Epics(), soulUnusable = DH.SoulUnusable(), skipSold = DH.SkipSold() }
end

local COLOR_QUALITY = { ["9d9d9d"] = 0, ffffff = 1, ["1eff00"] = 2, ["0070dd"] = 3, a335ee = 4, ff8000 = 5 }

-- An item's quality (0-5): the client's, else the color code of its link, else nil.
function DH.Quality(link, itemID)
  local ok, _, _, q = pcall((C_Item and C_Item.GetItemInfo) or GetItemInfo, link or itemID)
  if ok and type(q) == "number" and U.Readable(q) then return q end
  if type(link) == "string" then
    local hex = link:match("|cff(%x%x%x%x%x%x)")
    return hex and COLOR_QUALITY[hex:lower()] or nil
  end
end

-- The client's name of a quality ("Rare"), else the English one.
local QUALITY_NAME = { [0] = "Poor", "Common", "Uncommon", "Rare", "Epic", "Legendary" }
function DH.QualityName(q)
  return q and (rawget(_G, "ITEM_QUALITY" .. q .. "_DESC") or QUALITY_NAME[q]) or "?"
end

-- The next item to disenchant among the bag slots given. slots: { { bag, slot, itemID, link, count, bound, soul,
-- account, locked } } (SA.ReadSlot). o:
--   items     the sell advisor's items of its last pass: { itemID, count, noAH, deSelf, kept, held, verdict }
--   opts      DH.Options()
--   plan(s)   -> { noAH, deSelf } or { skip } for a slot (SA.Plan): which of the pass's entries the slot belongs to
--   quality(s), usable(s) (true | false | nil), skillOK(s) (false: Enchanting skill too low), ignored(id), sets[id]
-- Returns { list = the eligible slots, best first (each { bag, slot, itemID, link, quality, bound, net, item }),
-- skipped = { kept, ignored, epic, bound, sets, sold, skill } counts of slots }.
function DH.Pick(slots, o)
  local opts = o.opts or {}
  local by = {} -- itemID -> the pass's entries of it
  for _, it in ipairs(o.items or {}) do
    if it.itemID then by[it.itemID] = by[it.itemID] or {}; table.insert(by[it.itemID], it) end
  end
  local skipped = { kept = 0, ignored = 0, epic = 0, bound = 0, sets = 0, sold = 0, skill = 0 }
  local used = {} -- units of an entry kind already given to a slot
  local list = {}
  local function skip(why) skipped[why] = skipped[why] + 1 end

  local function judge(s)
    local entries = by[s.itemID]
    if not entries or s.locked then return end
    local p = o.plan(s)
    if not p or p.skip then return end
    if p.polestar then return skip("kept") end -- Polestar needs it: the pass may be older than its answer
    local key = s.itemID .. (p.noAH and "b" or "") .. (p.deSelf and "s" or "")
    -- the entries of the pass this slot belongs to: a bound copy and a free one are priced apart
    local verdict, free, held = nil, 0, false
    for _, it in ipairs(entries) do
      if (it.noAH or false) == (p.noAH or false) and (it.deSelf or false) == (p.deSelf or false) then
        if it.kept or it.held then held = true
        elseif it.verdict then verdict = verdict or it.verdict; free = free + (it.count or 1) end
      end
    end
    local n = s.count or 1
    if not verdict or (used[key] or 0) + n > free then
      if held then skip("kept") end
      return
    end
    if o.ignored and o.ignored(s.itemID) then return skip("ignored") end
    if o.sets and o.sets[s.itemID] then return skip("sets") end
    local opt = verdict.options and verdict.options.de
    if not (opt and opt.eligible) then return end
    if opts.skipSold and verdict.best ~= "de" then return skip("sold") end
    local q = o.quality and o.quality(s) or nil
    if q == DH.EPIC and not opts.epics then return skip("epic") end
    if s.account or (s.bound and not (opts.soulUnusable and o.usable and o.usable(s) == false)) then return skip("bound") end
    if o.skillOK and not o.skillOK(s) then return skip("skill") end
    used[key] = (used[key] or 0) + n
    list[#list + 1] = { bag = s.bag, slot = s.slot, itemID = s.itemID, link = s.link, quality = q,
      bound = s.bound and true or false, net = U.Round(opt.net or 0), count = n }
  end

  for _, s in ipairs(slots) do judge(s) end
  table.sort(list, function(x, y)
    if x.net ~= y.net then return x.net > y.net end
    if x.bag ~= y.bag then return x.bag < y.bag end
    return x.slot < y.slot
  end)
  return { list = list, skipped = skipped }
end

-- ## Reading the game ---------------------------------------------------------------------

-- The item IDs of every Equipment Manager set: { [itemID] = true }; nil when a call fails (a set item would be
-- offered, so the caller offers nothing). No set API at all (a client without sets): none. A set slot holds 0 (empty)
-- or 1 (ignored) without an item.
function DH.SetItems()
  local out = {}
  local E = C_EquipmentSet
  if not (E and E.GetEquipmentSetIDs and E.GetItemIDs) then return out end
  local ok, ids = pcall(E.GetEquipmentSetIDs)
  if not (ok and type(ids) == "table") then return nil end
  for _, id in ipairs(ids) do
    local ok2, items = pcall(E.GetItemIDs, id)
    if not (ok2 and type(items) == "table") then return nil end
    for _, itemID in pairs(items) do
      if type(itemID) == "number" and itemID > 1 then out[itemID] = true end
    end
  end
  return out
end

-- true | false | nil: the client says this character can use the item (a class that cannot wear it says false).
local function usable(link)
  local f = (C_Item and C_Item.IsUsableItem) or IsUsableItem
  if not (f and link) then return nil end
  local ok, v = pcall(f, link)
  if ok and type(v) == "boolean" then return v end
end

local function slotItemID(api, bag, slot)
  if api.modern then
    local ok, v = pcall(api.info, bag, slot)
    return ok and type(v) == "table" and v.itemID or nil
  end
  return (select(10, pcall(api.info, bag, slot)))
end

local function isIgnored(db, itemID)
  local I = A.IgnoredItems
  if I and I.Is then return I.Is(db, itemID) end
  return db.ignoredItems ~= nil and db.ignoredItems[itemID] ~= nil
end

-- The state the window and the button read: { known (false: this character cannot disenchant), ready (a bag pass
-- exists), setsUnread (the Equipment Manager sets could not be read: nothing is offered), list, skipped,
-- count (items in the Bags page's Disenchant group), t }. Reads the bags again at every call
-- (the slots of items the last pass lists under a way that can disenchant), so a slot emptied since the pass is gone.
function DH.Build(db, now)
  local SA = A.SellAdvisor
  local R = SA.state.result
  local known = SA.KnowsDisenchant()
  if known == nil then known = (db.canDE or {})[U.Char()] == true end -- no spell API: what the last login recorded
  local out = { known = known, ready = R ~= nil, list = {}, skipped = {}, count = 0, t = now }
  if R then
    for _, g in ipairs(R.groups) do if g.action == "de" then out.count = g.count end end
  end
  if out.known == false or not R or not R.items then return out end
  local api = SA.ContainerApi()
  if not api then return out end
  local wanted = {}
  for _, it in ipairs(R.items) do
    if it.kept or it.held or (it.verdict and it.verdict.options and it.verdict.options.de) then wanted[it.itemID] = true end
  end
  local slots = {}
  local bags = A.InventoryRecorder and A.InventoryRecorder.BagIDs() or { 0, 1, 2, 3, 4 }
  for _, bag in ipairs(bags) do
    local ok, n = pcall(api.numSlots, bag)
    for s = 1, ok and type(n) == "number" and n or 0 do
      local id = slotItemID(api, bag, s)
      if type(id) == "number" and wanted[id] then
        local e = SA.ReadSlot(api, bag, s)
        if e then slots[#slots + 1] = e end
      end
    end
  end
  local sets = DH.SetItems()
  if not sets then out.setsUnread = true; return out end
  local ctx = SA.Context(db, now)
  local P = DH.Pick(slots, { items = R.items, opts = DH.Options(), sets = sets,
    plan = function(s) return SA.Plan(s, ctx) end,
    quality = function(s) return DH.Quality(s.link, s.itemID) end,
    usable = function(s) return usable(s.link) end,
    skillOK = function(s) return not SA.SkillTooLow(ctx, s) end,
    ignored = function(id) return isIgnored(db, id) end })
  out.list, out.skipped = P.list, P.skipped
  return out
end

-- Disenchants since this Lua session began that Recorder/Destroy.lua recorded (it records the loot of each cast).
function DH.SessionCount(db)
  local n = 0
  for _, d in ipairs(db.destroys or {}) do
    if d.method == "de" and (d.t or 0) >= DH.sessionStart then n = n + 1 end
  end
  return n
end

-- What one item's materials sell for after the AH cut at each AH: faction, blackwater (copper; nil without a price).
function DH.Worth(db, item, now)
  local IS = A.ItemStats
  local ok, _, _, q, il, _, _, _, _, equipLoc, _, _, cls, sub = pcall((C_Item and C_Item.GetItemInfo) or GetItemInfo, item.link or item.itemID)
  local info = ok and type(q) == "number" and { quality = q, ilvl = il, classID = cls, subclassID = sub, equipLoc = equipLoc } or nil
  local out = {}
  for _, ah in ipairs({ "faction", "blackwater" }) do
    local v = IS.DestroyFor(db, item, info, ah, now)
    out[ah] = v and v.net or nil
  end
  return out
end
