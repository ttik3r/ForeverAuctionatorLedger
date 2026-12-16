-- Mass buy (FAL-489): buy a quantity of one item within a unit price range ("Linen Cloth x100 between 1s and 1.1s"), the
-- AH panel's Mass buy tab (UI/MassBuyPane.lua). It keeps the order and the count; every purchase step is the Sniper's
-- (Sniper.Buy, then Sniper.Confirm on the next press), with all its guards and its confirmation window. The client
-- wants a hardware event per search and per purchase step, so nothing here runs on a timer or from an event: each
-- Press does one step, the AH answers through events. Session only; nothing is saved.
--
-- API
--   Validate(form)   form { itemID, link, qty, min, max } -> the order, or nil, why. qty 1..MAX_QTY; max copper >= 1; min nil
--                    or 0 (none), else at most max
--   Start(form)      the Start button: a new run of the order, then its first search (one press, one search). ok, why
--   Press()          Buy next (button, key, wheel): one step. Search (no listings, stale or used up), Sniper.Buy of the next
--                    purchase, or Sniper.Confirm of the armed one. ok, why[, info]: why "ask" with info = Sniper.AskInfo
--                    (the panel opens the Sniper's confirmation window; its Buy button is the only press that pays)
--   WheelPress(d)    a wheel tick: up = Press, but a confirm only after Sniper.WHEEL_PAUSE with no tick; down does nothing
--   Next(run)        the purchase the next press starts, { qty, unit, cost[, auctionID, buyout, link, index] } or nil.
--                    Commodity: min(left, units in range) at the average of the cheapest ones; item: the cheapest listing
--                    in range that is not bigger than what is left. Left is the target less what is bought and less the
--                    units of the run's late purchases
--   Pause()          holds the run: Press, the key and the wheel do nothing until Resume (a quote already asked for is left to
--                    the Sniper, which drops it by itself); an unsent purchase is not cancelled. Stop still ends it
--   Resume()         ends the hold and searches again at once (the click is the press the search needs), unless a purchase of
--                    the run is out or a search is already waiting: the listings read before the hold are never bought from.
--                    Nothing is bought: the purchase steps stay one press each
--   Stop()           ends the run (also one that found no more listings); an unsent purchase of it is cancelled
--   Status()         { active, itemID, link, target, bought, spent, min, max, commodity, step ("search" | "buy" |
--                    "confirm" | "waiting" | "sent" | "held" (late purchases cover what is left) | nil), next, quote,
--                    inRange, cheapest, listings, ended ("target" | "none" | "stopped"), paused, note, bad } or { active = false }
--                    next and quote carry `days` when the step's quantity is over about 3 days of the item's sales
--                    (Sniper.BuyWarning): a warning only, the quantity is never changed and nothing is blocked
--   EndText(st)      how the run ended, in words
--   Busy()           a Mass buy search waits for its answer (Sniper.Step and UndercutScan.Press hold theirs)
--   OnUpdate(fn)     fn(kind) on every change; returns the remover
--   Clear()          forget the run
local A = AHLedger
local L = A.L
local AS = A.AHSearch
local MB = {}
A.MassBuy = MB

MB.MAX_QTY = A.Shopping.MAX_QTY -- 9999
MB.MAX_ROWS = 200      -- listings read per search
MB.SEARCH_TIMEOUT = 8  -- seconds before an unanswered search is given up (on the next press)
MB.STALE = 60          -- seconds the listings of a search are used before a press searches again
MB.LATE_KEEP = 120     -- seconds after it was sent that a purchase with no answer still counts when it goes through
MB.ERROR_KEEP = 10     -- seconds a bid the AH answered with an error still counts when its BID_PLACED comes after all

-- run: { itemID, link, target, min, max, bought, spent, commodity, key, listings = { { unit, qty, auctionID, buyout, link } }
--        cheapest first, searchedAt, awaiting (now() of the unanswered search), throttled, inflight, ended, note, bad }
-- inflight: the purchase this run started { run, kind, itemID, auctionID, qty, t, prevSent, prevReject, armedAt, sent,
--           sentAt, unitPrice, totalPrice }
local run
-- late: sent purchases the run stopped waiting on (no answer after Sniper.SENT_TIMEOUT, AH closed, an AH error for a
-- bid), oldest first. Until keepUntil a success still counts, so their units are held back from what is left: a target
-- of 1 never gets a second purchase while the first may still go through. After that they are forgotten.
local late = {}
local lastWheel
local callbacks = {}

local function now() return (GetTime or time)() end
local function fire(kind) for _, f in ipairs(callbacks) do pcall(f, kind) end end
local function isMoney(v) return type(v) == "number" and v >= 1 and v == math.floor(v) and v < 1e12 end

function MB.OnUpdate(fn)
  callbacks[#callbacks + 1] = fn
  return function()
    for i, f in ipairs(callbacks) do if f == fn then table.remove(callbacks, i); return end end
  end
end

function MB.Clear() run, late, lastWheel = nil, {}, nil end

local function goLate(f, keepUntil)
  f.keepUntil = keepUntil
  late[#late + 1] = f
end

local function unlate(f)
  for i, l in ipairs(late) do if l == f then table.remove(late, i); return end end
end

-- Forgets late purchases past their keepUntil.
local function prune()
  local t = now()
  for i = #late, 1, -1 do if t > late[i].keepUntil then table.remove(late, i) end end
end

-- Units of the run's late purchases that may still go through.
local function owed(r)
  prune()
  local q = 0
  for _, f in ipairs(late) do if f.run == r then q = q + (f.qty or 0) end end
  return q
end

-- The oldest late purchase that ok(f) accepts, taken off the list.
local function takeLate(ok)
  prune()
  for i, f in ipairs(late) do if ok(f) then table.remove(late, i); return f end end
end

-- What the run may still start: the target less what is bought and less its late purchases.
local function free(r) return r.target - r.bought - owed(r) end

-- The run's note: what the last press or answer did (bad: it is why nothing happened). Returns ok, text for Press.
local function note(text, bad)
  if run then run.note, run.bad = text, bad or nil end
  fire("note")
  return not bad, text
end

function MB.Validate(form)
  if type(form) ~= "table" or not (type(form.itemID) == "number" and form.itemID > 0) then return nil, L["Pick an item first."] end
  local qty = form.qty
  if not (type(qty) == "number" and qty == math.floor(qty) and qty >= 1 and qty <= MB.MAX_QTY) then
    return nil, L["Quantity must be 1 to %d."]:format(MB.MAX_QTY)
  end
  if not isMoney(form.max) then return nil, L["Set the most you pay for one."] end
  local min = form.min
  if min == nil or min == 0 then min = 0
  elseif not isMoney(min) then return nil, L["Min must be a price, or empty for none."]
  elseif min > form.max then return nil, L["Min is above Max."] end
  return { itemID = form.itemID, link = form.link, target = qty, min = min, max = form.max }
end

function MB.Next(r)
  local left = (r and r.target or 0) - (r and r.bought or 0) - (r and owed(r) or 0)
  if left <= 0 or not r.listings then return nil end
  if r.commodity then
    local qty, cost = 0, 0
    for _, l in ipairs(r.listings) do
      local n = math.min(l.qty, left - qty)
      if n <= 0 then break end
      qty, cost = qty + n, cost + n * l.unit
    end
    if qty == 0 then return nil end
    return { qty = qty, unit = math.ceil(cost / qty), cost = cost }
  end
  for i, l in ipairs(r.listings) do
    if l.qty <= left then
      return { qty = l.qty, unit = l.unit, cost = l.buyout, auctionID = l.auctionID, buyout = l.buyout, link = l.link, index = i }
    end
  end
  return nil
end

function MB.Busy()
  return run ~= nil and run.awaiting ~= nil and now() - run.awaiting < MB.SEARCH_TIMEOUT
end

local function search()
  local r = run
  if (A.Sniper.Busy() or A.UndercutScan.Busy()) then return note(L["waiting for results"], true) end
  if AS.Throttled() or r.throttled then
    r.throttled = true
    return note(L["throttled"], true)
  end
  local kok, key = AS.Call("MakeItemKey", r.itemID)
  if not (kok and key and AS.Call("SendSearchQuery", key, AS.Sorts(), false)) then return note(L["search API unavailable"], true) end
  r.key, r.awaiting, r.listings, r.ended = key, now(), nil, nil
  return note(L["Searching the AH..."])
end

-- Follows the run's purchase through the Sniper: sent (LastSent names it), still pending, refused (cancelled here: a
-- quote over the max is never offered at its new price) or gone unsent (re-check failed, expired, cancelled).
local function sync()
  local r = run
  local f = r and r.inflight
  if not f or f.sent then return end
  local Sn = A.Sniper
  local ls = Sn.LastSent()
  if ls and ls ~= f.prevSent and ls.kind == f.kind and ls.itemID == f.itemID and (f.kind ~= "item" or ls.auctionID == f.auctionID) then
    f.sent, f.sentAt, f.qty, f.unitPrice, f.totalPrice = true, now(), ls.qty, ls.unitPrice, ls.totalPrice
    r.note, r.bad = L["Purchase sent, waiting for the AH..."], nil
    return
  end
  local p = Sn.Pending()
  if p and p.kind == f.kind and p.itemID == f.itemID and (f.kind ~= "item" or p.auctionID == f.auctionID) then
    if p.status == "confirm" then
      f.armedAt = f.armedAt or now()
      r.note, r.bad = L["Price received: press Buy next to buy."], nil
    elseif p.status == "refused" then
      r.inflight = nil -- before the cancel: its "purchase" lands here again
      if p.why == "price" then
        local avg = math.max(p.unitPrice or 0, math.ceil((p.totalPrice or 0) / math.max(1, p.qty or 1)))
        r.listings = nil -- the book moved: the next press searches again
        r.note, r.bad = L["Quote %s each is over your max: not bought."]:format(A.Util.CoinsShort(avg)), true
      else
        r.note, r.bad = L["Not bought: %s"]:format(Sn.ReasonText(p.why)), true
      end
      Sn.CancelPurchase()
    end
    return
  end
  r.inflight = nil
  local rj = Sn.LastReject()
  local why = rj and rj ~= f.prevReject and rj.itemID == f.itemID and rj.reason
  r.note, r.bad = why and L["Not bought: %s"]:format(why) or L["Not bought."], true
end

-- A purchase of the run went through: count it, take its units off the listings, end the run at the target.
local function credit(f)
  local r = run
  if not (r and f.run == r) then return end
  local q = f.qty or 0
  r.bought, r.spent = r.bought + q, r.spent + (f.totalPrice or 0)
  if f.kind == "commodity" and r.listings then -- the server sold the cheapest units
    local left = q
    while left > 0 and r.listings[1] do
      local l = r.listings[1]
      if l.qty <= left then left = left - l.qty; table.remove(r.listings, 1) else l.qty = l.qty - left; left = 0 end
    end
  end
  if r.inflight == f then r.inflight = nil end
  if r.bought >= r.target then r.ended = "target" end
  r.note, r.bad = L["Bought %d for %s."]:format(q, A.Util.CoinsShort(f.totalPrice or 0)), nil
  fire("bought")
end

local function failed(f, why)
  unlate(f)
  if run and run.inflight == f then
    run.inflight, run.listings = nil, nil
    run.note, run.bad = why, true
  end
  fire("failed")
end

-- The run's unsent purchase is cancelled; a sent one is left to finish (its answer still counts).
local function dropInflight()
  local f = run and run.inflight
  if not f then return end
  run.inflight = nil
  if f.sent then goLate(f, f.sentAt + MB.LATE_KEEP); return end
  local p = A.Sniper.Pending()
  if p and p.status ~= "sent" and p.kind == f.kind and p.itemID == f.itemID and (f.kind ~= "item" or p.auctionID == f.auctionID) then
    A.Sniper.CancelPurchase()
  end
end

function MB.Start(form)
  if not A.Modules.On("sniper") then return false, L["Sniper is off"] end
  if not A.Sniper.Ready() then return false, L["AH is closed"] end
  local o, why = MB.Validate(form)
  if not o then return false, why end
  sync()
  if run and run.inflight and run.inflight.sent then return false, L["purchase in progress"] end
  dropInflight()
  o.bought, o.spent = 0, 0
  run, lastWheel = o, nil
  fire("start")
  return search()
end

function MB.Stop()
  -- a run that found no more listings ("none") is still live (a press searches again): Stop ends it for good
  if not run or (run.ended and run.ended ~= "none") then return false end
  sync()
  dropInflight()
  run.ended, run.note, run.bad, run.paused, run.awaiting = "stopped", nil, nil, nil, nil -- a late answer must not end it as "none"
  fire("stopped")
  return true
end

function MB.Pause()
  if not run or run.ended then return false end
  if not run.paused then
    run.paused = true
    fire("paused")
  end
  return true
end

function MB.Resume()
  local r = run
  if not r or r.ended or not r.paused then return false end
  r.paused = nil
  fire("resumed")
  sync()
  if r.inflight or free(r) <= 0 or (r.awaiting and now() - r.awaiting < MB.SEARCH_TIMEOUT) then return true end
  r.listings = nil
  return search()
end

function MB.EndText(st)
  local U = A.Util
  if st.ended == "target" then return L["Done: bought %d for %s"]:format(st.bought, U.CoinsShort(st.spent)) end
  if st.ended == "none" then return L["No more listings in range: bought %d of %d"]:format(st.bought, st.target) end
  if st.ended == "stopped" then return L["Stopped: bought %d of %d"]:format(st.bought, st.target) end
  return nil
end

function MB.Press()
  local r = run
  if not r then return false, L["Fill in the order and press Start."] end
  if r.ended and r.ended ~= "none" then return false, MB.EndText(r) end
  if r.paused then return false, L["Paused: press Resume to go on."] end
  if not A.Modules.On("sniper") then return false, L["Sniper is off"] end
  if not A.Sniper.Ready() then return note(L["AH is closed"], true) end
  sync()
  local f = r.inflight
  if f then
    if f.sent then
      if now() - f.sentAt < A.Sniper.SENT_TIMEOUT then return note(L["purchase in progress"], true) end
      r.inflight = nil
      goLate(f, f.sentAt + MB.LATE_KEEP)
      return note(L["no answer to the purchase yet, it may still go through"], true)
    end
    local p = A.Sniper.Pending()
    if p and p.status == "confirm" then
      local ok, why, info = A.Sniper.Confirm()
      if why == "ask" then return false, "ask", info end
      sync()
      if not ok then return note(L["Not bought: %s"]:format(A.Sniper.ReasonText(why)), true) end
      return note(L["Purchase sent, waiting for the AH..."])
    end
    return note(L["waiting for the price"], true)
  end
  if free(r) <= 0 then return note(L["Waiting for the answer to an earlier purchase."], true) end
  if r.awaiting then
    if now() - r.awaiting < MB.SEARCH_TIMEOUT then return note(L["waiting for results"], true) end
    r.awaiting = nil -- unanswered: this press searches again
  end
  if r.ended == "none" or not r.listings or now() - (r.searchedAt or 0) >= MB.STALE or not MB.Next(r) then return search() end
  if A.Sniper.Pending() then return note(L["Finish or cancel the Sniper's purchase first."], true) end
  local n = MB.Next(r)
  local hit = { itemID = r.itemID, link = n.link or r.link, unitPrice = n.unit, qty = n.qty, threshold = r.max,
    commodity = r.commodity, auctionID = n.auctionID, buyout = n.buyout, untagged = true }
  local prevSent, prevReject = A.Sniper.LastSent(), A.Sniper.LastReject()
  local ok, why = A.Sniper.Buy(hit, n.qty)
  if not ok then return note(L["Not bought: %s"]:format(A.Sniper.ReasonText(why)), true) end
  r.inflight = { run = r, kind = r.commodity and "commodity" or "item", itemID = r.itemID, auctionID = n.auctionID, qty = n.qty,
    t = now(), prevSent = prevSent, prevReject = prevReject }
  if not r.commodity then table.remove(r.listings, n.index) end -- bought or not buyable at this price: never again
  return note(r.commodity and L["Getting the current price for %d units..."]:format(n.qty)
    or L["Checking the listing again before the bid..."])
end

function MB.WheelPress(delta)
  if type(delta) ~= "number" or delta <= 0 then return false, "scroll" end
  local t = now()
  local f = run and run.inflight
  local armed = f and not f.sent and f.armedAt
  local quiet = armed and t - math.max(armed, lastWheel or -math.huge)
  lastWheel = t
  if quiet and quiet < A.Sniper.WHEEL_PAUSE then return false, L["pause on the wheel, then tick again to buy"] end
  return MB.Press()
end

function MB.Status()
  local r = run
  if not r then return { active = false } end
  local n = MB.Next(r)
  local inRange = 0
  for _, l in ipairs(r.listings or {}) do inRange = inRange + l.qty end
  local f, step, quote = r.inflight, nil, nil
  if r.ended and r.ended ~= "none" then step = nil
  elseif f then
    local p = not f.sent and A.Sniper.Pending()
    if f.sent then step = "sent"
    elseif p and p.status == "confirm" then step, quote = "confirm", { qty = p.qty, unitPrice = p.unitPrice, totalPrice = p.totalPrice, days = p.days }
    else step = "waiting" end
  elseif free(r) <= 0 then step = "held"
  elseif r.awaiting and now() - r.awaiting < MB.SEARCH_TIMEOUT then step = "waiting"
  elseif r.ended == "none" or not n or now() - (r.searchedAt or 0) >= MB.STALE then step = "search"
  else
    step = "buy"
    -- a warning for the step about to be bought: read once per quantity in this run
    r.days = r.days or {}
    if r.days[n.qty] == nil then r.days[n.qty] = A.Sniper.BuyWarning(r.itemID, n.qty) or false end
    n.days = r.days[n.qty] or nil
  end
  return { active = not r.ended, itemID = r.itemID, link = r.link, target = r.target, bought = r.bought, spent = r.spent,
    min = r.min, max = r.max, commodity = r.commodity, step = step, next = n, quote = quote, inRange = inRange,
    cheapest = r.listings and r.listings[1] and r.listings[1].unit, listings = r.listings, ended = r.ended,
    paused = r.paused or false, note = r.note, bad = r.bad }
end

-- The awaited search's listings in range from other sellers, cheapest first. An item listing is in range by its exact
-- price (buyout against min and max times its stack), as the Sniper's re-check compares it.
local function read(r, commodity, itemKey)
  local out = {}
  if commodity then
    local ok, n = AS.Call("GetNumCommoditySearchResults", r.itemID)
    for i = 1, math.min(ok and tonumber(n) or 0, MB.MAX_ROWS) do
      local okr, row = AS.Call("GetCommoditySearchResultInfo", r.itemID, i)
      local unit = okr and type(row) == "table" and tonumber(row.unitPrice)
      local qty = unit and (tonumber(row.quantity) or 0) - (tonumber(row.numOwnerItems) or 0)
      if unit and unit >= 1 and unit <= r.max and qty > 0 then -- Min is for single auctions: the server sells cheapest first
        out[#out + 1] = { unit = unit, qty = qty, auctionID = row.auctionID }
      end
    end
  else
    local ok, n = AS.Call("GetNumItemSearchResults", itemKey)
    for i = 1, math.min(ok and tonumber(n) or 0, MB.MAX_ROWS) do
      local okr, row = AS.Call("GetItemSearchResultInfo", itemKey, i)
      if okr and type(row) == "table" then
        local own = row.containsOwnerItem == true or (type(row.owners) == "table" and row.owners[1] == "player")
        local buyout, qty = tonumber(row.buyoutAmount), math.max(1, tonumber(row.quantity) or 1)
        local unit = buyout and math.floor(buyout / qty)
        if not own and row.auctionID and isMoney(buyout) and buyout >= r.min * qty and buyout <= r.max * qty then
          out[#out + 1] = { unit = unit, qty = qty, auctionID = row.auctionID, buyout = buyout, link = row.itemLink }
        end
      end
    end
  end
  table.sort(out, function(a, b)
    if a.unit ~= b.unit then return a.unit < b.unit end
    return (a.auctionID or 0) < (b.auctionID or 0)
  end)
  return out
end

local function answered(itemID, commodity, itemKey)
  local r = run
  if not (r and r.awaiting and r.itemID == itemID) then return end
  r.awaiting, r.commodity, r.searchedAt = nil, commodity, now()
  r.listings = read(r, commodity, type(itemKey) == "table" and itemKey or r.key)
  if free(r) > 0 and not MB.Next(r) then r.ended, r.note, r.bad, r.paused = "none", nil, nil, nil -- no hold on an ended run
  else r.note, r.bad = nil, nil end
  fire("results")
end

A.Events.Register("COMMODITY_SEARCH_RESULTS_UPDATED", function(_, itemID)
  if type(itemID) == "number" then answered(itemID, true) end
end)

A.Events.Register("ITEM_SEARCH_RESULTS_UPDATED", function(_, itemKey)
  local id = type(itemKey) == "table" and itemKey.itemID or itemKey
  if type(id) == "number" then answered(id, false, itemKey) end
end)

A.Events.Register("AUCTION_HOUSE_BROWSE_FAILURE", function()
  if run and run.awaiting then
    run.awaiting = nil
    note(L["The search failed. Press Buy next to try again."], true)
  end
end)

A.Events.Register("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function()
  if run and run.throttled then run.throttled = false; fire("throttle") end
end)

A.Events.Register("AUCTION_HOUSE_CLOSED", function()
  if not run then return end
  sync()
  dropInflight() -- the Sniper's reset has dropped an unsent purchase already
  run.listings, run.awaiting, run.throttled = nil, nil, false
  fire("closed")
end)

-- The purchase answers. A sent commodity purchase is answered in send order: a late one first.
local function isCommodity(f) return f.kind == "commodity" end

A.Events.Register("COMMODITY_PURCHASE_SUCCEEDED", function()
  sync()
  local f = takeLate(isCommodity) or run and run.inflight
  if f and (f.keepUntil or f.sent) and f.kind == "commodity" then credit(f) end
end)

A.Events.Register("COMMODITY_PURCHASE_FAILED", function()
  sync()
  local f = takeLate(isCommodity) or run and run.inflight
  if f and (f.keepUntil or f.sent) and f.kind == "commodity" then failed(f, L["The purchase failed: nothing was bought."]) end
end)

local function itemSent(match)
  sync()
  local f = run and run.inflight
  if f and f.sent and f.kind == "item" and match(f) then return f end
  return takeLate(function(l) return l.kind == "item" and match(l) end)
end

A.Events.Register("BID_PLACED", function(_, auctionID)
  local f = itemSent(function(x) return x.auctionID == auctionID end)
  if f then credit(f) end
end)

A.Events.Register("ITEM_PURCHASED", function(_, itemID)
  local f = itemSent(function(x) return x.itemID == itemID end)
  if f then credit(f) end
end)

-- The server answered a sent bid with an error (not enough money, already sold, ...): the bid is given up, but for
-- ERROR_KEEP it stays late, its units held back, as the error may be about something else and its BID_PLACED may still
-- come. An error long after the bid is not about it.
A.Events.Register("AUCTION_HOUSE_SHOW_ERROR", function()
  local r = run
  local f = r and r.inflight
  if f and f.sent and f.kind == "item" and now() - f.sentAt <= MB.SEARCH_TIMEOUT then
    r.inflight, r.listings = nil, nil
    goLate(f, now() + MB.ERROR_KEEP)
    r.note, r.bad = L["The AH refused the purchase: nothing was bought."], true
    fire("failed")
  end
end)

-- A Sniper purchase changed: the run's own purchase may have been quoted, sent, refused or dropped.
A.Sniper.OnUpdate(function(kind)
  if run and run.inflight then
    sync()
    fire("purchase")
  elseif kind == "closed" and run then fire("purchase") end
end)
