-- Recipe sources (AHL-220): for a recipe item, where to learn it, which of your characters know it or can learn
-- it, what one craft makes and after how many crafts the recipe has paid for itself. Pure Lua (offline tests).
--
-- The static rows (Data/RecipeSources.lua, generated) give each recipe item's profession, skill, the spell it
-- teaches (the recipe id), product and materials, and where original Classic sold or dropped it. Those Classic
-- sources are not checked in Forever: they read "Classic data" until the recipe is seen at a vendor in game.
-- Saved data:
--   AHLEDGER_DB.recipeSeen[recipe itemID][npcID] = { n = vendor name, z = zone, c = price in copper (nil when it
--     costs something else), cur = other currency name, amt = its amount, t = last seen }: filled on MERCHANT_SHOW
--     (Recorder/Recipes.lua); it overrides the static source. At most MAX_SEEN vendors per recipe, newest kept.
--   AHLEDGER_DB.knownRecipes[char][recipeID] = true: recipes the character has learned, from its profession
--     window scans (Recorder/Recipes.lua).
local A = AHLedger
local RS = {}
A.RecipeSources = RS

RS.MAX_SEEN = 3
RS.KIND = { v = "vendor", d = "drop", q = "quest", f = "forever" }

local decoded = {}

-- The static row of a recipe item, decoded: { itemID, prof, skill, kind, spell, out, outQty, reagents =
-- { { itemID, count } }, cost, vendors = { npcID }, mobs = { { npcID, chance % } }, mobCount, quest } or nil.
function RS.Static(itemID)
  local D = A.RecipeData
  local raw = D and type(itemID) == "number" and D.recipes[itemID]
  if not raw then return nil end
  local row = decoded[itemID]
  if row then return row end
  row = { itemID = itemID, prof = D.profs[raw[1]], skill = raw[2], kind = RS.KIND[raw[3]], spell = raw[4],
    out = raw[5], outQty = raw[6], cost = raw[8], vendors = raw[9], mobCount = raw[11], quest = raw[12] }
  if raw[7] then
    row.reagents = {}
    for i = 1, #raw[7], 2 do row.reagents[#row.reagents + 1] = { raw[7][i], raw[7][i + 1] } end
  end
  if raw[10] then
    row.mobs = {}
    for i = 1, #raw[10], 2 do row.mobs[#row.mobs + 1] = { raw[10][i], raw[10][i + 1] } end
  end
  decoded[itemID] = row
  return row
end

