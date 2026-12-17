-- Imports TradeSkillMaster Accounting CSV exports (sales, purchases, expired, cancelled) pasted
-- into a text box. Pure parsing and mapping (offline tests), applied through the Journalator
-- importer's batch writer so every import shares dedupe keys and the undo log.
--
-- Format assumptions (UNVERIFIED against a real TSM export; written from memory of TSM's
-- Accounting export): comma separated, a header line naming the columns, one row per record.
-- Columns are found by name, case and spaces ignored:
--   item       itemString ("i:12345", "i:12345:0:1:..."), item id, item link or item name
--   quantity   items in the record (quantity, qty, count); stackSize is read but not used
--   price      copper PER ITEM (price, unitPrice, pricePerItem)
--   otherPlayer / buyer / seller    the counterparty
--   player / character              the character (a realm is added when missing)
--   time       unix seconds (or ms), or "YYYY-MM-DD HH:MM[:SS]" read as UTC
--   type       sale | buy | expired | cancelled   (else the kind chosen in the dialog applies)
--   source     when present, only "Auction" rows are imported (vendor, trade and mail rows are not AH)
-- Without a header line the TSM3 order is assumed:
--   itemString,stackSize,quantity,price,otherPlayer,player,time,source
-- What TSM's sale price contains (before or after the AH cut) is unknown: gross = price x quantity
-- and cut = 0. The records carry src = "tsm".
local A = FAL
local L = A.L
local J = A.JImport
local T = {}
A.TSMImport = T

local WINDOW = 2 * 3600
T.DEFAULT_COLUMNS = { "itemstring", "stacksize", "quantity", "price", "otherplayer", "player", "time", "source" }

local ALIASES = {
  item = { "itemstring", "item", "itemid", "itemname", "name", "link", "itemlink" },
  stack = { "stacksize", "stack" },
  qty = { "quantity", "qty", "count" },
  price = { "price", "unitprice", "priceperitem", "copper" },
  other = { "otherplayer", "buyer", "seller", "counterparty" },
  player = { "player", "character", "char" },
  time = { "time", "timestamp", "date", "datetime" },
  kind = { "type", "kind" },
  source = { "source" },
}

