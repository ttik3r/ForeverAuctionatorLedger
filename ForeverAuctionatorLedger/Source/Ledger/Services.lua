-- Services (FAL-284): the tips other players gave for a service tied to a trade (an enchant, a portal, a summon,
-- Pick Lock, conjured food or water; Other.NewTradeTracker tags the trade), and an enchant price list the player can
-- post to the Trade channel with one press. Pure except PostToTrade (one chat message, only from a button press).
local A = FAL
local L = A.L
local Sv = {}
A.Services = Sv

Sv.MAX_POST = 255 -- the chat line limit

local LABEL = { enchant = L["Enchant"], portal = L["Portal"], summon = L["Summon"], lockpick = L["Pick Lock"],
  conjure = L["Conjured food and water"] }

-- The Services pages (FAL-523), in tab order: Overview, then one per service.
Sv.PAGES = { "overview", "enchant", "conjure", "portal", "summon", "lockpick" }
local PAGE_LABEL = { overview = L["Overview"], enchant = L["Enchanting"], conjure = L["Water & Food"],
  portal = L["Portals"], summon = L["Summons"], lockpick = L["Lockboxes"] }
-- What a page's Trade message starts with.
local PREFIX = { enchant = L["Enchants: "], conjure = L["Water & Food: "], portal = L["Portals: "],
  summon = L["Summons: "], lockpick = L["Lockboxes: "] }
-- The class that offers a page's service (Enchanting: whoever knows an enchant).
local CLASS = { conjure = "MAGE", portal = "MAGE", summon = "WARLOCK", lockpick = "ROGUE" }
local RUNE_OF_PORTALS = 17032

function Sv.PageLabel(page) return PAGE_LABEL[page] end

-- [spellID] = static row (RecipeSources: recipe item or trainer) of every Enchanting spell, built on first use.
local enchantRows
local function enchants()
  if enchantRows then return enchantRows end
  local RS, D = A.RecipeSources, A.RecipeSources.Data()
  enchantRows = {}
  if not D then return enchantRows end
  for itemID in pairs(D.recipes or {}) do
    local row = RS.Static(itemID)
    if row.prof == "Enchanting" and row.spell and not row.out then enchantRows[row.spell] = row end
  end
  for spell in pairs(D.trainer or {}) do
    local row = RS.StaticTrainer(spell)
    if row.prof == "Enchanting" and not row.out then enchantRows[spell] = row end
  end
  return enchantRows
end

