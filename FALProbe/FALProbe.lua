-- FALProbe: one-off probes. Events go to FAL_PROBE.log, topic dumps to FAL_PROBE.dumps; chat echo only with /ahlprobe chat on.
local ADDON, ns = ...
local f = CreateFrame("Frame")

local LOG_CAP = 2000 -- newest entries kept in SavedVariables
local trimmed = false

local function db()
  local loaded = FAL_PROBE ~= nil
  FAL_PROBE = FAL_PROBE or {}
  local p = FAL_PROBE
  p.log = p.log or {}
  if p.chat == nil then p.chat = false end
  if loaded and not trimmed then
    -- one pass over the loaded save: an oversized log keeps only its newest LOG_CAP entries
    trimmed = true
    local old, n = p.log, #p.log
    if n > LOG_CAP then
      local keep = {}
      for i = n - LOG_CAP + 1, n do keep[#keep + 1] = old[i] end
      p.log = keep
    end
  end
  return p
end

-- Make values safe for SavedVariables (no functions/userdata), depth-limited.
local function isSecret(v)
  if type(issecretvalue) ~= "function" then return false end
  local ok, r = pcall(issecretvalue, v)
  return ok and r and true or false
end

local function clean(v, d)
  d = d or 0
  if isSecret(v) then return "<secret>" end
  local t = type(v)
  if t == "table" then
    if d > 3 then return "<table>" end
    local o = {}
    for k, x in pairs(v) do o[tostring(k)] = clean(x, d + 1) end
    return o
  elseif t == "function" or t == "userdata" or t == "thread" then
    return "<" .. t .. ">"
  end
  return v
end

local function short(v)
  if type(v) == "table" then
    local p = {}
    for k, x in pairs(v) do
      if type(x) == "table" then
        local q = {}
        for k2, x2 in pairs(x) do q[#q + 1] = tostring(k2) .. ":" .. tostring(x2) end
        table.sort(q)
        x = "{" .. table.concat(q, ",") .. "}"
      end
      p[#p + 1] = tostring(k) .. "=" .. tostring(x)
    end
    table.sort(p)
    return table.concat(p, " ")
  end
  return tostring(v)
end

-- Topic dumps (/ahlprobe <topic>) are kept apart from the event ring, so a busy hour of events can't push them out:
-- FAL_PROBE.dumps[topic] = { t, lines = { { t, kind, data }, ... } }, the latest run of each topic, at most
-- DUMP_CAP lines (newest kept).
local DUMP_CAP = 400
local kindTopic = {
  api = "api", api_types = "api", mail_count = "mail", mail = "mail", owned = "owned", owned_auction = "owned",
  loot_window = "loot", loot_slot = "loot", zone = "zone", rules = "rules", guildbank = "guildbank",
  tradeskill = "tradeskill", tradeskill_recipe = "tradeskill", tradeskill_info_keys = "tradeskill",
  tradeskill_classic = "tradeskill", calendar_read = "calendar", calendar_event = "calendar",
  calendar_month = "calendar", calendar_api = "calendar", calendar_clock = "calendar",
  calendar_currency = "calendar", calendar_lockouts = "calendar", glyphs = "glyphs", glyphs_error = "glyphs",
  ui = "ui", ui_blank = "ui",
}

local function dumpFor(p, topic, fresh)
  p.dumps = p.dumps or {}
  local d = p.dumps[topic]
  if fresh or not d then
    d = { t = time(), lines = {} }
    p.dumps[topic] = d
  end
  return d
end

local function log(kind, data, nochat)
  local p = db()
  local entry = { t = time(), kind = kind, data = clean(data) }
  local topic = kindTopic[kind]
  if topic then
    local lines = dumpFor(p, topic).lines
    lines[#lines + 1] = entry
    if #lines > DUMP_CAP then table.remove(lines, 1) end
  else
    local l = p.log
    l[#l + 1] = entry
    if #l > LOG_CAP then table.remove(l, 1) end
  end
  if p.chat and not nochat then print("|cff66ccffAHLP|r " .. kind .. ": " .. short(entry.data)) end
end
ns.log = log -- UIWatch.lua

local function pack(...) return { n = select("#", ...), ... } end
local function try(fn, ...)
  if type(fn) ~= "function" then return nil end
  local r = pack(pcall(fn, ...))
  if not r[1] then return { error = tostring(r[2]) } end
  table.remove(r, 1)
  r.n = r.n - 1
  return r
end
local function money() return GetMoney and GetMoney() or 0 end

-- Money delta tracking: pending entries resolved on next PLAYER_MONEY.
local pending = {}
local lastPost -- { t, name, duration }: the newest post, to pair with the owned-auction dump
local function track(what, extra)
  pending[#pending + 1] = { what = what, before = money(), extra = extra }
end

local function onMoney()
  local now = money()
  for _, p in ipairs(pending) do
    log(p.what .. "_money_delta", { before = p.before, after = now, delta = now - p.before, extra = p.extra })
  end
  wipe(pending)
end

-- Post hooks
local function hookPost(name, depositFn)
  if not (C_AuctionHouse and type(C_AuctionHouse[name]) == "function") then return end
  hooksecurefunc(C_AuctionHouse, name, function(...)
    local args = pack(...)
    local d = { args = args, money_before = money() }
    local a1, a2, a3 = ...
    pcall(function()
      -- PostItem(itemLocation, duration, quantity, bid, buyout); PostCommodity(itemLocation, duration, quantity, unitPrice)
      if type(a1) == "table" and C_Item and C_Item.GetItemLink then
        d.link = C_Item.GetItemLink(a1)
        if a1.GetBagAndSlot then d.bag, d.slot = a1:GetBagAndSlot() end
      end
    end)
    pcall(function()
      local fn = C_AuctionHouse[depositFn]
      if fn then
        -- CalculateItemDeposit(itemLocation, ...); CalculateCommodityDeposit(itemID, ...)
        local first = a1
        if depositFn == "CalculateCommodityDeposit" then first = C_Item.GetItemID(a1) end
        d.deposit_calc = pack(fn(first, a2, a3))
      end
    end)
    lastPost = { t = time(), name = name, duration = a2 }
    log(name, d)
    track(name, d.link)
  end)
end

local function hookCancel()
  if not (C_AuctionHouse and type(C_AuctionHouse.CancelAuction) == "function") then return end
  hooksecurefunc(C_AuctionHouse, "CancelAuction", function(...)
    local id = ...
    log("CancelAuction", { args = pack(...), auctionID = id, money_before = money() })
    track("CancelAuction", id)
  end)
end

-- API presence
local function apiProbe()
  local names = { "PostItem", "PostCommodity", "ReplicateItems", "GetNumReplicateItems",
    "CalculateItemDeposit", "CalculateCommodityDeposit", "CancelAuction" }
  local r = {}
  for _, n in ipairs(names) do r["C_AuctionHouse." .. n] = type(C_AuctionHouse and C_AuctionHouse[n]) end
  for _, n in ipairs({ "QueryAuctionItems", "GetAuctionItemInfo", "GetInboxInvoiceInfo" }) do
    r[n] = type(_G[n])
  end
  r.WOW_PROJECT_ID = tostring(WOW_PROJECT_ID)
  pcall(function()
    local v, b, dt, toc = GetBuildInfo()
    r.build = tostring(v) .. " (" .. tostring(b) .. ") " .. tostring(dt)
    r.toc = toc
    r.select4 = select(4, GetBuildInfo())
  end)
  r.Auctionator = type(Auctionator)
  local v1 = Auctionator and Auctionator.API and Auctionator.API.v1
  if type(v1) == "table" then
    for k, x in pairs(v1) do r["Auctionator.API.v1." .. tostring(k)] = type(x) end
  else
    r["Auctionator.API.v1"] = "absent"
  end
  log("api", r)
end

-- Mail probe: header, subject, text, item link and all 12 invoice returns per letter.
local INVOICE = { "invoiceType", "itemName", "playerName", "bid", "buyout", "deposit", "consignment",
  "moneyDelay", "etaHour", "etaMin", "count", "commodityCount" }
local function mailProbe()
  local n = GetInboxNumItems and GetInboxNumItems() or 0
  log("mail_count", { n = n })
  for i = 1, n do
    local h = try(GetInboxHeaderInfo, i)
    local raw = try(GetInboxInvoiceInfo, i)
    local inv = {}
    if raw then
      for k, name in ipairs(INVOICE) do inv[name] = raw[k] end
      inv.returns = raw.n
    end
    local text = try(GetInboxText, i)
    log("mail", {
      index = i, header = h, subject = h and h[4], invoice = inv,
      item1 = try(GetInboxItemLink, i, 1), text = text and text[1],
    })
  end
end

local mailDone = false
local function mailAuto()
  if mailDone then return end
  mailDone = true
  C_Timer.After(1, mailProbe)
end


-- Chat-lockdown check: which args of a chat event are secret values.
local function secretMask(...)
  local m = {}
  for i = 1, select("#", ...) do
    if isSecret((select(i, ...))) then m[#m + 1] = i end
  end
  return m
end

-- Bag counts by itemID (bags 0-5), for before/after diffs.
local function bagCounts()
  local c, CC = {}, C_Container
  for b = 0, 5 do
    local n = (CC and CC.GetContainerNumSlots and CC.GetContainerNumSlots(b))
      or (GetContainerNumSlots and GetContainerNumSlots(b)) or 0
    for s = 1, n do
      local info = CC and CC.GetContainerItemInfo and CC.GetContainerItemInfo(b, s)
      if type(info) == "table" and info.itemID then
        c[info.itemID] = (c[info.itemID] or 0) + (info.stackCount or 1)
      end
    end
  end
  return c
end

local function bagDiff(before, after)
  local d = {}
  for id, n in pairs(after) do
    local x = n - (before[id] or 0)
    if x ~= 0 then d[tostring(id)] = x end
  end
  for id, n in pairs(before) do
    if after[id] == nil then d[tostring(id)] = -n end
  end
  return d
end

-- API presence: type() of every API the ledger may rely on, plus ERR_AUCTION_* strings.
local function typesProbe()
  local r = {}
  local globals = { "GetNumLootItems", "GetLootSlotInfo", "GetLootSlotLink", "GetLootSlotType", "GetLootSourceInfo",
    "GetOwnedAuctionInfo", "RequestTimePlayed", "GetGuildBankMoney", "GetZoneText", "GetRealZoneText",
    "GetSubZoneText", "UnitFactionGroup", "issecretvalue", "GetInboxItemLink", "GetInboxText", "GetInboxHeaderInfo",
    "GetRealmName", "GetNormalizedRealmName", "RegionalUniqueNamesEnabled", "GetMoney", "GetTradeSkillInfo",
    "IsAddOnLoaded", "C_Timer", "hooksecurefunc" }
  for _, n in ipairs(globals) do r[n] = type(_G[n]) end
  local nested = {
    C_TradeSkillUI = { "GetRecipeSchematic", "GetRecipeInfo", "GetBaseProfessionInfo" },
    C_Container = { "GetContainerNumSlots", "GetContainerItemInfo", "GetContainerItemLink" },
    C_Map = { "GetBestMapForUnit", "GetMapInfo" },
    C_GameRules = { "IsGameRuleActive", "GetActiveGameMode", "IsHardcoreActive", "IsPvPRuleset" },
    C_AddOns = { "IsAddOnLoaded", "GetNumAddOns", "GetAddOnInfo", "GetAddOnMetadata", "GetAddOnEnableState" },
    C_AuctionHouse = { "GetOwnedAuctionInfo", "GetNumOwnedAuctions", "StartCommoditiesPurchase",
      "ConfirmCommoditiesPurchase", "PlaceBid", "CancelAuction", "GetItemKeyInfo" },
    C_Item = { "GetItemLink", "GetItemID" },
  }
  for tbl, fns in pairs(nested) do
    local t = _G[tbl]
    r[tbl] = type(t)
    for _, n in ipairs(fns) do r[tbl .. "." .. n] = type(type(t) == "table" and t[n]) end
  end
  r["Enum.GameRule"] = type(Enum and Enum.GameRule)
  local err = 0
  for k, v in pairs(_G) do
    if type(k) == "string" and k:find("^ERR_AUCTION") then r[k] = v; err = err + 1 end
  end
  r.ERR_AUCTION_count = err
  r.issecretvalue_test = isSecret("probe")
  log("api_types", r)
end

-- ERR_AUCTION_* strings as Lua patterns, to name the matching system line.
local errPatterns
local function matchErr(msg)
  if not errPatterns then
    errPatterns = {}
    for k, v in pairs(_G) do
      if type(k) == "string" and k:find("^ERR_AUCTION") and type(v) == "string" then
        local p = v:gsub("[%^%$%(%)%.%[%]%*%+%-%?]", "%%%0"):gsub("%%[%d%$]*[sd]", ".+")
        errPatterns[k] = "^" .. p .. "$"
      end
    end
  end
  for k, p in pairs(errPatterns) do
    if msg:find(p) then return k end
  end
end

-- Loot: every slot of the open loot window.
local function lootProbe()
  local n = GetNumLootItems and GetNumLootItems() or 0
  log("loot_window", { slots = n })
  for i = 1, n do
    log("loot_slot", {
      slot = i, info = try(GetLootSlotInfo, i), link = try(GetLootSlotLink, i),
      slotType = try(GetLootSlotType, i), source = try(GetLootSourceInfo, i),
    })
  end
end

-- Own auctions: field dump plus the post duration it came from (duration <-> timeLeft).
local function ownedProbe(tag)
  local AH = C_AuctionHouse
  if not (AH and AH.GetNumOwnedAuctions) then log("owned", { err = "no C_AuctionHouse.GetNumOwnedAuctions" }); return end
  local n = AH.GetNumOwnedAuctions() or 0
  log("owned", { n = n, tag = tag, lastPost = lastPost })
  for i = 1, n do
    local info = try(AH.GetOwnedAuctionInfo, i)
    log("owned_auction", { index = i, tag = tag, info = info and info[1] or info,
      postDuration = lastPost and lastPost.duration })
  end
end

-- Tradeskill / destroy casts: spellID -> schematic, with bag counts before and after.
local casts = {}
local function schematicSummary(spellID)
  local ts = C_TradeSkillUI
  if not (ts and ts.GetRecipeSchematic) then return { err = "no GetRecipeSchematic" } end
  local r = try(ts.GetRecipeSchematic, spellID, false)
  local sch = r and r[1]
  if type(sch) ~= "table" then return r or { err = "nil" } end
  local out = { outputItemID = sch.outputItemID, quantityMin = sch.quantityMin, quantityMax = sch.quantityMax,
    name = sch.name, reagents = {} }
  for _, slot in ipairs(sch.reagentSlotSchematics or {}) do
    local ids = {}
    for _, rg in ipairs(slot.reagents or {}) do ids[#ids + 1] = rg.itemID end
    out.reagents[#out.reagents + 1] = { qty = slot.quantityRequired, type = slot.reagentType, items = ids }
  end
  return out
end

-- Profession casts only: a known recipe, disenchant / mill / prospect, or any cast with reagents. 836 is the login effect.
local PROFESSION_NAMES = { Disenchant = true, Milling = true, Prospecting = true }
local function isProfessionCast(spellID)
  if spellID == 836 then return false end
  if PROFESSION_NAMES[(try(GetSpellInfo, spellID) or {})[1]] then return true end
  local ts = C_TradeSkillUI
  local info = ts and ts.GetRecipeInfo and try(ts.GetRecipeInfo, spellID)
  if info and type(info[1]) == "table" then return true end
  local sch = schematicSummary(spellID)
  return sch.reagents ~= nil and #sch.reagents > 0
end

-- SENT snapshots the bags; SUCCEEDED diffs against that snapshot (never against an empty one).
local function castSent(spellID)
  casts[spellID] = { before = bagCounts() }
end

local function castDone(spellID)
  local c = casts[spellID]
  casts[spellID] = nil
  if not c then return end
  log("cast_schematic", { spellID = spellID, schematic = schematicSummary(spellID), spellName = try(GetSpellInfo, spellID) })
  if C_Timer and C_Timer.After then
    C_Timer.After(2, function()
      local delta = bagDiff(c.before, bagCounts())
      if next(delta) then log("cast_bag_delta", { spellID = spellID, delta = delta }) end
    end)
  end
end

-- Commodity purchase hooks: Start / Confirm args.
local function hookCommodity()
  local AH = C_AuctionHouse
  if not AH then return end
  for _, name in ipairs({ "StartCommoditiesPurchase", "ConfirmCommoditiesPurchase", "PlaceBid" }) do
    if type(AH[name]) == "function" then
      hooksecurefunc(AH, name, function(...)
        log(name, { args = pack(...), money_before = money() })
        track(name)
      end)
    end
  end
end

-- Zone APIs.
local function zoneProbe()
  local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
  local info = map and C_Map.GetMapInfo and try(C_Map.GetMapInfo, map)
  log("zone", { zone = try(GetZoneText), real = try(GetRealZoneText), sub = try(GetSubZoneText),
    mapID = map, map = info and info[1] })
end

-- Open auctioneer: faction of the npc and the map id (Blackwater check).
local function ahShowProbe()
  local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
  log("ah_show", { npcFaction = try(UnitFactionGroup, "npc"), playerFaction = try(UnitFactionGroup, "player"),
    npcName = try(UnitName, "npc"), mapID = map, zone = try(GetZoneText), sub = try(GetSubZoneText) })
end

-- Ruleset flags and realm identity.
local function rulesProbe()
  local r = { realm = try(GetRealmName), normalized = try(GetNormalizedRealmName),
    regionalUnique = try(RegionalUniqueNamesEnabled) }
  local keys, active = {}, {}
  if type(Enum) == "table" and type(Enum.GameRule) == "table" then
    for k, v in pairs(Enum.GameRule) do
      keys[k] = v
      local res = C_GameRules and try(C_GameRules.IsGameRuleActive, v)
      active[k] = res and (res[1] == nil and "nil" or res[1])
    end
  end
  r.enumGameRule = keys
  r.active = active
  if type(C_GameRules) == "table" then
    local fns = {}
    for k, v in pairs(C_GameRules) do fns[k] = type(v) end
    r.cGameRulesFunctions = fns
  else
    r.cGameRules = type(C_GameRules)
  end
  r.activeGameMode = C_GameRules and try(C_GameRules.GetActiveGameMode)
  log("rules", r)
end

-- Guild bank money (only meaningful with the bank frame open).
local function guildBankProbe()
  log("guildbank", { money = try(GetGuildBankMoney), playerMoney = money() })
end

-- Tradeskill (open a profession window first): what the client gives the level up planner (AHL-65):
-- skill levels, the skill-up colour of each recipe (relativeDifficulty / skillType), any numeric thresholds
-- in the recipe info, numSkillUps and cooldowns, through C_TradeSkillUI and the classic GetTradeSkill* API.
local function tradeskillProbe()
  local TS = C_TradeSkillUI
  local r = { enum = Enum and Enum.TradeskillRelativeDifficulty }
  if type(TS) == "table" then
    local fns = {}
    for k, v in pairs(TS) do if type(v) == "function" then fns[#fns + 1] = tostring(k) end end
    table.sort(fns)
    r.functions = table.concat(fns, " ")
    r.base = try(TS.GetBaseProfessionInfo)
    r.child = try(TS.GetChildProfessionInfo)
  else
    r.functions = type(TS)
  end
  r.classicLine = try(GetTradeSkillLine)
  r.classicCount = try(GetNumTradeSkills)
  r.spellBaseCooldown = type(GetSpellBaseCooldown)
  log("tradeskill", r)
  local ids = type(TS) == "table" and try(TS.GetAllRecipeIDs)
  ids = ids and ids[1]
  if type(ids) == "table" then
    local keys, colours, shown, transmute = {}, {}, 0, false
    for _, id in ipairs(ids) do
      local res = try(TS.GetRecipeInfo, id)
      local info = res and res[1]
      if type(info) == "table" and info.learned ~= false then
        for k, v in pairs(info) do
          local key = tostring(k)
          keys[key] = keys[key] or (type(v) == "number" and ("number e.g. " .. v) or type(v))
        end
        local c = tostring(info.relativeDifficulty)
        colours[c] = (colours[c] or 0) + 1
        local isTransmute = type(info.name) == "string" and info.name:find("Transmute") ~= nil
        if shown < 5 or (isTransmute and not transmute) then
          shown = shown + 1
          transmute = transmute or isTransmute
          log("tradeskill_recipe", { id = id, info = info, cooldown = try(TS.GetRecipeCooldown, id),
            baseCooldown = try(GetSpellBaseCooldown, id) })
        end
      end
    end
    log("tradeskill_info_keys", { recipes = #ids, keys = keys, relativeDifficulty = colours })
  end
  local num = r.classicCount and tonumber(r.classicCount[1]) or 0
  for i = 1, math.min(num, 8) do
    log("tradeskill_classic", { i = i, info = try(GetTradeSkillInfo, i), link = try(GetTradeSkillRecipeLink, i),
      cooldown = try(GetTradeSkillCooldown, i) })
  end
end

-- ## Scan tap (AHL-73): what Auctionator's scans leave readable to another addon. Listen only: this never
-- calls ReplicateItems or SendBrowseQuery. Runs go to FAL_PROBE.scan (newest SCAN_CAP), apart from the
-- capped log so profession casts cannot push them out. Counts, field names and timings only, no listings.
local SCAN_CAP = 30
local REPL_BATCH = 500 -- replicate rows read per frame
local sf = CreateFrame("Frame")
local visit -- the open AH visit: counters, saved as one run on AUCTION_HOUSE_CLOSED
local busStart = {} -- [family] = ms at Auctionator's ScanStart

local function ms() return debugprofilestop and debugprofilestop() or GetTime() * 1000 end
local function round(x) return x and math.floor(x * 10 + 0.5) / 10 end

local function scanRun(kind, data)
  local p = db()
  p.scan = p.scan or {}
  local s = p.scan
  data.kind, data.t = kind, time()
  s[#s + 1] = clean(data)
  while #s > SCAN_CAP do table.remove(s, 1) end
  if p.chat then print("|cff66ccffAHLP scan|r " .. kind .. ": " .. short(s[#s])) end
end

-- "key:type,..." of a table, sorted
local function fieldsOf(t)
  if type(t) ~= "table" then return type(t) end
  local o = {}
  for k, v in pairs(t) do o[#o + 1] = tostring(k) .. ":" .. type(v) end
  table.sort(o)
  return table.concat(o, ",")
end
local function bump(t, k) k = tostring(k); t[k] = (t[k] or 0) + 1 end

-- Auctionator's scan settings and the APIs the tap needs
local function scanConfig()
  local A, AH = Auctionator, C_AuctionHouse
  local r = { auctionator = type(A) }
  pcall(function()
    local C = A.Config
    r.replicateScan = C.Get(C.Options.REPLICATE_SCAN)
    r.autoscan = C.Get(C.Options.AUTOSCAN)
    r.autoscanMinutes = C.Get(C.Options.AUTOSCAN_INTERVAL)
  end)
  pcall(function()
    local st, now = A.SavedState, time()
    r.lastReplicateAgo = st.TimeOfLastReplicateScan and now - st.TimeOfLastReplicateScan
    r.lastBrowseAgo = st.TimeOfLastBrowseScan and now - st.TimeOfLastBrowseScan
  end)
  pcall(function() r.isForever = A.Constants.IsForever end)
  r.eventBus = type(A and A.EventBus)
  r.fullScanEvents = type(A and A.FullScan and A.FullScan.Events)
  r.incrementalEvents = type(A and A.IncrementalScan and A.IncrementalScan.Events)
  r.api = {}
  for _, n in ipairs({ "ReplicateItems", "GetNumReplicateItems", "GetReplicateItemInfo", "GetReplicateItemTimeLeft",
    "GetReplicateItemLink", "GetBrowseResults", "HasFullBrowseResults" }) do
    r.api[n] = type(AH and AH[n])
  end
  pcall(function() r.npcFaction = UnitFactionGroup("npc") end)
  return r
end

-- Read the replicate list as it stands, REPL_BATCH rows per frame: counts, time-left bands, cost.
-- One read at a time: triggers during a read are counted (coalesced) and cause one re-read after it.
-- Closing the AH ends a read at its next frame (gen changes) and drops a pending re-read.
local reading, rereadTrigger, coalesced, gen = false, nil, 0, 0
local readReplicate
local function finishRead(r)
  r.coalesced = coalesced
  reading, coalesced = false, 0
  scanRun("replicate", r)
  local again = rereadTrigger
  rereadTrigger = nil
  if again then readReplicate(again .. "_reread") end
end

function readReplicate(trigger)
  if reading then
    coalesced, rereadTrigger = coalesced + 1, trigger
    return
  end
  local AH = C_AuctionHouse
  if not (AH and AH.GetNumReplicateItems and AH.GetReplicateItemInfo) then
    reading = true
    finishRead({ trigger = trigger, error = "no replicate API" })
    return
  end
  local okN, n = pcall(AH.GetNumReplicateItems)
  n = okN and tonumber(n) or 0
  if n <= 0 and trigger ~= "manual" then return end -- nothing loaded: no empty run per event
  reading = true
  local r = { trigger = trigger, listings = n, items = 0, qty = 0, noBuyout = 0, noItem = 0, notLoaded = 0,
    timeLeft = {}, batches = 0, maxBatchMs = 0, totalMs = 0 }
  local seen, i, t0, myGen = {}, 0, ms(), gen
  local function step()
    if myGen ~= gen then
      r.stopped, r.rowsRead, rereadTrigger = "ah_closed", i, nil
      finishRead(r)
      return
    end
    local b0 = ms()
    local last = math.min(i + REPL_BATCH, n) - 1
    for idx = i, last do
      local info = pack(AH.GetReplicateItemInfo(idx))
      if idx == 0 then
        local ty = {}
        for k = 1, info.n do ty[k] = type(info[k]) end
        r.infoN, r.infoTypes = info.n, table.concat(ty, ",")
      end
      -- Auctionator's layout: [3] count, [10] buyout, [17] itemID, [18] hasAllInfo
      local id, count, buyout = info[17], tonumber(info[3]) or 0, tonumber(info[10]) or 0
      if not id then
        r.noItem = r.noItem + 1
      else
        if not seen[id] then seen[id] = true; r.items = r.items + 1 end
        r.qty = r.qty + count
        if buyout <= 0 then r.noBuyout = r.noBuyout + 1 end
        if not info[18] then r.notLoaded = r.notLoaded + 1 end
      end
      bump(r.timeLeft, AH.GetReplicateItemTimeLeft and AH.GetReplicateItemTimeLeft(idx))
    end
    local dt = ms() - b0
    r.batches, r.totalMs = r.batches + 1, r.totalMs + dt
    if dt > r.maxBatchMs then r.maxBatchMs = dt end
    i = last + 1
    if i < n then
      C_Timer.After(0, function()
        local ok, err = pcall(step)
        if not ok then r.error = tostring(err); finishRead(r) end
      end)
    else
      r.wallMs, r.totalMs, r.maxBatchMs = round(ms() - t0), round(r.totalMs), round(r.maxBatchMs)
      finishRead(r)
    end
  end
  if n <= 0 then finishRead(r); return end
  local ok, err = pcall(step)
  if not ok then r.error = tostring(err); finishRead(r) end
end

-- Auctionator's scan events (EventBus): what each ScanComplete hands its listeners. The rows are summed
-- REPL_BATCH per frame, so a full scan's 100k rows never cost Auctionator's completion frame. The table is
-- Auctionator's: rowsRead < rows means it shrank while we read.
local function busComplete(family, data)
  local t0 = ms()
  local rows = type(data) == "table" and #data or 0
  local r = { family = family, elapsedMs = busStart[family] and round(t0 - busStart[family]),
    rows = type(data) == "table" and rows or type(data) }
  busStart[family] = nil
  if rows == 0 or not data[1] then scanRun("bus_complete", r); return end
  r.rowFields = fieldsOf(data[1])
  local incremental = family == "incremental" -- browse results: itemKey, minPrice, totalQuantity, ...
  if incremental then
    r.itemKeyFields = fieldsOf(data[1].itemKey)
  else -- replicate rows: { replicateInfo, itemLink, timeLeft }
    r.timeLeft = {}
    r.replicateInfoN = type(data[1].replicateInfo) == "table" and #data[1].replicateInfo or nil
  end
  local items, qty, zero, i = {}, 0, 0, 1
  r.items, r.batches, r.maxBatchMs = 0, 0, 0
  local function step()
    local b0 = ms()
    local last = math.min(i + REPL_BATCH - 1, #data)
    for idx = i, last do
      local row = data[idx]
      if incremental then
        local id = type(row.itemKey) == "table" and row.itemKey.itemID
        if id and not items[id] then items[id] = true; r.items = r.items + 1 end
        qty = qty + (tonumber(row.totalQuantity) or 0)
        if (tonumber(row.minPrice) or 0) <= 0 then zero = zero + 1 end
      else
        local info = row.replicateInfo or {}
        local id = info[17]
        if id and not items[id] then items[id] = true; r.items = r.items + 1 end
        qty = qty + (tonumber(info[3]) or 0)
        if (tonumber(info[10]) or 0) <= 0 then zero = zero + 1 end
        bump(r.timeLeft, row.timeLeft)
      end
    end
    local dt = ms() - b0
    r.batches = r.batches + 1
    if dt > r.maxBatchMs then r.maxBatchMs = dt end
    i = last + 1
    if i <= #data then
      C_Timer.After(0, function()
        local ok, err = pcall(step)
        if not ok then r.error = tostring(err); scanRun("bus_complete", r) end
      end)
    else
      r.rowsRead, r.qty, r.noPrice = i - 1, qty, zero
      r.summaryMs, r.maxBatchMs = round(ms() - t0), round(r.maxBatchMs)
      scanRun("bus_complete", r)
    end
  end
  step()
end

local function busInit()
  local A = Auctionator
  if not (A and A.EventBus and A.EventBus.Register) then log("scan_bus", { error = "no Auctionator.EventBus" }, true); return end
  local names, map = {}, {}
  for family, ev in pairs({ full = A.FullScan and A.FullScan.Events, incremental = A.IncrementalScan and A.IncrementalScan.Events }) do
    if type(ev) == "table" then
      for k, v in pairs(ev) do
        if k ~= "ScanProgress" then names[#names + 1] = v; map[v] = { family, k } end
      end
    end
  end
  local listener = {}
  function listener:ReceiveEvent(name, data)
    local m = map[name]
    if not m then return end
    local family, what = m[1], m[2]
    if what == "ScanStart" then
      busStart[family] = ms()
      if visit then visit[family .. "Start"] = (visit[family .. "Start"] or 0) + 1 end
    elseif what == "ScanComplete" then
      local ok, err = pcall(busComplete, family, data)
      if not ok then scanRun("bus_complete", { family = family, error = tostring(err) }) end
    elseif what == "ScanFailed" then
      scanRun("bus_failed", { family = family })
    elseif visit then
      bump(visit, family .. what) -- PricesProcessed: every browse batch Auctionator stored
    end
  end
  local ok, err = pcall(A.EventBus.Register, A.EventBus, listener, names)
  log("scan_bus", { registered = ok, err = not ok and tostring(err) or nil, events = names }, true)
end

local function saveVisit(why)
  if not visit then return end
  visit.seconds, visit.ended = time() - visit.started, why
  scanRun("visit", visit)
  visit = nil
end

for _, e in ipairs({ "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED",
  "AUCTION_HOUSE_BROWSE_RESULTS_ADDED", "REPLICATE_ITEM_LIST_UPDATE", "PLAYER_LOGOUT" }) do
  pcall(sf.RegisterEvent, sf, e)
end
sf:SetScript("OnEvent", function(_, e, ...)
  if e == "AUCTION_HOUSE_SHOW" then
    saveVisit("reopened") -- a SHOW without a CLOSED
    visit = { started = time(), config = scanConfig(), updated = 0, added = 0, addedRows = 0, maxAdded = 0,
      replicateEvents = 0 }
  elseif e == "AUCTION_HOUSE_CLOSED" then
    gen = gen + 1
    saveVisit("closed")
  elseif e == "PLAYER_LOGOUT" then -- also /reload: saved variables are written after this
    saveVisit("logout")
  elseif e == "REPLICATE_ITEM_LIST_UPDATE" then
    if visit then visit.replicateEvents = visit.replicateEvents + 1 end
    readReplicate("event")
  elseif visit and e == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then
    -- count only: GetBrowseResults returns the whole list, every update, during a browse scan (FAL-183)
    visit.updated = visit.updated + 1
  elseif visit and e == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
    local added = ...
    local n = type(added) == "table" and #added or 0
    visit.added, visit.addedRows = visit.added + 1, visit.addedRows + n
    if n > visit.maxAdded then visit.maxAdded = n end
    if n > 0 and not visit.browseFields then
      visit.browseFields, visit.itemKeyFields = fieldsOf(added[1]), fieldsOf(added[1].itemKey)
    end
  end
end)

-- /ahlprobe scan: the newest runs; /ahlprobe scan read: read the replicate list now; /ahlprobe scan config
local function scanCmd(arg)
  if arg == "read" then readReplicate("manual"); print("AHLP: reading the replicate list (see /ahlprobe scan)"); return end
  if arg == "config" then print("AHLP scan config: " .. short(clean(scanConfig()))); return end
  local s = db().scan or {}
  if #s == 0 then print("AHLP: no scan runs yet (open the AH and let Auctionator scan)"); return end
  for i = math.max(1, #s - 7), #s do print(i, date("%H:%M:%S", s[i].t), s[i].kind, short(s[i])) end
end

-- /ahlprobe calendar (FAL-245): what the game says about events, so the ledger can take the Darkmoon Faire and
-- raid resets from the client instead of a table. Logs at once: the clock, weekly/daily reset, raid lockouts,
-- Darkmoon tickets (currency 515) and which calendar APIs exist. Then opens the calendar data and, on
-- CALENDAR_UPDATE_EVENT_LIST (or after CAL_WAIT seconds), logs this month and the next CAL_MONTHS - 1: one
-- calendar_event per holiday, raid or system event that starts, ends or lasts one day (ongoing days are only
-- counted; player and guild events only counted by type), with GetHolidayInfo for holidays. The calendar's
-- viewed month is put back after the read.
local CAL_MONTHS, CAL_WAIT, CAL_CURRENCY = 4, 5, 515
local CAL_MAX_EVENTS = 80 -- per read, so a busy calendar can't push older probe data out of the log
-- calendar types logged whole; the rest (player and guild events) only counted by type
local CAL_WHOLE = { HOLIDAY = true, RAID_LOCKOUT = true, RAID_RESET = true, SYSTEM = true }
local calPending = false

local function namesOf(t)
  if type(t) ~= "table" then return type(t) end
  local o = {}
  for k, v in pairs(t) do o[#o + 1] = tostring(k) .. ":" .. type(v) end
  table.sort(o)
  return table.concat(o, " ")
end

local function lockouts()
  local n = GetNumSavedInstances and select(2, pcall(GetNumSavedInstances))
  local out = { n = n }
  if type(n) == "number" then
    for i = 1, math.min(n, 20) do out[i] = try(GetSavedInstanceInfo, i) end
  end
  return out
end

local function calendarRead(why)
  if not calPending then return end
  calPending = false
  local C = C_Calendar
  local now = C_DateAndTime and try(C_DateAndTime.GetCurrentCalendarTime)
  local cur = now and now[1]
  if type(cur) ~= "table" or not (C and C.GetNumDayEvents and C.GetDayEvent) then
    log("calendar_read", { why = why, err = "no current calendar time or no C_Calendar.GetDayEvent", now = now })
    return
  end
  -- Offsets below count from the calendar's viewed month: view the current month, put the player's back after.
  local mv = C.GetMonthInfo and try(C.GetMonthInfo, 0)
  local viewed = mv and type(mv[1]) == "table" and mv[1]
  if C.SetAbsMonth then pcall(C.SetAbsMonth, cur.month, cur.year) end
  local total, ongoing, skipped, other, truncated = 0, 0, 0, {}, false
  for offset = 0, CAL_MONTHS - 1 do
    local mi = C.GetMonthInfo and try(C.GetMonthInfo, offset)
    local info = mi and mi[1]
    local days = type(info) == "table" and info.numDays or 31
    local count = 0
    for day = 1, days do
      local n = select(2, pcall(C.GetNumDayEvents, offset, day))
      for i = 1, (type(n) == "number" and n or 0) do
        local ev = select(2, pcall(C.GetDayEvent, offset, day, i))
        local kind = type(ev) == "table" and ev.calendarType or nil
        local seq = type(ev) == "table" and ev.sequenceType
        if seq == "ONGOING" then
          ongoing = ongoing + 1
        elseif not CAL_WHOLE[kind] then
          -- player and guild events carry other people's names: only their type is counted
          local k = tostring(kind) .. "/" .. tostring(seq)
          other[k] = (other[k] or 0) + 1
        elseif total + count >= CAL_MAX_EVENTS then
          skipped, truncated = skipped + 1, true
        else
          local d = { offset = offset, day = day, index = i, ev = ev }
          if kind == "HOLIDAY" and C.GetHolidayInfo then d.holiday = try(C.GetHolidayInfo, offset, day, i) end
          log("calendar_event", d, true)
          count = count + 1
        end
      end
    end
    log("calendar_month", { offset = offset, info = info, logged = count }, true)
    total = total + count
  end
  if viewed and C.SetAbsMonth then pcall(C.SetAbsMonth, viewed.month, viewed.year) end
  log("calendar_read", { why = why, events = total, ongoingDays = ongoing, other = other, truncated = truncated,
    skipped = skipped, viewed = viewed and { month = viewed.month, year = viewed.year }, lockouts = lockouts() })
end

local function calendarProbe()
  local D = C_DateAndTime
  log("calendar_api", {
    C_Calendar = namesOf(C_Calendar), C_DateAndTime = namesOf(D), C_RaidLocks = namesOf(C_RaidLocks),
    classic = { OpenCalendar = type(OpenCalendar), CalendarGetDayEvent = type(CalendarGetDayEvent),
      CalendarGetHolidayInfo = type(CalendarGetHolidayInfo), CalendarSetAbsMonth = type(CalendarSetAbsMonth) },
  })
  log("calendar_clock", {
    time = time(), date = date("%Y-%m-%d %H:%M:%S"), utc = date("!%Y-%m-%d %H:%M:%S"),
    serverTime = try(GetServerTime), gameTime = try(GetGameTime),
    calendarTime = D and try(D.GetCurrentCalendarTime), serverTimeLocal = D and try(D.GetServerTimeLocal),
    weeklyReset = D and try(D.GetSecondsUntilWeeklyReset), dailyReset = D and try(D.GetSecondsUntilDailyReset),
  })
  local CI = C_CurrencyInfo
  log("calendar_currency", { id = CAL_CURRENCY, info = CI and try(CI.GetCurrencyInfo, CAL_CURRENCY),
    classic = try(GetCurrencyInfo, CAL_CURRENCY) })
  log("calendar_lockouts", lockouts())
  if calPending then print("AHLP: calendar probe already running, wait a few seconds"); return end
  if RequestRaidInfo then pcall(RequestRaidInfo) end -- fresh lockouts for the calendar_read entry
  calPending = true
  if C_Calendar and C_Calendar.OpenCalendar then pcall(C_Calendar.OpenCalendar) end
  if C_Timer and C_Timer.After then
    C_Timer.After(CAL_WAIT, function() calendarRead("timer") end)
  else
    calendarRead("now")
  end
  print("AHLP: calendar probe logged; events follow in a few seconds (/ahlprobe dump)")
end

-- Events (full args logged).
local plain = {
  "CHAT_MSG_MONEY", "CHAT_MSG_CURRENCY",
  "LOOT_OPENED",
  "TRADE_SKILL_SHOW", "TRADE_SKILL_CLOSE", "TRADE_SKILL_CRAFT_BEGIN", "TRADE_SKILL_CRAFT_RESULT",
  "TRADE_SKILL_ITEM_CRAFTED_RESULT", "TRADE_SKILL_CURRENCY_REWARD_RESULT", "TRADE_SKILL_DATA_SOURCE_CHANGED",
  "ITEM_PURCHASED", "COMMODITY_PURCHASE_SUCCEEDED", "COMMODITY_PURCHASE_FAILED",
  "AUCTION_HOUSE_AUCTION_CREATED", "AUCTION_HOUSE_SHOW", "AUCTION_CANCELED", "OWNED_AUCTIONS_UPDATED",
  "TIME_PLAYED_MSG", "GUILDBANK_UPDATE_MONEY", "GUILDBANKFRAME_OPENED",
  "ADDON_RESTRICTION_STATE_CHANGED", "ADDON_ACTION_FORBIDDEN", "ADDON_ACTION_BLOCKED", "CONFIRM_TALENT_WIPE",
  "CHAT_MSG_SYSTEM", "PLAYER_MONEY", "MAIL_INBOX_UPDATE", "MAIL_SHOW", "MAIL_CLOSED", "PLAYER_LOGIN",
  "CALENDAR_UPDATE_EVENT_LIST",
}
local unitEvents = { "UNIT_SPELLCAST_SENT", "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_SUCCEEDED" }
local events = {}
for _, e in ipairs(plain) do events[e] = pcall(f.RegisterEvent, f, e) end
for _, e in ipairs(unitEvents) do
  events[e] = pcall(f.RegisterUnitEvent or f.RegisterEvent, f, e, "player")
end

-- SENT: unit, target, castGUID, spellID; START / SUCCEEDED: unit, castGUID, spellID
local function spellOf(e, ...)
  if e == "UNIT_SPELLCAST_SENT" then return (select(4, ...)) end
  return (select(3, ...))
end

-- ## Day-to-day probes (FAL-2, 2026-12-09). Listen only, apart from the Disenchant button the player clicks himself
-- (FAL-291). Everything goes to FAL_PROBE.day (newest DAY_CAP entries, one stream so the order of signals can be
-- read off), not the capped main log, with GetTime() (gt) and time() (t) on each entry. Every category is also
-- capped per session, so a chatty one cannot push the others out. No names are saved: a trade partner is only
-- "present" or "absent", GUIDs are cut to their type unless they are creature or object GUIDs, and system lines are
-- only matched against the ERR_ strings (the key is logged, never the text).
local DAY_CAP = 1500
local DAY_SESSION_CAP = { loot = 300, trade = 300, money = 250, sale = 400, sys = 120, de = 150 }
local dayCount, dayCapped, dayErrors = {}, {}, 0
local df = CreateFrame("Frame")
local H = {} -- event -> handler(event, ...)
local dayUnit = {} -- events registered for "player" only

local function now() return GetTime and GetTime() or 0 end
local function r3(x) return math.floor(x * 1000 + 0.5) / 1000 end
local function first(fn, ...) local r = try(fn, ...); return r and r[1] end

local function dayLog(cat, kind, data)
  local n = (dayCount[cat] or 0) + 1
  dayCount[cat] = n
  local cap = DAY_SESSION_CAP[cat]
  if cap and n > cap then
    if dayCapped[cat] then return end
    dayCapped[cat] = true
    kind, data = "day_capped", { cat = cat, cap = cap }
  end
  local p = db()
  p.day = p.day or {}
  local d = p.day
  d[#d + 1] = { t = time(), gt = r3(now()), cat = cat, kind = kind, data = clean(data) }
  while #d > DAY_CAP do table.remove(d, 1) end
  if p.chat then print("|cff66ccffAHLP day|r " .. kind .. ": " .. short(d[#d].data)) end
end

local nameCache = {}
local function spellName(id)
  if type(id) ~= "number" or isSecret(id) then return nil end
  local n = nameCache[id]
  if n ~= nil then return n or nil end
  local r = try(GetSpellInfo, id)
  n = r and r[1]
  if type(n) == "table" then n = n.name end
  if type(n) ~= "string" then
    r = try(C_Spell and (C_Spell.GetSpellName or C_Spell.GetSpellInfo), id)
    n = r and r[1]
    if type(n) == "table" then n = n.name end
  end
  if type(n) ~= "string" then n = false end
  nameCache[id] = n
  return n or nil
end

local function presence(v)
  if isSecret(v) then return "secret" end
  return (type(v) == "string" and v ~= "") and "present" or "absent"
end

-- the last player UNIT_SPELLCAST_SUCCEEDED casts (spell id and GetTime only; names are looked up when read)
local ring = {}
local lastGather -- the newest gathering cast event: { id, name, event, gt }
local GATHER = { ["Herb Gathering"] = true, Mining = true, Skinning = true, Fishing = true, Opening = true }
local GATHER_EVENTS = { UNIT_SPELLCAST_SENT = true, UNIT_SPELLCAST_SUCCEEDED = true, UNIT_SPELLCAST_CHANNEL_START = true,
  UNIT_SPELLCAST_CHANNEL_STOP = true, UNIT_SPELLCAST_INTERRUPTED = true, UNIT_SPELLCAST_FAILED = true }

local function portalish(name)
  return name ~= nil and (name:find("^Portal:") or name:find("^Teleport:") or name:find("^Ritual of")
    or name:find("^Summon")) and true or false
end

-- casts within `window` seconds before gt, newest first: { spellID, name, ago, portal }
local function ringRecent(window, gt, max)
  local out = {}
  for i = #ring, 1, -1 do
    local c = ring[i]
    local ago = gt - c.gt
    if ago > window or #out >= max then break end
    local name = spellName(c.id)
    out[#out + 1] = { spellID = c.id, name = name, ago = r3(ago), portal = portalish(name) }
  end
  return out
end

-- GUID type prefix; creature and object GUIDs carry no player id, so those may be saved whole
local SAFE_GUID = { Creature = true, Vehicle = true, GameObject = true }
local function guidKind(g)
  if isSecret(g) then return "<secret>" end
  if type(g) ~= "string" then return type(g) end
  return g:match("^([^-]+)%-") or "?"
end

-- ERR_ strings with a prefix as Lua patterns (as matchErr does for ERR_AUCTION)
local function patternsFor(prefix)
  local t = {}
  for k, v in pairs(_G) do
    if type(k) == "string" and k:find(prefix) and type(v) == "string" then
      local p = v:gsub("[%^%$%(%)%.%[%]%*%+%-%?]", "%%%0"):gsub("%%[%d%$]*[sd]", ".+")
      t[k] = "^" .. p .. "$"
    end
  end
  return t
end
local function matchPatterns(t, msg)
  for k, p in pairs(t) do
    if msg:find(p) then return k end
  end
end

-- ### Money (FAL-288): GetMoney() and whether it is a secret value, at the moments a restriction or a load could hide it
local function moneyNow()
  local r = try(GetMoney)
  local m = r and r[1]
  return m, r and r.error
end

local function moneyEntry(kind, ...)
  local m, err = moneyNow()
  dayLog("money", kind, { args = pack(...), secret = secretMask(...), money = m, moneySecret = isSecret(m), err = err })
end

local function delta(a, b)
  if type(a) == "number" and type(b) == "number" and not isSecret(a) and not isSecret(b) then return b - a end
end

-- GOSSIP_CONFIRM / CONFIRM_TALENT_WIPE open a watch: PLAYER_MONEY within WATCH_SECS logs the money after, and the
-- watch ends with one more entry, so a purchase the player accepts a few seconds later is still caught.
local WATCH_SECS = 120
local watch -- { label, before, gt }
local function startWatch(label)
  local m = moneyNow()
  local w = { label = label, before = m, gt = now() }
  watch = w
  if C_Timer and C_Timer.After then
    C_Timer.After(WATCH_SECS, function()
      if watch ~= w then return end
      watch = nil
      local after = moneyNow()
      dayLog("money", "money_watch_end", { label = label, before = w.before, after = after, delta = delta(w.before, after) })
    end)
  end
end

-- every event that could be a dual-spec or respec purchase: whichever exist on this client are listed by /ahlprobe events
local DUAL_EVENTS = { "GOSSIP_CONFIRM", "GOSSIP_CONFIRM_CANCEL", "ACTIVE_TALENT_GROUP_CHANGED", "PLAYER_TALENT_UPDATE",
  "CHARACTER_POINTS_CHANGED", "LEARNED_SPELL_IN_TAB", "LEARNED_SPELL_IN_SKILL_LINE", "TALENTS_INVOLUNTARILY_RESET",
  "ACTIVE_PLAYER_SPECIALIZATION_CHANGED", "CONFIRM_TALENT_WIPE" }

local function onDual(e, ...)
  local m, err = moneyNow()
  dayLog("money", e, { args = pack(...), secret = secretMask(...), moneyBefore = watch and watch.before or m,
    money = m, moneySecret = isSecret(m), watch = watch and watch.label, err = err })
  if e == "GOSSIP_CONFIRM" or e == "CONFIRM_TALENT_WIPE" then startWatch(e) end
end
for _, e in ipairs(DUAL_EVENTS) do H[e] = onDual end

H.PLAYER_MONEY = function()
  if not watch then return end
  local after = moneyNow()
  dayLog("money", "money_watch_change", { label = watch.label, before = watch.before, after = after,
    delta = delta(watch.before, after), afterSecret = isSecret(after), secs = r3(now() - watch.gt) })
end
for _, e in ipairs({ "ADDON_RESTRICTION_STATE_CHANGED", "LOADING_SCREEN_ENABLED", "LOADING_SCREEN_DISABLED",
  "PLAYER_ENTERING_WORLD" }) do H[e] = moneyEntry end

-- ### Trade (FAL-284): TRADE_SHOW .. TRADE_CLOSED
local tradeOpen, tradeClosedAt, tradePostN = false, nil, 0
local tradeMsgs

local function tradeDump()
  local d = {
    target7 = try(GetTradeTargetItemInfo, 7), player7 = try(GetTradePlayerItemInfo, 7), -- every return, enchant field included
    targetLink7 = try(GetTradeTargetItemLink, 7), playerLink7 = try(GetTradePlayerItemLink, 7),
    playerMoney = try(GetPlayerTradeMoney), targetMoney = try(GetTargetTradeMoney),
  }
  local pc, tc = 0, 0
  for i = 1, 6 do
    if first(GetTradePlayerItemInfo, i) then pc = pc + 1 end
    if first(GetTradeTargetItemInfo, i) then tc = tc + 1 end
  end
  d.playerItems1to6, d.targetItems1to6 = pc, tc
  return d
end

local function onTrade(e, ...)
  local gt = now()
  if e == "TRADE_SHOW" then
    tradeOpen, tradeClosedAt, tradePostN = true, nil, 0
    local pre = ringRecent(60, gt, 10)
    dayLog("trade", "trade_precast", { window = 60, n = #pre, casts = pre })
  end
  local d = { event = e, partner = presence(first(UnitName, "npc")) }
  if e ~= "TRADE_REQUEST" then -- its argument is the other player's name: never saved
    d.args, d.secret = pack(...), secretMask(...)
  end
  if tradeOpen then
    local s = tradeDump()
    for k, v in pairs(s) do d[k] = v end
  end
  dayLog("trade", e, d)
  if e == "TRADE_CLOSED" then
    tradeOpen, tradeClosedAt = false, gt
  end
end
for _, e in ipairs({ "TRADE_REQUEST", "TRADE_REQUEST_CANCEL", "TRADE_SHOW", "TRADE_CLOSED", "TRADE_UPDATE",
  "TRADE_ACCEPT_UPDATE", "TRADE_MONEY_CHANGED", "TRADE_PLAYER_ITEM_CHANGED", "TRADE_TARGET_ITEM_CHANGED",
  "TRADE_POTENTIAL_BIND_ENCHANT", "TRADE_POTENTIAL_REMOVE_TRANSMOG", "PLAYER_TRADE_MONEY" }) do H[e] = onTrade end

-- ERR_TRADE_COMPLETE / ERR_TRADE_CANCELLED ...: the key only
H.UI_INFO_MESSAGE = function(_, ...)
  local msg = select(2, ...)
  if type(msg) ~= "string" or isSecret(msg) then return end
  tradeMsgs = tradeMsgs or patternsFor("^ERR_TRADE")
  local key = matchPatterns(tradeMsgs, msg)
  if key then dayLog("trade", "trade_message", { key = key, open = tradeOpen }) end
end

-- how the target argument of UNIT_SPELLCAST_SENT looks, without saving a name
local function castTargetKind(target)
  if isSecret(target) then return "secret" end
  if type(target) ~= "string" or target == "" then return "none" end
  local npc = first(UnitName, "npc")
  if type(npc) == "string" and not isSecret(npc) and npc == target then return "partner" end
  local t7, p7 = first(GetTradeTargetItemInfo, 7), first(GetTradePlayerItemInfo, 7)
  if type(t7) == "string" and not isSecret(t7) and t7 == target then return "target-slot7-item" end
  if type(p7) == "string" and not isSecret(p7) and p7 == target then return "player-slot7-item" end
  return "other"
end

-- ### Loot (FAL-289): what produced this loot window
local function lootCtx(e, ...)
  local gt = now()
  local d = { event = e, args = pack(...), secret = secretMask(...) }
  local recent = ringRecent(5, gt, 4)
  d.lastCast = recent[1] -- last SUCCEEDED within 5 s, nil when there was none
  d.recent = recent
  if lastGather and gt - lastGather.gt <= 120 then
    d.gather = { spellID = lastGather.id, name = lastGather.name, event = lastGather.event, ago = r3(gt - lastGather.gt) }
  end
  d.fishing = first(IsFishingLoot)
  local n = first(GetNumLootItems) or 0
  d.slotCount = n
  local seen, slots, distinct, shared = {}, {}, 0, 0
  for i = 1, math.min(type(n) == "number" and n or 0, 40) do
    local r = try(GetLootSourceInfo, i)
    local row = {}
    if r and r.n then
      for j = 1, r.n, 2 do
        local g = r[j]
        local one = { kind = guidKind(g), qty = r[j + 1] }
        if type(g) == "string" and not isSecret(g) then
          if SAFE_GUID[one.kind] then one.guid = g end
          if one.kind == "Creature" or one.kind == "Vehicle" then one.npcID = g:match("^%a+%-%d+%-%d+%-%d+%-%d+%-(%d+)%-") end
          local c = (seen[g] or 0) + 1
          seen[g] = c
          if c == 1 then distinct = distinct + 1 elseif c == 2 then shared = shared + 1 end
        end
        row[#row + 1] = one
      end
    else
      row = r
    end
    slots[i] = row
  end
  d.sources = slots
  d.distinctGuids, d.sharedGuids = distinct, shared -- sharedGuids: guids that more than one slot names
  local tg = first(UnitGUID, "target")
  d.targetGuidKind = tg and guidKind(tg) or "none"
  d.targetDead = first(UnitIsDead, "target")
  d.zone, d.subZone = first(GetZoneText), first(GetSubZoneText)
  d.mapID = first(C_Map and C_Map.GetBestMapForUnit, "player")
  dayLog("loot", "loot_ctx", d)
end
H.LOOT_READY = lootCtx

-- ### Own auction signals (FAL-297): the order of signals for one sale, read off the gt of each entry
local ownedPrev, ownedPrevGt -- [auctionID] = { status, left, itemID }
local function ownedSnapshot()
  local AH = C_AuctionHouse
  if not (AH and AH.GetNumOwnedAuctions and AH.GetOwnedAuctionInfo) then return nil end
  local ok, n = pcall(AH.GetNumOwnedAuctions)
  if not ok or type(n) ~= "number" then return nil end
  local snap = {}
  for i = 1, n do
    local ok2, info = pcall(AH.GetOwnedAuctionInfo, i)
    if ok2 and type(info) == "table" and info.auctionID then
      snap[info.auctionID] = { status = info.status, left = info.timeLeftSeconds,
        itemID = type(info.itemKey) == "table" and info.itemKey.itemID or nil }
    end
  end
  return snap, n
end

local function countOf(t) local c = 0; for _ in pairs(t) do c = c + 1 end; return c end

local function saleLog(kind, d)
  d.newMail = first(HasNewMail)
  dayLog("sale", kind, d)
end

H.OWNED_AUCTIONS_UPDATED = function()
  local snap, n = ownedSnapshot()
  if not snap then saleLog("OWNED_AUCTIONS_UPDATED", { err = "no snapshot" }); return end
  local gt = now()
  local d = { n = n, prevN = ownedPrev and countOf(ownedPrev), sinceSnapshot = ownedPrevGt and r3(gt - ownedPrevGt) }
  if ownedPrev then
    local gone, added, flipped = {}, {}, {}
    for id, o in pairs(ownedPrev) do
      local s = snap[id]
      if not s then
        if #gone < 20 then gone[#gone + 1] = { id = id, status = o.status, left = o.left, itemID = o.itemID } end
      elseif s.status ~= o.status and #flipped < 20 then
        flipped[#flipped + 1] = { id = id, from = o.status, to = s.status, left = s.left }
      end
    end
    for id, s in pairs(snap) do
      if not ownedPrev[id] and #added < 20 then added[#added + 1] = { id = id, status = s.status, left = s.left } end
    end
    d.vanished, d.added, d.statusChanged = gone, added, flipped
  else
    d.baseline = true
  end
  ownedPrev, ownedPrevGt = snap, gt
  saleLog("OWNED_AUCTIONS_UPDATED", d)
end

-- every AUCTION_* event the client has, minus the scan and search noise Auctionator causes
local SALE_EVENTS = { "AUCTION_HOUSE_AUCTIONS_EXPIRED", "AUCTION_HOUSE_AUCTION_CREATED", "AUCTION_CANCELED",
  "AUCTION_HOUSE_NEW_BID_RECEIVED", "AUCTION_HOUSE_SHOW_NOTIFICATION", "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION",
  "AUCTION_HOUSE_PURCHASE_COMPLETED", "AUCTION_MULTISELL_START", "AUCTION_MULTISELL_UPDATE", "AUCTION_MULTISELL_FAILURE",
  "AUCTION_OWNED_LIST_UPDATE", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "AUCTION_HOUSE_DISABLED" }
local SALE_SKIP = { "RESULTS", "REPLICATE", "THROTTLED", "BROWSE", "SEARCH", "FAVORITE", "ITEM_LIST", "SORT", "PRICE", "BIDDER" }
local discovered = "none" -- which C_EventUtils function listed the client's events
do
  local C = C_EventUtils
  local fn = C and (C.GetAllSystemEvents or C.GetAllEvents)
  discovered = fn and (C.GetAllSystemEvents and "GetAllSystemEvents" or "GetAllEvents") or "none"
  local r = try(fn)
  local list = r and r[1]
  if type(list) == "table" then
    for _, name in ipairs(list) do
      if type(name) == "string" and name:find("^AUCTION_") then
        local skip = false
        for _, s in ipairs(SALE_SKIP) do if name:find(s, 1, true) then skip = true end end
        if not skip then SALE_EVENTS[#SALE_EVENTS + 1] = name end
      end
    end
  end
end
local function onAuction(e, ...)
  saleLog(e, { args = pack(...), secret = secretMask(...) })
end
for _, e in ipairs(SALE_EVENTS) do
  if not H[e] then H[e] = onAuction end
end

H.CHAT_MSG_SYSTEM = function(_, ...)
  local msg = ...
  if isSecret(msg) then
    dayLog("sys", "system_msg", { secret = true })
  elseif type(msg) == "string" then
    local key = matchErr(msg)
    if key then
      saleLog("system_msg", { key = key, secret = false })
    elseif msg:lower():find("auction", 1, true) then
      saleLog("system_msg", { key = false, auctionish = true, secret = false })
    end
  end
end

local function mailEntry(e, ...)
  local inbox = try(GetInboxNumItems)
  saleLog(e, { args = pack(...), inbox = inbox })
end
for _, e in ipairs({ "MAIL_INBOX_UPDATE", "UPDATE_PENDING_MAIL", "MAIL_SHOW", "MAIL_CLOSED" }) do H[e] = mailEntry end

-- ### The Disenchant button (FAL-291): a visible secure button the player clicks himself. Its action is the Disenchant
-- spell with the item as the spell's target (type "spell" plus target-bag / target-slot), never a macro with /use, so a
-- failed cast cannot equip the item. It acts only out of combat: blanked on PLAYER_REGEN_DISABLED, hidden for the fight by
-- a visibility state driver, armed again on PLAYER_REGEN_ENABLED. Attributes set in PreClick apply to the click under
-- way, so a click on a stale slot is blanked: the label moves to the new pick and only the next press acts on it.
local DE_SPELL_ID = 13262
local DE_SKIP_LOC = { INVTYPE_BAG = true, INVTYPE_QUIVER = true, INVTYPE_AMMO = true, INVTYPE_TABARD = true,
  INVTYPE_BODY = true, INVTYPE_RELIC = true, INVTYPE_NON_EQUIP_IGNORE = true }
local DE_QUALITY = { [2] = "Uncommon", [3] = "Rare", [4] = "Epic" }
local deBtn, deTarget, deRec, deClickGt, deNeedsRetarget
local deOn = false -- the button is in use (denext without off)
local deEpic = false -- /ahlprobe denext epic: epics may be picked too
local deHold = false -- a click was blanked: PostClick arms the new pick for the next press
local deSkipUp = false -- the press that was blanked on its down click is also blanked on its release

local function isDE(spellID, name) return spellID == DE_SPELL_ID or name == "Disenchant" end

local function isKept(itemID)
  local k = AHLEDGER_DB and AHLEDGER_DB.kept
  return type(k) == "table" and k[itemID] ~= nil
end

-- the lowest-quality uncommon..rare armor or weapon in the bags (epic only with /ahlprobe denext epic; bound items can be
-- disenchanted too; items the Ledger marks Kept are never picked), or nil; and what was skipped
local function deFind()
  local CC = C_Container
  local best
  local skipped = { kept = 0, epic = 0 }
  for b = 0, 5 do
    local n = (CC and CC.GetContainerNumSlots and CC.GetContainerNumSlots(b))
      or (GetContainerNumSlots and GetContainerNumSlots(b)) or 0
    for s = 1, n do
      local info = CC and CC.GetContainerItemInfo and CC.GetContainerItemInfo(b, s)
      local q = type(info) == "table" and info.quality
      if type(q) == "number" and q >= 2 and q <= 4 and info.itemID and not info.isLocked and (not best or q < best.quality) then
        local r = try((C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant, info.itemID)
        local loc, class = r and r[4], r and r[6] -- itemID, type, subType, equipLoc, icon, classID, subClassID
        if (class == 2 or class == 4) and type(loc) == "string" and loc ~= "" and not DE_SKIP_LOC[loc] then
          if isKept(info.itemID) then
            skipped.kept = skipped.kept + 1
          elseif q == 4 and not deEpic then
            skipped.epic = skipped.epic + 1
          else
            best = { bag = b, slot = s, itemID = info.itemID, link = info.hyperlink, count = info.stackCount,
              quality = q, bound = info.isBound and true or false, equipLoc = loc }
          end
        end
      end
    end
  end
  return best, skipped
end

-- never called in combat
local function deBlank()
  deBtn:SetAttribute("type", nil)
  deBtn:SetAttribute("spell", nil)
  deBtn:SetAttribute("target-bag", nil)
  deBtn:SetAttribute("target-slot", nil)
end

local function deArm(t)
  deBtn:SetAttribute("type", "spell")
  deBtn:SetAttribute("spell", spellName(DE_SPELL_ID) or DE_SPELL_ID)
  deBtn:SetAttribute("target-bag", t.bag)
  deBtn:SetAttribute("target-slot", t.slot)
end

local function deLabel(t, skipped)
  if t then
    return "Disenchant: " .. (t.link or t.itemID) .. " (" .. (DE_QUALITY[t.quality] or t.quality) .. ", "
      .. (t.bound and "bound" or "not bound") .. ")"
  end
  local why = "nothing to disenchant"
  if skipped and skipped.epic > 0 then why = why .. " (epics: /ahlprobe denext epic)" end
  if skipped and skipped.kept > 0 then why = why .. " (" .. skipped.kept .. " kept)" end
  return "Disenchant: " .. why
end

-- Picks the next item and writes it on the label. With `hold` the button stays blank (PostClick arms it).
local function deRetarget(why, hold)
  if not deBtn then return end
  if InCombatLockdown() then
    deNeedsRetarget = true
    dayLog("de", "de_retarget_deferred", { why = why })
    return
  end
  deNeedsRetarget = false
  local t, skipped = deFind()
  deTarget = t
  deBtn.label:SetText(deLabel(t, skipped))
  if t and not hold then deArm(t) else deBlank() end
  dayLog("de", "de_target", { why = why, target = t, skipped = skipped, armed = t ~= nil and not hold })
end

local function deResult(rec)
  local t = rec.target
  local delta2 = bagDiff(rec.before, bagCounts())
  local info = t and C_Container and C_Container.GetContainerItemInfo and C_Container.GetContainerItemInfo(t.bag, t.slot)
  dayLog("de", "de_result", { itemID = t and t.itemID, consumed = t and (delta2[tostring(t.itemID)] or 0) < 0 or nil,
    slotNow = type(info) == "table" and info.itemID or "empty", delta = delta2 })
end

local function deCreate()
  local b = CreateFrame("Button", "FALProbeDEButton", UIParent, "SecureActionButtonTemplate")
  b:SetSize(340, 44)
  b:SetPoint("CENTER", UIParent, "CENTER", 0, -160)
  b:SetFrameStrata("DIALOG")
  b:RegisterForClicks("AnyDown", "AnyUp")
  local bg = b:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0, 0, 0, 0.8)
  b.label = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  b.label:SetPoint("CENTER")
  b.label:SetWidth(330)
  b:SetScript("PreClick", function(_, button, down)
    local combat = InCombatLockdown()
    local stale, blanked
    if combat then
      -- attributes cannot change now; the button was blanked before the fight and is hidden during it
      blanked = not deBtn:GetAttribute("type")
    else
      if down then deSkipUp = false end
      if deSkipUp then
        -- the release of a press that was already blanked on its down click
        deSkipUp, blanked = false, true
      elseif deTarget then
        local info = C_Container and C_Container.GetContainerItemInfo and C_Container.GetContainerItemInfo(deTarget.bag, deTarget.slot)
        if not (type(info) == "table" and info.itemID == deTarget.itemID and info.hyperlink == deTarget.link) then
          stale, blanked = true, true
          if down then deSkipUp = true end
        end
      else
        blanked = true
      end
      if blanked then
        -- this click does nothing; the new pick is shown now and armed after the click, for the next press
        deHold = true
        if stale then deRetarget("stale_preclick", true) else deBlank() end
      end
    end
    if not blanked and (not deRec or now() - deRec.gt > 3) then deRec = { gt = now(), target = deTarget, before = bagCounts() } end
    dayLog("de", "de_preclick", { button = button, down = down, combat = combat, stale = stale, blanked = blanked, target = deTarget })
  end)
  b:SetScript("PostClick", function(_, button, down)
    deClickGt = now()
    if deHold and not InCombatLockdown() then
      deHold = false
      if deTarget then deArm(deTarget) end
    end
    dayLog("de", "de_postclick", { button = button, down = down, combat = InCombatLockdown(), armed = deBtn:GetAttribute("type") })
  end)
  b:SetScript("OnEnter", function(self)
    if not (GameTooltip and deTarget) then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    if not pcall(GameTooltip.SetBagItem, GameTooltip, deTarget.bag, deTarget.slot) and deTarget.link then
      pcall(GameTooltip.SetHyperlink, GameTooltip, deTarget.link)
    end
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  return b
end

-- /ahlprobe denext | denext epic | denext off
local function deCmd(arg)
  if InCombatLockdown() then print("AHLP: leave combat first, then /ahlprobe denext" .. (arg ~= "" and (" " .. arg) or "")); return end
  if arg == "off" then
    deOn = false
    if deBtn then
      if UnregisterStateDriver then pcall(UnregisterStateDriver, deBtn, "visibility") end
      deBlank()
      deBtn:Hide()
    end
    dayLog("de", "de_off", {})
    print("AHLP: Disenchant button hidden")
    return
  end
  local known = first(IsPlayerSpell or IsSpellKnown, DE_SPELL_ID)
  if known == false then
    dayLog("de", "de_unavailable", { err = "Disenchant not known" })
    print("AHLP: Disenchant is not known by this character")
    return
  end
  deEpic = arg == "epic"
  deBtn = deBtn or deCreate()
  deOn = true
  deBtn:Show()
  local driver = type(RegisterStateDriver) == "function" and pcall(RegisterStateDriver, deBtn, "visibility", "[combat] hide; show")
  deHold, deSkipUp = false, false
  deRetarget("command")
  dayLog("de", "de_on", { epic = deEpic, hiddenInCombat = driver or false })
  print(deTarget and "AHLP: click the Disenchant button yourself (nothing is cast until you click it)"
    or "AHLP: no disenchantable item in the bags (uncommon or rare armor or weapon; epics need /ahlprobe denext epic)")
end

H.BAG_UPDATE_DELAYED = function() if deBtn and deOn and deNeedsRetarget then deRetarget("bags") end end
H.LOOT_CLOSED = H.BAG_UPDATE_DELAYED
-- Entering combat: PLAYER_REGEN_DISABLED fires just before the lockdown, so the action is blanked there (attributes of a
-- secure frame cannot change in combat); the visibility driver also hides the button for the whole fight. Back out of
-- combat the button is armed again with a fresh pick.
H.PLAYER_REGEN_DISABLED = function()
  if not (deBtn and deOn) then return end
  local ok = pcall(deBlank)
  dayLog("de", "de_combat_blank", { ok = ok, lockdown = InCombatLockdown(), typeNow = deBtn:GetAttribute("type") })
end
H.PLAYER_REGEN_ENABLED = function() if deBtn and deOn then deRetarget("regen_enabled") end end
H.LOOT_OPENED = function(e, ...)
  lootCtx(e, ...)
  if deBtn and deClickGt and now() - deClickGt < 30 then
    dayLog("de", "de_loot_opened", { secsSinceClick = r3(now() - deClickGt), slots = first(GetNumLootItems) })
  end
end
H.UI_ERROR_MESSAGE = function(_, ...)
  if deBtn and deClickGt and now() - deClickGt < 5 then
    dayLog("de", "de_error", { args = pack(...), secret = secretMask(...) })
  end
end
H.ADDON_ACTION_BLOCKED = function(e, ...)
  if deBtn then dayLog("de", "de_" .. e, { args = pack(...), secret = secretMask(...) }) end
end
H.ADDON_ACTION_FORBIDDEN = H.ADDON_ACTION_BLOCKED

-- ### Player casts: the ring for the loot and trade context, gathering casts, trade-time casts, the Disenchant cast
local function onSpell(e, ...)
  local spellID, target
  if e == "UNIT_SPELLCAST_SENT" then
    target, spellID = select(2, ...), select(4, ...)
  else
    spellID = select(3, ...)
  end
  if type(spellID) ~= "number" or isSecret(spellID) then return end
  local gt = now()
  local name = spellName(spellID)
  if e == "UNIT_SPELLCAST_SUCCEEDED" then
    ring[#ring + 1] = { id = spellID, gt = gt }
    if #ring > 40 then table.remove(ring, 1) end
  end
  if name and GATHER[name] and GATHER_EVENTS[e] then
    lastGather = { id = spellID, name = name, event = e, gt = gt }
    dayLog("loot", "gather_cast", { event = e, spellID = spellID, name = name })
  end
  if tradeOpen then
    if e == "UNIT_SPELLCAST_SENT" or e == "UNIT_SPELLCAST_SUCCEEDED" then
      dayLog("trade", "trade_cast", { event = e, spellID = spellID, name = name, portal = portalish(name),
        target = e == "UNIT_SPELLCAST_SENT" and castTargetKind(target) or nil })
    end
  elseif tradeClosedAt and e == "UNIT_SPELLCAST_SUCCEEDED" then
    local ago = gt - tradeClosedAt
    if ago > 60 then
      tradeClosedAt = nil
    elseif tradePostN < 10 then
      tradePostN = tradePostN + 1
      dayLog("trade", "trade_postcast", { spellID = spellID, name = name, portal = portalish(name), after = r3(ago) })
    end
  end
  if deBtn and isDE(spellID, name) then
    dayLog("de", "de_cast", { event = e, spellID = spellID, args = pack(...), secret = secretMask(...),
      secsSinceClick = deClickGt and r3(gt - deClickGt) or nil })
    if e == "UNIT_SPELLCAST_SUCCEEDED" then
      deNeedsRetarget = true
      local rec = deRec
      deRec = nil
      if rec then
        if C_Timer and C_Timer.After then C_Timer.After(2, function() deResult(rec) end) else deResult(rec) end
      end
    end
  end
end
for _, e in ipairs({ "UNIT_SPELLCAST_SENT", "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_FAILED",
  "UNIT_SPELLCAST_FAILED_QUIET", "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_CHANNEL_START",
  "UNIT_SPELLCAST_CHANNEL_STOP" }) do
  H[e] = onSpell
  dayUnit[e] = true
end

-- ### Login rules (FAL-595): do the ruleset game rules read all false (Normal) for a moment at login, then the real
-- ruleset? The ledger would then key a character "First Surname-Normal" beside its "-PvP" key. From this file's load
-- until RULES_WATCH seconds after each PLAYER_ENTERING_WORLD the rules are read every RULES_STEP seconds and each change
-- is logged (category "rules", kind rules_read), plus one entry at this addon's ADDON_LOADED, PLAYER_LOGIN and each
-- PLAYER_ENTERING_WORLD. Reads before PLAYER_LOGIN wait for it (the save is not loaded yet) and carry their own GetTime
-- (readGt). No names: the realm string is saved only when it is a ruleset name, the player's name only as its shape. A
-- watch ends with rules_end: the realm of the ledger's saved key and how many names its gold store has on two rulesets.
local RULES_WATCH, RULES_STEP, RULES_EARLY_CAP = 20, 0.1, 40
DAY_SESSION_CAP.rules = 120
local RULESET_WORDS = { PvP = true, PvE = true, Normal = true, RP = true, RPPvP = true, ["RP-PvP"] = true,
  Hardcore = true, HC = true }
local rulesEarly = {} -- reads before PLAYER_LOGIN; nil once flushed
local rulesLast -- the last read's signature
local rulesUntil -- GetTime the watch ends; nil: until PLAYER_ENTERING_WORLD; false: over
local rulesTicking = false

-- true / false, or why there is no answer ("none", "error", "secret")
local function ruleRead(name)
  local id = type(Enum) == "table" and type(Enum.GameRule) == "table" and Enum.GameRule[name]
  if id == nil or not (type(C_GameRules) == "table" and type(C_GameRules.IsGameRuleActive) == "function") then return "none" end
  local ok, v = pcall(C_GameRules.IsGameRuleActive, id)
  if not ok then return "error" end
  if isSecret(v) then return "secret" end
  return v and true or false
end

-- "empty", "secret", then a realm: the ruleset name or "other"; a name: "full" (with a space) or "first"
local function shape(v, words)
  if isSecret(v) then return "secret" end
  if type(v) ~= "string" or v == "" then return "empty" end
  if words then return words[v] and v or "other" end
  return v:find(" ", 1, true) and "full" or "first"
end

local function rulesRead()
  local r = { pvp = ruleRead("PvPRuleset"), rp = ruleRead("RPRuleset"), hc = ruleRead("HardcoreRuleset"),
    realm = shape(first(GetRealmName), RULESET_WORDS), name = shape(first(UnitName, "player")) }
  -- the ruleset the ledger's Util.KnownRuleset takes from these rules (the realm string when none can be read)
  if type(r.pvp) == "boolean" or type(r.rp) == "boolean" or type(r.hc) == "boolean" then
    r.ruleset = r.pvp == true and r.rp == true and "RPPvP" or r.pvp == true and "PvP" or r.rp == true and "RP"
      or r.hc == true and "Hardcore" or "Normal"
  else
    r.ruleset = r.realm
  end
  return r, table.concat({ tostring(r.pvp), tostring(r.rp), tostring(r.hc), r.realm, r.name }, " ")
end

local function rulesLog(at, r, sig)
  if not r then r, sig = rulesRead() end
  rulesLast, r.at = sig, at
  if not rulesEarly then dayLog("rules", "rules_read", r); return end
  if #rulesEarly < RULES_EARLY_CAP then r.readGt = r3(now()); rulesEarly[#rulesEarly + 1] = r end
end

local function rulesEnd()
  local db = AHLEDGER_DB
  local gold = type(db) == "table" and type(db.gold) == "table" and db.gold or {}
  local names, split = {}, 0
  for k in pairs(gold) do
    local n, rs = string.match(tostring(k), "^(.-)%-([^%-]*)$")
    if n and RULESET_WORDS[rs] then
      local seen = names[n] -- nil, the first ruleset, or true once counted
      if seen == nil then names[n] = rs
      elseif seen ~= true and seen ~= rs then split, names[n] = split + 1, true end
    end
  end
  local last = type(db) == "table" and type(db.lastChar) == "string" and db.lastChar:match("%-([^%-]*)$")
  dayLog("rules", "rules_end", { ledgerRealm = shape(last, RULESET_WORDS), splitNames = split, keys = countOf(gold) })
end

local rulesTick
local function rulesSchedule()
  if rulesTicking or rulesUntil == false or not (C_Timer and C_Timer.After) then return end
  rulesTicking = true
  C_Timer.After(RULES_STEP, rulesTick)
end

rulesTick = function()
  rulesTicking = false
  if rulesUntil and now() >= rulesUntil then
    rulesUntil = false
    rulesEnd()
    return
  end
  local r, sig = rulesRead()
  if sig ~= rulesLast then rulesLog("change", r, sig) end
  rulesSchedule()
end

H.ADDON_LOADED = function(_, name) if name == ADDON then rulesLog("ADDON_LOADED") end end
H.PLAYER_ENTERING_WORLD = function(e, ...)
  moneyEntry(e, ...)
  rulesLog(e)
  rulesUntil = now() + RULES_WATCH
  rulesSchedule()
end
rulesLog("load")
rulesSchedule()

-- ### Login: which APIs exist, the mail flag poll, the popup names while a money watch is open
local lastNewMail
H.PLAYER_LOGIN = function()
  rulesLog("PLAYER_LOGIN")
  local early = rulesEarly
  rulesEarly = nil
  for _, r in ipairs(early or {}) do dayLog("rules", "rules_read", r) end
  local api = {}
  for _, n in ipairs({ "GetTradeTargetItemInfo", "GetTradePlayerItemInfo", "GetTradeTargetItemLink", "GetTradePlayerItemLink",
    "GetPlayerTradeMoney", "GetTargetTradeMoney", "IsFishingLoot", "GetLootSourceInfo", "HasNewMail", "GetInboxNumItems",
    "InCombatLockdown", "IsPlayerSpell", "IsSpellKnown", "GetItemInfoInstant", "StaticPopup_Show", "issecretvalue" }) do
    api[n] = type(_G[n])
  end
  api["C_Item.GetItemInfoInstant"] = type(C_Item and C_Item.GetItemInfoInstant)
  api["C_Container.GetContainerItemInfo"] = type(C_Container and C_Container.GetContainerItemInfo)
  api["C_Spell.GetSpellName"] = type(C_Spell and C_Spell.GetSpellName)
  api["C_Timer.NewTicker"] = type(C_Timer and C_Timer.NewTicker)
  local ev = {}
  for _, e in ipairs(SALE_EVENTS) do ev[#ev + 1] = e end
  table.sort(ev)
  dayLog("sale", "day_loaded", { api = api, eventList = discovered, saleEvents = ev, moneySecret = isSecret((moneyNow())) })
  if C_Timer and C_Timer.NewTicker and type(HasNewMail) == "function" then
    lastNewMail = first(HasNewMail)
    C_Timer.NewTicker(2, function()
      local v = first(HasNewMail)
      if v ~= lastNewMail then
        saleLog("hasnewmail_change", { from = lastNewMail, to = v })
        lastNewMail = v
      end
    end)
  end
  if type(StaticPopup_Show) == "function" and type(hooksecurefunc) == "function" then
    hooksecurefunc("StaticPopup_Show", function(which)
      if watch then dayLog("money", "popup", { which = type(which) == "string" and which or type(which), label = watch.label }) end
    end)
  end
end

df:SetScript("OnEvent", function(_, e, ...)
  local h = H[e]
  if not h then return end
  local ok, err = pcall(h, e, ...)
  if not ok and dayErrors < 20 then
    dayErrors = dayErrors + 1
    log("probe_error", { topic = "day", event = e, err = tostring(err) })
  end
end)
for e in pairs(H) do
  local ok
  if dayUnit[e] then
    ok = pcall(df.RegisterUnitEvent or df.RegisterEvent, df, e, "player")
  else
    ok = pcall(df.RegisterEvent, df, e)
  end
  events[e] = events[e] or ok
end

f:SetScript("OnEvent", function(_, e, ...)
  if e == "PLAYER_LOGIN" then
    db()
    busInit()
    hookPost("PostItem", "CalculateItemDeposit")
    hookPost("PostCommodity", "CalculateCommodityDeposit")
    hookCancel()
    hookCommodity()
    local missing, count = {}, 0
    for k, ok in pairs(events) do
      if ok then count = count + 1 else missing[#missing + 1] = k end
    end
    table.sort(missing)
    log("loaded", { events = count, unregistered = missing }, true)
    if db().chat then print("|cff66ccffAHLP:|r logging " .. count .. " events, /ahlprobe chat on|off") end
    return
  elseif e == "PLAYER_MONEY" then
    onMoney()
    return
  elseif e == "MAIL_SHOW" then
    mailDone = false
    return
  elseif e == "MAIL_INBOX_UPDATE" then
    mailAuto()
    return
  elseif e == "MAIL_CLOSED" then
    mailDone = false
    return
  elseif e == "CALENDAR_UPDATE_EVENT_LIST" then
    calendarRead("event")
    return
  elseif e == "CHAT_MSG_SYSTEM" then
    local msg = ...
    if isSecret(msg) then log("system_msg", { msg = "<secret>", secret = true }); return end
    if type(msg) == "string" then
      local key = matchErr(msg)
      if key or msg:find("[Aa]uction") or msg:find("buyer") then
        log("system_msg", { msg = msg, err = key })
      end
    end
    return
  end

  if e:find("^UNIT_SPELLCAST_") then
    -- profession casts flood the ring (FAL-282): logged only after /ahlprobe casts on
    if not db().casts then return end
    -- Profession casts only: SENT decides (and snapshots the bags); START and SUCCEEDED follow it.
    local spellID = spellOf(e, ...)
    if not spellID then return end
    if e == "UNIT_SPELLCAST_SENT" then
      if not isProfessionCast(spellID) then casts[spellID] = nil; return end
      castSent(spellID)
    elseif not casts[spellID] then
      return
    end
    log(e, { args = pack(...), secret = secretMask(...), spellID = spellID })
    if e == "UNIT_SPELLCAST_SUCCEEDED" then castDone(spellID) end
    return
  end

  local d = { args = pack(...), secret = secretMask(...) }
  if e == "OWNED_AUCTIONS_UPDATED" then
    pcall(function() d.owned = C_AuctionHouse.GetNumOwnedAuctions() end)
  elseif e == "GUILDBANK_UPDATE_MONEY" or e == "GUILDBANKFRAME_OPENED" then
    d.guildMoney = try(GetGuildBankMoney)
  end
  log(e, d)

  if e == "LOOT_OPENED" then
    lootProbe()
  elseif e == "AUCTION_HOUSE_SHOW" then
    ahShowProbe()
  elseif e == "OWNED_AUCTIONS_UPDATED" and lastPost and time() - lastPost.t < 15 then
    ownedProbe("after_post")
  elseif e == "COMMODITY_PURCHASE_SUCCEEDED" or e == "ITEM_PURCHASED" then
    track("purchase_" .. e)
  end
end)

-- Glyph widths for the headless layout check (FAL-192, playground/wow/render.lua). Measures every printable ASCII
-- glyph, the Latin-1 letters and signs (U+00A1..U+00FF: the Spanish text) and the symbols the addon draws with
-- FontString:GetStringWidth, in the font file the addon's fonts use, at the sizes they come in (the bases, and the base
-- size +-2 for the Settings > Look text sizes). Each glyph is measured as 20 repeats between two "[", so spaces count
-- and the width rounding is spread thin; a glyph that measures 0 (not in the font) is left out, so the layout check
-- keeps its estimate for it. Saved to FAL_PROBE.glyphs:
-- { font, build, sizes = {..}, em = { [size] = { [byte or "symbol"] = width in 1/1000 em } } }. Convert with
-- scripts/glyphs_from_probe.lua.
local GLYPH_SYMBOLS = { "\226\128\147", "\226\128\148", "\226\128\166", "\226\150\178", "\226\150\188", "\226\151\143",
  "\226\128\186", "\226\128\185", "\226\128\152", "\226\128\153", "\226\128\156", "\226\128\157", "\226\137\165",
  "\226\137\164", "\226\134\146", "\226\134\144", "\226\137\136", "\226\132\150" } -- – — … ▲ ▼ ● › ‹ ‘ ’ “ ” ≥ ≤ → ← ≈ №
for b = 0xA1, 0xBF do if b ~= 0xAD then GLYPH_SYMBOLS[#GLYPH_SYMBOLS + 1] = "\194" .. string.char(b) end end -- ¡..¿, no soft hyphen
for b = 0x80, 0xBF do GLYPH_SYMBOLS[#GLYPH_SYMBOLS + 1] = "\195" .. string.char(b) end -- À..ÿ
local GLYPH_BASES = { "GameFontHighlight", "GameFontHighlightSmall", "GameFontNormalSmall", "GameFontHighlightHuge",
  "GameFontHighlightLarge", "GameFontNormalLarge", "GameFontNormal", "GameFontDisable", "GameFontDisableSmall" }
local function glyphProbe()
  local base = _G.GameFontHighlight
  if not (base and base.GetFont and CreateFrame) then print("AHLP: no GameFontHighlight"); return end
  local path = base:GetFont()
  local seen, sizes = {}, {}
  local function add(sz) if sz and sz >= 8 and not seen[sz] then seen[sz] = true; sizes[#sizes + 1] = sz end end
  for _, n in ipairs(GLYPH_BASES) do
    local f = _G[n]
    local sz = f and f.GetFont and select(2, f:GetFont()) -- not `local _, sz = f and ... f:GetFont()`: `and` keeps one value
    if sz then add(sz); if n == "GameFontHighlight" or n == "GameFontHighlightSmall" then add(sz - 2); add(sz + 2) end end
  end
  table.sort(sizes)
  local host = CreateFrame("Frame"); host:Hide()
  local fs = host:CreateFontString(nil, "OVERLAY")
  local REP = 20
  local em = {}
  for _, size in ipairs(sizes) do
    if fs:SetFont(path, size, "") == false then log("glyphs_error", { err = "SetFont failed", path = path, size = size }); return end
    local function width(str) fs:SetText(str); return fs:GetStringWidth() end
    local bars = width("[[") -- "|" is the escape character, so the bookends are a plain glyph
    local row = {}
    local function measure(key, ch)
      local unit = ch == "|" and "||" or ch -- "||" draws one bar
      local w = (width("[" .. unit:rep(REP) .. "[") - bars) / REP
      if w > 0 then row[key] = math.floor(w / size * 1000 * 10 + 0.5) / 10 end
    end
    for b = 32, 126 do measure(b, string.char(b)) end
    for _, ch in ipairs(GLYPH_SYMBOLS) do measure(ch, ch) end
    em[size] = row
  end
  local _, _, _, toc = GetBuildInfo()
  local d = db()
  d.glyphs = { font = path, build = toc, sizes = sizes, em = em }
  log("glyphs", { font = path, sizes = sizes }, true)
  print("AHLP: glyph widths saved (" .. #sizes .. " sizes, font " .. tostring(path) .. "). /reload, then convert the file.")
end

local topics = {
  api = function() apiProbe(); typesProbe() end,
  mail = mailProbe,
  owned = function() ownedProbe("manual") end,
  zone = zoneProbe,
  rules = rulesProbe,
  guildbank = guildBankProbe,
  loot = lootProbe,
  played = function() if RequestTimePlayed then RequestTimePlayed() else print("AHLP: no RequestTimePlayed") end end,
  tradeskill = tradeskillProbe,
  calendar = calendarProbe,
  glyphs = glyphProbe,
}
ns.topics = topics -- UIWatch.lua adds "ui"
-- Commands with free arguments, in the files after this one: ns.commands[name] = function(rest), rest = the text after
-- the name as typed (an item link keeps its case and spaces). AuctionMaster.lua adds "am", Suffix.lua "suffix".
ns.commands = {}
ns.db = db
local ALL = { "api", "rules", "zone", "guildbank", "owned", "mail", "calendar" }

local function runTopic(t)
  dumpFor(db(), t, true)
  local ok, err = pcall(topics[t])
  if not ok then log("probe_error", { topic = t, err = tostring(err) }) end
end

SLASH_AHLPROBE1 = "/ahlprobe"
SlashCmdList.AHLPROBE = function(msg)
  local cmd, arg = (msg or ""):lower():match("^%s*(%S*)%s*(%S*)")
  if cmd == "all" then
    for _, t in ipairs(ALL) do runTopic(t) end
  elseif topics[cmd] then
    runTopic(cmd)
  elseif ns.commands[cmd] then
    local ok, err = pcall(ns.commands[cmd], (msg or ""):match("^%s*%S*%s*(.-)%s*$"))
    if not ok then log("probe_error", { topic = cmd, err = tostring(err) }); print("AHLP: " .. cmd .. " failed: " .. tostring(err)) end
  elseif cmd == "chat" then
    if arg == "on" or arg == "off" then
      db().chat = arg == "on"
      print("AHLP: chat echo " .. arg)
    else
      print("AHLP: chat echo is " .. (db().chat and "on" or "off") .. " (/ahlprobe chat on|off)")
    end
  elseif cmd == "events" then
    local on, off = {}, {}
    for k, ok in pairs(events) do
      local list = ok and on or off
      list[#list + 1] = k
    end
    table.sort(on); table.sort(off)
    print("AHLP registered: " .. table.concat(on, " "))
    print("AHLP not available: " .. table.concat(off, " "))
  elseif cmd == "scan" then
    scanCmd(arg)
  elseif cmd == "dump" then
    local p = db()
    local names = {}
    for topic in pairs(p.dumps or {}) do names[#names + 1] = topic end
    table.sort(names)
    for _, topic in ipairs(names) do
      local d = p.dumps[topic]
      print("AHLP dump " .. topic .. " (" .. date("%H:%M:%S", d.t) .. ", " .. #d.lines .. " lines)")
      for i = math.max(1, #d.lines - 19), #d.lines do
        local e = d.lines[i]
        print(i, date("%H:%M:%S", e.t), e.kind, short(e.data))
      end
    end
    local l = p.log
    print("AHLP log (" .. #l .. " entries)")
    for i = math.max(1, #l - 19), #l do
      print(i, date("%H:%M:%S", l[i].t), l[i].kind, short(l[i].data))
    end
  elseif cmd == "casts" then
    if arg == "on" or arg == "off" then
      db().casts = arg == "on"
      print("AHLP: profession cast logging " .. arg)
    else
      print("AHLP: profession cast logging is " .. (db().casts and "on" or "off") .. " (/ahlprobe casts on|off)")
    end
  elseif cmd == "denext" then
    deCmd(arg)
  elseif cmd == "day" then
    local l = db().day or {}
    for i = math.max(1, #l - 19), #l do
      print(i, date("%H:%M:%S", l[i].t), l[i].gt, l[i].kind, short(l[i].data))
    end
  elseif cmd == "clear" then
    db().log = {}
    db().day = {}
    db().dumps = {}
    print("AHLP: log cleared")
  else
    print("/ahlprobe all | api | rules | zone | guildbank | owned | mail | loot | played | tradeskill | calendar | glyphs | ui | scan [read|config] | denext [off|epic] | am [tabs|panels|bags|posts|watch on|off] | suffix <itemID or link> | day | events | dump | clear | chat on|off | casts on|off")
  end
end
