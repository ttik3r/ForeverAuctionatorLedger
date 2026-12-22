-- AuctionMaster as an optional price source (FAL-326): the adapter (Integration/AuctionMaster.lua) against a mocked
-- AuctionMaster.API (missing, empty, poisoned, erroring, bad and secret answers, the old GetMarketPrice name), and the
-- tooltip line that shows its prices only where Auctionator has none or a stale one, off by default. Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local AM, T, H, U = A.AuctionMaster, A.Tooltip, A.History, A.Util
  local saved = AuctionMaster
  local function plain(s) return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
  local function flat(r) return r and plain(r.text .. "|" .. (r.right or "")) end
  local function rowsOf(S, Mk, cfg, mods, key)
    local out = {}
    for _, l in ipairs(T.BuildLines(S, Mk, cfg, mods or {}, NOW)) do
      if l.key == key then out[#out + 1] = plain(l.text .. "|" .. (l.right or "")) end
    end
    return out
  end

  -- a mock of the API: prices[item] = { usual, lowest, age }; calls counts every call, asked keeps the last item asked
  local prices, calls, asked
  local function install(opts)
    opts = opts or {}
    prices, calls, asked = {}, 0, nil
    local function field(i) return function(item) calls = calls + 1; asked = item; local p = prices[item]; return p and p[i] end end
    local api = { GetLowestPrice = field(2), GetDataAge = field(3), GetAvailableQuantity = function() return 5 end }
    if opts.old then api.GetMarketPrice = field(1) else api.GetUsualPrice = field(1); api.GetMarketPrice = api.GetUsualPrice end
    AuctionMaster = { API = api }
    return api
  end

  -- ## the adapter: nothing loaded, or a broken API, reads as no price and never raises
  local function boom() error("poisoned") end
  for name, value in pairs({
    missing = false, notTable = "AuctionMaster", noAPI = {}, apiNotTable = { API = 5 },
    poisoned = setmetatable({}, { __index = boom }), poisonedAPI = { API = setmetatable({}, { __index = boom }) },
    notFunctions = { API = { GetUsualPrice = 5, GetMarketPrice = "x", GetLowestPrice = {}, GetDataAge = true } },
    erroring = { API = { GetUsualPrice = boom, GetMarketPrice = boom, GetLowestPrice = boom, GetDataAge = boom } },
  }) do
    AuctionMaster = value or nil
    local ok, loaded = pcall(AM.Loaded)
    eq(ok, true, name .. ": Loaded never raises")
    eq(loaded, name == "erroring", name .. ": Loaded only with a usual price function")
    local okP, usual, lowest, age = pcall(AM.Prices, 55)
    eq(okP, true, name .. ": Prices never raises")
    eq(usual == nil and lowest == nil and age == nil, true, name .. ": no price")
  end

  install()
  prices[55] = { 12000, 11000, 3 * 3600 }
  eq(AM.Loaded(), true, "a usual price function: loaded")
  local usual, lowest, age = AM.Prices(55)
  eq(usual .. "/" .. lowest .. "/" .. age, "12000/11000/10800", "usual price, lowest price and the lowest's age")
  local link = "|cff1eff00|Hitem:4576::::::::60:::::::|h[Gear]|h|r"
  prices[link] = { 50000 }
  usual, lowest, age = AM.Prices(link)
  eq(asked, link, "a link is passed as given (gear is priced per item level)")
  eq(usual == 50000 and lowest == nil and age == nil, true, "only a usual price known: the rest nil")
  for name, bad in pairs({ zero = 0, negative = -5, text = "12000", table = {} }) do
    prices[56] = { bad, bad, bad }
    usual, lowest, age = AM.Prices(56)
    eq(usual == nil and lowest == nil and age == nil, true, name .. " answers count as none")
  end
  prices[57] = { 777, 777, 777 }
  local secret = issecretvalue
  issecretvalue = function(v) return v == 777 end
  usual, lowest, age = AM.Prices(57)
  issecretvalue = secret
  eq(usual == nil and lowest == nil and age == nil, true, "secret answers count as none")
  prices[58] = { 900, 800, 0 }
  eq(select(3, AM.Prices(58)), 0, "an age of 0 seconds is an age")
  install({ old = true })
  prices[55] = { 7000 }
  eq(AM.Loaded() and AM.Prices(55), 7000, "before 11.10.0: GetMarketPrice is the usual price")

  -- ## the tooltip line: off by default and in every preset, with the market rows
  local def = T.Defaults()
  eq(def.lines.auctionMaster, "off", "off by default")
  for _, name in ipairs(T.PRESET_ORDER) do eq(T.PRESETS[name].lines.auctionMaster, "off", name .. ": off in the preset") end
  do -- loaded first when installed: the toc names it an optional dependency
    local toc = io.open("ForeverAuctionatorLedger/ForeverAuctionatorLedger.toc"):read("*a")
    local deps = toc:match("\n## OptionalDeps:([^\n]*)") or ""
    eq((", " .. deps .. ","):find("[ ,]AuctionMaster,") ~= nil, true, "the toc's OptionalDeps name AuctionMaster")
  end
  eq(T.PresetOf(T.Config({ tooltip = { lines = {} } })) ~= nil, true, "the defaults still name a preset")
  local order = {}
  for i, l in ipairs(T.LINES) do order[l.key] = i end
  eq(T.LINE.auctionMaster.group, "market", "a market line")
  eq(order.auctionMaster == order.otherAH + 1, true, "right after the other AH's price")

  -- ## the row: usual price, then the lowest with its age
  eq(T.AuctionMasterText(nil, NOW), nil, "no data: no row")
  eq(T.AuctionMasterText({}, NOW), nil, "no price: no row")
  eq(flat(T.AuctionMasterText({ usual = 12000, lowest = 11000, t = NOW - 3 * 3600 }, NOW)),
    "AuctionMaster|" .. U.CoinsShort(12000) .. " (lowest " .. U.CoinsShort(11000) .. ", 3h ago)", "usual, lowest and age")
  eq(flat(T.AuctionMasterText({ usual = 12000 }, NOW)), "AuctionMaster|" .. U.CoinsShort(12000), "the usual price alone")
  eq(flat(T.AuctionMasterText({ lowest = 11000, t = NOW - 120 }, NOW)),
    "AuctionMaster|lowest " .. U.CoinsShort(11000) .. " (2m ago)", "no usual price: the lowest leads")

  -- ## Gather: AuctionMaster's prices only where Auctionator has none or an old one
  do
    fresh()
    local keep = { Current = H.Current, Neutral = H.Neutral, PriceByKey = H.PriceByKey, AuctionAge = H.AuctionAge }
    local apPrice, apAge = {}, {}
    H.Current = function(id) return apPrice[id] end
    H.Neutral = function() return false end
    H.PriceByKey = function() return nil end
    H.AuctionAge = function(id) return apAge[id] end
    install()
    prices[900] = { 12000, 11000, 3600 }
    local cfg = T.Config()
    local S = T.Gather({ itemID = 900, name = "Silk" }, nil, cfg, NOW)
    eq(S.auctionMaster, nil, "Off: nothing shown")
    eq(calls, 0, "Off: AuctionMaster is never asked")
    cfg.lines.auctionMaster = "shift"
    S = T.Gather({ itemID = 900, name = "Silk" }, nil, cfg, NOW)
    eq(S.auctionMaster and S.auctionMaster.usual, 12000, "no Auctionator price: AuctionMaster's usual price")
    eq(S.auctionMaster and S.auctionMaster.t, NOW - 3600, "and when its lowest was seen")
    eq(#rowsOf(S, nil, cfg, {}, "auctionMaster"), 0, "Shift: hidden with nothing held")
    eq(rowsOf(S, nil, cfg, { shift = true }, "auctionMaster")[1],
      "AuctionMaster|" .. U.CoinsShort(12000) .. " (lowest " .. U.CoinsShort(11000) .. ", 1h ago)", "Shift held: the row")
    apPrice[900], apAge[900] = 9000, 1
    S = T.Gather({ itemID = 900, name = "Silk" }, nil, cfg, NOW)
    eq(S.auctionMaster, nil, "a fresh Auctionator price: no AuctionMaster line")
    apAge[900] = A.DealMath.MAX_AGE
    eq(T.Gather({ itemID = 900, name = "Silk" }, nil, cfg, NOW).auctionMaster, nil, "as old as the stale limit: still fresh")
    apAge[900] = A.DealMath.MAX_AGE + 1
    eq(T.Gather({ itemID = 900, name = "Silk" }, nil, cfg, NOW).auctionMaster ~= nil, true, "a stale Auctionator price: shown")
    apAge[900] = nil
    eq(T.Gather({ itemID = 900, name = "Silk" }, nil, cfg, NOW).auctionMaster ~= nil, true, "a price of unknown age counts as stale")
    local gear = "|cff1eff00|Hitem:901::::::::60:::::::|h[Gear]|h|r"
    prices[gear] = { 30000 }
    S = T.Gather({ itemID = 901, name = "Gear", link = gear }, nil, cfg, NOW)
    eq(asked == gear and S.auctionMaster and S.auctionMaster.usual, 30000, "the link is asked, not the item id")
    S = T.Gather({ itemID = 902, name = "Unknown" }, nil, cfg, NOW)
    eq(S.auctionMaster, nil, "AuctionMaster knows no price: nothing")
    AuctionMaster = nil
    local ok, S2 = pcall(T.Gather, { itemID = 900, name = "Silk" }, nil, cfg, NOW)
    eq(ok and S2.auctionMaster, nil, "AuctionMaster missing: nothing, no error")
    AuctionMaster = { API = setmetatable({}, { __index = boom }) }
    ok, S2 = pcall(T.Gather, { itemID = 900, name = "Silk" }, nil, cfg, NOW)
    eq(ok and S2.auctionMaster, nil, "a broken AuctionMaster: nothing, no error")
    H.Current, H.Neutral, H.PriceByKey, H.AuctionAge = keep.Current, keep.Neutral, keep.PriceByKey, keep.AuctionAge
  end

  AuctionMaster = saved
end
