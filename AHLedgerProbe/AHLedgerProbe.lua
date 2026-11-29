-- AHLedgerProbe: one-off probes. Everything goes to AHLEDGER_PROBE.log and chat.
local ADDON = "AHLedgerProbe"
local f = CreateFrame("Frame")

local function db()
  AHLEDGER_PROBE = AHLEDGER_PROBE or {}
  AHLEDGER_PROBE.log = AHLEDGER_PROBE.log or {}
  return AHLEDGER_PROBE
end

-- Make values safe for SavedVariables (no functions/userdata), depth-limited.
local function clean(v, d)
  d = d or 0
  local t = type(v)
  if t == "table" then
    if d > 3 then return "<table>" end
    local o = {}
    for k, x in pairs(v) do o[tostring(k)] = clean(x, d + 1) end
    return o
  elseif t == "function" or t == "userdata" or t == "thread" then
    return "<" .. t .. ">"
  end
  return v
end

local function short(v)
  if type(v) == "table" then
    local p = {}
    for k, x in pairs(v) do
      if type(x) == "table" then
        local q = {}
        for k2, x2 in pairs(x) do q[#q + 1] = tostring(k2) .. ":" .. tostring(x2) end
        table.sort(q)
        x = "{" .. table.concat(q, ",") .. "}"
      end
      p[#p + 1] = tostring(k) .. "=" .. tostring(x)
    end
    table.sort(p)
    return table.concat(p, " ")
  end
  return tostring(v)
end

local function log(kind, data)
  local l = db().log
  l[#l + 1] = { t = time(), kind = kind, data = clean(data) }
  print("|cff66ccffAHLP|r " .. kind .. ": " .. short(data))
end

local function pack(...) return { n = select("#", ...), ... } end
local function money() return GetMoney and GetMoney() or 0 end

-- Money delta tracking: pending entries resolved on next PLAYER_MONEY.
local pending = {}
local function track(what, extra)
  pending[#pending + 1] = { what = what, before = money(), extra = extra }
end

local function onMoney()
  local now = money()
  for _, p in ipairs(pending) do
    log(p.what .. "_money_delta", { before = p.before, after = now, delta = now - p.before, extra = p.extra })
  end
  wipe(pending)
end

-- Post hooks
local function hookPost(name, depositFn)
  if not (C_AuctionHouse and type(C_AuctionHouse[name]) == "function") then return end
  hooksecurefunc(C_AuctionHouse, name, function(...)
    local args = pack(...)
    local d = { args = args, money_before = money() }
    local a1, a2, a3 = ...
    pcall(function()
      -- PostItem(itemLocation, duration, quantity, bid, buyout); PostCommodity(itemLocation, duration, quantity, unitPrice)
      if type(a1) == "table" and C_Item and C_Item.GetItemLink then
        d.link = C_Item.GetItemLink(a1)
        if a1.GetBagAndSlot then d.bag, d.slot = a1:GetBagAndSlot() end
      end
    end)
    pcall(function()
      local fn = C_AuctionHouse[depositFn]
      if fn then
        -- CalculateItemDeposit(itemLocation, ...); CalculateCommodityDeposit(itemID, ...)
        local first = a1
        if depositFn == "CalculateCommodityDeposit" then first = C_Item.GetItemID(a1) end
        d.deposit_calc = pack(fn(first, a2, a3))
      end
    end)
    log(name, d)
    track(name, d.link)
  end)
end

local function hookCancel()
  if not (C_AuctionHouse and type(C_AuctionHouse.CancelAuction) == "function") then return end
  hooksecurefunc(C_AuctionHouse, "CancelAuction", function(...)
    local id = ...
    log("CancelAuction", { args = pack(...), auctionID = id, money_before = money() })
    track("CancelAuction", id)
  end)
end

-- API presence
local function apiProbe()
  local names = { "PostItem", "PostCommodity", "ReplicateItems", "GetNumReplicateItems",
    "CalculateItemDeposit", "CalculateCommodityDeposit", "CancelAuction" }
  local r = {}
  for _, n in ipairs(names) do r["C_AuctionHouse." .. n] = type(C_AuctionHouse and C_AuctionHouse[n]) end
  for _, n in ipairs({ "QueryAuctionItems", "GetAuctionItemInfo", "GetInboxInvoiceInfo" }) do
    r[n] = type(_G[n])
  end
  r.WOW_PROJECT_ID = tostring(WOW_PROJECT_ID)
  pcall(function()
    local v, b, dt, toc = GetBuildInfo()
    r.build = tostring(v) .. " (" .. tostring(b) .. ") " .. tostring(dt)
    r.toc = toc
    r.select4 = select(4, GetBuildInfo())
  end)
  r.Auctionator = type(Auctionator)
  local v1 = Auctionator and Auctionator.API and Auctionator.API.v1
  if type(v1) == "table" then
    for k, x in pairs(v1) do r["Auctionator.API.v1." .. tostring(k)] = type(x) end
  else
    r["Auctionator.API.v1"] = "absent"
  end
  log("api", r)
end

-- Mail probe
local function mailProbe()
  local n = GetInboxNumItems and GetInboxNumItems() or 0
  log("mail_count", { n = n })
  for i = 1, n do
    local h = pack(pcall(GetInboxHeaderInfo, i))
    local inv = pack(pcall(GetInboxInvoiceInfo, i))
    local item
    pcall(function() item = GetInboxItemLink and GetInboxItemLink(i, 1) end)
    log("mail", { index = i, header = h, invoice = inv, item = item })
  end
end

local mailDone = false
local function mailAuto()
  if mailDone then return end
  mailDone = true
  C_Timer.After(1, mailProbe)
end

-- Events
local events = {
  AUCTION_HOUSE_AUCTION_CREATED = true,
  OWNED_AUCTIONS_UPDATED = true,
  AUCTION_CANCELED = true,
  COMMODITY_PURCHASE_SUCCEEDED = true,
  ITEM_PURCHASED = true,
  CHAT_MSG_SYSTEM = true,
  PLAYER_MONEY = true, MAIL_INBOX_UPDATE = true, MAIL_SHOW = true, MAIL_CLOSED = true,
  PLAYER_LOGIN = true,
}
for e in pairs(events) do
  if not pcall(f.RegisterEvent, f, e) then events[e] = nil end
end

f:SetScript("OnEvent", function(_, e, ...)
  if e == "PLAYER_LOGIN" then
    db()
    hookPost("PostItem", "CalculateItemDeposit")
    hookPost("PostCommodity", "CalculateCommodityDeposit")
    hookCancel()
    log("loaded", { events = events })
  elseif e == "PLAYER_MONEY" then
    onMoney()
  elseif e == "MAIL_SHOW" then
    mailDone = false
  elseif e == "MAIL_INBOX_UPDATE" then
    mailAuto()
  elseif e == "MAIL_CLOSED" then
    mailDone = false
  elseif e == "CHAT_MSG_SYSTEM" then
    local msg = ...
    if type(msg) == "string" and (msg:find("[Aa]uction") or msg:find("buyer")) then
      log("system_msg", { msg = msg })
    end
  else
    local d = { args = pack(...) }
    if e == "OWNED_AUCTIONS_UPDATED" then
      pcall(function() d.owned = C_AuctionHouse.GetNumOwnedAuctions() end)
    end
    log(e, d)
    if e == "COMMODITY_PURCHASE_SUCCEEDED" or e == "ITEM_PURCHASED" then
      track("purchase_" .. e)
    end
  end
end)

SLASH_AHLPROBE1 = "/ahlprobe"
SlashCmdList.AHLPROBE = function(msg)
  msg = (msg or ""):lower():match("^%s*(%S*)")
  if msg == "api" then apiProbe()
  elseif msg == "mail" then mailProbe()
  elseif msg == "dump" then
    local l = db().log
    for i = math.max(1, #l - 19), #l do
      print(i, date("%H:%M:%S", l[i].t), l[i].kind, short(l[i].data))
    end
  elseif msg == "clear" then
    db().log = {}
    print("AHLP: log cleared")
  else
    print("/ahlprobe api | mail | dump | clear")
  end
end
