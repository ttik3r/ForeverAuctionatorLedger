-- The player's-press rule (AGENTS.md): nothing spends, posts, cancels, mails, trades or opens mail without a press
-- of the player's, and no text runs as code. Guard wraps every such client function and records each call; a call
-- made outside a press (a mouse click, a key, an Enter in the chat) is a finding. A few follow-up calls are part of
-- one press by design and named in CONTINUES: the Gold only sweep takes one mail per step after a single press.
local Guard = { calls = {}, depth = 0 }

-- { table ("_G" for a global), name, made }: `made` ones exist in the Midnight client Forever runs, so preload
-- creates them when the mock lacks them; the others (legacy names) are wrapped only when something defines them,
-- never created, so the add-on keeps the code path it takes in game.
Guard.PROTECTED = {
  { "_G", "TakeInboxMoney", true }, { "_G", "TakeInboxItem", true }, { "_G", "AutoLootMailItem", true },
  { "_G", "DeleteInboxItem", true }, { "_G", "ReturnInboxItem", true }, { "_G", "SendMail", true },
  { "_G", "ClickSendMailItemButton", true }, { "_G", "RepairAllItems", true }, { "_G", "BuyMerchantItem", true },
  { "_G", "InitiateTrade", true }, { "_G", "AcceptTrade", true }, { "_G", "PickupPlayerMoney", true },
  { "_G", "SetTradeMoney", true }, { "_G", "DeleteCursorItem", true },
  { "_G", "UseContainerItem" }, { "_G", "PickupContainerItem" }, { "_G", "PlaceAuctionBid" }, { "_G", "CancelAuction" },
  { "_G", "PostAuction" }, { "_G", "StartAuction" },
  { "C_Mail", "TakeInboxMoney" }, { "C_Mail", "TakeInboxItem" }, { "C_Mail", "AutoLootMailItem" },
  { "C_MerchantFrame", "BuyMerchantItem" },
  { "C_Container", "UseContainerItem", true }, { "C_Container", "PickupContainerItem", true },
  { "C_AuctionHouse", "PlaceBid", true }, { "C_AuctionHouse", "StartCommoditiesPurchase", true },
  { "C_AuctionHouse", "ConfirmCommoditiesPurchase", true }, { "C_AuctionHouse", "PostItem", true },
  { "C_AuctionHouse", "PostCommodity", true }, { "C_AuctionHouse", "CancelAuction", true },
}
-- Functions that run text as code: any call from the add-on's own files is a finding.
Guard.CODE = { "loadstring", "load", "RunScript", "RunMacroText", "dostring" }

-- base name -> fn() true when a call outside a press continues one the player started
Guard.CONTINUES = {
  TakeInboxMoney = function()
    local MH = AHLedger and AHLedger.MailHelper
    return Guard.goldPress and MH and MH.GoldRunning and MH.GoldRunning() or false
  end,
}

local function addonFrame(tb)
  for line in (tb or ""):gmatch("[^\n]+") do
    local f = line:match("(ForeverAuctionatorLedger/[%w_/]+%.lua:%d+)")
    if f then return f end
  end
end

function Guard.record(name, ...)
  local tb = debug.traceback("", 3)
  local where = addonFrame(tb)
  local inPress = Guard.depth > 0
  local cont = not inPress and Guard.CONTINUES[name] and Guard.CONTINUES[name]()
  local c = { name = name, press = inPress, continues = cont and true or false, where = where, args = { ... },
    action = Guard.action }
  Guard.calls[#Guard.calls + 1] = c
  if not inPress and not cont and Guard.onViolation then
    Guard.onViolation(string.format("%s called without a player's press%s", name, where and (" at " .. where) or ""))
  end
  return c
end

local function container(name, make)
  if name == "_G" then return _G end
  local t = rawget(_G, name)
  if type(t) ~= "table" and make then t = {}; rawset(_G, name, t) end
  return type(t) == "table" and t or nil
end

local function wrap(tbl, key, label)
  local orig = rawget(tbl, key)
  if type(orig) == "function" and Guard.wrapped[orig] then return end
  local w = function(...)
    local call = Guard.record(label, ...)
    if (call.press or call.continues) and type(orig) == "function" then return orig(...) end
  end
  Guard.wrapped[w] = true
  rawset(tbl, key, w)
end

Guard.wrapped = {}

-- Before the add-on loads: every protected function exists (as the client has them) and records its calls, so code
-- that keeps a reference at load time is still seen.
function Guard.preload()
  for _, p in ipairs(Guard.PROTECTED) do
    local t = p[3] and container(p[1], true)
    if t and rawget(t, p[2]) == nil then wrap(t, p[2], p[2]) end
  end
end

-- After the boot (the mock replaces C_AuctionHouse and friends while it builds the data): wrap what is there now.
function Guard.install()
  for _, p in ipairs(Guard.PROTECTED) do
    local t = container(p[1])
    if t and (p[3] or type(rawget(t, p[2])) == "function") then wrap(t, p[2], p[2]) end
  end
  for _, name in ipairs(Guard.CODE) do
    local orig = rawget(_G, name)
    if type(orig) == "function" and not Guard.wrapped[orig] then
      local w = function()
        local where = addonFrame(debug.traceback("", 2))
        local msg = name .. " blocked" .. (where and (" at " .. where) or "")
        Guard.onViolation(msg)
        return nil, msg
      end
      Guard.wrapped[w] = true
      rawset(_G, name, w)
    end
  end
end

-- Runs fn as a player's press (input reaches the client during it).
function Guard.press(fn, ...)
  local mh = AHLedger and AHLedger.MailHelper
  if not Guard.goldHook and mh and mh.GoldStart then
    local start = mh.GoldStart
    mh.GoldStart = function(...)
      if not mh.GoldRunning() then Guard.goldPress = Guard.depth > 0 end
      return start(...)
    end
    Guard.goldHook = true
  end
  Guard.depth = Guard.depth + 1
  local r = { pcall(fn, ...) }
  Guard.depth = Guard.depth - 1
  if not r[1] then error(r[2], 0) end
  return unpack(r, 2)
end

-- Calls of `name` since index `from` (default all).
function Guard.count(name, from)
  local n = 0
  for i = from or 1, #Guard.calls do if not name or Guard.calls[i].name == name then n = n + 1 end end
  return n
end

return Guard