-- The vendors that sold a recipe item in game, newest first: { { npc, name, zone, price, currency, amount, t } }.
function RS.Seen(db, itemID)
  local s = type(db.recipeSeen) == "table" and db.recipeSeen[itemID]
  if type(s) ~= "table" then return nil end
  local out = {}
  for npc, e in pairs(s) do
    if type(e) == "table" then
      out[#out + 1] = { npc = npc, name = e.n, zone = e.z, price = e.c, currency = e.cur, amount = e.amt, t = e.t or 0 }
    end
  end
  if #out == 0 then return nil end
  table.sort(out, function(a, b) if a.t ~= b.t then return a.t > b.t end return tostring(a.npc) < tostring(b.npc) end)
  return out
end

-- The recipe item as the summary shows it: the static row with what was seen in game over it. seen (when a
-- vendor sold it) makes it a vendor recipe at the lowest gold price seen; confirmed = seen in game. nil when the
-- item is neither in the data nor seen.
function RS.Get(db, itemID)
  local st, seen = RS.Static(itemID), RS.Seen(db, itemID)
  if not seen then return st end
  local row = {}
  for k, v in pairs(st or { itemID = itemID }) do row[k] = v end
  row.kind, row.seen, row.confirmed, row.cost = "vendor", seen, true, nil
  row.mobs, row.mobCount, row.quest, row.vendors = nil, nil, nil, nil
  for _, s in ipairs(seen) do
    if type(s.price) == "number" and s.price > 0 and (not row.cost or s.price < row.cost) then row.cost = s.price end
  end
  return row
end

-- Records one recipe item on a merchant's list. info: { name, zone, price, currency, amount }.
function RS.RecordSeen(db, itemID, npc, info, now)
  if type(itemID) ~= "number" or npc == nil or type(info) ~= "table" then return false end
  if type(db.recipeSeen) ~= "table" then db.recipeSeen = {} end
  local s = db.recipeSeen[itemID]
  if type(s) ~= "table" then s = {}; db.recipeSeen[itemID] = s end
  s[npc] = { n = info.name, z = info.zone, c = (type(info.price) == "number" and info.price > 0) and info.price or nil,
    cur = info.currency, amt = info.amount, t = now }
  local n, oldest, oldT = 0, nil, nil
  for k, e in pairs(s) do
    n = n + 1
    local t = type(e) == "table" and e.t or 0
    if k ~= npc and (not oldT or t < oldT) then oldest, oldT = k, t end
  end
  if n > RS.MAX_SEEN and oldest ~= nil then s[oldest] = nil end
  return true
end

function RS.MarkKnown(db, char, recipeID)
  if type(char) ~= "string" or type(recipeID) ~= "number" then return end
  if type(db.knownRecipes) ~= "table" then db.knownRecipes = {} end
  local k = db.knownRecipes[char]
  if type(k) ~= "table" then k = {}; db.knownRecipes[char] = k end
  k[recipeID] = true
end

-- ## Who knows it --------------------------------------------------------------------------------------------

-- Your characters the summary asks about: those with a profession reading or a known recipe, sorted.
function RS.Chars(db)
  local set, out = {}, {}
  for _, store in ipairs({ db.profSkill, db.knownRecipes }) do
    if type(store) == "table" then for c in pairs(store) do if type(c) == "string" then set[c] = true end end end
  end
  for c in pairs(set) do out[#out + 1] = c end
  table.sort(out)
  return out
end

-- fn(row) -> true when char knows the row's recipe: our scans (knownRecipes, the recipe cache's knowers) or
-- Mastercraft's list of char's recipes.
function RS.Knower(db, char)
  local own = type(db.knownRecipes) == "table" and db.knownRecipes[char]
  own = type(own) == "table" and own or nil
  local mc = A.Mastercraft and A.Mastercraft.CharData and A.Mastercraft.CharData(char)
  return function(row)
    local id = row.spell
    if not id then return false end
    if own and own[id] then return true end
    local rec = type(db.recipes) == "table" and db.recipes[id]
    if type(rec) == "table" and type(rec.kb) == "table" and rec.kb[char] then return true end
    local list = mc and mc.known and row.prof and mc.known[row.prof]
    return type(list) == "table" and list[id] == true
  end
end

-- known, can: the characters (of chars, default RS.Chars) that know the row's recipe, and those that do not but
-- have its profession at the skill it needs. knowers: optional { [char] = RS.Knower fn } reused across rows.
function RS.Who(db, row, chars, knowers)
  local known, can = {}, {}
  for _, c in ipairs(chars or RS.Chars(db)) do
    local k = knowers and knowers[c]
    if not k then k = RS.Knower(db, c); if knowers then knowers[c] = k end end
    if k(row) then known[#known + 1] = c
    elseif row.prof and row.skill then
      local s = A.Crafting.Skill(db, c, row.prof)
      if type(s) == "number" and s >= row.skill then can[#can + 1] = c end
    end
  end
  return known, can
end

-- ## Profit and payback ----------------------------------------------------------------------------------------

-- The craft the recipe teaches as Crafting.Breakdown reads it: the recipe cache's copy when a profession window
-- stored it, else the static product and materials. nil for recipes with no product (enchants).
function RS.Recipe(db, row)
  local rec = row.spell and type(db.recipes) == "table" and db.recipes[row.spell]
  if type(rec) == "table" and type(rec.o) == "number" and type(rec.r) == "table" and #rec.r > 0 then return rec end
  if row.out and row.reagents and #row.reagents > 0 then
    return { o = row.out, q = row.outQty or 1, r = row.reagents, p = row.prof }
  end
  return nil
end

-- What the recipe costs you: the lower of its Auctionator price (ahPrice) and the vendor price. nil without either.
function RS.Price(row, ahPrice)
  local p = type(ahPrice) == "number" and ahPrice > 0 and ahPrice or nil
  local v = type(row.cost) == "number" and row.cost > 0 and row.cost or nil
  if p and v then return math.min(p, v) end
  return p or v
end

-- Crafts until the recipe has paid for itself, or nil (no price, or a craft makes nothing).
function RS.Payback(price, profit)
  if type(price) ~= "number" or price <= 0 or type(profit) ~= "number" or profit <= 0 then return nil end
  return math.ceil(price / profit)
end

-- { profit, price, payback } of the row; profit nil when a price is missing or it makes no item. buy, sell:
-- Crafting.Chains; ahPrice(itemID) -> the recipe item's Auctionator price.
function RS.Quote(db, row, buy, sell, ahPrice)
  local rec = RS.Recipe(db, row)
  local profit
  if rec then
    local bd = A.Crafting.Breakdown(rec, buy, nil, sell)
    profit = bd.profit
  end
  local price = RS.Price(row, ahPrice and ahPrice(row.itemID))
  return { profit = profit, price = price, payback = RS.Payback(price, profit) }
end

-- ## Text ----------------------------------------------------------------------------------------------------

local function npcText(id)
  local n = A.RecipeData and A.RecipeData.npcs[id]
  if not n then return nil end
  local zone = n[2] and A.RecipeData.zones[n[2]]
  return zone and (n[1] .. " (" .. zone .. ")") or n[1]
end

local function costText(price, currency, amount)
  if type(price) == "number" and price > 0 then return " for " .. A.Util.CoinsShort(price) end
  if currency then return " for " .. (amount and (amount .. " ") or "") .. currency end
  return ""
end

-- One line: where to learn it. classic = true when it is the Classic data's guess, not seen in Forever.
function RS.WhereText(row)
  if row.seen then
    local s = row.seen[1]
    local where = s.zone and (tostring(s.name or "a vendor") .. " (" .. s.zone .. ")") or tostring(s.name or "a vendor")
    local more = #row.seen > 1 and string.format(", +%d more", #row.seen - 1) or ""
    return "Sold by " .. where .. costText(s.price, s.currency, s.amount) .. more, false
  end
  if row.kind == "vendor" then
    local names = {}
    for _, id in ipairs(row.vendors or {}) do names[#names + 1] = npcText(id) end
    local first = names[1] or "a vendor"
    local more = #names > 1 and string.format(", +%d more", #names - 1) or ""
    return "Sold by " .. first .. costText(row.cost) .. more, true
  end
  if row.kind == "drop" then
    local m = row.mobs and row.mobs[1]
    local who = m and npcText(m[1])
    if not who then return "Drops in the world", true end
    local n = row.mobCount or #row.mobs
    return "Drops from " .. who .. string.format(" %.1f%%", m[2]) .. (n > 1 and string.format(", +%d more", n - 1) or ""), true
  end
  if row.kind == "quest" then
    local q = A.RecipeData.quests[row.quest]
    local who = q and q[1] and npcText(q[1])
    return who and ("Quest from " .. who) or "Quest reward", true
  end
  return "New in Forever: no vendor seen yet", false
end

-- Character list for a line: "A, B" or "A, B +3".
function RS.Names(chars, all, max)
  local names = {}
  max = max or 3
  for i, c in ipairs(chars) do
    if i > max then names[#names] = names[#names] .. " +" .. (#chars - max); break end
    names[#names + 1] = A.Inventory.ShortName(c, all)
  end
  return table.concat(names, ", ")
end

-- ## Views -------------------------------------------------------------------------------------------------------

-- What a recipe item's tooltip shows, or nil when it is not a profession recipe we know of: { row, where, classic,
-- known = {chars}, can = {chars}, chars, profit, price, payback }.
function RS.ForTooltip(db, itemID, ahPrice)
  local row = RS.Get(db, itemID)
  if not row then return nil end
  local chars = RS.Chars(db)
  local known, can = RS.Who(db, row, chars)
  local where, classic = RS.WhereText(row)
  local buy, sell = A.Crafting.Chains(db)
  local q = RS.Quote(db, row, buy, sell, ahPrice)
  return { row = row, where = where, classic = classic, known = known, can = can, chars = chars,
    profit = q.profit, price = q.price, payback = q.payback }
end

-- The Can learn list: recipe items one of your characters does not know yet and has the skill for, in the
-- professions your characters have. Rows { itemID, itemName, prof, skill, chars = {can learn}, who, where,
-- classic, kind, profit, price, payback }. nameOf(itemID) -> name or nil (still loading).
function RS.CanLearnRows(db, buy, sell, ahPrice, nameOf)
  local D = A.RecipeData
  local rows = {}
  if not D then return rows end
  local chars = RS.Chars(db)
  local profs = {}
  for _, c in ipairs(chars) do
    for _, p in ipairs(D.profs) do
      if type(A.Crafting.Skill(db, c, p)) == "number" then profs[p] = true end
    end
  end
  local knowers = {}
  for itemID in pairs(D.recipes) do
    local st = RS.Static(itemID)
    if profs[st.prof] then
      local row = RS.Get(db, itemID)
      local _, can = RS.Who(db, row, chars, knowers)
      if #can > 0 then
        local q = RS.Quote(db, row, buy, sell, ahPrice)
        local where, classic = RS.WhereText(row)
        rows[#rows + 1] = { itemID = itemID, itemName = nameOf and nameOf(itemID) or nil, prof = row.prof, skill = row.skill,
          chars = can, who = RS.Names(can, chars, 2), where = where, classic = classic, kind = row.kind,
          profit = q.profit, price = q.price, payback = q.payback }
      end
    end
  end
  return rows
end
