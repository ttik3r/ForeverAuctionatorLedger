-- Picking an item for an item box (FAL-534): the names that match what the player has typed, what one picked item shows
-- (icon, name in its quality colour, the Auctionator price), and the item Auctionator was last asked to search. Data
-- only; the boxes' dropdown and preview (UI/ItemSuggest.lua) draw it. Nothing here queries the server: the names are
-- the ones the client already holds (Market.NameOf, loaded as the Market search and the Sniper's lists ask for them) over
-- the keys of Auctionator's price database, so an item nobody ever scanned or traded is not suggested.
--
-- API
--   Suggest(text, limit[, index])  the items whose name starts with, then contains, text (2 letters or more; an id prefix too):
--                          { { itemID, name, price (copper or nil), icon, quality } }, one per item, up to limit (default MAX_SUGGEST) from a Market search
--                          index (default: the price database's)
--   QualityColor(q) / QualityRGB(q)   "|cffrrggbb" / r, g, b of an item quality (white when unknown)
--   Info(itemID, link)     what the preview shows: { itemID, name, link, quality, color ("|cffrrggbb"), icon, price }
--                          (a field is nil while the client has not loaded it)
--   LastSearch()           the item of Auctionator's newest search that names one exactly: itemID, the text searched;
--                          nil when it has none (no search yet, or only partial names)
local A = AHLedger
local IP = {}
A.ItemPick = IP

IP.MIN_CHARS = 2
IP.MAX_SUGGEST = 8
-- Gear has a key per item level or suffix, and several keys share one item: keys read per item wanted
local KEYS_PER_ITEM = 4

local QUALITY_HEX = { [0] = "9d9d9d", "ffffff", "1eff00", "0070dd", "a335ee", "ff8000", "e6cc80", "e6cc80", "00ccff" }

-- "|cffrrggbb" for an item quality, white for an unknown one.
function IP.QualityColor(quality)
  local q = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
  local hex = q and q.hex and tostring(q.hex):match("%x%x%x%x%x%x$") or QUALITY_HEX[quality] or "ffffff"
  return "|cff" .. hex
end

-- r, g, b (0..1) of an item quality; white for an unknown one.
function IP.QualityRGB(quality)
  local r, g, b = IP.QualityColor(quality):match("|cff(%x%x)(%x%x)(%x%x)")
  return tonumber(r, 16) / 255, tonumber(g, 16) / 255, tonumber(b, 16) / 255
end

local function price(itemID)
  local H = A.History
  local p = H and H.HomePrice(itemID)
  if type(p) == "number" and p >= 1 then return p end
end

local function iconOf(itemID)
  if C_Item and C_Item.GetItemIconByID then
    local ok, v = pcall(C_Item.GetItemIconByID, itemID)
    if ok and v then return v end
  end
  local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
  if instant then
    local ok, _, _, _, _, tex = pcall(instant, itemID)
    if ok and tex then return tex end
  end
end

local function qualityOf(itemID)
  if C_Item and C_Item.GetItemQualityByID then
    local ok, v = pcall(C_Item.GetItemQualityByID, itemID)
    if ok and type(v) == "number" then return v end
  end
end

function IP.Suggest(text, limit, index)
  limit = limit or IP.MAX_SUGGEST
  text = tostring(text or ""):match("^%s*(.-)%s*$")
  if #text < IP.MIN_CHARS or limit < 1 then return {} end
  local M = A.Market
  local ours = select(2, M.OurItemsReady(A.DB.Get(), time())) -- the cached list only: a keystroke never builds it
  local out, seen = {}, {}
  for _, it in ipairs(M.Search(text, ours, math.min(limit * KEYS_PER_ITEM, 60), nil, index)) do
    local id = it.itemID
    if type(id) == "number" and id >= 1 and it.kind ~= "pet" and not seen[id] then
      local name = M.NameOf(id) or it.name or it.displayName
      if name then
        seen[id] = true
        out[#out + 1] = { itemID = id, name = name, price = price(id), icon = iconOf(id), quality = qualityOf(id) }
        if #out >= limit then break end
      end
    end
  end
  return out
end

function IP.Info(itemID, link)
  if type(itemID) ~= "number" then return nil end
  local info = { itemID = itemID, link = link }
  local name, quality, icon
  local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  if get then
    local ok, n, l, q = pcall(get, link or itemID)
    if ok and type(n) == "string" then
      name, quality = n, q
      info.link = link or l
    end
  end
  if not name then name = (link and A.Util.NameFromLink(link)) or A.Market.NameOf(itemID) end
  icon = iconOf(itemID)
  quality = quality or qualityOf(itemID)
  info.name, info.icon, info.quality = name, icon, quality
  info.color = IP.QualityColor(quality)
  info.price = price(itemID)
  return info
end

-- The name a search of Auctionator's means: the text before the first ";" of an extended search, without the quotes of
-- an exact one. nil for a search of a category or filters only.
local function searchName(term)
  local q = term:match("^([^;]*)")
  q = (q or ""):gsub("^\"(.*)\"$", "%1"):match("^%s*(.-)%s*$")
  if #q >= 1 then return q end
end

-- The item whose name is exactly name (case aside): the client's own lookup, then the Market search's hits.
local function itemNamed(name)
  if C_Item and C_Item.GetItemIDForItemInfo then
    local ok, v = pcall(C_Item.GetItemIDForItemInfo, name)
    if ok and type(v) == "number" and v >= 1 and v == math.floor(v) then return v end
  end
  local low = name:lower()
  for _, it in ipairs(A.Market.Search(name, nil, 30)) do
    if type(it.itemID) == "number" and it.itemID >= 1 and it.kind ~= "pet" and (A.Market.NameOf(it.itemID) or it.name or ""):lower() == low then
      return it.itemID
    end
  end
end

-- The newest search that names an item, kept per list of recent searches: the button asks on every show, hover and
-- click, and each search term costs a Market search. A miss is kept a few seconds only (names load lazily).
local lastKey, lastID, lastName, lastAt
local MISS_KEEP = 5

function IP.LastSearch()
  local H = A.History
  if not H then return nil end
  local recents = H.RecentSearches()
  local key = table.concat(recents, "\n")
  local t = (GetTime or time)()
  if key == lastKey and (lastID or t - lastAt < MISS_KEEP) then return lastID, lastName end
  lastKey, lastID, lastName, lastAt = key, nil, nil, t
  for _, term in ipairs(recents) do
    local name = searchName(term)
    local id = name and itemNamed(name)
    if id then lastID, lastName = id, name; break end
  end
  return lastID, lastName
end
