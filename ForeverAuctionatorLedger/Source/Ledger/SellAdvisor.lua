-- Bag sell advisor (AHL-63): gathers the inputs of the sell verdict (Ledger/Verdict.lua: AH, vendor or
-- disenchant, net per unit) for the item tooltip and for the bag list of the Auction House panel. Never
-- posts, sells or destroys anything.
-- One AH per pass (ctx.ah: the one you are at, faction when none is open); every input is read at it.
--   market   Market.ValueOf at that AH (home: Auctionator and our candles; Blackwater: our Blackwater candles); the AH way is
--            priced at today's price, min(value, max(Auctionator's current price, min(value - MAD, the newest day's high))), with verdictPriceNow
--   cut      U.Cut of that AH (learned from your sale invoices, else the known rate)
--   vendor   History.VendorPrice (the client's sell price; unknown until it loads); none when the bag slot has hasNoValue
--   deposit  for a 24 h post (SellChance.HORIZON_DURATION, the post the chance is for) of the item's count: the client's own
--            (Util.GameDeposit) while that AH is open, else learned from your newest posting of the item
--            (Verdict.LearnedDeposits) scaled to the AH and 24 h, else the formula at that AH's rate
--   chance   SellChance.Chance at that AH within 24 h (the item tooltip's sell chance line); its prior estimate
--            when you never posted the item (the verdict then carries noData: nothing prints that chance)
--   de       ItemStats.Destroy (DEDeals.Yield: measured disenchants, else the table; Auctionator's value only when neither is priced); a candidate only when
--            a character is known to disenchant (db.canDE[char])
-- The sell verdict's policies are the "Sell verdict" settings (Verdict.Settings, read once per pass in SA.Context).
-- Openable items (lockboxes, junkboxes, clams) are skipped. Bound and quest items are judged first (SA.Plan): a
-- bound item never goes to the AH, and a soulbound one is disenchanted only when this character can (it cannot
-- be mailed to an enchanter); a quest item a quest still uses (SA.QuestUse: it starts one, or a quest in the log
-- asks for it or hands it out) is kept, one no quest uses is priced like the rest without the AH when quest-bound,
-- and destroyed when the client says no vendor buys it. Any doubt (log not loaded, a quest no objective explains,
-- price not cached) gives no verdict. A profession tool this character uses (SA.ToolInUse: a Skinning Knife for a
-- skinner, a fishing pole for an angler; any tool while its professions are unknown) is kept, and so is an item
-- Polestar says a quest in the log or a guide step ahead still needs (Integration/Polestar.lua: its false is only
-- "not known", so the quest check above stays). Kept items
-- (Ledger/Kept.lua), those items and the units a SkillUp route holds back (SA.HoldBack) are priced like the rest but listed in
-- a Keep group after the sell ways, outside the totals. The bag list is built in batches across frames and rebuilt
-- debounced. TooltipFlags, SkipReason, Plan, QuestUse, ToolSkills, ToolInUse, CanDisenchant and Group are pure (tested
-- offline).
local A = FAL
local U = A.Util
local SA = {}
A.SellAdvisor = SA

SA.DISENCHANT_SPELL = 13262
SA.QUEST_CLASS = 12 -- Enum.ItemClass.Questitem
SA.BATCH = 4        -- bag slots read or items priced per frame (pricing reads the item's records)
SA.DEBOUNCE = 1.0   -- seconds of bag quiet before the list is rebuilt

SA.ACTIONS = { "ah", "vendor", "de" } -- list order
SA.KEEP = "keep" -- the group of kept items, after the ways (not a way: nothing is sold)
SA.LABEL = { ah = A.L["AH"], vendor = A.L["Vendor"], de = A.L["Disenchant"] }
SA.SHORT = { ah = A.L["AH"], vendor = A.L["vendor"], de = A.L["DE"] }
SA.GROUP_LABEL = { ah = A.L["Post on the AH"], vendor = A.L["Sell to a vendor"], de = A.L["Disenchant"], keep = A.L["Keep"] }
SA.GROUP_NAME = { ah = "Post on the AH", vendor = "Sell to a vendor", de = "Disenchant", keep = "Keep" } -- English, for CSV
SA.COLOR = { ah = "|cffffd100", vendor = "|cffd0d0d0", de = "|cffa335ee", keep = "|cff80c0ff" }

-- ## Item filters -----------------------------------------------------------------------

local function readable(v) return not issecretvalue or not issecretvalue(v) end

-- Flags from an item tooltip's text lines (TooltipData { lines = { { leftText } } } or an array of
-- strings): { bound, soul (Soulbound), account (account-bound), quest, starts (begins a quest), openable }.
-- Secret strings are skipped.
function SA.TooltipFlags(data)
  local f = {}
  local lines = type(data) == "table" and (data.lines or data) or nil
  if type(lines) ~= "table" then return f end
  local soul = ITEM_SOULBOUND or "Soulbound"
  local account = { [ITEM_ACCOUNTBOUND or "Account Bound"] = true, [ITEM_BNETACCOUNTBOUND or "Battle.net Account Bound"] = true }
  local quest, starts = ITEM_BIND_QUEST or "Quest Item", ITEM_STARTS_QUEST or "This Item Begins a Quest"
  local open, locked = ITEM_OPENABLE or "<Right Click to Open>", LOCKED or "Locked"
  for _, l in ipairs(lines) do
    local t = type(l) == "table" and l.leftText or l
    if readable(t) and type(t) == "string" then
      if t == soul then f.bound, f.soul = true, true
      elseif account[t] then f.bound, f.account = true, true
      elseif t == quest then f.quest = true
      elseif t == starts then f.starts = true
      elseif t == open or t == locked then f.openable = true end
    end
  end
  return f
end

-- Why an item never goes on a mail route ("soulbound" | "quest" | "openable") or nil.
-- it = { bound, quest, openable, classID }.
function SA.SkipReason(it)
  if it.bound then return "soulbound" end
  if it.quest or it.classID == SA.QUEST_CLASS then return "quest" end
  if it.openable then return "openable" end
  return nil
end

-- ## Bound and quest items -------------------------------------------------------------------

SA.QUEST_KEEP = { best = "keep", kept = true, quest = true } -- a quest still uses it
SA.TOOL_KEEP = { best = "keep", kept = true, tool = true }   -- a profession tool this character uses
SA.POLESTAR_KEEP = { best = "keep", kept = true, polestar = true } -- Polestar says a quest or guide step still needs it
SA.DESTROY = { best = "destroy", destroy = true }             -- a quest item no quest uses, worth nothing

-- Drops pcall's status. Results pass straight through: a table of them would lose trailing values after a leading nil.
local function pass(ok, ...)
  if ok then return ... end
end

local function safe(fn, ...)
  if type(fn) ~= "function" then return end
  return pass(pcall(fn, ...))
end

-- Name an item objective asks for: "Gnoll Paw: 3/8" or "3/8 Gnoll Paw" (a trailing "(Complete)" dropped), or nil.
function SA.ObjectiveName(t)
  t = t:gsub("%s*%b()%s*$", "")
  local n = t:match("^(.-)%s*:%s*%d+%s*/%s*%d+$") or t:match("^%d+%s*/%s*%d+%s+(.-)$")
  if n and n ~= "" then return n end
end

-- The quest log reads empty until the client loads it: no answer before the first QUEST_LOG_UPDATE.
SA.questLogLoaded = false

-- The current character's quest log as what its quests need: { names = { [lower-case item name] = true } (item
-- objectives), items = { [itemID] = true } (the items quests hand out to use), partial = true unless every quest
-- is explained by item objectives that parse: a quest without objectives or with any other kind (deliver,
-- speak-with, kill and event quests can carry items no objective names; objectives load late), an item objective
-- whose text does not parse, a collapsed header hiding its quests, or an empty log (it may not have loaded) }.
-- nil before the log loads or when the client cannot list it.
function SA.QuestLog()
  if not SA.questLogLoaded then return nil end
  local L = { names = {}, items = {}, partial = false }
  local function objective(t, kind)
    local n = kind == "item" and readable(t) and type(t) == "string" and SA.ObjectiveName(t)
    if n then L.names[n:lower()] = true else L.partial = true end
  end
  local function special(i)
    local link = safe(GetQuestLogSpecialItemInfo, i)
    local id = readable(link) and type(link) == "string" and U.ItemIDFromLink(link)
    if id then L.items[id] = true end
  end
  local CQ = C_QuestLog
  local n = CQ and CQ.GetInfo and CQ.GetQuestObjectives and safe(CQ.GetNumQuestLogEntries)
  local quests = 0
  if type(n) == "number" then
    for i = 1, n do
      local info = safe(CQ.GetInfo, i)
      if type(info) ~= "table" then L.partial = true
      elseif info.isHeader then
        if info.isCollapsed then L.partial = true end
      elseif not info.questID then L.partial = true
      else
        quests = quests + 1
        local list = safe(CQ.GetQuestObjectives, info.questID)
        if type(list) ~= "table" or #list == 0 then L.partial = true end
        for _, o in ipairs(type(list) == "table" and list or {}) do
          if type(o) == "table" then objective(o.text, o.type) else L.partial = true end
        end
        special(i)
      end
    end
    if quests == 0 then L.partial = true end
    return L
  end
  n = GetQuestLogTitle and GetNumQuestLeaderBoards and GetQuestLogLeaderBoard and safe(GetNumQuestLogEntries)
  if type(n) ~= "number" then return nil end
  for i = 1, n do
    local title, _, _, isHeader, isCollapsed = safe(GetQuestLogTitle, i)
    if title == nil then L.partial = true
    elseif isHeader then
      if isCollapsed then L.partial = true end
    else
      quests = quests + 1
      local boards = safe(GetNumQuestLeaderBoards, i)
      if type(boards) ~= "number" or boards == 0 then L.partial = true end
      for j = 1, type(boards) == "number" and boards or 0 do objective(safe(GetQuestLogLeaderBoard, j, i)) end
      special(i)
    end
  end
  if quests == 0 then L.partial = true end
  return L
end

-- SA.QuestLog of the log as it is now, read once until a quest log event (false: unreadable).
local logNow
function SA.QuestLogNow()
  if logNow == nil then logNow = SA.QuestLog() or false end
  return logNow or nil
end
function SA.QuestLogChanged() logNow = nil end

local function itemName(it)
  if type(it.name) == "string" and it.name ~= "" then return it.name end
  local n = it.link and U.NameFromLink(it.link)
  if n then return n end
  n = it.itemID and C_Item and safe(C_Item.GetItemNameByID, it.itemID)
  if readable(n) and type(n) == "string" and n ~= "" then return n end
end

-- Does a quest still use the item? it = { itemID, name, link, starts }, log = SA.QuestLog result.
-- true: it starts a quest, a quest in the log hands it out, or an item objective names it (the whole name, any
-- case); false: none does and the log names everything its quests need; nil: the log is partial or unreadable,
-- or the item's name is unknown.
function SA.QuestUse(it, log)
  if it.starts then return true end
  if not log then return nil end
  if it.itemID and log.items[it.itemID] then return true end
  local name = itemName(it)
  if not name then return nil end
  if log.names[name:lower()] then return true end
  if log.partial then return nil end
  return false
end

-- The quest log of a pass (ctx.log when set: false = unreadable; else SA.QuestLogNow).
function SA.QuestLogOf(ctx)
  if ctx.log ~= nil then return ctx.log or nil end
  return SA.QuestLogNow()
end

-- How an item is priced. it = { bound, soul, account, quest, starts, openable, classID, subClassID, itemID, name, link },
-- ctx = SA.Context. Returns { skip = reason, inUse } (not priced: openable, or a quest item a quest uses or whose
-- use is unknown; inUse = a quest uses it) or { noAH (bound or quest-bound: no AH way), deSelf (disenchanted only
-- by this character: bound, not account-bound), quest (a quest item no quest uses), why (the skip reason when
-- no way pays), tool (a profession tool this character uses: kept, SA.ToolInUse), polestar (Polestar says a quest in
-- the log or a guide step ahead still needs it: kept, A.Polestar.Needed; its false is "not known", so the quest
-- check above stays) }.
function SA.Plan(it, ctx)
  if it.openable then return { skip = "openable" } end
  local p = {}
  if it.quest or it.starts or it.classID == SA.QUEST_CLASS then
    local use = SA.QuestUse(it, SA.QuestLogOf(ctx))
    if use ~= false then return { skip = "quest", inUse = use } end
    p.quest, p.why = true, "quest"
  end
  if it.bound or it.quest then p.noAH = true end
  if it.bound then p.deSelf, p.why = not it.account, p.why or "soulbound" end
  if SA.ToolInUse(it, ctx) then p.tool = true end
  if A.Polestar.Needed(it.itemID) then p.polestar = true end
  return p
end

-- ## Profession tools ----------------------------------------------------------------------

-- Profession skill lines are SkillLine.db2 IDs (GetProfessionInfo's 7th value). The WoW: Forever client also has a
-- tier line under each profession (ParentSkillLineID, build 1.60.1.71309): folded into it here.
local ALCHEMY, BLACKSMITHING, COOKING, ENCHANTING, ENGINEERING, FISHING, MINING, SKINNING = 171, 164, 185, 333, 202, 356, 186, 393
SA.SKILL_PARENT = { [2937] = 171, [2938] = 164, [2939] = 185, [2940] = 333, [2941] = 202, [2942] = 129, [2943] = 356,
  [2944] = 182, [2945] = 165, [2946] = 186, [2947] = 393, [2948] = 197 }

-- The items the Forever client gives a tool category (ItemSparse.db2 TotemCategoryID, build 1.60.1.71309), by item ID:
-- the professions that use each. The client has no API for an item's tool category and a tool's tooltip names none,
-- and the class says nothing (the Skinning Knife is a one-hand Miscellaneous weapon, the rods are Trade Goods), so
-- the list is the data. Shaman totems are class tools, not profession ones. Fishing poles go by their weapon subclass.
SA.TOOLS = {
  [2901] = { MINING }, [6206] = { MINING },                                  -- Mining Pick, Rock Chipper
  [5956] = { BLACKSMITHING }, [285280] = { BLACKSMITHING }, [285281] = { BLACKSMITHING }, -- Blacksmith Hammers
  [7005] = { SKINNING }, [269716] = { SKINNING },                            -- Skinning Knife, Keen Skinning Knife
  [6219] = { ENGINEERING }, [10498] = { ENGINEERING },                       -- Arclight Spanner, Gyromatic Micro-Adjustor
  [6218] = { ENCHANTING }, [6339] = { ENCHANTING }, [11130] = { ENCHANTING }, [11145] = { ENCHANTING },
  [16207] = { ENCHANTING },                                                  -- Runed Copper to Arcanite Rods
  [9149] = { ALCHEMY }, [13503] = { ALCHEMY },                               -- Philosopher's Stone, Alchemist's Stone
  [260811] = { BLACKSMITHING, MINING, SKINNING, ENGINEERING, COOKING },      -- Gnomish Army Knife
}
local WEAPON, FISHING_POLE, POLE_USERS = 2, 20, { FISHING }

-- The professions that use an item as their tool ({ skill line, ... }), nil when it is none.
function SA.ToolSkills(itemID, classID, subClassID)
  local t = itemID and SA.TOOLS[itemID]
  if t then return t end
  if classID == WEAPON and subClassID == FISHING_POLE then return POLE_USERS end
  return nil
end

-- The current character's professions as { [skill line] = true } (empty: none learned), every line the client names
-- (tier lines folded, SA.SKILL_PARENT); nil when the client cannot tell: no API, a call fails, or a profession it
-- lists has no readable skill line.
function SA.Professions()
  if type(GetProfessions) ~= "function" or type(GetProfessionInfo) ~= "function" then return nil end
  local idx = { pcall(GetProfessions) } -- true, prof1, prof2, archaeology, fishing, cooking: nil where not learned
  if not idx[1] then return nil end
  local have = {}
  for k = 2, 6 do
    if idx[k] ~= nil then
      local line = select(8, pcall(GetProfessionInfo, idx[k])) -- the 7th value after pcall's status; nil when it fails
      if not readable(line) or type(line) ~= "number" then return nil end
      have[SA.SKILL_PARENT[line] or line] = true
    end
  end
  return have
end

-- The professions of a pass: ctx.profs when set (false: unknown), else SA.Professions, read once.
function SA.ProfessionsOf(ctx)
  if ctx.profs == nil then ctx.profs = SA.Professions() or false end
  return ctx.profs or nil
end

-- Is the item a profession tool this character uses? it = { itemID, classID, subClassID }. A tool also counts while
-- the character's professions are unknown: selling a tool still in use costs more than keeping one that is not.
function SA.ToolInUse(it, ctx)
  local skills = SA.ToolSkills(it.itemID, it.classID, it.subClassID)
  if not skills then return false end
  local have = SA.ProfessionsOf(ctx)
  if not have then return true end
  for _, s in ipairs(skills) do
    if have[s] then return true end
  end
  return false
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

-- Store the current character's ability in db.canDE[char], and its Enchanting skill (DEDeals.RecordSkill).
function SA.RecordAbility()
  if not A.DB.ready then return end
  local db = A.DB.Get()
  local v = SA.KnowsDisenchant()
  if v ~= nil then
    db.canDE = db.canDE or {}
    db.canDE[U.Char()] = v
  end
  A.DEDeals.RecordSkill(db, U.Char())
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

-- Shared inputs of one pass: { db, now, ah, cut, canDE, selfDE (this character can disenchant), deposits, verdict
-- (Verdict.Settings of db.settings), waitMark }. ah defaults to the open AH. The quest log is read on first use (SA.QuestLogOf).
function SA.Context(db, now, ah)
  if ah == nil then ah = U.AH() end
  local V = A.Verdict
  local deposits = A.ItemStats.Cached("sa|dep", now, function() return V.LearnedDeposits(db.postings) end)
  local selfDE = SA.KnowsDisenchant()
  if selfDE == nil then selfDE = (db.canDE or {})[U.Char()] == true end
  return { db = db, now = now, ah = ah, cut = U.Cut(ah), canDE = SA.CanDisenchant(db), selfDE = selfDE, deposits = deposits,
    waitMark = (db.settings or {}).bagsWaitMark == true, verdict = V.Settings(db.settings) }
end

-- GetItemInfo of an item (link or id), every value; nothing when the call fails.
local function itemInfo(item)
  return safe((C_Item and C_Item.GetItemInfo) or GetItemInfo, item.link or item.itemID)
end

-- This character's Enchanting skill is known and below what the item's level and quality need (DEDeals.SkillNeeded).
local function skillTooLow(ctx, item)
  local DD = A.DEDeals
  local skill = DD and DD.Skill(ctx.db, U.Char())
  if type(skill) ~= "number" then return false end
  local _, _, quality, ilvl = itemInfo(item)
  local need = DD.SkillNeeded(ilvl, quality)
  return need ~= nil and skill < need
end

SA.SkillTooLow = skillTooLow -- the Disenchant helper skips what this character cannot disenchant

-- Junk when nothing shows it selling (FAL-591): a grey item, or white gear (weapon or armor). item = { itemID, link, classID }.
-- nil while the client has not loaded the item (no quality yet).
local GREY, WHITE, WEAPON, ARMOR = 0, 1, 2, 4
function SA.IsJunk(item)
  local _, _, quality = itemInfo(item)
  if quality == nil then return nil end
  if quality == GREY then return true end
  if quality ~= WHITE then return false end
  local classID = item.classID or classOf(item.itemID)
  return classID == WEAPON or classID == ARMOR
end

-- Items priced before the client had loaded them (GetItemInfo came back empty and asked the server; no sell price
-- yet, so no vendor way; or no quality yet, so no junk check). The item's GET_ITEM_INFO_RECEIVED (SA.ItemLoaded) prices them again.
SA.waiting = {}

-- Verdict.Compute result (plus `wait` = Verdict.WaitMark's, with settings.bagsWaitMark on) for one item = { itemID, link, name, noAH, deSelf, classID, count } (SA.Plan's limits: no AH way, only
-- this character disenchants: it knows Disenchant and, when its Enchanting skill is known, has the skill the
-- item's level needs) (plus canDE and duration, and `bound` = true under noAH), or nil. A random-suffix version is priced
-- by its own key alone (History.DBKeyForItem): without a price of its own it has no AH way. The policies are ctx.verdict's:
-- the AH (and DE) beat the vendor only by its margin, the AH is priced at today's price, and never for junk (SA.IsJunk) you
-- never sold: scans count an expired listing as cleared, so a grey robe relisted every day reads as selling (FAL-592). The
-- count (the bag list's copies; the tooltip has none: one unit) sets the deposit and, with the stack setting, how many
-- units the AH is expected to sell.
function SA.Evaluate(item, ctx)
  local H, V = A.History, A.Verdict
  local vs = ctx.verdict
  local id = item.itemID
  -- hasNoValue in the bag slot: no vendor will buy it, whatever price a source reports
  local vendor = not item.noValue and H and H.VendorPrice(id, item.link) or nil
  if vendor == nil and not item.noValue and id and itemInfo(item) == nil then SA.waiting[id] = true end
  local key = (H and H.DBKeyForItem(item.link or id)) or (id and tostring(id))
  local value = not item.noAH and key and A.Market.ValueOf(key, ctx.now, ctx.db, ctx.ah) or nil
  -- today's price (Auctionator's current one), the newest scanned day's high and the market value's spread: the median
  -- absolute deviation, V x volatility
  local current = vs.priceNow and value and value.value and A.Market.CurrentAt(key, ctx.ah) or nil
  local dayHigh = current and A.Market.LastHighAt(key, ctx.ah, ctx.db) or nil
  local mad = value and value.value and value.volatility and value.value * value.volatility / 100 or nil
  local learned = id and ctx.deposits[id]
  -- the deposit of the post the chance is for: SellChance's 24 h horizon
  local duration = A.SellChance.HORIZON_DURATION
  -- item.count (the bag list's copies of the item) priced as one auction; the tooltip has none: one unit
  local deposit, dsrc = V.Deposit(learned, vendor, duration, ctx.ah, item.count)
  local game = ctx.ah == U.AH() and U.GameDeposit(id, duration, item.count)
  if game then deposit, dsrc = game, "game" end
  local vk = type(key) == "string" and key:sub(1, 3) == "gr:" and key or nil -- a version's own trades (FAL-540)
  local c = A.SellChance.Chance(id, { db = ctx.db, now = ctx.now, name = item.name, ah = ctx.ah, vk = vk })
  local M = A.Modules
  -- the Vendor and Disenchant ways are those modules' work: with one off, the item is not priced that way
  local d = M.On("disenchant") and A.ItemStats.Destroy({ itemID = id, link = item.link, name = item.name }, ctx.now) or nil
  local canDE = ctx.canDE
  if item.deSelf then canDE = ctx.selfDE and not skillTooLow(ctx, item) end
  local junk
  if vs.junk and (c.sold or 0) == 0 then
    junk = SA.IsJunk(item)
    if junk == nil and id then SA.waiting[id] = true end -- junk or not once the client has its quality
  end
  -- the units on the AH ahead of a stack, for the stack model of how many sell
  local listed
  if vs.stackChance and (item.count or 1) > 1 and value and value.value then
    local q = A.DealMath.Quality(key, ctx.now, ctx.ah)
    listed = q and q.listed
  end
  local r = V.Compute({ market = value and value.value, current = current, mad = mad, dayHigh = dayHigh, priceNow = vs.priceNow,
    vendor = M.On("vendor") and vendor or nil, de = d and d.de, canDE = canDE,
    deposit = deposit, depositSource = dsrc, duration = duration, ah = ctx.ah, chance = c.chance,
    confidence = c.confidence, proven = A.SellChance.Proven(c) or nil, hours = c.horizon, noData = c.noData, cut = ctx.cut,
    margin = vs.margin, deMargin = vs.deMargin,
    relist = vs.relist, stack = item.count, stackChance = vs.stackChance, listed = listed, junk = junk or nil })
  if r then
    r.canDE, r.duration = canDE, duration
    if item.noAH then r.bound = true end
    -- the optional "(wait)" mark (settings.bagsWaitMark): vendor today, the usual AH price would pay more (FAL-567)
    if ctx.waitMark and r.best == "vendor" and not item.noAH and key then
      r.wait = V.WaitMark(r, A.Market.UsualPrice(key, ctx.now, ctx.db, ctx.ah), ctx.cut)
    end
  end
  return r
end

-- Tooltip verdict for an item (cached a few seconds), or nil when skipped or worthless: SA.QUEST_KEEP for a quest
-- item a quest uses, SA.TOOL_KEEP for a profession tool this character uses, SA.POLESTAR_KEEP for an item Polestar
-- says is needed, SA.DESTROY for one no quest uses that
-- nothing pays for (the client says no vendor buys it: sell price 0, with the Vendor module on). A bound or quest
-- item gets one only in this character's bags or bank.
-- item = { itemID, link, name, flags = SA.TooltipFlags result, held = "bags" | "equipped" | nil (not this
-- character's copy: a link) }.
function SA.ForItem(item, now)
  if not item.itemID then return nil end
  local f = item.flags or {}
  local classID, subClassID = classOf(item.itemID)
  local it = { itemID = item.itemID, link = item.link, name = item.name, bound = f.bound, soul = f.soul,
    account = f.account, quest = f.quest, starts = f.starts, openable = f.openable, classID = classID, subClassID = subClassID }
  if (it.bound or it.quest or it.starts or it.classID == SA.QUEST_CLASS) and item.held ~= "bags" then return nil end
  local db = A.DB.Get()
  local ah = U.AH()
  local flags = (it.bound and (it.account and "a" or "b") or "") .. (it.quest and "q" or "") .. (it.starts and "s" or "")
  -- the price key, not the id: two random-suffix versions of one item are priced apart (History.DBKeyForItem)
  local pk = A.History and A.History.DBKeyForItem(item.link or item.itemID) or A.ItemStats.ItemKey(item)
  local key = "sa|" .. pk .. "|" .. tostring(ah) .. "|" .. flags
  return A.ItemStats.Cached(key, now, function()
    local ctx = SA.Context(db, now, ah)
    local p = SA.Plan(it, ctx)
    if p.inUse then return SA.QUEST_KEEP end
    if p.skip then return false end
    if p.tool then return SA.TOOL_KEEP end
    if p.polestar then return SA.POLESTAR_KEEP end
    it.noAH, it.deSelf = p.noAH, p.deSelf
    local r = SA.Evaluate(it, ctx)
    if not r and p.quest and A.Modules.On("vendor") and select(11, itemInfo(it)) == 0 then return SA.DESTROY end
    return r or false
  end) or nil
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
  return tostring(classID), clientName(false, classID) or CLASS_NAME[classID] or A.L["Other"]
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
-- total, count, types } } in SA.ACTIONS order, then the Keep group (action SA.KEEP: the kept items, priced or not, a
-- profession tool this character uses among them (kept and tool); its total is what they are worth at their best
-- way, left out of R.total). Empty groups are left out, items by total desc, types = typesOf the items. R = { groups,
-- total, unpriced (not kept, no verdict) }. item.total = net x count rounded to whole copper (0 for a kept item without a verdict).
function SA.Group(items)
  local by = {}
  for _, a in ipairs(SA.ACTIONS) do by[a] = { action = a, label = SA.GROUP_LABEL[a], items = {}, total = 0, count = 0 } end
  local keep = { action = SA.KEEP, label = SA.GROUP_LABEL.keep, items = {}, total = 0, count = 0 }
  local R = { groups = {}, total = 0, unpriced = 0 }
  for _, it in ipairs(items) do
    local v = it.verdict
    if it.kept or it.held then
      it.total = v and U.Round(v.net * (it.count or 1)) or 0
      keep.items[#keep.items + 1] = it
      keep.total, keep.count = keep.total + it.total, keep.count + (it.count or 1)
    elseif v then
      local g = by[v.best]
      it.total = U.Round(v.net * (it.count or 1))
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

-- Units of a bag item (a SA.ReadSlot result) in all the bags, at least the slot's: what the Bags page prices it for, so
-- the bag badges and the Mail helper give a slot the way the Bags page gives the whole item (FAL-603).
function SA.BagUnits(e)
  local count = (C_Item and C_Item.GetItemCount) or GetItemCount
  local n
  if type(count) == "function" then
    local ok, v = pcall(count, e.itemID)
    if ok and type(v) == "number" then n = v end
  end
  return math.max(n or 0, e.count or 1)
end

-- Units of an item to hold back from the sell ways: the reagents a tracked SkillUp Forever route still needs
-- (SkillUp.RouteHold: up to what the route needs, FAL-504). Returns the count of the n bag units (0 when none), and
-- the reason text when some are held.
function SA.HeldUnits(db, itemID, n, now)
  local need, prof, target = A.SkillUp.RouteHold(itemID)
  if need and need > 0 then return math.min(n, need), A.L["SkillUp route: %s to %s"]:format(prof, target) end
  return 0
end

-- A SkillUp route holds units back (SA.HeldUnits): an item with no more bag units than the route needs goes whole to
-- the Keep group (held = true), one with more is split into the surplus (sold as
-- before) and a held copy. Returns the new item list; the input entries are changed in place. With ctx (SA.Context), an
-- item for sale whose count is no longer the one its verdict was priced for (it.evalCount: a split, or a split undone by
-- SA.Regroup) is priced again, so the deposit and the stack model see only the units it sells (FAL-603).
function SA.HoldBack(db, items, now, ctx)
  local left, why, out = {}, {}, {}
  for _, it in ipairs(items) do
    if not it.kept then
      local id = it.itemID
      if left[id] == nil then
        local n = 0
        for _, o in ipairs(items) do if o.itemID == id and not o.kept then n = n + (o.count or 1) end end
        left[id], why[id] = SA.HeldUnits(db, id, n, now)
      end
      local c, take = it.count or 1, math.min(left[id], it.count or 1)
      if take > 0 then
        left[id] = left[id] - take
        if take < c then
          local h = {}
          for k, v in pairs(it) do h[k] = v end
          h.count, h.held, h.holdWhy = take, true, why[id]
          it.count = c - take
          out[#out + 1] = it
          out[#out + 1] = h
        else
          it.held, it.holdWhy = true, why[id]
          out[#out + 1] = it
        end
      else
        out[#out + 1] = it
      end
    else
      out[#out + 1] = it
    end
  end
  if ctx then
    for _, it in ipairs(out) do
      if it.verdict and not (it.held or it.kept) and it.evalCount and it.evalCount ~= it.count then
        local ok, v = pcall(SA.Evaluate, it, ctx)
        if ok and v then it.verdict = v end
        it.evalCount = it.count
      end
    end
  end
  return out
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
  -- held copies fold back into their entry first (a whole-held entry just loses the mark), then the
  -- hold-back runs again with the new marks
  local items = {}
  for _, it in ipairs(R.items) do
    local base
    if it.held then
      for _, b in ipairs(items) do
        if b.itemID == it.itemID and b.priceKey == it.priceKey and b.noAH == it.noAH and b.deSelf == it.deSelf then
          base = b; break
        end
      end
      if base then base.count = base.count + it.count else it.held, it.holdWhy = nil, nil end
    end
    if not base then items[#items + 1] = it end
  end
  items = A.IgnoredItems.Filter(db, items) -- an ignored item (Ledger/IgnoredItems.lua) is in no list
  for _, it in ipairs(items) do it.kept = A.Kept.Is(db, it.itemID) or it.tool == true or it.polestar == true end
  items = SA.HoldBack(db, items, R.t, SA.Context(db, R.t, R.ah))
  local N = SA.Group(items)
  N.items, N.skipped, N.t, N.ah = items, R.skipped, R.t, R.ah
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

-- One bag slot: { itemID, link, count, bound, soul, account, quest, starts, openable, noValue, locked, classID,
-- subClassID, bag, slot } or nil. starts: the item begins a quest (the slot's quest info names one).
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
    local ok, q, questID = pcall(api.quest, bag, slot)
    if ok then
      if type(q) == "table" then questID = q.questID; e.quest = q.isQuestItem == true or questID ~= nil
      elseif q then e.quest = true end
      if questID ~= nil then e.starts = true end
    end
  end
  if C_TooltipInfo and C_TooltipInfo.GetBagItem then
    local ok, data = pcall(C_TooltipInfo.GetBagItem, bag, slot)
    if ok then
      local f = SA.TooltipFlags(data)
      e.bound = e.bound or f.bound
      e.soul, e.account = f.soul, f.account
      e.quest = e.quest or f.quest
      e.starts = e.starts or f.starts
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
-- item, for SA.Regroup), skipped = { count, soulbound, quest, openable } (slots: openable ones, quest items a quest
-- uses, and bound or quest items no way pays for), t, ah. Returns false when it cannot run.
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
  local byKey, order, skipped = {}, {}, { count = 0 }
  local i, j = 1, 1
  local function skip(why, n)
    skipped[why] = (skipped[why] or 0) + n
    skipped.count = skipped.count + n
  end
  local function finish()
    local items = {}
    for _, it in ipairs(order) do
      -- A mark may have changed since this slot was read in an earlier slice.
      if not A.IgnoredItems.Is(db, it.itemID) then
        if it.why and not it.verdict and not it.kept then skip(it.why, it.slots) else items[#items + 1] = it end
      end
    end
    items = SA.HoldBack(db, items, now, ctx)
    local R = SA.Group(items)
    R.items, R.skipped, R.t, R.ah = items, skipped, now, ctx.ah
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
      if e and not A.IgnoredItems.Is(db, e.itemID) then -- an ignored item is in no list, and not counted as skipped
        local p = SA.Plan(e, ctx)
        -- a bound copy and a free one of the same item are priced apart, and so are two random-suffix versions of it
        -- (History.DBKeyForItem: each version its own price key, an item of its own)
        local priceKey = not p.skip and (A.History and A.History.DBKeyForItem(e.link or e.itemID) or tostring(e.itemID))
        local key = priceKey and priceKey .. (p.noAH and "b" or "") .. (p.deSelf and "s" or "")
        if p.skip then
          skip(p.skip, 1)
        elseif byKey[key] then
          byKey[key].count = byKey[key].count + e.count
          byKey[key].slots = byKey[key].slots + 1
          -- copies of other links joined the item id's row (a link without a version key of its own): the row is the plain item
          if byKey[key].link ~= e.link and priceKey == tostring(e.itemID) then byKey[key].mixed = true end
        else
          local it = { itemID = e.itemID, link = e.link, count = e.count, bag = e.bag, slot = e.slot, noValue = e.noValue, slots = 1,
            classID = e.classID, subClassID = e.subClassID, kept = A.Kept.Is(db, e.itemID) or p.tool == true or p.polestar == true, tool = p.tool, polestar = p.polestar,
            noAH = p.noAH, deSelf = p.deSelf, why = p.why, priceKey = priceKey }
          byKey[key] = it
          order[#order + 1] = it
        end
      end
    end
    while n < SA.BATCH and i > #slots and j <= #order do
      local it = order[j]
      j, n = j + 1, n + 1
      local ok, v = pcall(SA.Evaluate, it, ctx)
      it.verdict, it.evalCount = ok and v or nil, it.count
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
-- what quests use changes with the quest log: quest items move between kept, priced and destroyed. The first
-- QUEST_LOG_UPDATE after login is the log loading (SA.questLogLoaded); later ones are objective progress and data
-- arriving: the next read sees them, and the bag list rebuilds on quests taken, dropped or handed in.
A.Events.Register("QUEST_LOG_UPDATE", function()
  SA.QuestLogChanged()
  if not SA.questLogLoaded then SA.questLogLoaded = true; SA.Request() end
end)
for _, ev in ipairs({ "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN" }) do
  A.Events.Register(ev, function() SA.QuestLogChanged(); SA.Request() end)
end

-- An item SA.Evaluate priced before the client had loaded it arrived: the cached tooltip verdicts go and the bag
-- list is built again, now with its vendor price. True when it was one of those.
function SA.ItemLoaded(itemID)
  if not (itemID and SA.waiting[itemID]) then return false end
  SA.waiting[itemID] = nil
  A.ItemStats.Invalidate()
  SA.Request()
  return true
end
A.Events.Register("GET_ITEM_INFO_RECEIVED", function(_, itemID) SA.ItemLoaded(itemID) end)

A.Modules.Subscribe(function(key)
  if key == nil or key == "bags" or key == "vendor" or key == "disenchant" then SA.Request() end
end)
