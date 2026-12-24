-- Sell speed reads each full scan's listings (AGB-73). Another addon's full (replicate) scan fills the client's
-- replicate list and fires REPLICATE_ITEM_LIST_UPDATE; the Ledger reads that list (it never asks for a scan itself)
-- and keeps, per tracked item, the units, the lowest unit buyout, the listing count and the units by time-left band.
-- An hour later the next full scan shows what went: units whose band could have run out in that hour are left out
-- of the sales, listings that still had hours left count.

-- One listing of the stubbed replicate list: { itemID, units, unit buyout, time-left band (0 short .. 3 very long) }.
local list = {}
local saved

local function stub()
  local AH = C_AuctionHouse
  saved = { AH.GetNumReplicateItems, AH.GetReplicateItemInfo, AH.GetReplicateItemTimeLeft, AH.ReplicateItems, n = 0 }
  AH.GetNumReplicateItems = function() return #list end
  AH.GetReplicateItemInfo = function(i)
    local r = list[i + 1]
    if not r then return nil end
    return "Item", 0, r[2], 1, true, 1, "", 0, 0, r[3] * r[2], 0, false, nil, "Seller", "Seller", 0, r[1], true
  end
  AH.GetReplicateItemTimeLeft = function(i) return list[i + 1] and list[i + 1][4] end
  AH.ReplicateItems = function() saved.n = saved.n + 1 end
end

local function unstub()
  local AH = C_AuctionHouse
  AH.GetNumReplicateItems, AH.GetReplicateItemInfo, AH.GetReplicateItemTimeLeft, AH.ReplicateItems =
    saved[1], saved[2], saved[3], saved[4]
end

local function bands(e)
  return table.concat({ e[6] or "-", e[7] or "-", e[8] or "-", e[9] or "-" }, ",")
end

return {
  name = "agb-73-scan-tap",
  title = "Another addon runs two full scans an hour apart: the sell speed keeps each item's listings by time left "
    .. "and leaves out the listings that may have expired",
  covers = { "agb-73-scan-tap" },
  features = { "Selling" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local SD = A.ScanDiff
    local db = P.db()

    P.step("open the Auction House")
    P.ah(true)
    local house = SD.House()
    -- two items the sell speed tracks that the player neither bought nor cancelled lately (those units are no sale)
    local own, picked = SD.OwnUnits(db, time() - SD.MAX_GAP), {}
    for id in pairs(SD.Tracked(db, time())) do
      if not own[id] then picked[#picked + 1] = id end
    end
    table.sort(picked)
    local EXPIRING, SELLING = picked[1], picked[2]
    if not P.expect(EXPIRING and SELLING, "the playground tracks two items with none of the player's own buys") then return end
    P.game("the items have no scans yet", function()
      db.scanDiff = db.scanDiff or {}
      db.scanDiff[house] = db.scanDiff[house] or {}
      db.scanDiff[house][EXPIRING], db.scanDiff[house][SELLING] = nil, nil
    end)

    P.step("another addon's full scan: four short-band units and six with days left, and two lots of five")
    P.game("the client's replicate list fills", function()
      stub()
      list = {
        { EXPIRING, 4, 100, 0 }, { EXPIRING, 6, 120, 3 },
        { SELLING, 5, 200, 3 }, { SELLING, 5, 210, 3 },
      }
    end)
    P.event("REPLICATE_ITEM_LIST_UPDATE")
    local ring = db.scanDiff[house][EXPIRING]
    local e = ring and ring[1]
    if P.expect(e, "the full scan is stored for the item", ring) then
      P.eq(e[2], 10, "units over both listings")
      P.eq(e[3], 100, "the lowest unit buyout")
      P.eq(e[5], 2, "the listing count")
      P.eq(bands(e), "4,0,0,6", "units by time left: four short, six very long")
    end

    P.step("an hour later the next full scan: the short-band units and one lot of five are gone")
    P.wait(3600)
    P.game("the client's replicate list fills again", function()
      list = { { EXPIRING, 6, 120, 3 }, { SELLING, 5, 210, 3 } }
    end)
    P.event("REPLICATE_ITEM_LIST_UPDATE")
    local r1, r2 = db.scanDiff[house][EXPIRING], db.scanDiff[house][SELLING]
    if P.expect(r1 and #r1 == 2 and r2 and #r2 == 2, "both scans are stored for both items", { r1, r2 }) then
      P.eq(SD.Pair(r1[1], r1[2]), 0, "the four units that could have run out in the hour are not sales")
      P.eq(SD.Pair(r2[1], r2[2]), 5, "the lot of five with days left counts as sold")
    end
    P.game("the replicate list empties", function() list = {}; unstub() end)
    P.eq(saved.n, 0, "the Ledger never asked for a scan")
  end,
}
