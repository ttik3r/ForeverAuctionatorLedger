-- Craft stocks (AHL-66): the craft side of Targets (Ledger/Targets.lua). A target with no set whose item has a
-- cached recipe is refilled by crafting, only while the craft still profits by your own numbers. Pure Lua.
-- Craft fields of a Targets row (AHLEDGER_DB.targets.items[itemID]):
--   recipe  recipe key (spell id) to craft it with
--   extra   crafts asked for with /fal craftlist on top of the target; crafts of the item recorded after extraT
--           count against them, so they leave the list once made
-- Stock = units held by every character not ignored (bags, bank, mail snapshots) + units on open postings.
-- Missing = keep - stock; crafts = missing / units per craft, rounded up.
-- Profit per craft = the craft loop's realised profit per crafted unit sold (Ledger/CraftLoop.lua) x units
-- per craft when you have sold crafted units, else market value after the AH cut - reagent cost (cost basis,
-- else market value). A target's crafts go on the list only while that profit is above 0; extra crafts are
-- the player's own request and always go on.
-- Reagents for those crafts, merged across items, minus the reagents held (bags, bank, mail; units listed
-- on the AH are for sale and do not count), go on the shopping list "Ledger Targets" (Targets.Refresh).
local A = AHLedger
local CS = {}
A.CraftStock = CS

CS.KEEP_CHOICES = { 5, 10, 20, 40, 80 } -- the Keep menu in the profession window

local function count(v)
  v = tonumber(v)
  if v and v == v and v >= 1 and v < 1e6 then return math.floor(v) end
end

local function entries(db) return A.Targets.Items(db) end

local function changed() if A.Data and A.Data.Changed then A.Data.Changed() end end

local function tidy(list, id)
  local e = list[id]
  if e and not e.keep and not e.extra then list[id] = nil end
end

-- Recipe for an item: the stored key when it still makes the item, else the lowest key that does.
-- all: Crafting.AllRecipes(db) (computed when nil). Returns key, recipe or nil.
function CS.Recipe(db, itemID, key, all)
  all = all or A.Crafting.AllRecipes(db)
  if key ~= nil then
    local rec = all[key] or all[tonumber(key)]
    if type(rec) == "table" and rec.o == itemID then return all[key] and key or tonumber(key), rec end
  end
  local best
  for k, rec in pairs(all) do
    if type(rec) == "table" and rec.o == itemID and (best == nil or tostring(k) < tostring(best)) then best = k end
  end
  if best ~= nil then return best, all[best] end
end

-- Units of itemID crafted after t (db.crafts is in time order: walk back from the newest).
local function craftedSince(db, itemID, t)
  local list, units = db.crafts or {}, 0
  for i = #list, 1, -1 do
    local c = list[i]
    if type(c) ~= "table" or type(c.t) ~= "number" or c.t <= t then break end
    if c.itemID == itemID then units = units + (tonumber(c.qty) or 0) end
  end
  return units
end

-- Extra crafts still wanted for an entry: asked for minus crafts made since (q = units per craft).
function CS.Extra(db, itemID, e, q)
  local n = e and count(e.extra)
  if not n then return 0 end
  local made = math.floor(craftedSince(db, itemID, e.extraT or 0) / (q or 1) + 0.5)
  return math.max(0, n - made)
end

-- /fal craftlist: n more crafts of itemID on the list, on top of the target. Returns the extra crafts now
-- wanted, or nil on bad input.
function CS.AddCrafts(db, itemID, n, recipe, now)
  n = count(n)
  if type(itemID) ~= "number" or not n then return nil end
  local list = entries(db)
  local e = list[itemID] or {}
  list[itemID] = e
  if recipe ~= nil then e.recipe = recipe end
  local _, rec = CS.Recipe(db, itemID, e.recipe)
  e.extra = CS.Extra(db, itemID, e, rec and rec.q) + n
  e.extraT = now or time()
  e.t = e.extraT
  changed()
  return e.extra
end

-- Drop the extra crafts of one item, or of every item when itemID is nil. Returns how many entries changed.
function CS.ClearExtras(db, itemID)
  local list, n = entries(db), 0
  for id, e in pairs(list) do
    if (itemID == nil or id == itemID) and e.extra then
      e.extra, e.extraT, e.t = nil, nil, time()
      tidy(list, id)
      n = n + 1
    end
  end
  if n > 0 then changed() end
  return n
end

