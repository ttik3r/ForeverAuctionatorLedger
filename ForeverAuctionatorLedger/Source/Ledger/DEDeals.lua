-- Disenchant deals (AHL-64, FAL-344), pure Lua: gear on the AH that makes money bought and disenchanted. A screener
-- (docs/deal-math.md, "Disenchant, Vendor and Crafts"): every row fits the settings and makes money on data good
-- enough to trust; a would-be deal on data that is not is counted, never shown.
-- Candidates: every item key Auctionator has a price for (History.Keys; nothing is scanned), plus the items
-- of our own records and the Sniper's current hits, kept when the item is disenchantable gear (armor or a
-- weapon, green to epic, no shirt, tabard or fishing pole) and a yield is known for its quality and level.
-- Yield: the player's own measured disenchants of that quality and item level band (Ledger/Destroy.lua,
-- from Destroy.MIN_CASTS casts on: "measured n"), else Classic's disenchanting table below ("estimate").
-- DE value (DD.Worth) at one AH = the sum over materials of the units one disenchant gives (chance x qty) x what a
-- unit brings there within a day: posted once for 24 h at DealMath's realistic sell price, it sells with
-- DealMath.Sold's chance (the market's demand, the units listed, your own sell chance blended in by DealMath.OwnScale)
-- and nets the price after the AH cut, else it loses the deposit. An essence counts as the better of its two sizes
-- (3 lesser = 1 greater: DD.EssenceBest). A material whose price data DealMath does not
-- trust (DealMath.Market: stale, thin, volatile, no demand) counts as nothing. Faction prices are Auctionator's (home
-- candles while a Blackwater AH is open), Blackwater prices our Blackwater candles (Auctionator's while one is open).
-- Profit = DE value - the item's AH price at the same AH; margin = profit / AH price. A row needs a profit of 1c and
-- the minimum deal profit, and a listing seen within DD.LISTING_DAYS. DD.Value (the tooltip's DE value at today's
-- prices) stays as it was.
local A = FAL
local L = A.L
local U = A.Util
local DD = {}
A.DEDeals = DD

DD.LIST_NAME = A.ListNames.DISENCHANT
DD.LIMIT = 300 -- rows kept, best profit first
DD.LISTING_DAYS = 1 -- days since Auctionator last saw a listing after which it is gone: an auction runs 24 h at most
DD.SELL_DAYS = 1 -- materials are posted once for 24 h (SellChance's horizon); a unit unsold then is worth nothing

-- Materials.
local STRANGE, SOUL, VISION, DREAM, ILLUSION = 10940, 11083, 11137, 11176, 16204
local LMAGIC, GMAGIC, LASTRAL, GASTRAL, LMYSTIC, GMYSTIC = 10938, 10939, 10998, 11082, 11134, 11135
local LNETHER, GNETHER, LETERNAL, GETERNAL = 11174, 11175, 16202, 16203
local SGLIM, LGLIM, SGLOW, LGLOW, SRAD, LRAD, SBRIL, LBRIL = 10978, 11084, 11138, 11139, 11177, 11178, 14343, 14344
local NEXUS = 20725

-- Essences come in two sizes a player converts at will: 3 lesser make 1 greater, 1 greater splits into 3 lesser. So a
-- unit of either is worth what the better of the two sizes brings: lesser = max(lesser, greater / 3), greater =
-- max(greater, 3 x lesser) (FAL-560). Only the value used in a disenchant's expected value moves; an essence's own AH price
-- stays what it is. [id] = { the other size, whether id is the lesser }.
local ESSENCE = {
  [LMAGIC] = { GMAGIC, true }, [GMAGIC] = { LMAGIC, false }, [LASTRAL] = { GASTRAL, true }, [GASTRAL] = { LASTRAL, false },
  [LMYSTIC] = { GMYSTIC, true }, [GMYSTIC] = { LMYSTIC, false }, [LNETHER] = { GNETHER, true }, [GNETHER] = { LNETHER, false },
  [LETERNAL] = { GETERNAL, true }, [GETERNAL] = { LETERNAL, false },
}

-- The other size of essence id; nil for any other item.
function DD.EssenceTwin(id)
  local t = ESSENCE[id]
  return t and t[1] or nil
end

-- x of essence id converted to the other size: units of id as units of it, and a value per unit of it as the value per
-- unit of id (a third for a lesser, three times for a greater: the same factor both ways). nil for any other item.
function DD.EssenceConvert(id, x)
  local t = ESSENCE[id]
  if not t then return nil end
  return t[2] and x / 3 or x * 3
end

-- What one unit of item id is worth, counting the other size of an essence: valueOf(id, units) -> what one unit of id
-- is worth when `units` of it are sold (nil: no value). Returns the better of id's own and the other size's (per unit of
-- id), and the other size's id when that one wins (nil when id's own does, or id is no essence). The other size sells the
-- units of id converted, and its sell chance falls with the units sold.
function DD.EssenceBest(id, units, valueOf)
  local own = valueOf(id, units)
  local t = ESSENCE[id]
  if not t then return own end
  local alt = valueOf(t[1], DD.EssenceConvert(id, units))
  if alt then alt = DD.EssenceConvert(id, alt) end
  if alt and (not own or alt > own) then return alt, t[1] end
  return own
end

-- Classic's disenchanting tables (Warcraft Wiki, "Disenchanting tables"; docs/deal-math.md).
-- Uncommon: { lo, hi, dust, { low, high }, essence, { low, high }, shard, armor chances { dust, essence, shard },
-- weapon chances (nil: the armor's with dust and essence swapped) }. Quantities are the low-high range of one
-- disenchant.
local WEAPON_HIGH = { 0.22, 0.75, 0.03 }
local GREEN = {
  { 5, 15, STRANGE, { 1, 2 }, LMAGIC, { 1, 2 }, nil, { 0.80, 0.20, 0 } },
  { 16, 20, STRANGE, { 2, 3 }, GMAGIC, { 1, 2 }, SGLIM, { 0.75, 0.20, 0.05 } },
  { 21, 25, STRANGE, { 4, 6 }, LASTRAL, { 1, 2 }, SGLIM, { 0.75, 0.15, 0.10 } },
  { 26, 30, SOUL, { 1, 2 }, GASTRAL, { 1, 2 }, LGLIM, { 0.75, 0.20, 0.05 } },
  { 31, 35, SOUL, { 2, 5 }, LMYSTIC, { 1, 2 }, SGLOW, { 0.75, 0.20, 0.05 } },
  { 36, 40, VISION, { 1, 2 }, GMYSTIC, { 1, 2 }, LGLOW, { 0.75, 0.20, 0.05 } },
  { 41, 45, VISION, { 2, 5 }, LNETHER, { 1, 2 }, SRAD, { 0.75, 0.20, 0.05 } },
  { 46, 50, DREAM, { 1, 2 }, GNETHER, { 1, 2 }, LRAD, { 0.75, 0.20, 0.05 } },
  { 51, 55, DREAM, { 2, 5 }, LETERNAL, { 1, 2 }, SBRIL, { 0.75, 0.20, 0.05 }, WEAPON_HIGH },
  { 56, 60, ILLUSION, { 1, 2 }, GETERNAL, { 1, 2 }, LBRIL, { 0.75, 0.20, 0.05 }, WEAPON_HIGH },
  { 61, 65, ILLUSION, { 2, 5 }, GETERNAL, { 2, 3 }, LBRIL, { 0.75, 0.20, 0.05 }, WEAPON_HIGH },
}
-- Rare and epic: { lo, hi, { { id, chance, low, high } } }, armor and weapons alike. Classic has no Void Crystal: an
-- epic over item level 60 gives Nexus Crystals.
local BLUE = {
  { 10, 25, { { SGLIM, 1, 1, 1 } } }, { 26, 30, { { LGLIM, 1, 1, 1 } } }, { 31, 35, { { SGLOW, 1, 1, 1 } } },
  { 36, 40, { { LGLOW, 1, 1, 1 } } }, { 41, 45, { { SRAD, 1, 1, 1 } } }, { 46, 50, { { LRAD, 1, 1, 1 } } },
  { 51, 55, { { SBRIL, 1, 1, 1 } } }, { 56, 65, { { LBRIL, 0.995, 1, 1 }, { NEXUS, 0.005, 1, 1 } } },
}
local PURPLE = {
  { 40, 45, { { SRAD, 1, 2, 4 } } }, { 46, 50, { { LRAD, 1, 2, 4 } } }, { 51, 55, { { SBRIL, 1, 2, 4 } } },
  { 56, 60, { { NEXUS, 1, 1, 1 } } }, { 61, 94, { { NEXUS, 1, 1, 2 } } },
}

DD.ARMOR, DD.WEAPON = 4, 2 -- item class ids
local NO_DE_SLOT = { INVTYPE_BODY = true, INVTYPE_TABARD = true }
local FISHING_POLE = 20 -- weapon subclass

-- Static yield of gear of this quality, item level and class: { { id, chance, qty (the mean), low, high } } or nil.
function DD.TableYield(quality, ilvl, classID)
  if type(ilvl) ~= "number" then return nil end
  if quality == 2 then
    for _, b in ipairs(GREEN) do
      if ilvl >= b[1] and ilvl <= b[2] then
        local weapon = classID == DD.WEAPON
        local p = weapon and b[9] or b[8]
        local dustP, essP = p[1], p[2]
        if weapon and not b[9] then dustP, essP = essP, dustP end
        local out = { { b[3], dustP, (b[4][1] + b[4][2]) / 2, b[4][1], b[4][2] }, { b[5], essP, (b[6][1] + b[6][2]) / 2, b[6][1], b[6][2] } }
        if b[7] and p[3] > 0 then out[3] = { b[7], p[3], 1, 1, 1 } end
        return out
      end
    end
    return nil
  end
  local bands = quality == 3 and BLUE or quality == 4 and PURPLE or nil
  for _, b in ipairs(bands or {}) do
    if ilvl >= b[1] and ilvl <= b[2] then
      local out = {}
      for i, m in ipairs(b[3]) do out[i] = { m[1], m[2], (m[3] + m[4]) / 2, m[3], m[4] } end
      return out
    end
  end
  return nil
end

-- Enchanting's skill lines: 333, and the tier line the WoW: Forever client lists under it (SellAdvisor.SKILL_PARENT).
DD.SKILL_LINES = { [333] = true, [2940] = true }
-- The names skills of Enchanting are stored under (LevelUp: the client's own name for the profession), in each
-- language the game has; DD.RecordSkill adds the name this client gives.
DD.NAMES = { Enchanting = true, Verzauberkunst = true, Enchantement = true, Encantamiento = true, ["Наложение чар"] = true,
  Encantamento = true, Incantamento = true, ["마법부여"] = true, ["附魔"] = true }

-- char's Enchanting skill: the highest reading under any of its names (Crafting.Skill), nil without one.
function DD.Skill(db, char)
  local c = type(db.profSkill) == "table" and db.profSkill[char]
  if type(c) ~= "table" then return nil end
  local best
  for name in pairs(c) do
    local s = DD.NAMES[name] and A.Crafting.Skill(db, char, name)
    if s and (not best or s > best) then best = s end
  end
  return best
end

-- Keep char's Enchanting skill from its profession list (GetProfessions), so it is known without the profession window
-- open (only that window records skills). Stored under the client's name with the reading's time kept: the level-up
-- planner's last seen profession stays the window's.
function DD.RecordSkill(db, char)
  if type(GetProfessions) ~= "function" or type(GetProfessionInfo) ~= "function" then return end
  local idx = { pcall(GetProfessions) } -- true, prof1, prof2, archaeology, fishing, cooking: nil where not learned
  if not idx[1] then return end
  local U = A.Util
  for k = 2, 6 do
    local ok, name, _, cur, max, _, _, line = false, nil, nil, nil, nil, nil, nil, nil
    if idx[k] ~= nil then ok, name, _, cur, max, _, _, line = pcall(GetProfessionInfo, idx[k]) end
    if ok and U.Readable(line) and DD.SKILL_LINES[line] and type(name) == "string" and U.Readable(name) and U.Readable(cur) then
      DD.NAMES[name] = true
      local _, e = A.LevelUp.Skill(db, char, name)
      max = U.Readable(max) and tonumber(max) or nil
      A.LevelUp.RecordSkill(db, char, name, cur, max, e and e.t or 0)
      -- a new reading reaches the cached Plan and Bags passes
      if not e or e.cur ~= tonumber(cur) or e.max ~= max then A.Data.Changed() end
      return
    end
  end
end

-- Enchanting skill needed to disenchant gear of this item level and quality (Classic's table, Warcraft Wiki
-- "Disenchanting"): 1 up to item level 20 (25 for rare gear), then 25 more per 5 levels (21-25: 25, 26-30: 50, ...
-- 56-60: 200), 225 above 60. quality nil: as uncommon. nil without a level.
function DD.SkillNeeded(ilvl, quality)
  if type(ilvl) ~= "number" then return nil end
  if ilvl <= 20 then return quality == 3 and 25 or 1 end
  return math.min(225, 25 * math.ceil((ilvl - 20) / 5))
end

-- Item facts, one entry per item id for the whole session, shared with the Vendor walk (VD.ItemInfo reads it
-- too, so the client is asked once and the strings are held once): { name, link, quality, ilvl, classID,
-- subclassID, equipLoc, vendor }, or nil, true while the client has not loaded the item. An item GetItemInfo
-- had to request is not asked again until its GET_ITEM_INFO_RECEIVED / ITEM_DATA_LOAD_RESULT (DD.ItemLoaded)
-- or DD.REQUEST_RETRY seconds later. An item the server does not know is the shared FAILED entry. Tests
-- replace DD.ItemInfo.
DD.REQUEST_RETRY = 600
local tool = {} -- Compute's memo (DD.SharedRows state)
local infoCache = {}
local FAILED = { vendor = 0 }
local gear = {} -- [itemID] = whether GetItemInfoInstant says armor or a weapon (true too when it cannot tell)
local requested = {} -- [itemID] = when GetItemInfo came back empty (the client asked the server for it)
local infoVersion = 0 -- bumped when a requested item arrives
-- The shared lookup. budget (optional, { left = n }) caps the GetItemInfo calls that come back unloaded.
function DD.LoadInfo(itemID, budget)
  local c = infoCache[itemID]
  if c then return c end
  local asked = requested[itemID]
  if asked and time() - asked < DD.REQUEST_RETRY then return nil, true end
  if budget and budget.left <= 0 then return nil, true end
  local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  if not get then return nil end
  local ok, name, link, quality, ilvl, _, _, _, _, equipLoc, _, sell, classID, subclassID = pcall(get, itemID)
  if not ok or type(quality) ~= "number" then -- not loaded yet: the client asked the server
    requested[itemID] = time()
    if budget then budget.left = budget.left - 1 end
    return nil, true
  end
  requested[itemID] = nil
  local info = { name = U.ReadableString(name, "item name"), link = U.ReadableString(link, "item link"), quality = quality,
    ilvl = ilvl, classID = classID, subclassID = subclassID, equipLoc = equipLoc, vendor = type(sell) == "number" and sell or 0 }
  infoCache[itemID] = info
  return info
end
-- The Enchanting walk's view: gear only. GetItemInfoInstant (no server request) rules out non-gear first.
function DD.ItemInfo(itemID)
  local g = gear[itemID]
  if g == nil then
    g = true
    local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if instant then
      local ok, _, _, _, _, _, classID = pcall(instant, itemID)
      if ok and type(classID) == "number" and classID ~= DD.ARMOR and classID ~= DD.WEAPON then g = false end
    end
    gear[itemID] = g
  end
  if not g then return nil end
  local c, loading = DD.LoadInfo(itemID)
  if c == FAILED then return nil end
  return c, loading
end
local frameMark, frameEnd, pendingOf = nil, nil, {} -- the walks' shared frame budget (budget below), the pages waiting
local pumping, waiting = false, {} -- our items being built over frames (DD.ExtraKeys), the walks to tell when they are
function DD.ResetInfo() infoCache, requested, gear = {}, {}, {} end -- test hook
function DD.ResetCache() -- test hook (a running walk stops)
  tool.walk, frameMark, pendingOf, pumping, waiting = nil, nil, {}, false, {}
  DD.ResetInfo()
  tool = {}
end

-- An item arrived from the server (success false: no such item). True when it was one DD.ItemInfo asked for.
function DD.ItemLoaded(itemID, success)
  if not (itemID and requested[itemID]) then return false end
  requested[itemID] = nil
  if success == false then infoCache[itemID] = FAILED end
  infoVersion = infoVersion + 1
  return true
end
function DD.InfoVersion() return infoVersion end
A.Events.Register("GET_ITEM_INFO_RECEIVED", function(_, itemID, success) DD.ItemLoaded(itemID, success) end)
A.Events.Register("ITEM_DATA_LOAD_RESULT", function(_, itemID, success) DD.ItemLoaded(itemID, success) end)

-- Can an item with these facts be disenchanted (armor or a weapon, green to epic, a slot that has a yield, not one the
-- client flags: Data/NoDisenchant.lua)? itemID: the item's id (nil: not known).
function DD.Disenchantable(info, itemID)
  if type(info) ~= "table" or type(info.quality) ~= "number" then return false end
  if itemID and A.NoDisenchant[itemID] then return false end
  if info.classID ~= DD.ARMOR and info.classID ~= DD.WEAPON then return false end
  if info.quality < 2 or info.quality > 4 then return false end
  if NO_DE_SLOT[info.equipLoc] then return false end
  if info.classID == DD.WEAPON and info.subclassID == FISHING_POLE then return false end
  return true
end

-- Yield of one disenchant: the player's measured casts of this quality and item level band from
-- Destroy.MIN_CASTS on, else the static table. { source = "measured"|"estimate", n (casts measured),
-- mats = { { id, chance, qty } } } or nil when neither is known. measuredOf(db, key) replaces
-- Destroy.Measured (a caller with many items reads the casts once, Destroy.MeasuredAll).
function DD.Yield(db, quality, ilvl, classID, measuredOf)
  local D = A.Destroy
  local m = (measuredOf or D.Measured)(db, D.KeyOf("de", nil, quality, ilvl))
  if m and m.n >= D.MIN_CASTS then
    local ids = {}
    for id in pairs(m.per) do ids[#ids + 1] = id end
    table.sort(ids)
    local mats = {}
    for _, id in ipairs(ids) do
      local chance = (m.casts[id] or m.n) / m.n
      mats[#mats + 1] = { id, chance, m.per[id] / chance, m.lo[id], m.hi[id] }
    end
    return { source = "measured", n = m.n, mats = mats }
  end
  local t = DD.TableYield(quality, ilvl, classID)
  if not t then return nil end
  return { source = "estimate", n = m and m.n or 0, mats = t }
end

-- Latest close of a candle table entry: price, age in days (relative to today), or nil.
local function latest(byDay, today)
  if type(byDay) ~= "table" then return nil end
  local best, price
  for day, c in pairs(byDay) do
    if type(day) == "number" and c.c and (not best or day > best) then best, price = day, c.c end
  end
  if not price then return nil end
  return price, math.max(0, today - best)
end

-- Price of an item key at one AH ("faction" | "blackwater"): price (copper), age in days (nil unknown).
-- Auctionator's current price belongs to the AH open now (the home faction one when closed); the other
-- AH is read from our candles of it (db.candles home, db.candlesBW Blackwater). d: the key parsed (Market.ParseKey,
-- or a candidate: kind and itemID), neutral: History.Neutral(); a walk passes both, read once.
function DD.PriceAt(key, ah, db, now, d, neutral)
  local H, M = A.History, A.Market
  d = d or M.ParseKey(key)
  if neutral == nil then neutral = H.Neutral() end
  if (ah == "blackwater") == neutral then
    local p = d.kind == "item" and H.Current(d.itemID) or nil
    p = p or H.PriceByKey(key)
    if p then return p, d.itemID and H.AuctionAge(d.itemID) or nil end
  end
  local candles = ah == "blackwater" and db.candlesBW or db.candles
  return latest((candles or {})[key], M.DayOf(now))
end

-- The AH ("faction" | "blackwater") where a material nets more after that AH's cut, with its price and age there: the
-- home AH unless the other pays strictly more. nil without a price at either.
local function bestAH(priceOf, key, home)
  local other = home == "blackwater" and "faction" or "blackwater"
  local hp, ha = priceOf(key, home)
  local op, oa = priceOf(key, other)
  local hn = hp and hp > 0 and hp * (1 - U.Cut(home)) or 0
  local on = op and op > 0 and op * (1 - U.Cut(other)) or 0
  if on > hn then return op, oa, other end
  if hn > 0 then return hp, ha, home end
  return nil
end

-- DE value at one AH: value (copper, after the cut; nil when no material has a price), mats = { { id,
-- chance, qty, low, high, price, age, ah, via (as DD.Worth's) } }, unpriced (materials without a price), age (oldest priced material, days),
-- and the value before the cut (unrounded: Verdict applies the cut itself). priceOf(key, ah) -> price, age. ah "best"
-- sells each material at the AH that nets more (its `ah`), each at that AH's cut; the gross is then of mixed AHs.
function DD.Value(yield, ah, priceOf)
  local best = ah == "best"
  local keep = 1 - U.Cut(ah)
  local home = best and (U.AH() or "faction") or nil
  local v, gross, mats, unpriced, age, any = 0, 0, {}, 0, nil, false
  local function look(id)
    if best then return bestAH(priceOf, tostring(id), home) end
    return priceOf(tostring(id), ah)
  end
  -- what a unit of id nets at its AH (the essences' two sizes compare there)
  local function netOf(id)
    local p, _, at = look(id)
    return p and p > 0 and p * (at and 1 - U.Cut(at) or keep) or nil
  end
  for i, m in ipairs(yield.mats) do
    local p, a, at, via
    if DD.EssenceTwin(m[1]) then via = select(2, DD.EssenceBest(m[1], 1, netOf)) end
    if via then
      p, a, at = look(via)
      p = DD.EssenceConvert(m[1], p) -- the price of one unit of m[1] as the other size
    else
      p, a, at = look(m[1])
    end
    mats[i] = { id = m[1], chance = m[2], qty = m[3], low = m[4] or m[3], high = m[5] or m[3], price = p, age = a, ah = at, via = via }
    if p and p > 0 then
      any = true
      v = v + m[2] * m[3] * p * (at and 1 - U.Cut(at) or keep)
      gross = gross + m[2] * m[3] * p
      if a and (not age or a > age) then age = a end
    else
      unpriced = unpriced + 1
    end
  end
  if not any then return nil, mats, unpriced end
  return math.floor(v), mats, unpriced, age, gross
end

-- Item keys to look at: Auctionator's keys (keys = an iterator or array; default History.Keys), plus
-- the items of our own records and the Sniper's hits (DD.ExtraKeys). Deduplicated.
function DD.CandidateKeys(db, now, keys)
  local out, seen = {}, {}
  local function add(k) if type(k) == "string" and not seen[k] then seen[k] = true; out[#out + 1] = k end end
  if keys == nil then keys = A.History.Keys() end
  if type(keys) == "function" then for k in keys do add(k) end
  elseif type(keys) == "table" then for _, k in ipairs(keys) do add(k) end end
  for _, k in ipairs(DD.ExtraKeys(db, now)) do add(k) end
  return out
end

-- The market of an item at ah (a material here, a craft's product in Crafting.Breakdown): DealMath.Market of its price
-- data and your own 24 h sell chance (SellChance), plus deposit = the deposit per unit of a 24 h post there
-- (Verdict.Deposit: your last one of the item, else the formula from its vendor price; nil when neither is known).
-- ctx ({ db, now }, a Compute's) keeps one per item and AH.
function DD.ItemMarket(id, ah, ctx)
  ctx.markets = ctx.markets or {}
  local mk = ah .. ":" .. id
  local m = ctx.markets[mk]
  if m then return m end
  local SC, V, H, DM = A.SellChance, A.Verdict, A.History, A.DealMath
  ctx.builds = ctx.builds or {}
  local b = ctx.builds[ah]
  if not b then b = SC.Build(ctx.db, ctx.now, ah); ctx.builds[ah] = b end
  m = DM.Market(DM.Quality(tostring(id), ctx.now, ah), SC.Chance(id, { build = b, now = ctx.now }))
  local learned = A.ItemStats.Cached("sa|dep", ctx.now, function() return V.LearnedDeposits(ctx.db.postings) end)
  m.deposit = V.Deposit(learned[id], H.VendorPrice(id), SC.HORIZON_DURATION, ah)
  ctx.markets[mk] = m
  return m
end

-- What one disenchant of yield brings at ah (the screener's DE value): value (copper; nil when no material is
-- trusted), mats = { { id, chance, qty, low, high, price (the realistic sell price; nil untrusted), sells (chance a
-- unit sells within DD.SELL_DAYS), worth (copper a unit brings: sells x net - (1 - sells) x deposit, net = price -
-- floor(price x cut)), via (the other size of an essence a unit is sold as when that brings more, DD.EssenceBest: price and
-- worth are then per unit of this one), reason (DealMath.Market's, untrusted only) } }, untrusted (materials without a trusted market),
-- full (the trusted materials' net when every unit sells: what value tends to over a longer sell time; nil with value).
-- marketOf(id, ah) -> m: { ok, reason, sell, demand, listed, own (nil | { chance }), deposit } (DD.ItemMarket).
function DD.Worth(yield, ah, marketOf)
  local DM, cut = A.DealMath, U.Cut(ah)
  -- one unit of id when units are sold: worth, price, chance to sell, net; else nil and its market (nil: none)
  local function unit(id, units)
    local m = marketOf(id, ah)
    if m and m.ok and m.sell and units > 0 then
      local p = DM.OwnScale(DM.Sold(m.demand, DD.SELL_DAYS, units, m.listed) / units, m, DD.SELL_DAYS)
      local net = m.sell - math.floor(m.sell * cut)
      return p * net - (1 - p) * (m.deposit or 0), m.sell, p, net
    end
    return nil, m
  end
  local function worthOf(id, units) return (unit(id, units)) end
  local v, full, mats, untrusted, any = 0, 0, {}, 0, false
  for i, y in ipairs(yield.mats) do
    local units = y[2] * y[3]
    local e = { id = y[1], chance = y[2], qty = y[3], low = y[4] or y[3], high = y[5] or y[3] }
    local id, sold = y[1], units -- the size of essence a unit is sold as: the better of the two (DD.EssenceBest)
    local via = DD.EssenceTwin(id) and units > 0 and select(2, DD.EssenceBest(id, units, worthOf)) or nil
    if via then id, sold = via, DD.EssenceConvert(y[1], units) end
    local w, sell, p, net = unit(id, sold) -- failed: w nil, sell the market (or nil)
    if w then
      e.price, e.sells, e.worth, e.via = sell, p, w, via
      if via then e.price, e.worth, net = DD.EssenceConvert(y[1], sell), DD.EssenceConvert(y[1], w), DD.EssenceConvert(y[1], net) end
      v, full = v + units * e.worth, full + units * net
      any = true
    else
      e.reason = sell and sell.reason or "noPrice"
      untrusted = untrusted + 1
    end
    mats[i] = e
  end
  if not any then return nil, mats, untrusted end
  return math.floor(v), mats, untrusted, math.floor(full)
end

-- The yield and value of a row come from one table per quality, item level and class, and per AH: the rows of a
-- Compute share them (ctx.yields, ctx.values and ctx.measuredOf; a ctx without them computes each time).
-- The materials of a row are shared with the rows of the same yield: read-only.
local function yieldFor(ctx, quality, ilvl, classID)
  local memoY = ctx.yields
  if not memoY then return DD.Yield(ctx.db, quality, ilvl, classID) end
  local k = quality .. ":" .. ilvl .. ":" .. tostring(classID)
  local y = memoY[k]
  if y == nil then y = DD.Yield(ctx.db, quality, ilvl, classID, ctx.measuredOf) or false; memoY[k] = y end
  return y or nil
end
-- { de (DD.Worth), mats, untrusted, full (DD.Worth's), today (DD.Value: the materials at today's prices, for the
-- would-be deals) }.
local function value(ctx, y, ah)
  local de, mats, untrusted, full = DD.Worth(y, ah, ctx.marketOf)
  return { de = de, mats = mats, untrusted = untrusted, full = full,
    today = untrusted > 0 and (DD.Value(y, ah, ctx.priceOf)) or nil }
end
local function valueFor(ctx, y, ah)
  local memoV = ctx.values
  if not memoV then return value(ctx, y, ah) end
  local per = memoV[y]
  if not per then per = {}; memoV[y] = per end
  local v = per[ah]
  if not v then v = value(ctx, y, ah); per[ah] = v end
  return v
end

-- Days since the listing of candidate c at ctx.ah was last seen: the price's own age (priceAge), but a gear variant
-- priced by Auctionator now reads its own key's newest day (DealMath.KeyAge; the item id's age is another
-- variant's). ctx: { ah, now, neutral (History.Neutral()) }.
function DD.ListingAge(c, ctx, priceAge)
  if c.kind == "gear" and (ctx.ah == "blackwater") == ctx.neutral then return A.DealMath.KeyAge(c.key, ctx.now) end
  return priceAge
end

-- An item key's parts without building a table (every walk reads every key): itemID, kind ("item" or "gear"),
-- variantKind ("g" or "gr") and variant; nil for a pet or a name key (as Market.ParseKey).
function DD.ItemKey(key)
  local id = string.match(key, "^%d+$")
  if id then return tonumber(id), "item" end
  local pre, gid, variant = string.match(key, "^(g[r]?):(%d+):(.+)$")
  if pre then return tonumber(gid), "gear", pre, variant end
  return nil
end

-- The price-independent part of a key: a candidate { key, kind, itemID, info, itemName, ilvl, y (the yield), id (one row
-- per id: a plain key and its "g:" key at the same level are one item; nil for a "gr:" key, one of a kind) }, or nil (not
-- gear, not disenchantable, no level or no yield); nil, "loading", itemID while the client has not loaded the item. The
-- candidate is ctx's scratch table, good until the next call. ctx: { db, ignoredItems, infoOf, yields, measuredOf }.
function DD.Candidate(key, ctx)
  local itemID, kind, variantKind, variant = DD.ItemKey(key)
  local marks = ctx.ignoredItems
  if not itemID or (marks and marks[itemID] ~= nil) then return nil end
  local info, loading = ctx.infoOf(itemID)
  if loading then return nil, "loading", itemID end
  if not DD.Disenchantable(info, itemID) then return nil end
  local ilvl = (variantKind == "g" and tonumber(variant)) or info.ilvl
  if type(ilvl) ~= "number" then return nil end
  local y = yieldFor(ctx, info.quality, ilvl, info.classID)
  if not y then return nil end
  local c = ctx.cand or {}
  ctx.cand = c
  c.key, c.kind, c.itemID, c.info, c.itemName, c.ilvl, c.y = key, kind, itemID, info, info.name or L["Item %s"]:format(itemID), ilvl, y
  c.id = variantKind ~= "gr" and itemID * 10000 + ilvl or nil
  return c
end

-- The row of a candidate at its prices: a deal (profit = DE value - price of at least 1c and ctx.minProfit, a listing
-- seen within DD.LISTING_DAYS), else nil. A would-be deal is ctx's scratch table with noData ("stale": its listing is
-- older; "thin": a material DealMath does not trust, at whose price today it would be a deal), true: counted, never a
-- row. A fresh listing that is no deal within DD.SELL_DAYS but would be one when every trusted unit sold (DD.Worth's
-- full: Plan's longer horizons) is a row with plan = true (and noData "thin" when it is a would-be deal too): Plan
-- weighs it, the page never shows it (DD.Compute). worst: the row it must rank before (DD.Before) to be kept; when it
-- does not, the result is ctx's scratch table (profit, margin, itemName, source, plan: enough to count it), true, and
-- no row is built. A plan row's profit is under the least a deal's is, so the deals always rank first.
-- ctx: { ah, now, neutral, priceOf(key, ah, c), marketOf(id, ah), ageOf(c, priceAge) (default DD.ListingAge),
-- minProfit, values }.
local function scratch(ctx, noData)
  local s = ctx.scratch or {}
  ctx.scratch = s
  s.noData, s.plan = noData, nil
  return s
end
function DD.RowOf(c, ctx, worst)
  local price, priceAge = ctx.priceOf(c.key, ctx.ah, c)
  if not (price and price > 0) then return nil end
  local y = c.y
  local v = valueFor(ctx, y, ctx.ah)
  local de, least = v.de, math.max(1, ctx.minProfit or 0)
  local profit = de and de - price
  local age, plan, thin
  if not (profit and profit >= least) then
    local today = v.today and v.today - price >= least
    local later = v.full and v.full - price >= least
    if not (today or later) then return nil end
    age = (ctx.ageOf or DD.ListingAge)(c, ctx, priceAge)
    local fresh = age and age <= DD.LISTING_DAYS
    local why = today and (fresh and "thin" or "stale") or nil
    if not (later and fresh) then
      if why then return scratch(ctx, why), true end
      return nil
    end
    plan, thin = true, why
  else
    age = (ctx.ageOf or DD.ListingAge)(c, ctx, priceAge)
    if not (age and age <= DD.LISTING_DAYS) then return scratch(ctx, "stale"), true end
  end
  if worst then
    local s = scratch(ctx, thin)
    s.profit, s.margin, s.itemName, s.source, s.plan = profit, profit / price, c.itemName, y.source, plan
    if not DD.Before(s, worst) then return s, true end
  end
  local info = c.info
  return { key = c.key, itemID = c.itemID, name = info.name, itemName = c.itemName, link = info.link,
    quality = info.quality, ilvl = c.ilvl, classID = info.classID, ah = ctx.ah,
    price = price, age = age, de = de, deFaction = valueFor(ctx, y, "faction").de, deBW = valueFor(ctx, y, "blackwater").de,
    profit = profit, margin = profit / price, source = y.source, n = y.n, mats = v.mats, untrusted = v.untrusted,
    plan = plan, noData = thin }
end

-- One row for an item key, or nil (DD.Candidate, then DD.RowOf); nil, "loading" while the client has not loaded the
-- item; nil, "stale" or "thin" for a would-be deal (DD.RowOf). ctx: as DD.RowOf's plus { db, infoOf }.
-- row.name is the item's real name (nil when unreadable); row.itemName falls back to "Item <id>" for display.
function DD.Evaluate(key, ctx)
  local c, why = DD.Candidate(key, ctx)
  if not c then return nil, why end
  local r, lite = DD.RowOf(c, ctx)
  if r and (lite or r.plan) then return nil, r.noData end
  return r
end

-- Label of a row's yield source: "measured 12" or "estimate". T: A.L (default) or A.EN.
function DD.SourceText(r, T)
  local L = T or L
  return r.source == "measured" and L["measured %s"]:format(r.n) or L["estimate"]
end

-- Best profit first, then the higher margin, then by name.
function DD.Before(a, b)
  if a.profit ~= b.profit then return a.profit > b.profit end
  if a.margin ~= b.margin then return a.margin > b.margin end
  return a.itemName < b.itemName
end
function DD.Rank(rows)
  table.sort(rows, DD.Before)
  return rows
end

-- ## Rows of a tool (DE here, Ledger/VendorDeals.lua too) ------------------------------------
-- o: { cand(key) -> candidate | nil, "loading", itemID (price-independent, a scratch table); row(cand, worst) -> row | nil
-- (or a scratch, true: it ranks after worst, see DD.RowOf); before(a, b) (the ranking); count(st, row) (a row's counts);
-- newSt() (zero counts; seen and loading are filled here); limit }.

-- acc = { top (the best o.limit rows, ranked), done (row ids seen), loadingIDs, loadingKeys, st }. Every row counts in
-- st; only the ones that rank in the top are built and kept.
local function newAcc(o) return { top = {}, done = {}, loadingIDs = {}, loadingKeys = {}, st = o.newSt() } end

-- r into the ranked top (at most limit rows), after the rows it ties with.
local function insert(top, r, before, limit)
  local lo, hi = 1, #top + 1
  while lo < hi do
    local mid = math.floor((lo + hi) / 2)
    if before(r, top[mid]) then hi = mid else lo = mid + 1 end
  end
  if lo > limit then return end
  table.insert(top, lo, r)
  if #top > limit then top[#top] = nil end
end

-- One key into acc. prior: an acc whose rows and loading items count already.
local function add(acc, key, o, prior)
  local c, why, itemID = o.cand(key)
  if c then
    local id = c.id or key -- a "gr:" key has no row id: it is its own (a key the walk meets twice is one row)
    if acc.done[id] or (prior and prior.done[id]) then return end
    local top, limit = acc.top, o.limit
    local r, lite = o.row(c, #top >= limit and top[limit] or nil)
    if not r then return end
    acc.done[id] = true
    o.count(acc.st, r)
    if not lite then insert(top, r, o.before, limit) end
  elseif why == "loading" then
    acc.loadingKeys[#acc.loadingKeys + 1] = key
    if not (acc.loadingIDs[itemID] or (prior and prior.loadingIDs[itemID])) then
      acc.loadingIDs[itemID] = true
      acc.st.loading = acc.st.loading + 1
    end
  end
end

-- Rows of keys (an array), ranked, at most o.limit, and the counts: no memo.
function DD.Rows(keys, o)
  local acc = newAcc(o)
  acc.st.seen = #keys
  for _, key in ipairs(keys) do add(acc, key, o) end
  return acc.top, acc.st
end

-- The page's rows, memoised in two parts (state: the tool's own table), as Ledger/SniperPicks.lua's walk. The walk over
-- Auctionator's keys runs in the background, DD.FRAME_MS of profiler time per frame between every walk running; until it
-- is done the page gets the last walk's rows when only o.soft moved, else (the first walk, or a new o.hard: rows priced
-- at another AH or with other settings are never shown) no rows and st.pending. DD.Subscribe's handlers hear when it is
-- done. A walk that fails is dropped (logged once): the next call starts another, until DD.MAX_FAILS of them in a row with
-- the same o.hard have failed: then no walk starts (a finished walk, another o.hard or DD.ResetCache starts the count over)
-- and the call returns st.failed, the last walk's rows when it has the same o.hard, else none. Every failed walk tells
-- the handlers (next frame), so a shown page asks again and gets there by itself.
-- A walk starts at once when o.hard (the db, the settings, the AH, the limit, ...) changes; when o.soft (Auctionator's
-- data and our candles by History.Stamp, the hour, the disenchants) changes, only o.ttl seconds after the last walk
-- started (the handlers are told then, so a shown page asks again), at once after a walk that found no rows and nothing
-- loading (the panel opened before the first scan); without a soft change, while History.Stamp cannot follow
-- Auctionator's updates, every o.ttl seconds. Nothing is kept per key between walks (the items' facts stay in
-- DD.ItemInfo's cache). Items arriving from the server (o.info moves) evaluate only the keys that were loading. Our
-- records' items and the Sniper's hits outside Auctionator's keys (o.extraKeys(); History.Has: in Auctionator's keys)
-- are added per o.extras (the records and hits versions), so a record never walks Auctionator's keys again. o: as
-- above plus name (told to the handlers), module, now. The rows are shared: read-only but for order.
DD.FRAME_MS = 8 -- profiler ms per frame the walks may take together (a frame at 60 fps is about 16 ms)
DD.MAX_FAILS = 3 -- consecutive failed walks of one tool with the same o.hard before it stops starting walks (state.fails)
DD.FAILED = L["Couldn't read Auctionator's prices for deals. Switch AH, change the deal settings or reload to try again."] -- st.failed, no rows
DD.STALE = L["Couldn't refresh the deals, these are from the last look."] -- st.failed, last rows shown
DD.SELF_FOUND = L["Self-Found: this character cannot buy on the AH, so there are no deals here."] -- st.selfFound
local listeners = {}

-- fn(name) after every finished walk ("de" or "vendor"), and o.ttl after an Auctionator update a walk waits for.
function DD.Subscribe(fn) listeners[#listeners + 1] = fn end

local function notify(name)
  for _, fn in ipairs(listeners) do
    local ok, err = pcall(fn, name)
    if not ok and A.UI and A.UI.LogOnce then A.UI.LogOnce("deals-sub", "a deals handler failed: " .. tostring(err)) end
  end
end

-- The end of this frame's DD.FRAME_MS, shared by every walk (an AH switch runs the DE and the vendor walk), from from
-- (default: now) when this call opens it (fresh). A frame is one GetTime value; without GetTime each call is its own.
local function budget(clock, from)
  local mark = GetTime and GetTime()
  if mark ~= nil and mark == frameMark then return frameEnd, false end
  frameMark, frameEnd = mark, (from or clock()) + DD.FRAME_MS
  return frameEnd, true
end

-- Keys of our own records' items and of the Sniper's hits (they may be missing from Auctionator's keys). wait: the
-- name of a page's walk ("de" or "vendor"), in game: our items are built over frames when they are not cached, and
-- this returns nil until they are (the handlers are told wait then, DD.Subscribe); without it they are built at once.
local function pump(db, now)
  if pumping then return end
  pumping = true
  local function step()
    local clock = debugprofilestop
    local ok, map = pcall(function()
      local stop = budget(clock)
      return A.Market.OurItemsStep(db, now, function() return clock() >= stop end)
    end)
    if ok and not map and A.DB.ready then C_Timer.After(0, step); return end
    pumping = false
    local names = waiting
    waiting = {}
    if not ok then
      if A.UI and A.UI.LogOnce then A.UI.LogOnce("deals-extras", "our items for the deals failed: " .. tostring(map)) end
      return
    end
    for name in pairs(names) do notify(name) end
  end
  C_Timer.After(0, step)
end

function DD.ExtraKeys(db, now, wait)
  local out = {}
  local M = A.Market
  if wait and C_Timer and debugprofilestop and not M.OurItemsReady(db, now) then
    waiting[wait] = true
    pump(db, now)
    return nil
  end
  local ok, _, order = pcall(M.OurItems, db, now)
  if ok and type(order) == "table" then for _, it in ipairs(order) do out[#out + 1] = it.key end end
  if A.Sniper then for _, h in ipairs(A.Sniper.Hits()) do out[#out + 1] = tostring(h.itemID) end end
  return out
end

-- Up to KEY_CHUNK more of Auctionator's keys into w.keys; w.src is nil once it has given them all.
local KEY_CHUNK = 512
local function collect(w)
  local src, keys = w.src, w.keys
  local n = #keys
  for _ = 1, KEY_CHUNK do
    local k = src()
    if k == nil then w.src = nil; w.acc.st.seen = n; return end
    if type(k) == "string" then n = n + 1; keys[n] = k end
  end
end

-- Keys of w until the frame's budget is spent (the walk that opens it takes at least one key); true while keys are left.
-- The first slices copy Auctionator's keys (w.src), a chunk per frame while History.Stamp follows its updates, else at once.
-- A copy over frames is not safe against adds: Auctionator adds keys during a scan before the stamp moves, so the
-- iterator may repeat a key (the walk dedupes it, see add) or skip one (the next walk has it). A stamp that moved
-- starts the copy over. Then the walk's setup (o.prep: steps that cannot stop at the budget), one step per frame that
-- this walk opens and never in the frame it starts in, before the first key.
local function slice(w, o, clock, from)
  local stop, fresh
  if clock then stop, fresh = budget(clock, from) end
  while w.src do
    local stamp, follows = A.History.Stamp()
    if stamp ~= w.stamp then -- Auctionator's table moved under the iterator
      w.stamp, w.keys, w.src = stamp, {}, A.History.Keys()
    end
    if stop and follows and not w.atomic and not fresh and clock() >= stop then return true end
    fresh = false
    collect(w)
  end
  while w.prep do
    if stop and (from or not fresh) then return true end
    local k = w.prepI + 1
    w.prepI = k
    w.prep[k]()
    if k >= #w.prep then w.prep = nil end
    if stop then return true end
  end
  local keys, acc, i, n = w.keys, w.acc, w.i, #w.keys
  while i < n do
    if stop and not fresh and clock() >= stop then break end
    fresh = false
    i = i + 1
    add(acc, keys[i], o)
  end
  w.i = i
  return i < n
end

-- A walk of state failed (err, logged once): the next call walks again, until DD.MAX_FAILS in a row with the same hard key
-- (state.fails), then DD.SharedRows returns st.failed and starts none. Every failure tells the handlers next frame (never
-- inside the Compute that started the walk), so a shown page asks again and reaches the give-up by itself: at most
-- DD.MAX_FAILS walks, as none starts once it is given up.
local function failed(state, o, err)
  state.walk = nil
  local f = state.fails
  if not (f and f.hard == o.hard) then f = { hard = o.hard, n = 0 }; state.fails = f end
  f.n = f.n + 1
  if A.UI and A.UI.LogOnce then A.UI.LogOnce("deals-walk", "a deals walk failed: " .. tostring(err)) end
  local name = o.name
  if C_Timer then C_Timer.After(0, function() notify(name) end) end
end

-- One frame of walk w (slice); no profiler clock or timers (tests): to the end at once. The last key publishes w as
-- state.last and tells the handlers next frame, never inside the Compute that started the walk.
local function advance(state, w, from)
  if state.walk ~= w then return end -- replaced or reset
  local o = w.o
  if not (A.Modules.On(o.module) and A.DB.ready) then state.walk = nil; return end
  local clock = C_Timer and debugprofilestop
  local ok, more = pcall(slice, w, o, clock, from)
  if not ok and w.src and not w.atomic then -- a copy over frames failed: logged, then once more, all at once
    if A.UI and A.UI.LogOnce then A.UI.LogOnce("deals-copy", "copying Auctionator's keys for the deals failed, trying once more: " .. tostring(more)) end
    ok, more = pcall(function() w.atomic, w.keys, w.src = true, {}, A.History.Keys(); return slice(w, o, clock, from) end)
  end
  if not ok then return failed(state, o, more) end
  if more then C_Timer.After(0, function() advance(state, w) end); return end
  state.walk, state.fails, w.keys, w.o = nil, nil, nil, nil
  state.last = w
  local name = o.name
  if C_Timer then C_Timer.After(0, function() notify(name) end) else notify(name) end
end

-- The key list is copied before the walk (Auctionator may add keys while it runs, and next() over a table that grows is
-- undefined): at once when it is an array, else by slice over the first frames (see slice).
local function start(state, o)
  local from = debugprofilestop and debugprofilestop()
  local keys, src = {}, nil
  local got, iter = pcall(A.History.Keys)
  if not got then return failed(state, o, iter) end
  if type(iter) == "function" then src = iter
  elseif type(iter) == "table" then for _, k in ipairs(iter) do if type(k) == "string" then keys[#keys + 1] = k end end end
  local w = { hard = o.hard, soft = o.soft, t = o.now, info = o.info, o = o, keys = keys, src = src, stamp = (A.History.Stamp()),
    i = 0, acc = newAcc(o), prep = o.prep and o.prep() or nil, prepI = 0 }
  w.acc.st.seen = #keys
  state.walk = w
  advance(state, w, from)
end

-- The ranked rows of a and b, at most limit (a first on ties).
local function merge(a, b, before, limit)
  local out, i, j = {}, 1, 1
  while #out < limit and (a[i] or b[j]) do
    if b[j] and (not a[i] or before(b[j], a[i])) then out[#out + 1] = b[j]; j = j + 1
    else out[#out + 1] = a[i]; i = i + 1 end
  end
  return out
end

-- True while a DE call or a vendor call of Plan or the AH panel waits on a walk (no rows yet, st.pending): Plan says so
-- too. page: the Vendor page's own call too (VendorDeals.Compute's opts.page), which waits under o.pendingKey
-- "vendorPage" so its wait (its own Min profit or Max price walk) never tells Plan a walk runs.
function DD.Pending(page)
  local vendor = A.Modules.On("vendor")
  return (pendingOf.de and A.Modules.On("disenchant")) or (pendingOf.vendor and vendor) or (page and pendingOf.vendorPage and vendor) or false
end

-- o: { name (the handlers told), pendingKey (the DD.Pending flag the call's wait sets; default name), module, ttl, now,
-- info, hard, soft, extras, extraKeys, newSt, ... } (see VendorDeals.Compute).
function DD.SharedRows(state, o)
  local _, follows = A.History.Stamp()
  local w = state.last
  local fresh = w and w.hard == o.hard
  if fresh then
    local st, age = w.acc.st, o.now - w.t
    local empty = #w.acc.top == 0 and st.loading == 0
    fresh = (w.soft == o.soft and (follows or age < o.ttl)) or (not empty and age < o.ttl)
  end
  local gaveUp = false
  if not fresh then
    local function given() local f = state.fails; return f ~= nil and f.hard == o.hard and f.n >= DD.MAX_FAILS end
    if not (state.walk and state.walk.hard == o.hard) and not given() then start(state, o) end
    gaveUp = given()
    w = state.last -- the last walk until the new one is done, when only its soft part is old
    if not (w and w.hard == o.hard) then
      local st = o.newSt()
      if gaveUp then
        pendingOf[o.pendingKey or o.name] = nil
        st.failed = true
      else
        pendingOf[o.pendingKey or o.name] = true
        st.pending = true
      end
      return {}, st
    end
  elseif w.soft ~= o.soft and not w.due and C_Timer then
    -- Auctionator's data moved inside o.ttl: tell the handlers when a walk may start, so a shown page asks again
    w.due = true
    local name = o.name
    C_Timer.After(math.max(0, o.ttl - (o.now - w.t)), function() if state.last == w and not state.walk then notify(name) end end)
  end
  if w.info ~= o.info and w.hard == o.hard then
    local acc = w.acc
    local again = acc.loadingKeys
    acc.loadingKeys, acc.loadingIDs, acc.st.loading, w.info = {}, {}, 0, o.info
    for _, key in ipairs(again) do add(acc, key, o) end
  end
  pendingOf[o.pendingKey or o.name] = nil
  local sig = table.concat({ o.extras, w.info, gaveUp and "failed" or "" }, "|")
  local m = state.memo
  if m and m.walk == w and m.sig == sig then return m.rows, m.st end
  local extraKeys = o.extraKeys()
  if not extraKeys then -- our items are being built over frames (DD.ExtraKeys): the walk's rows until then
    local rows, st
    if m and m.walk == w then rows, st = m.rows, m.st else rows, st = w.acc.top, w.acc.st end
    if (st.failed or false) ~= gaveUp then -- the note follows this call's give-up, on a copy: these counts are shared
      local c = {} -- (the memo's may carry it from a give-up that a walk at another hard key has since cleared)
      for k, v in pairs(st) do c[k] = v end
      c.failed, st = gaveUp or nil, c
    end
    return rows, st
  end
  local extra, seen, H = {}, {}, A.History
  for _, k in ipairs(extraKeys) do
    if type(k) == "string" and not seen[k] and not H.Has(k) then seen[k] = true; extra[#extra + 1] = k end
  end
  local x = newAcc(o)
  for _, key in ipairs(extra) do add(x, key, o, w.acc) end
  local st = o.newSt()
  for k, v in pairs(w.acc.st) do st[k] = v + (x.st[k] or 0) end
  st.seen = w.acc.st.seen + #extra
  local rows = merge(w.acc.top, x.top, o.before, o.limit)
  if gaveUp then st.failed = true end
  state.memo = { walk = w, sig = sig, rows = rows, st = st }
  return rows, st
end

-- Every deal at one AH, ranked, at most DD.LIMIT. opts: { db, now, ah (default the open AH, else faction), keys, infoOf,
-- priceOf(key, ah) -> price, age, marketOf(id, ah) (default DD.ItemMarket), ageOf(c, ctx, priceAge) (default
-- DD.ListingAge), limit, plan (the plan rows too, DD.RowOf: after the deals, within the same limit; for Plan) }.
-- Returns rows, { seen (keys looked at), rows (every deal, the ones past the limit too), measured (of those rows),
-- stale and thin (would-be deals, DD.RowOf), plan (plan rows that are no would-be deal), loading (items still loading
-- from the server), pending (a walk for the first time or for new settings runs: no rows yet; failed: its walks keep
-- failing, DD.MAX_FAILS of them: the last rows or none) }.
-- The page's call (no db, now, keys, infoOf or priceOf given) is memoised (DD.SharedRows): the walk over Auctionator's
-- keys starts at once for a new AH, minimum deal profit or limit, and DD.TTL seconds after the last one for
-- Auctionator's data (History.Stamp), the hour or the measured disenchants (db.destroys); the rest also follows the
-- records, the Sniper's hits (Sniper.HitsVersion) and the items loaded (DD.InfoVersion).
DD.TTL = 60

local function countDE(st, r)
  if r.noData then st[r.noData] = st[r.noData] + 1; return end
  if r.plan then st.plan = st.plan + 1; return end
  st.rows = st.rows + 1
  if r.source == "measured" then st.measured = st.measured + 1 end
end
local function newDESt() return { seen = 0, rows = 0, measured = 0, loading = 0, stale = 0, thin = 0, plan = 0 } end

-- The deals of rows (DD.Compute's): rows itself when no plan row is among them, else a copy without those.
local function deals(rows, st)
  for i, r in ipairs(rows) do
    if r.plan then
      local out = {}
      for j = 1, i - 1 do out[j] = rows[j] end
      for j = i + 1, #rows do if not rows[j].plan then out[#out + 1] = rows[j] end end
      return out, st
    end
  end
  return rows, st
end

function DD.Compute(opts)
  opts = opts or {}
  if not A.Modules.On("disenchant") then return {}, newDESt() end
  if U.SelfFound() then -- a Self-Found character cannot buy on the AH (FAL-656): no deals, no walk
    local st = newDESt()
    st.selfFound = true
    return {}, st
  end
  local shared = not (opts.db or opts.now or opts.keys or opts.infoOf or opts.priceOf)
  local db, now = opts.db or A.DB.Get(), opts.now or time()
  local measuredAll
  local neutral = A.History.Neutral()
  local ctx = { db = db, now = now, ah = opts.ah or U.AH() or "faction", neutral = neutral, infoOf = opts.infoOf or DD.ItemInfo,
    ignoredItems = db.ignoredItems and next(db.ignoredItems) and db.ignoredItems or nil,
    priceOf = opts.priceOf or function(key, ah, d) return DD.PriceAt(key, ah, db, now, d, neutral) end,
    ageOf = opts.ageOf, minProfit = A.Market.MinDealProfit(db.settings), yields = {}, values = {},
    measuredOf = function(_, key) measuredAll = measuredAll or A.Destroy.MeasuredAll(db); return measuredAll[key] end }
  ctx.marketOf = opts.marketOf or function(id, ah) return DD.ItemMarket(id, ah, ctx) end
  local o = { cand = function(key) return DD.Candidate(key, ctx) end, row = function(c, worst) return DD.RowOf(c, ctx, worst) end,
    before = DD.Before, count = countDE, newSt = newDESt, limit = opts.limit or DD.LIMIT }
  if not shared then
    local rows, st = DD.Rows(DD.CandidateKeys(db, now, opts.keys), o)
    if opts.plan then return rows, st end
    return deals(rows, st)
  end
  local stamp = A.History.Stamp()
  o.name, o.module, o.ttl, o.now, o.info = "de", "disenchant", DD.TTL, now, infoVersion
  o.hard = table.concat({ tostring(db), ctx.ah, ctx.minProfit, o.limit, A.IgnoredItems.Sig(db) }, ":")
  o.soft = table.concat({ stamp, math.floor(now / 3600), tostring(db.destroys), #(db.destroys or {}) }, ":")
  o.extras = table.concat({ A.Data.version, db.nextId or 0, A.Sniper.HitsVersion() }, ":")
  o.extraKeys = function() return DD.ExtraKeys(db, now, o.name) end
  -- the walk's markets read SellChance's build at both AHs (a row carries both DE values): its parts and the two builds
  -- a frame each before the first key, so none of them lands in a key's frame (DD.ItemMarket finds them in ctx.builds)
  if not opts.marketOf then
    o.prep = function()
      local SC = A.SellChance
      local steps = SC.Steps(db, now)
      for _, ah in ipairs({ ctx.ah, ctx.ah == "blackwater" and "faction" or "blackwater" }) do
        steps[#steps + 1] = function()
          ctx.builds = ctx.builds or {}
          ctx.builds[ah] = ctx.builds[ah] or SC.Build(db, now, ah)
        end
      end
      return steps
    end
  end
  if opts.plan then return DD.SharedRows(tool, o) end
  return deals(DD.SharedRows(tool, o))
end

-- Shopping list entry for a row: the item by its exact real name, bought at or below its DE value; nil
-- while the name is not loaded (a placeholder name would search for nothing).
function DD.Spec(r)
  if type(r.name) ~= "string" or r.name == "" then return nil end
  return { searchString = r.name, isExact = true, maxPrice = r.de }
end

-- The click on a row: the item goes on the Auctionator list DD.LIST_NAME (max = its DE value), with
-- the AH open or closed, so it shows on Auctionator's Shopping tab. Returns "list", count, or nil, reason.
function DD.Act(r)
  local spec = DD.Spec(r)
  if not spec then return nil, L["name not loaded yet"] end
  local n, err = A.History.AddToShoppingList(DD.LIST_NAME, spec)
  if n then return "list", n end
  return nil, err
end
