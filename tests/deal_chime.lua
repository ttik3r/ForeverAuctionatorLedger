-- Tests for the deal chime (Ledger/Chime.lua, AHL-218): a recording PlaySound stub, the Sniper's open/start/hits
-- events and the picks walk handler. Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local C, SN = A.Chime, A.Sniper
  local played, clock = {}, 5000
  local realPlay, realKit, realTime = PlaySound, SOUNDKIT, GetTime
  local realHits, realCompute, realStamp = SN.Hits, A.SniperPicks.Compute, A.History.Stamp
  PlaySound = function(id, channel) played[#played + 1] = { id, channel } end
  SOUNDKIT = { LOOT_WINDOW_COIN_SOUND = 891 }
  GetTime = function() return clock end

  local hits, rows, stamp = {}, {}, 1
  SN.Hits = function() return hits end
  A.SniperPicks.Compute = function() return rows, {} end
  A.History.Stamp = function() return stamp, true end

  local function hit(id, unit, auction, level)
    return { itemID = id, unitPrice = unit, auctionID = auction, trust = { level = level or "high" } }
  end
  local function open() A.Events.Dispatch("AUCTION_HOUSE_SHOW") end
  local function close() A.Events.Dispatch("AUCTION_HOUSE_CLOSED") end
  local function reset()
    close(); fresh(); C.Reset(); played, hits, rows, stamp = {}, {}, {}, 1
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
  local function walk(list, newStamp) rows = list; stamp = newStamp or stamp; C.OnWalk() end
  reset()
  walk({ pick(1, 100) })
  eq(#played, 0, "chime picks: the first walk after the AH opens is silent")
  clock = clock + 10; walk({ pick(1, 100), pick(2, 80) }, 2)
  eq(#played, 1, "chime picks: a new pick after an Auctionator scan chimes")
  clock = clock + 10; walk({ pick(1, 100), pick(2, 80) }, 3)
  eq(#played, 1, "chime picks: rows seen before stay silent")
  clock = clock + 10; walk({ pick(1, 100), pick(2, 80), pick(3, 70) })
  eq(#played, 1, "chime picks: a walk with no new Auctionator data stays silent")
  clock = clock + 10; walk({ pick(1, 100), pick(2, 80), pick(3, 70), pick(2, 60) }, 4)
  eq(#played, 2, "chime picks: the same item at a new price chimes")
  A.DB.Get().settings.dealChime = false
  clock = clock + 10; walk({ pick(9, 10) }, 5)
  eq(#played, 2, "chime picks: off is silent")
  A.DB.Get().settings.dealChime = nil
  close(); clock = clock + 10; walk({ pick(8, 10) }, 6)
  eq(#played, 2, "chime picks: AH closed is silent")
  -- a hit and a pick of the same item at the same price are different deals; the gap still holds between them
  reset()
  C.OnSniper("start"); pass({}); walk({}); clock = clock + 10
  C.OnSniper("start"); pass({ hit(1, 100, 1) }); walk({ pick(1, 100) }, 2)
  eq(#played, 1, "chime: a hit and a pick together make one chime inside the gap")

  PlaySound, SOUNDKIT, GetTime = realPlay, realKit, realTime
  SN.Hits, A.SniperPicks.Compute, A.History.Stamp = realHits, realCompute, realStamp
  close(); C.Reset()
end
