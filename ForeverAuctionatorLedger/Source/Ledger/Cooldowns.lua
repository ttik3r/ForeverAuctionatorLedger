-- Profession cooldown tracker (AHL-68, FAL-442). The recipe scan (Recorder/Recipes.lua) records each cooldown recipe a
-- character knows as an absolute time: AHLEDGER_DB.cooldowns[char][id] = { name, readyAt, len, est }, kept while the
-- cooldown is ready. len = the cooldown's length in seconds (the client's, else the longest time left seen, est = true).
-- id is the recipe id (or the recipe name when the client gives no id). Shows in `/fal cd`, as one ready line at login
-- (the Profession cooldown alerts module) and, priced, in the Crafts tool's Transmutes list (CD.Rows: profit per
-- cooldown and per day, and for a recipe nobody knows yet the days its price takes to pay back). Pure functions, no frames.
local A = FAL
local L = A.L
local CD = {}
A.Cooldowns = CD

-- Seconds left as text: "ready", "45s", "12m", "3h 12m", "2d 5h".
function CD.Left(sec)
  sec = math.floor(tonumber(sec) or 0)
  if sec <= 0 then return L["ready"] end
  if sec >= 86400 then return L["%sd %sh"]:format(math.floor(sec / 86400), math.floor(sec % 86400 / 3600)) end
  if sec >= 3600 then return L["%sh %sm"]:format(math.floor(sec / 3600), math.floor(sec % 3600 / 60)) end
  if sec >= 60 then return L["%sm"]:format(math.floor(sec / 60)) end
  return L["%ss"]:format(sec)
end

-- Record one cooldown recipe: remaining = the seconds left on it, len = the cooldown's length in seconds when the client
-- gives it. A known cooldown recipe is kept while it is ready (its entry says so: readyAt in the past, idle = true), so the
-- list can price it. A recipe with nothing left and no length that was never recorded is not a cooldown recipe: nothing is
-- stored. An idle entry is not news: the login line and /fal cd leave it out until a cooldown runs on it again.
-- The length is the client's (len), unless it is shorter than the time left seen, which cannot be. Without it the length is
-- guessed (est = true) only when the scan sees a cooldown start: the entry was ready before this scan, so the time left is
-- about the whole length. A first sighting, or an entry from before lengths were kept ({ name, readyAt }) with time left,
-- gets no length until then. A guess only grows toward the real length.
function CD.Record(db, char, id, name, remaining, now, len)
  if not (db and char and id) then return end
  local left = tonumber(remaining) or 0
  len = tonumber(len)
  if len and (len <= 0 or left > len + 1) then len = nil end
  local list = db.cooldowns and db.cooldowns[char]
  local e = list and list[id]
  if type(e) ~= "table" then e = nil end
  if not e then
    if left <= 0 and not len then return end
    db.cooldowns = db.cooldowns or {}
    list = db.cooldowns[char] or {}
    db.cooldowns[char] = list
    e = {}
    list[id] = e
  end
  local wasReady = type(e.readyAt) == "number" and e.readyAt <= now -- before it is overwritten
  e.name = name or e.name or tostring(id)
  if left > 0 then e.readyAt, e.idle = now + left, nil
  else e.readyAt, e.idle = math.min(tonumber(e.readyAt) or now, now), true end -- the client says it is ready now
  if len then e.len, e.est = len, nil
  elseif left > 0 then
    if e.len and not e.est and left > e.len + 1 then e.len = nil end -- a saved length shorter than the time left
    if e.len and e.est then
      if left > e.len then e.len = left end
    elseif not e.len and wasReady then e.len, e.est = left, true end
  end
end

-- Forget one cooldown (the entry is removed; nothing else changes).
function CD.Forget(db, char, id)
  local list = db and db.cooldowns and db.cooldowns[char]
  if not list then return end
  list[id] = nil
  if next(list) == nil then db.cooldowns[char] = nil end
end

-- Rows { char, id, name, readyAt, ready, len, est, idle }, ready ones first, then the soonest to be ready. len (seconds,
-- nil until known) is the cooldown's length; est = it is a guess from the time left when the cooldown was seen starting;
-- idle = a scan saw it ready and nothing has run on it since (kept for pricing, left out of the login line and /fal cd).
-- The characters on the other side of the Hardcore line (U.Unreachable) are left out.
function CD.List(db, now)
  local rows = {}
  for char, list in pairs((db and db.cooldowns) or {}) do
    for id, e in pairs(A.Util.Unreachable(char) and {} or list) do
      if type(e) == "table" and type(e.readyAt) == "number" then
        rows[#rows + 1] = { char = char, id = id, name = e.name, readyAt = e.readyAt, ready = e.readyAt <= now,
          len = type(e.len) == "number" and e.len > 0 and e.len or nil, est = e.est == true, idle = e.idle == true }
      end
    end
  end
  table.sort(rows, function(a, b)
    if a.ready ~= b.ready then return a.ready end
    if a.readyAt ~= b.readyAt then return a.readyAt < b.readyAt end
    if a.char ~= b.char then return a.char < b.char end
    return tostring(a.name) < tostring(b.name)
  end)
  return rows