-- The enchants the Enchanting window showed (Recorder/Recipes R.Scan): AHLEDGER_DB.enchants[spellID] = { n = name,
-- r = { { itemID, count } }, kb = { [char] = true }, p = the profession's name in the client }, with the level up
-- planner's skill-up data (Ledger/LevelUp.lua: d, th, su). Most enchants come from a trainer, and the static data only
-- has those a recipe item teaches.
local function cached(db)
  db = db or (A.DB.ready and A.DB.Get())
  return db and type(db.enchants) == "table" and db.enchants or nil
end

-- Keeps a learned recipe with no product and some materials (an enchant) from the Enchanting window's schematic
-- (the caller checks the window is Enchanting; prof: its name in the client). basicType = Enum.CraftingReagentType.Basic:
-- optional and finishing reagents are left out, as Crafting.FromSchematic does. Returns the kept entry, or nil.
function Sv.Remember(db, spellID, schematic, name, char, basicType, prof)
  if type(spellID) ~= "number" or type(schematic) ~= "table" or schematic.outputItemID ~= nil then return end
  local r = {}
  for _, slot in ipairs(schematic.reagentSlotSchematics or {}) do
    local first = type(slot.reagents) == "table" and slot.reagents[1]
    local basic = slot.reagentType == nil or slot.reagentType == basicType
    if basic and type(first) == "table" and type(first.itemID) == "number" and type(slot.quantityRequired) == "number"
      and slot.quantityRequired > 0 then r[#r + 1] = { first.itemID, slot.quantityRequired } end
  end
  if #r == 0 then return end
  if type(db.enchants) ~= "table" then db.enchants = {} end
  local e = db.enchants[spellID] or {}
  e.n = type(name) == "string" and A.Util.Readable(name) and name or e.n
  e.p = type(prof) == "string" and prof or e.p
  e.r, e.kb = r, type(e.kb) == "table" and e.kb or {}
  if type(char) == "string" then e.kb[char] = true end
  db.enchants[spellID] = e
  return e
end

local function spellName(id, db)
  local c = cached(db)
  return A.Util.SpellName(id) or (c and type(c[id]) == "table" and c[id].n) or ("#" .. id)
end

-- The materials of an enchant: the window's (fresher), else the static data's; nil when neither knows it.
local function reagents(id, db)
  local c = cached(db)
  if c and type(c[id]) == "table" then return c[id].r end
  local row = enchants()[id]
  return row and (row.reagents or {})
end

-- True for an Enchanting spell that enchants an item (no product: not a rod or an oil).
function Sv.IsEnchant(spellID, db)
  return type(spellID) == "number" and reagents(spellID, db) ~= nil
end

local function itemName(id) return A.Market.NameOf(id) or ("#" .. id) end

-- The conjured item a trade counts under: the one with the most units (ties: the lower ID), nil for none.
local function largest(conjured)
  local best, most
  for id, n in pairs(conjured) do
    if type(id) == "number" and type(n) == "number" and (not best or n > most or (n == most and id < best)) then
      best, most = id, n
    end
  end
  return best
end

-- Every conjured item of a trade, the most units first: "Conjured Crystal Water x20, Conjured Cinnamon Roll x10".
local function conjuredText(conjured)
  local ids, parts = {}, {}
  for id, n in pairs(conjured) do if type(id) == "number" and type(n) == "number" then ids[#ids + 1] = id end end
  table.sort(ids, function(a, b)
    if conjured[a] ~= conjured[b] then return conjured[a] > conjured[b] end
    return a < b
  end)
  for i, id in ipairs(ids) do parts[i] = itemName(id) .. " x" .. conjured[id] end
  return table.concat(parts, ", ")
end

-- The row key and label a service record counts under, and the feed's text when it differs from the label:
-- "enchant:<spellID>" (else "enchant:<the slot's text>"), "portal:<spellID>", "conjure:<itemID>" (the largest stack),
-- "lockpick:<itemID>", "summon". A record from before FAL-523 (no spell, item or conjured items) counts under the
-- bare service key.
local function serviceKey(r, db)
  local s = r.service
  if s == "enchant" then
    if type(r.spell) == "number" then return "enchant:" .. r.spell, spellName(r.spell, db) end
    if type(r.enchant) == "string" then return "enchant:" .. r.enchant, r.enchant end
  elseif s == "portal" and type(r.spell) == "number" then
    return "portal:" .. r.spell, spellName(r.spell, db)
  elseif s == "conjure" and type(r.conjured) == "table" then
    local id = largest(r.conjured)
    if id then return "conjure:" .. id, itemName(id), conjuredText(r.conjured) end
  elseif s == "lockpick" and type(r.item) == "number" then
    return "lockpick:" .. r.item, itemName(r.item)
  end
  return s, LABEL[s] or s
end

-- The trade tips in range for char (nil = everyone). range: anything Query.Filter takes (a range key or
-- { start, stop }). A tip is the gold a trade partner gave in a trade tied to a service; trades with your own
-- characters (transfers) never count. page: a page key (only that service, by row key), "overview" (every service,
-- one entry per page, labelled with the page's name) or nil (every service, by row key). Returns { tips, services
-- (trades with a tip), avg (nil without one), best = { name, tips } or nil, byService = { [key] = { label, times,
-- tips } }, feed = { { t, from, ["for"], tip } } newest first }.
function Sv.Summary(db, range, char, now, page)
  local O, Q = A.Other, A.Query
  local own = O.OwnSet(db)
  local s = { tips = 0, services = 0, byService = {}, feed = {} }
  local byFrom = {}
  local overview = page == "overview"
  for _, r in ipairs(Q.Filter(A.Archive.OtherList(db), range, char, now)) do
    if r.kind == "trade" and (r.amount or 0) > 0 and O.Kind(r, own) == "trade" and r.service
      and (page == nil or overview or r.service == page) then
      local key, label, said = serviceKey(r, db)
      said = said or label
      if overview then key, label = r.service, PAGE_LABEL[r.service] or label end
      local b = s.byService[key]
      if not b then b = { label = label, times = 0, tips = 0 }; s.byService[key] = b end
      b.times, b.tips = b.times + 1, b.tips + r.amount
      s.tips, s.services = s.tips + r.amount, s.services + 1
      local from = r.source or L["Unknown"]
      byFrom[from] = (byFrom[from] or 0) + r.amount
      s.feed[#s.feed + 1] = { t = r.t or 0, from = from, ["for"] = said, tip = r.amount }
    end
  end
  if s.services > 0 then s.avg = math.floor(s.tips / s.services + 0.5) end
  for name, tips in pairs(byFrom) do
    if not s.best or tips > s.best.tips or (tips == s.best.tips and name < s.best.name) then s.best = { name = name, tips = tips } end
  end
  table.sort(s.feed, function(a, b) return a.t > b.t end)
  return s
end

-- One of the characters char names (nil: any of your characters this one can reach, U.Unreachable): is c?
local function isChar(c, char)
  if char then return c == char end
  return not A.Util.Unreachable(c)
end

-- The enchants char knows (nil: any of your characters): { [spellID] = true }.
local function knownEnchants(db, char)
  local known = {}
  for c, set in pairs(type(db.knownRecipes) == "table" and db.knownRecipes or {}) do
    if isChar(c, char) and type(set) == "table" then
      for id in pairs(set) do if Sv.IsEnchant(id, db) then known[id] = true end end
    end
  end
  for id, e in pairs(cached(db) or {}) do
    for c in pairs(type(e) == "table" and type(e.kb) == "table" and e.kb or {}) do
      if isChar(c, char) then known[id] = true end
    end
  end
  return known
end

-- The service spells char knows (nil: any of your characters; Recorder/Services): { [spellID] = true }.
local function knownSpells(db, char)
  local known = {}
  for c, set in pairs(type(db.serviceSpells) == "table" and db.serviceSpells or {}) do
    if isChar(c, char) and type(set) == "table" then for id in pairs(set) do known[id] = true end end
  end
  return known
end

-- The page keys to show for char (nil: any of your characters), in Sv.PAGES order, Overview first: a page shows when
-- the character can offer it (its class, the enchants or service spells it knows) or has a tip of that kind on
-- record.
function Sv.Pages(db, char, now)
  local O, on = A.Other, {}
  for c, class in pairs(type(db.classes) == "table" and db.classes or {}) do
    if not char or c == char then
      for page, cl in pairs(CLASS) do if cl == class then on[page] = true end end
    end
  end
  local spells = knownSpells(db, char)
  for id in pairs(spells) do
    if O.CONJURE_SPELLS[id] then on.conjure = true elseif O.PORTAL_IDS[id] then on.portal = true end
  end
  if spells[O.SUMMON_ID] then on.summon = true end
  if spells[O.LOCKPICK_ID] then on.lockpick = true end
  if next(knownEnchants(db, char)) then on.enchant = true end
  for page in pairs(Sv.Summary(db, "all", char, now or time(), "overview").byService) do on[page] = true end
  local out = {}
  for _, page in ipairs(Sv.PAGES) do if page == "overview" or on[page] then out[#out + 1] = page end end
  return out
end

-- A row's tip mode (FAL-620): "avg" (your average tip for the row, the default), "gold" (settings.serviceTips[key],
-- as saved before the modes: an amount with no mode is Gold), "free" (the charge is the mats alone) or "any" (the
-- customer's choice: the post asks for the mats and welcomes a tip). settings.serviceTipMode[key] holds "gold", "free"
-- or "any"; Average is no entry.
local function modeOf(st, key)
  local m = type(st.serviceTipMode) == "table" and st.serviceTipMode[key]
  if m == "gold" or m == "free" or m == "any" then return m end
  if type(st.serviceTips) == "table" and st.serviceTips[key] ~= nil then return "gold" end
  return "avg"
end

-- The price list of a page (nil: Enchanting) for char (nil: any of your characters): rows { key, name, mats (what
-- the materials cost now by priceOf, 0 for a service with none, nil when one has no price), mode (the row's tip mode,
-- Sv.TipMode: "avg", "gold", "free" or "any"), tip (Gold: your saved tip, nil while the box is empty; Average: your
-- average tip for that row of all time to the silver, nil for none or under 50c; Free and Their choice: nil),
-- charge (mats + tip, nil without mats) }.
-- Enchanting: the enchants known, key = spellID (a number, also in row.spellID). Water & Food: the items of the
-- conjure spells known. Portals: the portals known, a Rune of Portals each. Summons: Ritual of Summoning. Lockboxes:
-- those the character's Lockpicking skill opens (every one while it is not read), by skill; the rest by name.
function Sv.PriceList(db, char, priceOf, now, page)
  page = page or "enchant"
  local O, rows = A.Other, {}
  local saved = db.settings and db.settings.serviceTips or {}
  local by = Sv.Summary(db, "all", nil, now or time(), page).byService
  local function add(key, name, mats)
    local mode = modeOf(db.settings or {}, key)
    local tip
    if mode == "gold" then
      tip = saved[key]
    elseif mode == "avg" then
      local b = by[type(key) == "number" and "enchant:" .. key or key]
      if b then tip = math.floor(b.tips / b.times / 100 + 0.5) * 100 end -- a price to post: "4g 87s", never "4g 87s 12c"
      if tip == 0 then tip = nil end
    end
    local row = { key = key, name = name, mats = mats, mode = mode, tip = tip, charge = mats and (mats + (tip or 0)) or nil }
    rows[#rows + 1] = row
    return row
  end
  if page == "enchant" then
    for id in pairs(knownEnchants(db, char)) do
      local mats = 0
      for _, re in ipairs(reagents(id, db)) do
        local p = priceOf(re[1])
        if not p then mats = nil; break end
        mats = mats + p * re[2]
      end
      add(id, spellName(id, db), mats).spellID = id
    end
  else
    local spells = knownSpells(db, char)
    if page == "conjure" then
      local items = {}
      for spell, item in pairs(O.CONJURE_SPELLS) do if spells[spell] then items[item] = true end end
      for item in pairs(items) do add("conjure:" .. item, itemName(item), 0) end
    elseif page == "portal" then
      local rune = priceOf(RUNE_OF_PORTALS)
      for spell in pairs(O.PORTAL_IDS) do if spells[spell] then add("portal:" .. spell, spellName(spell, db), rune) end end
    elseif page == "summon" then
      if spells[O.SUMMON_ID] then add("summon", A.Util.SpellName(O.SUMMON_ID) or LABEL.summon, 0) end
    elseif page == "lockpick" and spells[O.LOCKPICK_ID] then
      local skill
      for c, v in pairs(type(db.lockpicking) == "table" and db.lockpicking or {}) do
        if (not char or c == char) and type(v) == "number" and (not skill or v > skill) then skill = v end
      end
      for _, box in ipairs(O.LOCKBOXES) do
        if not skill or box[2] <= skill then add("lockpick:" .. box[1], itemName(box[1]), 0) end
      end
      return rows
    end
  end
  table.sort(rows, function(a, b) return a.name < b.name end)
  return rows
end

-- Saves your tip for a price list row (key: an enchant's spell ID or a row key) and makes the row Gold; nil or below 0
-- clears the amount (a row that was never set to Gold goes back to your average).
function Sv.SetTip(key, copper)
  local st = A.DB.Get().settings
  copper = tonumber(copper)
  if copper and copper >= 0 then
    st.serviceTips = st.serviceTips or {}
    st.serviceTips[key] = math.floor(copper)
    local m = st.serviceTipMode and st.serviceTipMode[key]
    if m == "free" or m == "any" then st.serviceTipMode[key] = "gold" end
  elseif st.serviceTips then
    st.serviceTips[key] = nil
  end
end

Sv.TIP_MODES = { "avg", "gold", "free", "any" }
function Sv.TipMode(key) return modeOf(A.DB.Get().settings, key) end

-- Picks a row's tip mode. Free and Their choice keep a saved amount for when the row goes back to Gold; Average drops it.
function Sv.SetTipMode(key, mode)
  local st = A.DB.Get().settings
  if mode == "avg" then
    if st.serviceTips then st.serviceTips[key] = nil end
    if st.serviceTipMode then st.serviceTipMode[key] = nil end
  elseif mode == "gold" or mode == "free" or mode == "any" then
    st.serviceTipMode = st.serviceTipMode or {}
    st.serviceTipMode[key] = mode
  end
end

-- The example amount a Gold row's empty tip box shows (the box's hint): one of a few, picked by the row key, so rows differ
-- and a redraw never changes a row's.
local EXAMPLES = { "50s", "2g", "1g 50s", "25s", "5g" }
Sv.TIP_EXAMPLES = EXAMPLES
function Sv.TipExample(key)
  local h = 0
  for i = 1, #tostring(key) do h = (h * 31 + tostring(key):byte(i)) % 1000003 end
  return EXAMPLES[h % #EXAMPLES + 1]
end

-- The rows ticked for posting (settings.servicePost[key] = true; an enchant's key is its spell ID).
function Sv.Ticked() return A.DB.Get().settings.servicePost or {} end
function Sv.SetTicked(key, on)
  local st = A.DB.Get().settings
  st.servicePost = st.servicePost or {}
  st.servicePost[key] = on and true or nil
end

-- Money for chat: "1g 20s", "35s", "8c" (no zero parts).
function Sv.Money(copper)
  copper = math.floor(tonumber(copper) or 0)
  local g, si, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
  local out = {}
  if g > 0 then out[#out + 1] = g .. "g" end
  if si > 0 then out[#out + 1] = si .. "s" end
  if c > 0 or #out == 0 then out[#out + 1] = c .. "c" end
  return table.concat(out, " ")
end

-- What a page's Trade message says around its list of rows (FAL-620): settings.servicePostTemplate[page], plain text with
-- {list} where the ticked rows go. No template: the page's prefix and {list}. A template with no {list} gets the list
-- at its end, so the rows are never lost.
local TOKEN = "{list}"
local MAX_TEMPLATE = 120 -- bytes: leaves most of a message to the rows
Sv.MAX_TEMPLATE = MAX_TEMPLATE

-- Plain one-line text: no "|" (a chat escape: link, colour, texture), no control or line-break characters, trimmed, at
-- most MAX_TEMPLATE bytes cut on a character boundary.
function Sv.CleanTemplate(text)
  text = tostring(text or ""):gsub("|", ""):gsub("%c+", " ")
  text = text:match("^%s*(.-)%s*$")
  if #text > MAX_TEMPLATE then
    local cut = MAX_TEMPLATE
    while cut > 0 do
      local b = text:byte(cut + 1)
      if b and b >= 0x80 and b < 0xC0 then cut = cut - 1 else break end
    end
    text = text:sub(1, cut):match("^(.-)%s*$")
  end
  return text
end

-- True for a page that posts (not Overview or Disenchanting).
function Sv.CanPost(page) return PREFIX[page] ~= nil end

function Sv.DefaultTemplate(page) return (PREFIX[page] or PREFIX.enchant) .. TOKEN end

-- The template in use for page: the saved one, else the default.
function Sv.Template(page)
  local all = A.DB.Get().settings.servicePostTemplate
  local saved = type(all) == "table" and Sv.CleanTemplate(all[page])
  return saved and saved ~= "" and saved or Sv.DefaultTemplate(page)
end

-- Saves page's template, cleaned; empty, or the default's own text, clears it. Returns the template now in use.
function Sv.SetTemplate(page, text)
  local st = A.DB.Get().settings
  local clean = Sv.CleanTemplate(text)
  if clean == "" or clean == Sv.DefaultTemplate(page) then
    if st.servicePostTemplate then st.servicePostTemplate[page] = nil end
  else
    st.servicePostTemplate = st.servicePostTemplate or {}
    st.servicePostTemplate[page] = clean
  end
  return Sv.Template(page)
end

-- The text before and after the list: a template without {list} puts it at the end; a second {list} is dropped.
local function around(template)
  local s, e = template:find(TOKEN, 1, true)
  if not s then return template .. (template ~= "" and " " or ""), "" end
  return template:sub(1, s - 1), (template:sub(e + 1):gsub("{list}", ""))
end

-- What one row says: "A 1g 20s"; Free: "A free", or "A 12g (mats only)" with mats; Their choice: "A tips welcome", or
-- "A 12g + tips welcome". A portal goes by its place.
local function entryText(r, page)
  local name = page == "portal" and A.Other.PortalPlace(r.name, A.Util.SpellName) or r.name
  if r.mode == "free" then
    return name .. " " .. (r.charge > 0 and (Sv.Money(r.charge) .. " " .. L["(mats only)"]) or L["free"])
  elseif r.mode == "any" then
    return name .. " " .. (r.charge > 0 and (Sv.Money(r.charge) .. " + " .. L["tips welcome"]) or L["tips welcome"])
  end
  return name .. " " .. Sv.Money(r.charge)
end

-- A row that has something to ask: a price above 0, or a Free or Their choice row with a known price (mats may be 0).
local function postable(r)
  return r.charge ~= nil and (r.charge > 0 or r.mode == "free" or r.mode == "any")
end

-- One Trade message of a page's ticked rows that have something to ask (page nil: Enchanting), in list order, inside the
-- page's template ("Enchants: A 1g 20s, B 35s"). Cut at maxLen (default MAX_POST) bytes on a whole entry, the
-- template's own text counted first, so a multibyte name is never split. Returns the text, or nil and why: nothing
-- ticked with a price, or the first ticked entry alone is too long. The third value says what the message holds:
-- { entries = rows to post, shown = rows in the text, cut = rows left out for length, bytes = the text's length }.
function Sv.PostText(rows, ticked, maxLen, page)
  page = page or "enchant"
  maxLen = maxLen or Sv.MAX_POST
  local head, tail = around(Sv.Template(page))
  local body, n, total, over = "", 0, 0, false
  for _, r in ipairs(rows) do
    if ticked[r.key or r.spellID] and postable(r) then
      total = total + 1
      if not over then
        local entry = (n > 0 and ", " or "") .. entryText(r, page)
        if #head + #tail + #body + #entry > maxLen then over = true else body, n = body .. entry, n + 1 end
      end
    end
  end
  local info = { entries = total, shown = n, cut = total - n, bytes = 0 }
  if n > 0 then
    local text = head .. body .. tail
    info.bytes = #text
    return text, nil, info
  end
  if page == "enchant" then
    return nil, total > 0 and L["The first ticked enchant is too long for one message."] or L["Tick an enchant with a price to post."], info
  end
  return nil, total > 0 and L["The first ticked row is too long for one message."] or L["Tick a row with a price to post."], info
end

-- The Trade channel's name in this client's language: the second of the server's channels (General, Trade, ...),
-- "Trade" when the client does not list them.
local function tradeName()
  if type(EnumerateServerChannels) == "function" then
    local ok, _, name = pcall(EnumerateServerChannels)
    if ok and type(name) == "string" and A.Util.Readable(name) and name ~= "" then return name end
  end
  return "Trade"
end

-- The Trade channel's number when you can speak in it (in a city), else nil. GetChannelList gives id, name,
-- disabled for each joined channel; a city's Trade channel is "<Trade> - <city>".
function Sv.TradeChannel()
  if type(GetChannelList) ~= "function" or type(GetChannelName) ~= "function" then return nil end
  local list = { GetChannelList() }
  local trade = tradeName():lower()
  for i = 1, #list, 3 do
    local name = list[i + 1]
    if type(name) == "string" and A.Util.Readable(name) and not list[i + 2] and name:lower():find(trade, 1, true) == 1 then
      local id = GetChannelName(name)
      if type(id) == "number" and id > 0 then return id end
    end
  end
  return nil
end

-- Sends text to Trade: call only from the player's button press, one message per press. Returns true, or false and
-- why (printed): no text (why: PostText's reason) or no Trade channel here.
function Sv.PostToTrade(text, why)
  local id = Sv.TradeChannel()
  if not text then why = why or L["Tick an enchant with a price to post."]
  elseif not id then why = L["No Trade channel here: post from a city."] end
  if why then A.Print(why); return false, why end
  local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
  if not send then return false end
  send(text, "CHANNEL", nil, id)
  return true
end
