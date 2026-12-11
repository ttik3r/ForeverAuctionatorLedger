-- Manual entries and corrections. A manual entry is a normal sale / purchase / other record with
-- manual = true. Any other record can have its quantity or amount corrected: the first value of each
-- corrected field is kept in rec.orig and rec.edited = true (the Activity row shows the mark and the
-- tooltip the original). Only manual records can be deleted. Every write keeps the lists in time
-- order (insert sorted) and ends with A.Data.Changed() so the query caches drop. Pure Lua.
--   sale     -> db.sales     { itemName, qty, gross = amount received, cut = 0, depositBack = 0 }
--   purchase -> db.purchases { itemName, qty, price = amount paid, unit }
--   other    -> db.other     { kind = "other", source = text, amount (+in / -out), itemCount = qty }
local A = AHLedger
local L = A.L
local U = A.Util
local M = {}
A.Manual = M

M.LIST = { sale = "sales", purchase = "purchases", other = "other" }
-- The field "amount" edits, per record list.
M.AMOUNT_FIELD = { sales = "gross", purchases = "price", other = "amount", postings = "deposit" }

-- "12g 5s", "12.5", "-3g" -> copper (rounded); negative only when allowNeg. nil on bad text.
function M.ParseGold(text, allowNeg)
  text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
  local neg = false
  if text:sub(1, 1) == "-" then neg = true; text = text:sub(2) end
  if neg and not allowNeg then return nil end
  local v = A.Cost.ParseMoney(text)
  if not v then return nil end
  return neg and -v or v
end

-- Copper -> "12g5s3c" text a field can be prefilled with (ParseGold reads it back).
function M.GoldText(copper)
  local neg = copper < 0
  copper = math.abs(copper)
  local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
  local out = (g > 0 and (g .. "g") or "") .. (s > 0 and (s .. "s") or "") .. (c > 0 and (c .. "c") or "")
  if out == "" then out = "0g" end
  return (neg and "-" or "") .. out
end

local function isSuffixed(w) return w:lower():match("^%d+%.?%d*[gsc]$") ~= nil end

