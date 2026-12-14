-- Services (FAL-284): the tips other players gave for a service tied to a trade (an enchant, a portal, a summon,
-- Pick Lock, conjured food or water; Other.NewTradeTracker tags the trade), and an enchant price list the player can
-- post to the Trade channel with one press. Pure except PostToTrade (one chat message, only from a button press).
local A = AHLedger
local L = A.L
local Sv = {}
A.Services = Sv

Sv.MAX_POST = 255 -- the chat line limit

local LABEL = { enchant = L["Enchant"], portal = L["Portal"], summon = L["Summon"], lockpick = L["Pick Lock"],
  conjure = L["Conjured food and water"] }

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
-- r = { { itemID, count } }, kb = { [char] = true } }. Most enchants come from a trainer, and the static data only
-- has those a recipe item teaches.
local function cached(db)
  db = db or (A.DB.ready and A.DB.Get())
  return db and type(db.enchants) == "table" and db.enchants or nil
end

-- Keeps a learned recipe with no product and some materials (an enchant) from the Enchanting window's schematic
-- (the caller checks the window is Enchanting). basicType = Enum.CraftingReagentType.Basic: optional and finishing
-- reagents are left out, as Crafting.FromSchematic does.
function Sv.Remember(db, spellID, schematic, name, char, basicType)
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
  e.r, e.kb = r, type(e.kb) == "table" and e.kb or {}
  if type(char) == "string" then e.kb[char] = true end
  db.enchants[spellID] = e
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

-- The key and label a service record counts under: one per enchant (by spell, else by the slot's text), else the kind.
local function serviceKey(r, db)
  if r.service == "enchant" then
    if type(r.spell) == "number" then return "enchant:" .. r.spell, spellName(r.spell, db) end
    if type(r.enchant) == "string" then return "enchant:" .. r.enchant, r.enchant end
  end
  return r.service, LABEL[r.service] or r.service
end

-- The trade tips in range for char (nil = everyone). range: anything Query.Filter takes (a range key or
-- { start, stop }). A tip is the gold a trade partner gave in a trade tied to a service; trades with your own
-- characters (transfers) never count. Returns { tips, services (trades with a tip), avg (nil without one),
-- best = { name, tips } or nil, noService (gold from trades with no service), byService = { [key] = { label, times,
-- tips } }, feed = { { t, from, ["for"], tip } } newest first }.
function Sv.Summary(db, range, char, now)
  local O, Q = A.Other, A.Query
  local own = O.OwnSet(db)
  local s = { tips = 0, services = 0, noService = 0, byService = {}, feed = {} }
  local byFrom = {}
  for _, r in ipairs(Q.Filter(A.Archive.OtherList(db), range, char, now)) do
    if r.kind == "trade" and (r.amount or 0) > 0 and O.Kind(r, own) == "trade" then
      if r.service then
        local key, label = serviceKey(r, db)
        local b = s.byService[key]
        if not b then b = { label = label, times = 0, tips = 0 }; s.byService[key] = b end
        b.times, b.tips = b.times + 1, b.tips + r.amount
        s.tips, s.services = s.tips + r.amount, s.services + 1
        local from = r.source or L["Unknown"]
        byFrom[from] = (byFrom[from] or 0) + r.amount
        s.feed[#s.feed + 1] = { t = r.t or 0, from = from, ["for"] = label, tip = r.amount }
      else
        s.noService = s.noService + r.amount
      end
    end
  end
  if s.services > 0 then s.avg = math.floor(s.tips / s.services + 0.5) end
  for name, tips in pairs(byFrom) do
    if not s.best or tips > s.best.tips or (tips == s.best.tips and name < s.best.name) then s.best = { name = name, tips = tips } end
  end
  table.sort(s.feed, function(a, b) return a.t > b.t end)
  return s
end

-- The enchants char knows (nil: any of your characters), by name: { spellID, name, mats (what the materials cost
-- now by priceOf, nil when one has no price), tip (settings.serviceTips[spellID], else your average tip for that
-- enchant of all time, else nil), charge (mats + tip, nil without mats) }.
function Sv.PriceList(db, char, priceOf, now)
  local known, rows = {}, {}
  for c, set in pairs(type(db.knownRecipes) == "table" and db.knownRecipes or {}) do
    if (not char or c == char) and type(set) == "table" then
      for id in pairs(set) do if Sv.IsEnchant(id, db) then known[id] = true end end
    end
  end
  for id, e in pairs(cached(db) or {}) do
    for c in pairs(type(e) == "table" and type(e.kb) == "table" and e.kb or {}) do
      if not char or c == char then known[id] = true end
    end
  end
  local saved = db.settings and db.settings.serviceTips or {}
  local by = Sv.Summary(db, "all", nil, now or time()).byService
  for id in pairs(known) do
    local mats = 0
    for _, re in ipairs(reagents(id, db)) do
      local p = priceOf(re[1])
      if not p then mats = nil; break end
      mats = mats + p * re[2]
    end
    local tip = saved[id]
    if tip == nil then local b = by["enchant:" .. id]; tip = b and math.floor(b.tips / b.times + 0.5) end
    rows[#rows + 1] = { spellID = id, name = spellName(id, db), mats = mats, tip = tip,
      charge = mats and (mats + (tip or 0)) or nil }
  end
  table.sort(rows, function(a, b) return a.name < b.name end)
  return rows
end

-- Saves your tip for an enchant; nil or below 0 clears it (back to your average).
function Sv.SetTip(spellID, copper)
  local st = A.DB.Get().settings
  copper = tonumber(copper)
  if copper and copper >= 0 then
    st.serviceTips = st.serviceTips or {}
    st.serviceTips[spellID] = math.floor(copper)
  elseif st.serviceTips then
    st.serviceTips[spellID] = nil
  end
end

-- The enchants ticked for posting (settings.servicePost[spellID] = true).
function Sv.Ticked() return A.DB.Get().settings.servicePost or {} end
function Sv.SetTicked(spellID, on)
  local st = A.DB.Get().settings
  st.servicePost = st.servicePost or {}
  st.servicePost[spellID] = on and true or nil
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

-- One Trade message of the ticked rows that have a charge, in list order: "Enchants: A 1g 20s, B 35s". Cut at
-- maxLen (default MAX_POST) bytes on a whole entry, so a multibyte name is never split. Returns the text, or nil and
-- why: L["Tick an enchant with a price to post."], or, when the first ticked entry alone is too long,
-- L["The first ticked enchant is too long for one message."].
function Sv.PostText(rows, ticked, maxLen)
  maxLen = maxLen or Sv.MAX_POST
  local text, n, any = L["Enchants: "], 0, false
  for _, r in ipairs(rows) do
    if ticked[r.spellID] and r.charge then
      any = true
      local entry = (n > 0 and ", " or "") .. r.name .. " " .. Sv.Money(r.charge)
      if #text + #entry > maxLen then break end
      text, n = text .. entry, n + 1
    end
  end
  if n > 0 then return text end
  return nil, any and L["The first ticked enchant is too long for one message."] or L["Tick an enchant with a price to post."]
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
