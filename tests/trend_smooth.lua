-- Tests for settings.trendSmooth (ItemStats.Market / MarketFor trend rows).
-- Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local IS, H = A.ItemStats, A.History
  local cfg = { trendThreshold = 5, lowSupply = 5 }
  local function hist(prices)
    local h = {}
    for i, p in ipairs(prices) do h[i] = { t = NOW - (#prices - i) * 86400, low = p, available = 10 } end
    return h
  end
  local function near(got, want, label) eq(got ~= nil and math.abs(got - want) < 1e-6, true, label .. " (got " .. tostring(got) .. ")") end

  -- Market, direct
  local misprice = hist({ 1, 10, 10, 10, 10, 10, 10 })
  near(IS.Market(misprice, nil, cfg).pct, 900, "plain: the 1c day shows +900%")
  near(IS.Market(misprice, nil, cfg, false, 10).pct, 900, "smooth off: +900% as before")
  near(IS.Market(misprice, nil, cfg, true, 10).pct, 0, "vendor 10: the 1c day is skipped")
  eq(IS.Market(misprice, nil, cfg, true, 10).dir, "stable", "skipped misprice is stable")
  near(IS.Market(misprice, nil, cfg, true, nil).pct, 0, "no vendor price: the median of the first 3 shrugs the 1c day off")
  near(IS.Market(hist({ 100, 120, 100, 100, 100, 200, 100 }), nil, cfg, true).pct, 0, "a one-day spike does not move the medians")
  near(IS.Market(hist({ 100, 100, 100, 150, 150, 150 }), nil, cfg, true).pct, 50, "a rising series still rises")
  near(IS.Market(hist({ 100, 110, 120, 130, 140, 150, 160, 170 }), nil, cfg, true).pct, 50 / 1.10, "3 first vs 3 last of a long series")
  near(IS.Market(hist({ 100, 104, 110 }), nil, cfg, true).pct, 10, "3 points: first against last")
  near(IS.Market(hist({ 100, 110 }), nil, cfg, true).pct, 10, "2 points: first against last")
  eq(IS.Market(hist({ 5, 100 }), nil, cfg, true, 10).pct, 0, "under 2 points left after the skip: no trend")
  eq(IS.Market(hist({ 5, 100 }), nil, cfg, true, 10).enough, true, "the points still count as history")

  -- MarketFor reads the setting and the vendor price
  fresh()
  local realHist, realVP = H.History, H.VendorPrice
  H.History = function() return hist({ 1, 10, 10, 10, 10, 10, 10 }) end
  H.VendorPrice = function() return 10 end
  IS.Invalidate()
  near(IS.MarketFor("777", "all", cfg, NOW).pct, 0, "MarketFor: smooth by default, vendor skip")
  A.DB.Get().settings.trendSmooth = false
  near(IS.MarketFor("777", "all", cfg, NOW).pct, 900, "MarketFor: trendSmooth false keeps +900% (not served from the cache)")
  A.DB.Get().settings.trendSmooth = nil
  near(IS.MarketFor("777", "all", cfg, NOW).pct, 0, "MarketFor: back to smooth")
  H.History, H.VendorPrice = realHist, realVP
  IS.Invalidate()
end
