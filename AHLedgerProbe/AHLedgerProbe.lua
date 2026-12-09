-- AHLedgerProbe: one-off probes. Everything goes to AHLEDGER_PROBE.log; chat echo only with /ahlprobe chat on.
local ADDON, ns = ...
local f = CreateFrame("Frame")

local LOG_CAP = 2000 -- newest entries kept in SavedVariables
local trimmed = false

local function db()
  local loaded = AHLEDGER_PROBE ~= nil
  AHLEDGER_PROBE = AHLEDGER_PROBE or {}
  local p = AHLEDGER_PROBE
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

local function log(kind, data, nochat)
  local p = db()
  local l = p.log
  l[#l + 1] = { t = time(), kind = kind, data = clean(data) }
  if #l > LOG_CAP then table.remove(l, 1) end
  if p.chat and not nochat then print("|cff66ccffAHLP|r " .. kind .. ": " .. short(l[#l].data)) end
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

-- Mastercraft: loaded?, folder name, globals, MastercraftDB layout.
local function layout(t, depth)
  local o, n = {}, 0
  for k, v in pairs(t) do
    n = n + 1
    if n > 25 then o["..."] = "more"; break end
    if type(v) == "table" and depth > 1 then o[tostring(k)] = layout(v, depth - 1) else o[tostring(k)] = type(v) end
  end
  return o
end

local function mastercraftProbe()
  local r = { folders = {}, globals = {} }
  local AO = C_AddOns
  local getInfo = (AO and AO.GetAddOnInfo) or GetAddOnInfo
  local isLoaded = (AO and AO.IsAddOnLoaded) or IsAddOnLoaded
  local meta = (AO and AO.GetAddOnMetadata) or GetAddOnMetadata
  local num = (AO and AO.GetNumAddOns and AO.GetNumAddOns()) or (GetNumAddOns and GetNumAddOns()) or 0
  r.addonsScanned = num
  for i = 1, num do
    local info = try(getInfo, i)
    local name = info and info[1]
    if type(name) == "table" then name = name.name end
    if type(name) == "string" and name:lower():find("mastercraft") then
      local loaded = try(isLoaded, name)
      local sv = try(meta, name, "SavedVariables")
      local ver = try(meta, name, "Version")
      r.folders[#r.folders + 1] = { name = name, loaded = loaded and loaded[1], savedVariables = sv and sv[1],
        version = ver and ver[1] }
    end
  end
  for k, v in pairs(_G) do
    if type(k) == "string" and k:lower():find("^mastercraft") then r.globals[k] = type(v) end
  end
  if type(MastercraftDB) == "table" then r.dbKeys = layout(MastercraftDB, 2) else r.dbKeys = type(MastercraftDB) end
  log("mastercraft", r)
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
-- calls ReplicateItems or SendBrowseQuery. Runs go to AHLEDGER_PROBE.scan (newest SCAN_CAP), apart from the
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
-- glyph and the symbols the addon draws with FontString:GetStringWidth, in the font file the addon's fonts use, at the
-- sizes they come in (the bases, and the base size +-2 for the Settings > Look text sizes). Each glyph is measured as
-- 20 repeats between two "[", so spaces count and the width rounding is spread thin. Saved to AHLEDGER_PROBE.glyphs:
-- { font, build, sizes = {..}, em = { [size] = { [byte or "symbol"] = width in 1/1000 em } } }. Convert with
-- scripts/glyphs_from_probe.lua.
local GLYPH_SYMBOLS = { "\194\183", "\226\128\147", "\226\128\148", "\226\128\166", "\195\151", "\226\150\178",
  "\226\150\188", "\226\151\143", "\226\128\186", "\226\128\153", "\226\137\165", "\226\137\164",
  "\226\134\146", "\226\137\136" } -- · – — … × ▲ ▼ ● › ’ ≥ ≤ → ≈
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
    local _, sz = f and f.GetFont and f:GetFont()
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
      row[key] = math.floor(w / size * 1000 * 10 + 0.5) / 10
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
  mastercraft = mastercraftProbe,
  guildbank = guildBankProbe,
  loot = lootProbe,
  played = function() if RequestTimePlayed then RequestTimePlayed() else print("AHLP: no RequestTimePlayed") end end,
  tradeskill = tradeskillProbe,
  calendar = calendarProbe,
  glyphs = glyphProbe,
}
ns.topics = topics -- UIWatch.lua adds "ui"
local ALL = { "api", "rules", "zone", "mastercraft", "guildbank", "owned", "mail", "calendar" }

local function runTopic(t)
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
    local l = db().log
    for i = math.max(1, #l - 19), #l do
      print(i, date("%H:%M:%S", l[i].t), l[i].kind, short(l[i].data))
    end
  elseif cmd == "clear" then
    db().log = {}
    print("AHLP: log cleared")
  else
    print("/ahlprobe all | api | rules | zone | mastercraft | guildbank | owned | mail | loot | played | tradeskill | calendar | glyphs | ui | scan [read|config] | events | dump | clear | chat on|off")
  end
end
