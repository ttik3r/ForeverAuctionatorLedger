-- Undercut scan (AGB-474): live AH searches that tell which of the player's auctions another seller undercut. The AH
-- panel's Undercut tab (UI/AHPanel.lua via PanelHints.Undercuts) shows what it found. The client wants a press per
-- search, so nothing runs on a timer: each Press sends at most one search, results arrive through AH events. Only
-- listings of the same item level and suffix count, never the player's own. Session only; nothing is saved.
--
-- API
--   VariantKey(itemID, ilvl, suffix)  "itemID:ilvl:suffix": auctions of one variant share a search
--   Press(rows)            the Undercut scan button: starts a scan (none running, or the last one done) of the rows'
--                          variants (rows without ilvl, from before the snapshot kept it, are left out), then one
--                          search. ok, why: true, "searching <key>"; false, "closed" | "sniper" (a Sniper search or
--                          purchase check waits for its answer: both read the same AH events by item id) | "waiting" |
--                          "throttled" | "done" | "nothing to scan"
--   Verdict(row)           nil (no scan saw its variant) or { status = "undercut"|"matched"|"lowest", under (row.unit -
--                          the cheapest other seller's unit), ahead (their units cheaper than row.unit), tied (matched:
--                          their units at row.unit, none cheaper), cheapest, t }
--   Status()               { running, index, total, awaiting, throttled, done, failed, t (when the last scan ended) }
--   Busy()                 true while a search of this scan waits for its answer (Sniper.Step holds its searches)
--   CancelTarget(rows)     the undercut row to cancel next: the largest under, seen by a scan within RESULT_MAX_AGE, no
--                          bid, CanCancelAuction true (missing or an error = no), not sent or refused this session, not
--                          left up by the player (Skip), and, with settings.cancelSkipsLeave on, not one whose
--                          row.advice (PanelHints.Advise) says to leave it up
--   CancelNext(rows)       the Cancel undercut button: CancelAuction of CancelTarget, once per press, only when the live
--                          GetOwnedAuctions() still lists it with the snapshot's item, quantity and buyout and no
--                          bidder. ok, row | false, why: "closed" | "none" | "changed" | "gone" | "missing" (a refused
--                          row is skipped from then on)
--   Skip(id, on)           mark an auction left up ("Leave it up", on) or put it back; Cancel undercut passes over it
--                          until the next scan starts. Skipped(id) reads the mark.
--   SkipsLeave()           settings.cancelSkipsLeave (default off): CancelTarget passes over rows the advice says to leave up
--   OnUpdate(fn)           fn(kind): "start", "progress", "throttle", "stopped", "cancel", "skip"; returns the remover
--   Clear()                forget every scan and result
local A = AGB
local AS = A.AHSearch
local US = {}
A.UndercutScan = US

US.SEARCH_TIMEOUT = 8 -- seconds before an unanswered search is given up (checked on the next press)
US.MAX_ROWS = 200     -- listings read per search
US.RESULT_MAX_AGE = 30 * 60 -- seconds a scan result may back a cancel: older ones need a rescan

local scan      -- { queue = { { key, itemID, ilvl, suffix } }, idx, awaiting = { key, itemID, t }, throttled, failed, done }
local results = {} -- [variant key] = { t, listings = { { unit, qty }, ... } cheapest first }
local sent = {}    -- [auctionID] = true: cancels sent this session
local refused = {} -- [auctionID] = why: the live check refused it this session (changed, gone, no live list)
local skipped = {} -- [auctionID] = true: left up by the player until the next scan starts
local lastT
local callbacks = {}

local function now() return (GetTime or time)() end
local function fire(kind) for _, f in ipairs(callbacks) do pcall(f, kind) end end

