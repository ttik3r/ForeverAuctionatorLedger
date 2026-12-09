-- AHL-178: Auctionator (and, AHL-233, EllesmereUI) is reached only from Source/Integration, and every wrapper degrades
-- when the internal it reads is missing. Also: a missing Mastercraft costs no scan of the global table per lookup.
-- Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local MC = A.Mastercraft
  -- a pristine adapter: earlier tests replace functions on A.History (Day0, Current ...) and never restore them
  local H
  do
    local live = A.History
    dofile("ForeverAuctionatorLedger/Source/Integration/AuctionatorHistory.lua")
    H, A.History = A.History, live
  end

  -- ## the rule: no Auctionator or EllesmereUI global, internal or saved variable named outside Source/Integration
  -- (Auctionator.API.v1 included: the adapter wraps every public call too)
  local function codeOf(src) -- source without comments; string literals kept in `strs` by position
    local out, strs, i, n = {}, {}, 1, #src
    while i <= n do
      local c = src:sub(i, i)
      local long = src:match("^%[(=*)%[", i)
      if src:sub(i, i + 1) == "--" then
        local lc = src:match("^%[(=*)%[", i + 2)
        local stop = lc and select(2, src:find("]" .. lc .. "]", i + 2, true)) or (src:find("\n", i, true) or n + 1) - 1
        i = stop + 1
      elseif c == '"' or c == "'" then
        local j = i + 1
        while j <= n and src:sub(j, j) ~= c do j = j + (src:sub(j, j) == "\\" and 2 or 1) end
        strs[#strs + 1] = { before = table.concat(out):sub(-12), text = src:sub(i + 1, j - 1) }
        out[#out + 1] = '""'
        i = j + 1
      elseif long then
        local stop = select(2, src:find("]" .. long .. "]", i, true)) or n
        out[#out + 1] = '""'
        i = stop + 1
      else
        out[#out + 1] = c
        i = i + 1
      end
    end
    return table.concat(out), strs
  end

  local function foreign(id) return id:find("^Auctionator") or id:find("^AUCTIONATOR") or id:find("^EllesmereUI") end
  local function violations(src)
    local code, strs = codeOf(src)
    local found = {}
    for pos, id in code:gmatch("()([%a_][%w_]*)") do
      local prev = code:sub(pos - 1, pos - 1)
      local field = (prev == "." or prev == ":") and code:sub(pos - 2, pos - 2) ~= "."
      local viaG = field and code:sub(pos - 3, pos - 2) == "_G"
      if (not field or viaG) and foreign(id) then found[#found + 1] = id end
    end
    for _, s in ipairs(strs) do
      if (s.before:find("_G%s*%[%s*$") or s.before:find("getglobal%(%s*$")) and foreign(s.text) then
        found[#found + 1] = s.text
      end
    end
    return found
  end

  -- the scanner itself: flags every way into Auctionator and EllesmereUI, ignores prose, fields and our own names
  eq(#violations("local x = Auctionator.API.v1"), 1, "rule: Auctionator.API caught")
  eq(#violations("if Auctionator and Auctionator.Tooltip then end"), 2, "rule: guard and use caught")
  eq(#violations("local h = AUCTIONATOR_POSTING_HISTORY"), 1, "rule: saved variable caught")
  eq(#violations("AuctionatorTabs_Selling:Click()"), 1, "rule: Auctionator frame global caught")
  eq(#violations("local x = _G.Auctionator"), 1, "rule: _G.Auctionator caught")
  eq(#violations('local x = _G["Auctionator"]'), 1, "rule: _G string key caught")
  eq(#violations('-- Auctionator.API\nlocal s = "Auctionator.API" --[[ AUCTIONATOR_X ]] local t = [[Auctionator.Y]]'), 0, "rule: comments and strings ignored")
  eq(#violations('A.AuctionatorPosts.Run() local c = x.Auctionator IsAddOnLoaded("Auctionator")'), 0, "rule: our fields and addon names ignored")
  eq(#violations("if EllesmereUI and EllesmereUI.RegisterSkin then end"), 2, "rule: EllesmereUI caught")

  local files = {}
  local p = io.popen("find ForeverAuctionatorLedger/Source -name '*.lua' | sort")
  for f in p:lines() do files[#files + 1] = f end
  p:close()
  eq(#files > 50, true, "rule: source files found")
  local bad = {}
  for _, f in ipairs(files) do
    if not f:find("/Source/Integration/", 1, true) then
      local fh = io.open(f, "rb")
      local v = violations(fh:read("*a"))
      fh:close()
      if #v > 0 then bad[#bad + 1] = f .. " (" .. table.concat(v, ", ") .. ")" end
    end
  end
  eq(table.concat(bad, "; "), "", "rule: Auctionator or EllesmereUI named outside Source/Integration")

  -- ## each wrapper with the internal stubbed away: nothing throws, the fallback answers
  local saved = { Auctionator = Auctionator, tabs = AuctionatorTabs_Selling, canc = AuctionatorTabs_Cancelling, bag = AuctionatorBagCacheFrame,
    posts = AUCTIONATOR_POSTING_HISTORY, hook = hooksecurefunc, gii = GetItemInfo, ci = C_Item, ah = AuctionHouseFrame }
  local function boom() error("poisoned") end
  local variants = {
    none = function() return nil end,
    empty = function() return {} end,
    poisoned = function() return setmetatable({}, { __index = boom, __call = boom, __newindex = boom }) end,
  }
  for vname, make in pairs(variants) do
    Auctionator = make()
    AuctionatorTabs_Selling, AuctionatorTabs_Cancelling, AuctionatorBagCacheFrame, AUCTIONATOR_POSTING_HISTORY = nil, nil, nil, nil
    hooksecurefunc, GetItemInfo, C_Item, AuctionHouseFrame = function() error("no hook expected") end, nil, nil, nil
    local function tag(s) return "wrapper " .. vname .. ": " .. s end
    local link = "|cff1eff00|Hitem:55::::::::|h[Thing]|h|r"
    local spec = { searchString = "Thing", isExact = true }
    eq(H.Available(), false, tag("Available"))
    eq(H.Day0(), nil, tag("Day0"))
    eq(#H.History("55"), 0, tag("History"))
    eq(H.Current(55), nil, tag("Current"))
    eq(H.AuctionAge(55), nil, tag("AuctionAge"))
    eq(H.IsExact(link), nil, tag("IsExact link"))
    eq(H.IsExact(55), nil, tag("IsExact id"))
    eq(H.DisenchantPrice(link, 55), nil, tag("DisenchantPrice"))
    eq(H.VendorPrice(55), nil, tag("VendorPrice"))
    eq(H.PriceByKey("55"), nil, tag("PriceByKey"))
    eq(H.HomePrice(55, "55"), nil, tag("HomePrice"))
    eq(H.Keys()(), nil, tag("Keys"))
    eq(H.DBKeyForItem(link), "55", tag("DBKeyForItem falls back to the link's item id"))
    eq(H.DBKeyForItem(55), "55", tag("DBKeyForItem id"))
    eq(H.RegisterForDBUpdate(function() end), false, tag("RegisterForDBUpdate"))
    local stamp, follows = H.Stamp()
    eq(type(stamp), "number", tag("Stamp is a number")); eq(follows, false, tag("Stamp does not follow"))
    eq(H.RegisterForScanComplete(function() end), false, tag("RegisterForScanComplete"))
    eq(H.PaddedMoney(12345), nil, tag("PaddedMoney"))
    eq(H.HookAuctionTip(function() end), false, tag("HookAuctionTip"))
    eq(H.OnSellSelect(function() end), false, tag("OnSellSelect"))
    eq(H.PostingHistory(), nil, tag("PostingHistory"))
    eq(H.HistoryDays(), nil, tag("HistoryDays"))
    eq(H.CanCreateShoppingList(), false, tag("CanCreateShoppingList"))
    eq(H.CanAlterShoppingList(), false, tag("CanAlterShoppingList"))
    eq(H.CanRemoveShoppingListItem(), false, tag("CanRemoveShoppingListItem"))
    eq(H.CanSell(), false, tag("CanSell"))
    eq(H.CanCancelTab(), false, tag("CanCancelTab"))
    local cok, cwhy = H.OpenCancelling()
    eq(cok == nil and type(cwhy) == "string", true, tag("OpenCancelling reports a reason"))
    eq(H.InBags(55), false, tag("InBags"))
    eq(H.SaleForm(), nil, tag("SaleForm"))
    local n, why = H.CreateShoppingList("L", { spec })
    eq(n == nil and type(why) == "string", true, tag("CreateShoppingList reports a reason"))
    n, why = H.UpdateShoppingList("L", { spec })
    eq(n == nil and type(why) == "string", true, tag("UpdateShoppingList reports a reason"))
    n, why = H.DeleteShoppingList("L")
    eq(n == nil and type(why) == "string", true, tag("DeleteShoppingList reports a reason"))
    n, why = H.AddToShoppingList("L", spec)
    eq(n == nil and type(why) == "string", true, tag("AddToShoppingList reports a reason"))
    n, why = H.SearchExact({ "Thing" })
    eq(n == nil and type(why) == "string", true, tag("SearchExact reports a reason"))
    n, why = H.SellItem(55)
    eq(n == nil and type(why) == "string", true, tag("SellItem reports a reason"))
    -- the import and its availability line read Auctionator's saved variable through the wrapper only
    fresh()
    local ok, msg = A.AuctionatorPosts.Available()
    eq(ok == false and type(msg) == "string", true, tag("posting import unavailable"))
  end
  Auctionator, AuctionatorTabs_Selling, AuctionatorBagCacheFrame = saved.Auctionator, saved.tabs, saved.bag
  AuctionatorTabs_Cancelling = saved.canc
  AUCTIONATOR_POSTING_HISTORY, hooksecurefunc, GetItemInfo, C_Item, AuctionHouseFrame = saved.posts, saved.hook, saved.gii, saved.ci, saved.ah

  -- ## the wrappers moved here answer from the internals when they are there
  do
    Auctionator = { Utilities = { CreatePaddedMoneyString = function(c) return "<" .. c .. ">" end } }
    eq(H.PaddedMoney(500), "<500>", "PaddedMoney uses Auctionator's formatter")
    Auctionator.Utilities.CreatePaddedMoneyString = function() return 5 end
    eq(H.PaddedMoney(500), nil, "PaddedMoney ignores a non-string answer")
    Auctionator.Utilities.CreatePaddedMoneyString = function() error("x") end
    eq(H.PaddedMoney(500), nil, "PaddedMoney survives an error")

    local hooked
    hooksecurefunc = function(owner, name, fn) hooked = { owner = owner, name = name, fn = fn } end
    local tip = { AddAuctionTip = function() end }
    Auctionator = { Tooltip = tip }
    local cb = function() end
    eq(H.HookAuctionTip(cb), true, "HookAuctionTip hooks AddAuctionTip")
    eq(hooked.owner == tip and hooked.name == "AddAuctionTip" and hooked.fn == cb, true, "HookAuctionTip hook target")
    Auctionator = { Tooltip = {} }
    eq(H.HookAuctionTip(cb), false, "HookAuctionTip without AddAuctionTip")
    hooksecurefunc = saved.hook

    local reg
    Auctionator = { Selling = { Events = { BagItemClicked = "BagItemClicked" } },
      EventBus = { Register = function(_, l, ev) reg = { l = l, ev = ev } end } }
    local got
    eq(H.OnSellSelect(function(info) got = info end), true, "OnSellSelect registers")
    eq(reg.ev[1], "BagItemClicked", "OnSellSelect listens for BagItemClicked")
    reg.l:ReceiveEvent("BagItemClicked", { itemID = 7 }) -- the bus calls listener:ReceiveEvent(event, data)
    eq(got and got.itemID, 7, "OnSellSelect passes the posting info")
    Auctionator.Selling.Events.BagItemClicked = nil
    eq(H.OnSellSelect(function() end), false, "OnSellSelect without the event name")

    -- the sale form: its values while it and its Post button show, nothing when either is hidden or a field is missing
    local shown = true
    local button = { IsVisible = function() return shown end }
    local form = { IsVisible = function() return true end, PostButton = button, GetDuration = function() return 2 end,
      itemInfo = { itemID = 7, itemLink = "link", location = "loc", isCommodity = true },
      Price = { GetAmount = function() return 150 end }, Quantity = { GetNumber = function() return 4 end } }
    AuctionatorSellingFrame = { SaleItemFrame = form }
    local sf = H.SaleForm()
    eq(sf and sf.button == button and sf.itemID == 7 and sf.link == "link" and sf.location == "loc" and sf.commodity
      and sf.price == 150 and sf.qty == 4 and sf.duration == 2, true, "SaleForm reads the form")
    shown = false
    eq(H.SaleForm(), nil, "SaleForm: nothing while its Post button is hidden")
    shown, form.Price = true, nil
    eq(H.SaleForm(), nil, "SaleForm: nothing without the Price box")
    AuctionatorSellingFrame = nil

    AUCTIONATOR_POSTING_HISTORY = {}
    eq(H.PostingHistory(), AUCTIONATOR_POSTING_HISTORY, "PostingHistory returns the saved table")
    AUCTIONATOR_POSTING_HISTORY = "junk"
    eq(H.PostingHistory(), nil, "PostingHistory ignores a non-table")
    Auctionator, AUCTIONATOR_POSTING_HISTORY = saved.Auctionator, saved.posts
  end

  -- ## Mastercraft absent: the global table is scanned once, not per lookup; ADDON_LOADED looks again
  do
    local function clear()
      MastercraftDB, MastercraftData, Mastercraft_DB, MastercraftForeverDB = nil, nil, nil, nil
      C_AddOns, IsAddOnLoaded = nil, nil
    end
    fresh(); clear()
    local db = A.DB.Get()
    local realPairs, scans = pairs, 0
    pairs = function(t, ...) if t == _G then scans = scans + 1 end return realPairs(t, ...) end
    MC.Recheck()
    for i = 1, 200 do A.Cost.Basis(db, { itemID = 900000 + i, name = "Unrecorded " .. i }) end
    eq(MC.Installed(), false, "mc cache: absent")
    eq(scans, 1, "mc cache: 200 cost lookups scan the globals once")
    MastercraftForeverDB = { costs = { ["Realm-Alliance"] = { [100] = 55 } } } -- arrives later, found by the scan
    eq(MC.Installed(), false, "mc cache: absence is kept until an addon loads")
    eq(scans, 1, "mc cache: no rescan without an event")
    A.Events.Dispatch("ADDON_LOADED", "Mastercraft")
    eq(MC.Installed(), true, "mc cache: ADDON_LOADED looks again")
    eq(A.Cost.Basis(db, { itemID = 100, name = "Foo" }), 55, "mc cache: cost read after the recheck")
    for _ = 1, 50 do MC.Installed(); A.Cost.Basis(db, { itemID = 100, name = "Foo" }) end
    eq(scans, 2, "mc cache: the found name is kept too")
    pairs = realPairs
    clear(); MC.Recheck()
  end
end
