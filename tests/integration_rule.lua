-- AHL-178: Auctionator (and, AHL-233, EllesmereUI; FAL-499, Polestar; FAL-497, SkillUpForever; FAL-326, AuctionMaster) is reached only from Source/Integration, and every wrapper degrades
-- when the internal it reads is missing.
-- Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  -- a pristine adapter: earlier tests replace functions on A.History (Day0, Current ...) and never restore them
  local H
  do
    local live = A.History
    dofile("ForeverAuctionatorLedger/Source/Integration/AuctionatorHistory.lua")
    H, A.History = A.History, live
  end

  -- ## the rule: no Auctionator, EllesmereUI, Polestar or SkillUpForever global, internal or saved variable named outside Source/Integration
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

  local function foreign(id) return id:find("^Auctionator") or id:find("^AUCTIONATOR") or id:find("^EllesmereUI") or id:find("^Polestar") or id:find("^SkillUpForever") or id:find("^AuctionMaster") end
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

  -- the scanner itself: flags every way into Auctionator, EllesmereUI and Polestar, ignores prose, fields and our own names
  eq(#violations("local x = Auctionator.API.v1"), 1, "rule: Auctionator.API caught")
  eq(#violations("if Auctionator and Auctionator.Tooltip then end"), 2, "rule: guard and use caught")
  eq(#violations("local h = AUCTIONATOR_POSTING_HISTORY"), 1, "rule: saved variable caught")
  eq(#violations("AuctionatorTabs_Selling:Click()"), 1, "rule: Auctionator frame global caught")
  eq(#violations("local x = _G.Auctionator"), 1, "rule: _G.Auctionator caught")
  eq(#violations('local x = _G["Auctionator"]'), 1, "rule: _G string key caught")
  eq(#violations('-- Auctionator.API\nlocal s = "Auctionator.API" --[[ AUCTIONATOR_X ]] local t = [[Auctionator.Y]]'), 0, "rule: comments and strings ignored")
  eq(#violations('A.AuctionatorPosts.Run() local c = x.Auctionator IsAddOnLoaded("Auctionator")'), 0, "rule: our fields and addon names ignored")
  eq(#violations("if EllesmereUI and EllesmereUI.RegisterSkin then end"), 2, "rule: EllesmereUI caught")
  eq(#violations("if SkillUpForever and SkillUpForever.API then end"), 2, "rule: SkillUpForever caught")
  eq(#violations('local x = _G.SkillUpForever or _G["SkillUpForever"]'), 2, "rule: SkillUpForever through _G caught")
  eq(#violations('A.SkillUp.Levels(1) local SU = A.SkillUp -- SkillUpForever.API\nlocal s = "SkillUpForever"'), 0, "rule: our adapter's name, comments and strings ignored")
  eq(#violations("if Polestar and Polestar.API then end"), 2, "rule: Polestar caught")
  eq(#violations('A.Polestar.Needed(1) IsAddOnLoaded("Polestar")'), 0, "rule: our adapter and the addon name ignored")
  eq(#violations('if AuctionMaster and AuctionMaster.API then end local d = AuctionMasterDB'), 3, "rule: AuctionMaster and its saved variable caught")
  eq(#violations('A.AuctionMaster.Prices(1) IsAddOnLoaded("AuctionMaster")'), 0, "rule: our AuctionMaster adapter and the addon name ignored")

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
  eq(table.concat(bad, "; "), "", "rule: Auctionator, EllesmereUI, Polestar, SkillUpForever or AuctionMaster named outside Source/Integration")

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
    eq(H.VersionKey(link), nil, tag("VersionKey"))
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
    eq(H.PostingHistory(), nil, tag("PostingHistory"))
    eq(H.HistoryDays(), nil, tag("HistoryDays"))
    eq(H.CanCreateShoppingList(), false, tag("CanCreateShoppingList"))
    eq(H.CanAlterShoppingList(), false, tag("CanAlterShoppingList"))
    eq(H.CanRemoveShoppingListItem(), false, tag("CanRemoveShoppingListItem"))
    eq(H.CanSell(), false, tag("CanSell"))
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

  -- ## a Lua error inside Auctionator: the player's reason has no file position, /fal bug keeps the whole error
  do
    local prev = A.ErrorLog[#A.ErrorLog] -- the log keeps its last 20: compare entries, not its length
    Auctionator = { API = { v1 = { MultiSearchExact = function() error("attempt to index a nil value") end } } }
    local n, why = H.SearchExact({ "Thing" })
    eq(n, nil, "a failing Auctionator search reports failure")
    eq(why, "attempt to index a nil value", "the reason has no Lua file and line")
    local last = A.ErrorLog[#A.ErrorLog]
    eq(last ~= prev and last.event == "Auctionator MultiSearchExact" and last.msg:find("%.lua:%d+: attempt to index a nil value") ~= nil, true,
      "the whole error, file and line included, is kept for /fal bug")
    Auctionator.API.v1.MultiSearchExact = nil
    prev = A.ErrorLog[#A.ErrorLog]
    n, why = H.SearchExact({ "Thing" })
    eq(why, A.L["Auctionator search is not available"], "the Ledger's own reason reads as it is")
    eq(A.ErrorLog[#A.ErrorLog], prev, "and is not logged as an error")
    Auctionator = saved.Auctionator
  end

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

    -- a list that must be recreated (more items than entries) keeps its old entries when the new list can't be made
    local lists = { L = { '"Old";;0;1' } }
    Auctionator = { API = { v1 = {
      ConvertToSearchString = function(_, s) return '"' .. s.searchString .. '";;0;1' end,
      GetShoppingListItems = function(_, n) local o = {}; for i, v in ipairs(lists[n]) do o[i] = v end; return o end,
      AlterShoppingListItem = function() end,
      DeleteShoppingList = function(_, n) lists[n] = nil end,
      CreateShoppingList = function(_, n, s)
        for _, v in ipairs(s) do if v:find("New", 1, true) then error("bad entry") end end
        lists[n] = s
      end,
    } } }
    local made, why = H.UpdateShoppingList("L", { { searchString = "Old" }, { searchString = "New" } })
    eq(made == nil and type(why) == "string", true, "a failed recreate reports a reason")
    eq(lists.L and #lists.L == 1 and lists.L[1], '"Old";;0;1', "a failed recreate puts the old entries back")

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


  -- ## Polestar (FAL-499): Polestar.API version 1 only, every call guarded, a bad answer is "not known to be needed"
  do
    local P = A.Polestar
    local savedP, savedSecret = Polestar, issecretvalue
    local function api(extra)
      local a = { version = 1, IsItemNeeded = function(id) return id == 7 end }
      for k, v in pairs(extra or {}) do a[k] = v end
      return { API = a }
    end
    local function boom() error("poisoned") end
    local cases = {
      { "no Polestar", nil, false },
      { "not a table", "junk", false },
      { "no API", {}, false },
      { "another version", { API = { version = 2, IsItemNeeded = function() return true end } }, false },
      { "no version", { API = { IsItemNeeded = function() return true end } }, false },
      { "poisoned", setmetatable({}, { __index = boom }), false },
      { "poisoned API", { API = setmetatable({}, { __index = boom }) }, false },
    }
    for _, c in ipairs(cases) do
      Polestar = c[2]
      eq(P.Loaded(), false, "Polestar " .. c[1] .. ": not loaded")
      eq(P.Needed(7), false, "Polestar " .. c[1] .. ": nothing is needed")
    end
    Polestar = api()
    eq(P.Loaded(), true, "Polestar version 1: loaded")
    eq(P.Needed(7), true, "Polestar says an item is needed")
    eq(P.Needed(8), false, "Polestar says an item is not known to be needed")
    eq(P.Needed("7"), false, "an item id that is not a number is never asked")
    eq(P.Needed(nil), false, "no item id is never asked")
    Polestar = api({ IsItemNeeded = function() return 1 end })
    eq(P.Needed(7), false, "an answer that is not true counts as none")
    Polestar = api({ IsItemNeeded = function() error("quest database") end })
    eq(P.Needed(7), false, "a failing call counts as none")
    Polestar = api({ IsItemNeeded = "no" })
    eq(P.Needed(7), false, "a missing call counts as none")
    local asked = 0
    Polestar = api({ IsItemNeeded = function() asked = asked + 1; return true end })
    issecretvalue = function(v) return v == 99 end
    eq(P.Needed(99), false, "a secret item id is not asked"); eq(asked, 0, "the call never saw the secret value")
    issecretvalue = savedSecret

    -- login: a guide that moves on asks for a new bag pass, once debounced
    local handlers, requested = {}, 0
    Polestar = api({})
    Polestar.On = function(msg, fn) handlers[msg] = fn; return {} end
    local SA, request = A.SellAdvisor, A.SellAdvisor.Request
    SA.Request = function() requested = requested + 1 end
    A.Events.Dispatch("PLAYER_LOGIN")
    eq(type(handlers.STEP_CHANGED) == "function" and type(handlers.GUIDE_CHANGED) == "function", true, "login follows the guide's steps and guides")
    handlers.STEP_CHANGED(); handlers.GUIDE_CHANGED("g")
    eq(requested, 2, "each message asks for a bag pass")
    Polestar.On = function() error("poisoned") end
    eq(pcall(A.Events.Dispatch, "PLAYER_LOGIN"), true, "a failing On does not break login")
    SA.Request = request

    -- Guide me there (FAL-506): Polestar.Nav.API version 1, Navigate(owner, map, x, y, title) -> true | false
    local seen
    local function navApi(extra)
      local a = { version = 1, Navigate = function(...) seen = { ... }; return true end }
      for k, v in pairs(extra or {}) do a[k] = v end
      return { API = { version = 1 }, Nav = { API = a } }
    end
    Polestar = navApi()
    eq(P.CanNavigate(), true, "Polestar with a version 1 Nav API can navigate")
    eq(P.Navigate(1429, 0.42, 0.65, "Elwynn Forest"), true, "Polestar took the point")
    eq(table.concat({ tostring(seen[1]), seen[2], seen[3], seen[4], seen[5] }, "|"), "ForeverAuctionatorLedger|1429|0.42|0.65|Elwynn Forest",
      "the call is Navigate(owner, map, x, y, title)")
    for _, c in ipairs({
      { "no Polestar", nil }, { "no Nav", { API = { version = 1 } } }, { "Nav not a table", { Nav = "x" } },
      { "no Nav API", { Nav = {} } }, { "another Nav version", navApi({ version = 2 }) }, { "no Nav version", navApi({ version = false }) },
      { "no Navigate", navApi({ Navigate = "no" }) }, { "poisoned Nav", { Nav = setmetatable({}, { __index = boom }) } },
    }) do
      Polestar = c[2]
      eq(P.CanNavigate(), false, "Nav: " .. c[1] .. ": cannot navigate")
      eq(P.Navigate(1429, 0.42, 0.65, "x"), false, "Nav: " .. c[1] .. ": nothing is set")
    end
    seen = nil
    Polestar = navApi()
    for _, c in ipairs({ { "map text", "1429", 0.4, 0.4, "t" }, { "x missing", 1429, nil, 0.4, "t" }, { "y text", 1429, 0.4, "y", "t" },
      { "title missing", 1429, 0.4, 0.4, nil }, { "title not text", 1429, 0.4, 0.4, 5 } }) do
      eq(P.Navigate(c[2], c[3], c[4], c[5]), false, "Navigate: " .. c[1] .. " is not sent")
    end
    eq(seen, nil, "no bad point reached Polestar")
    issecretvalue = function(v) return v == 0.99 end
    eq(P.Navigate(1429, 0.99, 0.4, "t"), false, "a secret coordinate is not sent")
    eq(seen, nil, "...it never reached Polestar")
    issecretvalue = savedSecret
    Polestar = navApi({ Navigate = function() return false end })
    eq(P.Navigate(1429, 0.4, 0.4, "t"), false, "Polestar saying no is false")
    Polestar = navApi({ Navigate = function() return 1 end })
    eq(P.Navigate(1429, 0.4, 0.4, "t"), false, "an answer that is not true is false")
    Polestar = navApi({ Navigate = function() error("nav") end })
    eq(P.Navigate(1429, 0.4, 0.4, "t"), false, "a failing Navigate is false, not a crash")

    -- Use Polestar off (settings.usePolestar false, Settings > Your data > Integrations): every call acts as if Polestar were not
    -- loaded, and a guide that moves on asks for no bag pass; back on, it all answers again with no reload
    local s = A.DB.Get().settings
    Polestar = navApi()
    Polestar.API.IsItemNeeded = function(id) return id == 7 end
    local moved = {}
    Polestar.On = function(msg, fn) moved[msg] = fn; return {} end
    s.usePolestar = false
    A.Events.Dispatch("PLAYER_LOGIN")
    eq(P.Loaded(), false, "Use Polestar off: not loaded")
    eq(P.Needed(7), false, "Use Polestar off: nothing is needed")
    eq(P.CanNavigate(), false, "Use Polestar off: cannot navigate")
    eq(P.Navigate(1429, 0.4, 0.4, "t"), false, "Use Polestar off: no point is sent")
    requested = 0
    SA.Request = function() requested = requested + 1 end
    eq(type(moved.STEP_CHANGED), "function", "Use Polestar off at login: the guide is still followed, for when it goes on")
    moved.STEP_CHANGED()
    eq(requested, 0, "Use Polestar off: a guide step asks for no bag pass")
    s.usePolestar = nil
    eq(P.Loaded() and P.Needed(7) and P.CanNavigate(), true, "Use Polestar back on: loaded, needed and navigable again")
    moved.STEP_CHANGED()
    eq(requested, 1, "Use Polestar back on: a guide step asks for a bag pass")
    SA.Request = request
    Polestar = savedP

    -- Guide me (FAL-500): BuildGuide("recipe", id), RegisterGuide, SetGuide; every refusal is a reason
    local calls
    local function guiding(o)
      o = o or {}
      calls = {}
      Polestar = { API = { version = 1 },
        Lookup = { BuildGuide = o.build or function(kind, id) calls[#calls + 1] = "build " .. kind .. " " .. id; return { id = "lookup/" .. kind .. "/" .. id } end },
        RegisterGuide = o.register or function(g) calls[#calls + 1] = "register " .. g.id; return true end,
        Engine = { SetGuide = o.set or function(id) calls[#calls + 1] = "set " .. id; return true end } }
    end
    guiding()
    eq(P.CanGuide(), true, "Polestar with the three calls can guide")
    eq(P.GuideRecipe(555), true, "a recipe guide is set")
    eq(table.concat(calls, ","), "build recipe 555,register lookup/recipe/555,set lookup/recipe/555", "build, register, set, in that order")
    for _, c in ipairs({ { "Lookup", false }, { "BuildGuide", {} } }) do
      guiding(); Polestar.Lookup = c[2] or nil
      eq(P.CanGuide(), false, "Polestar without " .. c[1] .. " cannot guide")
      local ok, why = P.GuideRecipe(555)
      eq(ok == false and why, "missing", "no guide without " .. c[1])
    end
    guiding(); Polestar.RegisterGuide = nil
    eq(P.CanGuide(), false, "no RegisterGuide: cannot guide")
    guiding(); Polestar.Engine = {}
    eq(P.CanGuide(), false, "no SetGuide: cannot guide")
    guiding(); Polestar.API.version = 2
    eq(P.CanGuide(), false, "another API version: cannot guide")
    Polestar = nil
    eq(P.CanGuide(), false, "no Polestar: cannot guide")
    local ok, why = P.GuideRecipe(555)
    eq(ok == false and why, "missing", "no Polestar: nothing to guide with")
    guiding({ build = function() return nil, "nosource" end })
    ok, why = P.GuideRecipe(555)
    eq(ok == false and why, "nosource", "Polestar's own reason comes back"); eq(#calls, 0, "nothing registered after a failed build")
    guiding({ build = function() return nil end })
    ok, why = P.GuideRecipe(555)
    eq(ok == false and why, "unknown", "a build with no reason is unknown")
    guiding({ build = function() return "junk" end })
    ok, why = P.GuideRecipe(555)
    eq(ok == false and why, "unknown", "a guide that is not a table is not used")
    guiding({ build = function() return { id = 5 } end })
    ok, why = P.GuideRecipe(555)
    eq(ok == false and why, "unknown", "a guide without a text id is not used")
    guiding({ build = function() error("codex") end })
    ok, why = P.GuideRecipe(555)
    eq(ok == false and why, "error", "a failing build is an error, not a crash")
    guiding({ register = function() return false, "no steps" end })
    ok, why = P.GuideRecipe(555)
    eq(ok == false and why, "no steps", "RegisterGuide's reason comes back"); eq(table.concat(calls, ","), "build recipe 555", "no SetGuide after a refused guide")
    guiding({ register = function() return false end })
    ok, why = P.GuideRecipe(555)
    eq(ok == false and why, "error", "a refusal without a reason is an error")
    guiding({ register = function() error("pack") end })
    ok, why = P.GuideRecipe(555)
    eq(ok == false and why, "error", "a failing RegisterGuide is an error")
    guiding({ set = function() return false end })
    ok, why = P.GuideRecipe(555)
    eq(ok == false and why, "refused", "SetGuide saying no is refused")
    guiding({ set = function() error("tabs") end })
    ok, why = P.GuideRecipe(555)
    eq(ok == false and why, "error", "a failing SetGuide is an error")
    for _, id in ipairs({ "555", false }) do
      guiding()
      ok, why = P.GuideRecipe(id)
      eq(ok == false and why, "missing", "a recipe id that is not a number is never asked"); eq(#calls, 0, "nothing was called")
    end
    guiding()
    issecretvalue = function(v) return v == 99 end
    ok = P.GuideRecipe(99)
    eq(ok, false, "a secret recipe id is not asked"); eq(#calls, 0, "no call saw the secret value")
    issecretvalue = savedSecret
    Polestar = savedP
  end

end
