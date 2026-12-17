-- Mail helper (AHL-187): which bag items go to which alt at the mailbox. A route is a category word and an alt
-- (settings.mailRoutes[i] = { word, alt }; words default to "Auction" and "Disenchant", no alt until one is picked in
-- Settings > Mail > Mail helper). An item goes on a route when the bag addon files it under a category whose name holds the
-- word, any case: BetterBags (the category its bag shows for the slot), Baganator (custom categories: items dragged in,
-- then the category's search through Syndicator) or Bagnon (custom rules with a search; macro rules are never run).
-- With none of them, the sell verdict picks (route 1 takes the items best posted on the AH, route 2 the ones best
-- disenchanted) unless settings.mailNoFallback. Soulbound, quest and openable items are never on a route.
-- Fill(i) only fills the Send Mail frame: To: gets the alt and up to 12 of the route's items are attached; the player
-- presses Send, then Fill again attaches the rest. FillTo(i) and SetTo(name) only write To: (FAL-362), for a mail the
-- player fills by hand. Nothing here sends mail. The panel is UI/MailHelper.lua, with the To: alt menu and the
-- Inbox's Gold only button (FAL-283, "Gold only" at the end of this file).
local A = FAL
local L = A.L
local MH = {}
A.MailHelper = MH

MH.ROUTES = {
  { word = "Auction", way = "ah", label = L["AH"], color = "|cffffd100" },
  { word = "Disenchant", way = "de", label = L["Disenchant"], color = "|cffa335ee" },
}
MH.MAX_ATTACH = 12 -- ATTACHMENTS_MAX_SEND
MH.SOURCE_LABEL = { betterbags = L["BetterBags categories"], baganator = L["Baganator categories"],
  bagnon = L["Bagnon rules"] }
-- The bag addons' own names (never translated): the name a sentence puts in front of "Auction category".
MH.SOURCE_NAME = { betterbags = "BetterBags", baganator = "Baganator", bagnon = "Bagnon" }

local function settings()
  local db = A.DB and A.DB.ready and A.DB.Get()
  return db and db.settings or {}
end

local function route(i)
  local t = settings().mailRoutes
  return type(t) == "table" and type(t[i]) == "table" and t[i] or nil
end

local function trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

-- The category word of route i (the default when unset).
function MH.Word(i)
  local r = route(i)
  local w = r and type(r.word) == "string" and trim(r.word) or ""
  return w ~= "" and w or MH.ROUTES[i].word
end

-- The alt of route i, or nil.
function MH.Alt(i)
  local r = route(i)
  local a = r and type(r.alt) == "string" and trim(r.alt) or ""
  return a ~= "" and a or nil
end

local function setField(i, k, v)
  local s = A.DB.Get().settings
  s.mailRoutes = type(s.mailRoutes) == "table" and s.mailRoutes or {}
  local r = type(s.mailRoutes[i]) == "table" and s.mailRoutes[i] or {}
  s.mailRoutes[i] = r
  r[k] = v
  if r.word == nil and r.alt == nil then s.mailRoutes[i] = nil end
  if next(s.mailRoutes) == nil then s.mailRoutes = nil end
end

-- The default word or an empty one clears the setting.
function MH.SetWord(i, w)
  w = trim(w)
  setField(i, "word", (w ~= "" and w:lower() ~= MH.ROUTES[i].word:lower()) and w or nil)
end

function MH.SetAlt(i, name)
  name = trim(name)
  setField(i, "alt", name ~= "" and name or nil)
end

function MH.Fallback() return not settings().mailNoFallback end
function MH.SetFallback(on) A.DB.Get().settings.mailNoFallback = (not on) and true or nil end

-- Characters on this realm to mail to, by name, without the current one: every character the ledger has seen here
-- (gold, inventory and net worth snapshots, records), plus the alts already picked.
function MH.Alts(db)
  local U = A.Util
  local realm, me = U.Realm(), U.Char()
  local seen, out = {}, {}
  local function add(key)
    if type(key) ~= "string" or key == me then return end
    local name, r = key:match("^(.-)%-(.*)$")
    if not name then name, r = key, realm end
    if r == realm and name ~= "" and not seen[name] then seen[name] = true; out[#out + 1] = name end
  end
  for _, t in ipairs({ db.gold, db.inv, db.worth }) do
    if type(t) == "table" then for key in pairs(t) do add(key) end end
  end
  for _, key in ipairs(A.Query.Chars(db, realm)) do add(key) end
  for i = 1, #MH.ROUTES do local a = MH.Alt(i); if a then add(a .. "-" .. realm) end end
  table.sort(out)
  return out
end

-- The class colour code ("|cffrrggbb") of a character on this realm, from db.classes (Recorder/Gold.lua), or nil.
-- name: "Name" (this realm) or "Name-Realm".
function MH.ClassColor(name)
  if type(name) ~= "string" or name == "" then return nil end
  local db = A.DB and A.DB.ready and A.DB.Get()
  local t = db and db.classes
  local file = type(t) == "table" and t[name:find("-", 1, true) and name or (name .. "-" .. A.Util.Realm())]
  local c = type(file) == "string" and type(RAID_CLASS_COLORS) == "table" and RAID_CLASS_COLORS[file]
  if type(c) ~= "table" then return nil end
  if type(c.colorStr) == "string" and #c.colorStr == 8 then return "|c" .. c.colorStr end
  if type(c.r) ~= "number" or type(c.g) ~= "number" or type(c.b) ~= "number" then return nil end
  local function byte(v) return math.floor(math.max(0, math.min(1, v)) * 255 + 0.5) end
  return string.format("|cff%02x%02x%02x", byte(c.r), byte(c.g), byte(c.b))
end

-- The name in its class colour, or as it is when the class is unknown.
function MH.ClassName(name)
  local c = MH.ClassColor(name)
  return c and (c .. name .. "|r") or name
end

-- ## Bag addons ------------------------------------------------------------------------------

-- Lower-case word test: the first route whose word the category name holds, or nil.
function MH.RouteFor(name)
  if type(name) ~= "string" or name == "" then return nil end
  name = name:lower()
  for i = 1, #MH.ROUTES do
    if name:find(MH.Word(i):lower(), 1, true) then return i end
  end
  return nil
end

local function betterBags()
  if type(LibStub) ~= "table" and type(LibStub) ~= "function" then return nil end
  local okl, ace = pcall(LibStub, "AceAddon-3.0", true)
  if not okl or type(ace) ~= "table" or type(ace.GetAddon) ~= "function" then return nil end
  local ok, addon = pcall(ace.GetAddon, ace, "BetterBags", true)
  if not ok or type(addon) ~= "table" or type(addon.GetModule) ~= "function" then return nil end
  local okm, items = pcall(addon.GetModule, addon, "Items", true)
  if okm and type(items) == "table" and type(items.GetItemDataFromSlotKey) == "function" then return items, addon end
  return nil
end
MH.BetterBags = betterBags

local function bagnonSets()
  if type(Bagnon) == "table" and type(Bagnon.sets) == "table" then return Bagnon.sets end
  if type(Bagnon_Sets) == "table" then return Bagnon_Sets end
  return nil
end

-- The bag addon whose categories decide: "betterbags" | "baganator" | "bagnon" | nil.
function MH.Source()
  if betterBags() then return "betterbags" end
  if type(BAGANATOR_CONFIG) == "table" and Baganator ~= nil then return "baganator" end
  if bagnonSets() then return "bagnon" end
  return nil
end

-- BetterBags: the category of the slot without "Recent Items" (derived.base), else the one its bag shows.
local function betterBagsMatcher()
  local items = betterBags()
  return function(e)
    local ok, data = pcall(items.GetItemDataFromSlotKey, items, e.bag .. "_" .. e.slot)
    if not ok or type(data) ~= "table" then return nil end
    local d, info = data.derived, data.itemInfo
    local cat = type(d) == "table" and type(d.base) == "string" and d.base or nil
    if not cat and type(info) == "table" then cat = info.category end
    return MH.RouteFor(cat)
  end
end

-- Baganator: items dragged into a category belong to it whatever the searches say; else the first custom category of a
-- route whose search Syndicator matches.
local function baganatorMatcher()
  local cfg = BAGANATOR_CONFIG
  local cats = type(cfg.custom_categories) == "table" and cfg.custom_categories or {}
  local mods = type(cfg.category_modifications) == "table" and cfg.category_modifications or {}
  local addedTo, searches = {}, {}
  for key, m in pairs(mods) do
    if type(m) == "table" and type(m.addedItems) == "table" then
      local c = cats[key]
      local r = type(c) == "table" and MH.RouteFor(c.name) or false
      for id in pairs(m.addedItems) do addedTo[id] = addedTo[id] or r end
    end
  end
  for _, c in pairs(cats) do
    local r = type(c) == "table" and MH.RouteFor(c.name)
    if r and type(c.search) == "string" and c.search ~= "" then searches[#searches + 1] = { r = r, search = c.search:lower() } end
  end
  table.sort(searches, function(a, b) if a.r ~= b.r then return a.r < b.r end return a.search < b.search end)
  local S = type(Syndicator) == "table" and type(Syndicator.Search) == "table" and Syndicator.Search or nil
  local check = S and type(S.CheckItem) == "function" and S.CheckItem or nil
  return function(e)
    local added = addedTo["i:" .. e.itemID]
    if added ~= nil then return added or nil end
    if not (check and e.link) then return nil end
    for _, s in ipairs(searches) do
      local item = { itemLink = e.link, itemID = e.itemID, itemCount = e.count, isBound = e.bound, fullMatchInfo = {} }
      local ok, hit = pcall(check, item, s.search)
      if ok and hit == true then return s.r end
    end
    return nil
  end
end

-- Bagnon: custom rules titled with a route's word that are a search (ItemSearch-1.3 on the item link).
local function bagnonMatcher()
  local sets = bagnonSets()
  local rules = {}
  for _, rule in ipairs(type(sets.customRules) == "table" and sets.customRules or {}) do
    local r = type(rule) == "table" and MH.RouteFor(rule.title)
    if r and type(rule.search) == "string" and rule.search ~= "" then rules[#rules + 1] = { r = r, search = rule.search } end
  end
  table.sort(rules, function(a, b) return a.r < b.r end)
  local okl, lib = pcall(LibStub, "ItemSearch-1.3", true)
  if not okl or type(lib) ~= "table" or type(lib.Matches) ~= "function" then lib = nil end
  return function(e)
    if not (lib and e.link) then return nil end
    for _, rule in ipairs(rules) do
      local ok, hit = pcall(lib.Matches, lib, e.link, rule.search)
      if ok and hit then return rule.r end
    end
    return nil
  end
end

-- No bag addon: the route whose way is the item's best way to sell. Stays in the bags: a profession tool this character
-- uses, an item Polestar says a quest or guide step needs, an item marked Keep (Kept), and an item with any unit held
-- for Targets (SA.HoldBack's notion; the whole stack stays, not only the held units). SA.HeldUnits is min(units, held),
-- so the slot's own count tells whether any is held; the reagents of a tracked SkillUp route count too. A slot is priced
-- for all the item's bag units (SA.BagUnits), as the Bags page prices the item, so every slot of it takes one route.
local function verdictMatcher()
  local SA = A.SellAdvisor
  local db, now = A.DB.Get(), time()
  local ctx = SA.Context(db, now)
  local held = {}
  return function(e)
    if SA.ToolInUse(e, ctx) then return nil end
    if A.Polestar.Needed(e.itemID) then return nil end
    if A.Kept.Is(db, e.itemID) then return nil end
    if held[e.itemID] == nil then held[e.itemID] = SA.HeldUnits(db, e.itemID, e.count or 1, now) > 0 end
    if held[e.itemID] then return nil end
    local slotCount = e.count
    e.count = SA.BagUnits(e)
    local ok, r = pcall(SA.Evaluate, e, ctx)
    e.count = slotCount
    local best = ok and type(r) == "table" and r.best
    for i, rt in ipairs(MH.ROUTES) do if rt.way == best then return i end end
    return nil
  end
end

-- The fallback matcher judges per slot with SellAdvisor.Evaluate, after leaving out tools, kept and held items.
-- fn(e) -> route index or nil for one bag slot (SellAdvisor.ReadSlot entry), and the source; nil fn when nothing decides.
function MH.Matcher()
  local src = MH.Source()
  if src == "betterbags" then return betterBagsMatcher(), src end
  if src == "baganator" then return baganatorMatcher(), src end
  if src == "bagnon" then return bagnonMatcher(), src end
  if MH.Fallback() then return verdictMatcher(), nil end
  return nil, nil
end

-- ## Send Mail frame ----------------------------------------------------------------------------

local function sendBox() return type(SendMailNameEditBox) == "table" and SendMailNameEditBox or nil end

-- The mailbox is open (MAIL_SHOW until MAIL_CLOSED). Registered at load, before the panel's own handlers, so the
-- panel sees the flag already cleared on MAIL_CLOSED.
MH.mailOpen = false
A.Events.Register("MAIL_SHOW", function() MH.mailOpen = true end)
A.Events.Register("MAIL_CLOSED", function() MH.mailOpen = false end)

-- Writing a mail right now: the mailbox is open and its Send Mail tab is on screen. IsVisible, not IsShown: closing the
-- mailbox hides MailFrame and leaves SendMailFrame's own shown flag set. With the mail closed a bag item use would
-- sell it at a merchant, move it at the bank or use it.
function MH.SendOpen()
  if not MH.mailOpen then return false end
  local mf, sf = type(MailFrame) == "table" and MailFrame or nil, type(SendMailFrame) == "table" and SendMailFrame or nil
  if not (mf and sf and mf:IsVisible() and sf:IsVisible()) then return false end
  if type(mf.selectedTab) == "number" and mf.selectedTab ~= 2 then return false end -- 1 = Inbox, 2 = Send Mail
  return true
end

local function maxAttach()
  return type(ATTACHMENTS_MAX_SEND) == "number" and ATTACHMENTS_MAX_SEND or MH.MAX_ATTACH
end

-- Attachment slots in use on the mail being written.
function MH.Attached()
  if type(GetSendMailItem) ~= "function" then return 0 end
  local n = 0
  for k = 1, maxAttach() do
    local ok, name = pcall(GetSendMailItem, k)
    if ok and name then n = n + 1 end
  end
  return n
end

function MH.Recipient()
  local box = sendBox()
  local ok, t = pcall(function() return box and box:GetText() end)
  return ok and type(t) == "string" and t or ""
end

-- Same character: "Alt" and "alt-Realm" both name Alt.
function MH.SameName(text, alt)
  if not (text and alt) then return false end
  text, alt = trim(text):lower(), alt:lower()
  return text == alt or text:sub(1, #alt + 1) == alt .. "-"
end

-- ## Scan and lines -----------------------------------------------------------------------------

-- The bags now: { source, decides, attached, recipient, routes = { [i] = { items = {e...}, locked = n } } }. A locked
-- item is held by the client (attached to this mail, or on the cursor) and is not attached again. Ignored items
-- (Ledger/IgnoredItems.lua) are on no route.
function MH.Scan()
  local SA = A.SellAdvisor
  local match, src = MH.Matcher()
  local out = { source = src, decides = match ~= nil, attached = MH.Attached(), recipient = MH.Recipient(), routes = {} }
  for i = 1, #MH.ROUTES do out.routes[i] = { items = {}, locked = 0 } end
  local api = SA.ContainerApi()
  if not (match and api) then return out end
  local db = A.DB.Get()
  local bags = A.InventoryRecorder and A.InventoryRecorder.BagIDs() or { 0, 1, 2, 3, 4 }
  for _, bag in ipairs(bags) do
    local ok, n = pcall(api.numSlots, bag)
    if ok and type(n) == "number" then
      for slot = 1, n do
        local e = SA.ReadSlot(api, bag, slot)
        local i = e and not A.IgnoredItems.Is(db, e.itemID) and not SA.SkipReason(e) and match(e) -- an ignored item is on no route
        if i and out.routes[i] then
          local r = out.routes[i]
          r.items[#r.items + 1] = e
          if e.locked then r.locked = r.locked + 1 end
        end
      end
    end
  end
  return out
end


-- The route's alt is the character playing: the mailbox refuses mail to yourself.
local function isSelf(alt) return MH.SameName(A.Util.Char(), alt) end

-- The panel line of route i: text, and whether a click does something ("alt" = no alt picked yet, open the settings;
-- "fill" = fill the mail; nil = nothing to do).
function MH.Line(i, scan)
  local rt, r = MH.ROUTES[i], scan.routes[i]
  local word = rt.color .. (scan.source and MH.Word(i) or rt.label) .. "|r"
  local alt = MH.Alt(i)
  local n = #r.items
  if not alt then return L["Pick an alt for %s"]:format(word), "alt" end
  if isSelf(alt) then return L["You are the %s alt"]:format(word), nil end
  if r.locked > 0 and MH.SameName(scan.recipient, alt) then
    local more = r.locked < n and scan.attached < maxAttach()
    return L["%d of %d %s items attached"]:format(r.locked, n, word), more and "fill" or nil
  end
  local who = MH.ClassName(alt)
  if n == 0 then return L["No %s items for %s"]:format(word, who), nil end
  return (n == 1 and L["Send %d %s item to %s"] or L["Send %d %s items to %s"]):format(n, word, who), "fill"
end

-- The short form of MH.Line for the panel's button (the tooltip shows the full line).
function MH.Label(i, scan)
  local rt, r = MH.ROUTES[i], scan.routes[i]
  local word = rt.color .. (scan.source and MH.Word(i) or rt.label) .. "|r"
  local alt, n = MH.Alt(i), #r.items
  if not alt then return L["Pick %s alt"]:format(word) end
  if isSelf(alt) then return L["Can't send to self"] end
  if r.locked > 0 and MH.SameName(scan.recipient, alt) then return L["%d/%d %s attached"]:format(r.locked, n, word) end
  if n == 0 then return L["No %s items"]:format(word) end
  return L["Send %d %s"]:format(n, word)
end

-- The alt the To: button of route i writes: its alt, or nil when none is picked or it is the character playing.
function MH.ToAlt(i)
  local alt = MH.Alt(i)
  return alt and not isSelf(alt) and alt or nil
end

-- Fill the mail for route i: To: becomes its alt (a mail started for someone else gives its attachments back to the
-- bags first), then its unlocked items go into the free attachment slots. Scans the bags itself, so a bag sort since
-- the panel's last scan cannot point a slot at another item. Returns the number attached, or nil and why.
function MH.Fill(i)
  local alt = MH.Alt(i)
  if not alt then return nil, L["no alt"] end
  if isSelf(alt) then return nil, L["you are that alt"] end
  if not MH.SendOpen() then return nil, L["Send Mail is not open"] end
  if InCombatLockdown and InCombatLockdown() then return nil, L["in combat"] end
  local box = sendBox()
  if not box then return nil, L["no Send Mail frame"] end
  local use = (C_Container and C_Container.UseContainerItem) or UseContainerItem
  if type(use) ~= "function" then return nil, L["no container API"] end
  local scan = MH.Scan()
  local attached = scan.attached
  if not MH.SameName(MH.Recipient(), alt) then
    -- another alt's items stay out of this mail: give them back first, or change nothing
    if attached > 0 then
      if type(ClickSendMailItemButton) ~= "function" then return nil, L["take the attachments off first"] end
      for k = 1, maxAttach() do
        local ok, name = pcall(GetSendMailItem, k)
        if ok and name then pcall(ClickSendMailItemButton, k, true) end
      end
      attached = 0
    end
    box:SetText(alt)
  end
  local free, n = maxAttach() - attached, 0
  for _, e in ipairs(scan.routes[i].items) do
    if n >= free then break end
    if not e.locked then
      if pcall(use, e.bag, e.slot) then n = n + 1 end
    end
  end
  return n
end

-- Only To: becomes name; the attachments and the rest of the mail stay as they are. Returns true, or nil and why.
function MH.SetTo(name)
  if not MH.SendOpen() then return nil, L["Send Mail is not open"] end
  local box = sendBox()
  if not box then return nil, L["no Send Mail frame"] end
  box:SetText(name)
  return true
end

-- To: becomes the alt of route i, nothing attached (the paper plane beside its line).
function MH.FillTo(i)
  local alt = MH.Alt(i)
  if not alt then return nil, L["no alt"] end
  if isSelf(alt) then return nil, L["you are that alt"] end
  return MH.SetTo(alt)
end

-- ## Gold only (FAL-283) ------------------------------------------------------------------------

-- The Inbox's Gold only button: one press takes the gold of every mail that holds some and asks no C.O.D. (a
-- readable C.O.D. of 0: a mail whose C.O.D. cannot be read is skipped). Items, letters and C.O.D. mail stay in the
-- inbox, so a mailbox kept as storage stays as it is. TakeInboxMoney only, one mail at a time, highest index first
-- (an emptied mail leaving the inbox moves no mail still to take). An unread AH sale mail is read first
-- (GetInboxText, as opening it by hand does), so its invoice loads and the ledger records the full sale; its gold
-- is taken on the next step, once the recorder has had its update to read the invoice (a mail already read is taken
-- at once). The next take waits for the server's answer (MAIL_INBOX_UPDATE, then GOLD_STEP), or GOLD_WAIT without
-- one. The same mail (index, gold, sender, subject, daysLeft) picked GOLD_TRIES times in a row is refused by the
-- server: stop and say so, naming the gold cap when that is why. Closing the mailbox or a second press stops it. The
-- recorders see each take through their TakeInboxMoney hooks, as with any mail opener.
MH.GOLD_STEP = 0.3 -- seconds after the server's answer
MH.GOLD_WAIT = 2 -- seconds without an answer before trying again
MH.GOLD_TRIES = 3
local function number(v) return A.Util.Readable(v) and type(v) == "number" end

-- Copper a character can hold: the client's MAX_MONEY. Without it, the classic cap of 214,748g 36s 47c (2^31 - 1),
-- unless have (the money on hand, when the caller knows it) is already past that: then the retail cap of
-- 9,999,999g 99s 99c.
MH.CLASSIC_CAP, MH.RETAIL_CAP = 2147483647, 99999999999
function MH.GoldCap(have)
  if number(MAX_MONEY) and MAX_MONEY > 0 then return MAX_MONEY end
  if number(have) and have > MH.CLASSIC_CAP then return MH.RETAIL_CAP end
  return MH.CLASSIC_CAP
end

function MH.GoldOn() return settings().mailGold ~= false end
function MH.SetGoldOn(on)
  local s = A.DB.Get().settings
  if on then s.mailGold = nil else s.mailGold = false end
end

local function mailboxOpen()
  local mf = type(MailFrame) == "table" and MailFrame or nil
  return MH.mailOpen and mf ~= nil and mf:IsVisible() and true or false
end

-- The Inbox tab is on screen: the Gold only button shows only there.
function MH.InboxOpen()
  if not mailboxOpen() then return false end
  local inbox = type(InboxFrame) == "table" and InboxFrame or nil
  if inbox then return inbox:IsVisible() and true or false end
  return MailFrame.selectedTab ~= 2
end

local function readable(v) if A.Util.Readable(v) then return v end end

-- The mails with gold to take now, highest index first:
-- { n, money, list = { { i, money, sender, subject, days, canReply } } }.
-- Only a readable C.O.D. of 0 counts as none: taking the gold of a C.O.D. mail is never right.
function MH.GoldScan()
  local out = { n = 0, money = 0, list = {} }
  if type(GetInboxNumItems) ~= "function" or type(GetInboxHeaderInfo) ~= "function" then return out end
  local ok, n = pcall(GetInboxNumItems)
  if not (ok and number(n)) then return out end
  for i = n, 1, -1 do
    local okH, _, _, sender, subject, money, cod, daysLeft, _, _, _, _, canReply = pcall(GetInboxHeaderInfo, i)
    if okH and number(money) and money > 0 and number(cod) and cod == 0 then
      out.n, out.money = out.n + 1, out.money + money
      out.list[#out.list + 1] = { i = i, money = money, sender = readable(sender), subject = readable(subject),
        days = number(daysLeft) and daysLeft or nil, canReply = canReply }
    end
  end
  return out
end

local function takeMoney()
  if type(TakeInboxMoney) == "function" then return TakeInboxMoney end
  return type(C_Mail) == "table" and type(C_Mail.TakeInboxMoney) == "function" and C_Mail.TakeInboxMoney or nil
end

local gold -- the running sweep: { mails, last, tries, waiting, timer }

local function goldChanged() if MH.OnGold then pcall(MH.OnGold) end end

local function goldWait(sec)
  local g = gold
  if g.timer then g.timer:Cancel() end
  g.timer = C_Timer.NewTimer(sec, function() if gold == g then g.timer = nil; MH.GoldStep() end end)
end

function MH.GoldRunning() return gold ~= nil end
function MH.GoldTaken() return gold and gold.mails or 0 end

-- End the sweep. why: "done", "refused", "cap" (refused at the gold cap), "closed", or "stopped" (the player's
-- second press). MH.goldLast keeps it.
function MH.GoldStop(why)
  local g = gold
  if not g then return nil end
  gold = nil
  if g.timer then g.timer:Cancel(); g.timer = nil end
  g.why = why or "stopped"
  if g.why == "refused" or g.why == "cap" then
    g.mails = g.mails - 1
    A.Print(g.why == "cap" and L["Take gold: gold cap reached, the rest stays in your mail."]
      or L["Take gold: the mailbox did not hand over the gold. Try again."])
  end
  MH.goldLast = g
  goldChanged()
  return g
end

-- The mail of the last take again: same index, gold, sender and subject, and a daysLeft within a minute. A full
-- inbox refills its tail, so the same sale again can land in the same slot; it was sent at another time.
local DAY_MINUTE = 1 / 1440
local function sameMail(a, b)
  if not (a and b) or a.i ~= b.i or a.money ~= b.money or a.sender ~= b.sender or a.subject ~= b.subject then
    return false
  end
  return not (a.days and b.days) or math.abs(a.days - b.days) <= DAY_MINUTE
end

-- Taking money copper would go past the gold cap: the server refuses such a take whole. have: the money on hand
-- (GetMoney() when nil). False when either is unreadable.
function MH.OverCap(money, have)
  if have == nil and type(GetMoney) == "function" then
    local ok, v = pcall(GetMoney)
    have = ok and v or nil
  end
  return number(have) and number(money) and have + money > MH.GoldCap(have) or false
end

-- An unread AH sale mail: read it, as opening it by hand does, so the client loads its invoice and the ledger
-- records the sale in full (buyer, cut, deposit) instead of estimating it from the gold taken. True when it read
-- the mail: the invoice may arrive only with the next update, so the caller takes the gold on the next step.
local function openInvoice(e)
  if type(GetInboxText) ~= "function" or not (A.Mail and A.Mail.AHSubject) then return false end
  if A.Mail.AHSubject(e.subject, e.canReply) ~= "sold" then return false end
  if type(GetInboxInvoiceInfo) == "function" then
    local ok, itype = pcall(GetInboxInvoiceInfo, e.i)
    if ok and A.Util.Readable(itype) and itype == "seller" then return false end
  end
  return (pcall(GetInboxText, e.i))
end

-- One take: the highest mail with gold, then wait for the server.
function MH.GoldStep()
  if not gold then return end
  if not mailboxOpen() then return MH.GoldStop("closed") end
  local e = MH.GoldScan().list[1]
  if not e then return MH.GoldStop("done") end
  local readNow = sameMail(e, gold.read)
  gold.read = nil
  local retry = sameMail(e, gold.last)
  local tries = retry and gold.tries + 1 or 1
  if tries > MH.GOLD_TRIES then return MH.GoldStop(MH.OverCap(e.money) and "cap" or "refused") end
  if not readNow and openInvoice(e) then
    gold.read, gold.waiting = e, true
    goldWait(MH.GOLD_STEP)
    return goldChanged()
  end
  -- Count the take, not the read: another mail can move ahead of a just-read sale.
  if not retry then gold.mails = gold.mails + 1 end
  gold.last, gold.tries = e, tries
  gold.waiting = true
  goldWait(MH.GOLD_WAIT)
  pcall(takeMoney(), e.i)
  goldChanged()
end

-- The press. Returns true, or nil and why (English, a key of MH.WHY_TEXT for the chat line).
MH.WHY_TEXT = {
  ["already taking"] = L["already taking"],
  ["the mailbox is not open"] = L["the mailbox is not open"],
  ["this client cannot take mail money"] = L["this client cannot take mail money"],
  ["no timer"] = L["no timer"],
  ["no gold in your mail"] = L["no gold in your mail"],
}

function MH.GoldStart()
  if gold then return nil, "already taking" end
  if not mailboxOpen() then return nil, "the mailbox is not open" end
  if not takeMoney() then return nil, "this client cannot take mail money" end
  if not (C_Timer and C_Timer.NewTimer) then return nil, "no timer" end
  if MH.GoldScan().n == 0 then return nil, "no gold in your mail" end
  gold = { mails = 0, tries = 0 }
  MH.GoldStep()
  return true
end

A.Events.Register("MAIL_INBOX_UPDATE", function()
  if gold and gold.waiting then gold.waiting = false; goldWait(MH.GOLD_STEP) end
end)
A.Events.Register("MAIL_CLOSED", function() MH.GoldStop("closed") end)
