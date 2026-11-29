local A = AHLedger
local U = {}
A.Util = U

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

function U.Char()
  local name = UnitName and UnitName("player") or "Unknown"
  local realm = GetRealmName and GetRealmName() or "Unknown"
  return name .. "-" .. realm
end

-- TODO: the AH may be neutral (15% cut). Player faction is used until we can
-- tell which AH is open; verify in game.
function U.House()
  local realm = GetRealmName and GetRealmName() or "Unknown"
  local faction = UnitFactionGroup and UnitFactionGroup("player") or nil
  return realm .. "-" .. (faction or "Neutral")
end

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
