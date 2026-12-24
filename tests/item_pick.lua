-- Item picking (Ledger/ItemPick.lua, AGB-534): the names that match a typed text, one picked item's preview data, and the item
-- of Auctionator's newest search. Loaded by tests/run.lua.
return function(A, eq)
  local IP, M = A.ItemPick, A.Market
  local origItem, origAuc, origNameOf, origPrice = rawget(_G, "C_Item"), rawget(_G, "Auctionator"), M.NameOf, A.History.HomePrice

  -- ## Suggestions: prefix matches first, then the rest, one line per item
  local names = { [100] = "Peacebloom", [101] = "Silverleaf", [102] = "Bloodthistle", [103] = "Heavy Leather", [104] = "Blood Ruby",
    [105] = "Light Leather", [106] = "Rugged Leather", [107] = "Leather Scraps", [108] = "Lightning Bloom", [109] = "Blooming Rose",
    [110] = "Bloodvine", [111] = "Bloodroot", [112] = "Bloodsail Hat" }
  local keys = { "100", "101", "102", "103", "gr:103:5", "g:103:60", "104", "105", "106", "107", "p:55", "108", "109", "110", "111", "112" }
  local function nameFn(it) return M.DisplayName(it, function(id) return names[id] end) end
  local function iter() local i = 0; return function() i = i + 1; return keys[i] end end
  local index = M.NewSearchIndex({ keys = iter, name = nameFn })
  M.NameOf = function(id) return names[id] end
  A.History.HomePrice = function(id) return id == 102 and 5000 or (id == 104 and 0 or nil) end

  local r = IP.Suggest("blood", 8, index)
  eq(#r, 5, "five items start with or hold 'blood'")
  eq(r[1].name, "Blood Ruby", "a name that starts with the text comes first, by name")
  eq(r[2].name, "Bloodroot", "then the other prefix matches in name order")
  eq(r[5].name, "Bloodvine", "five in name order")
  local b = IP.Suggest("bloom", 8, index)
  eq(#b, 3, "three names hold 'bloom'")
  eq(b[1].name .. "|" .. b[2].name .. "|" .. b[3].name, "Blooming Rose|Lightning Bloom|Peacebloom", "the name that starts with it first, then the ones that hold it")
  eq(r[1].itemID, 104, "the item id is there")
  eq(r[1].price, nil, "a price of 0 is no price")
  local byName = {}
  for _, s in ipairs(r) do byName[s.name] = s end
  eq(byName["Bloodthistle"].price, 5000, "the Auctionator price rides along")
  eq(#IP.Suggest("blood", 2, index), 2, "the limit cuts the list")
  eq(#IP.Suggest("b", 8, index), 0, "one letter suggests nothing")
  eq(#IP.Suggest("  ", 8, index), 0, "blank suggests nothing")
  eq(#IP.Suggest("BLOODTHISTLE", 8, index), 1, "case does not matter")

  local leather = IP.Suggest("leather", 8, index)
  local ids, seen = {}, {}
  for _, s in ipairs(leather) do ids[#ids + 1] = s.itemID; seen[s.itemID] = (seen[s.itemID] or 0) + 1 end
  eq(seen[103], 1, "an item with gear versions is listed once")
  eq(leather[1].name, "Leather Scraps", "the one name that starts with it first")
  for _, s in ipairs(leather) do eq(type(s.name), "string", "every line has a name") end
  eq(#IP.Suggest("55", 8, index), 0, "a pet key is no item")
  eq(IP.Suggest("104", 8, index)[1].itemID, 104, "an id prefix finds the item")

  local many = {}
  for i = 1, 40 do names[200 + i] = "Linen Cloth " .. i; many[#many + 1] = tostring(200 + i) end
  keys = many
  index = M.NewSearchIndex({ keys = iter, name = nameFn })
  eq(#IP.Suggest("linen", nil, index), 8, "eight lines by default")

  -- ## The preview: name, quality colour, icon, price
  C_Item = {
    GetItemInfo = function(x) if x == 2589 or x == "|Hitem:2589|h" then return "Linen Cloth", "|cffffffff|Hitem:2589|h[Linen Cloth]|h|r", 1 end end,
    GetItemIconByID = function(id) if id == 2589 then return 132889 elseif id == 201 then return 777 end end,
    GetItemQualityByID = function(id) if id == 6289 then return 3 elseif id == 201 then return 2 end end,
  }
  A.History.HomePrice = function(id) return id == 2589 and 27 or nil end
  local linen = IP.Suggest("linen cloth 1", 1, index)[1]
  eq(linen.itemID, 201, "the suggestion for Linen Cloth 1"); eq(linen.icon, 777, "a suggestion carries its icon"); eq(linen.quality, 2, "and its quality")
  local r3, g3, b3 = IP.QualityRGB(3)
  eq(math.floor(r3 * 255 + 0.5) .. "," .. math.floor(g3 * 255 + 0.5) .. "," .. math.floor(b3 * 255 + 0.5), "0,112,221", "a rare item's colour as numbers")
  eq(select(2, IP.QualityRGB(nil)), 1, "an unknown quality is white")
  local info = IP.Info(2589)
  eq(info.name, "Linen Cloth", "the name from the client"); eq(info.icon, 132889, "the icon"); eq(info.price, 27, "the price")
  eq(info.quality, 1, "the quality"); eq(info.color, "|cffffffff", "a common item is white")
  info = IP.Info(6289)
  eq(info.name, nil, "an item the client has not loaded has no name yet"); eq(info.quality, 3, "its quality by id")
  eq(info.color, "|cff0070dd", "a rare item is blue"); eq(info.price, nil, "no price")
  info = IP.Info(6289, "|cff0070dd|Hitem:6289::::::::|h[Longjaw Mud Snapper]|h|r")
  eq(info.name, "Longjaw Mud Snapper", "a link gives the name before the client has it")
  eq(IP.Info(nil), nil, "no item, no preview")
  eq(IP.QualityColor(nil), "|cffffffff", "an unknown quality is white")

  -- ## The item Auctionator was last asked to search
  local recents = {}
  Auctionator = { Shopping = { Recents = { GetAll = function() return recents end } } }
  C_Item = { GetItemIDForItemInfo = function(name) return ({ ["Linen Cloth"] = 2589, ["Wool Cloth"] = 2592 })[name] end }
  eq(IP.LastSearch(), nil, "no search yet, no item")
  recents = { "\"Linen Cloth\"", "\"Wool Cloth\"" }
  local id, term = IP.LastSearch()
  eq(id, 2589, "the newest search's item"); eq(term, "Linen Cloth", "and its text, without the quotes")
  recents = { "Linen Cloth;;0;0;0;0;0;0;0;0;0", "\"Wool Cloth\"" }
  eq(IP.LastSearch(), 2589, "an extended search names its item before the first semicolon")
  recents = { ";weapons;0;0;0;0;0;0;0;0;0", "lin", "\"Wool Cloth\"" }
  id, term = IP.LastSearch()
  eq(id, 2592, "a search of a category or a part of a name is skipped for the newest one that names an item"); eq(term, "Wool Cloth", "with its text")
  -- the button asks on every show, hover and click: the same recent searches are resolved once
  local lookups, byName = 0, C_Item.GetItemIDForItemInfo
  C_Item.GetItemIDForItemInfo = function(name) lookups = lookups + 1; return byName(name) end
  recents = { "\"Linen Cloth\"", "\"Wool Cloth\"" }
  IP.LastSearch(); local first = lookups
  IP.LastSearch(); IP.LastSearch()
  eq(first > 0 and lookups, first, "the same recent searches are not resolved again")
  recents = { "\"Wool Cloth\"", "\"Linen Cloth\"" }
  eq(IP.LastSearch(), 2592, "a new search is resolved")
  C_Item.GetItemIDForItemInfo = byName
  recents = { "lin", ";weapons" }
  eq(IP.LastSearch(), nil, "no search names an item")
  Auctionator = { Shopping = { Recents = { GetAll = function() error("gone") end } } }
  eq(IP.LastSearch(), nil, "an Auctionator that errors gives no item")
  Auctionator = {}
  eq(#A.History.RecentSearches(), 0, "an Auctionator without recents has none")
  recents = {}
  for i = 1, 40 do recents[i] = "Item " .. i end
  Auctionator = { Shopping = { Recents = { GetAll = function() return recents end } } }
  eq(#A.History.RecentSearches(), 30, "the 30 newest are read")
  eq(A.History.RecentSearches()[1], "Item 1", "newest first")

  C_Item, Auctionator, M.NameOf, A.History.HomePrice = origItem, origAuc, origNameOf, origPrice
end
