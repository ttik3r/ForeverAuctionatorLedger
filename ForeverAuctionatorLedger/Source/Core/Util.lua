local A = FAL
local L = A.L
local U = {}
A.Util = U

-- Debug log: one line per key, kept for the session (A.debugLog, newest last, capped); each new line is also
-- sent to chat through A.Debug, which prints only while settings.debug is on. A.skipped counts events dropped
-- because their payload was a secret value.
A.debugLog, A.skipped = {}, 0
local logged = {}
function U.ResetDebugLog() logged, A.debugLog, A.skipped = {}, {}, 0 end
function U.DebugLog(key, msg)
  if logged[key] then return end
  logged[key] = true
  local log = A.debugLog
  log[#log + 1] = msg
  if #log > 100 then table.remove(log, 1) end
  A.Debug(msg)
end

-- False for a Midnight secret value: never parse, concatenate, compare or store it.
function U.Readable(v)
  return not (issecretvalue and issecretvalue(v))
end

-- A string that is safe to parse, or nil (secret or not a string); a skipped secret is counted and logged.
function U.ReadableString(v, what)
  if not U.Readable(v) then
    A.skipped = A.skipped + 1
    U.DebugLog("secret-" .. tostring(what), "skipped a secret value (" .. tostring(what) .. "); " .. "further skips are only counted")
    return nil
  end
  if type(v) == "string" then return v end
end

-- Localized spell name (C_Spell.GetSpellInfo, else the older GetSpellInfo), or nil when unknown or secret.
function U.SpellName(id)
  if type(id) ~= "number" or not U.Readable(id) then return nil end
  local C = rawget(_G, "C_Spell")
  local name
  if type(C) == "table" and type(C.GetSpellInfo) == "function" then
    local ok, info = pcall(C.GetSpellInfo, id)
    if ok and type(info) == "table" then name = info.name end
  end
  if name == nil and type(rawget(_G, "GetSpellInfo")) == "function" then
    local ok, n = pcall(GetSpellInfo, id)
    if ok then name = n end
  end
  if type(name) == "string" and U.Readable(name) and name ~= "" then return name end
end

-- A Blizzard format global, or the English default; a missing global is logged once.
function U.Global(name, default)
  local v = rawget(_G, name)
  if type(v) == "string" then return v end
  U.DebugLog("global-" .. name, "global " .. name .. " is missing; using the English text")
  return default
end

-- Turn a localized format string (e.g. ERR_AUCTION_SOLD_S) into an anchored Lua
-- pattern. Magic characters are escaped; %s, %d and %1$s style tokens become (.+).
function U.PatternFromGlobal(fmt)
  local s = fmt:gsub("%%%d%$[sd]", "\1"):gsub("%%[sd]", "\1")
  s = s:gsub("%p", "%%%0")
  s = s:gsub("\1", "(.+)")
  return "^" .. s .. "$"
end

-- "Name (3)" -> "Name", 3 ; "Name" -> "Name", nil
function U.SplitNameCount(text)
  local name, n = text:match("^(.*) %((%d+)%)$")
  if name then return name, tonumber(n) end
  return text, nil
end

function U.NameFromLink(link)
  if not link then return nil end
  return link:match("%[(.-)%]")
end

function U.ItemIDFromLink(link)
  return link and tonumber(link:match("item:(%d+)")) or nil
end

-- Character, realm and faction keys. Right after login or a loading screen the client can answer
-- GetRealmName() with "" and UnitName("player") with only the first name, which would record
-- "Aldric-" (or "Aldric-Stonehand") instead of "Aldric Stonehand-PvP". The last good answer is cached for the session and
-- saved in the DB (lastChar / lastRealm), so a /reload starts with it too.
local good = {} -- { char = "Name Surname-Realm", realm = "Realm", faction = "Alliance", ruleset = "PvP" (the client's last answer) }
local world, worldChar -- U.Unreachable's view of this character ("main", "hardcore" or "self"); nil: work it out again

local function filled(s) return type(s) == "string" and s ~= "" end

local function persist()
  local db = AHLEDGER_DB
  if type(db) ~= "table" then return end
  local changed = db.lastChar ~= good.char or db.lastRealm ~= good.realm
  if changed then
    world = nil
    -- a new good key lets the key repairs fix records written under a bare or "Unknown" key before it was known,
    -- and the relink tie those records to their postings after it
    if type(db.applied) == "table" then
      db.applied.repairKeys, db.applied.ruleset, db.applied.relink, db.applied.charKeyMerge = nil, nil, nil, nil
      db.applied.surnameRealmKeys = nil
      db.applied.saleLinks = nil
    end
  end
  db.lastChar, db.lastRealm = good.char, good.realm
  -- a fuller key for a character the save knows by its first name or by the surname as its realm: merge them now
  -- when the data is there (Recorder/Gold merges when a key's first reading and class are), not at the next login,
  -- or the character is two rows in net worth until then
  if changed and A.DB and A.DB.ready and db == A.DB.Get() then
    A.DB.RepairKeys(db)
    A.DB.RenameSurnameKeys(db, true)
    A.DB.MergeCharKeys(db, true)
    -- both rewrite record and store keys: every cache over them is stale
    if A.Data and A.Data.Invalidate then A.Data.Invalidate() end
    if A.Wallet then A.Wallet.version = A.Wallet.version + 1 end
  end
end

-- Read the saved key back when it belongs to the character now logged in (name equal, or the
-- bare first name of the saved "First Surname").
local function fromSaved(name)
  local db = AHLEDGER_DB
  if type(db) ~= "table" or not (filled(db.lastChar) and filled(db.lastRealm)) or not filled(name) then return end
  local saved = db.lastChar:match("^(.*)%-" .. db.lastRealm:gsub("%p", "%%%0") .. "$")
  if saved and (saved == name or saved:sub(1, #name + 1) == name .. " ") then
    good.char, good.realm = db.lastChar, db.lastRealm
  end
end

-- A saved "First Surname-Realm" key (gold or inventory records) for a client answer of first name plus the
-- surname as the realm: the key on this client's ruleset first, else the only such key on a real realm (not ""
-- or "Unknown"). Returns the key and its realm, or nil.
local function knownFull(name, surname)
  local db = AHLEDGER_DB
  if type(db) ~= "table" then return nil end
  local prefix = name .. " " .. surname .. "-"
  local found, n = {}, 0
  for _, t in ipairs({ db.gold, db.inv }) do
    if type(t) == "table" then
      for k in pairs(t) do
        local r = type(k) == "string" and k:sub(1, #prefix) == prefix and k:sub(#prefix + 1)
        if r and r ~= "" and r ~= "Unknown" and not found[r] then found[r], n = true, n + 1 end
      end
    end
  end
  local ruleset = U.Ruleset()
  if found[ruleset] then return prefix .. ruleset, ruleset end
  if n == 1 then
    local r = next(found)
    return prefix .. r, r
  end
end

-- ## Ruleset
-- On Forever the realm string is the ruleset, and it can be empty. Canonical names: Normal, PvP, RP, RPPvP,
-- Hardcore. Realm strings are matched EXACTLY against the known names (never by substring: "PvP" sits
-- inside "RPPvP"). "HC" is how Journalator names Hardcore (GetRegionalRulesetName).
local RULESET_NAMES = { PvP = "PvP", PvE = "Normal", Normal = "Normal", RP = "RP", RPPvP = "RPPvP",
  ["RP-PvP"] = "RPPvP", Hardcore = "Hardcore", HC = "Hardcore" }

-- Canonical ruleset for a realm string, nil when it is not a ruleset name.
function U.RulesetName(s)
  return type(s) == "string" and RULESET_NAMES[s] or nil
end

-- The ruleset a Forever realm's full name ends with: older saves of other addons hold GetRealmName() from before Forever
-- dropped realm names ("CAMWOWUS2Realm8PvP"). Spaces and hyphens are dropped first and the longest tail wins, so
-- "... RP-PvP" is RPPvP, not PvP. An exact ruleset name is that ruleset; nil when the name ends with none.
local RULESET_TAILS = { "RPPvP", "Hardcore", "Normal", "PvP", "PvE", "RP" }
function U.RealmRuleset(s)
  if type(s) ~= "string" then return nil end
  if RULESET_NAMES[s] then return RULESET_NAMES[s] end
  s = s:gsub("[ %-]", "")
  for _, tail in ipairs(RULESET_TAILS) do
    if s:sub(-#tail) == tail then return RULESET_NAMES[tail] end
  end
  return nil
end

-- true / false, or nil when the game rule cannot be read (no C_GameRules, no such Enum entry).
local function gameRule(name)
  local id = type(Enum) == "table" and type(Enum.GameRule) == "table" and Enum.GameRule[name]
  if id == nil or type(C_GameRules) ~= "table" or type(C_GameRules.IsGameRuleActive) ~= "function" then return nil end
  local ok, v = pcall(C_GameRules.IsGameRuleActive, id)
  if not ok then return nil end
  return v and true or false
end

-- The ruleset of this client: Normal, PvP, RP, RPPvP or Hardcore. From C_GameRules; without it, from the
-- realm string; when neither answers, the last good value saved in the DB (db.lastRuleset), else Normal.
-- U.KnownRuleset is the same without the Normal default: nil when nothing can tell (no game rule, a realm string that
-- is no ruleset, no saved value).
function U.Ruleset() return U.KnownRuleset() or "Normal" end

function U.KnownRuleset()
  local db = AHLEDGER_DB
  local pvp, rp, hc = gameRule("PvPRuleset"), gameRule("RPRuleset"), gameRule("HardcoreRuleset")
  local found
  if pvp ~= nil or rp ~= nil or hc ~= nil then
    found = pvp and rp and "RPPvP" or pvp and "PvP" or rp and "RP" or hc and "Hardcore" or "Normal"
  else
    local realm = good.realm
    if GetRealmName then
      local ok, r = pcall(GetRealmName)
      if ok and filled(r) then realm = r end
    end
    found = U.RulesetName(realm)
  end
  if found then
    if good.ruleset ~= found then good.ruleset, world = found, nil end
    if type(db) == "table" and db.lastRuleset ~= found then
      db.lastRuleset = found
      if type(db.applied) == "table" then
        db.applied.repairKeys, db.applied.ruleset, db.applied.relink, db.applied.saleLinks = nil, nil, nil, nil
        db.applied.surnameRealmKeys = nil
      end
    end
    return found
  end
  return type(db) == "table" and U.RulesetName(db.lastRuleset) or nil
end

-- ## Hardcore (FAL-649)
-- Hardcore is a world of its own: nothing moves between it and the other rulesets (no mail, trade or AH in common), and
-- a Self-Found character (Hardcore only, chosen at creation, turned off for good at an Apprentice Watcher) cannot mail
-- other players, trade or use the AH at all. Every Hardcore check asks U.IsHardcore first, so nothing of it runs on another
-- ruleset. A character's side is its key's realm part: "Anna Smith-Hardcore" is Hardcore, "Anna Smith-PvP" (any other
-- ruleset) is not, and a key whose realm is no ruleset (an old key the load repairs have not reached) is on neither.
function U.IsHardcore() return (good.ruleset or U.KnownRuleset()) == "Hardcore" end

local sides = {} -- [char key] = "hardcore" | "main" | false, worked out once per key
local function sideOf(c)
  local s = sides[c]
  if s == nil then
    local r = U.RulesetName(c:match("^.*%-(.-)$"))
    s = r == "Hardcore" and "hardcore" or r and "main" or false
    sides[c] = s
  end
  return s
end

-- Self-Found: the game's own call when the client has it (C_PlayerInfo.IsSelfFoundActive, as on Classic Era), else the
-- Self-Found Adventurer buff (spell 431567, in the client since 1.60.1). nil when neither can be read.
local SELF_FOUND_SPELL = 431567
local function readSelfFound()
  if type(C_PlayerInfo) == "table" and type(C_PlayerInfo.IsSelfFoundActive) == "function" then
    local ok, v = pcall(C_PlayerInfo.IsSelfFoundActive)
    if ok and U.Readable(v) and type(v) == "boolean" then return v end
  end
  if type(C_UnitAuras) == "table" and type(C_UnitAuras.GetPlayerAuraBySpellID) == "function" then
    local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, SELF_FOUND_SPELL)
    if ok and U.Readable(aura) then return aura ~= nil end
  end
  if type(UnitBuff) == "function" then
    for i = 1, 40 do
      local ok, name, _, _, _, _, _, _, _, _, id = pcall(UnitBuff, "player", i)
      if not ok then return nil end
      if U.Readable(name) then
        if name == nil then return false end
        if U.Readable(id) and id == SELF_FOUND_SPELL then return true end
      end
    end
    return false
  end
  return nil
end

local selfFound -- this character's last trusted read; nil: none yet
-- The aura list can read empty before the character is in the world: a false read counts only once PLAYER_ENTERING_WORLD
-- or a player UNIT_AURA has come (a true read always counts).
local aurasLoaded = false

-- db.selfFound[char] = true for a Self-Found character (DB.lua): the other Hardcore characters leave it out (U.Unreachable)
local function savedSelfFound()
  local db = AHLEDGER_DB
  local sf = type(db) == "table" and db.selfFound
  return type(sf) == "table" and sf[U.Char()] == true
end
local function rememberSelfFound(v)
  local db = A.DB and A.DB.ready and A.DB.Get()
  local char = db and U.Char()
  if not char or char:find("^Unknown%-") then return end
  if type(db.selfFound) ~= "table" then db.selfFound = {} end
  db.selfFound[char] = v or nil
end

-- True when this character is Self-Found. Always false on another ruleset. No trusted read yet: the saved answer.
function U.SelfFound()
  if not U.IsHardcore() then return false end
  if selfFound == nil then
    local v = readSelfFound()
    if v == nil or (v == false and not aurasLoaded) then return savedSelfFound() end
    selfFound = v
    rememberSelfFound(v)
  end
  return selfFound
end

-- PLAYER_ENTERING_WORLD and the player's UNIT_AURA: Self-Found read again on a Hardcore character. When the answer
-- differs from the one the modules last saw (turned off at an Apprentice Watcher, or a first read that differs from the
-- saved answer) everything the modules gate is laid out again (A.Modules.Notify).
function U.RefreshSelfFound(_, unit)
  if unit ~= "player" then return end
  aurasLoaded = true
  if not U.IsHardcore() then return end
  local v = readSelfFound()
  if v == nil or v == selfFound then return end
  local seen = selfFound
  if seen == nil then seen = savedSelfFound() end
  selfFound, world = v, nil
  rememberSelfFound(v)
  if v ~= seen and A.Modules then A.Modules.Notify(nil) end
end
A.Events.RegisterUnit("UNIT_AURA", "player", U.RefreshSelfFound)
A.Events.Register("PLAYER_ENTERING_WORLD", function() U.RefreshSelfFound("PLAYER_ENTERING_WORLD", "player") end)

-- True when character c is on the other side of the Hardcore line from this one (a Hardcore key on another ruleset, a
-- key of another ruleset on Hardcore). The Settings character list leaves those out.
function U.OtherRuleset(c)
  if type(c) ~= "string" then return false end
  local s = sideOf(c)
  return s ~= false and s ~= (U.IsHardcore() and "hardcore" or "main")
end

-- True when this character can share nothing with character c: c is on the other side of the Hardcore line, or one of
-- the two is Self-Found (db.selfFound). Query.IsIgnored leaves those characters out of every total, list and tooltip.
-- Called per record: the view of this character is worked out once (a key, ruleset or Self-Found change resets it).
function U.Unreachable(c)
  if type(c) ~= "string" then return false end
  if not world then
    if not U.IsHardcore() then world = "main"
    elseif U.SelfFound() then world, worldChar = "self", U.Char()
    else world = "hardcore" end
  end
  local s = sideOf(c)
  if world == "main" then return s == "hardcore" end
  if world == "self" then return c ~= worldChar end
  if s == "main" then return true end
  local sf = type(AHLEDGER_DB) == "table" and AHLEDGER_DB.selfFound
  return type(sf) == "table" and sf[c] == true
end

-- Look at the client; remember a complete answer. Returns name, realm (realm "" when unknown).
function U.Refresh()
  local name = UnitName and UnitName("player") or nil
  local realm = GetRealmName and GetRealmName() or nil
  if not filled(realm) and UnitFullName then
    local ok, n, r = pcall(UnitFullName, "player")
    if ok then
      if filled(r) then realm = r end
      if filled(n) and (not filled(name) or #n > #name) then name = n end
    end
  end
  if not filled(realm) and not good.realm and GetNormalizedRealmName then
    local ok, r = pcall(GetNormalizedRealmName)
    if ok and filled(r) then realm = r end
  end
  if filled(realm) then realm = U.RulesetName(realm) or realm end -- "PvE" and "Normal" are one realm
  -- "Corin" / "Duskmane" (the surname as realm): a recorded "Corin Duskmane-<realm>" is this character, else it is
  -- "Corin Duskmane" on this client's ruleset.
  if filled(name) and filled(realm) and not name:find(" ", 1, true) and not U.RulesetName(realm) then
    local full, r = knownFull(name, realm)
    if full then
      name, realm = full:sub(1, #full - #r - 1), r
    elseif realm ~= "Unknown" then
      -- Forever has no realm names: a realm string that is no ruleset is the surname of a character the client
      -- reports as first name plus surname-as-realm (FAL-593). Its key is "First Surname-<ruleset>", never
      -- "First-Surname". With no ruleset to read (no game rule, nothing saved) the answer stays as it is.
      -- Not guarded: a game rule that reads all false (Normal) early at login and PvP later would key the character
      -- "First Surname-Normal" first. Every house the recorders write takes the ruleset from the same read, so a guard
      -- here alone would only split the character from its own records.
      local rs = U.KnownRuleset()
      if rs then name, realm = name .. " " .. realm, rs end
    end
  end
  if not good.char then fromSaved(name) end
  if filled(name) and filled(realm) then
    local cached = good.char and good.realm and good.char:sub(1, #good.char - #good.realm - 1)
    -- A surname wins over a bare first name, whatever realm came with it: the client can answer
    -- "Aldric" / "Stonehand" (the surname as realm) for "Aldric Stonehand" on realm "PvP".
    local keep = cached and cached ~= name and cached:sub(1, #name + 1) == name .. " "
    if not keep and good.char ~= name .. "-" .. realm then
      good.char, good.realm = name .. "-" .. realm, realm
      persist()
    end
  end
  local faction = UnitFactionGroup and UnitFactionGroup("player") or nil
  if filled(faction) then good.faction = faction end
  return name, (filled(realm) and realm or "")
end

function U.Char()
  local name, realm = U.Refresh()
  if good.char then return good.char end -- Refresh already chose it (kept over a bare first name)
  return (filled(name) and name or "Unknown") .. "-" .. (realm ~= "" and realm or "Unknown")
end

function U.Realm()
  U.Refresh()
  return good.realm or ""
end

-- Market key: "<ruleset>-<Alliance|Horde>". Faction-based: the neutral AH (Blackwater) is the separate
-- `ah` field (U.AH). Independent of GetRealmName.
function U.House()
  U.Refresh()
  local faction = UnitFactionGroup and UnitFactionGroup("player") or nil
  if not filled(faction) then faction = good.faction end
  return U.Ruleset() .. "-" .. (faction or "Neutral")
end

-- ## Auction house kind
-- "faction" (the home-faction AH) or "blackwater" (the neutral AH). Detected when the AH opens and kept until
-- it closes; nil while no AH is open and nothing is latched.
local BLACKWATER_MAPS = { [1434] = true, [1446] = true, [1452] = true }
local latchedAH

local function detectAH()
  local f = UnitFactionGroup and UnitFactionGroup("npc") or nil
  if f == "Alliance" or f == "Horde" then return "faction" end
  if f == "Neutral" then return "blackwater" end
  if C_Map and C_Map.GetBestMapForUnit then
    local ok, id = pcall(C_Map.GetBestMapForUnit, "player")
    if ok and type(id) == "number" then return BLACKWATER_MAPS[id] and "blackwater" or "faction" end
  end
  return nil
end

function U.AH()
  if latchedAH then return latchedAH end
  if AuctionHouseFrame and AuctionHouseFrame.IsShown and AuctionHouseFrame:IsShown() then
    latchedAH = detectAH()
  end
  return latchedAH
end

-- ## AH cut and deposit rates, from the game's data
-- The client has no call that returns the cut (C_AuctionHouse on Forever has none), so the cut of an AH is read
-- from the game's own seller invoices: the median cut / gross of your newest recorded sales there (U.RATE_SAMPLE,
-- at least U.RATE_MIN, gross of 1g or more), rounded to a whole percent as the game's rates are. The deposit rate
-- (share of the vendor price per 2 h) is learned the same way from your recorded postings: the deposit the game
-- charged / (units x vendor price x 2 h blocks). When the AH is open, U.GameDeposit asks the client
-- (C_AuctionHouse.CalculateCommodityDeposit) for the exact deposit. Without enough records the known Forever
-- rates are the fallback: cut 5% faction, 15% Blackwater; deposit 5% / 25% of the vendor price per 2 h.
U.CUT = { faction = 0.05, blackwater = 0.15 }
U.DEPOSIT_RATE_DEFAULT = { faction = 0.05, blackwater = 0.25 }
U.DEPOSIT_MULT = { [1] = 1, [2] = 4, [3] = 12 } -- 2 h blocks per duration index: 2 h, 8 h, 24 h
U.RATE_SAMPLE = 50
U.RATE_MIN = 3

local function rateMedian(t)
  if #t < U.RATE_MIN then return nil end
  table.sort(t)
  local n = #t
  local m = n % 2 == 1 and t[(n + 1) / 2] or (t[n / 2] + t[n / 2 + 1]) / 2
  m = math.floor(m * 100 + 0.5) / 100
  return (m > 0 and m < 1) and m or nil
end

-- { faction = rate|nil, blackwater = rate|nil } from the newest sales (live list, newest last).
local function learnCuts(db)
  local by, out = { faction = {}, blackwater = {} }, {}
  local sales, full = db.sales or {}, 0
  for i = #sales, 1, -1 do
    local s = sales[i]
    local l = by[s.ah]
    if l and #l < U.RATE_SAMPLE and not s.manual and not s.edited and type(s.gross) == "number" and s.gross >= 10000
       and type(s.cut) == "number" and s.cut > 0 then
      l[#l + 1] = s.cut / s.gross
      if #l == U.RATE_SAMPLE then full = full + 1; if full == 2 then break end end
    end
  end
  for ah, l in pairs(by) do out[ah] = rateMedian(l) end
  return out
end

-- Feeds a learner the postings it has not seen yet, in one walk of `postings` when only postings were added since its
-- last call: each(p) for every posting with an id above the highest id it saw, when the count and the sum of the ids
-- grew by exactly those (A.DB.NextId hands ids out in order). Anything else (a removal, a restored archive month,
-- another postings table, an edit: U.PostingsEdited) starts over: reset(), then each(p) for every posting.
-- memo: the learner's own table (the walk keeps postings, n, top, sum and epoch in it). Returns true when each ran.
local postingsEpoch = 0
function U.PostingsEdited() postingsEpoch = postingsEpoch + 1 end
function U.LearnPostings(memo, postings, reset, each)
  local seenTop = memo.postings == postings and memo.epoch == postingsEpoch and memo.top or nil
  local n, top, sum = 0, 0, 0
  if seenTop then
    local fresh, freshSum = {}, 0
    for _, p in pairs(postings) do
      n = n + 1
      local id = p.id
      if type(id) == "number" then
        sum = sum + id
        if id > top then top = id end
        if id > seenTop then fresh[#fresh + 1] = p; freshSum = freshSum + id end
      end
    end
    if n - memo.n == #fresh and sum - memo.sum == freshSum then
      for i = 1, #fresh do each(fresh[i]) end
      memo.n, memo.top, memo.sum = n, math.max(top, seenTop), sum
      return #fresh > 0
    end
    n, top, sum = 0, 0, 0
  end
  reset()
  for _, p in pairs(postings) do
    n = n + 1
    local id = p.id
    if type(id) == "number" then sum = sum + id; if id > top then top = id end end
    each(p)
  end
  memo.postings, memo.n, memo.top, memo.sum, memo.epoch = postings, n, top, sum, postingsEpoch
  return true
end

-- Deposit share of the vendor price per 2 h block, per AH, from the newest recorded postings with a vendor price
-- big enough that the game's rounding stays under half a percent. No sort: each AH keeps its newest U.RATE_SAMPLE
-- usable postings (keep[ah], l.oldest the slot of the oldest once full), and the vendor price (once per item and
-- pass) is only asked for a posting newer than the oldest one kept. New postings are added to what is kept
-- (U.LearnPostings), so a post at the AH does not walk the year again. A posting whose item the client has not
-- cached yet (no vendor price) waits in dep.pending and is tried again on each pass until it is learned or is
-- older than every posting kept.
local function newerThan(t, id, e) return t > e.t or (t == e.t and id > e.id) end
-- Returns true when the posting waits for its vendor price.
local function keepDeposit(keep, vendorOf, p)
  local N = U.RATE_SAMPLE
  local l, blocks = keep[p.ah], U.DEPOSIT_MULT[p.duration]
  if l and blocks and type(p.itemID) == "number" and type(p.deposit) == "number" and p.deposit > 0
     and type(p.qty) == "number" and p.qty > 0 and not p.imported then
    local t, id = p.t or 0, p.id or 0
    if #l < N or newerThan(t, id, l[l.oldest]) then
      local vendor = vendorOf[p.itemID]
      if vendor == nil then
        local H = A.History
        local ok, v = false, nil
        if H and H.VendorPrice then ok, v = pcall(H.VendorPrice, p.itemID) end
        vendor = ok and type(v) == "number" and v or false
        vendorOf[p.itemID] = vendor
      end
      if not vendor then return true end
      if vendor * blocks >= 400 then
        local e = { t = t, id = id, v = p.deposit / (p.qty * vendor * blocks) }
        if #l < N then l[#l + 1] = e else l[l.oldest] = e end
        if #l == N then
          local o = 1
          for i = 2, N do if newerThan(l[o].t, l[o].id, l[i]) then o = i end end
          l.oldest = o
        end
      end
    end
  end
end
local NO_POSTINGS = {}
local dep = {} -- U.LearnPostings memo, plus db, v (data version read), keep, pending, rates
local function depositRates()
  local db = A.DB and A.DB.ready and A.DB.Get()
  if not db then return nil end
  local v = A.Data and A.Data.version
  if dep.db == db and dep.v == v then return dep.rates end
  if dep.db ~= db then dep.postings = nil end
  dep.db, dep.v = db, v
  local vendorOf, waiting = {}, {}
  local fed = U.LearnPostings(dep, db.postings or NO_POSTINGS,
    function() dep.keep, dep.pending = { faction = {}, blackwater = {} }, {} end,
    function(p) if keepDeposit(dep.keep, vendorOf, p) then waiting[#waiting + 1] = p end end)
  local pending = dep.pending
  dep.pending = waiting
  for i = 1, #pending do
    local p = pending[i]
    if not keepDeposit(dep.keep, vendorOf, p) then fed = true else waiting[#waiting + 1] = p end
  end
  if fed or not dep.rates then
    local out = {}
    for ah, l in pairs(dep.keep) do
      local vals = {}
      for i = 1, #l do vals[i] = l[i].v end
      out[ah] = rateMedian(vals)
    end
    dep.rates = out
  end
  return dep.rates
end

-- What the learned cut depends on, cheap to read: a new sale changes it, any other record does not.
local function salesSig(db)
  local sales = db.sales or {}
  local last = sales[#sales]
  return #sales .. ":" .. tostring(last and last.id)
end

-- Learned rates per database, rebuilt only when sig(db) changes; sig is read at most once per data version.
local learnt = {}
local function learned(key, sig, build)
  local db = A.DB and A.DB.ready and A.DB.Get()
  if not db then return nil end
  local v = A.Data and A.Data.version
  local c = learnt[key]
  if c and c.db == db and c.v == v then return c.r end
  local s = sig(db)
  if not (c and c.db == db and c.sig == s) then c = { db = db, sig = s, r = build(db) }; learnt[key] = c end
  c.v = v
  return c.r
end

-- AH cut as a fraction of the sale price for an AH kind (nil or unknown = the faction AH).
function U.Cut(ah)
  if ah ~= "blackwater" then ah = "faction" end
  local r = learned("cut", salesSig, learnCuts)
  return r and r[ah] or U.CUT[ah]
end

-- Deposit share of the vendor price per 2 h at an AH kind (nil = faction).
function U.DepositRate(ah)
  if ah ~= "blackwater" then ah = "faction" end
  local r = depositRates()
  return r and r[ah] or U.DEPOSIT_RATE_DEFAULT[ah]
end

-- The deposit rates as a table indexed by AH kind (Verdict reads V.DEPOSIT_RATE[ah], once or twice per posting
-- in a loop over all of them).
U.DEPOSIT_RATE = setmetatable({}, { __index = function(_, ah)
  if ah == "faction" or ah == "blackwater" then return U.DepositRate(ah) end
end })

-- Deposit per unit the client charges for posting `qty` units (nil = 1) of itemID for `duration` (index 1/2/3): its
-- deposit for the whole auction divided by qty, since the client rounds a post's deposit, not each unit's. Nil when it
-- cannot tell (no AH open, the call missing, not a commodity, no answer).
function U.GameDeposit(itemID, duration, qty)
  local AHApi = C_AuctionHouse
  if not (type(itemID) == "number" and U.AH() and AHApi and AHApi.CalculateCommodityDeposit) then return nil end
  qty = type(qty) == "number" and qty >= 1 and qty or 1
  local ok, d = pcall(AHApi.CalculateCommodityDeposit, itemID, duration, qty)
  if ok and type(d) == "number" and d > 0 then return d / qty end
  return nil
end

-- Local midnight of the calendar day holding t, moved by `days` days (0 or nil = that day, -1 = the day before).
-- Built from the local date fields, so a day on which the clocks change is 23 or 25 hours long. WoW has no os
-- table; time(table) does the same there.
function U.DayStart(t, days)
  local d = date("*t", t)
  d.day, d.hour, d.min, d.sec, d.isdst = d.day + (days or 0), 0, 0, 0, nil
  return ((os and os.time) or time)(d)
end

-- The AH a sale went through, from its cut: nil when the evidence is thin (gross under 20c) or in between.
function U.AHFromCut(gross, cut)
  gross, cut = tonumber(gross), tonumber(cut)
  if not gross or not cut or gross < 20 then return nil end
  local r = cut / gross
  if r >= 0.14 then return "blackwater" end
  if r <= 0.06 then return "faction" end
  return nil
end

A.Events.Register("AUCTION_HOUSE_SHOW", function() latchedAH = detectAH() end)
A.Events.Register("AUCTION_HOUSE_CLOSED", function() latchedAH = nil end)
-- Test hook.
function U.ResetAH() latchedAH = nil end

-- Test hook: forget the cached key (and the Self-Found read: a new login, the auras not loaded yet).
function U.ResetCharCache() good, selfFound, world, worldChar, aurasLoaded = {}, nil, nil, nil, false end

A.Events.Register("PLAYER_LOGIN", function() U.Refresh() end)
A.Events.Register("PLAYER_ENTERING_WORLD", function() U.Refresh() end)

function U.Money(copper)
  copper = copper or 0
  if GetCoinTextureString then
    local ok, s = pcall(GetCoinTextureString, copper)
    if ok and s then return s end
  end
  local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
  return string.format("%dg %ds %dc", g, s, c)
end

-- Like Money but handles negative amounts ("-1g 2s 3c").
function U.SignedMoney(copper)
  copper = copper or 0
  if copper < 0 then return "-" .. U.Money(-copper) end
  return U.Money(copper)
end

function U.Round(x) return math.floor(x + 0.5) end

-- "22 Min 26 Sec", "3 Hr 5 Min", "2 Days" for a number of seconds.
function U.Elapsed(sec)
  sec = math.max(0, math.floor(sec or 0))
  if sec < 60 then return L["%s Sec"]:format(sec) end
  if sec < 3600 then return L["%d Min %d Sec"]:format( math.floor(sec / 60), sec % 60) end
  if sec < 86400 then return L["%d Hr %d Min"]:format( math.floor(sec / 3600), math.floor(sec / 60) % 60) end
  local d = math.floor(sec / 86400)
  return (d == 1 and L["%s Day"] or L["%s Days"]):format(d)
end

-- Short age for feeds: "now", "5m ago", "3h ago", "2d ago", "6w ago".
function U.Ago(sec)
  sec = math.max(0, math.floor(sec or 0))
  if sec < 60 then return L["now"] end
  if sec < 3600 then return L["%sm ago"]:format(math.floor(sec / 60)) end
  if sec < 86400 then return L["%sh ago"]:format(math.floor(sec / 3600)) end
  if sec < 7 * 86400 then return L["%sd ago"]:format(math.floor(sec / 86400)) end
  return L["%sw ago"]:format(math.floor(sec / (7 * 86400)))
end

-- A hold time in seconds: "<1h" under an hour, hours under two days, else days ("5h", "3d").
function U.HoldText(sec)
  if sec < 3600 then return L["<1h"] end
  if sec < 48 * 3600 then return L["%sh"]:format(U.Round(sec / 3600)) end
  return L["%sd"]:format(U.Round(sec / 86400))
end

-- Money as numbers with coin icons, only for non-zero denominations
-- ("10 [silver] 37 [copper]"). Zero gives "" unless showZero (then "0 [copper]").
local ICON = "|TInterface\\MoneyFrame\\UI-%sIcon:0:0:2:0|t"
function U.Coins(copper, showZero)
  copper = math.floor(copper or 0)
  if copper < 0 then copper = -copper end
  local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
  local parts = {}
  if g > 0 then
    local txt = BreakUpLargeNumbers and BreakUpLargeNumbers(g) or tostring(g)
    parts[#parts + 1] = txt .. ICON:format("Gold")
  end
  if s > 0 then parts[#parts + 1] = s .. ICON:format("Silver") end
  if c > 0 then parts[#parts + 1] = c .. ICON:format("Copper") end
  if #parts == 0 and showZero then parts[1] = "0" .. ICON:format("Copper") end
  return table.concat(parts, " ")
end

U.COLORS = { green = "ff20ff20", red = "ffff3030", muted = "ff8c8c8c", white = "ffffffff" }

-- Coins wrapped in a colour (green | red | muted | white). Zero gives "".
function U.Colored(copper, color, showZero)
  local txt = U.Coins(copper, showZero)
  if txt == "" then return "" end
  return "|c" .. (U.COLORS[color] or U.COLORS.white) .. txt .. "|r"
end

-- Money as plain text Cost.ParseMoney reads back, for edit boxes: "12g 5s 3c", "0g" for nothing.
function U.PlainMoney(c)
  local g, s, cc = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  local parts = {}
  if g > 0 then parts[#parts + 1] = g .. "g" end
  if s > 0 then parts[#parts + 1] = s .. "s" end
  if cc > 0 then parts[#parts + 1] = cc .. "c" end
  return #parts > 0 and table.concat(parts, " ") or "0g"
end

-- Compact money for chart axes and list rows: "1,234g" (>= 100g), "12.5g" (>= 1g),
-- else silver and copper ("45s 12c"). Negative values get a "-" prefix. Zero gives "0c".
function U.CoinsShort(copper)
  copper = math.floor(copper or 0)
  local neg = copper < 0
  if neg then copper = -copper end
  local out
  if copper >= 1000000 then
    local g = math.floor(copper / 10000)
    out = (BreakUpLargeNumbers and BreakUpLargeNumbers(g) or tostring(g)) .. ICON:format("Gold")
  elseif copper >= 10000 then
    local g = math.floor(copper / 1000) / 10
    out = (g == math.floor(g) and string.format("%d", g) or string.format("%.1f", g)) .. ICON:format("Gold")
  else
    out = U.Coins(copper, true)
  end
  return (neg and "-" or "") .. out
end

-- A day "YYYY-MM-DD" as the client writes short dates in the player's region (FormatShortDate); the same ISO text
-- when the client has none.
function U.DayText(ymd)
  local y, m, d = tostring(ymd or ""):match("^(%d+)-(%d+)-(%d+)$")
  if not y then return tostring(ymd or "") end
  if FormatShortDate then return FormatShortDate(tonumber(d), tonumber(m), tonumber(y)) end
  return ymd
end

-- EditBoxOnEnterPressed of a StaticPopup with an edit box: Enter presses its Accept button when that is enabled.
function U.PopupEnter(box)
  local popup = box:GetParent()
  local accept = popup and popup.button1
  if accept and accept:IsEnabled() then accept:Click() end
end

-- CoinsShort in one unit, for chart axes and narrow money cells: under 1g "45s" (copper dropped) or "12c". Rounded
-- down like the gold steps. Never for a price the player acts on.
function U.CoinsUnit(copper)
  copper = math.floor(copper or 0)
  local a = math.abs(copper)
  if a >= 10000 then return U.CoinsShort(copper) end
  local out = a >= 100 and (math.floor(a / 100) .. ICON:format("Silver")) or (a .. ICON:format("Copper"))
  return (copper < 0 and "-" or "") .. out
end

-- CoinsShort for narrow columns: from 100,000g on, thousands and millions of gold ("123k", "1.2M", "12M").
function U.CoinsCompact(copper)
  copper = math.floor(copper or 0)
  local g = math.floor(math.abs(copper) / 10000)
  if g < 100000 then return U.CoinsShort(copper) end
  local out
  if g >= 10000000 then out = math.floor(g / 1000000) .. "M"
  elseif g >= 1000000 then out = string.format("%.1fM", math.floor(g / 100000) / 10)
  else out = math.floor(g / 1000) .. "k" end
  return (copper < 0 and "-" or "") .. out .. ICON:format("Gold")
end

-- A confidence word as stored (SellChance.Confidence, Plan, Blackwater: always English) in the player's language.
local CONF_TEXT = { high = L["high"], medium = L["medium"], low = L["low"], stale = L["stale"], inferred = L["inferred"] }
function U.ConfText(v) return CONF_TEXT[v] or v end
