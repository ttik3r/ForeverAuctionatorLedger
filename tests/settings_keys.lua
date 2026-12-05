-- Every settings key the source reads has a home (AHL-175): a control on the Settings page (SE.WHERE) or a
-- stated reason it has none (SE.NO_CONTROL). Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh)
  local SE = A.Settings

  local both = {}
  for k in pairs(SE.WHERE) do
    both[k] = true
    eq(SE.NO_CONTROL[k], nil, "settings key " .. k .. " is not in both WHERE and NO_CONTROL")
  end
  for k, why in pairs(SE.NO_CONTROL) do both[k] = true; eq(type(why), "string", "NO_CONTROL " .. k .. " states why") end

  -- Names that look like settings reads in the scan but belong to other tables (status counters, local state).
  local NOT_SETTINGS = { angle = true, candles = true, cands = true, hard = true, soft = true, items = true,
    lastDuration = true, lastT = true, passes = true, tracked = true, st = true, t = true, watchlist = true, search = true, r = true }

  local found, text = {}, {}
  local p = io.popen("find ForeverAuctionatorLedger/Source -name '*.lua'")
  for file in p:lines() do
    local f = io.open(file)
    local src = f:read("*a")
    f:close()
    text[file] = src
    local aliases = { settings = true, ["settings()"] = true, ["st()"] = true, ["UI.Settings()"] = true,
      ["A.DB.Get().settings"] = true, ["db.settings"] = true, ["AHLEDGER_DB.settings"] = true }
    for line in (src .. "\n"):gmatch("([^\n]*)\n") do
      local name = line:match("^%s*local%s+([%w_]+)%s*=%s*[%w_%.%(%)]-%.settings%s*$")
        or line:match("^%s*local%s+([%w_]+)%s*=%s*[%w_%.]*[sS]ettings%(%)%s*$")
        or line:match("^%s*local%s+([%w_]+)%s*=%s*[%w_%.%(%)]-%.settings%s+or ")
      if name then aliases[name] = true end
      local fn = line:match("function%s+([%w_%.]+)%(%)%s*return%s+[%w_%.%(%)]-settings%s*$")
        or line:match("function%s+([%w_%.]+)%(%)%s*return%s+[%w_%.]*[sS]ettings%(%)%s*$")
      if fn then aliases[fn .. "()"] = true end
    end
    for alias in pairs(aliases) do
      local pat = alias:gsub("[%(%)%.]", "%%%0")
      for k in src:gmatch("%f[%w_%.]" .. pat .. "%.([%a_][%w_]*)") do found[k] = found[k] or file end
      for k in src:gmatch("%f[%w_%.]" .. pat .. "%[\"([%w_]+)\"%]") do found[k] = found[k] or file end
    end
  end
  p:close()

  for k, file in pairs(found) do
    if not NOT_SETTINGS[k] then
      eq(both[k], true, "settings key " .. k .. " (read in " .. file:match("[^/]+$") .. ") is in SE.WHERE or SE.NO_CONTROL")
    end
  end
  local all = table.concat((function() local t = {} for _, s in pairs(text) do t[#t + 1] = s end return t end)(), "\n")
  for k in pairs(both) do
    eq(all:find(k, 1, true) ~= nil, true, "registered settings key " .. k .. " still exists in the source")
  end
  for k, w in pairs(SE.WHERE) do
    local real
    for _, d in ipairs(SE.SECTIONS) do if d.key == w[1] then real = true end end
    eq(real, true, "WHERE " .. k .. " names a real section")
    if w[1] == "goblinomics" then eq(SE.GoblinTab(w[2]), w[2], "WHERE " .. k .. " names a real Goblinomics tab") end
  end

  -- price check channels: only a deviation from the defaults is stored
  local PC, s = A.PriceCheck, {}
  PC.SetChannel(s, "guild", true)
  eq(s.priceCheckChannels and s.priceCheckChannels.guild, true, "guild on is stored")
  eq(PC.ChannelOn(s, "guild"), true, "guild reads on")
  PC.SetChannel(s, "guild", false)
  eq(s.priceCheckChannels, nil, "back to the default drops the table")
  PC.SetChannel(s, "whisper", false)
  eq(s.priceCheckChannels.whisper, false, "whispers off is stored")
  eq(PC.ChannelOn(s, "whisper"), false, "whispers read off")

  -- Prices.Preview counts what a smaller limit would do, and changes nothing
  fresh()
  local db, P = A.DB.Get(), A.Prices
  local today = A.Market.DayOf(time())
  db.candles["5"] = { [today - 400] = { c = 1, n = 1 }, [today - 399] = { c = 2, n = 1 }, [today - 10] = { c = 3, n = 1 } }
  db.candles["6"] = { [today - 400] = { c = 1, n = 1 } }
  local pv = P.Preview(db, 365, 156)
  eq(pv.rolled, 3, "preview counts the old daily candles"); eq(pv.items, 2, "preview counts their items")
  eq(pv.dropped, 0, "nothing past the weekly limit")
  eq(P.Preview(db, 365, 20).dropped > 0, true, "a short weekly limit would drop weeks")
  eq(P.Preview(db, 730, 156).rolled, 0, "a longer limit loses nothing")
  eq(db.candles["5"][today - 400] ~= nil, true, "preview prunes nothing")
end
