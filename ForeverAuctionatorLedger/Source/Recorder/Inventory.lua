-- Holdings snapshots of the current character: bags (BAG_UPDATE_DELAYED), bank (only while the
-- bank window is open), mail (only while the mailbox is open). Counts by itemID, the units of gear with a version
-- of its own by version key (random-suffix gear), and the bag and bank units bound to the character or account (FAL-551:
-- valued at the vendor price), go to AHLEDGER_DB.inv. The same inbox walk adds up the gold waiting
-- in the mail (the money of every header, COD ignored) into inv[char].mailGold[day] (FAL-435); every MAIL_INBOX_UPDATE
-- reads it again, so gold taken from the mail leaves it as it joins the cash, and values the holdings again soon after. The value of the items after the AH cut
-- (Market.HeldValue: the 14-day median less the cut, as Stats > Capital) goes to AHLEDGER_DB.worth once per
-- WORTH_EVERY seconds. Container API names on Forever are unverified: every call is guarded.
local A = AHLedger
local R = {}
A.InventoryRecorder = R

R.DEBOUNCE = 1.0      -- seconds to wait after the last bag event
R.WORTH_EVERY = 600   -- seconds between value computations
R.state = { bankOpen = false, mailOpen = false, lastWorthT = 0, timer = false, mailWorth = false }

-- Overridable in tests: after(sec, fn).
function R.after(sec, fn)
  if C_Timer and C_Timer.After then C_Timer.After(sec, fn) else fn() end
end