-- One CSV line into fields; double quotes group, "" is a quote.
function T.SplitLine(line, sep)
  local out, i, n = {}, 1, #line
  while i <= n + 1 do
    local c = line:sub(i, i)
    if c == '"' then
      local buf, j = {}, i + 1
      while j <= n do
        local d = line:sub(j, j)
        if d == '"' then
          if line:sub(j + 1, j + 1) == '"' then buf[#buf + 1] = '"'; j = j + 2 else break end
        else buf[#buf + 1] = d; j = j + 1 end
      end
      out[#out + 1] = table.concat(buf)
      i = j + 2 -- closing quote and the separator
    else
      local j = line:find(sep, i, true) or (n + 1)
      out[#out + 1] = line:sub(i, j - 1)
      i = j + 1
    end
  end
  return out
end

local function norm(s) return (s or ""):lower():gsub("[%s_%-]", "") end

-- "YYYY-MM-DD[ T]HH:MM[:SS]" as UTC unix seconds, or nil.
function T.ParseDate(s)
  local y, mo, d, h, mi, sec = s:match("^(%d%d%d%d)%-(%d%d?)%-(%d%d?)[ T]?(%d*):?(%d*):?(%d*)")
  if not y then return nil end
  y, mo, d = tonumber(y), tonumber(mo), tonumber(d)
  h, mi, sec = tonumber(h) or 0, tonumber(mi) or 0, tonumber(sec) or 0
  -- days from civil (proleptic Gregorian)
  local yy = mo <= 2 and y - 1 or y
  local era = math.floor(yy / 400)
  local yoe = yy - era * 400
  local doy = math.floor((153 * (mo + (mo > 2 and -3 or 9)) + 2) / 5) + d - 1
  local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
  local days = era * 146097 + doe - 719468
  return days * 86400 + h * 3600 + mi * 60 + sec
end

function T.ParseTime(v)
  if not v or v == "" then return nil end
  local n = tonumber(v)
  if n then
    if n > 1e11 then n = math.floor(n / 1000) end
    return n > 0 and math.floor(n) or nil
  end
  return T.ParseDate(v)
end

-- Item field into itemID, link, name. Accepts "i:123...", "item:123...", a bare id, a link or a name.
function T.ParseItem(v)
  v = (v or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if v == "" then return nil end
  local id = v:match("^i:(%d+)") or v:match("item:(%d+)") or v:match("^(%d+)$")
  local link = v:find("|H", 1, true) and v or nil
  local name = link and A.Util.NameFromLink(link) or nil
  if not id and not name then
    if v:match("^[ip]:") then return nil end -- pet or unreadable string without a number
    name = v
  end
  return { itemID = id and tonumber(id) or nil, link = link, name = name }
end

local function kindOf(v)
  v = norm(v)
  if v:find("sale") or v:find("sold") or v == "sell" then return "sale" end
  if v:find("buy") or v:find("bought") or v:find("purchase") then return "buy" end
  if v:find("expire") then return "expired" end
  if v:find("cancel") then return "cancelled" end
  return nil
end

local function itemName(item)
  if item.name then return item.name end
  local n
  if item.itemID and C_Item and C_Item.GetItemNameByID then
    local ok, r = pcall(C_Item.GetItemNameByID, item.itemID)
    if ok then n = r end
    if not n and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, item.itemID) end
  end
  return n or ("Item " .. item.itemID)
end

local function charOf(player)
  if not player or player == "" then return A.Util.Char() end
  if player:find("-", 1, true) then return player end
  return player .. "-" .. (A.Util.Realm() ~= "" and A.Util.Realm() or "Unknown")
end

-- text: pasted CSV. kindHint: "sale" | "buy" | nil (rows without a type column need one).
-- Returns plan { sales, purchases, failures, postings = {}, stats = { sales, purchases, failures,
-- dup, native, invalid, skipped } } or nil, reason. Does not touch the database.
function T.Map(text, kindHint)
  if type(text) ~= "string" or not text:find("%S") then return nil, L["Paste the CSV text first."] end
  local lines = {}
  for line in text:gmatch("[^\r\n]+") do
    if line:find("%S") then lines[#lines + 1] = line end
  end
  local sep = ","
  if lines[1]:find("\t", 1, true) then sep = "\t" elseif not lines[1]:find(",", 1, true) and lines[1]:find(";", 1, true) then sep = ";" end
  local first = T.SplitLine(lines[1], sep)
  local col, hasHeader = {}, false
  for i, h in ipairs(first) do
    for field, names in pairs(ALIASES) do
      for _, nm in ipairs(names) do
        if norm(h) == nm and not col[field] then col[field] = i; hasHeader = true end
      end
    end
  end
  local hasHeaderWords = hasHeader and col.item ~= nil
  if not hasHeaderWords then
    col = {}
    for i, nm in ipairs(T.DEFAULT_COLUMNS) do
      for field, names in pairs(ALIASES) do
        if names[1] == nm then col[field] = i end
      end
    end
    hasHeader = false
    if #first < 4 then return nil, L["The CSV needs item and price columns."] end
  end
  if not (col.item and col.price) then return nil, L["The CSV needs item and price columns."] end

  local db = A.DB.Get()
  local known = db.importedKeys or {}
  local native = J.NativeIndex(db, function() return true end)
  local stats = { sales = 0, purchases = 0, failures = 0, dup = 0, native = 0, invalid = 0, skipped = 0 }
  local out = { sales = {}, purchases = {}, failures = {}, postings = {}, stats = stats }
  local seen, occ = {}, {}
  for li = hasHeader and 2 or 1, #lines do
    local f = T.SplitLine(lines[li], sep)
    local function get(field) local i = col[field]; return i and f[i] and f[i]:gsub("^%s+", ""):gsub("%s+$", "") or nil end
    local src = get("source")
    local kind = col.kind and kindOf(get("kind")) or kindHint
    local item = T.ParseItem(get("item"))
    local qty = tonumber(get("qty") or "1")
    local price = tonumber(get("price"))
    local t = T.ParseTime(get("time"))
    if src and norm(src) ~= "auction" and norm(src) ~= "ah" then
      stats.skipped = stats.skipped + 1
    elseif not (kind and item and qty and qty > 0 and t and (price or kind == "expired" or kind == "cancelled")) then
      stats.invalid = stats.invalid + 1
    else
      qty, price = math.floor(qty), math.floor(price or 0)
      local char = charOf(get("player"))
      local realm = char:match("%-(.+)$") or "Unknown"
      realm = A.Util.RulesetName(realm) or realm
      local house = realm .. "-" .. (UnitFactionGroup and UnitFactionGroup("player") or "Neutral")
      local name = itemName(item)
      local base = table.concat({ "tsm", kind, t, item.itemID or name, qty, price, char }, "|")
      occ[base] = (occ[base] or 0) + 1
      local key = J.Hash(base .. "#" .. occ[base])
      local total = price * qty
      local who = get("other")
      who = (who and who ~= "") and who or nil
      if known[key] or seen[key] then
        stats.dup = stats.dup + 1
      else
        seen[key] = true
        local rec = { itemName = name, itemID = item.itemID, link = item.link, qty = qty, char = char, house = house,
          t = t, src = "tsm", key = key }
        -- by item id first: a row whose name the client has not loaded yet is "Item <id>", which no native name matches
        local function claim(k, pred)
          return (item.itemID and J.ClaimNative(native, k, item.itemID, t, WINDOW, pred)) or J.ClaimNative(native, k, name, t, WINDOW, pred)
        end
        local claimed
        if kind == "sale" then
          claimed = claim("sale", function(n) return n.qty == qty and (n.gross == total or n.gross - (n.cut or 0) == total) end)
          rec.gross, rec.cut, rec.depositBack, rec.buyer = total, 0, 0, who
        elseif kind == "buy" then
          claimed = claim("buy", function(n) return n.qty == qty and n.price == total end)
          rec.price, rec.unit, rec.seller = total, price, who
        else
          claimed = claim("fail", function(n) return n.qty == qty and n.kind == kind end)
          rec.kind = kind
        end
        if claimed then
          stats.native = stats.native + 1
        elseif kind == "sale" then out.sales[#out.sales + 1] = rec; stats.sales = stats.sales + 1
        elseif kind == "buy" then out.purchases[#out.purchases + 1] = rec; stats.purchases = stats.purchases + 1
        else out.failures[#out.failures + 1] = rec; stats.failures = stats.failures + 1 end
      end
    end
  end
  local function byTime(a, b) return a.t < b.t end
  for _, name in ipairs({ "sales", "purchases", "failures" }) do table.sort(out[name], byTime) end
  return out
end

function T.Summary(st)
  return L["%d sales, %d purchases, %d failures. Skipped %d already imported, %d already recorded, %d unusable, %d not AH."]:format(
    st.sales, st.purchases, st.failures, st.dup, st.native, st.invalid, st.skipped)
end

-- Import the text; done(stats) when written. Returns nil, reason when nothing can be read.
function T.Run(text, kindHint, done)
  if not A.DB.ready then return nil, L["Forever Auctionator Ledger is not ready yet."] end
  local plan, why = T.Map(text, kindHint)
  if not plan then return nil, why end
  J.Apply(plan, function(ok)
    A.Print(L["TSM import done: %s"]:format(T.Summary(plan.stats)))
    if done then done(ok ~= false and plan.stats or nil) end
  end, "tsm")
  return plan.stats
end
