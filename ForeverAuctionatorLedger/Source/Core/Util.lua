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

-- "22 Min 26 Sec", "3 Hr 5 Min", "2 Days" for a number of seconds.
function U.Elapsed(sec)
  sec = math.max(0, math.floor(sec or 0))
  if sec < 60 then return sec .. " Sec" end
  if sec < 3600 then return string.format("%d Min %d Sec", math.floor(sec / 60), sec % 60) end
  if sec < 86400 then return string.format("%d Hr %d Min", math.floor(sec / 3600), math.floor(sec / 60) % 60) end
  local d = math.floor(sec / 86400)
  return d .. (d == 1 and " Day" or " Days")
end

-- Short age for feeds: "now", "5m ago", "3h ago", "2d ago", "6w ago".
function U.Ago(sec)
  sec = math.max(0, math.floor(sec or 0))
  if sec < 60 then return "now" end
  if sec < 3600 then return math.floor(sec / 60) .. "m ago" end
  if sec < 86400 then return math.floor(sec / 3600) .. "h ago" end
  if sec < 7 * 86400 then return math.floor(sec / 86400) .. "d ago" end
  return math.floor(sec / (7 * 86400)) .. "w ago"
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
