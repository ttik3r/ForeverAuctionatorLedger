-- Tests for the auction house tag (ah = "faction" | "blackwater"). Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local U, Q = A.Util, A.Query
  local saveFaction, saveMap = UnitFactionGroup, C_Map
  local npc, map = "Alliance", 1453
  function UnitFactionGroup(u) if u == "npc" then return npc end return "Alliance" end
  C_Map = { GetBestMapForUnit = function() return map end }
  local function open() A.Events.Dispatch("AUCTION_HOUSE_SHOW") end
  local function close() A.Events.Dispatch("AUCTION_HOUSE_CLOSED") end

  -- ## Detection and latch
  U.ResetAH(); eq(U.AH(), nil, "no AH open, nothing latched")
  npc = "Alliance"; open(); eq(U.AH(), "faction", "faction auctioneer")
  npc = "Neutral"; eq(U.AH(), "faction", "latched until closed")
  close(); eq(U.AH(), nil, "unlatched on close")
  open(); eq(U.AH(), "blackwater", "neutral auctioneer is Blackwater"); close()
  npc, map = nil, 1434; open(); eq(U.AH(), "blackwater", "map fallback Blackwater"); close()
  npc, map = nil, 1453; open(); eq(U.AH(), "faction", "map fallback faction"); close()
  C_Map = nil; npc = nil; open(); eq(U.AH(), nil, "no evidence stays unknown"); close()
  C_Map = { GetBestMapForUnit = function() return map end }
  eq(U.Cut("blackwater"), 0.15, "blackwater cut"); eq(U.Cut("faction"), 0.05, "faction cut"); eq(U.Cut(nil), 0.05, "unknown cut")

  -- ## Cut inference
  eq(U.AHFromCut(1000, 150), "blackwater", "ratio 0.15"); eq(U.AHFromCut(1000, 140), "blackwater", "ratio 0.14")
  eq(U.AHFromCut(1000, 50), "faction", "ratio 0.05"); eq(U.AHFromCut(1000, 60), "faction", "ratio 0.06")
  eq(U.AHFromCut(1000, 100), nil, "ratio between"); eq(U.AHFromCut(19, 3), nil, "gross under 20c"); eq(U.AHFromCut(nil, 3), nil, "no gross")

  -- ## Stamping
  fresh()
  local link = "|cffffffff|Hitem:1::::::::|h[Thing]|h|r"
  npc = "Neutral"; open()
  local p = A.Posting.Add({ itemID = 1, link = link, qty = 2, unit = 100, duration = 2, deposit = 1 })
  eq(p.ah, "blackwater", "posting carries ah"); close()
  p.state = "open"
  local s = A.Match.RecordSale({ itemName = "Thing", qty = 2, gross = 200, cut = 10, t = NOW })
  eq(s.postingId, p.id, "sale matched"); eq(s.ah, "blackwater", "sale inherits posting ah (not its cut)")
  local p2 = A.Posting.Add({ itemID = 1, link = link, qty = 1, unit = 100, duration = 2, deposit = 1 })
  p2.state = "open"
  eq(p2.ah, nil, "no AH open: posting unknown")
  local u1 = A.Match.RecordSale({ itemName = "Unmatched", qty = 1, gross = 1000, cut = 150, t = NOW })
  eq(u1.postingId, nil, "unmatched"); eq(u1.ah, "blackwater", "unmatched sale inferred")
  eq(A.Match.RecordSale({ itemName = "Unmatched", qty = 1, gross = 10, cut = 1, t = NOW }).ah, nil, "small gross skipped")
  local f = A.Match.RecordFailure("expired", { itemName = "Thing", qty = 1, t = NOW })
  eq(f.postingId, p2.id, "failure matched"); eq(f.ah, nil, "failure inherits unknown ah")
  p2.ah = "blackwater"
  p2.state = "open"; p2.remaining = 1
  local f2 = A.Match.RecordFailure("expired", { itemName = "Thing", qty = 1, t = NOW })
  eq(f2.ah, p2.ah, "failure inherits posting ah when matched")

  -- ## Query filter
  local list = { { t = NOW, ah = "blackwater", house = "Normal-Horde" }, { t = NOW, ah = "faction", house = "Normal-Alliance", char = "A-Normal" },
    { t = NOW, ah = "faction", house = "Normal-Horde", char = "H-Normal" }, { t = NOW } }
  eq(#Q.Filter(list, "all", nil, NOW), 4, "all includes unknown")
  eq(#Q.Filter(list, "all", nil, NOW, { ah = "blackwater" }), 1, "blackwater filter")
  eq(#Q.Filter(list, "all", nil, NOW, { ah = "faction" }), 2, "faction filter")
  eq(#Q.Filter(list, "all", nil, NOW, { ah = "faction", faction = "Horde" }), 1, "Horde AH filter")
  local adb = { sales = list, purchases = {}, failures = {}, postings = {} }
  eq(table.concat(Q.AuctionHouses(adb, "Normal"), ","), "Alliance,Horde,blackwater", "every faction AH in reach")
  eq(table.concat(Q.AuctionHouses(adb, "Normal", "A-Normal"), ","), "Alliance,blackwater", "an Alliance character never reaches the Horde AH")
  eq(table.concat(Q.AuctionHouses(adb, "PvP"), ","), "blackwater", "other realm's factions left out")

  -- ## Migration
  fresh()
  local db = A.DB.Get()
  db.postings[1] = { id = 1, state = "sold" }; db.postings[2] = { id = 2, state = "expired" }
  db.postings[3] = { id = 3, state = "sold" }; db.postings[4] = { id = 4, state = "open", ah = "blackwater" }
  db.sales = { { id = 5, gross = 1000, cut = 150, postingId = 1, t = NOW }, { id = 6, gross = 1000, cut = 50, t = NOW },
    { id = 7, gross = 1000, cut = 100, t = NOW }, { id = 8, gross = 10, cut = 1, t = NOW },
    { id = 9, gross = 1000, cut = 50, postingId = 3, ah = "blackwater", t = NOW } }
  db.failures = { { id = 10, postingId = 1, t = NOW }, { id = 11, postingId = 2, t = NOW }, { id = 12, t = NOW } }
  db.archive = { ["2026-01"] = { sales = { { id = 13, gross = 500, cut = 75, postingId = 14 } },
    postings = { [14] = { id = 14 } }, failures = { { id = 15, postingId = 14 } } } }
  A.DB.MigrateAH(db)
  eq(db.sales[1].ah, "blackwater", "sale 15%"); eq(db.sales[2].ah, "faction", "sale 5%")
  eq(db.sales[3].ah, nil, "ambiguous ratio unknown"); eq(db.sales[4].ah, nil, "small gross unknown")
  eq(db.sales[5].ah, "blackwater", "existing ah kept")
  eq(db.postings[1].ah, "blackwater", "posting from its sale"); eq(db.postings[2].ah, nil, "posting with no evidence")
  eq(db.postings[3].ah, "blackwater", "posting from tagged sale")
  eq(db.failures[1].ah, "blackwater", "failure via posting"); eq(db.failures[2].ah, nil, "failure unknown"); eq(db.failures[3].ah, nil, "unlinked failure")
  eq(db.archive["2026-01"].sales[1].ah, "blackwater", "archived sale")
  eq(db.archive["2026-01"].postings[14].ah, "blackwater", "archived posting"); eq(db.archive["2026-01"].failures[1].ah, "blackwater", "archived failure")
  db.sales[3].cut = 150
  A.DB.MigrateAH(db); A.DB.MigrateAH(db)
  eq(db.sales[1].ah, "blackwater", "idempotent"); eq(db.sales[3].ah, "blackwater", "second pass fills new evidence")

  -- ## Sniper cut
  npc = "Neutral"; open(); eq(A.Sniper.Cut(), 0.15, "sniper cut at Blackwater"); close()
  npc = "Alliance"; open(); eq(A.Sniper.Cut(), 0.05, "sniper cut at faction AH"); close()
  eq(A.Sniper.Cut("blackwater"), 0.15, "sniper cut by ah")

  UnitFactionGroup, C_Map = saveFaction, saveMap
  U.ResetAH()
end