end

-- Recipes that share one cooldown (the client has no call for it): all Alchemy transmutes in the recipe data, spell id ->
-- group key. Mooncloth stands alone. The key is the same for every character; the groups below are per character.
CD.SHARED = {}
for _, spell in ipairs({ 11479, 11480, 17187, 17559, 17560, 17561, 17562, 17563, 17564, 17565, 17566, 25146 }) do
  CD.SHARED[spell] = "transmute"
end
-- Cooldown crafts that share their cooldown with none (FAL-562): Mooncloth. With CD.SHARED, the crafts CD.IsCraft knows
-- without asking the client.
CD.ALONE = { [18560] = true }
local GROUP_LABEL = { transmute = function() return L["Transmutes"] end }

-- The cooldowns as the player counts them: { char, key, label, members, readyAt, ready, idle } per character, one for
-- each set of recipes that share a cooldown. members = CD.List rows. A group is a known one (CD.SHARED, by recipe id),
-- else running recipes of one character with the same length whose time ends within 2 s of each other (a shared
-- cooldown is the same on each of its recipes). readyAt = the latest of its members (the cooldown is over when all
-- are); idle = every member is idle. label: the group's name for a known one, else its first recipe's name. Ready
-- ones first, then the soonest, like CD.List.
function CD.Groups(db, now)
  local out, by, running = {}, {}, {}
  for _, r in ipairs(CD.List(db, now)) do
    local key = CD.SHARED[r.id]
    local g = key and by[r.char .. "\0" .. key]
    if not g and not key and not r.ready then
      for _, o in ipairs(running[r.char] or {}) do
        if o.len == r.len and math.abs(o.readyAt - r.readyAt) <= 2 then g = o.g; break end
      end
    end
    if not g then
      g = { char = r.char, key = key, members = {}, readyAt = r.readyAt, idle = true }
      out[#out + 1] = g
      if key then by[r.char .. "\0" .. key] = g end
      if not key and not r.ready then
        running[r.char] = running[r.char] or {}
        table.insert(running[r.char], { len = r.len, readyAt = r.readyAt, g = g })
      end
    end
    g.members[#g.members + 1] = r
    if r.readyAt > g.readyAt then g.readyAt = r.readyAt end
    if not r.idle then g.idle = false end
  end
  for _, g in ipairs(out) do
    g.ready = g.readyAt <= now
    g.label = g.key and GROUP_LABEL[g.key]() or tostring(g.members[1].name)
  end
  table.sort(out, function(a, b)
    if a.ready ~= b.ready then return a.ready end
    if a.readyAt ~= b.readyAt then return a.readyAt < b.readyAt end
    if a.char ~= b.char then return a.char < b.char end
    return a.label < b.label
  end)
  return out
end

-- Lines for `/fal cd`: "Name - Char - ready" or "Name - Char - 3h 12m", one per cooldown (recipes that share one are
-- one line), without the ones a scan found ready that nothing has run on since.
function CD.Lines(db, now)
  local out = {}
  for _, g in ipairs(CD.Groups(db, now)) do
    if not g.idle then out[#out + 1] = string.format("%s - %s - %s", g.label, g.char, CD.Left(g.readyAt - now)) end
  end
  return out
end

-- The one ready line for login: nil when nothing is ready (a cooldown several recipes share is named once).
function CD.ReadyLine(db, now)
  local names = {}
  for _, g in ipairs(CD.Groups(db, now)) do
    if not g.ready then break end -- ready ones come first
    if not g.idle then names[#names + 1] = g.label .. " (" .. g.char .. ")" end
  end
  if #names == 0 then return nil end
  return L["Profession cooldown ready: %s."]:format(table.concat(names, ", "))
end

-- ## Profit ---------------------------------------------------------------------------------------------------------

local DAY = 86400

-- Profit per day of a craft made every time its cooldown (len seconds) ends, rounded to copper; nil without either.
function CD.PerDay(profit, len)
  if type(profit) ~= "number" or type(len) ~= "number" or len <= 0 then return nil end
  return math.floor(profit * DAY / len + 0.5)
end

-- Days of cooldown profit (perDay copper a day) that earn back a recipe's price, rounded up, at least 1; nil when either is
-- missing or the craft makes no money. The recipe is learned once, so its price is paid once; later cooldowns are profit.
function CD.PaybackDays(price, perDay)
  if type(price) ~= "number" or price <= 0 or type(perDay) ~= "number" or perDay <= 0 then return nil end
  return math.max(1, math.ceil(price / perDay))
end

-- A spell's base cooldown in seconds as the client gives it, memoised (the recipe data names a thousand spells).
CD.baseLen = {}
local function baseLen(spell)
  local v = CD.baseLen[spell]
  if v == nil then
    v = A.Recipes.BaseSeconds(spell)
    CD.baseLen[spell] = v
  end
  return v
end

-- Whether a recipe spell is a cooldown craft (FAL-562): it shares a cooldown (CD.SHARED), stands alone (CD.ALONE) or the
-- client gives the spell a base cooldown. The level up planner never plans one and buys its product as a reagent.
function CD.IsCraft(spell)
  if type(spell) ~= "number" then return false end
  return CD.SHARED[spell] ~= nil or CD.ALONE[spell] == true or baseLen(spell) > 0
end

-- Rows of the Transmutes list (FAL-615). Returns timers, recipes:
-- timers: one row per cooldown of each character (CD.Groups), then, when unlearned is true, the cooldown recipes of the
-- recipe data (any profession) that none of your characters knows yet.
-- recipes: one row per cooldown recipe: those your characters know (each once, chars = who knows it) and, when unlearned
-- is true, the recipe data's: the unlearned rows of timers (the same tables) and those a character knows that has no
-- cooldown recorded yet.
-- buy, sell: Crafting.Chains; ahPrice(itemID) -> the Auctionator price of a recipe item; nameOf(itemID) -> a recipe
-- item's name or nil (loading). favor: RS.FavorRate, to price a recipe a vendor sells for Merchant's Favor (its gold
-- value is the price when lowest).
-- Row: { id, kind = "known" | "unlearned", char (a known timer), chars (a known recipe), name, itemID (the product),
-- readyAt, ready (timers), len, est, profit (copper per craft after the AH cut, nil without prices), cost, net (what the
-- product sells for after the cut), value (the product's price per unit), perDay, reason (why there is no profit), units
-- (the product's units per craft) and reagents ({ { itemID, count } }, the recipe's materials); recipe rows add
-- recipeItemID (the recipe item, when the recipe data has one); unlearned rows add price (what the recipe costs),
-- payback (days), prof, skill, where, classic, source }. Unsorted.
-- A known timer stands for all the recipes of one character that share a cooldown (CD.Groups): the one that earns the
-- most per day (others = how many more share it), with the group's time. An unlearned recipe that shares a cooldown with
-- one you know has payback from gain = its per day minus the best known one's (no payback when it adds nothing), and
-- sibling names that one.
function CD.Rows(db, now, buy, sell, ahPrice, nameOf, unlearned, favor)
  local C, RS = A.Crafting, A.RecipeSources
  local rows, recipes, byKey, byRecipe, byName = {}, {}, {}, {}, nil
  local function quote(rec)
    local q = byRecipe[rec]
    if not q then
      local bd = C.Breakdown(rec, buy, nil, sell) -- no parts: the recipe's own reagents, not SkillUp's sub-crafts (FAL-505)
      q = { profit = bd.profit, cost = bd.cost, net = bd.net, reason = bd.reason, itemID = rec.o, units = rec.q or 1, reagents = rec.r,
        value = bd.unitSell }
      byRecipe[rec] = q
    end
    return q
  end
  local function recipeOf(id, name)
    local own = db.recipes
    if type(own) ~= "table" then return nil end
    local rec = type(id) == "number" and own[id]
    if type(rec) == "table" then return rec end
    if not byName then -- an entry keyed by name (the client gave no recipe id): match the cached recipe by name
      byName = {}
      for _, r in pairs(own) do if type(r) == "table" and type(r.n) == "string" then byName[r.n] = r end end
    end
    return byName[name]
  end
  local knownSpell, siblingBest = {}, {}
  for _, g in ipairs(CD.Groups(db, now)) do
    local best, bestQ
    for _, c in ipairs(g.members) do
      local rec = recipeOf(c.id, c.name)
      local q = rec and quote(rec)
      c.q, c.perDay = q, q and CD.PerDay(q.profit, c.len)
      if type(c.id) == "number" then knownSpell[c.id] = true end
      local key = type(c.id) == "number" and c.id or tostring(c.name)
      local k = byKey[key]
      if not k then
        k = { kind = "known", name = tostring(c.name), itemID = q and q.itemID, len = c.len, est = c.est, perDay = c.perDay,
          profit = q and q.profit, cost = q and q.cost, net = q and q.net, value = q and q.value, group = g.key, units = q and q.units,
          reagents = q and q.reagents, reason = q and q.reason or L["not cached: open its profession window"], chars = {} }
        byKey[key] = k
        recipes[#recipes + 1] = k
      elseif c.len and (not k.len or (k.est and not c.est)) then
        k.len, k.est, k.perDay = c.len, c.est, c.perDay -- the client's length over a guess
      end
      k.chars[#k.chars + 1] = g.char
      -- the group's best: the most per day, else a priced one, else the first
      if not best or (c.perDay or -1) > (best.perDay or -1) or (not best.perDay and not c.perDay and q and q.profit and not (bestQ and bestQ.profit)) then
        best, bestQ = c, q
      end
    end
    local q = bestQ
    rows[#rows + 1] = { kind = "known", char = g.char, name = tostring(best.name), itemID = q and q.itemID, readyAt = g.readyAt,
      ready = g.ready, len = best.len, est = best.est, profit = q and q.profit, cost = q and q.cost, net = q and q.net,
      perDay = best.perDay, others = #g.members - 1, group = g.key, units = q and q.units, reagents = q and q.reagents,
      reason = q and q.reason or L["not cached: open its profession window"] }
    if g.key and best.perDay and best.perDay > (siblingBest[g.key] and siblingBest[g.key].perDay or 0) then
      siblingBest[g.key] = { perDay = best.perDay, name = tostring(best.name) }
    end
  end
  local D = unlearned and RS.Data()
  if D then
    local chars = RS.Chars(db)
    local knowers, skills = {}, {}
    for itemID, raw in pairs(D.recipes) do
      -- a known recipe's recipe item: the data's item that teaches its spell (the lowest id when several do)
      local k = knownSpell[raw[4]] and byKey[raw[4]]
      if k and (not k.recipeItemID or itemID < k.recipeItemID) then k.recipeItemID = itemID end
      -- cheapest tests first: a product and materials, a spell no recorded cooldown names, one the client gives a cooldown
      local len = raw[5] and raw[7] and not knownSpell[raw[4]] and baseLen(raw[4]) or 0
      if len > 0 then
        local row = RS.Get(db, itemID)
        local known = RS.Who(db, row, chars, knowers, skills)
        local rec = RS.Recipe(db, row)
        if rec and #known > 0 then
          -- known, with no cooldown recorded yet: in the recipes, not the timers
          local q = quote(rec)
          recipes[#recipes + 1] = { kind = "known", name = rec.n or (nameOf and nameOf(itemID)) or L["Item %s"]:format(itemID),
            itemID = q.itemID, recipeItemID = itemID, len = len, perDay = CD.PerDay(q.profit, len), profit = q.profit, cost = q.cost,
            net = q.net, value = q.value, group = CD.SHARED[raw[4]], units = q.units, reagents = q.reagents, reason = q.reason,
            chars = known }
        elseif rec then
          local q = quote(rec)
          local amt = favor and RS.FavorCost(row, favor.name)
          local favorGold = amt and math.floor(amt * favor.gold + 0.5)
          local price = RS.Price(row, ahPrice and ahPrice(itemID), favorGold)
          local perDay = CD.PerDay(q.profit, len)
          -- a recipe that shares its cooldown with one you know only adds what it earns over that one
          local sib = CD.SHARED[raw[4]] and siblingBest[CD.SHARED[raw[4]]]
          local gain = perDay and (sib and perDay - sib.perDay or perDay)
          local where, classic = RS.WhereText(row)
          local u = { kind = "unlearned", name = nameOf and nameOf(itemID) or L["Item %s"]:format(itemID), itemID = q.itemID,
            recipeItemID = itemID, len = len, profit = q.profit, cost = q.cost, net = q.net, value = q.value, reason = q.reason, perDay = perDay,
            price = price, payback = CD.PaybackDays(price, gain), gain = gain, sibling = sib and sib.name, group = CD.SHARED[raw[4]],
            favor = amt, favorGold = favorGold, prof = row.prof, skill = row.skill, where = where,
            classic = classic, source = RS.SourceLabel(row) }
          rows[#rows + 1] = u
          recipes[#recipes + 1] = u
        end
      end
    end
  end
  for i, r in ipairs(rows) do r.id = i end
  local n = #rows
  for _, r in ipairs(recipes) do
    if not r.id then n = n + 1; r.id = n end
  end
  return rows, recipes
end

-- The Profession cooldown alerts module (A.Modules, "cooldowns"): off, nothing records a cooldown, the login line is
-- not printed and the Ledger page shows no list. Cooldowns recorded before stay in the saved data.
function CD.Enabled() return A.Modules.On("cooldowns") end

-- Once per login: the ready line when the module is on and something is ready, else nil.
CD.shown = false
function CD.Login(db, now)
  if CD.shown then return nil end
  CD.shown = true
  if not CD.Enabled() then return nil end
  return CD.ReadyLine(db, now)
end

A.Events.Register("PLAYER_LOGIN", function()
  if not (A.DB and A.DB.ready) then return end
  local line = CD.Login(A.DB.Get(), time())
  if line then A.Print(line) end
end)
