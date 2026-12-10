-- Tests for the deal chime (Ledger/Chime.lua, AHL-218): a recording PlaySound stub, the Sniper's open/start/hits
-- events and the picks walk handler. Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local C, SN = A.Chime, A.Sniper
  local played, clock = {}, 5000
  local realPlay, realKit, realTime = PlaySound, SOUNDKIT, GetTime
  local realHits, realCompute, realTimer = SN.Hits, A.SniperPicks.Compute, C_Timer
  PlaySound = function(id, channel) played[#played + 1] = { id, channel } end
  SOUNDKIT = { LOOT_WINDOW_COIN_SOUND = 891 }
  GetTime = function() return clock end

  local timers = {}
  C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
  local function runTimers() local t = timers; timers = {}; for _, fn in ipairs(t) do fn() end end
  local hits, rows = {}, {}
  SN.Hits = function() return hits end
  A.SniperPicks.Compute = function() return rows, {} end

  local function hit(id, unit, auction, level)
    return { itemID = id, unitPrice = unit, auctionID = auction, trust = { level = level or "high" } }
  end
  local function open() A.Events.Dispatch("AUCTION_HOUSE_SHOW") end
  local function close() A.Events.Dispatch("AUCTION_HOUSE_CLOSED") end
  local function reset()
    close(); fresh(); C.Reset(); played, hits, rows, timers = {}, {}, {}, {}
    clock = clock + 1000
    open()
  end
  local function pass(list) hits = list; C.OnSniper("hits") end

  -- ## Live hits
  reset()
  eq(C.Enabled(A.DB.Get().settings), true, "chime: on in a fresh save")
  C.OnSniper("start"); pass({ hit(1, 100, 11) })
  eq(#played, 0, "chime: the first scan after the AH opens only fills the set")
  C.OnSniper("start"); pass({ hit(1, 100, 11) })
  eq(#played, 0, "chime: the same listing never chimes")
  clock = clock + 10; C.OnSniper("start"); pass({ hit(1, 100, 11), hit(2, 50, 12) })
  eq(#played, 1, "chime: a new listing chimes once")
  eq(played[1] and played[1][1], 891, "chime: the coin sound"); eq(played[1] and played[1][2], "Master", "chime: on the Master channel")
  clock = clock + 10; C.OnSniper("start"); pass({ hit(1, 100, 11), hit(2, 50, 12) })
  eq(#played, 1, "chime: the second listing is seen now")
  clock = clock + 10; C.OnSniper("start"); pass({ hit(1, 100, 11), hit(2, 50, 12), hit(2, 40, 13) })
  eq(#played, 2, "chime: the same item at a new price chimes again")
  clock = clock + 10; C.OnSniper("start"); pass({ hit(1, 100, 11), hit(2, 50, 12), hit(2, 40, 13), hit(2, 40, 14) })
  eq(#played, 3, "chime: another auction at the same price chimes")

  -- one chime per scan, even as more new hits arrive
  reset()
  C.OnSniper("start"); pass({}); clock = clock + 10
  C.OnSniper("start"); pass({ hit(1, 100, 1) }); pass({ hit(1, 100, 1), hit(2, 100, 2) }); pass({ hit(1, 100, 1), hit(2, 100, 2), hit(3, 100, 3) })
  eq(#played, 1, "chime: at most one per scan")

  -- the real events do the work: AH open starts a new silent first pass
  reset()
  C.OnSniper("start"); pass({ hit(1, 100, 1) })
  close(); open(); clock = clock + 10
  C.OnSniper("start"); pass({ hit(1, 100, 1), hit(2, 100, 2) })
  eq(#played, 0, "chime: the first scan after a re-open is silent too")
  clock = clock + 10; C.OnSniper("start"); pass({ hit(1, 100, 1), hit(2, 100, 2), hit(3, 100, 3) })
  eq(#played, 1, "chime: and the next one chimes")

  -- setting off: silent, and what it saw stays seen
  reset()
  C.OnSniper("start"); pass({})
  A.DB.Get().settings.dealChime = false
  clock = clock + 10; C.OnSniper("start"); pass({ hit(1, 100, 1) })
  eq(#played, 0, "chime: off is silent")
  A.DB.Get().settings.dealChime = nil
  clock = clock + 10; C.OnSniper("start"); pass({ hit(1, 100, 1) })
  eq(#played, 0, "chime: on again does not chime for what it saw while off")

  -- risky hits stay out unless Show risky is on
  reset()
  C.OnSniper("start"); pass({})
  clock = clock + 10; C.OnSniper("start"); pass({ hit(1, 100, 1, "low") })
  eq(#played, 0, "chime: a low-trust hit is silent")
  A.DB.Get().settings.sniperShowRisky = true
  clock = clock + 10; C.OnSniper("start"); pass({ hit(1, 100, 1, "low") })
  eq(#played, 1, "chime: with Show risky on, a low-trust hit chimes")

  -- hits under the minimum deal profit (the whole listing) stay silent, as the buy list hides them
  reset()
  A.DB.Get().settings.dealMinProfit = 1000
  C.OnSniper("start"); pass({})
  local small, big = hit(1, 100, 1), hit(2, 100, 2)
  small.estProfit, big.estProfit = 999, 1000
  clock = clock + 10; C.OnSniper("start"); pass({ small })
  eq(#played, 0, "chime: a listing 1c under the min deal profit is silent")
  clock = clock + 10; C.OnSniper("start"); pass({ small, big })
  eq(#played, 1, "chime: a listing at the min deal profit chimes")
  A.DB.Get().settings.dealMinProfit = nil

  -- An ignored hit is silent even if it reached the scan's results.
  reset()
  C.OnSniper("start"); pass({})
  local db = A.DB.Get()
  A.IgnoredItems.Set(db, 1, true, NOW)
  clock = clock + 10; C.OnSniper("start"); pass({ hit(1, 100, 1) })
  eq(#played, 0, "chime: an ignored hit is silent")
  A.IgnoredItems.Set(db, 1, false)
  pass({ hit(1, 100, 1) })
  eq(#played, 1, "chime: after unignoring, the same hit is audible")
  runTimers()

  -- AH closed: silent
  reset()
  C.OnSniper("start"); pass({})
  close(); clock = clock + 10
  C.OnSniper("start"); pass({ hit(1, 100, 1) })
  eq(#played, 0, "chime: AH closed is silent")

  -- the Sniper module off: silent
  reset()
  C.OnSniper("start"); pass({})
  A.Modules.Set("sniper", false); clock = clock + 10
  C.OnSniper("start"); pass({ hit(1, 100, 1) })
  eq(#played, 0, "chime: Sniper off is silent")
  A.Modules.Set("sniper", true)

  -- rate limit: a few seconds between chimes
  reset()
  C.OnSniper("start"); pass({}); clock = clock + 10
  C.OnSniper("start"); pass({ hit(1, 100, 1) })
  eq(#played, 1, "chime: first chime")
  clock = clock + C.GAP - 1; C.OnSniper("start"); pass({ hit(1, 100, 1), hit(2, 100, 2) })
  eq(#played, 1, "chime: a second inside the gap is held back")
  clock = clock + 2; C.OnSniper("start"); pass({ hit(1, 100, 1), hit(2, 100, 2), hit(3, 100, 3) })
  eq(#played, 2, "chime: after the gap the next new hit chimes")

  -- PlaySound errors never escape; a SOUNDKIT without the name uses the number
  reset()
  C.OnSniper("start"); pass({}); clock = clock + 10
  PlaySound = function() error("no sound") end
  C.OnSniper("start"); pass({ hit(1, 100, 1) })
  eq(#played, 0, "chime: a failing PlaySound is swallowed")
  PlaySound = function(id, channel) played[#played + 1] = { id, channel } end
  SOUNDKIT = {}; clock = clock + 10
  C.OnSniper("start"); pass({ hit(1, 100, 1), hit(2, 100, 2) })
  eq(played[1] and played[1][1], 891, "chime: no SOUNDKIT name falls back to the number")
  SOUNDKIT = { LOOT_WINDOW_COIN_SOUND = 891 }

  -- ## Picks after a walk
  local function pick(id, cur) return { itemID = id, current = cur } end
  local function walk(list, scanned) rows = list; if scanned then C.OnScanComplete() end; C.OnWalk() end
  reset()
  walk({ pick(1, 100) })
  eq(#played, 0, "chime picks: a walk that is the first pass is silent")
  clock = clock + 10; walk({ pick(1, 100), pick(2, 80) }, true)
  eq(#played, 1, "chime picks: a new pick after an Auctionator scan chimes")
  clock = clock + 10; walk({ pick(1, 100), pick(2, 80) }, true)
  eq(#played, 1, "chime picks: rows seen before stay silent")
  clock = clock + 10; walk({ pick(1, 100), pick(2, 80), pick(3, 70) })
  eq(#played, 1, "chime picks: a walk with no scan before it (a single search, a setting) stays silent")
  clock = clock + 10; walk({ pick(1, 100), pick(2, 80), pick(3, 70), pick(2, 60) }, true)
  eq(#played, 2, "chime picks: the same item at a new price chimes")
  clock = clock + 10; walk({ pick(1, 100), pick(2, 80), pick(3, 70), pick(2, 60), pick(4, 50) })
  eq(#played, 2, "chime picks: the scan flag is cleared by the walk: the next walk is silent")
  A.DB.Get().settings.dealChime = false
  clock = clock + 10; walk({ pick(9, 10) }, true)
  eq(#played, 2, "chime picks: off is silent")
  A.DB.Get().settings.dealChime = nil
  close(); clock = clock + 10; walk({ pick(8, 10) }, true)
  eq(#played, 2, "chime picks: AH closed is silent")

  -- the common case: open the AH, one Auctionator scan, one walk with a new pick -> one chime
  reset()
  rows = { pick(1, 100) }
  runTimers() -- the AH-open timer seeds the picks as they stand
  eq(#played, 0, "chime picks: seeding at open is silent")
  clock = clock + 10; walk({ pick(1, 100), pick(2, 80) }, true)
  eq(#played, 1, "chime picks: open, scan, walk with a new pick: one chime")
  -- the scan's two timers ask for a walk; they never chime themselves
  runTimers()
  eq(#played, 1, "chime picks: the asks after a scan play nothing")
  -- Compute still pending at open: the walk that finishes seeds
  reset()
  A.SniperPicks.Compute = function() return {}, { pending = true } end
  runTimers()
  A.SniperPicks.Compute = function() return rows, {} end
  walk({ pick(1, 100) }, true)
  eq(#played, 0, "chime picks: a walk that was the pending first one seeds silently")
  -- the AH closed before the timer ran: nothing seeds
  reset(); rows = { pick(1, 100) }; close(); runTimers(); open()
  clock = clock + 10; walk({ pick(1, 100), pick(2, 80) }, true)
  eq(#played, 0, "chime picks: the first walk after a re-open is silent")
  -- a hit and a pick of the same item at the same price are different deals; the gap still holds between them
  reset()
  C.OnSniper("start"); pass({}); walk({}); clock = clock + 10
  C.OnSniper("start"); pass({ hit(1, 100, 1) }); walk({ pick(1, 100) }, true)
  eq(#played, 1, "chime: a hit and a pick together make one chime inside the gap")

  PlaySound, SOUNDKIT, GetTime = realPlay, realKit, realTime
  SN.Hits, A.SniperPicks.Compute, C_Timer = realHits, realCompute, realTimer
  close(); C.Reset()
end