-- Units per item: inv = bags, bank and mail of every character not ignored; listed = units on open postings.
function CS.Holdings(db, now)
  local inv, listed = {}, {}
  local Q = A.Query
  for char, t in pairs(db.inv or {}) do
    if not Q.IsIgnored(char) then
      for _, loc in ipairs(A.Inventory.LOCS) do
        for id, n in pairs(t[loc] or {}) do inv[id] = (inv[id] or 0) + n end
      end
    end
  end
  for char, m in pairs(A.Inventory.ListedByChar(db, now)) do
    if not Q.IsIgnored(char) then
      for id, n in pairs(m) do listed[id] = (listed[id] or 0) + n end
    end
  end
  return inv, listed
end

-- Profit of one craft. src: { marketOf(id), costOf(id), loop (CraftLoop.Compute result or false), cut }.
-- Returns profit, source ("realised": your sales and the costs recorded on your crafts; "sales": your sales,
-- with some crafts' reagents at today's market (CraftLoop `estimated`); "estimate": market after the cut -
-- reagents), or nil, reason ("no price": the product or a reagent has no price).
function CS.Profit(rec, src)
  local q = tonumber(rec.q) or 1
  local it = src.loop and src.loop.byID and src.loop.byID[rec.o]
  local units = it and math.min(it.sold or 0, it.made or 0) or 0
  if it and it.profit and units > 0 then return math.floor(it.profit / units * q + 0.5), it.estimated and "sales" or "realised" end
  local market = src.marketOf(rec.o)
  if not (type(market) == "number" and market > 0) then return nil, "no price" end
  local cost = 0
  for _, e in ipairs(rec.r or {}) do
    local p = src.costOf(e[1]) or src.marketOf(e[1])
    if not (type(p) == "number" and p >= 0) then return nil, "no price" end
    cost = cost + p * e[2]
  end
  local sell = math.floor(market * q * (1 - (src.cut or A.Util.Cut())))
  return math.floor(sell - cost + 0.5), "estimate"
end

-- The craft loop over all history (realised profit per item), once per data version.
function CS.Loop(db, now)
  return A.Data.Memo(db, "craftStockLoop", function(d)
    local ok, r = pcall(A.CraftLoop.Compute, d, "all", nil, now)
    return ok and r or false
  end)
end

