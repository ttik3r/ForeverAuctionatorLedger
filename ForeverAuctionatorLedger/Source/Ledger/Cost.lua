-- Cost basis per item (copper per unit), in priority order:
--   1. manual override (AHLEDGER_DB.costOverrides[itemKey])
--   2. weighted average of our own recorded purchases, all time, account-wide
--   3. "crafted": average reagent cost of our recorded crafts of the item (Crafts.CostOf: the cost recorded on
--      each craft when it was made; older crafts without one at today's market)
--   4. what Mastercraft recorded as paid (read-only from its saved variables, if loaded)
-- Pure Lua: runs offline in tests.
local A = AHLedger
local L = A.L
local U, M = A.Util, A.Market
local Cost = {}
A.Cost = Cost

Cost.SOURCE_LABEL = { override = L["manual"], purchases = L["purchases"], crafted = L["crafted"], mastercraft = "Mastercraft" }

-- Stable key for an item: itemID when known, else "n:<name>".
function Cost.Key(item)
  if item.itemID then return tostring(item.itemID) end
  return item.name and ("n:" .. item.name) or nil
end

function Cost.Override(db, item)
  local key = Cost.Key(item)
  local v = key and db.costOverrides and db.costOverrides[key]
  return type(v) == "number" and v >= 0 and v or nil
end

-- copper nil or < 0 clears the override.
function Cost.SetOverride(db, item, copper)
  local key = Cost.Key(item)
  if not key then return false end
  db.costOverrides = db.costOverrides or {}
  db.costOverrides[key] = (type(copper) == "number" and copper >= 0) and math.floor(copper) or nil
  if A.Data and A.Data.Changed then A.Data.Changed() end
  return true
end

-- Average unit price of our purchases of the item, or nil.
function Cost.FromPurchases(db, item)
  local recs = M.ItemRecords(db, item, nil, item.name)
  local qty, spent = 0, 0
  for _, r in ipairs(recs.purchases) do qty = qty + (r.qty or 0); spent = spent + (r.price or 0) end
  if qty > 0 then return math.floor(spent / qty) end
end

-- Average reagent cost of our recorded crafts of the item, or nil (no craft, or a craft with neither a recorded
-- cost nor a price for every reagent).
function Cost.FromCrafts(db, item)
  if not item.itemID or not (A.Crafts and A.Crafts.CostOf) then return nil end
  local ok, c = pcall(A.Crafts.CostOf, item.itemID, db)
  if ok and type(c) == "number" and c >= 0 then return math.floor(c) end
end

-- Mastercraft's recorded cost per unit (an AH-scan estimate, not a price you paid). Its layout is
-- unverified, so the tolerant adapter (Integration/Mastercraft.lua) does the reading: we pass our likely
-- house keys, it tries every other house too and returns nil when nothing matches.
function Cost.FromMastercraft(item)
  if not item.itemID or not (A.Mastercraft and A.Mastercraft.Enabled()) then return nil end
  local realm = U.Realm()
  local faction = UnitFactionGroup and UnitFactionGroup("player") or ""
  return A.Mastercraft.Cost(item.itemID, { realm .. "-" .. faction, (realm:gsub("%s", "")) .. "-" .. faction, U.House() }, faction)
end

-- Returns copper per unit and its source key (Cost.SOURCE_LABEL), or nil when unknown.
function Cost.Basis(db, item)
  local c = Cost.Override(db, item)
  if c then return c, "override" end
  c = Cost.FromPurchases(db, item)
  if c then return c, "purchases" end
  c = Cost.FromCrafts(db, item)
  if c then return c, "crafted" end
  c = Cost.FromMastercraft(item)
  if c then return c, "mastercraft" end
end

-- Profit of units sold: gross - cut - deposits lost - cost * units. Percent of the cost paid.
-- Returns profit, pct (pct nil when the cost is 0), or nil when the cost or sales are unknown.
function Cost.Profit(soldQty, gross, cut, depositLost, unitCost)
  if not unitCost or (soldQty or 0) <= 0 then return nil end
  local paid = unitCost * soldQty
  local profit = (gross or 0) - (cut or 0) - (depositLost or 0) - paid
  return profit, paid > 0 and profit / paid * 100 or nil
end

-- Copper from text such as "12", "12.5" (gold), "12g 5s 3c", "5s". nil when it is not an amount.
function Cost.ParseMoney(text)
  text = tostring(text or ""):lower():gsub("%s+", "")
  if text == "" then return nil end
  if text:match("^%d+%.?%d*$") then return math.floor(tonumber(text) * 10000 + 0.5) end
  local total, rest = 0, text
  for _, unit in ipairs({ { "g", 10000 }, { "s", 100 }, { "c", 1 } }) do
    local n, tail = rest:match("^(%d+%.?%d*)" .. unit[1] .. "(.*)$")
    if n then total = total + tonumber(n) * unit[2]; rest = tail end
  end
  if rest ~= "" then return nil end
  return math.floor(total + 0.5)
end

-- "/fal cost <item link or name> <amount|clear>" -> item {itemID, name}, copper|false (clear); nil on bad input.
function Cost.ParseCommand(arg)
  arg = arg or ""
  local link = arg:match("|c%x+|H.-|h%[.-%]|h|r")
  local rest, item = arg, nil
  if link then
    item = { itemID = U.ItemIDFromLink(link), name = U.NameFromLink(link) }
    rest = arg:gsub("|c%x+|H.-|h%[.-%]|h|r", " ")
  end
  local words = {}
  for w in rest:gmatch("%S+") do words[#words + 1] = w end
  local value, n = nil, #words
  if words[n] == "clear" then value = false; n = n - 1
  else
    -- amount = trailing tokens that parse as money ("12g 5s")
    local k = n
    while k >= 1 and words[k]:lower():match("^%d+%.?%d*[gsc]?$") do k = k - 1 end
    if k < n then value = Cost.ParseMoney(table.concat(words, " ", k + 1, n)); n = k end
  end
  if value == nil then return nil end
  if not item then
    if n < 1 then return nil end
    item = { name = table.concat(words, " ", 1, n) }
  end
  if not (item.itemID or item.name) then return nil end
  return item, value
end
