-- FALProbe's in-game probes, offline with stubs: glyph widths (FAL-192), AuctionMaster next to the ledger (FAL-325)
-- and the random-suffix search (FAL-522). Loads FALProbe.lua, AuctionMaster.lua and Suffix.lua as the .toc does.
-- Run from the repo root.
local failed, total = 0, 0
local function check(ok, msg) total = total + 1; if not ok then failed = failed + 1; print("FAIL " .. msg) end end

-- ## A small frame model: rects in screen pixels (scale 1), parents, children, levels, events
local all = {} -- every frame, in creation order (EnumerateFrames)
local FM = {}
local function noop() end
local meta = { __index = function(_, k)
  if FM[k] then return FM[k] end
  if type(k) == "string" and k:match("^[A-Z]") then return noop end -- any other widget method
  return nil
end }
local function region(kind, name, parent, rect)
  local f = setmetatable({ _kind = kind, _name = name, _parent = parent, _shown = true, _scripts = {}, _events = {},
    _level = parent and parent._level and parent._level + 1 or 1, _strata = "MEDIUM", _children = {}, _rect = rect,
    _points = {} }, meta)
  if parent and kind ~= "FontString" then parent._children[#parent._children + 1] = f end
  return f
end
function FM:SetScript(what, fn) self._scripts[what] = fn end
function FM:GetScript(what) return self._scripts[what] end
function FM:RegisterEvent(e) self._events[e] = true; return true end
function FM:RegisterUnitEvent(e) self._events[e] = true; return true end
function FM:UnregisterEvent(e) self._events[e] = nil end
function FM:Show() self._shown = true end
function FM:Hide() self._shown = false end
function FM:IsShown() return self._shown end
function FM:IsVisible() return self._shown and (not self._parent or self._parent:IsVisible()) end
function FM:GetName() return self._name end
function FM:GetDebugName() return self._name or "<anon>" end
function FM:GetParent() return self._parent end
function FM:GetChildren() return unpack(self._children) end
function FM:GetObjectType() return self._kind end
function FM:GetFrameLevel() return self._level end
function FM:SetFrameLevel(n) self._level = n end
function FM:GetFrameStrata() return self._strata end
function FM:GetEffectiveScale() return 1 end
function FM:GetLeft() return self._rect and self._rect[1] end
function FM:GetRight() return self._rect and self._rect[2] end
function FM:GetTop() return self._rect and self._rect[3] end
function FM:GetBottom() return self._rect and self._rect[4] end
function FM:GetText() return self._text end
function FM:SetText(s) self._text = s end
function FM:SetPoint(...) self._points[#self._points + 1] = { ... } end
function FM:ClearAllPoints() self._points = {} end
function FM:GetPoint(i) local p = self._points[i or 1]; if p then return unpack(p) end end
function FM:GetNumPoints() return #self._points end
-- glyph widths: 6 px per character, 0 for "№" (a glyph the font lacks), at any size
function FM:SetFont() return true end
function FM:GetFont() return self._font, self._size end
function FM:GetStringWidth()
  local w = 0
  for ch in (self._text or ""):gmatch("[%z\1-\127\194-\244][\128-\191]*") do
    if ch ~= "\226\132\150" then w = w + 6 end
  end
  return w
end
function FM:CreateFontString(name) return region("FontString", name, self) end

local function create(kind, name, parent)
  local f = region(kind or "Frame", name, parent)
  all[#all + 1] = f
  return f
end

-- ## The environment
local timers, clock = {}, 1000
local function runTimers()
  local n = 0
  while #timers > 0 and n < 200 do
    n = n + 1
    table.sort(timers, function(a, b) return a.at < b.at end)
    local t = table.remove(timers, 1)
    if t.at > clock then clock = t.at end
    t.fn()
  end
end
local printed = {}
local stack = ""
local env
env = setmetatable({
  CreateFrame = function(kind, name, parent) return create(kind, name, parent) end,
  time = function() return math.floor(clock) end, date = os.date, GetTime = function() return clock end,
  print = function(...) local t = {} for i = 1, select("#", ...) do t[#t + 1] = tostring((select(i, ...))) end printed[#printed + 1] = table.concat(t, " ") end,
  pairs = pairs, ipairs = ipairs, pcall = pcall, select = select, type = type, tostring = tostring, unpack = unpack,
  tonumber = tonumber, next = next, table = table, string = string, math = math, os = os, setmetatable = setmetatable,
  rawget = rawget, error = error, wipe = function(t) for k in pairs(t) do t[k] = nil end return t end,
  SlashCmdList = {}, C_Spell = {}, GetSpellInfo = function() return "Spell" end,
  C_Timer = { After = function(s, fn) timers[#timers + 1] = { at = clock + s, fn = fn } end },
  debugstack = function() return stack end,
  hooksecurefunc = function(a, b, c)
    local t, name, fn = a, b, c
    if type(a) == "string" then t, name, fn = env, a, b end
    local orig = t[name]
    t[name] = function(...) local r = { orig(...) }; fn(...); return unpack(r) end
  end,
  EnumerateFrames = function(prev)
    if not prev then return all[1] end
    for i, f in ipairs(all) do if f == prev then return all[i + 1] end end
  end,
  GetBuildInfo = function() return "1.60.1", "70500", "Dec 1 2026", 16001 end,
}, { __index = function() return nil end })
env._G = env
env.FAL_PROBE = {}
env.UIParent = create("Frame", "UIParent")
env.UIParent._rect = { 0, 1920, 1080, 0 }

-- fonts for the glyph probe: only GameFontHighlight, at 12
local gfh = create("Font", "GameFontHighlight")
gfh._font, gfh._size = "Fonts\\FRIZQT__.TTF", 12
env.GameFontHighlight = gfh

-- AuctionMaster with its API, present before PLAYER_LOGIN
local function fn() return 1 end
env.AuctionMaster = { API = { GetUsualPrice = fn, GetMarketPrice = fn, GetLowestPrice = fn, GetDataAge = fn } }
env.C_AddOns = {
  IsAddOnLoaded = function(n) return n == "AuctionMaster" or n == "Auctionator" or n == "ForeverAuctionatorLedger" end,
  GetAddOnMetadata = function(n, k) if n == "AuctionMaster" and k == "Version" then return "v12.1.9" end end,
}
env.AuctionMasterDB = { global = { settings = { data = { bagIcons = "icons", bagIconSize = 24 } } } }

-- the ledger: its postings, its panel and its post hook (installed before the probe's, as in game)
local postings, nextId, double = {}, 1, false
local panel = create("Frame", nil, env.UIParent)
panel._rect = { 900, 1200, 700, 300 }
env.FAL = {
  L = setmetatable({}, { __index = function(_, k) return k end }),
  DB = { ready = true, Get = function() return { postings = postings, settings = {} } end },
  UI = { AHPanelFrame = function() return panel end },
  BagBadges = { Corner = function() return "TOPRIGHT" end },
}
local function record(loc)
  for _ = 1, double and 2 or 1 do
    postings[nextId] = { id = nextId, itemID = loc.id, t = math.floor(clock), qty = 1 }
    nextId = nextId + 1
  end
end

-- the AH: keys, browse and item searches, all answered by the test
local AH = { browse = {}, rows = {}, sent = {}, browseSent = {}, makeKeyArgs = nil }
env.Enum = { AuctionHouseSortOrder = { Price = 0, Name = 1 } }
env.C_AuctionHouse = {
  MakeItemKey = function(...)
    AH.makeKeyArgs = { n = select("#", ...), ... }
    local id, lvl, suffix = ...
    return { itemID = id, itemLevel = lvl or 0, itemSuffix = suffix or 0, battlePetSpeciesID = 0 }
  end,
  SendBrowseQuery = function(q) AH.browseSent[#AH.browseSent + 1] = q end,
  GetBrowseResults = function() return AH.browse end,
  HasFullBrowseResults = function() return true end,
  SendSearchQuery = function(key, sorts, separate) AH.sent[#AH.sent + 1] = { key = key, sorts = sorts, separate = separate } end,
  GetNumItemSearchResults = function() return #AH.rows end,
  GetItemSearchResultInfo = function(_, i) return AH.rows[i] end,
  HasFullItemSearchResults = function() return true end,
  IsThrottledMessageSystemReady = function() return true end,
  PostItem = function() end,
  PostCommodity = function() end,
  SendSellSearchQuery = function() end,
}
env.C_Item = { GetItemID = function(loc) return loc.id end, GetItemLink = function() return nil end }
env.GetItemInfo = function(id) if id == 4576 then return "Bandit Cinch" end end
env.hooksecurefunc(env.C_AuctionHouse, "PostItem", function(loc) record(loc) end)

local function load(path)
  local chunk = assert(loadfile(path))
  setfenv(chunk, env)
  return chunk
end
local ns = {}
for _, path in ipairs({ "FALProbe/FALProbe.lua", "FALProbe/AuctionMaster.lua", "FALProbe/Suffix.lua" }) do
  load(path)("FALProbe", ns)
end
local function fire(e, ...)
  for _, f in ipairs(all) do
    local h = f._events[e] and f._scripts.OnEvent
    if h then h(f, e, ...) end
  end
end
local slash = env.SlashCmdList.AHLPROBE
local p = env.FAL_PROBE
fire("PLAYER_LOGIN")

-- ## FAL-192: glyphs cover the Latin-1 letters the Spanish text draws; a glyph the font lacks is left out
slash("glyphs")
local g = p.glyphs
check(g and g.em and g.em[12], "/ahlprobe glyphs saves widths at the base size")
local row12 = g and g.em and g.em[12] or {}
check(row12[65] == 500, "A is 6 px at 12 = 500/1000 em (" .. tostring(row12[65]) .. ")")
check(row12["\195\169"] == 500, "é is measured")
check(row12["\194\171"] ~= nil and row12["\226\128\156"] ~= nil, "« and “ are measured")
check(row12["\226\132\150"] == nil, "a glyph measuring 0 (not in the font) is left out")
local Conv = dofile("scripts/glyphs_from_probe.lua")
check(Conv.convert(p) ~= nil, "the converter takes the new table")

-- ## FAL-325: AuctionMaster
local am = p.am
check(am and am.login and am.login.atLogin and am.login.atLogin.usualPrice == true,
  "AuctionMaster.API.GetUsualPrice is seen at PLAYER_LOGIN")
check(am and am.login and am.login.version == "v12.1.9", "AuctionMaster's version is saved")

-- tabs: the AH's own, Auctionator's, AuctionMaster's and the Ledger reopen tab along the bottom edge
local ah = create("Frame", "AuctionHouseFrame", env.UIParent)
ah._rect = { 100, 900, 700, 200 }
env.AuctionHouseFrame = ah
local function tab(text, l, r, parent, t, b)
  local b2 = create("Button", nil, parent or ah)
  b2._rect, b2._text = { l, r, t or 205, b or 173 }, text
  return b2
end
ah.Tabs = { tab("Buy", 110, 200), tab("Sell", 200, 290) }
tab("Auctionator", 290, 400)
tab("Bargains", 380, 470)
tab("Ledger", 800, 880, env.UIParent)
tab("Elsewhere", 100, 200, ah, 600, 580)
slash("am tabs")
local tr = am.tabs and am.tabs[#am.tabs]
check(tr and #tr.tabs == 5, "five tabs along the AH's bottom edge (" .. tostring(tr and #tr.tabs) .. ")")
check(tr and #tr.overlaps == 1 and ((tr.overlaps[1].a == "Auctionator" and tr.overlaps[1].b == "Bargains")
  or (tr.overlaps[1].a == "Bargains" and tr.overlaps[1].b == "Auctionator")), "Auctionator and Bargains overlap")
local ledgerTab
for _, t in ipairs(tr and tr.tabs or {}) do if t.text == "Ledger" then ledgerTab = t end end
check(ledgerTab and ledgerTab.ours == true, "the Ledger reopen tab is marked ours")

-- panels: what lies on our side panel, outermost frame per branch, our own children and its ancestors skipped
local slide = create("Frame", nil, ah)
slide._rect = { 880, 1100, 650, 400 }
slide._name = "AMSlideOut"
local inner = create("Frame", "AMSlideInner", slide)
inner._rect = { 950, 1000, 600, 500 }
local ownChild = create("Frame", "OurRow", panel)
ownChild._rect = { 910, 1190, 690, 680 }
create("Frame", "FarAway", env.UIParent)._rect = { 0, 50, 50, 0 }
slash("am panels")
local pr = am.panels and am.panels[#am.panels]
check(pr and #pr.frames == 1 and pr.frames[1].name == "AMSlideOut",
  "only the slide-out lies on our panel (" .. tostring(pr and #pr.frames) .. ")")

-- bags: our badge beside a frame drawn 5 levels above the button
local cf = create("Frame", "ContainerFrame1", env.UIParent)
cf._rect = { 0, 200, 200, 0 }
local function button(l, t)
  local btn = create("Button", nil, cf)
  btn._rect, btn._level = { l, l + 37, t, t - 37 }, 5
  local fs = btn:CreateFontString()
  fs._rect, fs.falCorner, fs._text = { l + 20, l + 35, t - 2, t - 12 }, "TOPRIGHT", "AH"
  btn.falBadge = fs
  return btn
end
local b1 = button(10, 100)
local icon = create("Frame", nil, b1)
icon._rect, icon._level = { 23, 48, 101, 76 }, 10
button(60, 100)
slash("am bags")
local br = am.bags and am.bags[#am.bags]
check(br and br.buttons == 2 and br.overlapping == 1, "two badges, one covered (" .. tostring(br and br.buttons) .. ", "
  .. tostring(br and br.overlapping) .. ")")
check(br and br.samples[1] and br.samples[1].over[1].delta == 5, "the cover is 5 levels above the button")
check(br and br.am and br.am.bagIconSize == 24 and br.am.bagIcons == "icons", "AuctionMaster's bag icon setting is saved")
check(br and br.corner == "TOPRIGHT" and br.hosts.ContainerFrame1 and br.hosts.ContainerFrame1.buttons == 2,
  "corner and host are saved")

-- posts: a post from AuctionMaster's Sell form, recorded once, then a double record
stack = "Interface/AddOns/FALProbe/AuctionMaster.lua:10: in function <x>\n"
  .. "Interface/AddOns/AuctionMaster/src/sell/SellForm.lua:120: in function <y>\n"
env.C_AuctionHouse.PostItem({ id = 4576 }, 1, 1, 0, 100)
runTimers()
local post = am.posts and am.posts[#am.posts]
check(post and post.by == "AuctionMaster" and post.itemID == 4576, "the post is from AuctionMaster")
check(post and post.calls == 1 and post.recorded == 1 and post.once == true, "recorded exactly once")
double = true
clock = clock + 60
env.C_AuctionHouse.PostItem({ id = 4576 }, 1, 1, 0, 100)
runTimers()
post = am.posts[#am.posts]
check(post.recorded == 2 and post.once == false, "a double record shows")
double = false

-- watch: the Sniper searches, AuctionMaster browses before the answer, a query is dropped
slash("am watch on")
stack = "Interface/AddOns/ForeverAuctionatorLedger/Source/Ledger/Sniper.lua:465: in function <z>\n"
env.C_AuctionHouse.SendSearchQuery({ itemID = 2589 }, {}, false)
stack = "Interface/AddOns/AuctionMaster/src/scan/Scan.lua:80: in function <w>\n"
env.C_AuctionHouse.SendSellSearchQuery({ itemID = 2770 }, {}, false)
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 2589 })
local s = ns.amWatchSummary and ns.amWatchSummary()
check(s and s.calls.ForeverAuctionatorLedger == 1 and s.calls.AuctionMaster == 1, "calls counted per addon")
check(s and s.overlaps == 1, "AuctionMaster's query while the Sniper's waits is an overlap")
check(s and s.events.AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED == 1, "a dropped query is counted")
slash("am watch off")
env.C_AuctionHouse.SendSearchQuery({ itemID = 1 }, {}, false)
check(ns.amWatchSummary().calls.AuctionMaster == 1 and #am.watch.log == 4, "nothing logged with the watch off")

-- ## FAL-522: the bare-key search against the variants the AH lists
AH.sent, AH.browseSent = {}, {}
ah._shown = false
slash("suffix 4576")
check(#AH.browseSent == 0 and #AH.sent == 0, "no search while the AH is closed")
ah._shown = true
local function variant(suffix) return { itemID = 4576, itemLevel = 20, itemSuffix = suffix, battlePetSpeciesID = 0 } end
AH.browse = { { itemKey = variant(1203), totalQuantity = 2 }, { itemKey = variant(1204), totalQuantity = 1 },
  { itemKey = { itemID = 999, itemLevel = 1, itemSuffix = 0 }, totalQuantity = 5 } }
local function rowOf(suffix) return { itemKey = variant(suffix), quantity = 1, buyoutAmount = 100,
  itemLink = "|cff1eff00|Hitem:4576:0:0:0:0:0:" .. suffix .. ":0|h[Bandit Cinch]|h|r" } end
AH.rows = { rowOf(1203), rowOf(1203) }
slash("suffix |cff1eff00|Hitem:4576:0:0:0:0:0:1203:0|h[Bandit Cinch of the Bear]|h|r")
check(#AH.browseSent == 1 and AH.browseSent[1].searchString == "Bandit Cinch", "browses by the base name")
fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
check(#AH.sent == 1 and AH.makeKeyArgs.n == 1 and AH.makeKeyArgs[1] == 4576, "searches by the bare key, as the Sniper")
check(AH.sent[1] and AH.sent[1].separate == false, "same separateOwnerItems as the Sniper")
fire("ITEM_SEARCH_RESULTS_UPDATED", variant(0))
runTimers()
local run = p.suffix and p.suffix[#p.suffix]
check(run and run.verdict == "some", "one of two listed versions found: some (" .. tostring(run and run.verdict) .. ")")
check(run and #run.missing == 1 and run.missing[1] == "1204", "the missing version is named")
AH.rows = { rowOf(1203), rowOf(1204) }
slash("suffix 4576")
fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
fire("ITEM_SEARCH_RESULTS_UPDATED", variant(0))
runTimers()
run = p.suffix[#p.suffix]
check(run.verdict == "all" and #run.missing == 0, "every listed version found: all")

if failed > 0 then print(failed .. " of " .. total .. " probe checks failed"); os.exit(1) end
print("probe in-game checks: " .. total .. " passed")