function US.OnUpdate(fn)
  callbacks[#callbacks + 1] = fn
  return function()
    for i, f in ipairs(callbacks) do if f == fn then table.remove(callbacks, i); return end end
  end
end

function US.VariantKey(itemID, ilvl, suffix) return (itemID or 0) .. ":" .. (ilvl or 0) .. ":" .. (suffix or 0) end
local function keyOf(r) return US.VariantKey(r.itemID, r.ilvl, r.suffix) end

function US.Clear() scan, results, sent, refused, skipped, lastT = nil, {}, {}, {}, {}, nil end

function US.Skip(id, on)
  if not id then return end
  skipped[id] = on and true or nil
  fire("skip")
end
function US.Skipped(id) return skipped[id] == true end

function US.SkipsLeave() return A.DB.ready and A.DB.Get().settings.cancelSkipsLeave == true end

function US.Start(rows)
  local queue, seen = {}, {}
  for _, r in ipairs(rows or {}) do
    if r.itemID and r.ilvl then
      local key = keyOf(r)
      if not seen[key] then
        seen[key] = true
        queue[#queue + 1] = { key = key, itemID = r.itemID, ilvl = r.ilvl, suffix = r.suffix or 0 }
      end
    end
  end
  -- a new scan reads a fresh snapshot: refused and left-up rows get a new look
  scan, refused, skipped = { queue = queue, idx = 1, failed = 0 }, {}, {}
  fire("start")
  return #queue
end

local function finish()
  scan.done, scan.awaiting = true, nil
  lastT = time()
  fire("stopped")
end

local function step()
  local st = scan
  if st.awaiting then
    if now() - st.awaiting.t < US.SEARCH_TIMEOUT then return false, "waiting" end
    st.failed = st.failed + 1 -- unanswered: give the variant up and move on
    st.awaiting = nil
    fire("progress")
  end
  if AS.Throttled() or st.throttled then
    st.throttled = true
    return false, "throttled"
  end
  while st.idx <= #st.queue do
    local e = st.queue[st.idx]
    st.idx = st.idx + 1
    local kok, itemKey = AS.Call("MakeItemKey", e.itemID, e.ilvl, e.suffix)
    if kok and itemKey and AS.Call("SendSearchQuery", itemKey, AS.Sorts(), false) then
      st.awaiting = { key = e.key, itemID = e.itemID, ilvl = e.ilvl, suffix = e.suffix, itemKey = itemKey, t = now() }
      fire("progress")
      return true, "searching " .. e.key
    end
    st.failed = st.failed + 1
  end
  finish()
  return false, "done"
end

function US.Press(rows)
  if not AS.Open() then return false, "closed" end
  if A.Sniper and A.Sniper.Busy and A.Sniper.Busy() then return false, "sniper" end
  if A.MassBuy and A.MassBuy.Busy() then return false, "sniper" end -- a Mass buy search: the same events by item id
  if not scan or scan.done then
    if US.Start(rows) == 0 then return false, "nothing to scan" end
  end
  return step()
end

-- The awaited search's listings from other sellers, of its exact variant: { { unit, qty } } cheapest first.
local function read(aw, commodity, itemKey)
  local out = {}
  if commodity then
    local ok, n = AS.Call("GetNumCommoditySearchResults", aw.itemID)
    for i = 1, math.min(ok and tonumber(n) or 0, US.MAX_ROWS) do
      local okr, r = AS.Call("GetCommoditySearchResultInfo", aw.itemID, i)
      local unit = okr and type(r) == "table" and tonumber(r.unitPrice)
      local qty = unit and (tonumber(r.quantity) or 0) - (tonumber(r.numOwnerItems) or 0)
      if unit and unit > 0 and qty > 0 then out[#out + 1] = { unit = unit, qty = qty } end
    end
  else
    local ok, n = AS.Call("GetNumItemSearchResults", itemKey)
    for i = 1, math.min(ok and tonumber(n) or 0, US.MAX_ROWS) do
      local okr, r = AS.Call("GetItemSearchResultInfo", itemKey, i)
      if okr and type(r) == "table" then
        local k = type(r.itemKey) == "table" and r.itemKey or {}
        local own = r.containsOwnerItem == true or (type(r.owners) == "table" and r.owners[1] == "player")
        local buyout, qty = tonumber(r.buyoutAmount), math.max(1, tonumber(r.quantity) or 1)
        if not own and buyout and buyout > 0 and (k.itemLevel or 0) == aw.ilvl and (k.itemSuffix or 0) == aw.suffix then
          out[#out + 1] = { unit = math.floor(buyout / qty), qty = qty }
        end
      end
    end
  end
  table.sort(out, function(a, b) return a.unit < b.unit end)
  return out
end

local function answered(itemID, commodity, itemKey)
  local st = scan
  local aw = st and st.awaiting
  if not (aw and aw.itemID == itemID) then return end
  if not commodity and type(itemKey) == "table" and ((itemKey.itemLevel or 0) ~= aw.ilvl or (itemKey.itemSuffix or 0) ~= aw.suffix) then
    return -- another variant's search (the Sniper's, by item id)
  end
  results[aw.key] = { t = time(), listings = read(aw, commodity, type(itemKey) == "table" and itemKey or aw.itemKey) }
  st.awaiting = nil
  if st.idx > #st.queue then finish() else fire("progress") end -- the last answer ends the scan: the button says Rescan
end

function US.Verdict(row)
  local res = row and row.unit and row.ilvl and results[keyOf(row)]
  if not res then return nil end
  local ahead = 0
  for _, l in ipairs(res.listings) do
    if l.unit >= row.unit then break end
    ahead = ahead + l.qty
  end
  local cheapest = res.listings[1] and res.listings[1].unit
  if ahead > 0 then return { status = "undercut", under = row.unit - cheapest, ahead = ahead, cheapest = cheapest, t = res.t } end
  local tied = 0 -- nobody cheaper: other sellers' units at the very same price, which buyers may take first
  for _, l in ipairs(res.listings) do
    if l.unit ~= row.unit then break end
    tied = tied + l.qty
  end
  if tied > 0 then return { status = "matched", tied = tied, ahead = 0, cheapest = cheapest, t = res.t } end
  return { status = "lowest", ahead = 0, cheapest = cheapest, t = res.t }
end

function US.Status()
  local st = scan
  return { running = st ~= nil and not st.done, index = st and math.min(st.idx - 1, #st.queue) or 0,
    total = st and #st.queue or 0, awaiting = st ~= nil and st.awaiting ~= nil, throttled = st ~= nil and st.throttled or false,
    done = st ~= nil and st.done or false, failed = st and st.failed or 0, t = lastT }
end

function US.Busy()
  local aw = scan and not scan.done and scan.awaiting
  return aw and now() - aw.t < US.SEARCH_TIMEOUT or false
end

function US.CancelTarget(rows)
  local best
  local t = time()
  local skipLeave = US.SkipsLeave()
  for _, r in ipairs(rows or {}) do
    local v = r.auctionID and not r.bid and not sent[r.auctionID] and not refused[r.auctionID] and not skipped[r.auctionID]
      and not (skipLeave and r.advice and r.advice.action == "leave") and US.Verdict(r)
    if v and v.status == "undercut" and t - v.t <= US.RESULT_MAX_AGE and (not best or v.under > best.under) then
      local ok, can = AS.Call("CanCancelAuction", r.auctionID)
      if ok and can == true then best = { row = r, under = v.under } end
    end
  end
  return best and best.row
end

-- The live check before a cancel: the row's auction as GetOwnedAuctions() lists it now, with the snapshot's item,
-- quantity and buyout and no bidder. nil, "missing" (no live list) | "gone" | "changed" otherwise.
local function live(r)
  local ok, list = AS.Call("GetOwnedAuctions")
  if not (ok and type(list) == "table") then return nil, "missing" end
  for _, info in ipairs(list) do
    if type(info) == "table" and info.auctionID == r.auctionID then
      local k = type(info.itemKey) == "table" and info.itemKey or {}
      local active = info.status == nil or info.status == 0 -- Enum.AuctionStatus.Active; 1 = sold
      if active and k.itemID == r.itemID and (info.quantity or 1) == r.qty and r.buyout ~= nil
        and info.buyoutAmount == r.buyout and info.bidder == nil then
        return info
      end
      return nil, "changed"
    end
  end
  return nil, "gone"
end

function US.CancelNext(rows)
  if not AS.Open() then return false, "closed" end
  local r = US.CancelTarget(rows)
  if not r then return false, "none" end
  local info, why = live(r)
  if not info then
    refused[r.auctionID] = why
    fire("cancel") -- the button moves on to the next undercut, or turns off
    return false, why
  end
  if not AS.Call("CancelAuction", r.auctionID) then return false, "missing" end
  sent[r.auctionID] = true
  fire("cancel")
  return true, r
end

A.Events.Register("ITEM_SEARCH_RESULTS_UPDATED", function(_, itemKey)
  local id = type(itemKey) == "table" and itemKey.itemID or itemKey
  if type(id) == "number" then answered(id, false, itemKey) end
end)

A.Events.Register("COMMODITY_SEARCH_RESULTS_UPDATED", function(_, itemID)
  if type(itemID) == "number" then answered(itemID, true) end
end)

A.Events.Register("AUCTION_HOUSE_BROWSE_FAILURE", function()
  local st = scan
  if st and st.awaiting then
    st.awaiting = nil
    st.failed = st.failed + 1
    if st.idx > #st.queue then finish() else fire("progress") end -- a failed last search ends the scan too
  end
end)

A.Events.Register("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function()
  if scan and scan.throttled then scan.throttled = false; fire("throttle") end
end)

A.Events.Register("AUCTION_HOUSE_CLOSED", function()
  if scan and not scan.done then scan = nil; fire("stopped") end
end)