-- Rows and reagents of the Targets rows with no set (a set row is bought as the item itself; only its extra crafts
-- count here). opts (tests): marketOf, costOf, loop, nameOf, cut.
-- Returns { rows = { { itemID, name, keep, held, listed, stock, missing, crafts, extra, make, profit, source,
--   recipe, onList, why } } by name, reagents = { { itemID, want, held, need } } by id (need > 0 only),
--   want = { [itemID] = units the crafts on the list use, held or not } }.
-- why: nil when on the list, else "no recipe", "stocked", "no price", "no profit" or "reagents held".
local function compute(db, now, opts)
  opts = opts or {}
  local R = { rows = {}, reagents = {}, want = {} }
  local list = entries(db)
  if next(list) == nil then return R end
  now = now or time()
  local all = A.Crafting.AllRecipes(db)
  local inv, listed = CS.Holdings(db, now)
  local loop = opts.loop
  if loop == nil then loop = CS.Loop(db, now) end
  local src = {
    marketOf = opts.marketOf or function(id) return A.Market.FairPrice(id, now) end,
    costOf = opts.costOf or function(id) return (A.Cost.Basis(db, { itemID = id })) end,
    loop = loop, cut = opts.cut,
  }
  local nameOf = opts.nameOf or A.Market.NameOf
  local want, order = R.want, {}
  for id, e in pairs(list) do
    local keep = not e.set and e.keep or nil
    local key, rec = CS.Recipe(db, id, e.recipe, all)
    local held, onAH = inv[id] or 0, listed[id] or 0
    local r = { itemID = id, keep = keep, held = held, listed = onAH, stock = held + onAH, recipe = key }
    r.name = nameOf(id) or (rec and rec.n) or ("Item " .. id)
    r.missing = keep and math.max(0, keep - r.stock) or 0
    local q = rec and tonumber(rec.q) or 1
    r.crafts = r.missing > 0 and math.ceil(r.missing / q - 1e-9) or 0
    r.extra = CS.Extra(db, id, e, q)
    r.make = 0
    if not rec then
      r.why = "no recipe"
    else
      r.profit, r.source = CS.Profit(rec, src)
      local refill = r.crafts > 0 and r.profit and r.profit > 0
      r.make = (refill and r.crafts or 0) + r.extra
      if r.crafts > 0 and not r.profit then r.why = "no price"
      elseif r.crafts > 0 and not refill then r.why = "no profit"
      elseif r.make == 0 then r.why = "stocked" end
      if r.make > 0 then
        for _, g in ipairs(rec.r or {}) do
          if not want[g[1]] then want[g[1]] = 0; order[#order + 1] = g[1] end
          want[g[1]] = want[g[1]] + g[2] * r.make
        end
      end
      if r.profit == nil then r.source = nil end
    end
    R.rows[#R.rows + 1] = r
    r.rec = rec
  end
  local need = {}
  for _, id in ipairs(order) do
    local h = inv[id] or 0
    if want[id] > h then
      need[id] = want[id] - h
      R.reagents[#R.reagents + 1] = { itemID = id, want = want[id], held = h, need = want[id] - h }
    end
  end
  table.sort(R.reagents, function(a, b) return a.itemID < b.itemID end)
  for _, r in ipairs(R.rows) do
    if r.make > 0 then
      for _, g in ipairs(r.rec.r or {}) do if need[g[1]] then r.onList = true end end
      if not r.onList then r.why = r.why or "reagents held" end
    end
    r.rec = nil
  end
  table.sort(R.rows, function(a, b)
    if a.name ~= b.name then return a.name < b.name end
    return a.itemID < b.itemID
  end)
  return R
end

-- Without opts the result is cached per data version (record, target and recipe changes all call
-- Data.Changed), inventory stamp and hour (prices), so the debounced refresh after a bag settle that changed
-- nothing is cheap. Shared and read-only.
function CS.Compute(db, now, opts)
  if opts then return compute(db, now, opts) end
  now = now or time()
  local key = "craftStock|" .. A.Inventory.Stamp() .. "|" .. math.floor(now / 3600)
  return A.Data.Memo(db, key, function() return compute(db, now) end)
end

-- Short reason text for the view and the slash command.
CS.WHY_TEXT = { ["no recipe"] = "no recipe cached", stocked = "stocked", ["no price"] = "price unknown",
  ["no profit"] = "craft loses money", ["reagents held"] = "reagents held" }

function CS.Status(r)
  if r.onList then
    if r.why == "no profit" or r.why == "no price" then return "extra only (" .. CS.WHY_TEXT[r.why] .. ")" end
    return "yes"
  end
  return CS.WHY_TEXT[r.why] or "no"
end

-- ## Slash commands ---------------------------------------------------------------------------------------

-- Item id from a link, an id or a name (a cached recipe's product first, then the client's item cache).
function CS.ResolveItem(db, text)
  text = (text or ""):match("^%s*(.-)%s*$")
  if text == "" then return nil end
  local id = A.Util.ItemIDFromLink(text) or (text:match("^%d+$") and tonumber(text))
  if id then return id end
  local want = text:lower()
  local best
  for _, rec in pairs(A.Crafting.AllRecipes(db)) do
    if type(rec) == "table" and type(rec.o) == "number" then
      local name = A.Market.NameOf(rec.o) or rec.n
      if type(name) == "string" and name:lower() == want and (not best or rec.o < best) then best = rec.o end
    end
  end
  if best then return best end
  return A.Purchase and A.Purchase.IDForName and A.Purchase.IDForName(text) or nil
end

-- "<item link | id | name> <n | clear>" -> itemID, n (number) or false (clear); nil when unreadable.
function CS.ParseCommand(db, arg)
  arg = A.Util.ReadableString(arg, "slash") or ""
  local item, last = arg:match("^(.-)%s+(%S+)%s*$")
  if not item then return nil end
  local n
  if last:lower() == "clear" or last == "0" then n = false else n = count(last) end
  if n == nil then return nil end
  local id = CS.ResolveItem(db, item)
  if not id then return nil end
  return id, n
end

-- /fal craftlist [<item> <n> | clear]: n more crafts' reagents on the list; without arguments, push the list now.
function CS.SlashList(arg)
  local db = A.DB.Get()
  arg = arg or ""
  if arg:lower():match("^%s*(.-)%s*$") == "clear" then
    CS.ClearExtras(db)
    return A.Print("extra crafts cleared from \"" .. A.Targets.LIST_NAME .. "\"")
  end
  if arg ~= "" then
    local id, n = CS.ParseCommand(db, arg)
    if not (id and n) then return A.Print("/fal craftlist <item link, id or name> <crafts> | clear") end
    local key = CS.Recipe(db, id)
    if key == nil then return A.Print("no recipe cached for " .. (A.Market.NameOf(id) or ("item " .. id)) .. ": open its profession window first") end
    CS.AddCrafts(db, id, n, key, time())
  end
  local items, err, _, skipped = A.Targets.Refresh(true)
  if not items then return A.Print("shopping list not updated: " .. tostring(err)) end
  A.Print(string.format("\"%s\": %d items to buy%s", A.Targets.LIST_NAME, items,
    (skipped or 0) > 0 and string.format(" (%d names still loading)", skipped) or ""))
end
