-- Tests for per-AH price candles. Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local P, M, H, U = A.Prices, A.Market, A.History, A.Util
  local day = M.DayOf(NOW)
  local origCur, origKey, origHist, origAfter, origAH, origNeutral = H.Current, H.PriceByKey, H.History, P.after, U.AH, H.Neutral
  local ah, price = "faction", 100
  U.AH = function() return ah end
  H.Neutral = function() return ah == "blackwater" end
  H.Current = function() return price, ah == "blackwater" end
  H.PriceByKey = function() return nil end
  H.History = function() return {} end
  P.after = function(fn) fn() end

  fresh()
  local db = A.DB.Get()
  eq(type(db.candlesBW), "table", "fresh DB has candlesBW")
  db.sales[1] = { itemID = 100, itemName = "A", t = NOW, qty = 1, gross = 1 }
  P.state.running = false; P.state.pending = false
  P.Run()
  eq(db.candles["100"][day].c, 100, "home sample in candles")
  eq(db.candlesBW["100"], nil, "home sample not in candlesBW")
  ah, price = "blackwater", 145
  P.Run()
  eq(db.candles["100"][day].h or db.candles["100"][day].c, 100, "blackwater sample never folds into home candle")
  eq(db.candles["100"][day].n, 1, "home candle count unchanged")
  eq(db.candlesBW["100"][day].c, 145, "blackwater sample in candlesBW")

  eq(H.HomePrice(100), 100, "HomePrice falls back to home close at Blackwater")
  ah = "faction"; price = 90
  eq(H.HomePrice(100), 90, "HomePrice is Auctionator price at a home AH")

  ah = "blackwater"
  eq(A.Sniper.Cut(), 0.15, "sniper uses 15% cut at Blackwater")
  db.candlesBW["100"][day - 400] = { o = 1, h = 1, l = 1, c = 1, n = 1 }
  P.Prune(db.candlesBW, day, 365)
  eq(db.candlesBW["100"][day - 400], nil, "prune applies to candlesBW")

  -- outlier filter
  local c = {}
  for d = 1, 5 do P.Fold(c, "9", d, 100) end
  P.Fold(c, "9", 6, 100)
  P.Fold(c, "9", 6, 400); P.Fold(c, "9", 6, 20)
  eq(c["9"][6].n, 3, "outliers still count")
  eq(c["9"][6].h or c["9"][6].c, 100, "high outlier kept out of h"); eq(c["9"][6].l or c["9"][6].c, 100, "low outlier kept out of l")
  eq(c["9"][6].c, 100, "outlier not the close")
  P.Fold(c, "9", 7, 1000)
  eq(c["9"][7], nil, "outlier opening a day is dropped")
  P.Fold(c, "9", 6, 120)
  eq(c["9"][6].h, 120, "normal sample still moves h")

  H.Current, H.PriceByKey, H.History, P.after, U.AH, H.Neutral = origCur, origKey, origHist, origAfter, origAH, origNeutral
  fresh()
end