-- "<item link or name> <qty> <gold>" -> { name, link, itemID, qty, amount } or nil, reason. The gold is
-- the trailing "12g 5s" (or one plain number of gold); qty is the whole number before it. A negative
-- gold ("-5g") is accepted and the caller decides whether the kind allows it.
function M.Parse(text)
  text = tostring(text or "")
  local link = text:match("|c%x+|H.-|h%[.-%]|h|r")
  local rest = text
  if link then rest = text:gsub("|c%x+|H.-|h%[.-%]|h|r", " ") end
  local w = {}
  for x in rest:gmatch("%S+") do w[#w + 1] = x end
  local n = #w
  if n < 2 then return nil, L["need <item or text> <qty> <gold>"] end
  local k = n
  local first = w[n]:gsub("^%-", "")
  if isSuffixed(first) then
    while k > 1 and isSuffixed((w[k - 1]:gsub("^%-", ""))) do k = k - 1 end
  end
  local amount = M.ParseGold(table.concat(w, " ", k, n), true)
  if not amount then return nil, L["not an amount: %s"]:format(table.concat(w, " ", k, n)) end
  local qty = w[k - 1] and w[k - 1]:match("^%d+$") and tonumber(w[k - 1])
  if not qty or qty < 1 then return nil, L["need a whole quantity before the gold"] end
  local nameEnd = k - 2
  local name = nameEnd >= 1 and table.concat(w, " ", 1, nameEnd) or nil
  local itemID
  if link then
    itemID = U.ItemIDFromLink(link)
    name = name or U.NameFromLink(link)
  end
  if not name or name == "" then return nil, L["need an item name or text"] end
  return { name = name, link = link, itemID = itemID, qty = qty, amount = amount }
end

local function entryName(text)
  local name = tostring(text or ""):match("^%s*(.-)%s*$")
  if name == "" then return nil end
  local link = name:match("|c%x+|H.-|h%[.-%]|h|r")
  if link then return U.NameFromLink(link) or name, link, U.ItemIDFromLink(link) end
  return name
end

-- Fields typed into the dialog (name text, qty text, gold text) -> same table as Parse.
function M.FromFields(text, qty, gold)
  local name, link, itemID = entryName(text)
  if not name then return nil, L["need an item name or text"] end
  local q = tonumber(qty)
  if not q or q < 1 or q ~= math.floor(q) then return nil, L["quantity must be a whole number"] end
  local amount = M.ParseGold(gold, true)
  if not amount then return nil, L["not an amount: %s"]:format(tostring(gold)) end
  return { name = name, link = link, itemID = itemID, qty = q, amount = amount }
end

-- Insert rec into a time-ordered list (oldest first, ties by id) without disturbing the order.
function M.InsertSorted(list, rec)
  local i = #list
  while i >= 1 and ((list[i].t or 0) > (rec.t or 0)) do i = i - 1 end
  table.insert(list, i + 1, rec)
end

local function changed()
  A.Archive.Invalidate()
  A.Data.Changed()
end

-- Add a manual entry. kind: "sale" | "purchase" | "other"; f from Parse / FromFields; t optional (now).
-- Sales and purchases need a positive amount; other takes either sign. Returns the record or nil, why.
function M.Add(db, kind, f, t)
  local listName = M.LIST[kind]
  if not listName then return nil, L["type must be sale, purchase or other"] end
  if type(f) ~= "table" or not f.name or not f.qty or not f.amount then return nil, L["incomplete entry"] end
  if kind ~= "other" and f.amount <= 0 then return nil, L["the amount must be more than 0"] end
  if kind == "other" and f.amount == 0 then return nil, L["the amount must not be 0"] end
  local rec
  if kind == "sale" then
    rec = { itemName = f.name, link = f.link, itemID = f.itemID, qty = f.qty, gross = f.amount, cut = 0, depositBack = 0 }
  elseif kind == "purchase" then
    rec = { itemName = f.name, link = f.link, itemID = f.itemID, qty = f.qty, price = f.amount,
      unit = math.floor(f.amount / f.qty) }
  else
    rec = { kind = "other", source = f.name, amount = f.amount, itemCount = f.qty }
  end
  rec.manual, rec.src = true, "manual"
  A.DB.Stamp(rec, t)
  db[listName] = db[listName] or {}
  M.InsertSorted(db[listName], rec)
  changed()
  return rec
end

-- Record with this id: rec, list name ("sales" ...), container (the table holding it), key (index or id).
function M.Find(db, id)
  local function scan(holder)
    for _, name in ipairs({ "sales", "purchases", "failures", "other" }) do
      local list = holder[name]
      if list then
        for i, r in ipairs(list) do if r.id == id then return r, name, list, i end end
      end
    end
    for pid, r in pairs(holder.postings or {}) do
      if r.id == id then return r, "postings", holder.postings, pid end
    end
  end
  local r, name, list, key = scan(db)
  if r then return r, name, list, key end
  for _, m in pairs(db.archive or {}) do
    r, name, list, key = scan(m)
    if r then return r, name, list, key end
  end
end

-- What the edit dialog shows for a record: { rec, name, qty, amount (nil when only qty is editable), manual }.
function M.Editable(db, id)
  local r, name = M.Find(db, id)
  if not r then return nil end
  local field = M.AMOUNT_FIELD[name]
  return { rec = r, list = name, qty = r.qty or r.itemCount, amount = field and r[field] or nil, field = field,
    manual = r.manual == true, name = r.itemName or A.Other.SourceText(r.source, r.kind) or "?" }
end

local function setField(r, field, value)
  if r[field] == value then return false end
  if r.manual then
    r[field] = value
    return true
  end
  r.orig = r.orig or {}
  if r.orig[field] == nil then r.orig[field] = r[field] or 0 end
  r[field] = value
  r.edited = true
  return true
end

-- Correct qty and / or amount (copper; other records keep their sign) of any record. Manual records
-- change in place; any other keeps its first values in rec.orig and gets edited = true (reverting every
-- field to its original clears the mark). Returns the record or nil, why.
function M.Edit(db, id, changes)
  local r, name = M.Find(db, id)
  if not r then return nil, L["record not found"] end
  changes = changes or {}
  local field = M.AMOUNT_FIELD[name]
  local qtyField = name == "other" and "itemCount" or "qty"
  if changes.qty ~= nil and (changes.qty < 0 or changes.qty ~= math.floor(changes.qty) or (changes.qty == 0 and name ~= "other")) then
    return nil, L["quantity must be a whole number"]
  end
  if changes.amount ~= nil then
    if not field then return nil, L["this record has no amount to edit"] end
    if name == "other" then
      if changes.amount == 0 then return nil, L["the amount must not be 0"] end
    elseif changes.amount < 0 then
      return nil, L["the amount must not be negative"]
    end
  end
  local any = false
  if changes.name ~= nil and r.manual then
    local newName, link, itemID = entryName(changes.name)
    if not newName then return nil, L["need an item name or text"] end
    if name == "other" then
      any = setField(r, "source", newName)
    elseif r.itemName ~= newName or r.link ~= link or r.itemID ~= itemID then
      r.itemName, r.link, r.itemID = newName, link, itemID
      any = true
    end
  end
  if changes.qty ~= nil and setField(r, qtyField, changes.qty) then any = true end
  if changes.amount ~= nil and setField(r, field, changes.amount) then any = true end
  if r.edited and r.orig then
    local same = true
    for f, v in pairs(r.orig) do if r[f] ~= v then same = false end end
    if same then r.orig, r.edited = nil, nil end
  end
  if any then
    if name == "purchases" and r.qty and r.qty > 0 then r.unit = math.floor((r.price or 0) / r.qty) end
    if name == "postings" then U.PostingsEdited() end -- the deposit learners start over (Util.LearnPostings)
    changed()
  end
  return r
end

-- Delete a manual record. Returns true, or false, why.
function M.Delete(db, id)
  local r, name, holder, key = M.Find(db, id)
  if not r then return false, L["record not found"] end
  if not r.manual then return false, L["only manual entries can be deleted"] end
  if name == "postings" then holder[key] = nil else table.remove(holder, key) end
  changed()
  return true
end

-- Lines for the tooltip of an edited row: "Quantity was 5", "Amount was 1g 20s".
function M.OrigLines(orig)
  local out = {}
  if type(orig) ~= "table" then return out end
  if orig.qty ~= nil then out[#out + 1] = L["Quantity was %s"]:format(orig.qty) end
  if orig.itemCount ~= nil then out[#out + 1] = L["Quantity was %s"]:format(orig.itemCount) end
  for _, f in ipairs({ "gross", "price", "deposit", "amount" }) do
    if orig[f] ~= nil then
      out[#out + 1] = L["Amount was %s"]:format((orig[f] < 0 and "-" or "") .. U.Coins(math.abs(orig[f]), true))
    end
  end
  return out
end

-- Mark appended to a row's item / source text: " (manual)", " (edited)", " (estimated)" or "".
function M.Mark(d)
  if d.manual then return L[" (manual)"] end
  if d.provisional then return L[" (estimated)"] end
  if d.edited then return L[" (edited)"] end
  return ""
end
