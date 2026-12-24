-- Plain-Lua shims for the WoW global environment. Runs under Lua 5.1 and 5.4.
PG = PG or {}
local PG = PG

PG.version = 0        -- bumped on every visible change (render only when it moves)
PG.lver = 0           -- bumped when layout may have changed
PG.warnings, PG.warnOrder, PG.errors, PG.chat = {}, {}, {}, {}
function PG.touch() PG.version = PG.version + 1 end
function PG.touchLayout() PG.version = PG.version + 1; PG.lver = PG.lver + 1 end

function PG.emit(...)
  local f = rawget(_G, "__emit")
  if f then f(...) end
end

unpack = unpack or table.unpack
PG.loadstring = loadstring or load
if not math.atan2 then math.atan2 = function(y, x) return math.atan(y, x) end end
math.log10 = math.log10 or function(x) return math.log(x) / math.log(10) end
math.pow = math.pow or function(a, b) return a ^ b end
table.getn = table.getn or function(t) return #t end
local noop = function() end
PG.noop = noop

-- ## errors
local function handler(msg)
  return { msg = tostring(msg), tb = debug.traceback(tostring(msg), 2) }
end
function PG.reportError(e)
  if type(e) ~= "table" then e = { msg = tostring(e), tb = "" } end
  local key = e.msg
  PG.errorSeen = PG.errorSeen or {}
  if PG.errorSeen[key] then PG.errorSeen[key].count = PG.errorSeen[key].count + 1; return end
  e.count = 1
  PG.errorSeen[key] = e
  PG.errors[#PG.errors + 1] = e
  PG.emit("error", e.msg, e.tb)
end
function PG.safecall(f, ...)
  local n, args = select("#", ...), { ... }
  local ok, res = xpcall(function() return f(unpack(args, 1, n)) end, handler)
  if not ok then PG.reportError(res); return false end
  return true, res
end
function PG.warn(key)
  if PG.warnings[key] then PG.warnings[key] = PG.warnings[key] + 1; return end
  PG.warnings[key] = 1
  PG.warnOrder[#PG.warnOrder + 1] = key
  PG.emit("warn", key)
end

-- ## strings / tables
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
table.wipe = wipe
tinsert, tremove = table.insert, table.remove
format = string.format
strlen, strlower, strupper, strfind, strmatch = string.len, string.lower, string.upper, string.find, string.match
strsub, strrep, strbyte, strchar, gsub = string.sub, string.rep, string.byte, string.char, string.gsub
strjoin = function(d, ...) return table.concat({ ... }, d) end
floor, ceil, abs, max, min, sqrt, random = math.floor, math.ceil, math.abs, math.max, math.min, math.sqrt, math.random
mod = function(a, b) return a % b end
strtrim = function(s, chars)
  chars = chars or " \t\r\n"
  local c = "[" .. chars:gsub("[%]%^%-%%]", "%%%0") .. "]"
  return (s:gsub("^" .. c .. "+", ""):gsub(c .. "+$", ""))
end
strsplit = function(delim, s, pieces)
  local out, pos = {}, 1
  while true do
    if pieces and #out >= pieces - 1 then break end
    local a, b = s:find(delim, pos, true)
    if not a then break end
    out[#out + 1] = s:sub(pos, a - 1)
    pos = b + 1
  end
  out[#out + 1] = s:sub(pos)
  return unpack(out)
end
tContains = function(t, v) for _, x in ipairs(t) do if x == v then return true end end return false end
CopyTable = function(t)
  local o = {}
  for k, v in pairs(t) do o[k] = type(v) == "table" and CopyTable(v) or v end
  return o
end
Mixin = function(obj, ...)
  for i = 1, select("#", ...) do
    local m = select(i, ...)
    if m then for k, v in pairs(m) do obj[k] = v end end
  end
  return obj
end
CreateFromMixins = function(...) return Mixin({}, ...) end
BreakUpLargeNumbers = function(n)
  local s = tostring(math.floor(n or 0))
  local neg = s:sub(1, 1) == "-"
  if neg then s = s:sub(2) end
  s = s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
  return (neg and "-" or "") .. s
end
local ICON = "|TInterface\\MoneyFrame\\UI-%sIcon:0:0:2:0|t"
GetCoinTextureString = function(c)
  c = math.floor(c or 0)
  local g, s, cc = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  local p = {}
  if g > 0 then p[#p + 1] = g .. ICON:format("Gold") end
  if s > 0 then p[#p + 1] = s .. ICON:format("Silver") end
  if cc > 0 or #p == 0 then p[#p + 1] = cc .. ICON:format("Copper") end
  return table.concat(p, " ")
end

-- ## time (game clock is fake; advanced by PG.tick)
PG.BASE = 1800000000
PG.clock = 1000
PG.startClock = 1000
function time(t) if t then return os.time(t) end return PG.BASE + math.floor(PG.clock - PG.startClock) end
GetTime = function() return PG.clock end
debugprofilestop = function() return os.clock() * 1000 end -- profiler ms (real CPU time, unlike the game clock)
debugprofilestart = function() end
date = function(fmt, t) return os.date(fmt, t or time()) end
GetServerTime = time

-- ## hooks
hooksecurefunc = function(a, b, c)
  local tbl, name, fn
  if type(a) == "table" then tbl, name, fn = a, b, c else tbl, name, fn = _G, a, b end
  local orig = tbl[name]
  tbl[name] = function(...)
    local r = { orig and orig(...) }
    PG.safecall(fn, ...)
    return unpack(r)
  end
end
issecurevariable = function() return false end
securecall = function(f, ...) return f(...) end
seterrorhandler = noop
geterrorhandler = function() return print end

-- ## chat
print = function(...)
  local t = {}
  for i = 1, select("#", ...) do t[i] = tostring((select(i, ...))) end
  PG.addChat(table.concat(t, " "))
end
function PG.addChat(text)
  PG.chat[#PG.chat + 1] = text
  PG.emit("chat", text)
  if PG.echo then io.write("[chat] ", text, "\n") end
end
DEFAULT_CHAT_FRAME = { AddMessage = function(_, text) PG.addChat(tostring(text)) end }
ChatFrame1 = DEFAULT_CHAT_FRAME

-- ## misc client globals
-- The client's locale: PG.locale, else ?locale= in the browser (__locale), else AGB_LOCALE from the environment (headless runs), else enUS.
PG.locale = PG.locale or __locale or (type(os) == "table" and os.getenv and os.getenv("AGB_LOCALE")) or "enUS"
GetLocale = function() return PG.locale end
GetRealmName = function() return "Normal" end
UnitName = function() return "Aldric" end
UnitFactionGroup = function() return "Alliance" end
GetMoney = function() return 5200000 end
GetCursorPosition = function() return PG.mx or 0, PG.my or 0 end
IsMouseButtonDown = function() return PG.down ~= nil end
PlaySound = noop
SOUNDKIT = setmetatable({}, { __index = function() return 0 end })
IsModifiedClick = function() return false end
-- Modifier keys held now (the page sets them with each click: pg_mouse_down/up in boot.lua).
PG.mods = { shift = false, ctrl = false, alt = false }
function PG.setMods(shift, ctrl, alt) PG.mods.shift, PG.mods.ctrl, PG.mods.alt = shift == true, ctrl == true, alt == true end
IsShiftKeyDown = function() return PG.mods.shift end
IsControlKeyDown = function() return PG.mods.ctrl end
IsAltKeyDown = function() return PG.mods.alt end
IsModifierKeyDown = function() return PG.mods.shift or PG.mods.ctrl or PG.mods.alt end
ChatEdit_InsertLink = noop
-- The client's own: a shift-click on an item link goes to ChatFrameUtil.InsertLink, as Auctionator's rows do (an add-on run
-- replaces this table with framexml.lua's).
ChatFrameUtil = { InsertLink = function() return false end }
HandleModifiedItemClick = function(link)
  if type(link) == "string" and ChatFrameUtil and ChatFrameUtil.InsertLink then return ChatFrameUtil.InsertLink(link) end
  return false
end
GetCurrentKeyBoardFocus = function() return PG.focus end
GetNumAddOns = function() return 0 end
IsAddOnLoaded = function(name) return PG.loaded[name] == true end
C_AddOns = { IsAddOnLoaded = function(name) return PG.loaded[name] == true, PG.loaded[name] == true end,
  GetAddOnMetadata = function(name, field)
    if name == PG.addonName and field == "Version" then return "0.1.0" end
    local _, meta = PG.toc(name)
    return meta and meta[field]
  end }
-- Key bindings: key -> action store, like the client's current binding set.
InCombatLockdown = function() return PG.inCombat == true end
PG.bindings = {}
function GetBindingKey(action)
  local out = {}
  for k, a in pairs(PG.bindings) do if a == action then out[#out + 1] = k end end
  table.sort(out)
  return unpack(out)
end
function GetBindingAction(key) return PG.bindings[key] or "" end
function SetBinding(key, action)
  if PG.inCombat then return false end
  PG.bindings[key] = action
  return true
end
SaveBindings = function(set) PG.bindingsSaved = set end
GetCurrentBindingSet = function() return 1 end
GetBindingText = function(key) return (key:gsub("(%a)(%a*)", function(a, b) return a:upper() .. b:lower() end)) end
-- Settings API (Game Menu > Options > AddOns): categories wrap a canvas frame.
PG.settingsCategories = {}
Settings = {
  RegisterCanvasLayoutCategory = function(panel, name)
    local cat = { panel = panel, name = name, ID = #PG.settingsCategories + 1 }
    function cat:GetID() return self.ID end
    PG.settingsCategories[#PG.settingsCategories + 1] = cat
    return cat
  end,
  RegisterAddOnCategory = function() end,
  OpenToCategory = function(id) PG.settingsOpened = id end,
}
GetInboxNumItems = function() return 0 end
GetInboxHeaderInfo = noop
GetInboxInvoiceInfo = noop
-- Mail takes exist from the start, as in the client, so the addon's hooks attach at load. What the server does with a
-- take is the caller's: PG.mailTake(what, index), what = "money", "item" or "all".
TakeInboxMoney = function(i) if PG.mailTake then PG.mailTake("money", i) end end
TakeInboxItem = function(i) if PG.mailTake then PG.mailTake("item", i) end end
AutoLootMailItem = function(i) if PG.mailTake then PG.mailTake("all", i) end end
RETRIEVING_DATA = "Retrieving data..."
ERR_AUCTION_SOLD_S = "A buyer has been found for your auction of %s."
AUCTION_EXPIRED_MAIL_SUBJECT = "Auction expired: %s"
AUCTION_REMOVED_MAIL_SUBJECT = "Auction canceled: %s"
AUCTION_SOLD_MAIL_SUBJECT = "Auction successful: %s"
AUCTION_WON_MAIL_SUBJECT = "Auction won: %s"
AUCTION_OUTBID_MAIL_SUBJECT = "Outbid on %s"
C_AuctionHouse = { PostCommodity = noop, PostItem = noop, CalculateCommodityDeposit = function() return 0 end,
  CalculateItemDeposit = function() return 0 end }
C_Container = { GetContainerItemInfo = noop }
CreateColor = function(r, g, b, a)
  return { r = r, g = g, b = b, a = a or 1, GetRGB = function(self) return self.r, self.g, self.b end }
end
NORMAL_FONT_COLOR = CreateColor(1, 0.82, 0)
GREEN_FONT_COLOR = CreateColor(0.1, 1, 0.1)
RED_FONT_COLOR = CreateColor(1, 0.1, 0.1)
HIGHLIGHT_FONT_COLOR = CreateColor(1, 1, 1)
GRAY_FONT_COLOR = CreateColor(0.5, 0.5, 0.5)
ITEM_QUALITY_COLORS = {}
for q, c in pairs({ [0] = { 0.62, 0.62, 0.62, "9d9d9d" }, { 1, 1, 1, "ffffff" }, { 0.12, 1, 0, "1eff00" },
  { 0, 0.44, 0.87, "0070dd" }, { 0.64, 0.21, 0.93, "a335ee" }, { 1, 0.5, 0, "ff8000" } }) do
  ITEM_QUALITY_COLORS[q] = { r = c[1], g = c[2], b = c[3], hex = "|cff" .. c[4] }
end
-- The client's class colours and the class icon crops of Interface\Glues\CharacterCreate\UI-CharacterCreate-Classes
RAID_CLASS_COLORS = {}
for file, c in pairs({ WARRIOR = { 0.78, 0.61, 0.43, "c69b6d" }, MAGE = { 0.25, 0.78, 0.92, "3fc7eb" },
  ROGUE = { 1, 0.96, 0.41, "fff468" }, DRUID = { 1, 0.49, 0.04, "ff7c0a" }, HUNTER = { 0.67, 0.83, 0.45, "aad372" },
  SHAMAN = { 0, 0.44, 0.87, "0070dd" }, PRIEST = { 1, 1, 1, "ffffff" }, WARLOCK = { 0.53, 0.53, 0.93, "8788ee" },
  PALADIN = { 0.96, 0.55, 0.73, "f48cba" } }) do
  RAID_CLASS_COLORS[file] = { r = c[1], g = c[2], b = c[3], colorStr = "ff" .. c[4] }
end
CLASS_ICON_TCOORDS = { WARRIOR = { 0, 0.25, 0, 0.25 }, MAGE = { 0.25, 0.5, 0, 0.25 }, ROGUE = { 0.5, 0.75, 0, 0.25 },
  DRUID = { 0.75, 1, 0, 0.25 }, HUNTER = { 0, 0.25, 0.25, 0.5 }, SHAMAN = { 0.25, 0.5, 0.25, 0.5 },
  PRIEST = { 0.5, 0.75, 0.25, 0.5 }, WARLOCK = { 0.75, 1, 0.25, 0.5 }, PALADIN = { 0, 0.25, 0.5, 0.75 } }