-- Bag ids: backpack + equipped bags + the reagent bag when the client has one.
function R.BagIDs()
  local ids = {}
  local last = NUM_BAG_SLOTS or 4
  for b = 0, last do ids[#ids + 1] = b end
  local reagent = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag
  if reagent and reagent > last then ids[#ids + 1] = reagent end
  return ids
end

-- Bank ids: the main bank container and the purchased bank bags (not the Warband bank).
function R.BankIDs()
  local ids = {}
  local main = (Enum and Enum.BagIndex and Enum.BagIndex.Bank) or -1
  ids[1] = main
  local first = (Enum and Enum.BagIndex and Enum.BagIndex.BankBag_1) or ((NUM_BAG_SLOTS or 4) + 1)
  for i = 0, (NUM_BANKBAGSLOTS or 7) - 1 do ids[#ids + 1] = first + i end
  return ids
end

-- Units of one slot's item by its version (History.VersionKey of the link): versions[itemID][versionKey] += n.
local function addVersion(versions, id, link, n)
  local H = A.History
  local vk = type(link) == "string" and H and H.VersionKey and H.VersionKey(link)
  if not vk then return end
  local v = versions[id] or {}
  versions[id] = v
  v[vk] = (v[vk] or 0) + n
end

-- Whether a bag slot's item is bound to the character or account: the slot info's isBound, else for gear (weapon or
-- armor class, the items that bind on equip) the tooltip's Soulbound or account-bound line, as Sell action reads it.
local function slotBound(it, bag, slot)
  if it.isBound == true then return true end
  local T, SA, SM = C_TooltipInfo, A.SellAdvisor, A.StatsMore
  if not (T and T.GetBagItem and SA and SA.TooltipFlags and SM and SM.ClassOf) then return false end
  local class = SM.ClassOf(it.itemID)
  if class ~= 2 and class ~= 4 then return false end
  local ok, data = pcall(T.GetBagItem, bag, slot)
  return ok and SA.TooltipFlags(data).bound == true
end

-- Sum item counts over containers. numSlots(bag) -> n; info(bag, slot) -> { itemID, stackCount, hyperlink, isBound } |
-- nil. Returns counts { [itemID] = n }, versions { [itemID] = { [versionKey] = n } } (the free units of gear with a
-- version of its own) and bound { [itemID] = n } (the units bound to the character or account).
function R.Count(bagIDs, numSlots, info)
  local counts, versions, bound = {}, {}, {}
  for _, bag in ipairs(bagIDs) do
    local okN, n = pcall(numSlots, bag)
    if okN and type(n) == "number" then
      for slot = 1, n do
        local ok, it = pcall(info, bag, slot)
        if ok and type(it) == "table" and type(it.itemID) == "number" then
          local m = it.stackCount or 1
          counts[it.itemID] = (counts[it.itemID] or 0) + m
          if slotBound(it, bag, slot) then
            bound[it.itemID] = (bound[it.itemID] or 0) + m
          else
            addVersion(versions, it.itemID, it.hyperlink, m)
          end
        end
      end
    end
  end
  return counts, versions, bound
end

-- Free slots of the general bags (bag family 0); profession bags only hold their own goods. numFree(bag) ->
-- free, family. Returns nil when no bag answered.
function R.FreeSlots(bagIDs, numFree)
  local free
  for _, bag in ipairs(bagIDs) do
    local ok, n, family = pcall(numFree, bag)
    if ok and type(n) == "number" and (family == nil or family == 0) then free = (free or 0) + n end
  end
  return free
end

local function containerApi()
  local C = C_Container
  if not (C and C.GetContainerNumSlots and C.GetContainerItemInfo) then return nil end
  return C.GetContainerNumSlots, C.GetContainerItemInfo, C.GetContainerNumFreeSlots
end

-- Mail attachments of the open inbox: { [itemID] = count }, and versions as R.Count; third, the gold waiting in the
-- inbox in copper (nil when the headers do not read: a closed mailbox, secret values).
function R.CountMail()
  local counts, versions = {}, {}
  if not GetInboxNumItems then return counts, versions end
  local okN, n = pcall(GetInboxNumItems)
  if not okN or type(n) ~= "number" then return counts, versions end
  local per = ATTACHMENTS_MAX_RECEIVE or 16
  local money = GetInboxHeaderInfo and 0 or nil
  for i = 1, n do
    if money then
      local ok, _, _, _, _, m = pcall(GetInboxHeaderInfo, i)
      if ok and type(m) == "number" and A.Util.Readable(m) then money = money + math.max(0, m) else money = nil end
    end
    for j = 1, per do
      local id, qty, link
      if GetInboxItem then
        local ok, _, itemID, _, count = pcall(GetInboxItem, i, j)
        if ok then id, qty = itemID, count end
      end
      if GetInboxItemLink then
        local ok, l = pcall(GetInboxItemLink, i, j)
        if ok and type(l) == "string" then
          link = l
          if not id then id = A.Util.ItemIDFromLink(l) end
        end
      end
      if type(id) == "number" then
        qty = tonumber(qty) or 1
        counts[id] = (counts[id] or 0) + qty
        addVersion(versions, id, link, qty)
      end
    end
  end
  return counts, versions, money
end

-- Value of the current character's holdings into db.worth, at most every WORTH_EVERY seconds. The parts keep the
-- count of items without a price (`unpriced`), left out of the value.
function R.Worth(force)
  local now = time()
  if not force and now - R.state.lastWorthT < R.WORTH_EVERY then return end
  R.state.lastWorthT = now
  local db, char = A.DB.Get(), A.Util.Char()
  local value, unpriced, parts = A.Inventory.Value(db, char, function(key) return A.Market.HeldValue(tostring(key), now, db) end, now)
  parts.unpriced = unpriced
  A.Inventory.RecordWorth(db, char, value, now, parts)
end

function R.ScanBags()
  if not A.DB.ready then return end
  local numSlots, info, numFree = containerApi()
  if not numSlots then return end
  local db, char, now, bags = A.DB.Get(), A.Util.Char(), time(), R.BagIDs()
  local counts, versions, bound = R.Count(bags, numSlots, info)
  A.Inventory.Set(db, char, "bags", counts, now, versions, bound)
  if numFree then A.Inventory.SetFree(db, char, R.FreeSlots(bags, numFree), now) end
  if R.state.bankOpen then R.ScanBank() end
  R.Worth()
end

function R.ScanBank()
  if not (A.DB.ready and R.state.bankOpen) then return end
  local numSlots, info = containerApi()
  if not numSlots then return end
  local counts, versions, bound = R.Count(R.BankIDs(), numSlots, info)
  A.Inventory.Set(A.DB.Get(), A.Util.Char(), "bank", counts, time(), versions, bound)
end

-- opening: the first scan after MAIL_SHOW, when an empty inbox may only be one not loaded yet; the gold keeps its last
-- reading then (MAIL_INBOX_UPDATE confirms an empty inbox).
function R.ScanMail(opening)
  if not (A.DB.ready and R.state.mailOpen) then return end
  local counts, versions, money = R.CountMail()
  local db, char, now = A.DB.Get(), A.Util.Char(), time()
  A.Inventory.Set(db, char, "mail", counts, now, versions)
  if money and not (opening and money == 0 and next(counts) == nil) and A.Inventory.SetMailGold(db, char, money, now) then
    A.Data.OtherChanged() -- the Net worth panel and the title bar tooltip read it
  end
  -- A sale matched at the mailbox moves from the items to the mail gold: value the holdings again shortly (a burst
  -- of updates, one pass), not at the next worth tick.
  if not R.state.mailWorth then
    R.state.mailWorth = true
    R.after(R.DEBOUNCE, function() R.state.mailWorth = false; R.Worth(true) end)
  end
end

-- Bag events come in bursts: scan once after they stop.
function R.OnBagUpdate()
  if R.state.timer then return end
  R.state.timer = true
  R.after(R.DEBOUNCE, function()
    R.state.timer = false
    R.ScanBags()
  end)
end

function R.BankOpened() R.state.bankOpen = true; R.after(0.3, R.ScanBank) end
function R.BankClosed() R.ScanBank(); R.state.bankOpen = false end
function R.MailOpened() R.state.mailOpen = true; R.ScanMail(true) end
function R.MailClosed() R.state.mailOpen = false end

-- Newer clients report windows through the interaction manager (Enum.PlayerInteractionType).
local function interaction(open)
  return function(_, kind)
    local T = Enum and Enum.PlayerInteractionType
    if not (T and kind) then return end
    if kind == T.Banker then if open then R.BankOpened() else R.BankClosed() end
    elseif kind == T.MailInfo then if open then R.MailOpened() else R.MailClosed() end end
  end
end

A.Events.Register("BAG_UPDATE_DELAYED", R.OnBagUpdate)
A.Events.Register("BANKFRAME_OPENED", R.BankOpened)
A.Events.Register("BANKFRAME_CLOSED", R.BankClosed)
A.Events.Register("MAIL_SHOW", R.MailOpened)
A.Events.Register("MAIL_CLOSED", R.MailClosed)
A.Events.Register("MAIL_INBOX_UPDATE", function() R.ScanMail() end)
A.Events.Register("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", interaction(true))
A.Events.Register("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", interaction(false))
A.Events.Register("PLAYER_LOGIN", function() R.after(3, R.ScanBags) end)
A.Events.Register("PLAYER_LOGOUT", function() R.Worth(true) end)
A.OnReady(function() R.after(3, R.ScanBags) end)
